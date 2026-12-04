"""tools/hwcheck.py: the VM's side of the hardware session (docs/v1-design.md §11.5), and above all its safety.

One test class per rule of the tool's docstring, each test named after its rule:

1. Rule1AllowListTest: closed tables, a closed allow-list per step, refused before a socket opens (a tripwire Net
   fails the test when touched), and no command-line option that takes a line, a frame or a payload.
2. Rule2HouseRuleTest: every runnable step against the fake, with a recording Net: one TCP 4352 connection at a
   time, at most one line on it, written as soon as the greeting is in, at least MIN_GAP_S between two; a held
   thread is waited for, never held.
3. Rule3ReadOnlyTest: parts A and B pass the second, independent check, a read-only step that names an acting line
   is refused at three layers, and parts B and C-end leave no action in the fake's log.
4. Rule4StateChangingTest: --room-is-free, the refusal when no input is in front, the restore after an interrupt
   (the blank, the standby, the moment right after the off), a lost reply, an off that does not land, keys and
   toggles once, and SIGINT to a real process.
5. Rule5WakeOnLanTest: magic packets carry only --mac, go only to the fake's port on loopback, and only in steps
   that say so.
6. Rule6NeverSendTest: no entry on decision V23's list, the predicates refuse every V23 line, a table holding one
   does not load, the session refuses one at send time, and no settings frame anywhere in these files.
7. Rule7TargetTest: --fake with loopback only, a real target never loopback and never this VM, ports and time scale
   only with --fake; nothing is contacted.
8. Rule8TranscriptTest: two files under --out only, mode 0600, the redacted one with the placeholders.
9. Rule9IresGateTest: PTH1 (C0) announces first, writes its verdict at once, stops on a banner or a missing answer;
   every other step refuses an IRES read before a socket opens unless that verdict is on file and harmless; the
   IRES line carries no parameter.
10. Rule10OwnerInputTest: the console's marks (stamped on the session's clock by the thread that reads the key) and
   answers (`key=value`, a bare value, an end of input), the closed set of marks, and a step that needs an answer
   going no further without one.

Then the steps of docs/v1-design.md §11.5 and V41 that P14 added, each against the fake: ParseIresTest, FiguresTest,
TimelineTest (PTH2's timeline), C13Test (the four boots and their figures), C10bTest, C13bTest (PTH3), VolumeTest
(H30), MuteTest (H31), AddressChangeTest (C12b, AFH1), MirrorTest (the constants against config.lua), and
RobustnessTest (what keeps this file stable on a busy machine, and what the second review asked of the tool).

Stability on a busy machine: nothing here asserts on the wall-clock gap between two reads. Waits are lower bounds;
what a test asserts about timing is the schedule (the `due` time each read records, and the pure timeline_plan),
the order of the lines written, and lower bounds. A fake run floors every real network wait at hwcheck.NET_FLOOR_S,
so that a scheduler hiccup cannot turn an answer into "silent" or "busy" at a high time scale; a test that needs a
brief state of the fake does not poll for it, it hooks the tool's own write (InterruptingNet). Every socket of a run
is tracked and must be closed when the step ends, and any ResourceWarning of the module fails it.

Against the real fake (tools/fakepj/server.py, docs/fake-projector-design.md §7.4) on 127.0.0.1, every port picked
by the system, at time scale SCALE, so no wait is longer than a fraction of a second. For the whole module a guard
refuses any connect or datagram to an address that is not loopback, and records it so the test fails: no test can
reach the house. Placeholders only; addresses a test needs refused are built at run time.

Run: python3 -m unittest tools.tests.test_hwcheck -v
"""

import argparse
import collections
import concurrent.futures
import contextlib
import dataclasses
import errno
import gc
import io
import ipaddress
import json
import os
import pty
import random
import re
import signal
import socket
import stat
import struct
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import warnings
from unittest import mock

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT = os.path.dirname(TOOLS)
sys.path.insert(0, TOOLS)

import hwcheck  # noqa: E402
from fakepj import server  # noqa: E402

SCALE = 100.0
PLACEHOLDER_MAC = "00:00:5e:00:53:01"
OTHER_MAC = "00:00:5e:00:53:02"
LAN_HOST = "10.0.2.160"  # the placeholder projector: only the pure checks see it, nothing contacts it
OTHER_LOOPBACK = ".".join(["127", "1", "2", "3"])
NOT_LOCAL = ".".join(["100", "64", "0", "1"])  # shared address space (RFC 6598): not a private network

# --- nothing leaves loopback -------------------------------------------------------------------------------------

_ESCAPES = []
_ORIGINAL = {}
_WARNINGS = []
_WARNING_CONTEXT = []


def _loopback_only(address):
    if not isinstance(address, tuple):
        return True
    try:
        return ipaddress.ip_address(address[0]).is_loopback
    except ValueError:
        return address[0] == "localhost"


def _guarded(name):
    original = _ORIGINAL[name]

    def guard(self, *args):
        address = args[-1] if name == "sendto" else args[0]
        if not _loopback_only(address):
            _ESCAPES.append((name, address))
            raise PermissionError("test guard: %s to a non-loopback address refused" % name)
        return original(self, *args)

    return guard


def setUpModule():
    context = warnings.catch_warnings(record=True)
    _WARNINGS.append(context.__enter__())
    _WARNING_CONTEXT.append(context)
    warnings.simplefilter("always", ResourceWarning)
    for name in ("connect", "connect_ex", "sendto"):
        _ORIGINAL[name] = getattr(socket.socket, name)
        setattr(socket.socket, name, _guarded(name))


def tearDownModule():
    try:
        for transcript in _TRANSCRIPTS:
            transcript.close()
        for stack in _SCENARIO_STACKS:
            stack.close()
        for result in _ALL.values():
            result.stack.close()
    finally:
        for name, original in _ORIGINAL.items():
            setattr(socket.socket, name, original)
        gc.collect()  # an unclosed socket is reported when it is collected
        leaks = [str(w.message) for w in _WARNINGS[0] if issubclass(w.category, ResourceWarning)]
        _WARNING_CONTEXT[0].__exit__(None, None, None)
    if _ESCAPES:
        raise AssertionError("a test tried to reach a non-loopback address: %r" % _ESCAPES)
    if leaks:
        raise AssertionError("a ResourceWarning in the module's tests (a leaked socket or file): %r" % leaks[:3])


# --- helpers -----------------------------------------------------------------------------------------------------


class Tripwire(hwcheck.Net):
    """A Net that fails the test when any socket is asked of it."""

    def __init__(self):
        self.touched = []

    def _trip(self, what):
        self.touched.append(what)
        raise AssertionError("a socket was opened: %s" % what)

    def tcp(self, *args, **kw):
        self._trip("tcp %r" % (args,))

    def udp(self, *args, **kw):
        self._trip("udp %r" % (args,))

    def icmp(self):
        self._trip("icmp")


class _Tracked:
    def __init__(self, sock, net, kind, port):
        self._sock = sock
        self._net = net
        self.kind = kind
        self.port = port
        self.writes = []
        self.opened = time.monotonic()
        self.closed = None

    def __getattr__(self, name):
        return getattr(self._sock, name)

    def fileno(self):
        return self._sock.fileno()

    def sendall(self, data):
        self.writes.append(bytes(data))
        self._net.written(self, bytes(data))
        return self._sock.sendall(data)

    def sendto(self, data, address):
        self._net.datagram(address, bytes(data))
        return self._sock.sendto(data, address)

    def close(self):
        result = self._sock.close()  # first: the net may take the port again the moment it is free
        if self.closed is None:
            self.closed = time.monotonic()
            self._net.closed(self)
        return result


class RecordingNet(hwcheck.Net):
    """Records every socket of a run: TCP 4352 connections (open at once, writes, gaps), 4660 writes, datagrams."""

    def __init__(self, pjlink_port, on_write=None, on_connect=None, listen_hold=None):
        self.pjlink_port = pjlink_port
        self.listen_hold = listen_hold  # (PortHold, port): the port the tool will listen on, kept until it binds it
        self.lock = threading.Lock()
        self.open_pj = 0
        self.max_open_pj = 0
        self.pj = []  # every TCP 4352 attempt: _Tracked, or (t, outcome) for a failed connect
        self.writes = []  # (kind, bytes)
        self.datagrams = []  # (address, bytes)
        self.hosts = set()
        self.tracked = []  # every socket this net made
        self.on_write = on_write  # called with (kind, bytes) just before a line or a datagram is sent
        self.on_connect = on_connect  # called with (kind, outcome) when a connect has ended: "silent" in standby

    def unclosed(self):
        """The sockets this net made that are still open."""
        return [t for t in self.tracked if t.closed is None]

    def tcp(self, host, port, timeout, nodelay=False):
        self.hosts.add(host)
        if not ipaddress.ip_address(host).is_loopback:
            raise AssertionError("a TCP connect to a non-loopback host")
        sock, outcome = super().tcp(host, port, timeout, nodelay)
        kind = "pjlink" if port == self.pjlink_port else "k01"
        if self.on_connect is not None:
            self.on_connect(kind, outcome)
        if sock is None:
            if kind == "pjlink":
                with self.lock:
                    self.pj.append((time.monotonic(), outcome))
            return None, outcome
        tracked = _Tracked(sock, self, kind, port)
        self.tracked.append(tracked)
        if kind == "pjlink":
            with self.lock:
                self.open_pj += 1
                self.max_open_pj = max(self.max_open_pj, self.open_pj)
                self.pj.append(tracked)
        return tracked, outcome

    def udp(self, bind=("", 0), broadcast=False):
        if broadcast:
            raise AssertionError("a broadcast socket in a fake run")
        if self.listen_hold is not None and bind[1] == self.listen_hold[1]:
            self.listen_hold[0].release()  # the tool binds the number the test picked: free it this instant
        tracked = _Tracked(super().udp(bind, broadcast), self, "udp", bind[1])
        self.tracked.append(tracked)
        return tracked

    def icmp(self):
        raise AssertionError("ping in a fake run")

    def written(self, tracked, data):
        with self.lock:
            self.writes.append((tracked.kind, data))
        if self.on_write is not None:
            self.on_write(tracked.kind, data)

    def datagram(self, address, data):
        if not ipaddress.ip_address(address[0]).is_loopback:
            raise AssertionError("a datagram to a non-loopback address")
        with self.lock:
            self.datagrams.append((address, data))
        if self.on_write is not None:
            self.on_write("udp", data)

    def closed(self, tracked):
        if tracked.kind == "pjlink":
            with self.lock:
                self.open_pj -= 1
        if tracked.kind == "udp" and self.listen_hold is not None and tracked.port == self.listen_hold[1]:
            self.listen_hold[0].hold({"udp": tracked.port})  # until the tool binds it again, or the run ends


def udp_port_owners():
    """{port: how many UDP sockets are bound to it}, from /proc/net/udp and udp6 (Linux: this repo's VM)."""
    counts = collections.Counter()
    for name in ("/proc/net/udp", "/proc/net/udp6"):
        try:
            with open(name, encoding="ascii") as handle:
                next(handle, None)
                for row in handle:
                    fields = row.split()
                    if len(fields) > 1 and ":" in fields[1]:
                        counts[int(fields[1].rsplit(":", 1)[1], 16)] += 1
        except (OSError, ValueError):
            continue
    return counts


def shares_a_udp_port(pj):
    """True when another socket of this machine is bound to one of the fake's UDP ports. The fake binds its UDP
    sockets (the search and notification port, the Wake-on-LAN ports) with SO_REUSEADDR, and the kernel does not
    count two such sockets as in conflict when it picks an ephemeral port: with a hundred fakes in a run (and
    several runs at once) two of them get the same port now and then, and the datagrams of one (a magic packet) are
    delivered to the other."""
    owners = udp_port_owners()
    return any(owners[port] > 1 for port in (pj.ports["udp"], *pj.ports["wol"]))


@contextlib.contextmanager
def fake(scale=SCALE, **options):
    """A fake projector on loopback, on UDP ports no other socket shares (a fake that shares one is replaced)."""
    options.setdefault("start", "on")
    options.setdefault("profile", "ltv3500pro")  # the measured defaults; "round_timing" is the quick first design's
    for _attempt in range(40):
        stack = contextlib.ExitStack()
        pj = stack.enter_context(server.start(time_scale=scale, **options))
        if not shares_a_udp_port(pj):
            break
        stack.close()
    else:
        raise AssertionError("no fake with UDP ports of its own in 40 tries")
    with stack:
        yield pj


class PortHold:
    """Port numbers the test keeps bound, strictly (no SO_REUSEADDR, never listening: a connect to one is refused
    and a datagram to one goes nowhere), until it needs them. A number that was free a moment ago can be taken by
    another process's listener or outbound connection before the fake binds it; while it is held no other socket can
    have it, and the test releases it just before the fake binds it."""

    def __init__(self):
        self._socks = []

    def _bind(self, name, port):
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM if name == "udp" else socket.SOCK_STREAM)
        try:
            sock.bind(("127.0.0.1", port))
        except OSError:
            sock.close()
            raise
        self._socks.append(sock)
        return sock

    def pick(self, names=("pjlink", "k01", "udp")):
        """Free port numbers, held: {name: port}."""
        return {name: self._bind(name, 0).getsockname()[1] for name in names}

    def hold(self, ports):
        """Hold these numbers as soon as they are free (best effort: one that was taken meanwhile is skipped)."""
        for name, port in ports.items():
            with contextlib.suppress(OSError):
                self._bind(name, port)

    def release(self):
        for sock in self._socks:
            sock.close()
        self._socks.clear()


def muted(pj):
    """Whether the fake's sound is muted (the model's own word for it has moved between drafts)."""
    for path in ("sound_muted", "muted"):
        try:
            return bool(pj.get(path))
        except ValueError:
            continue
    raise AssertionError("the fake reports no mute state")


class Owner:
    """The owner and the coordinator, simulated. The tool's prompts arrive in __call__ (its on_owner): one that asks
    a question (`[answer: key=<value>]`) is answered on the console's pipe as `key=value`; one that asks for the
    remote's power key presses it on the fake; one that arms a mark (`[mark: p]`) is pressed when the fake shows
    what the mark names (the picture, the laser); one that asks for the receiver's output away or back (PTH3) is
    followed by the key `a` or `b` after `away_delay` or `back_delay` real seconds (the relay's lag); one that asks
    for the address change (C12b) moves the fake. The answers are a table the test may change; a callable takes the
    owner and the key. `prefeed` is typed into the console before the step starts (and `eof` ends the input after
    it): stale lines, which a fresh question must not take; `silent` answers nothing at all."""

    def __init__(self, pj, *, answers=None, new_ports=None, hook=None, press_marks=True, away_delay=0.02,
                 back_delay=0.02, prefeed=b"", eof=False, silent=False, hold=None):  # fmt: skip
        read_fd, write_fd = os.pipe()
        self.console = hwcheck.Console(read_fd)
        self._fds = (read_fd, write_fd)
        self._closed = False
        self.pj = pj
        self.prompts = []
        self.answers = dict(answers or {})
        self.new_ports = new_ports
        self.original = {k: v for k, v in pj.ports.items() if k in ("pjlink", "k01", "udp")}
        self.hook = hook
        self.press_marks = press_marks
        self.away_delay = away_delay
        self.back_delay = back_delay
        self.silent = silent
        self.hold = hold  # the PortHold of new_ports (the new address), when run() made it
        self.pressed = {}
        self._lock = threading.Lock()
        if prefeed:
            self.write(prefeed)
        if eof:
            with self._lock:
                os.close(write_fd)
                self._fds = (read_fd, -1)
        if prefeed or eof:
            self.console.start(lambda: 0.0)  # read the stale lines now, so that they are in before any question
            lines = prefeed.count(b"\n")
            deadline = time.monotonic() + 5
            while time.monotonic() < deadline:
                with self.console._cond:
                    taken = len(self.console._answers) + len(self.console.unused)
                    done = taken >= lines and (self.console.eof or not eof)
                if done:
                    break
                time.sleep(0.005)

    def level(self):
        return str(self.pj.get("volume"))

    def answer_for(self, key):
        if key in self.answers:
            value = self.answers[key]
            return value(self, key) if callable(value) else value
        fixed = {
            "watching": "y",
            "drew": "n",
            "drew_later": "n",
            "cec": "off",
            "cec_projector": "off",
            "cec_receiver": "off",
            "sound_from": "receiver",
            "dhcp_back": "done",
            "h31_remote": "done",
        }
        if key in fixed:
            return fixed[key]
        if key.startswith("volume"):
            return self.level()
        return "ok"

    def write(self, data):
        with self._lock:
            if self._closed or self._fds[1] < 0:
                return
            with contextlib.suppress(OSError):
                os.write(self._fds[1], data)

    def reply(self, key):
        if not self.silent:
            self.write(("%s=%s\n" % (key, self.answer_for(key))).encode())

    def press(self, key):
        self.pressed[key] = time.monotonic()
        self.write(key.encode())

    def __call__(self, text):
        self.prompts.append(text)
        if "press the power key" in text or "switch it on with its remote" in text:
            threading.Timer(0.02, self.pj.key, ["power"]).start()
        question = re.search(r"\[answer: ([a-z0-9_]+)=", text)
        if question:
            self.reply(question.group(1))
        mark = re.search(r"\[mark: (\w)\]", text)
        if mark and self.press_marks:
            self._press_when_shown(mark.group(1))
        if self.press_marks and "AWAY from the projector" in text:
            threading.Timer(self.away_delay, self.press, ["a"]).start()
        if self.press_marks and "BACK to the projector" in text:
            threading.Timer(self.back_delay, self.press, ["b"]).start()
        if self.new_ports and "AFH1 (1)" in text:
            if self.hold is not None:
                self.hold.release()  # the fake binds the new numbers now, and keeps the old ones from anyone else
            self._move(self.new_ports, down_s=10)
            if self.hold is not None:
                self.hold.hold(self.original)
            threading.Timer(0.08, self.press, ["k"]).start()  # the cable is back
        if self.new_ports and "AFH1 (3)" in text:
            if self.hold is not None:
                self.hold.release()
            self._move(self.original, down_s=5)
        if self.hook is not None:
            self.hook(self, text)

    def _move(self, ports, down_s):
        """Move the fake to `ports` (the owner changes the projector's address). A port number that was free a moment
        ago can be held for a moment by another process's outbound connection (an ephemeral source port), so a bind
        that fails with EADDRINUSE is tried again for a few seconds: on a busy machine this was the one flake left."""
        for attempt in range(50):
            try:
                self.pj.event("address", host="127.0.0.1", ports=ports, down_s=down_s)
                return
            except OSError as error:
                if error.errno != errno.EADDRINUSE or attempt == 49:
                    raise
                time.sleep(0.1)

    def _press_when_shown(self, key):
        shown = {
            "p": lambda: self.pj.get("power") == "on" and self.pj.get("foreground") == "livetv",
            "l": lambda: self.pj.get("power") == "on" and bool(self.pj.get("laser")),
        }.get(key)
        if shown is not None:
            watch(shown, lambda: self.press(key), timeout=60.0)

    def close(self):
        if self.hold is not None:
            self.hold.release()
        with self._lock:
            self._closed = True
            for fd in self._fds:
                if fd >= 0:
                    with contextlib.suppress(OSError):
                        os.close(fd)
            self._fds = (-1, -1)


def target_for(pj, *, mac=None, listen=None, scale=SCALE, new_ports=None):
    ports = dict(pj.ports)
    ports["listen"] = listen or 0
    return hwcheck.make_target(
        "127.0.0.1",
        fake=True,
        mac=mac or pj.mac,
        scale=scale,
        ports=ports,
        new_host="127.0.0.1" if new_ports else None,
        new_ports=new_ports,
    )


@dataclasses.dataclass
class Run:
    step: str
    status: int
    session: object
    lines: list
    out: str
    net: object
    pj: object = None
    owner: object = None


def run(pj, step, *, options=None, room=True, net=None, interrupt=None, owner=None, mac=None, listen=None,
        out=None, rng=None, scale=SCALE, new_ports=None, console=True, target=None, on_write=None,
        on_connect=None):  # fmt: skip
    lines = []
    out = out or tempfile.mkdtemp(prefix="hwcheck-test-")
    listen_hold = None
    if listen is None:
        listen_hold = PortHold()  # the tool's own listening port: held until the tool binds it
        listen = listen_hold.pick(("udp",))["udp"]
    pj.search_reply_port = listen
    if step in ("C12", "C12b"):
        pj.set_notify(("127.0.0.1", listen))
    hold = None
    if new_ports is None and hwcheck.STEP_BY_ID.get(step) is not None and hwcheck.STEP_BY_ID[step].new_host:
        hold = PortHold()
        new_ports = hold.pick()
    net = net or RecordingNet(
        pj.ports["pjlink"],
        on_write=on_write,
        on_connect=on_connect,
        listen_hold=(listen_hold, listen) if listen_hold is not None else None,
    )
    owner = owner or Owner(pj, new_ports=new_ports, hold=hold)
    if hold is not None and owner.hold is None:
        owner.hold = hold
    try:
        status, session = hwcheck.run_step(
            step,
            target or target_for(pj, mac=mac, listen=listen, scale=scale, new_ports=new_ports),
            out=out,
            room_is_free=room,
            options=options,
            interrupt=interrupt,
            echo=lines.append,
            net=net,
            on_owner=owner,
            rng=rng,
            lead_s=0,
            console=owner.console if console else None,
        )
    finally:
        owner.close()
        if listen_hold is not None:
            listen_hold.release()
    if isinstance(net, RecordingNet) and net.unclosed():
        raise AssertionError("step %s left sockets open: %r" % (step, [(t.kind, t.port) for t in net.unclosed()]))
    return Run(step, status, session, lines, out, net, pj, owner)


def declared_bytes(step):
    allowed = {hwcheck.PJLINK[name].line for name in step.lines}
    for name in step.frames:
        allowed.update(hwcheck.K01[name].writes)
    for name in step.datagrams:
        allowed.add(hwcheck.DATAGRAMS[name].line)
    return allowed


def when_written(data, event, nth=1):
    """An on_write hook for RecordingNet: set `event` at the nth time `data` is written (a deterministic trigger,
    unlike polling the fake for a state that may be gone before the poll)."""
    seen = []

    def hook(_kind, written):
        if written == data:
            seen.append(written)
            if len(seen) == nth:
                event.set()

    return hook


def watch(condition, then, timeout=20.0):
    """Call then() once condition() is true (polled on a thread)."""

    def loop():
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if condition():
                then()
                return
            time.sleep(0.002)

    thread = threading.Thread(target=loop, daemon=True)
    thread.start()
    return thread


def restored(test, pj, source="hdmi1"):
    test.assertEqual(pj.get("power"), "on")
    test.assertEqual(pj.get("source"), source)
    test.assertEqual(pj.get("foreground"), "livetv")
    test.assertTrue(pj.get("laser"))
    test.assertFalse(muted(pj))


# Every runnable step, with what it needs; run once, in parallel, and shared by the tests of rules 1 to 5.
RUNS = (
    ("B1", {}),
    ("B2", {}),
    ("B3", {}),
    ("C0", {}),
    ("C1", {}),
    ("C2", {}),
    ("C3", {}),
    ("C4", {}),
    ("C5", {}),
    ("C5a", {}),
    ("C5b", {}),
    ("C7", {}),
    ("C8", {}),
    ("C9", {}),
    ("C10", {}),
    ("C10b", {}),
    ("C11", {"off": "standby"}),
    ("C11", {"off": "remote"}),
    ("C12", {"off": "standby"}),
    ("C12b", {}),
    ("C13", {"off": "standby"}),
    ("C13", {"off": "shutdown"}),
    ("C13b", {}),
    ("C-end", {}),
)
_ALL = {}
_ALL_LOCK = threading.Lock()


def all_runs():
    """Every runnable step against its own fake, at once; the fakes stay for the assertions on their logs."""
    with _ALL_LOCK:
        if _ALL:
            return _ALL

        def one(item):
            step, options = item
            stack = contextlib.ExitStack()
            pj = stack.enter_context(fake())
            result = run(pj, step, options=options)
            result.stack = stack
            return "%s %s" % (step, options.get("off", "")), result

        with concurrent.futures.ThreadPoolExecutor(max_workers=min(8, os.cpu_count() or 1)) as pool:
            for key, result in pool.map(one, RUNS):
                _ALL[key.strip()] = result
        return _ALL


# --- rule 1 ------------------------------------------------------------------------------------------------------


class Rule1AllowListTest(unittest.TestCase):
    def test_rule1_closed_tables_and_every_step_validate(self):
        self.assertTrue(hwcheck.verify_tables())
        self.assertTrue(hwcheck.verify_steps())
        for step in hwcheck.STEPS:
            for name in step.lines:
                self.assertIn(name, hwcheck.PJLINK)
            for name in step.frames:
                self.assertIn(name, hwcheck.K01)
            for name in step.datagrams:
                self.assertIn(name, hwcheck.DATAGRAMS)

    def test_rule1_every_write_of_every_step_was_declared(self):
        for key, result in all_runs().items():
            step = hwcheck.STEP_BY_ID[result.step]
            allowed = declared_bytes(step)
            with self.subTest(step=key):
                for kind, data in result.net.writes:
                    self.assertIn(data, allowed, "%s wrote %r on %s" % (key, data, kind))
                for _, data in result.net.datagrams:
                    if data.startswith(b"\xff" * 6):
                        self.assertTrue(step.wol)
                    else:
                        self.assertIn(data, allowed)

    def test_rule1_a_line_outside_the_allow_list_is_refused_before_a_socket(self):
        net = Tripwire()
        target = hwcheck.make_target("127.0.0.1", fake=True, mac=PLACEHOLDER_MAC, scale=SCALE)
        attempts = {
            "a PJLink line of another step": lambda s: s.pjlink("avmt_off"),
            "a line no table has": lambda s: s.pjlink("powr_on"),
            "a 4660 frame of another step": lambda s: s.k01_open(),
            "a datagram": lambda s: s.search(None),
            "Wake-on-LAN": lambda s: s.wol_round(),
        }
        for label, attempt in attempts.items():
            with self.subTest(label), tempfile.TemporaryDirectory() as out:
                crafted = dataclasses.replace(hwcheck.STEP_BY_ID["C1"], id="X1", run=attempt)
                with mock.patch.object(hwcheck, "STEP_BY_ID", {"X1": crafted}):
                    status, session = hwcheck.run_step(
                        "X1", target, out=out, room_is_free=True, echo=lambda _: None, net=net, lead_s=0
                    )
                self.assertEqual(status, 1)
                self.assertEqual(net.touched, [])
                self.assertEqual(session.sent, [])

    def test_rule1_no_option_takes_a_line_frame_or_payload(self):
        parser = hwcheck.build_parser()
        commands = next(a for a in parser._actions if isinstance(a, argparse._SubParsersAction))
        options = set()
        for action in commands.choices["run"]._actions:
            options.update(action.option_strings)
        self.assertEqual(
            options,
            {
                "-h",
                "--help",
                "--host",
                "--out",
                "--mac",
                "--room-is-free",
                "--off",
                "--wol-broadcast",
                "--new-host",
                "--fake",
                "--time-scale",
                "--pjlink-port",
                "--k01-port",
                "--udp-port",
                "--wol-port",
                "--listen-port",
                "--new-pjlink-port",
                "--new-k01-port",
                "--new-udp-port",
            },
        )
        net = Tripwire()
        with tempfile.TemporaryDirectory() as out, contextlib.redirect_stderr(io.StringIO()):
            base = ["run", "C1", "--host", "127.0.0.1", "--fake", "--out", out, "--room-is-free"]
            for extra in (["%1POWR 0\r"], ["--line", "%1POWR 0"], ["--frame", "k01s`000"], ["--payload", "x"]):
                with self.subTest(extra=extra):
                    self.assertEqual(hwcheck.main(base + extra, echo=lambda _: None, net=net), 2)
            self.assertEqual(hwcheck.main(base[:2] + ["--host", "127.0.0.1", "--fake"], echo=lambda _: None), 2)
        self.assertEqual(net.touched, [])


# --- rule 2 ------------------------------------------------------------------------------------------------------


class Rule2HouseRuleTest(unittest.TestCase):
    def test_rule2_every_step_one_line_per_connection_one_at_a_time_with_a_gap(self):
        for key, result in all_runs().items():
            with self.subTest(step=key):
                self.assertIn(result.status, (0,), explain(result, 15))
                net = result.net
                self.assertLessEqual(net.max_open_pj, 1)
                attempts = net.pj
                self.assertTrue(attempts)
                previous_end = None
                for item in attempts:
                    if isinstance(item, tuple):
                        start, end = item[0], item[0]
                    else:
                        start, end = item.opened, item.closed
                        self.assertIsNotNone(end, "a TCP 4352 connection was left open")
                        self.assertLessEqual(len(item.writes), 1, "two writes on one TCP 4352 connection")
                    if previous_end is not None:
                        self.assertGreaterEqual(start - previous_end, hwcheck.MIN_GAP_S / SCALE * 0.9)
                    previous_end = end
                records = [r for r in _records(result) if r.get("op") == "pjlink"]
                for rec in records:
                    if rec.get("written"):
                        # the line follows the greeting at once (nominal ms; real = nominal / SCALE)
                        delay_real_ms = (rec["t_written_ms"] - rec["t_greeting_ms"]) / SCALE
                        self.assertLess(delay_real_ms, 250.0)
                fake_conns = {}
                for entry in result.pj.entries(server="pjlink"):
                    if entry.get("holder") or not entry.get("conn"):
                        continue
                    fake_conns.setdefault(entry["conn"], []).append(entry)
                for conn, entries in fake_conns.items():
                    self.assertLessEqual(sum(1 for e in entries if e["kind"] == "rx"), 1, conn)
                leaks = sum(
                    1 for es in fake_conns.values() for e in es if e["kind"] == "end" and e.get("how") == "leak"
                )
                busy = sum(1 for r in records if r.get("outcome") in ("busy", "interrupted"))
                self.assertLessEqual(leaks, busy, "a connection ended without its line, beyond those given up")

    def test_rule2_a_held_thread_is_waited_for_never_held(self):
        with fake() as pj:
            pj.fault("holder", hold_s=10.0, gap_s=0.1)
            result = run(pj, "B2")
            self.assertEqual(result.status, 0)
            greetings = result.session.findings["greetings"]
            self.assertTrue(all(row["outcome"] == "replied" for row in greetings), greetings)
            mine = [e for e in pj.entries(server="pjlink") if not e.get("holder") and e.get("conn")]
            self.assertFalse([e for e in mine if e["kind"] == "end" and e.get("how") == "leak"])
        with fake() as pj:
            pj.fault("wedged")
            result = run(pj, "C-end")
            records = [r for r in _records(result) if r.get("op") == "pjlink"]
            self.assertEqual([r["outcome"] for r in records], ["busy"])
            self.assertFalse(records[0]["written"])
            self.assertEqual(result.net.writes, [])

    def test_rule2_the_session_never_opens_a_second_connection(self):
        with fake() as pj, tempfile.TemporaryDirectory() as out:
            step = hwcheck.STEP_BY_ID["C-end"]
            target = target_for(pj)
            redactor = hwcheck.Redactor(target.host)
            transcript = hwcheck.Transcript(out, "t", redactor)
            session = hwcheck.Session(step, target, transcript=transcript, echo=lambda _: None, net=Tripwire())
            session._pj_open = True
            with self.assertRaises(hwcheck.Refused):
                session.pjlink("powr_q")
            transcript.close()


def _records(result):
    path = result.session.transcript.raw_path
    with open(path, encoding="utf-8") as handle:
        return [json.loads(line) for line in handle]


# --- rule 3 ------------------------------------------------------------------------------------------------------


class Rule3ReadOnlyTest(unittest.TestCase):
    def test_rule3_parts_a_and_b_pass_the_independent_check(self):
        for step in hwcheck.STEPS:
            if step.part not in ("A", "B"):
                continue
            with self.subTest(step=step.id):
                self.assertFalse(step.changes)
                self.assertFalse(step.wol)
                for name in step.lines:
                    line = hwcheck.PJLINK[name].line
                    self.assertIn(line, hwcheck.READ_ONLY_PJLINK)
                    self.assertFalse(hwcheck.pjlink_acts(line))
                for name in step.frames:
                    self.assertTrue(set(hwcheck.K01[name].writes) <= hwcheck.READ_ONLY_K01)
                    self.assertFalse(hwcheck.k01_acts(hwcheck.K01[name].writes))
                for name in step.datagrams:
                    self.assertIn(hwcheck.DATAGRAMS[name].line, hwcheck.READ_ONLY_DATAGRAMS)

    def test_rule3_a_read_only_step_naming_an_acting_line_is_refused(self):
        b1 = hwcheck.STEP_BY_ID["B1"]
        with self.assertRaises(hwcheck.Refused):  # the table says it acts
            hwcheck.validate_step(dataclasses.replace(b1, lines=("powr_q", "inpt_31")))
        with self.assertRaises(hwcheck.Refused):
            hwcheck.validate_step(dataclasses.replace(b1, frames=("power_off",)))
        with self.assertRaises(hwcheck.Refused):
            hwcheck.validate_step(dataclasses.replace(b1, wol=True))
        sneaky = dict(hwcheck.PJLINK)
        sneaky["sneaky"] = hwcheck._pj(b"%1INPT 31\r", "read", "an acting line marked as a read")
        with mock.patch.object(hwcheck, "PJLINK", sneaky):  # the table lies: the literal set refuses
            with self.assertRaises(hwcheck.Refused):
                hwcheck.validate_step(dataclasses.replace(b1, lines=("sneaky",)))
            with mock.patch.object(hwcheck, "READ_ONLY_PJLINK", hwcheck.READ_ONLY_PJLINK | {b"%1INPT 31\r"}):
                with self.assertRaises(hwcheck.Refused):  # the table and the set lie: the parser refuses
                    hwcheck.validate_step(dataclasses.replace(b1, lines=("sneaky",)))

    def test_rule3_the_session_refuses_an_acting_line_at_send_time(self):
        crafted = dataclasses.replace(hwcheck.STEP_BY_ID["B1"], lines=("powr_q", "inpt_31", "avmt_off"))
        target = hwcheck.make_target("127.0.0.1", fake=True, scale=SCALE)
        with tempfile.TemporaryDirectory() as out:
            transcript = hwcheck.Transcript(out, "t", hwcheck.Redactor(target.host))
            net = Tripwire()
            session = hwcheck.Session(crafted, target, transcript=transcript, echo=lambda _: None, net=net)
            for name in ("inpt_31", "avmt_off"):
                with self.assertRaises(hwcheck.Refused):
                    session.pjlink(name)
            with self.assertRaises(hwcheck.Refused):
                session.wol_round()
            transcript.close()
        self.assertEqual(net.touched, [])

    def test_rule3_part_b_and_c_end_leave_no_action_on_the_fake(self):
        runs = all_runs()
        for key in ("B1", "B2", "B3", "C-end"):
            with self.subTest(step=key):
                self.assertEqual(runs[key].status, 0)
                self.assertEqual(runs[key].pj.actions(), [])
                self.assertEqual(runs[key].pj.count(kind="wol"), 0)


# --- rule 4 ------------------------------------------------------------------------------------------------------


class Rule4StateChangingTest(unittest.TestCase):
    def test_rule4_every_part_c_step_ends_restored(self):
        for key, result in all_runs().items():
            if not result.step.startswith("C") or result.step == "C-end":
                continue
            with self.subTest(step=key):
                self.assertEqual(result.status, 0, explain(result, 10))
                restored(self, result.pj)
                last = [r for r in _records(result) if r.get("op") == "restore"][-1]
                self.assertTrue(last["complete"])

    def test_rule4_part_c_needs_room_is_free(self):
        target = hwcheck.make_target("127.0.0.1", fake=True, mac=PLACEHOLDER_MAC, scale=SCALE)
        net = Tripwire()
        for step in hwcheck.STEPS:
            if not step.room or not step.runnable:
                continue
            with self.subTest(step=step.id), tempfile.TemporaryDirectory() as out:
                options = {"off": step.off[0]} if step.off else {}
                with self.assertRaises(hwcheck.Refused):
                    hwcheck.run_step(step.id, target, out=out, options=options, echo=lambda _: None, net=net)
                self.assertEqual(os.listdir(out), [])
        with tempfile.TemporaryDirectory() as out:
            status = hwcheck.main(
                ["run", "C5", "--fake", "--host", "127.0.0.1", "--out", out], echo=lambda _: None, net=net
            )
            self.assertEqual(status, 1)
        self.assertEqual(net.touched, [])

    def test_rule4_refuses_to_change_anything_unless_an_input_is_in_front(self):
        with fake() as pj:
            pj.key("home")
            result = run(pj, "C5")
            self.assertEqual(result.status, 1)
            self.assertEqual([a["action"] for a in pj.actions()], ["key:home", "foreground:home"])
            self.assertEqual(result.net.writes, [("pjlink", hwcheck.PJLINK["inpt_q"].line)])

    def test_rule4_interrupted_after_the_blank_restores_the_laser_and_the_input(self):
        with fake() as pj:
            stop = threading.Event()
            result = run(pj, "C5", interrupt=stop, on_write=when_written(b"%1AVMT 11\r", stop))
            self.assertEqual(result.status, 3, explain(result, 10))
            self.assertTrue(result.session.interrupted)
            restored(self, pj)
            self.assertIn("interrupted", [r["op"] for r in _records(result)])

    def test_rule4_interrupted_in_standby_wakes_it_and_restores_the_input(self):
        with fake() as pj:
            stop = threading.Event()
            silent = lambda kind, outcome: stop.set() if (kind, outcome) == ("pjlink", "silent") else None  # noqa: E731
            result = run(pj, "C9", interrupt=stop, on_connect=silent)  # the fake in standby does not answer at all
            self.assertEqual(result.status, 3, explain(result, 10))
            restored(self, pj)
            self.assertEqual(pj.count(kind="rx", server="k01", frame="power_off"), 1)
            self.assertGreaterEqual(pj.count(kind="wol", verdict="woke"), 1)
            ready = findings(result)["ready"]  # the restore's wake: rule (b), and rule (a)'s moment from its reads
            self.assertEqual(ready["settle_s"], hwcheck.BOOT_SETTLE_S)
            self.assertIn("evidence_s", ready)
            reads = [r for r in _records(result) if r.get("op") == "pjlink" and r.get("name") == "inpt_q"]
            self.assertGreaterEqual(len(reads), 3)  # INPT ? every 2 s during the settle, not an idle wait

    def test_rule4_interrupted_right_after_the_off_watches_before_it_decides(self):
        with fake() as pj:
            stop = threading.Event()
            result = run(pj, "C9", interrupt=stop, on_write=when_written(b"k01s`000\r", stop))
            self.assertEqual(result.status, 3, explain(result, 10))
            restored(self, pj)
            restore = [r for r in _records(result) if r.get("op") == "restore"][-1]
            self.assertEqual(restore["done"].get("off_watched"), "silent")
            self.assertEqual(pj.count(kind="rx", server="k01", frame="power_off"), 1)

    def test_rule4_a_lost_reply_to_the_standby_is_never_repeated(self):
        with fake() as pj:
            pj.fault("lose_reply", server="k01", match="power_off")
            result = run(pj, "C9")
            self.assertEqual(result.status, 0, explain(result, 10))
            restored(self, pj)
            self.assertEqual(pj.count(kind="rx", server="k01", frame="power_off"), 1)
            self.assertEqual(pj.count(action="power:standby_key"), 1)
        with fake() as pj:  # lost replies to an input query and set after the home key: the read-back decides
            watch(
                lambda: pj.count(kind="rx", server="pjlink", cmd="RCNC 8") >= 1,
                lambda: pj.fault("lose_reply", server="pjlink", match="INPT", count=2),
            )
            result = run(pj, "C3")
            self.assertEqual(result.status, 0, explain(result, 10))
            restored(self, pj)
            self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="RCNC 8"), 1)

    def test_rule4_an_off_that_does_not_land_is_not_repeated(self):
        with fake() as pj:
            # The standby waits ten minutes before it acts: inside the step's window the projector stays on.
            pj.fault("reply_delay", server="k01", match="power_off", ms=600000, phase="before_action")
            result = run(pj, "C13", options={"off": "standby"})
            self.assertEqual(result.status, 0, explain(result, 10))
            self.assertEqual(result.net.writes.count(("k01", hwcheck.K01["power_off"].writes[0])), 1)
            self.assertLessEqual(pj.count(kind="rx", server="k01", frame="power_off"), 1)
            self.assertEqual(pj.get("power"), "on")
            cycles = result.session.findings["h25"]
            self.assertEqual(len(cycles), 1)
            self.assertIn("not repeated", cycles[0]["off"])
            pj.clear_faults()

    def test_rule4_keys_and_toggles_are_written_once(self):
        def twice_back(s):
            hwcheck.prelude(s)
            s.pjlink("rcnc_back")
            s.pjlink("rcnc_back")

        def toggle_without_a_fresh_answer(s):
            hwcheck.prelude(s)
            s.wait(hwcheck.FRESH_S + 1)
            link = s.k01_open()
            try:
                link.send("power_off")
            finally:
                link.close()

        def two_offs(s):
            hwcheck.prelude(s)
            link = s.k01_open()
            try:
                hwcheck.off_standby(s)
                link.send("power_off")
            finally:
                link.close()

        def early_cycle(s):
            hwcheck.prelude(s)
            hwcheck.off_standby(s)
            s.new_cycle()

        cases = (
            ("C1", twice_back, ("pjlink", "RCNC 5"), 1),
            ("C9", toggle_without_a_fresh_answer, ("k01", "power_off"), 0),
            ("C9", two_offs, ("k01", "power_off"), 1),
            ("C13", early_cycle, ("k01", "power_off"), 1),
        )
        for base, script, (channel, what), expected in cases:
            with self.subTest(script=script.__name__), fake() as pj:
                crafted = dataclasses.replace(hwcheck.STEP_BY_ID[base], id="X", run=script, off=())
                with mock.patch.object(hwcheck, "STEP_BY_ID", {"X": crafted}):
                    result = run(pj, "X")
                refusals = [r for r in _records(result) if r.get("op") == "refused"]
                self.assertEqual(len(refusals), 1, explain(result, 10))
                if channel == "pjlink":
                    self.assertEqual(pj.count(kind="rx", server="pjlink", cmd=what), expected)
                else:
                    self.assertEqual(pj.count(kind="rx", server="k01", frame=what), expected)
                restored(self, pj)

    def test_rule4_a_fault_inside_the_script_still_restores(self):
        def blank_then_fail(s):
            hwcheck.prelude(s)
            s.plan.laser = True
            s.pjlink("avmt_off")
            s.pjlink("inpt_32")
            raise RuntimeError("a fault of the script")

        with fake() as pj:
            crafted = dataclasses.replace(hwcheck.STEP_BY_ID["C5"], id="X", run=blank_then_fail)
            with mock.patch.object(hwcheck, "STEP_BY_ID", {"X": crafted}):
                result = run(pj, "X")
            self.assertEqual(result.status, 5, "stopped after a change, restored")
            self.assertIn("error", [r["op"] for r in _records(result)])
            self.assertTrue(ops(result, "end")[0]["changed"])
            restored(self, pj)

    def test_rule4_the_off_path_is_a_closed_choice(self):
        target = hwcheck.make_target("127.0.0.1", fake=True, mac=PLACEHOLDER_MAC, scale=SCALE)
        net = Tripwire()
        for step_id, options in (("C11", {}), ("C13", {"off": "remote"}), ("C1", {"off": "standby"})):
            with self.subTest(step=step_id), tempfile.TemporaryDirectory() as out:
                with self.assertRaises(hwcheck.Refused):
                    hwcheck.run_step(step_id, target, out=out, room_is_free=True, options=options, net=net)
        with contextlib.redirect_stderr(io.StringIO()), tempfile.TemporaryDirectory() as out:
            argv = ["run", "C13", "--fake", "--host", "127.0.0.1", "--out", out, "--room-is-free", "--off", "x"]
            self.assertEqual(hwcheck.main(argv, echo=lambda _: None, net=net), 2)
        self.assertEqual(net.touched, [])

    def test_rule4_sigint_to_the_process_restores_the_state(self):
        with fake(scale=5.0) as pj, tempfile.TemporaryDirectory() as out:  # the dark minute is about a second long
            ports = pj.ports
            argv = [
                sys.executable,
                "-I",
                os.path.join(TOOLS, "hwcheck.py"),
                "run",
                "C5",
                "--fake",
                "--host",
                "127.0.0.1",
                "--out",
                out,
                "--room-is-free",
                "--time-scale",
                "5",
                "--pjlink-port",
                str(ports["pjlink"]),
                "--k01-port",
                str(ports["k01"]),
                "--udp-port",
                str(ports["udp"]),
                "--wol-port",
                str(ports["wol"][0]),
            ]
            process = subprocess.Popen(argv, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            watch(lambda: pj.get("laser") is False, lambda: process.send_signal(signal.SIGINT))
            output, _ = process.communicate(timeout=60)
            self.assertEqual(process.returncode, 3, output)
            restored(self, pj)
            self.assertIn("interrupted", output)
            self.assertNotIn("127.0.0.1", output)


# --- rule 5 ------------------------------------------------------------------------------------------------------


class Rule5WakeOnLanTest(unittest.TestCase):
    def test_rule5_magic_packets_carry_only_the_mac_given(self):
        for fake_mac, given in ((OTHER_MAC, OTHER_MAC), (OTHER_MAC, PLACEHOLDER_MAC)):
            with self.subTest(fake=fake_mac, given=given), fake(mac=fake_mac) as pj:
                result = run(pj, "C7", mac=given)
                self.assertEqual(result.status, 0)
                packet = b"\xff" * 6 + bytes.fromhex(given.replace(":", "")) * 16
                magic = [(a, d) for a, d in result.net.datagrams if d.startswith(b"\xff" * 6)]
                self.assertEqual(len(magic), hwcheck.WOL_BURST * len(pj.ports["wol"]))
                for address, data in magic:
                    self.assertEqual(data, packet)
                    self.assertEqual(address, ("127.0.0.1", pj.ports["wol"][0]))
                verdicts = {e.get("verdict") for e in pj.entries(kind="wol")}
                self.assertEqual(verdicts, {"ignored"} if given == fake_mac else {"other_mac"})
        for key, result in all_runs().items():
            step = hwcheck.STEP_BY_ID[result.step]
            for _, data in result.net.datagrams:
                if data.startswith(b"\xff" * 6):
                    self.assertTrue(step.wol, key)
                    self.assertEqual(data, b"\xff" * 6 + bytes.fromhex(result.pj.mac.replace(":", "")) * 16)

    def test_rule5_no_magic_packet_outside_the_steps_that_say_so(self):
        for key, result in all_runs().items():
            if hwcheck.STEP_BY_ID[result.step].wol:
                continue
            with self.subTest(step=key):
                self.assertEqual(result.pj.count(kind="wol"), 0)
        net = Tripwire()
        target = hwcheck.make_target("127.0.0.1", fake=True, scale=SCALE)  # no --mac
        for step in hwcheck.STEPS:
            if step.wol and step.runnable:
                with self.subTest(step=step.id), tempfile.TemporaryDirectory() as out:
                    options = {"off": step.off[0]} if step.off else {}
                    with self.assertRaises(hwcheck.Refused):
                        hwcheck.run_step(
                            step.id, target, out=out, room_is_free=True, options=options, echo=print, net=net
                        )
        self.assertEqual(net.touched, [])

    def test_rule5_where_the_packets_go(self):
        real = hwcheck.make_target(LAN_HOST, fake=False, mac=PLACEHOLDER_MAC)
        self.assertEqual((real.wol_dest, real.wol_ports), ("255.255.255.255", (9, 7)))
        directed = hwcheck.make_target(LAN_HOST, fake=False, mac=PLACEHOLDER_MAC, wol_broadcast="10.0.2.255")
        self.assertEqual(directed.wol_dest, "10.0.2.255")
        for bad in (LAN_HOST, "127.0.0.1", "224.0.0.1"):
            with self.assertRaises(hwcheck.Refused):
                hwcheck.make_target(LAN_HOST, fake=False, mac=PLACEHOLDER_MAC, wol_broadcast=bad)
        with self.assertRaises(hwcheck.Refused):
            hwcheck.make_target("127.0.0.1", fake=True, wol_broadcast="255.255.255.255")
        loop = hwcheck.make_target("127.0.0.1", fake=True, mac=PLACEHOLDER_MAC, ports={"wol": 4321})
        self.assertEqual((loop.wol_dest, loop.wol_ports), ("127.0.0.1", (4321,)))
        multicast = ":".join(["01", "00", "5e", "00", "53", "01"])  # built here: a MAC outside the documentation range
        for bad in ("ff:ff:ff:ff:ff:ff", multicast, "00:00:00:00:00:00", "00:00:5e:00:53", "x"):
            with self.subTest(mac=bad), self.assertRaises(hwcheck.Refused):
                hwcheck.check_mac(bad)


# --- rule 6 ------------------------------------------------------------------------------------------------------

V23_PJLINK = (
    b"%1POWR 1\r",
    b"%2POWR 1\r",
    b"%1POWR 10\r",
    b"%1POWR 21\r",
    b"%2POWR ?\r",
    b"%2POWR 0\r",
    b"%1SVOL 1\r",
    b"%2SVOL ?\r",
    b"%1INPT 35\r",
    b"%1INPT 3A\r",
    b"%2INPT 1Z\r",
    b"%1INPT 3\r",
    b"#1NAME ?\r",
    b"PJLINK 2\r",
    b"x%1POWR 0\r",
    b"%1NAME ?%1POWR 0\r",
    b"%1POWR 0\r\n",
    b"%1powr 0\r",
    b"%1AVMT 31\r",
    b"%1AVMT 30\r",
    b"%1AVMT 22\r",
    b"%2IRES 1\r",
    b"%2IRES -\r",
    b"%1IRES ?\r",
)
# V23 as amended on 2026-12-03 (V52): the audio frames H30 and H31 send, and only those.
V52_PJLINK = (b"%1AVMT 21\r", b"%1AVMT 20\r")
V52_K01 = (b"k01sP201\r", b"k01sP200\r", b"k01sU009\r")
V23_K01 = (
    b"k01sA000\r",
    b"k01sA001\r",
    b"k01sP050\r",
    b"k01sP202\r",
    b"k01sP2010\r",
    b"k01sQ001\r",
    b"k01sQ000\r",
    b"k01sM@03\r",
    b"k01sM001\r",
    b"k01sH001\r",
    b"k01sC050\r",
    b"k01sG050\r",
    b"k01sB00A\r",
    b"k01sB044\r",
    b"k01sB004\r",
    b"k01sB000\r",
    b"k01sU005\r",
    b"k01sU00A\r",
    b"k01sT001\r",
    b"k01s[000\r",
    b"k01s_050\r",
    b"k01s\\005\r",
    b"k01s]005\r",
    b"k01s^005\r",
    b"K01sU004\r",
)


class Rule6NeverSendTest(unittest.TestCase):
    def test_rule6_no_entry_of_any_step_is_on_v23(self):
        for step in hwcheck.STEPS:
            for name in step.lines:
                self.assertNotIn(hwcheck.PJLINK[name].line, V23_PJLINK)
                self.assertIsNone(hwcheck.pjlink_never_send(hwcheck.PJLINK[name].line))
            for name in step.frames:
                for chunk in hwcheck.K01[name].writes:
                    self.assertNotIn(chunk, V23_K01)
                self.assertIsNone(hwcheck.k01_never_send(hwcheck.K01[name].writes))
        for key, result in all_runs().items():
            for _kind, data in result.net.writes:
                self.assertNotIn(data, V23_PJLINK + V23_K01, key)

    def test_rule6_the_predicates_refuse_every_v23_line(self):
        for line in V23_PJLINK:
            with self.subTest(line=line):
                self.assertIsNotNone(hwcheck.pjlink_never_send(line))
        for frame in V23_K01:
            with self.subTest(frame=frame):
                self.assertIsNotNone(hwcheck.k01_never_send((frame,)))
                self.assertIsNotNone(hwcheck.k01_never_send((frame[:5], frame[5:])))
        self.assertIsNotNone(hwcheck.k01_never_send((b"k01sU008\r", b"k01sA000\r")))
        self.assertIsNotNone(hwcheck.datagram_never_send(b"%2SRCH\r%1POWR 0\r"))

    def test_rule6_the_amended_v23_lets_through_exactly_the_audio_frames(self):
        for line in V52_PJLINK:
            self.assertIsNone(hwcheck.pjlink_never_send(line), line)
        for frame in V52_K01:
            self.assertIsNone(hwcheck.k01_never_send((frame,)), frame)
        # not merged with a forbidden frame, not split over two writes, not in another letter case
        self.assertIsNotNone(hwcheck.k01_never_send((b"k01sP201\rk01sA000\r",)))
        self.assertIsNotNone(hwcheck.k01_never_send((b"k01sP", b"201\r")))
        self.assertIsNotNone(hwcheck.k01_never_send((b"K01sP201\r",)))
        self.assertIsNone(hwcheck.k01_never_send((b"k01sP201\rk01sP200\r",)))  # two known frames in one write
        self.assertIsNone(hwcheck.pjlink_never_send(hwcheck.PJLINK["ires_q"].line))
        for step in hwcheck.STEPS:  # no step sends a frame the amendment does not name
            for name in step.lines:
                if hwcheck.PJLINK[name].line in V52_PJLINK:
                    self.assertIn(step.id, ("C5b",))
            for name in step.frames:
                if hwcheck.K01[name].writes[0] in V52_K01:
                    self.assertIn(step.id, ("C5a", "C5b"))

    def test_rule6_a_table_holding_a_v23_line_does_not_load(self):
        for line in (b"%1POWR 1\r", b"%2SVOL 1\r", b"#1NAME ?\r"):
            bad = dict(hwcheck.PJLINK, bad=hwcheck._pj(line, "absolute", "never"))
            with self.subTest(line=line), self.assertRaises(hwcheck.Refused):
                hwcheck.verify_tables(pjlink=bad)
        for frame in (b"k01sA000\r", b"k01sQ001\r"):
            bad = dict(hwcheck.K01, bad=hwcheck._k01([frame], "key", "ack", "never"))
            with self.subTest(frame=frame), self.assertRaises(hwcheck.Refused):
                hwcheck.verify_tables(k01=bad)

    def test_rule6_the_session_refuses_a_v23_line_at_send_time(self):
        crafted_pj = dict(hwcheck.PJLINK, bad=hwcheck._pj(b"%1POWR 1\r", "absolute", "never"))
        crafted_k01 = dict(hwcheck.K01, bad=hwcheck._k01([b"k01sA000\r"], "key", "ack", "never"))
        step = dataclasses.replace(hwcheck.STEP_BY_ID["C9"], lines=("bad", "inpt_q"), frames=("bad",))
        target = hwcheck.make_target("127.0.0.1", fake=True, scale=SCALE)
        net = Tripwire()
        with (
            mock.patch.object(hwcheck, "PJLINK", crafted_pj),
            mock.patch.object(hwcheck, "K01", crafted_k01),
            tempfile.TemporaryDirectory() as out,
        ):
            transcript = hwcheck.Transcript(out, "t", hwcheck.Redactor(target.host))
            session = hwcheck.Session(step, target, transcript=transcript, echo=lambda _: None, net=net)
            with self.assertRaises(hwcheck.Refused):
                session.pjlink("bad")
            with self.assertRaises(hwcheck.Refused):
                session._k01_send(hwcheck.K01Link(session, None), "bad")
            transcript.close()
        self.assertEqual(net.touched, [])

    def test_rule6_no_settings_frame_in_these_files(self):
        # Every 4660 row written in either file is one this tool sends (`, B, U) or one V23 names by its prefix (A,
        # P, Q, M, H, C to G, T, [, _, backslash, ], ^). The lock, restore-defaults, language, clock and setup-wizard
        # rows have no published frame (08 R1.2): no other row letter appears anywhere in these files.
        rows = {f[4:5] for f in hwcheck.K01_KNOWN} | {p[4:5] for p in hwcheck.K01_NEVER_PREFIXES}
        rows = {r.decode("latin-1") for r in rows}
        self.assertEqual(rows, set("`BU") | set("APQMHCDEFGT[_\\]^"))
        not_a_row = set(" \"',)+.")
        for path in (os.path.join(TOOLS, "hwcheck.py"), os.path.abspath(__file__)):
            with open(path, encoding="utf-8") as handle:
                text = handle.read().replace("\\\\", "\\")
            for match in re.finditer(r"[kK]01[sS](.)", text):
                with self.subTest(path=os.path.basename(path), at=match.start()):
                    self.assertIn(match.group(1), rows | not_a_row, match.group(0))


# --- rule 7 ------------------------------------------------------------------------------------------------------


class Rule7TargetTest(unittest.TestCase):
    def test_rule7_fake_takes_loopback_only(self):
        for host in (LAN_HOST, "192.0.2.7", "0.0.0.0", "localhost", "255.255.255.255", "10.0.2.10"):
            with self.subTest(host=host), self.assertRaises(hwcheck.Refused):
                hwcheck.make_target(host, fake=True)
        self.assertEqual(hwcheck.make_target(OTHER_LOOPBACK, fake=True).host, OTHER_LOOPBACK)

    def test_rule7_a_real_run_refuses_loopback_names_and_other_networks(self):
        for host in ("127.0.0.1", OTHER_LOOPBACK, "localhost", "projector.local", NOT_LOCAL, "224.0.0.1",
                     "10.0.2.255", "0.0.0.0", "255.255.255.255", "::1"):  # fmt: skip
            with self.subTest(host=host), self.assertRaises(hwcheck.Refused):
                hwcheck.make_target(host, fake=False)

    def test_rule7_a_documentation_address_is_a_placeholder_and_never_a_real_target(self):
        net = Tripwire()
        for host in ("192.0.2.7", "198.51.100.7", "203.0.113.9"):
            with self.subTest(host=host):
                with self.assertRaises(hwcheck.Refused):
                    hwcheck.make_target(host, fake=False)
                with self.assertRaises(hwcheck.Refused):
                    hwcheck.make_target(LAN_HOST, fake=False, new_host=host)
                with tempfile.TemporaryDirectory() as out:
                    argv = ["run", "C0", "--host", host, "--out", out, "--room-is-free"]
                    self.assertEqual(hwcheck.main(argv, echo=lambda _: None, net=net), 1)
        self.assertEqual(net.touched, [])

    def test_rule7_a_real_target_is_built_without_contact(self):
        before = list(_ESCAPES)
        target = hwcheck.make_target(LAN_HOST, fake=False, mac=PLACEHOLDER_MAC)
        self.assertEqual(
            (target.pjlink_port, target.k01_port, target.udp_port, target.listen_port, target.scale),
            (4352, 4660, 4352, 4352, 1.0),
        )
        self.assertFalse(target.fake)
        self.assertEqual(_ESCAPES, before)

    def test_rule7_ports_and_the_time_scale_only_with_fake(self):
        with self.assertRaises(hwcheck.Refused):
            hwcheck.make_target(LAN_HOST, fake=False, scale=20)
        with self.assertRaises(hwcheck.Refused):
            hwcheck.make_target(LAN_HOST, fake=False, ports={"pjlink": 4353})
        net = Tripwire()
        with tempfile.TemporaryDirectory() as out:
            for extra in (["--time-scale", "20"], ["--pjlink-port", "4353"], ["--fake"]):
                with self.subTest(extra=extra):
                    argv = ["run", "B1", "--host", LAN_HOST, "--out", out] + extra
                    self.assertEqual(hwcheck.main(argv, echo=lambda _: None, net=net), 1)
            argv = ["run", "B1", "--host", "127.0.0.1", "--out", out]
            self.assertEqual(hwcheck.main(argv, echo=lambda _: None, net=net), 1)
        self.assertEqual(net.touched, [])
        with self.assertRaises(hwcheck.Refused):
            hwcheck.make_target("127.0.0.1", fake=True, scale=hwcheck.MAX_SCALE * 2)

    def test_rule7_this_vms_own_address_is_refused(self):
        probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            _ORIGINAL["connect"](probe, ("192.0.2.7", 9))  # a UDP connect sends nothing: it picks the route
            own = probe.getsockname()[0]
        except OSError:
            own = None
        finally:
            probe.close()
        if not own or not ipaddress.ip_address(own).is_private or ipaddress.ip_address(own).is_loopback:
            self.skipTest("no private address on this machine's default route")
        self.assertTrue(hwcheck.is_own_address(own))
        with self.assertRaises(hwcheck.Refused):
            hwcheck.check_host(own, fake=False)


# --- rule 8 ------------------------------------------------------------------------------------------------------


class Rule8TranscriptTest(unittest.TestCase):
    def test_rule8_written_only_under_out_raw_and_redacted(self):
        with fake(mac=OTHER_MAC) as pj, tempfile.TemporaryDirectory() as base, tempfile.TemporaryDirectory() as cwd:
            out = os.path.join(base, "local", "hwcheck")
            previous = os.getcwd()
            os.chdir(cwd)
            try:
                result = run(pj, "B3", mac=OTHER_MAC, out=out)
            finally:
                os.chdir(previous)
            self.assertEqual(result.status, 0)
            self.assertEqual(os.listdir(cwd), [])
            self.assertEqual(os.listdir(base), ["local"])
            files = sorted(os.listdir(out))
            self.assertEqual(len(files), 2)
            self.assertEqual(stat.S_IMODE(os.stat(out).st_mode), 0o700)
            raw = red = None
            for name in files:
                path = os.path.join(out, name)
                self.assertEqual(stat.S_IMODE(os.stat(path).st_mode), 0o600)
                with open(path, encoding="utf-8") as handle:
                    if name.endswith(".redacted.jsonl"):
                        red = handle.read()
                    else:
                        raw = handle.read()
            self.assertIn("127.0.0.1", raw)
            self.assertIn(OTHER_MAC.upper(), raw)  # the search reply, upper case (08 R2.4)
            self.assertIn(OTHER_MAC, raw)  # --mac as given
            self.assertNotIn("127.0.0.1", red)
            self.assertNotIn(":53:02", red.lower())
            self.assertIn("10.0.2.160", red)
            self.assertIn(PLACEHOLDER_MAC.upper(), red)  # the letter case is kept
            self.assertIn(PLACEHOLDER_MAC, red)
            printed = "\n".join(result.lines)
            self.assertNotIn("127.0.0.1", printed)
            self.assertNotIn(":53:02", printed.lower())

    def test_rule8_out_must_be_named_and_never_a_tracked_folder(self):
        for bad in (None, "", ROOT, os.path.join(ROOT, "docs"), os.path.join(ROOT, "tools", "x")):
            with self.subTest(out=bad), self.assertRaises(hwcheck.Refused):
                hwcheck.check_out_dir(bad)
        self.assertTrue(hwcheck.check_out_dir(os.path.join(ROOT, "build", "hwcheck-not-created")))
        with tempfile.NamedTemporaryFile() as handle, self.assertRaises(hwcheck.Refused):
            hwcheck.check_out_dir(handle.name)
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(hwcheck.main(["run", "B1", "--host", "127.0.0.1", "--fake"], echo=lambda _: None), 2)

    def test_rule8_the_redactor(self):
        redact = hwcheck.Redactor("127.0.0.1", OTHER_MAC)
        text = (
            '{"from": "127.0.0.1:4352", "data": "%2ACKN=00:00:5E:00:53:02", "mac": "00:00:5e:00:53:02", '
            '"other": "00-00-5E-00-53-07", "peer": "10.0.2.170", "vm": "192.0.2.7", "b": "255.255.255.255", '
            '"name": "%1NAME=Example Room\\r", "default": "%1NAME=AWOL\\r"}'
        )
        out = redact(text)
        self.assertIn('"from": "10.0.2.160:4352"', out)
        self.assertIn("%2ACKN=00:00:5E:00:53:01", out)
        self.assertIn('"mac": "00:00:5e:00:53:01"', out)
        self.assertIn('"other": "00-00-5E-00-53-02"', out)
        self.assertIn('"peer": "<address>"', out)
        self.assertIn('"vm": "192.0.2.7"', out)
        self.assertIn("255.255.255.255", out)
        self.assertIn("%1NAME=<name>", out)
        self.assertIn("%1NAME=AWOL", out)
        self.assertNotIn("Example Room", out)


class RealRunHelpersTest(unittest.TestCase):
    """What only a real run uses, checked without the house: ICMP on loopback, the neighbour table's parser."""

    def test_icmp_echo_on_loopback(self):
        result = hwcheck.icmp_echo(hwcheck.Net(), "127.0.0.1", 1.0)
        self.assertTrue(isinstance(result, float) or result == "unavailable", result)

    def test_parse_arp(self):
        text = (
            "IP address       HW type     Flags       HW address            Mask     Device\n"
            "10.0.2.160       0x1         0x2         00:00:5E:00:53:01     *        eth0\n"
            "10.0.2.161       0x1         0x0         00:00:00:00:00:00     *        eth0\n"
        )
        self.assertEqual(hwcheck.parse_arp(text, LAN_HOST), PLACEHOLDER_MAC)
        self.assertIsNone(hwcheck.parse_arp(text, "10.0.2.161"))
        self.assertIsNone(hwcheck.parse_arp(text, "10.0.2.162"))


class ListAndShowTest(unittest.TestCase):
    def test_list_and_show_every_step(self):
        lines = []
        self.assertEqual(hwcheck.main(["list"], echo=lines.append), 0)
        listed = "\n".join(lines)
        for step in hwcheck.STEPS:
            self.assertIn(step.id, listed)
            shown = []
            self.assertEqual(hwcheck.main(["show", step.id], echo=shown.append), 0)
            text = "\n".join(shown)
            self.assertIn(step.visible, text)
            self.assertIn(step.restore, text)
            if not step.runnable:
                self.assertIn(step.why_not, text)
        self.assertEqual(hwcheck.main(["show", "Z9"], echo=lambda _: None), 2)


# --- helpers of the P14 tests -------------------------------------------------------------------------------------


def explain(result, last=10):
    """The last lines a run printed, and why it stopped (the reasons of its stopped, refused and error records): the
    message of an assertion on its status."""
    reasons = []
    with contextlib.suppress(OSError, ValueError):
        reasons = [
            "%s: %s" % (r["op"], r.get("reason"))
            for r in _records(result)
            if r.get("op") in ("stopped", "refused", "error")
        ]
    return "\n".join(reasons + result.lines[-last:])


def findings(result):
    """The findings of a run, by key (the last value of a key that was found more than once)."""
    return {r["key"]: r["value"] for r in _records(result) if r.get("op") == "finding"}


def ops(result, op):
    return [r for r in _records(result) if r.get("op") == op]


def writes_of(result, prefix):
    return [data for _kind, data in result.net.writes if data.startswith(prefix)]


_TRANSCRIPTS = []  # the transcripts of a_session(), closed when the module's tests are done


def a_session(console=None, *, scale=1.0, step="C8"):
    """A Session on a fake target that touches no socket (a Tripwire), for the tests of its own methods."""
    out = tempfile.mkdtemp(prefix="hwcheck-test-")
    target = hwcheck.make_target("127.0.0.1", fake=True, mac=PLACEHOLDER_MAC, scale=scale)
    transcript = hwcheck.Transcript(out, "t", hwcheck.Redactor(target.host))
    _TRANSCRIPTS.append(transcript)
    lines = []
    session = hwcheck.Session(
        hwcheck.STEP_BY_ID[step],
        target,
        transcript=transcript,
        echo=lines.append,
        net=Tripwire(),
        on_owner=lines.append,
        console=console,
    )
    session.lines = lines
    return session


# --- rule 9 ------------------------------------------------------------------------------------------------------


class Rule9IresGateTest(unittest.TestCase):
    def test_rule9_pth1_announces_first_reads_three_times_and_writes_its_verdict_at_once(self):
        with fake() as pj:
            result = run(pj, "C0")
            self.assertEqual(result.status, 0, explain(result, 12))
            records = _records(result)
            first_read = next(i for i, r in enumerate(records) if r.get("op") == "pjlink" and r["name"] == "ires_q")
            told = next(
                i
                for i, r in enumerate(records)
                if r.get("op") == "owner" and "first %2IRES ? read is sent" in r["text"]
            )
            self.assertLess(told, first_read)
            verdicts = [(i, r["value"]) for i, r in enumerate(records) if r.get("key") == "ires_verdict"]
            self.assertEqual(
                [(v["harmless"], v["complete"]) for _i, v in verdicts],
                [(False, False), (True, False), (True, True)],
                "replaced at the start, provisional after the first read, final after the later ones",
            )
            reads = [i for i, r in enumerate(records) if r.get("op") == "pjlink" and r["name"] == "ires_q"]
            self.assertEqual(len(reads), 1 + hwcheck.PTH1_LATER_READS)
            self.assertLess(verdicts[0][0], reads[0], "the old verdict is replaced before anything is read")
            self.assertLess(verdicts[1][0], reads[1], "the verdict is written before the later reads")
            self.assertGreater(verdicts[2][0], reads[2])
            asked = next(i for i, r in enumerate(records) if r.get("op") == "answer" and r["key"] == "watching")
            self.assertLess(asked, reads[0], "the owner says he is at the screen before the first read")
            for name in ("inpt_q", "ires_q"):
                self.assertIn(hwcheck.PJLINK[name].line, [d for _k, d in result.net.writes])
            self.assertEqual({d for _k, d in result.net.writes}, {b"%1INPT ?\r", b"%2IRES ?\r"})
            self.assertEqual(pj.actions(), [])
            self.assertEqual(pj.count(kind="wol"), 0)
            found = findings(result)
            self.assertTrue(found["ires_verdict"]["harmless"])
            self.assertEqual([r["outcome"] for r in found["ires_reads"]], ["replied"] * 3)
            self.assertEqual(found["ires_reads"][0]["ires"]["form"], "pair")  # the fake: 3840 2160
            path = hwcheck.ires_verdict_path(result.out)
            self.assertEqual(stat.S_IMODE(os.stat(path).st_mode), 0o600)
            with open(path, encoding="utf-8") as handle:
                record = json.load(handle)
            self.assertEqual(
                (record["host"], record["fake"], record["harmless"], record["complete"]),
                ("127.0.0.1", True, True, True),
            )
            self.assertIsNotNone(hwcheck.load_ires_verdict(result.out, target_for(pj)))

    def test_rule9_a_banner_stops_the_step_and_nothing_reads_ires_afterwards(self):
        with fake() as pj:
            out = tempfile.mkdtemp(prefix="hwcheck-test-")
            result = run(pj, "C0", out=out, owner=Owner(pj, answers={"drew": "y"}))
            self.assertEqual(result.status, 1)
            self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="IRES ?"), 1)
            verdict = hwcheck.load_ires_verdict(out, target_for(pj))
            self.assertFalse(verdict["harmless"])
            self.assertIn("draw something", verdict["why"])
            self.assertEqual(ops(result, "stopped")[0]["reason"].split(":")[0], "the first IRES read drew something")
            later = run(pj, "C4", out=out)  # C4 reads IRES beside INPT only when the verdict is harmless
            self.assertEqual(later.status, 0)
            self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="IRES ?"), 1)
            self.assertNotIn("h23_ires", findings(later))

    def test_rule9_no_answer_and_a_missing_reply_are_not_harmless(self):
        with fake() as pj:
            result = run(pj, "C0", console=False)  # standard input is not read: the owner cannot be asked
            self.assertEqual(result.status, 1)
            verdict = hwcheck.load_ires_verdict(result.out, target_for(pj))
            self.assertFalse(verdict["harmless"])
            self.assertTrue(verdict["complete"], "a finished judgment: not harmless")
            self.assertIn("not at the screen", verdict["why"])
            self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="IRES ?"), 0, "no read without his word")
        with fake() as pj:
            pj.fault("lose_reply", server="pjlink", match="IRES")
            result = run(pj, "C0")
            self.assertEqual(result.status, 1, explain(result, 8))
            verdict = hwcheck.load_ires_verdict(result.out, target_for(pj))
            self.assertFalse(verdict["harmless"])
            self.assertIn("did not reply", verdict["why"])
        with fake() as pj:  # he is at the screen, but never says whether it drew anything
            result = run(pj, "C0", owner=Owner(pj, answers={"drew": "maybe"}))
            self.assertEqual(result.status, 1)
            self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="IRES ?"), 1)
            self.assertIn("did not answer", hwcheck.load_ires_verdict(result.out, target_for(pj))["why"])

    def test_rule9_pth1_asks_whether_the_owner_is_at_the_screen_before_any_ires_read(self):
        for label, answer in (("no", "n"), ("not understood", "perhaps")):
            with self.subTest(label), fake() as pj:
                owner = Owner(pj, answers={"watching": answer})
                result = run(pj, "C0", owner=owner)
                self.assertEqual(result.status, 1, explain(result, 6))
                self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="IRES ?"), 0)
                self.assertEqual({d for _k, d in result.net.writes}, {b"%1INPT ?\r"})
                verdict = hwcheck.load_ires_verdict(result.out, target_for(pj))
                self.assertEqual((verdict["harmless"], verdict["complete"]), (False, True))
                self.assertIn("watching", "".join(owner.prompts))
                self.assertFalse(any("first %2IRES ? read is sent" in p for p in owner.prompts), "not even announced")
                self.assertEqual(pj.actions(), [])

    def test_rule9_an_earlier_harmless_verdict_does_not_survive_a_c0_that_judges_nothing(self):
        with fake() as pj:
            out = tempfile.mkdtemp(prefix="hwcheck-test-")
            self.assertEqual(run(pj, "C0", out=out).status, 0)
            self.assertTrue(hwcheck.load_ires_verdict(out, target_for(pj))["harmless"])
            result = run(pj, "C0", out=out, owner=Owner(pj, answers={"watching": "n"}))
            self.assertEqual(result.status, 1)
            self.assertFalse(hwcheck.load_ires_verdict(out, target_for(pj))["harmless"])

    def test_rule9_c0_stops_when_the_picture_is_not_an_input_and_sends_nothing_more(self):
        with fake() as pj:
            pj.key("home")
            result = run(pj, "C0")
            self.assertEqual(result.status, 1, explain(result, 6))
            self.assertEqual({d for _k, d in result.net.writes}, {b"%1INPT ?\r"})
            self.assertIn("not an input 31 to 34", ops(result, "stopped")[0]["reason"])
            verdict = hwcheck.load_ires_verdict(result.out, target_for(pj))
            self.assertEqual((verdict["harmless"], verdict["complete"]), (False, True))
            self.assertEqual(findings(result)["input_in_front"], "ERR3")

    def test_rule9_a_c0_that_is_interrupted_leaves_no_permission_behind(self):
        for label, nth in (("after the first read", 1), ("between the later reads", 2)):
            with self.subTest(label), fake() as pj:
                stop = threading.Event()
                seen = []

                def on_write(kind, data, stop=stop, seen=seen, nth=nth):
                    if data == b"%2IRES ?\r":
                        seen.append(data)
                        if len(seen) == nth:
                            stop.set()

                result = run(pj, "C0", interrupt=stop, on_write=on_write)
                self.assertEqual(result.status, 3, explain(result, 8))
                verdict = hwcheck.load_ires_verdict(result.out, target_for(pj))
                self.assertFalse(verdict["complete"])
                later = run(pj, "C4", out=result.out)  # C4 reads IRES beside INPT only on a usable verdict
                self.assertEqual(later.status, 0)
                self.assertNotIn("h23_ires", findings(later))
                self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="IRES ?"), nth)

    def test_rule9_an_answer_typed_before_the_question_is_never_taken(self):
        with fake() as pj:  # nobody is there; the stale lines in the pipe must not stand for his word
            owner = Owner(pj, prefeed=b"watching=y\ndrew=n\ndrew_later=n\n", eof=True, silent=True)
            result = run(pj, "C0", owner=owner)
            self.assertEqual(result.status, 1, explain(result, 8))
            verdict = hwcheck.load_ires_verdict(result.out, target_for(pj))
            self.assertEqual((verdict["harmless"], verdict["complete"]), (False, True))
            self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="IRES ?"), 0)
            self.assertEqual([r["key"] for r in ops(result, "answer_discarded")], ["watching"])
        with fake() as pj:  # he is at the screen now, but a stale drew=n lies in the pipe: only the live answer counts
            owner = Owner(pj, prefeed=b"drew=n\n", answers={"drew": "y"})
            result = run(pj, "C0", owner=owner)
            self.assertEqual(result.status, 1, explain(result, 8))
            self.assertIn("draw something", hwcheck.load_ires_verdict(result.out, target_for(pj))["why"])
            discarded = ops(result, "answer_discarded")
            self.assertEqual([r["key"] for r in discarded], ["drew"])
            self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="IRES ?"), 1)

    def test_rule9_a_later_read_that_fails_makes_the_final_verdict_not_harmless(self):
        with fake() as pj:
            watch(lambda: pj.count(kind="rx", server="pjlink", cmd="IRES ?") >= 1,
                  lambda: pj.fault("lose_reply", server="pjlink", match="IRES"))  # fmt: skip
            result = run(pj, "C0")
            self.assertEqual(result.status, 0)
            verdict = hwcheck.load_ires_verdict(result.out, target_for(pj))
            self.assertFalse(verdict["harmless"])
            self.assertIn("a later read failed", verdict["why"])

    def test_rule9_every_other_step_refuses_an_ires_read_before_a_socket_without_a_harmless_verdict(self):
        target = hwcheck.make_target("127.0.0.1", fake=True, mac=PLACEHOLDER_MAC, scale=SCALE)

        def read_ires(s):
            s.pjlink("ires_q")

        steps = [s for s in hwcheck.STEPS if "ires_q" in s.lines and not s.ires_probe]
        self.assertEqual({s.id for s in steps}, {"C4", "C8", "C9", "C10", "C10b", "C13", "C13b"})
        for step in steps:
            for label in ("no verdict", "harmful", "unfinished", "another host", "a fake's, for a real run", "stale"):
                with self.subTest(step=step.id, verdict=label), tempfile.TemporaryDirectory() as out:
                    if label == "harmful":
                        hwcheck.save_ires_verdict(out, target, False, "test")
                    elif label == "unfinished":  # harmless so far: C0 has not finished
                        hwcheck.save_ires_verdict(out, target, True, "test", complete=False)
                    elif label == "another host":
                        hwcheck.save_ires_verdict(out, hwcheck.make_target(OTHER_LOOPBACK, fake=True), True, "test")
                    elif label == "stale":
                        hwcheck.save_ires_verdict(out, target, True, "test")
                        path = hwcheck.ires_verdict_path(out)
                        with open(path, encoding="utf-8") as handle:
                            record = json.load(handle)
                        record["at"] -= hwcheck.IRES_VERDICT_MAX_AGE_S + 60
                        with open(path, "w", encoding="utf-8") as handle:
                            json.dump(record, handle)
                    elif label == "a fake's, for a real run":
                        hwcheck.save_ires_verdict(out, target, True, "test")
                        real = hwcheck.make_target(LAN_HOST, fake=False, mac=PLACEHOLDER_MAC)
                        net = Tripwire()
                        crafted = dataclasses.replace(step, id="X1", run=read_ires, off=())
                        with mock.patch.object(hwcheck, "STEP_BY_ID", {"X1": crafted}):
                            status, session = hwcheck.run_step(
                                "X1", real, out=out, room_is_free=True, echo=lambda _: None, net=net, lead_s=0
                            )
                        self.assertEqual((status, net.touched, session.sent), (1, [], []))
                        continue
                    net = Tripwire()
                    crafted = dataclasses.replace(step, id="X1", run=read_ires, off=())
                    with mock.patch.object(hwcheck, "STEP_BY_ID", {"X1": crafted}):
                        status, session = hwcheck.run_step(
                            "X1", target, out=out, room_is_free=True, echo=lambda _: None, net=net, lead_s=0
                        )
                    self.assertEqual(status, 1)
                    self.assertEqual((net.touched, session.sent), ([], []))

    def test_rule9_pth1_may_not_read_before_it_has_announced_the_read(self):
        def read_first(s):
            s.pjlink("ires_q")

        crafted = dataclasses.replace(hwcheck.STEP_BY_ID["C0"], id="X1", run=read_first)
        target = hwcheck.make_target("127.0.0.1", fake=True, scale=SCALE)
        net = Tripwire()
        with mock.patch.object(hwcheck, "STEP_BY_ID", {"X1": crafted}), tempfile.TemporaryDirectory() as out:
            status, session = hwcheck.run_step(
                "X1", target, out=out, room_is_free=True, echo=lambda _: None, net=net, lead_s=0
            )
        self.assertEqual((status, net.touched, session.sent), (1, [], []))

    def test_rule9_a_harmless_verdict_lets_c4_the_timelines_and_pth3_read_ires(self):
        with fake() as pj:
            out = tempfile.mkdtemp(prefix="hwcheck-test-")
            self.assertEqual(run(pj, "C0", out=out).status, 0)
            before = pj.count(kind="rx", server="pjlink", cmd="IRES ?")
            c4 = run(pj, "C4", out=out)
            self.assertEqual(c4.status, 0, explain(c4, 8))
            self.assertEqual(sorted(findings(c4)["h23_ires"]), ["32", "33", "34"])  # beside each no-signal screen
            self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="IRES ?"), before + 3)
            self.assertEqual(findings(c4)["h23_ires"]["32"]["form"], "text")  # no signal: `null`, as the unit answered

    def test_rule9_an_ires_line_carries_no_parameter_and_only_part_c_reads_it(self):
        for line in (b"%2IRES 1\r", b"%2IRES -\r", b"%2IRES *\r", b"%1IRES ?\r", b"%2IRES ?x\r"):
            with self.subTest(line=line):
                self.assertIsNotNone(hwcheck.pjlink_never_send(line))
        self.assertIsNone(hwcheck.pjlink_never_send(b"%2IRES ?\r"))
        self.assertFalse(hwcheck.pjlink_acts(b"%2IRES ?\r"))
        b1 = hwcheck.STEP_BY_ID["B1"]
        with self.assertRaises(hwcheck.Refused):
            hwcheck.validate_step(dataclasses.replace(b1, lines=("powr_q", "ires_q")))
        for step in hwcheck.STEPS:
            if "ires_q" in step.lines:
                self.assertEqual(step.part, "C")
        c0 = hwcheck.STEP_BY_ID["C0"]
        self.assertEqual((c0.part, c0.changes, c0.room, c0.wol, c0.frames), ("C", False, True, False, ()))
        with self.assertRaises(hwcheck.Refused):  # PTH1 only reads
            hwcheck.validate_step(dataclasses.replace(c0, changes=True))

    def test_rule9_the_verdict_belongs_to_the_host_the_kind_and_the_hour(self):
        out = tempfile.mkdtemp(prefix="hwcheck-test-")
        fake_target = hwcheck.make_target("127.0.0.1", fake=True, scale=SCALE)
        self.assertIsNone(hwcheck.load_ires_verdict(out, fake_target))
        hwcheck.save_ires_verdict(out, fake_target, True, "test", [{"read": "first"}])
        self.assertTrue(hwcheck.load_ires_verdict(out, fake_target)["harmless"])
        now = time.time()
        self.assertIsNone(hwcheck.load_ires_verdict(out, fake_target, now=now + hwcheck.IRES_VERDICT_MAX_AGE_S + 5))
        self.assertIsNone(hwcheck.load_ires_verdict(out, fake_target, now=now - 3600))  # from the future
        self.assertIsNone(hwcheck.load_ires_verdict(out, hwcheck.make_target(OTHER_LOOPBACK, fake=True)))
        real = hwcheck.make_target(LAN_HOST, fake=False)
        self.assertIsNone(hwcheck.load_ires_verdict(out, real))
        for junk in ("", "not json", "[]", '{"harmless": "yes"}', '{"harmless": true}'):
            with open(hwcheck.ires_verdict_path(out), "w", encoding="utf-8") as handle:
                handle.write(junk)
            self.assertIsNone(hwcheck.load_ires_verdict(out, fake_target), junk)
        # a file written before `complete` existed is an unfinished verdict, and a malformed field is no verdict
        good = {"harmless": True, "host": "127.0.0.1", "fake": True, "at": time.time()}
        for record, expected in ((good, False), (dict(good, complete=True), True), (dict(good, complete=False), False)):
            with open(hwcheck.ires_verdict_path(out), "w", encoding="utf-8") as handle:
                json.dump(record, handle)
            self.assertEqual(hwcheck.load_ires_verdict(out, fake_target)["complete"], expected)
        with open(hwcheck.ires_verdict_path(out), "w", encoding="utf-8") as handle:
            json.dump(dict(good, complete="yes"), handle)
        self.assertIsNone(hwcheck.load_ires_verdict(out, fake_target))
        saved = hwcheck.save_ires_verdict(out, fake_target, True, "test")
        self.assertTrue(saved["complete"], "a verdict is complete unless C0 says it is not finished")


# --- parse_ires --------------------------------------------------------------------------------------------------


class ParseIresTest(unittest.TestCase):
    def parse(self, text):
        return hwcheck.parse_ires({"reply": hwcheck.esc(text.encode()) if text is not None else None})

    def test_the_forms(self):
        pair = self.parse("%2IRES=3840 2160\r")
        self.assertEqual((pair["form"], pair["w"], pair["h"], pair["text"]), ("pair", 3840, 2160, "3840 2160"))
        self.assertEqual(self.parse("%2IRES=1920x1080\r")["form"], "pair")
        rate = self.parse("%2IRES=3840 2160 60\r")
        self.assertEqual((rate["form"], rate["w"], rate["h"], rate["rate"]), ("pair_rate", 3840, 2160, "60"))
        self.assertEqual(self.parse("%2IRES=1920x1080@59.94\r")["rate"], "59.94")
        self.assertEqual(self.parse("%2IRES=3840 2160 60Hz\r")["rate"], "60")
        self.assertEqual(self.parse("%2IRES=\r")["form"], "empty")
        self.assertEqual(self.parse("%2IRES=-\r")["form"], "dash")
        self.assertEqual(self.parse("%2IRES=*\r")["form"], "star")
        self.assertEqual(self.parse("%2IRES=ERR3\r")["form"], "error")
        text = self.parse("%2IRES=No Signal\r")
        self.assertEqual((text["form"], text["text"]), ("text", "No Signal"))
        self.assertEqual(self.parse("%2IRES=HDMI 2 3840x2160 60Hz\r")["form"], "text")  # banner text: not a pair
        self.assertEqual(self.parse("%2IRES=1920 1080 x\r")["form"], "text")

    def test_no_reply_line(self):
        self.assertEqual(self.parse(None), {"form": "none", "text": None})
        self.assertEqual(self.parse("%1INPT=31\r")["form"], "none")
        self.assertEqual(self.parse("%2IRES=3840 2160")["form"], "pair")  # a reply cut before its CR still parses


# --- figures -----------------------------------------------------------------------------------------------------


def a_boot(t_contact=100.0, reads=(), sets=(), landing=None, watch_reads=()):
    """A boot record from short tuples: reads are (seconds after contact, what, answer), sets (seconds after contact,
    code, written, the read-back as (seconds, answer) or None), the landing (seconds, code, index of the set)."""
    boot = hwcheck.new_boot("test", "earliest-set")
    boot["t_contact"] = t_contact
    for after, what, answer in reads:
        boot["reads"].append(
            {
                "what": what,
                "t_start": t_contact + after - 0.1,
                "t": t_contact + after,
                "outcome": "replied" if answer is not None else "silent",
                "answer": answer,
            }  # fmt: skip
        )
    for after, code, written, read in sets:
        entry = {"t": t_contact + after, "code": code, "written": written, "outcome": "replied"}
        if read is not None:
            entry["read"] = {"t": t_contact + read[0], "answer": read[1]}
        boot["sets"].append(entry)
    if landing is not None:
        boot["landing"] = {"t": t_contact + landing[0], "code": landing[1], "set": landing[2]}
    for after, answer in watch_reads:
        boot["watch"].append({"t": t_contact + after, "answer": answer})
    return boot


class FiguresTest(unittest.TestCase):
    def test_a_set_that_lands_at_once(self):
        boot = a_boot(
            reads=[(0.0, "inpt", "ERR3"), (2.6, "inpt", "32"), (4.6, "inpt", "32")],
            sets=[(0.6, "32", True, (2.6, "32"))],
            landing=(2.6, "32", 0),
            watch_reads=[(4.6, "32"), (6.6, "32")],
        )
        figs = hwcheck.figures(boot)
        self.assertEqual(
            figs,
            {"L_s": 0.6, "W_s": 2.0, "sets": 1, "E_s": 4.6, "E_pre_set_s": None, "T_s": 2.0, "R": False,
             "revert_s": None, "reverts": 0, "first_input_s": 2.6, "first_input_pre_set_s": None, "landed": True},
        )  # fmt: skip

    def test_a_late_tv_app_the_first_sets_are_lost(self):
        boot = a_boot(
            reads=[(0.0, "inpt", "ERR3"), (2.5, "inpt", "ERR3"), (8.5, "inpt", "ERR3"), (14.5, "inpt", "32")],
            sets=[(0.5, "32", True, (2.5, "ERR3")), (6.5, "32", True, (8.5, "ERR3")), (12.5, "32", True, (14.5, "32"))],
            landing=(14.5, "32", 2),
        )
        figs = hwcheck.figures(boot)
        self.assertEqual((figs["L_s"], figs["sets"], figs["W_s"], figs["T_s"]), (12.5, 3, 14.0, 2.0))
        self.assertIsNone(figs["E_s"])  # only one answer 31 to 34 so far: not two in a row
        self.assertEqual(figs["first_input_s"], 14.5)
        self.assertTrue(figs["landed"])

    def test_nothing_lands(self):
        boot = a_boot(
            reads=[(0.0, "inpt", "ERR3"), (2.5, "inpt", "ERR3")],
            sets=[(0.5, "32", True, (2.5, "ERR3")), (5.5, "32", True, (7.5, "ERR3"))],
        )
        figs = hwcheck.figures(boot)
        self.assertEqual(
            (figs["L_s"], figs["W_s"], figs["T_s"], figs["R"], figs["landed"]), (None, None, None, None, False)
        )
        self.assertEqual(figs["sets"], 2)

    def test_a_set_that_was_not_written_is_not_a_set_sent(self):
        boot = a_boot(
            reads=[(2.5, "inpt", "32")],
            sets=[(0.5, "32", False, (2.5, "ERR3")), (5.5, "32", True, (7.5, "32"))],
            landing=(7.5, "32", 1),
        )
        figs = hwcheck.figures(boot)
        self.assertEqual((figs["sets"], figs["L_s"], figs["W_s"], figs["T_s"]), (1, 5.5, 2.0, 2.0))

    def test_the_revert_watch(self):
        clean = a_boot(sets=[(0.5, "32", True, (2.5, "32"))], landing=(2.5, "32", 0), watch_reads=[(4.5, "32")])
        self.assertFalse(hwcheck.figures(clean)["R"])
        reverted = a_boot(
            sets=[(0.5, "32", True, (2.5, "32"))],
            landing=(2.5, "32", 0),
            watch_reads=[(4.5, "32"), (6.5, "31"), (8.5, "31"), (10.5, "32"), (12.5, "ERR3")],
        )
        figs = hwcheck.figures(reverted)
        self.assertTrue(figs["R"])
        self.assertEqual(figs["reverts"], 3)
        self.assertEqual(figs["revert_s"], 10.0)  # the latest differing read, counted from the landing
        silent = a_boot(sets=[(0.5, "32", True, (2.5, "32"))], landing=(2.5, "32", 0), watch_reads=[(4.5, None)])
        self.assertFalse(hwcheck.figures(silent)["R"])  # a missing answer is not an input

    def test_e_counts_consecutive_answers_and_skips_missing_ones(self):
        boot = a_boot(reads=[(0.0, "inpt", "31"), (2.0, "inpt", "ERR3"), (4.0, "inpt", "31"), (6.0, "inpt", "31")])
        self.assertEqual(hwcheck.figures(boot)["E_s"], 6.0)
        boot = a_boot(reads=[(0.0, "inpt", "31"), (2.0, "inpt", None), (4.0, "inpt", "31")])
        self.assertEqual(hwcheck.figures(boot)["E_s"], 4.0)
        boot = a_boot(reads=[(0.0, "inpt", "31"), (2.0, "inpt", "0"), (4.0, "inpt", "31")])
        self.assertIsNone(hwcheck.figures(boot)["E_s"])  # 0 is no source of the four
        boot = a_boot(reads=[(0.0, "avmt", "10"), (1.0, "ires", {"form": "pair"}), (2.0, "inpt", "32")])
        self.assertIsNone(hwcheck.figures(boot)["E_s"])  # other reads are not INPT answers
        self.assertEqual(hwcheck.figures(boot)["first_input_s"], 2.0)

    def test_e_before_the_first_set_is_counted_apart_because_the_tools_own_set_shows_an_input(self):
        # an earliest-set boot: ERR3 at the contact, the tool's set at 0.6, its read-back 32, then the revert watch's
        # reads: E counts those, and so is at least L by construction; E_pre_set_s is None: the projector itself
        # showed no input before the set
        boot = a_boot(
            reads=[(0.0, "inpt", "ERR3"), (2.6, "inpt", "32"), (4.6, "inpt", "32")],
            sets=[(0.6, "32", True, (2.6, "32"))],
            landing=(2.6, "32", 0),
        )
        figs = hwcheck.figures(boot)
        self.assertEqual((figs["E_s"], figs["E_pre_set_s"]), (4.6, None))
        self.assertEqual((figs["first_input_s"], figs["first_input_pre_set_s"]), (2.6, None))
        self.assertGreaterEqual(figs["E_s"], figs["L_s"], "E >= L whatever the projector did")
        # the projector showed two inputs before the set: the pure figure is the same as E
        boot = a_boot(
            reads=[(0.0, "inpt", "31"), (2.0, "inpt", "31"), (4.6, "inpt", "32")],
            sets=[(3.0, "32", True, (4.6, "32"))],
            landing=(4.6, "32", 0),
        )
        figs = hwcheck.figures(boot)
        self.assertEqual((figs["E_s"], figs["E_pre_set_s"], figs["first_input_pre_set_s"]), (2.0, 2.0, 0.0))
        # a streak that needs the tool's own set (one answer before it, one after) is not pure
        boot = a_boot(
            reads=[(0.0, "inpt", "31"), (3.0, "inpt", "32")],
            sets=[(1.0, "32", True, (3.0, "32"))],
            landing=(3.0, "32", 0),
        )
        figs = hwcheck.figures(boot)
        self.assertEqual((figs["E_s"], figs["E_pre_set_s"], figs["first_input_pre_set_s"]), (3.0, None, 0.0))
        # a break before the set resets the pure streak; the later ones are not counted
        boot = a_boot(
            reads=[(0.0, "inpt", "31"), (1.0, "inpt", "ERR3"), (2.0, "inpt", "31"), (6.0, "inpt", "31")],
            sets=[(4.0, "32", True, (5.0, "ERR3"))],
        )
        figs = hwcheck.figures(boot)
        self.assertEqual((figs["E_s"], figs["E_pre_set_s"]), (6.0, None))
        # no set written (or none sent): every read ended before it, and the two figures agree
        boot = a_boot(reads=[(0.0, "inpt", "ERR3"), (2.0, "inpt", "31"), (4.0, "inpt", "31")])
        figs = hwcheck.figures(boot)
        self.assertEqual((figs["E_s"], figs["E_pre_set_s"]), (4.0, 4.0))
        boot = a_boot(reads=[(0.0, "inpt", "ERR3"), (2.0, "inpt", "31"), (4.0, "inpt", "31")],
                      sets=[(1.0, "32", False, None)])  # fmt: skip
        self.assertEqual(hwcheck.figures(boot)["E_pre_set_s"], 4.0)
        self.assertIn("E_pre_set_s", hwcheck.figures.__doc__)  # the analysis is told which figure to read

    def test_without_a_contact_there_is_nothing_to_count_from(self):
        boot = a_boot(sets=[(0.5, "32", True, (2.5, "32"))], landing=(2.5, "32", 0))
        boot["t_contact"] = None
        figs = hwcheck.figures(boot)
        self.assertEqual((figs["L_s"], figs["E_s"], figs["W_s"], figs["landed"]), (None, None, None, False))
        self.assertEqual((figs["E_pre_set_s"], figs["first_input_pre_set_s"]), (None, None))
        self.assertEqual(figs["sets"], 1)


# --- rule 10 -----------------------------------------------------------------------------------------------------


class Rule10OwnerInputTest(unittest.TestCase):
    def console(self):
        read_fd, write_fd = os.pipe()
        self.addCleanup(lambda: [os.close(fd) for fd in (read_fd, write_fd) if _open(fd)])
        return hwcheck.Console(read_fd), write_fd

    def test_rule10_a_mark_is_stamped_the_moment_its_key_arrives_on_the_clock_of_the_reads(self):
        console, w = self.console()
        s = a_session(console)
        console.start(s.now)
        self.addCleanup(console.close)
        self.assertIsNone(s.owner_mark("picture visible"))  # the first call arms it and tells the owner which key
        self.assertTrue(any("[mark: p]" in line for line in s.lines))
        time.sleep(0.3)  # a long read: the stamp must not wait for the next one
        before = s.now()
        os.write(w, b"p")
        deadline = time.monotonic() + 3
        while s.owner_mark("picture visible") is None and time.monotonic() < deadline:
            time.sleep(0.005)
        after = s.now()
        stamp = s.owner_mark("picture visible")
        self.assertIsNotNone(stamp)
        self.assertGreaterEqual(stamp, before)
        self.assertLessEqual(stamp, before + 0.25, "the stamp is taken when the key arrives, not when it is read")
        self.assertLessEqual(stamp, after)
        time.sleep(0.05)
        os.write(w, b"p\np")  # the first press wins; the later ones are counted
        time.sleep(0.2)
        self.assertEqual(s.owner_mark("picture visible"), stamp)
        self.assertEqual(console.stamp("picture visible")["presses"], 3)
        os.write(w, b"lx")  # a key that no armed mark names does nothing
        time.sleep(0.1)
        self.assertIsNone(s.owner_mark("laser lit"))
        marks = s.collect_marks(("picture visible", "laser lit"))
        self.assertEqual(marks, {"picture visible": stamp, "laser lit": None})
        events = _events(s)
        mark = next(e for e in events if e["op"] == "mark" and e["label"] == "picture visible")
        self.assertEqual((mark["stamp_s"], mark["presses"], mark["key"]), (round(stamp, 3), 3, "p"))
        self.assertGreaterEqual(mark["t_s"], mark["stamp_s"])  # recorded at collection, stamped at the press
        self.assertEqual(console.marks_armed(), [])  # collected marks are disarmed for the next cycle
        os.write(w, b"p")
        time.sleep(0.1)
        self.assertEqual(console.stamp("picture visible")["presses"], 3)

    def test_rule10_the_marks_are_a_closed_set(self):
        console, _w = self.console()
        s = a_session(console)
        for label in ("banner", "", "Picture Visible"):
            with self.assertRaises(hwcheck.Refused):
                s.owner_mark(label)
        self.assertEqual(sorted(hwcheck.MARK_KEYS.values()), sorted(set(hwcheck.MARK_KEYS.values())))  # one key each
        self.assertEqual(hwcheck.MARK_KEYS["picture visible"], "p")
        self.assertEqual(hwcheck.MARK_KEYS["laser lit"], "l")

    def test_rule10_answers_are_key_value_lines_or_a_bare_value_and_an_early_one_only_when_asked_for(self):
        console, w = self.console()
        s = a_session(console, scale=100.0)
        console.start(s.now)
        self.addCleanup(console.close)
        os.write(w, b"Volume0=20\r\ncec= off \n")  # before the question: kept for fresh=False; the key's case is free
        self.assertTrue(_wait_for(lambda: _waiting(console) == 2))
        self.assertEqual(s.ask("volume0", "read the volume", parse=hwcheck.parse_level, fresh=False), 20)
        self.assertEqual(s.ask("cec", "system audio?", parse=hwcheck.parse_choice("on", "off"), fresh=False), "off")
        threading.Timer(0.1, os.write, [w, b"37\n"]).start()  # a bare value answers the question being asked
        self.assertEqual(s.ask("volume1", "again", parse=hwcheck.parse_level), 37)
        os.write(w, b"volume5=banana\n")
        self.assertTrue(_wait_for(lambda: _waiting(console) == 1))
        self.assertIsNone(s.ask("volume5", "five", parse=hwcheck.parse_level, fresh=False))  # not understood
        recorded = [e for e in _events(s) if e["op"] == "answer" and e["key"] == "volume5"]
        self.assertEqual((recorded[0].get("value"), recorded[0]["raw"]), (None, "banana"))
        os.write(w, b"volumf\x7f\x7fme7=20 %\n")  # a backspace takes back the last character typed
        self.assertTrue(_wait_for(lambda: _waiting(console) == 1))
        self.assertEqual(s.ask("volume7", "seven", parse=hwcheck.parse_level, fresh=False), 20)
        os.write(w, b"volume7=20 %\n")
        self.assertTrue(_wait_for(lambda: _waiting(console) == 1))
        self.assertEqual(s.ask("volume7", "seven", parse=hwcheck.parse_level, fresh=False), 20)  # a % is dropped
        os.write(w, b"volume6=101\n")
        self.assertTrue(_wait_for(lambda: _waiting(console) == 1))
        self.assertIsNone(s.ask("volume6", "six", parse=hwcheck.parse_level, fresh=False))  # outside 0 to 100
        os.write(w, b"nobody asked this\n")
        self.assertTrue(_wait_for(lambda: console.unused == ["nobody asked this"]))

    def test_rule10_an_answer_typed_before_its_question_is_dropped_and_recorded(self):
        console, w = self.console()
        s = a_session(console)
        console.start(s.now)
        self.addCleanup(console.close)
        os.write(w, b"drew=n\n")
        self.assertTrue(_wait_for(lambda: _waiting(console) == 1))
        os.close(w)  # no live answer will come: the question ends at the end of input
        self.assertTrue(_wait_for(lambda: console.eof))
        self.assertIsNone(s.ask("drew", "did it draw anything?", parse=hwcheck.parse_yes_no))
        discarded = [e for e in _events(s) if e["op"] == "answer_discarded"]
        self.assertEqual([(e["key"], e["raw"]) for e in discarded], [("drew", "n")])
        self.assertEqual(_waiting(console), 0)
        # the same line is the live answer when it arrives after the prompt (a simulated owner on_owner)
        console2, w2 = self.console()
        s2 = a_session(console2)
        console2.start(s2.now)
        self.addCleanup(console2.close)
        s2.on_owner = lambda text: os.write(w2, b"drew=y\n")
        self.assertTrue(s2.ask("drew", "did it draw anything?", parse=hwcheck.parse_yes_no))

    def test_rule10_a_prompt_that_could_not_be_delivered_leaves_no_question_pending(self):
        console, w = self.console()
        s = a_session(console)
        console.start(s.now)
        self.addCleanup(console.close)

        def broken(text):
            raise BrokenPipeError("the relay is gone")

        s.on_owner = broken
        with self.assertRaises(BrokenPipeError):
            s.ask("drew", "did it draw anything?", parse=hwcheck.parse_yes_no)
        os.write(w, b"n\n")  # a bare line: it answers nothing, because no question is pending
        self.assertTrue(_wait_for(lambda: console.unused == ["n"]))
        self.assertEqual(_waiting(console), 0)

    def test_rule10_what_the_owner_says_in_words_is_a_length_and_a_hash_in_the_redacted_copy(self):
        with fake() as pj:
            words = "muted in the Example Room"
            result = run(pj, "C5b", owner=Owner(pj, answers={"h31_muted": words}))
            self.assertEqual(result.status, 0, explain(result, 8))
            with open(result.session.transcript.raw_path, encoding="utf-8") as handle:
                raw = handle.read()
            with open(result.session.transcript.redacted_path, encoding="utf-8") as handle:
                red = handle.read()
            self.assertIn(words, raw)
            self.assertNotIn(words, red)
            self.assertNotIn("Example Room", "\n".join(result.lines), "nor on the screen")
            records = [json.loads(line) for line in red.splitlines()]
            answer = next(r for r in records if r.get("op") == "answer" and r.get("key") == "h31_muted")
            self.assertEqual(answer["value"]["chars"], len(words))
            self.assertEqual(len(answer["value"]["sha256_8"]), 8)
            self.assertEqual(answer["raw"], answer["value"])
            finding = next(r for r in records if r.get("key") == "h31")
            self.assertEqual(finding["value"]["owner_21"], answer["value"])
            end = records[-1]
            self.assertEqual(end["findings"]["h31"]["owner_21"], answer["value"])
            self.assertEqual(hwcheck._scrub({"a": hwcheck.Words("x")})["a"]["chars"], 1)
            self.assertEqual(hwcheck._scrub({"a": "x", "b": [1, ("y",)]}), {"a": "x", "b": [1, ["y"]]})
        with fake() as pj:  # the other answers are short tokens and stay readable in the redacted copy
            result = run(pj, "C0")
            with open(result.session.transcript.redacted_path, encoding="utf-8") as handle:
                records = [json.loads(line) for line in handle]
            watching = next(r for r in records if r.get("op") == "answer" and r.get("key") == "watching")
            self.assertEqual((watching["value"], watching["raw"]), (True, "y"))

    def test_rule10_an_end_of_input_answers_none_at_once_and_without_a_console_nothing_is_read(self):
        console, w = self.console()
        s = a_session(console)
        console.start(s.now)
        self.addCleanup(console.close)
        os.close(w)
        started = time.monotonic()
        self.assertIsNone(s.ask("cec", "system audio?", parse=hwcheck.parse_choice("on", "off"), wait_s=600))
        self.assertLess(time.monotonic() - started, 3.0)
        self.assertTrue(console.eof)
        bare = a_session(None)
        self.assertIsNone(bare.ask("cec", "system audio?", parse=hwcheck.parse_choice("on", "off")))
        self.assertIsNone(bare.owner_mark("laser lit"))
        self.assertEqual(bare.collect_marks(("laser lit",)), {"laser lit": None})
        self.assertTrue(any(e["op"] == "answer" and e.get("value") is None for e in _events(bare)))
        closed = hwcheck.Console(None)
        self.assertTrue(closed.eof)

    def test_rule10_a_question_while_marks_are_armed_is_refused(self):
        console, _w = self.console()
        s = a_session(console)
        s.owner_mark("laser lit")
        with self.assertRaises(hwcheck.Refused):
            s.ask("cec", "system audio?")

    def test_rule10_a_terminal_works_like_a_pipe(self):
        master, slave = pty.openpty()
        self.addCleanup(lambda: [os.close(fd) for fd in (master, slave) if _open(fd)])
        console = hwcheck.Console(slave)
        s = a_session(console)
        console.start(s.now)
        self.addCleanup(console.close)
        s.owner_mark("laser lit")
        os.write(master, b"l\n")
        deadline = time.monotonic() + 3
        while s.owner_mark("laser lit") is None and time.monotonic() < deadline:
            time.sleep(0.01)
        self.assertIsNotNone(s.owner_mark("laser lit"))

    def test_rule10_a_step_that_needs_an_answer_goes_no_further_without_it(self):
        cases = {
            "no console": dict(console=False),
            "system audio on": dict(owner=lambda pj: Owner(pj, answers={"cec": "on"})),
            "system audio not understood": dict(owner=lambda pj: Owner(pj, answers={"cec": "maybe"})),
            "the volume not read": dict(owner=lambda pj: Owner(pj, answers={"volume0": "loud"})),
        }
        for label, options in cases.items():
            with self.subTest(label), fake() as pj:
                owner = options["owner"](pj) if "owner" in options else None
                result = run(pj, "C5a", owner=owner, console=options.get("console", True))
                self.assertEqual(result.status, 1, explain(result, 6))
                self.assertEqual(pj.count(kind="rx", server="k01"), 0, "no 4660 frame was sent")
                self.assertEqual({d for _k, d in result.net.writes}, {b"%1INPT ?\r"})
                self.assertEqual(pj.actions(), [])
                restored(self, pj)
        with fake() as pj:
            result = run(pj, "C5a", console=False)
            self.assertIn("nothing was changed", ops(result, "stopped")[0]["reason"].replace("Nothing", "nothing"))
            self.assertIn("no console", json.dumps(ops(result, "answer")))


def _waiting(console):
    """How many answers the console holds that no question has taken."""
    with console._cond:
        return len(console._answers)


def _wait_for(condition, timeout=5.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if condition():
            return True
        time.sleep(0.005)
    return condition()


def _open(fd):
    try:
        os.fstat(fd)
        return True
    except OSError:
        return False


def _events(session):
    with open(session.transcript.raw_path, encoding="utf-8") as handle:
        return [json.loads(line) for line in handle]


# --- PTH2's timeline and the four boots --------------------------------------------------------------------------


# The slow runs below are waits at a time scale; they start together, once, and the tests read their records.
_SCENARIOS = {}
_SCENARIO_STACKS = []
_SCENARIO_LOCK = threading.Lock()


def _fake_run(step, fake_options, run_options, *, then=None, hook=None, owner_kwargs=None):
    """One scenario: a fake started with `fake_options`, `step` run against it with `run_options`; the fake stays up
    (its log is asserted on) until the module's tests are done. `then` runs a second step on the same fake and out
    directory: (step, run_options). `hook` is the simulated owner's extra reaction to a prompt."""
    stack = contextlib.ExitStack()
    pj = stack.enter_context(fake(**fake_options))
    out = tempfile.mkdtemp(prefix="hwcheck-test-")
    if then is not None:
        first = run(pj, step, out=out, **run_options)
        if first.status != 0:
            raise AssertionError("%s: %d\n%s" % (step, first.status, explain(first, 8)))
        step, run_options = then
    if hook is not None or owner_kwargs:
        run_options = dict(run_options, owner=Owner(pj, hook=hook, **(owner_kwargs or {})))
    result = run(pj, step, out=out, **run_options)
    result.stack = stack
    return result


def _home_when_away(owner, text):
    if "AWAY" in text:
        owner.pj.key("home")  # the Android home: INPT ? answers ERR3 until a set brings the input back


def _scenario_table():
    late = {"timing.resume.picture_s": 20, "switches.input.from_android": "ignored"}
    # The measured timeline (the default profile) has the picture at 31 s and PJLink's first answer at 42 s, so the
    # owner's marks come after the picture and no set is lost; the scenarios that need PJLink to answer first (a
    # late picture, marks stamped as the picture shows, a wake that fails) run on the first design's quick timeline.
    quick = dict(scale=50.0, profile="round_timing")
    half = dict(scale=50.0)
    slow = dict(scale=25.0)  # PTH3's clocks are polled every half second of the projector's time: 12 ms of real time
    return {
        "c8": lambda: _fake_run("C8", half, half),
        "c9": lambda: _fake_run("C9", quick, half),
        "c10_ires": lambda: _fake_run("C0", half, half, then=("C10", half)),
        "c13_late": lambda: _fake_run(
            "C13",
            dict(scale=50.0, profile="round_timing", set=late),
            dict(options={"off": "standby"}, scale=50.0, rng=random.Random(5)),
        ),
        # the measured timeline itself (the default profile): the first answer already reads the Default Source, so
        # the earliest set lands at once, as PTH2's four boots did on the unit (L 0 s, W 2.3 s, no revert)
        "c13_measured": lambda: _fake_run(
            "C13", dict(scale=50.0), dict(options={"off": "standby"}, scale=50.0, rng=random.Random(5))
        ),
        "c10b_cold": lambda: _fake_run(
            "C10b", dict(scale=50.0, set={"switches.wol.from_off": True}), dict(scale=50.0, rng=random.Random(3))
        ),
        "c10b_remote": lambda: _fake_run(
            "C10b", dict(scale=50.0, set={"switches.wol.from_off": False}), dict(scale=50.0, rng=random.Random(3))
        ),
        "pth3_plain": lambda: _fake_run("C13b", slow, slow),
        "pth3_home": lambda: _fake_run("C13b", slow, slow, hook=_home_when_away),
        # the owner presses b 25 s (of the projector's time) after the prompt: the relay's lag
        "pth3_late_b": lambda: _fake_run("C13b", slow, slow, hook=_home_when_away, owner_kwargs={"back_delay": 1.0}),
        "pth3_no_console": lambda: _fake_run("C13b", slow, dict(scale=25.0, console=False)),
        "pth3_no_key": lambda: _fake_run("C13b", slow, slow, owner_kwargs={"press_marks": False}),
        "pth3_ires": lambda: _fake_run("C0", slow, slow, then=("C13b", slow)),
        "afh1": lambda: _fake_run("C12b", dict(scale=100.0), dict(scale=100.0)),
    }


def scenario(name):
    """The Run of a named scenario (they all start together on the first call, in as many threads as there are)."""
    with _SCENARIO_LOCK:
        if not _SCENARIOS:
            table = _scenario_table()

            def one(item):
                key, make = item
                try:
                    return key, make()
                except BaseException as error:  # reported by the test that reads it
                    return key, error

            with concurrent.futures.ThreadPoolExecutor(max_workers=len(table)) as pool:
                for key, outcome in pool.map(one, table.items()):
                    _SCENARIOS[key] = outcome
                    if not isinstance(outcome, BaseException):
                        _SCENARIO_STACKS.append(outcome.stack)
    outcome = _SCENARIOS[name]
    if isinstance(outcome, BaseException):
        raise outcome
    return outcome


class VirtualClock:
    """Time that moves only when the code under test waits: a deterministic stand-in for Session.now and wait."""

    def __init__(self, start=1000.0):
        self.t = start

    def now(self):
        return self.t

    def wait_until(self, t):
        self.t = max(self.t, t)

    def wait(self, seconds, note=None):
        self.t += seconds


def a_virtual_session(*, ires=False, step="C8"):
    """A Session whose clock and waits are virtual (it touches no socket), and its clock."""
    session = a_session(step=step)
    clock = VirtualClock()
    session.now, session.wait_until, session.wait = clock.now, clock.wait_until, clock.wait
    if ires:
        session.ires = {"harmless": True, "complete": True}
    return session, clock


def on_the_grid(test, due, grid):
    """`due` (rounded to the transcript's milliseconds) is one of the planned times."""
    test.assertTrue(any(abs(due - planned) < 0.0006 for planned in grid), "%r is not on %r" % (due, grid[:4]))


class TimelineTest(unittest.TestCase):
    def test_the_plan_is_a_grid_on_the_contacts_clock(self):
        plan = hwcheck.timeline_plan(100.0)
        self.assertEqual(plan["inpt"], [100.0 + 2 * k for k in range(1, 31)])  # the contact read is the first sample
        self.assertEqual(plan["avmt"], [100.0 + 10 * k for k in range(0, 7)])
        self.assertEqual(sorted(plan), ["avmt", "inpt"], "nothing else without a verdict and without the ports")
        plan = hwcheck.timeline_plan(100.0, ires=True, ports=True)
        self.assertEqual(plan["ires"], [100.0 + 5 * k for k in range(0, 13)])
        self.assertEqual(plan["ports"], [100.0 + 5 * k for k in range(1, 13)])  # H7's own cadence
        self.assertEqual(hwcheck.timeline_plan(0.0, 10.0)["inpt"], [2.0, 4.0, 6.0, 8.0, 10.0])

    def test_instant_reads_happen_exactly_on_every_due_time_in_the_order_of_the_dues(self):
        s, clock = a_virtual_session(ires=True)
        boot = hwcheck.new_boot("t", "observation")
        boot["t_contact"] = t0 = clock.now()
        reads = []

        def instant(session, b, what, due=None):
            reads.append((what, due, session.now()))

        with mock.patch.object(hwcheck, "timed_read", instant):
            self.assertIs(hwcheck.timeline(s, boot), boot)
        plan = hwcheck.timeline_plan(t0, ires=True)
        for kind in ("inpt", "avmt", "ires"):
            self.assertEqual([d for what, d, _ in reads if what == kind], plan[kind], kind)
        self.assertTrue(all(abs(now - due) < 1e-9 for _w, due, now in reads), "no read early, none late")
        dues = [d for _w, d, _n in reads]
        self.assertEqual(dues, sorted(dues))
        self.assertEqual(len(reads), 30 + 7 + 13)
        self.assertEqual(clock.now() - t0, 60.0)

    def test_the_ports_are_timed_on_the_5_s_cadence_until_each_has_answered(self):
        s, clock = a_virtual_session()
        boot = hwcheck.new_boot("t", "observation")
        boot["t_contact"] = t0 = clock.now()
        looks = []

        def late(session, b):
            looks.append(round(session.now() - t0, 3))
            return len(looks) == 3  # the third look finds both answering

        with (
            mock.patch.object(hwcheck, "timed_read", lambda *a, **k: None),
            mock.patch.object(hwcheck, "late_ports", late),
        ):
            hwcheck.timeline(s, boot, probes=True)
            self.assertEqual(looks, [5.0, 10.0, 15.0], "then nothing more is timed")
            looks.clear()
            hwcheck.timeline(s, boot, probes=False)
            self.assertEqual(looks, [], "C0, C13 and the others time no port")

    def test_c8_after_the_wake_the_timeline_reads_inpt_and_avmt_on_its_schedule_and_nothing_else(self):
        result = scenario("c8")
        pj = result.pj
        self.assertEqual(result.status, 0, explain(result, 10))
        records = _records(result)
        start = next(i for i, r in enumerate(records) if r.get("key") == "wake")
        stop = next(i for i, r in enumerate(records) if r.get("key") == "boot_h7_remote")
        lines = [r["line"] for r in records[start:stop] if r.get("op") == "pjlink"]
        self.assertTrue(lines)
        self.assertEqual({line for line in lines}, {"%1INPT ?\\r", "%1AVMT ?\\r"})  # no IRES: no verdict yet
        self.assertEqual(writes_of(result, b"k01"), [])
        boot = findings(result)["boot_h7_remote"]
        t0 = boot["t_contact"]
        plan = hwcheck.timeline_plan(t0)
        scheduled = [r for r in boot["reads"] if "due" in r]
        self.assertTrue(scheduled)
        for r in scheduled:
            on_the_grid(self, r["due"], plan[r["what"]])
            self.assertGreaterEqual(r["t_start"], r["due"] - 0.002, "a read never starts before its tick")
        self.assertLessEqual(max(r["due"] for r in scheduled), t0 + hwcheck.TIMELINE_S + 0.001)
        inpt = [r for r in scheduled if r["what"] == "inpt"]
        avmt = [r for r in scheduled if r["what"] == "avmt"]
        self.assertGreaterEqual(len(inpt), 5)  # a slow read may skip ticks; the window is still read to its end
        self.assertGreaterEqual(max(r["due"] for r in inpt), t0 + 30)
        self.assertGreaterEqual(len(avmt), 3)
        self.assertTrue(all(r["outcome"] == "replied" for r in avmt))
        self.assertIn("first", boot)
        figs = findings(result)["figures_h7_remote"]
        self.assertIsNotNone(figs["E_s"])
        restored(self, pj)

    def test_the_owner_marks_are_stamped_on_the_clock_of_the_reads(self):
        result = scenario("c9")
        self.assertEqual(result.status, 0, explain(result, 10))
        boot = findings(result)["boot_h7_standby"]
        picture, laser = boot["marks"]["picture visible"], boot["marks"]["laser lit"]
        self.assertIsNotNone(picture)
        self.assertIsNotNone(laser)
        # the fake shows its picture 5 s after the packet that woke it (timing.resume.picture_s)
        self.assertGreater(picture - boot["t_wake"], 4.0)
        self.assertLess(picture - boot["t_wake"], 30.0)
        self.assertGreater(picture, boot["t_wake"])
        marks = {e["label"]: e for e in ops(result, "mark")}
        self.assertEqual(marks["picture visible"]["stamp_s"], round(picture, 3))
        self.assertTrue(
            min(r["t_start"] for r in boot["reads"]) <= picture <= max(r["t"] for r in boot["reads"]),
            "the stamp lies inside the timeline of reads",
        )

    def test_with_a_harmless_verdict_the_timeline_reads_ires_on_the_5_s_schedule(self):
        result = scenario("c10_ires")
        self.assertEqual(result.status, 0, explain(result, 10))
        boot = findings(result)["boot_h7_shutdown"]
        t0 = boot["t_contact"]
        ires = [r for r in boot["reads"] if r["what"] == "ires"]
        self.assertGreaterEqual(len(ires), 3)  # 13 are due: one every 5 s for 60 s
        self.assertLessEqual(len(ires), 13)
        plan = hwcheck.timeline_plan(t0, ires=True)
        for r in ires:
            on_the_grid(self, r["due"], plan["ires"])
            self.assertGreaterEqual(r["t_start"], r["due"] - 0.002)
        self.assertTrue(all(r["outcome"] == "replied" for r in ires))
        self.assertTrue(all(r["answer"]["form"] in ("pair", "error") for r in ires))
        self.assertGreaterEqual(max(r["due"] for r in ires), t0 + 30)

    def test_a_slow_read_skips_the_ticks_it_covered_and_the_schedule_is_the_contacts(self):
        s, clock = a_virtual_session()
        boot = hwcheck.new_boot("t", "observation")
        boot["t_contact"] = t0 = clock.now()
        calls = []

        def slow_read(session, b, what, due=None):
            calls.append((what, round(due - t0, 3), round(session.now() - t0, 3)))
            session.wait(3.0 if what == "inpt" else 0.1)  # an INPT read that takes 3 s: it covers the next tick

        with mock.patch.object(hwcheck, "timed_read", slow_read):
            hwcheck.timeline(s, boot, duration=20.0)
        inpt = [(due, started) for what, due, started in calls if what == "inpt"]
        avmt = [(due, started) for what, due, started in calls if what == "avmt"]
        self.assertEqual([due for due, _ in inpt], [2.0, 6.0, 10.0, 14.0, 18.0])  # every second tick was covered
        self.assertEqual([due for due, _ in avmt], [0.0, 10.0, 20.0])  # AVMT ? is first read at the contact
        self.assertTrue(all(started >= due for due, started in inpt + avmt))
        self.assertEqual(
            dict((due, started) for due, started in inpt)[6.0], 6.0, "the contact's grid, not the last read's end"
        )

    def test_without_a_contact_the_timeline_reads_nothing(self):
        s = a_session()
        boot = hwcheck.new_boot("t", "observation")
        with mock.patch.object(hwcheck, "timed_read", side_effect=AssertionError("a read")):
            self.assertIs(hwcheck.timeline(s, boot), boot)


class C13Test(unittest.TestCase):
    def test_four_boots_in_fake_time_with_a_late_picture_and_lost_sets(self):
        result = scenario("c13_late")
        pj = result.pj
        self.assertEqual(result.status, 0, explain(result, 12))
        restored(self, pj)
        cycles = findings(result)["h25"]
        self.assertEqual([c["cycle"] for c in cycles], ["1", "2a", "2b", "2c"])
        self.assertEqual([c["kind"] for c in cycles], ["observation"] + ["earliest-set"] * 3)
        self.assertEqual(cycles[1]["standby_gap_s"], 31.0)
        self.assertEqual(cycles[2]["standby_gap_s"], 300.0)
        self.assertTrue(31.0 <= cycles[3]["standby_gap_s"] <= 300.0)
        self.assertTrue(5.0 <= cycles[0]["standby_gap_s"] <= 40.0)
        for cycle in cycles:
            self.assertGreaterEqual(cycle["wake_at_s"] - cycle["silent_at_s"], cycle["standby_gap_s"] - 0.1)
            self.assertTrue(5.0 <= cycle["gap_before_off_s"] <= 40.0)
        boots = {c["cycle"]: findings_boot(result, c["cycle"]) for c in cycles}
        obs = hwcheck.figures(boots["1"])
        self.assertIsNone(obs["L_s"])
        self.assertEqual(boots["1"]["sets"], [])  # the observation sends no set
        self.assertGreater(obs["E_s"], 6.0, "a late TV app: two answers 31 to 34 only after the picture")
        for label in ("2a", "2b", "2c"):
            boot, figs = boots[label], cycles[("1", "2a", "2b", "2c").index(label)]["figures"]
            self.assertTrue(figs["landed"], label)
            self.assertGreater(figs["L_s"], 6.0, "the sets before the picture were lost: V41's rule (ii)")
            self.assertGreaterEqual(figs["sets"], 3)
            self.assertLessEqual(figs["sets"], hwcheck.EAGER_SETS_MAX)
            self.assertEqual(figs["sets"], len([x for x in boot["sets"] if x["written"]]))
            times = [x["t"] for x in boot["sets"]]
            self.assertTrue(
                all(b - a >= hwcheck.EAGER_SET_EVERY_S - 0.01 for a, b in zip(times, times[1:], strict=False))
            )
            self.assertEqual(boot["sets"][0]["code"], "32")  # another input than the one found first (31)
            self.assertEqual(len(boot["watch"]), 7, "INPT ? every 2 s for 15 s after the landing")
            self.assertFalse(figs["R"])
            self.assertEqual(boot["input_back"]["landed"], True)
            self.assertGreaterEqual(boot["sets"][0]["t"], boot["t_contact"])
        self.assertEqual(pj.count(kind="rx", server="k01", frame="power_off"), 4)
        self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="INPT 32"), sum(len(boots[c]["sets"]) for c in boots))
        # the first set of every earliest-set boot is the very next line after the wake returned at the first PJLink
        # reply: no other read in between (the observation boot sends no set at all)
        records = _records(result)
        wakes = [i for i, r in enumerate(records) if r.get("key") == "wake"]
        self.assertEqual(len(wakes), 4)
        following = [next(r for r in records[i + 1 :] if r.get("op") == "pjlink") for i in wakes]
        self.assertEqual([r["name"] for r in following[1:]], ["inpt_32"] * 3)
        self.assertNotEqual(following[0]["name"], "inpt_32")

    def test_on_the_measured_timeline_every_earliest_set_lands_on_the_first_try(self):
        result = scenario("c13_measured")
        pj = result.pj
        self.assertEqual(result.status, 0, explain(result, 12))
        restored(self, pj)
        cycles = findings(result)["h25"]
        self.assertEqual([c["cycle"] for c in cycles], ["1", "2a", "2b", "2c"])
        observation = findings_boot(result, "1")
        self.assertEqual(observation["sets"], [])
        self.assertLess(hwcheck.figures(observation)["E_s"], 3.0, "the first answer already reads 31 to 34")
        for cycle in cycles[1:]:
            figs = cycle["figures"]
            with self.subTest(cycle["cycle"]):
                self.assertTrue(figs["landed"])
                self.assertEqual(figs["sets"], 1, "the first set landed: nothing was repeated")
                # L is counted in the fake's time, at scale 50: a millisecond of a busy VM's scheduling (every
                # scenario runs at once, beside the other test modules) is 0.05 s of it, so the set written right
                # after the first contact reads 0.0 on a quiet VM and 0.1 or more on a loaded one. That it is the
                # earliest set is the order, checked on the transcript below: the wake's very next PJLink line.
                self.assertLessEqual(figs["L_s"], 1.0)
                self.assertTrue(2.0 <= figs["W_s"] <= 3.0, figs["W_s"])  # read back at 2.1 to 2.3 s
                self.assertFalse(figs["R"], "no revert in the 15 s watched")
        self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="INPT 32"), 3)
        records = _records(result)
        wakes = [i for i, r in enumerate(records) if r.get("key") == "wake"]
        self.assertEqual(len(wakes), 4)
        following = [next(r for r in records[i + 1 :] if r.get("op") == "pjlink") for i in wakes]
        self.assertEqual([r["name"] for r in following[1:]], ["inpt_32"] * 3)
        self.assertNotEqual(following[0]["name"], "inpt_32")

    def test_a_boot_where_no_set_lands_stops_at_ten_sets_or_the_window(self):
        scale = 50.0
        # the margins are wide (the window binds between two sets, 8 s from the next), so that a stalled exchange
        # cannot change the count: five sets 13 s apart end at 52 s, the sixth would start at 65 s
        for label, every, expected in (
            ("the count binds", hwcheck.EAGER_SET_EVERY_S, hwcheck.EAGER_SETS_MAX),
            ("the window binds", 13.0, 5),
        ):
            with self.subTest(label), fake(scale=scale, set={"switches.input.from_android": "ignored"}) as pj:
                holder = {}

                def never_lands(s, holder=holder, pj=pj):
                    orig = hwcheck.prelude(s)
                    pj.key("home")  # the Android home in front, and sets from the network are ignored there
                    boot = hwcheck.new_boot("t", "earliest-set")
                    boot["t_contact"] = s.now()
                    holder["boot"] = hwcheck.eager_sets(s, boot, orig)
                    pj.key("back")  # the owner's way back, so that the restore can land the input
                    s.finding("boot_t", boot)

                crafted = dataclasses.replace(hwcheck.STEP_BY_ID["C13"], id="X", run=never_lands, off=())
                with (
                    mock.patch.object(hwcheck, "STEP_BY_ID", {"X": crafted}),
                    mock.patch.object(hwcheck, "EAGER_SET_EVERY_S", every),
                ):
                    result = run(pj, "X", scale=scale)
                self.assertEqual(result.status, 0, explain(result, 8))
                boot = holder["boot"]
                self.assertEqual(len(boot["sets"]), expected)
                self.assertIsNone(boot["landing"])
                self.assertEqual(boot["watch"], [])  # no landing: no revert watch
                times = [x["t"] for x in boot["sets"]]
                self.assertTrue(all(b - a >= every - 0.01 for a, b in zip(times, times[1:], strict=False)))
                # the rule is on where a set starts: never more than INPUT_WINDOW_ON_S after the first one
                for entry in boot["sets"]:
                    self.assertLessEqual(entry["t_start"] - times[0], hwcheck.INPUT_WINDOW_ON_S + 0.01)
                figs = hwcheck.figures(boot)
                self.assertEqual(
                    (figs["L_s"], figs["W_s"], figs["T_s"], figs["R"], figs["landed"]), (None, None, None, None, False)
                )
                self.assertEqual(figs["sets"], expected)
                self.assertTrue(all(x["read"]["answer"] == "ERR3" for x in boot["sets"]))
                restored(self, pj)

    def test_an_off_that_does_not_land_ends_the_step_after_one_cycle_and_the_next_is_never_sent(self):
        with fake() as pj:
            pj.fault("reply_delay", server="k01", match="power_off", ms=600000, phase="before_action")
            result = run(pj, "C13", options={"off": "standby"})
            self.assertEqual(result.status, 0, explain(result, 8))
            cycles = findings(result)["h25"]
            self.assertEqual(len(cycles), 1)
            self.assertTrue(cycles[0]["stopped"])
            self.assertLessEqual(pj.count(kind="rx", server="k01", frame="power_off"), 1)
            pj.clear_faults()

    def test_the_absolute_cap_is_per_cycle_and_a_runaway_still_stops(self):
        s = a_session(step="C13")
        s._writes["inpt_32"] = hwcheck.ABSOLUTE_CAP
        with self.assertRaises(hwcheck.Refused):
            s._check_kind("inpt_32", "absolute")
        s._last_answer = s.now()
        s._off_written_at = None
        s.new_cycle()  # a new cycle of C13 starts counting again...
        self.assertEqual(s._writes["inpt_32"], 0)
        s._check_kind("inpt_32", "absolute")
        s._absolute_total = hwcheck.ABSOLUTE_TOTAL_CAP  # ...but the whole step is bounded too
        with self.assertRaises(hwcheck.Refused):
            s._check_kind("inpt_33", "absolute")
        self.assertLess(
            hwcheck.EAGER_SETS_MAX * len(hwcheck.CYCLES), hwcheck.ABSOLUTE_TOTAL_CAP, "C13's own sets fit under it"
        )
        self.assertLessEqual(hwcheck.EAGER_SETS_MAX, hwcheck.ABSOLUTE_CAP)


def findings_boot(result, label):
    return findings(result)["boot_%s" % label]


class C10bTest(unittest.TestCase):
    def test_the_cold_boot_earliest_set(self):
        result = scenario("c10b_cold")
        pj = result.pj
        self.assertEqual(result.status, 0, explain(result, 12))
        restored(self, pj)
        row = findings(result)["pth2_s4"]
        self.assertEqual((row["cycle"], row["kind"]), ("S4", "earliest-set"))
        self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="POWR 0"), 1)  # %1POWR 0 once, never repeated
        self.assertEqual(pj.count(kind="rx", server="k01", frame="power_off"), 0)
        self.assertGreaterEqual(pj.count(kind="wol"), 1)
        self.assertTrue(row["figures"]["landed"])
        self.assertEqual(row["figures"]["sets"], 1)
        boot = findings_boot(result, "S4")
        self.assertEqual(boot["sets"][0]["code"], "32")
        self.assertEqual(len(boot["watch"]), 7)
        self.assertEqual(boot["input_back"]["landed"], True)
        self.assertEqual(boot["kind"], "earliest-set")
        self.assertIn("pth2_s4", findings(result))

    def test_a_cold_boot_whose_wake_fails_goes_through_the_owners_remote(self):
        result = scenario("c10b_remote")
        pj = result.pj
        self.assertEqual(result.status, 0, explain(result, 12))
        restored(self, pj)
        row = findings(result)["pth2_s4"]
        self.assertEqual(row["wake"], "no answer: the owner's remote")
        self.assertNotIn("stopped", row)
        self.assertTrue(row["figures"]["landed"], "the earliest set still goes at the first answer")
        self.assertEqual(findings_boot(result, "S4")["contact"], "owner")
        self.assertEqual(sum(1 for p in result.owner.prompts if "switch it on with its remote" in p), 1)
        self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="POWR 0"), 1)
        self.assertGreaterEqual(pj.count(kind="wol"), 3)  # the burst was tried first


class C13bTest(unittest.TestCase):
    def test_pth3_without_a_re_select_when_the_input_never_left(self):
        result = scenario("pth3_plain")
        pj = result.pj
        self.assertEqual(result.status, 0, explain(result, 10))
        found = findings(result)
        phases = found["pth3"]["phases"]
        self.assertIsNone(found["pth3"]["reselect"])
        self.assertIsNotNone(found["pth3"]["input_shown_s_after_return"])
        self.assertLess(found["pth3"]["input_shown_s_after_return"], hwcheck.PTH3_RECOVERY_MAX_S)
        self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="INPT 31"), 0, "no set was sent")
        self.assertEqual(found["pth3"]["clock"], {"away": "mark", "back": "mark"})
        boot = found["boot_pth3"]
        self.assertGreaterEqual(phases["away_s"], phases["away_prompt_s"])  # his key came after the prompt
        self.assertGreaterEqual(phases["back_s"], phases["back_prompt_s"])
        self.assertGreaterEqual(phases["back_prompt_s"], phases["away_s"] + hwcheck.PTH3_AWAY_S)  # a minute away
        during = [
            r
            for r in boot["reads"]
            if r["what"] == "inpt" and phases["away_prompt_s"] <= r["t_start"] < phases["back_prompt_s"]
        ]
        self.assertGreaterEqual(
            len(during), int(hwcheck.PTH3_AWAY_S / hwcheck.PTH3_AWAY_EVERY_S)
        )  # every 10 s on the prompt's grid
        for r in during:  # on the prompt's grid, every 10 s
            offset = (r["due"] - phases["away_prompt_s"]) % hwcheck.PTH3_AWAY_EVERY_S
            self.assertLess(min(offset, hwcheck.PTH3_AWAY_EVERY_S - offset), 0.002)
        after = [r for r in boot["reads"] if r["what"] == "inpt" and r["t_start"] >= phases["back_s"]]
        self.assertGreaterEqual(len(after), 5)  # every 2 s for at least 20 s (a slow read may skip a tick)
        self.assertGreaterEqual(max(r["due"] for r in after), phases["back_s"] + hwcheck.PTH3_BACK_S - 4.0)
        self.assertEqual(found["pth3"]["phases"].get("reselect_s"), None)
        self.assertEqual(
            len([p for p in result.owner.prompts if "AWAY" in p or "BACK" in p]), 2
        )  # the owner is asked to switch the output away and back, once each
        self.assertEqual(ops(result, "mark")[2]["label"], "picture visible")
        self.assertEqual({m["label"] for m in ops(result, "mark")[:2]}, {"output away", "output back"})

    def test_pth3_re_selects_once_and_only_after_30_s_without_the_input_counted_from_his_key(self):
        result = scenario("pth3_home")
        pj = result.pj
        self.assertEqual(result.status, 0, explain(result, 10))
        found = findings(result)
        phases = found["pth3"]["phases"]
        self.assertIsNone(found["pth3"]["input_shown_s_after_return"])
        self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="INPT 31"), 1, "exactly one re-select")
        sets = [r for r in _records(result) if r.get("op") == "pjlink" and r["name"] == "inpt_31"]
        self.assertEqual(len(sets), 1)
        self.assertGreaterEqual(phases["reselect_s"] - phases["back_s"], hwcheck.PTH3_RECOVERY_MAX_S - 0.001)
        self.assertEqual(found["pth3"]["reselect"]["sent"], True)
        self.assertIn("shown_s", found["pth3"]["reselect"])  # it brought the input back
        boot = found["boot_pth3"]
        before_set = [
            r for r in boot["reads"] if r["what"] == "inpt" and phases["back_s"] <= r["t_start"] < phases["reselect_s"]
        ]
        self.assertTrue(all(r["answer"] == "ERR3" for r in before_set))
        self.assertGreaterEqual(len(before_set), 8)  # every 2 s for the 30 s (a slow read may skip a tick)
        after_set = [r for r in boot["reads"] if r["what"] == "inpt" and r["t_start"] >= phases["reselect_s"]]
        self.assertGreaterEqual(len(after_set), 5)  # the same reads for 20 s
        restored(self, pj)

    def test_pth3_a_late_key_moves_the_30_s_clock_the_prompt_does_not_start_it(self):
        result = scenario("pth3_late_b")
        pj = result.pj
        self.assertEqual(result.status, 0, explain(result, 10))
        found = findings(result)
        phases = found["pth3"]["phases"]
        self.assertEqual(found["pth3"]["clock"]["back"], "mark")
        lag = phases["back_s"] - phases["back_prompt_s"]
        self.assertGreaterEqual(
            lag, 20.0, "he pressed b about 25 s after the prompt (the timer starts a moment earlier)"
        )
        self.assertGreaterEqual(phases["reselect_s"] - phases["back_s"], hwcheck.PTH3_RECOVERY_MAX_S - 0.001)
        self.assertGreaterEqual(
            phases["reselect_s"] - phases["back_prompt_s"],
            lag + hwcheck.PTH3_RECOVERY_MAX_S - 0.001,
            "not 30 s after the prompt: that was before the output came back",
        )
        self.assertGreater(phases["reselect_s"] - phases["back_prompt_s"], hwcheck.PTH3_RECOVERY_MAX_S + 20.0)
        self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="INPT 31"), 1)
        boot = found["boot_pth3"]
        before_stamp = [
            r
            for r in boot["reads"]
            if r["what"] == "inpt" and phases["back_prompt_s"] <= r["t_start"] < phases["back_s"]
        ]
        self.assertGreaterEqual(len(before_stamp), 5, "the reads go on every 2 s while the key is waited for")
        self.assertTrue(all(r["answer"] == "ERR3" for r in before_stamp))
        restored(self, pj)

    def test_pth3_without_a_console_or_a_key_the_prompts_own_time_is_the_clock_and_the_finding_says_so(self):
        result = scenario("pth3_no_console")
        self.assertEqual(result.status, 0, explain(result, 10))
        found = findings(result)
        self.assertEqual(found["pth3"]["clock"], {"away": "prompt (no console)", "back": "prompt (no console)"})
        phases = found["pth3"]["phases"]
        self.assertEqual((phases["away_s"], phases["back_s"]), (phases["away_prompt_s"], phases["back_prompt_s"]))
        self.assertGreaterEqual(phases["back_prompt_s"] - phases["away_prompt_s"], hwcheck.PTH3_AWAY_S)
        result = scenario("pth3_no_key")
        self.assertEqual(result.status, 0, explain(result, 10))
        found = findings(result)
        bound = "prompt (no key within %d s)" % hwcheck.PTH3_MARK_WAIT_S
        self.assertEqual(found["pth3"]["clock"], {"away": bound, "back": bound})
        phases = found["pth3"]["phases"]
        self.assertGreaterEqual(phases["back_prompt_s"] - phases["away_prompt_s"], hwcheck.PTH3_MARK_WAIT_S - 0.001)
        self.assertEqual((phases["away_s"], phases["back_s"]), (phases["away_prompt_s"], phases["back_prompt_s"]))
        self.assertTrue(all(m.get("stamp_s") is None for m in ops(result, "mark")))

    def test_pth3_reads_ires_too_when_pth1_allowed_it(self):
        result = scenario("pth3_ires")
        self.assertEqual(result.status, 0)
        boot = findings(result)["boot_pth3"]
        inpt = [r for r in boot["reads"] if r["what"] == "inpt"]
        ires = [r for r in boot["reads"] if r["what"] == "ires"]
        self.assertEqual(len(ires), len(inpt))  # one IRES beside every INPT ? of the step

    def test_the_step_never_switches_the_receiver_and_asks_for_the_output_back_if_it_stops(self):
        with fake() as pj:
            stop = threading.Event()
            owner = Owner(pj, hook=lambda o, text: stop.set() if "AWAY" in text else None)
            result = run(pj, "C13b", interrupt=stop, owner=owner)
            self.assertEqual(result.status, 3)
            self.assertTrue(any("output is back on the projector" in p for p in owner.prompts))
            restored(self, pj)

    def test_pth3_says_what_runs_in_its_docstring(self):
        shown = []
        self.assertEqual(hwcheck.main(["show", "C13b"], echo=shown.append), 0)
        text = " ".join("\n".join(shown).split())
        for phrase in (
            "same reads every 10 s from the prompt",
            "counted from the owner's key `a`",
            "the 30 s without the input from his key `b`",
            "same reads every 2 s from that prompt",
            "at least 20 s after the output's return",
            "at most 30 s",
            "the one re-select",
            "PTH3_MARK_WAIT_S",
        ):
            self.assertIn(phrase, text)
        self.assertNotIn("then every 2 s (recovery)", text)


# --- H30 and H31 -------------------------------------------------------------------------------------------------


class VolumeTest(unittest.TestCase):
    def test_h30_five_and_five_with_the_owner_reading_and_the_level_back(self):
        with fake() as pj:
            level0 = pj.get("volume")
            result = run(pj, "C5a")
            self.assertEqual(result.status, 0, explain(result, 12))
            self.assertEqual(pj.get("volume"), level0)
            restored(self, pj)
            found = findings(result)
            self.assertEqual(found["owner_start"], {"cec_system_audio": "off", "level": level0})
            h30 = found["h30"]
            self.assertEqual(h30["direction"], "vol_up")  # level0 is below the middle: away from the nearer end
            self.assertEqual(len(h30["five"]), hwcheck.VOL_BURST)
            self.assertEqual(
                (h30["acknowledged"], h30["unacknowledged"], h30["every_step_acknowledged"]), (12, 0, True)
            )
            self.assertTrue(all(r["reply"] == "k01y\\r" and r["ack_ms"] is not None for r in h30["five"]))
            self.assertEqual(h30["level_after_one"], level0 + 1)
            self.assertEqual(h30["level_after_five"], level0 + 5)
            self.assertEqual(h30["level_after_ten"], level0)
            self.assertEqual((h30["seen_after_five"], h30["seen_net_after_ten"]), (5, 0))  # the steps the owner saw
            self.assertEqual(writes_of(result, b"k01sP201"), [b"k01sP201\r"] * 6)
            self.assertEqual(writes_of(result, b"k01sP200"), [b"k01sP200\r"] * 6)
            self.assertEqual(pj.count(kind="rx", server="k01", frame="volume_up"), 6)
            self.assertNotIn("h30_fix", found)
            self.assertNotIn(b"%2SVOL", b"".join(d for _k, d in result.net.writes))  # SVOL is never sent
            # the pace: each step VOL_REPEAT_S after the previous acknowledgement
            k01 = [r for r in _records(result) if r.get("op") == "k01"]
            self.assertEqual(len(k01), 12)
            for a, b in zip(k01, k01[1:], strict=False):
                self.assertGreaterEqual(b["t_s"] - a["t_s"], hwcheck.VOL_REPEAT_S - 0.002)
            # the owner is asked the CEC setting and the level before anything is sent
            asked = [r["text"] for r in _records(result) if r.get("op") == "owner"]
            self.assertIn("[answer: cec=", asked[0] + asked[1])
            sound = found["sound_return"]
            self.assertEqual((sound["with_cec_off"], sound["plays_from"]), (True, "receiver"))
            self.assertEqual(sound["cec_projector"], "off")
            self.assertTrue(any("CEC back" in p for p in result.owner.prompts))  # told to put CEC back afterwards

    def test_h30_starts_away_from_the_nearer_end(self):
        with fake() as pj:
            pj.key("vol_up", repeat=60)  # 80 on the screen
            result = run(pj, "C5a")
            self.assertEqual(result.status, 0, explain(result, 8))
            self.assertEqual(findings(result)["h30"]["direction"], "vol_down")
            self.assertEqual(writes_of(result, b"k01sP2")[0], b"k01sP200\r")
            self.assertEqual(pj.get("volume"), 80)

    def test_h30_corrects_by_steps_until_the_owners_readout_matches_the_first_one(self):
        def drift(owner, key):  # the owner presses the remote's volume key three times before reading the level
            owner.pj.key("vol_up", repeat=3)
            return owner.level()

        with fake() as pj:
            level0 = pj.get("volume")
            result = run(pj, "C5a", owner=Owner(pj, answers={"volume10": drift}))
            self.assertEqual(result.status, 0, explain(result, 12))
            fix = findings(result)["h30_fix"]
            self.assertEqual((fix["landed"], fix["rounds"], fix["owner_level"]), (True, 2, level0))
            self.assertEqual(pj.get("volume"), level0)
            self.assertEqual(pj.count(kind="rx", server="k01", frame="volume_down"), 6 + 3)
            restored(self, pj)

    def test_h30_never_trusts_an_unanswered_level_and_tells_the_owner(self):
        class Silent(Owner):
            def answer_for(self, key):  # the owner reads the level at the start, then goes quiet
                if key.startswith("volume") and key != "volume0":
                    return "x"  # not a number
                return super().answer_for(key)

        with fake() as pj:
            level0 = pj.get("volume")
            result = run(pj, "C5a", owner=Silent(pj))
            self.assertEqual(result.status, 4, "an unconfirmed level is an incomplete restore")
            # no level after ONE step: no blind steps follow; the one that was sent is what the owner is told about
            self.assertEqual(pj.get("volume"), level0 + 1)
            self.assertEqual(pj.count(kind="rx", server="k01", frame="volume_up"), 1)
            self.assertEqual(pj.count(kind="rx", server="k01", frame="volume_down"), 0)
            self.assertTrue(any("is not confirmed back" in p and "1 steps up net" in p for p in result.owner.prompts))
            self.assertFalse(ops(result, "restore")[-1]["complete"])
            found = findings(result)
            self.assertIn("no further step was sent", found["h30"]["stopped_early"])
            self.assertIn("skipped", found["sound_return"], "no sound is started at an unknown level")
            self.assertFalse(any("start a sound" in p for p in result.owner.prompts))

    def test_h30_stops_sending_the_moment_a_level_is_not_read_and_corrects_at_once(self):
        # after ONE step: the correction is one step back; after FIVE: the five opposite steps are not sent blind
        for key, up, down in (("volume1", 1, 1), ("volume5", 6, 1 + 5)):
            with self.subTest(key), fake() as pj:
                level0 = pj.get("volume")
                owner = Owner(pj, answers={key: "x"})  # not a number: the owner did not read the level
                result = run(pj, "C5a", owner=owner)
                self.assertEqual(result.status, 0, explain(result, 8))
                self.assertEqual(pj.get("volume"), level0)
                found = findings(result)
                self.assertIn("stopped_early", found["h30"])
                self.assertEqual(found["h30"]["level_after_ten"], None)
                self.assertEqual(pj.count(kind="rx", server="k01", frame="volume_up"), up, key)
                self.assertEqual(pj.count(kind="rx", server="k01", frame="volume_down"), down, key)
                self.assertTrue(found["h30_fix"]["landed"])
                self.assertEqual(found["sound_return"]["plays_from"], "receiver", "the level is back: the step goes on")
                restored(self, pj)

    def test_h30_interrupted_halfway_the_restore_asks_the_owner_and_steps_back(self):
        with fake() as pj:
            level0 = pj.get("volume")
            stop = threading.Event()
            result = run(pj, "C5a", interrupt=stop, on_write=when_written(b"k01sP201\r", stop, nth=3))
            self.assertEqual(result.status, 3, explain(result, 12))
            self.assertEqual(pj.get("volume"), level0)
            done = ops(result, "restore")[-1]["done"]
            self.assertTrue(done["volume"]["landed"])
            self.assertTrue(ops(result, "restore")[-1]["complete"])
            restored(self, pj)
            self.assertGreaterEqual(pj.count(kind="rx", server="k01", frame="volume_down"), 2)

    def test_h30_counts_a_step_without_an_acknowledgement_and_never_repeats_it(self):
        with fake(set={"switches.k01.ack_volume": False}) as pj:
            level0 = pj.get("volume")
            result = run(pj, "C5a")
            self.assertEqual(result.status, 0, explain(result, 8))
            h30 = findings(result)["h30"]
            self.assertEqual(
                (h30["acknowledged"], h30["unacknowledged"], h30["every_step_acknowledged"]), (0, 12, False)
            )
            self.assertEqual(pj.count(kind="rx", server="k01", frame="volume_up"), 6)  # 12 frames, none repeated
            self.assertEqual(pj.count(kind="rx", server="k01", frame="volume_down"), 6)
            self.assertEqual(pj.get("volume"), level0)

    def test_h30_the_sound_return_records_cec_and_never_claims_a_return_with_cec_on(self):
        with fake() as pj:
            result = run(pj, "C5a", owner=Owner(pj, answers={"cec_receiver": "on", "sound_from": "projector"}))
            self.assertEqual(result.status, 0)
            sound = findings(result)["sound_return"]
            self.assertFalse(sound["with_cec_off"])
            self.assertEqual((sound["cec_receiver"], sound["plays_from"]), ("on", "projector"))
            self.assertIn("never switches CEC on", sound["note"])
        with fake() as pj:
            result = run(pj, "C5a", owner=Owner(pj, answers={"cec_projector": "banana"}))
            sound = findings(result)["sound_return"]
            self.assertIsNone(sound["cec_projector"])
            self.assertFalse(sound["with_cec_off"])

    def test_h30_a_key_is_not_a_step_and_a_step_is_capped(self):
        s = a_session(step="C5a")
        s._writes["vol_up"] = hwcheck.STEP_CAP
        with self.assertRaises(hwcheck.Refused):
            s._check_kind("vol_up", "step")
        self.assertEqual(hwcheck.K01["vol_up"].kind, "step")
        self.assertEqual(hwcheck.K01["vol_up"].writes, (b"k01sP201\r",))
        self.assertEqual(hwcheck.K01["vol_down"].writes, (b"k01sP200\r",))
        c5a = hwcheck.STEP_BY_ID["C5a"]
        with self.assertRaises(hwcheck.Refused):  # a counted key in a step that only reads
            hwcheck.validate_step(dataclasses.replace(c5a, changes=False))


class MuteTest(unittest.TestCase):
    def avmt_sets(self, result):
        return [d for d in writes_of(result, b"%1AVMT ") if d != b"%1AVMT ?\r"]

    def test_h31_the_sequence_and_it_always_ends_with_20_then_10(self):
        with fake() as pj:
            result = run(
                pj,
                "C5b",
                owner=Owner(pj, hook=lambda o, text: o.pj.key("mute") if "remote's mute key" in text else None),
            )
            self.assertEqual(result.status, 0, explain(result, 12))
            restored(self, pj)
            sets = [d.decode().strip() for d in self.avmt_sets(result)]
            self.assertEqual(
                sets, ["%1AVMT 21", "%1AVMT 20", "%1AVMT 11", "%1AVMT 21", "%1AVMT 10", "%1AVMT 20", "%1AVMT 10"]
            )
            self.assertEqual(writes_of(result, b"k01sU009"), [b"k01sU009\r"], "the mute key once")
            self.assertEqual(pj.count(kind="rx", server="k01", frame="key_mute"), 1)
            h31 = findings(result)["h31"]
            self.assertEqual(
                (h31["after_21"], h31["after_20"], h31["after_11"], h31["after_10"], h31["end"]),
                ("21", "20", "11", "10", "10"),
            )
            self.assertEqual(h31["mute_key"]["outcome"], "replied")
            self.assertEqual(h31["stored_after_remote_mute"], "10")  # the remote's mute does not move the stored code
            self.assertEqual(pj.get("avmt_stored"), "10")
            self.assertTrue(pj.get("laser"))
            self.assertFalse(muted(pj), "the explicit 20 undid the mute the remote made")
            self.assertEqual(h31["owner_end"], "ok")
            for p in ("sound muted", "mute key", "dark or lit", "sound back", "remote's mute key", "sound on"):
                self.assertTrue(any(p in q for q in result.owner.prompts), "the owner was never asked about: %s" % p)
            asked = [m.group(1) for q in result.owner.prompts if (m := re.search(r"\[answer: (h31_[a-z0-9_]+)=", q))]
            self.assertEqual(asked, ["h31_muted", "h31_key", "h31_blank", "h31_unmute10", "h31_remote", "h31_end"])

    def test_h31_a_failed_step_still_ends_with_20_and_10_from_the_restore(self):
        for label, blanked in (("mute only", False), ("blank and mute", True)):

            def fail(s, blanked=blanked):
                hwcheck.prelude(s)
                s.plan.mute = True
                if blanked:
                    s.plan.laser = True
                    s.pjlink("avmt_off")
                s.pjlink("avmt_mute")
                raise RuntimeError("a fault of the script")

            with self.subTest(label), fake() as pj:
                crafted = dataclasses.replace(hwcheck.STEP_BY_ID["C5b"], id="X", run=fail)
                with mock.patch.object(hwcheck, "STEP_BY_ID", {"X": crafted}):
                    result = run(pj, "X")
                self.assertEqual(result.status, 5, "stopped after a change, restored")
                restored(self, pj)
                sets = [d.decode().strip() for d in self.avmt_sets(result)]
                self.assertEqual(sets[-2:], ["%1AVMT 20", "%1AVMT 10"])
                self.assertEqual(pj.get("avmt_stored"), "10")
                self.assertTrue(any("sound is audible" in p for p in result.owner.prompts))
                self.assertTrue(ops(result, "restore")[-1]["complete"])

    def test_h31_interrupted_while_muted_the_restore_unmutes(self):
        with fake() as pj:
            stop = threading.Event()
            result = run(pj, "C5b", interrupt=stop, on_write=when_written(b"%1AVMT 21\r", stop))
            self.assertEqual(result.status, 3, explain(result, 12))
            restored(self, pj)
            sets = [d.decode().strip() for d in self.avmt_sets(result)]
            self.assertEqual(sets[-2:], ["%1AVMT 20", "%1AVMT 10"])

    def test_h31_the_mute_key_is_a_toggle_written_once_after_a_fresh_answer_and_is_not_an_off(self):
        def twice(s):
            hwcheck.prelude(s)
            link = s.k01_open()
            try:
                s.pjlink("inpt_q")
                link.send("mute_key")
                s.pjlink("inpt_q")
                link.send("mute_key")
            finally:
                link.close()

        def stale(s):
            hwcheck.prelude(s)
            link = s.k01_open()
            try:
                s.wait(hwcheck.FRESH_S + 1)
                link.send("mute_key")
            finally:
                link.close()

        for label, script, written in (("twice", twice, 1), ("stale", stale, 0)):
            with self.subTest(label), fake() as pj:
                crafted = dataclasses.replace(hwcheck.STEP_BY_ID["C5b"], id="X", run=script)
                with mock.patch.object(hwcheck, "STEP_BY_ID", {"X": crafted}):
                    result = run(pj, "X")
                self.assertEqual(len(ops(result, "refused")), 1, explain(result, 8))
                self.assertEqual(pj.count(kind="rx", server="k01", frame="key_mute"), written)
        with fake() as pj:
            result = run(pj, "C5b")
            self.assertIsNone(result.session._off_written_at, "the mute key is no off")
            self.assertIs(result.session.plan.power_on, False)

    def test_h31_names_only_the_amended_frames(self):
        c5b = hwcheck.STEP_BY_ID["C5b"]
        self.assertEqual(
            {hwcheck.PJLINK[n].line for n in c5b.lines if n.startswith("avmt")},
            {b"%1AVMT ?\r", b"%1AVMT 11\r", b"%1AVMT 10\r", b"%1AVMT 21\r", b"%1AVMT 20\r"},
        )
        self.assertEqual(c5b.frames, ("mute_key",))
        self.assertEqual(
            hwcheck.PJLINK["avmt_mute"].kind, "absolute"
        )  # an absolute value: it may be read back and sent again


# --- C12b: AFH1 --------------------------------------------------------------------------------------------------


class AddressChangeTest(unittest.TestCase):
    def test_afh1_a_new_address_a_standby_a_wake_and_two_broadcast_searches(self):
        result = scenario("afh1")
        pj = result.pj
        original = result.owner.original
        self.assertEqual(result.status, 0, explain(result, 14))
        self.assertEqual({k: pj.ports[k] for k in original}, original, "DHCP back: the first address again")
        restored(self, pj)
        found = findings(result)
        part1 = found["afh1_part1"]
        self.assertIsNotNone(part1["new_address_answered_at_s"])
        self.assertEqual(len(part1["lkup"]), 1)
        self.assertIsNotNone(part1["link_back_mark_s"])
        self.assertIsNotNone(part1["lkup_s_after_link_back"])
        self.assertTrue(any(row["new"] == "replied" for row in part1["timeline"]))
        self.assertIn("powr_datagrams_s", part1)
        part2 = found["afh1_part2"]
        self.assertEqual([s["after_s"] for s in part2["searches"]], [30.0, 100.0])
        for search in part2["searches"]:
            self.assertGreaterEqual(search["sent_at_s"] - part2["base_s"], search["after_s"] - 0.01)
            self.assertTrue(search["replies"], "the broadcast search was answered")
            self.assertTrue(all("%2ACKN=" in r["data"] for r in search["replies"]))
            self.assertTrue(all(r["from"].startswith("127.0.0.1:") for r in search["replies"]))
        self.assertIn("boot_datagrams", part2)
        heard = [d for d in ops(result, "listened")[-1]["datagrams"] if "%2LKUP=" in d["data"]]
        self.assertTrue(
            [d for d in heard if d["t_s"] >= part2["base_s"]], "the datagram at the boot of the new address was heard"
        )  # (whether it falls in the 30 s window of boot_datagrams depends on the capture thread's turn)
        self.assertEqual(found["afh1_part3"]["answers_at"], "primary")
        self.assertEqual(pj.count(kind="wol", verdict="woke"), 1)
        self.assertEqual(writes_of(result, b"%1POWR"), [], "no off by the tool: the owner's remote")
        self.assertEqual(writes_of(result, b"k01"), [])
        self.assertTrue(any("DHCP" in p and "remote IP" in p for p in result.owner.prompts))  # told to put it back

    def test_afh1_reads_at_both_addresses_one_line_at_a_time(self):
        result = scenario("afh1")
        self.assertEqual(result.status, 0)
        self.assertLessEqual(result.net.max_open_pj, 1)
        ports = {a.port for a in result.net.pj if not isinstance(a, tuple)}
        self.assertGreaterEqual(len(result.net.hosts), 1)
        self.assertTrue(ports <= {result.net.pjlink_port} | {p for p in ports})
        allowed = {hwcheck.PJLINK[n].line for n in hwcheck.STEP_BY_ID["C12b"].lines}
        self.assertTrue({d for _k, d in result.net.writes} <= allowed)

    def test_afh1_a_new_address_that_never_answers_stops_the_step_and_restores(self):
        scale = 200.0
        hold = PortHold()
        self.addCleanup(hold.release)
        with fake(scale=scale) as pj:
            ports = hold.pick()  # nothing listens there, and nobody else can: another process's fake would answer
            result = run(pj, "C12b", scale=scale, new_ports=ports, owner=Owner(pj))  # the owner never changes it
            self.assertEqual(result.status, 1, explain(result, 8))
            self.assertIn("did not answer at the new address", ops(result, "stopped")[0]["reason"])
            restored(self, pj)
            self.assertTrue(any("DHCP" in p for p in result.owner.prompts))
            self.assertEqual(writes_of(result, b"k01"), [])

    def test_afh1_the_restore_finds_the_projector_at_whichever_address_answers(self):
        scale = 100.0
        with fake(scale=scale) as pj:
            stop = threading.Event()
            magic = lambda kind, data: stop.set() if data.startswith(b"\xff" * 6) else None  # noqa: E731
            result = run(pj, "C12b", scale=scale, interrupt=stop, on_write=magic)
            self.assertEqual(result.status, 3, explain(result, 10))
            self.assertTrue(ops(result, "restore")[-1]["complete"])
            restored(self, pj)

    def test_new_host_only_where_a_step_takes_it(self):
        net = Tripwire()
        ports = {"pjlink": 4300, "k01": 4301, "udp": 4302}
        with tempfile.TemporaryDirectory() as out:
            target = hwcheck.make_target("127.0.0.1", fake=True, scale=SCALE, new_host="127.0.0.1", new_ports=ports)
            for step in ("C0", "C5", "C13b", "B1"):
                with self.subTest(step=step), self.assertRaises(hwcheck.Refused):
                    hwcheck.run_step(step, target, out=out, room_is_free=True, echo=lambda _: None, net=net)
            plain = hwcheck.make_target("127.0.0.1", fake=True, mac=PLACEHOLDER_MAC, scale=SCALE)
            with self.assertRaises(hwcheck.Refused):
                hwcheck.run_step("C12b", plain, out=out, room_is_free=True, echo=lambda _: None, net=net)
        self.assertEqual(net.touched, [])
        self.assertEqual([s.id for s in hwcheck.STEPS if s.new_host], ["C12b"])

    def test_make_target_checks_the_new_address_like_the_first(self):
        real = hwcheck.make_target(LAN_HOST, fake=False, mac=PLACEHOLDER_MAC, new_host="10.0.2.161")
        self.assertEqual(
            (real.alt.host, real.alt.pjlink_port, real.alt.k01_port, real.alt.udp_port),
            ("10.0.2.161", 4352, 4660, 4352),
        )
        for bad in (LAN_HOST, "127.0.0.1", "projector.local", NOT_LOCAL, "224.0.0.1", "10.0.2.255", "0.0.0.0"):
            with self.subTest(new_host=bad), self.assertRaises(hwcheck.Refused):
                hwcheck.make_target(LAN_HOST, fake=False, new_host=bad)
        with self.assertRaises(hwcheck.Refused):
            hwcheck.make_target(LAN_HOST, fake=False, new_host="10.0.2.161", new_ports={"pjlink": 1})
        with self.assertRaises(hwcheck.Refused):  # a fake's second address is loopback too, and differs by its ports
            hwcheck.make_target("127.0.0.1", fake=True, new_host="10.0.2.161")
        with self.assertRaises(hwcheck.Refused):
            hwcheck.make_target("127.0.0.1", fake=True, new_host="127.0.0.1")  # the same address, the same ports
        with self.assertRaises(hwcheck.Refused):
            hwcheck.make_target("127.0.0.1", fake=True, new_ports={"pjlink": 1})  # ports without an address
        fake_target = hwcheck.make_target("127.0.0.1", fake=True, new_host="127.0.0.1", new_ports={"pjlink": 4300})
        self.assertEqual((fake_target.alt.pjlink_port, fake_target.alt.k01_port), (4300, hwcheck.K01_PORT))
        net = Tripwire()
        with contextlib.redirect_stderr(io.StringIO()), tempfile.TemporaryDirectory() as out:
            argv = ["run", "C12b", "--host", LAN_HOST, "--out", out, "--room-is-free", "--mac", PLACEHOLDER_MAC]
            self.assertEqual(hwcheck.main(argv, echo=lambda _: None, net=net), 1)  # no --new-host
            self.assertEqual(hwcheck.main(argv + ["--new-host", LAN_HOST], echo=lambda _: None, net=net), 1)
            self.assertEqual(
                hwcheck.main(argv + ["--new-host", "10.0.2.161", "--new-udp-port", "1"], echo=lambda _: None, net=net),
                1,
            )
        self.assertEqual(net.touched, [])

    def test_the_second_address_has_its_own_placeholder(self):
        first, second, third = "198.51.100.7", "198.51.100.8", "198.51.100.9"  # documentation addresses
        redact = hwcheck.Redactor(first, OTHER_MAC, second)
        out = redact('{"from": "%s:4352", "to": "%s", "other": "%s", "mac": "%s"}' % (first, second, third, OTHER_MAC))
        self.assertIn("10.0.2.160:4352", out)
        self.assertIn('"to": "10.0.2.161"', out)
        self.assertIn('"other": "<address>"', out)
        for real in (first, second, third):
            self.assertNotIn(real, out)


# --- what keeps this file stable, and what the second review asked of the tool ------------------------------------


def slow_pjlink_server(delay_s):
    """A one-connection loopback server that sends its greeting, and then its reply, `delay_s` late."""
    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.bind(("127.0.0.1", 0))
    server.listen(1)

    def serve():
        try:
            conn, _ = server.accept()
        except OSError:
            return
        with conn:
            time.sleep(delay_s)
            conn.sendall(b"PJLINK 0\r")
            conn.settimeout(5)
            try:
                conn.recv(100)
                time.sleep(delay_s)
                conn.sendall(b"%1POWR=1\r")
            except OSError:
                pass

    thread = threading.Thread(target=serve, daemon=True)
    thread.start()
    return server, thread


class RobustnessTest(unittest.TestCase):
    def test_a_fake_runs_network_waits_have_a_real_time_floor_and_a_real_run_has_none(self):
        s = a_session(scale=1000.0)
        self.assertEqual(s.net_real(3.0), hwcheck.NET_FLOOR_S)  # 3 ms without the floor
        self.assertEqual(s.net_real(500.0 * 1000.0), 500.0)  # above the floor it is just scaled
        self.assertGreaterEqual(s.answer_real(120.0), hwcheck.ANSWER_FLOOR_S)
        self.assertGreaterEqual(s.tail_real(), hwcheck.TAIL_FLOOR_S)
        self.assertEqual(s.real(3.0), 0.003, "plain waits stay scaled")
        out = tempfile.mkdtemp(prefix="hwcheck-test-")
        real = hwcheck.make_target(LAN_HOST, fake=False, mac=PLACEHOLDER_MAC)
        transcript = hwcheck.Transcript(out, "t", hwcheck.Redactor(real.host))
        _TRANSCRIPTS.append(transcript)
        session = hwcheck.Session(
            hwcheck.STEP_BY_ID["C8"], real, transcript=transcript, echo=lambda _: None, net=Tripwire()
        )
        self.assertEqual(session.net_real(3.0), 3.0)  # a real run has scale 1: nothing changes
        self.assertEqual(session.answer_real(120.0), 120.0)
        self.assertEqual(session.tail_real(), hwcheck.REPLY_TAIL_S)

    def test_a_greeting_and_a_reply_that_come_after_the_scaled_timeout_are_still_taken(self):
        # at scale 1000 the greeting would be waited for 3 ms and the reply 5 ms: a hiccup, "busy" and "silent"
        server, thread = slow_pjlink_server(0.04)
        with contextlib.closing(server):
            port = server.getsockname()[1]
            target = hwcheck.make_target("127.0.0.1", fake=True, scale=1000.0, ports={"pjlink": port, "wol": 8096})
            out = tempfile.mkdtemp(prefix="hwcheck-test-")
            transcript = hwcheck.Transcript(out, "t", hwcheck.Redactor(target.host))
            _TRANSCRIPTS.append(transcript)
            session = hwcheck.Session(hwcheck.STEP_BY_ID["C-end"], target, transcript=transcript, echo=lambda _: None)
            rec = session.pjlink("powr_q")
            thread.join(5)
        self.assertEqual(rec["outcome"], "replied", rec)
        self.assertEqual(rec["reply"], "%1POWR=1\\r")

    def test_the_session_opens_no_socket_it_does_not_close_and_a_second_search_closes_the_first_sender(self):
        s = a_session()
        listener, first, second = (socket.socket(socket.AF_INET, socket.SOCK_DGRAM) for _ in range(3))
        for sock in (listener, first, second):
            sock.bind(("127.0.0.1", 0))
        capture = hwcheck.Capture(s, {"listener": listener})
        capture.add("sender", first)
        capture.add("sender", second)
        self.assertEqual(first.fileno(), -1, "the earlier search's sender was closed, not leaked")
        self.assertNotEqual(second.fileno(), -1)
        capture.add("sender", second)  # the same socket again: not closed
        self.assertNotEqual(second.fileno(), -1)
        capture.stop()
        self.assertEqual((listener.fileno(), second.fileno()), (-1, -1))
        with fake() as pj:  # C12b searches twice in one listening(): every socket of the run is closed at its end
            result = run(pj, "C12b")
            self.assertEqual(result.status, 0, explain(result, 6))
            self.assertEqual(result.net.unclosed(), [])
            self.assertGreaterEqual(len([t for t in result.net.tracked if t.kind == "udp"]), 3)

    def test_exit_status_1_when_nothing_was_changed_and_5_when_the_step_stopped_after_a_change(self):
        def stop_before(s):
            hwcheck.prelude(s)
            s.pjlink("rcnc_home")  # not in C5's allow-list: refused

        def stop_after(s):
            hwcheck.prelude(s)
            s.plan.laser = True
            s.pjlink("avmt_off")
            s.pjlink("rcnc_home")

        for label, script, status, changed in (("before", stop_before, 1, False), ("after", stop_after, 5, True)):
            with self.subTest(label), fake() as pj:
                crafted = dataclasses.replace(hwcheck.STEP_BY_ID["C5"], id="X", run=script)
                with mock.patch.object(hwcheck, "STEP_BY_ID", {"X": crafted}):
                    result = run(pj, "X")
                self.assertEqual(result.status, status, explain(result, 6))
                self.assertEqual(ops(result, "end")[0]["changed"], changed)
                self.assertEqual(result.session.changed, changed)
                restored(self, pj)
        with fake() as pj:  # a read-only step that fails stays 1; a wake is a change
            result = run(pj, "C0", owner=Owner(pj, answers={"drew": "y"}))
            self.assertEqual((result.status, result.session.changed), (1, False))
        doc = hwcheck.__doc__
        self.assertIn("5 the step stopped", doc)
        self.assertIn("1 refused (nothing was sent) or the step stopped before it\nhad changed the projector", doc)

    def test_a_connection_reset_between_the_greeting_and_the_line_is_an_outcome_not_a_fault(self):
        server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        server.bind(("127.0.0.1", 0))
        server.listen(1)
        go = threading.Event()

        def serve():
            conn, _ = server.accept()
            conn.sendall(b"PJLINK 0\r")
            go.wait(5)
            conn.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
            conn.close()  # a reset, not a FIN

        thread = threading.Thread(target=serve, daemon=True)
        thread.start()

        def reset_then_write(kind, data):
            go.set()
            time.sleep(0.1)  # the reset has arrived by the time the line is written

        with contextlib.closing(server):
            net = RecordingNet(server.getsockname()[1], on_write=reset_then_write)
            target = hwcheck.make_target(
                "127.0.0.1", fake=True, scale=SCALE, ports={"pjlink": server.getsockname()[1], "wol": 8096}
            )
            out = tempfile.mkdtemp(prefix="hwcheck-test-")
            transcript = hwcheck.Transcript(out, "t", hwcheck.Redactor(target.host))
            _TRANSCRIPTS.append(transcript)
            session = hwcheck.Session(
                hwcheck.STEP_BY_ID["C-end"], target, transcript=transcript, echo=lambda _: None, net=net
            )
            rec = session.pjlink("powr_q")  # raised ConnectionResetError, which stopped the whole step
            thread.join(5)
        self.assertEqual(rec["outcome"], "write_failed", rec)
        self.assertFalse(rec["written"])
        self.assertEqual(session.sent, [], "a write that failed is not a write that was made")
        self.assertEqual(net.unclosed(), [])
        self.assertFalse(session.changed)

    def test_a_search_that_cannot_be_sent_is_recorded_and_its_socket_closed(self):
        class Boom:
            closed = False

            def sendto(self, data, address):
                raise OSError(errno.ENETUNREACH, "Network is unreachable")

            def close(self):
                self.closed = True

        class BoomNet(Tripwire):
            def udp(self, bind=("", 0), broadcast=False):
                self.sock = Boom()
                return self.sock

        s = a_session(step="B3")
        s.net = BoomNet()
        s.search(capture=None, broadcast=True)  # a capture it never reaches
        self.assertTrue(s.net.sock.closed)
        self.assertEqual(s.sent, [])
        self.assertIn("unreachable", json.dumps([e for e in _events(s) if e["op"] == "search"]).lower())

    def test_a_udp_socket_that_cannot_bind_is_closed_not_leaked(self):
        holder = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.addCleanup(holder.close)
        holder.bind(("127.0.0.1", 0))
        made = []

        class Recording(socket.socket):
            def __init__(self, *args, **kwargs):
                super().__init__(*args, **kwargs)
                made.append(self)

        with mock.patch.object(socket, "socket", Recording), self.assertRaises(OSError):
            hwcheck.Net().udp(bind=("127.0.0.1", holder.getsockname()[1]))  # the port is in use
        self.assertEqual(len(made), 1)
        self.assertEqual(made[0].fileno(), -1, "the socket that asked for the port was closed")

    def test_a_port_held_for_the_tool_is_freed_when_it_binds_and_taken_again_when_it_closes(self):
        hold = PortHold()
        self.addCleanup(hold.release)
        port = hold.pick(("udp",))["udp"]
        net = RecordingNet(0, listen_hold=(hold, port))
        probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.addCleanup(probe.close)
        with self.assertRaises(OSError):
            probe.bind(("127.0.0.1", port))  # held: nobody else can have it
        sock = net.udp(bind=("127.0.0.1", port))  # the tool's bind frees it and takes it
        with self.assertRaises(OSError):
            probe.bind(("127.0.0.1", port))
        sock.close()
        self.assertEqual(net.unclosed(), [])
        with self.assertRaises(OSError):
            probe.bind(("127.0.0.1", port))  # held again between two listenings (B3 listens twice)
        net.udp(bind=("127.0.0.1", port)).close()
        hold.release()
        probe.bind(("127.0.0.1", port))  # released: free again

    def test_the_signal_handler_never_prints_through_the_buffered_stdout(self):
        read_fd, write_fd = os.pipe()
        self.addCleanup(lambda: [os.close(fd) for fd in (read_fd, write_fd) if _open(fd)])
        interrupt = threading.Event()
        handler = hwcheck.signal_handler(interrupt, fd=write_fd)

        class Raw(io.RawIOBase):
            def writable(self):
                return True

            def write(self, data):  # a signal arrives while the main thread is inside a buffered write
                handler(signal.SIGINT, None)
                return len(data)

        buffered = io.BufferedWriter(Raw(), buffer_size=1)
        buffered.write(b"a line the step is printing")  # a print in the handler would raise "reentrant call" here
        buffered.flush()
        self.assertTrue(interrupt.is_set())
        self.assertIn(b"interrupted (signal 2)", os.read(read_fd, 1000))
        handler(signal.SIGTERM, None)
        self.assertIn(b"ends by itself", os.read(read_fd, 1000))
        lines = []
        again = threading.Event()
        hwcheck.signal_handler(again, lines.append)(signal.SIGHUP, None)  # a caller's echo is used as it is
        self.assertTrue(again.is_set())
        self.assertTrue(lines[0].startswith("interrupted (signal 1)"))

    def test_a_write_that_changes_the_projector_is_a_change_and_a_read_is_not(self):
        s = a_session(step="C1")
        self.assertFalse(s.changed)
        s._note_write("inpt_q", "read", "pjlink", b"%1INPT ?\r")
        self.assertFalse(s.changed)
        s._note_write("rcnc_back", "key", "pjlink", b"%1RCNC 5\r")
        self.assertTrue(s.changed)

    def test_the_last_line_names_the_transcripts_relative_to_out(self):
        with fake() as pj:
            result = run(pj, "C-end")
            line = next(text for text in result.lines if text.startswith("Transcripts"))
            self.assertNotIn(result.out, line)
            self.assertNotIn("/", line)
            for path in (result.session.transcript.raw_path, result.session.transcript.redacted_path):
                self.assertIn(os.path.basename(path), line)
            self.assertIn("--out", line)

    def test_the_docstrings_say_what_runs(self):
        doc = " ".join(hwcheck.__doc__.split())
        for phrase in (
            "192.0.2.0/24",
            "198.51.100.0/24",
            "203.0.113.0/24",
            "documentation networks",
            "answer_discarded",
            "its length and a short hash",
            "unfinished verdict",
            "harmless and complete",
        ):
            self.assertIn(phrase, doc)
        self.assertIn("ASSUMED", hwcheck.fix_volume.__doc__)
        self.assertNotIn("clamps at its ends (FW", hwcheck.fix_volume.__doc__)
        for step in ("run_c8", "run_c9", "run_c10"):
            self.assertIn("port timing", " ".join(getattr(hwcheck, step).__doc__.split()), step)
        self.assertIn("port timing", " ".join(hwcheck.timeline.__doc__.split()))
        self.assertIn("E_pre_set_s", hwcheck.figures.__doc__)


# --- the constants mirror config.lua -----------------------------------------------------------------------------


class MirrorTest(unittest.TestCase):
    CONFIG = os.path.join(ROOT, "src", "awol_ltv3500", "projector", "config.lua")
    # hwcheck constant -> (config.lua name, divisor): the same value, in seconds where the Lua one is in ms
    MIRRORS = {
        "INPUT_AFTER_READY_S": ("INPUT_AFTER_READY_MS", 1000.0),
        "INPUT_RETRY_GAP_S": ("INPUT_RETRY_GAP_MS", 1000.0),
        "INPUT_TRIES_ON": ("INPUT_TRIES_ON", 1),
        "INPUT_WINDOW_ON_S": ("INPUT_WINDOW_ON_MS", 1000.0),
        "INPUT_HOLD_S": ("INPUT_HOLD_MS", 1000.0),
        "TVAPP_CONFIRMS": ("TVAPP_CONFIRMS", 1),
        "VOL_REPEAT_S": ("VOL_REPEAT_MS", 1000.0),
        "BOOT_SETTLE_S": ("BOOT_SETTLE_MS", 1000.0),
        "INPUT_SETTLE_S": ("INPUT_SETTLE_MS", 1000.0),
        "INPUT_TRIES": ("INPUT_TRIES", 1),
        "INPUT_WINDOW_S": ("INPUT_WINDOW_MS", 1000.0),
        "FRESH_S": ("FRESH_READ_MS", 1000.0),
        "WOL_BURST": ("WOL_BURST", 1),
        "WOL_BURST_GAP_S": ("WOL_BURST_GAP_MS", 1000.0),
        "WOL_REPEAT_S": ("WOL_REPEAT_MS", 1000.0),
        "WAKE_WINDOW_S": ("WAKE_WINDOW_MS", 1000.0),
        "OFF_MIN_HOLD_S": ("OFF_MIN_HOLD_MS", 1000.0),
        "OFF_WINDOW_S": ("OFF_WINDOW_MS", 1000.0),
        "REPLY_S": ("REPLY_MS", 1000.0),
        "K01_REPLY_S": ("K01_REPLY_MS", 1000.0),
        "AFH1_SEARCH_LISTEN_S": ("SEARCH_WINDOW_MS", 1000.0),
    }

    def constants(self):
        values = {}
        with open(self.CONFIG, encoding="utf-8") as handle:
            for line in handle:
                match = re.match(r"M\.([A-Z0-9_]+)\s*=\s*([0-9]+)\b", line)
                if match:
                    values[match.group(1)] = int(match.group(2))
        return values

    def test_the_session_constants_are_config_luas(self):
        lua = self.constants()
        self.assertGreater(len(lua), 30)
        for name, (lua_name, divisor) in self.MIRRORS.items():
            with self.subTest(name):
                self.assertIn(lua_name, lua, "config.lua has no %s" % lua_name)
                self.assertEqual(getattr(hwcheck, name), lua[lua_name] / divisor, "%s != %s" % (name, lua_name))

    def test_the_search_times_and_the_poll_are_config_luas(self):
        with open(self.CONFIG, encoding="utf-8") as handle:
            text = handle.read()
        match = re.search(r"M\.FOLLOW_WAKE_SEARCH_MS\s*=\s*\{([^}]*)\}", text)
        self.assertIsNotNone(match)
        self.assertEqual(tuple(int(n) / 1000.0 for n in match.group(1).split(",")), hwcheck.AFH1_SEARCH_AT_S)
        self.assertEqual(self.constants()["POLL_TRANSITION_MS"] / 1000.0, hwcheck.POLL_TRANSITION_S)
        self.assertEqual(self.constants()["CONFIRM_SILENCE_MS"] / 1000.0, hwcheck.CONFIRM_SILENCE_S)

    def test_the_timeline_and_the_standby_gaps_are_the_contracts(self):
        self.assertEqual(
            (
                hwcheck.TIMELINE_S,
                hwcheck.TIMELINE_INPT_EVERY_S,
                hwcheck.TIMELINE_AVMT_EVERY_S,
                hwcheck.TIMELINE_IRES_EVERY_S,
            ),
            (60.0, 2.0, 10.0, 5.0),
        )
        self.assertEqual((hwcheck.EAGER_SET_EVERY_S, hwcheck.EAGER_SETS_MAX, hwcheck.HOLD_S), (5.0, 10, 15.0))
        self.assertEqual(hwcheck.STANDBY_GAP_S, (31.0, 300.0))
        self.assertEqual([c[0] for c in hwcheck.CYCLES], ["1", "2a", "2b", "2c"])
        self.assertEqual([c[2] for c in hwcheck.CYCLES], [None, 31.0, 300.0, "random"])
        self.assertLess(hwcheck.EAGER_SETS_MAX, hwcheck.ABSOLUTE_CAP)


class StepListTest(unittest.TestCase):
    def test_part_c_is_in_the_order_of_the_contract_and_c0_is_first(self):
        self.assertEqual(
            [s.id for s in hwcheck.STEPS if s.part == "C"],
            ["C0", "C1", "C2", "C3", "C4", "C5", "C5a", "C5b", "C6", "C7", "C8", "C9", "C10", "C10b", "C11", "C12",
             "C12b", "C13", "C13b", "C14-H12", "C14-H13", "C14-H22", "C-end"],
        )  # fmt: skip
        self.assertNotIn("C14-H19", hwcheck.STEP_BY_ID)
        self.assertEqual([s.id for s in hwcheck.STEPS if s.part == "B"], ["B1", "B2", "B3"])
        for step_id in ("C0", "C5a", "C5b", "C10b", "C12b", "C13b"):
            self.assertTrue(hwcheck.STEP_BY_ID[step_id].runnable, step_id)
            self.assertTrue(hwcheck.STEP_BY_ID[step_id].room, step_id)
        for step in hwcheck.STEPS:  # every step that reads the owner's input says what he types
            if step.console:
                self.assertTrue(step.owner_input, step.id)
                self.assertTrue(step.part == "C")

    def test_the_steps_that_name_marks_name_only_marks_of_the_closed_set(self):
        with open(os.path.join(TOOLS, "hwcheck.py"), encoding="utf-8") as handle:
            source = handle.read()
        for match in re.finditer(r'owner_mark\("([^"]+)"\)', source):
            self.assertIn(match.group(1), hwcheck.MARK_KEYS)
        for match in re.finditer(r'\("(output away|output back|picture visible|laser lit|link back)"', source):
            self.assertIn(match.group(1), hwcheck.MARK_KEYS)

    def test_show_prints_what_the_owner_types_and_the_new_host(self):
        shown = []
        self.assertEqual(hwcheck.main(["show", "C12b"], echo=shown.append), 0)
        text = "\n".join(shown)
        self.assertIn("--new-host", text)
        self.assertIn("dhcp_back=done", text)
        self.assertIn("AFH1", text)
        shown = []
        hwcheck.main(["show", "C0"], echo=shown.append)
        self.assertIn("ires-verdict.json", "\n".join(shown))


if __name__ == "__main__":
    unittest.main()

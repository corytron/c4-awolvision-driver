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

Against the real fake (tools/fakepj/server.py, docs/fake-projector-design.md §7.4) on 127.0.0.1, every port picked
by the system, at time scale SCALE, so no wait is longer than a fraction of a second. For the whole module a guard
refuses any connect or datagram to an address that is not loopback, and records it so the test fails: no test can
reach the house. Placeholders only; addresses a test needs refused are built at run time.

Run: python3 -m unittest tools.tests.test_hwcheck -v
"""

import argparse
import concurrent.futures
import contextlib
import dataclasses
import io
import ipaddress
import json
import os
import re
import signal
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from unittest import mock

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT = os.path.dirname(TOOLS)
sys.path.insert(0, TOOLS)

import hwcheck  # noqa: E402
from fakepj import server  # noqa: E402

SCALE = 200.0
PLACEHOLDER_MAC = "00:00:5e:00:53:01"
OTHER_MAC = "00:00:5e:00:53:02"
LAN_HOST = "10.0.2.160"  # the placeholder projector: only the pure checks see it, nothing contacts it
OTHER_LOOPBACK = ".".join(["127", "1", "2", "3"])
NOT_LOCAL = ".".join(["100", "64", "0", "1"])  # shared address space (RFC 6598): not a private network

# --- nothing leaves loopback -------------------------------------------------------------------------------------

_ESCAPES = []
_ORIGINAL = {}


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
    for name in ("connect", "connect_ex", "sendto"):
        _ORIGINAL[name] = getattr(socket.socket, name)
        setattr(socket.socket, name, _guarded(name))


def tearDownModule():
    try:
        for result in _ALL.values():
            result.stack.close()
    finally:
        for name, original in _ORIGINAL.items():
            setattr(socket.socket, name, original)
    if _ESCAPES:
        raise AssertionError("a test tried to reach a non-loopback address: %r" % _ESCAPES)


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
        if self.closed is None:
            self.closed = time.monotonic()
            self._net.closed(self)
        return self._sock.close()


class RecordingNet(hwcheck.Net):
    """Records every socket of a run: TCP 4352 connections (open at once, writes, gaps), 4660 writes, datagrams."""

    def __init__(self, pjlink_port):
        self.pjlink_port = pjlink_port
        self.lock = threading.Lock()
        self.open_pj = 0
        self.max_open_pj = 0
        self.pj = []  # every TCP 4352 attempt: _Tracked, or (t, outcome) for a failed connect
        self.writes = []  # (kind, bytes)
        self.datagrams = []  # (address, bytes)
        self.hosts = set()

    def tcp(self, host, port, timeout, nodelay=False):
        self.hosts.add(host)
        if not ipaddress.ip_address(host).is_loopback:
            raise AssertionError("a TCP connect to a non-loopback host")
        sock, outcome = super().tcp(host, port, timeout, nodelay)
        kind = "pjlink" if port == self.pjlink_port else "k01"
        if sock is None:
            if kind == "pjlink":
                with self.lock:
                    self.pj.append((time.monotonic(), outcome))
            return None, outcome
        tracked = _Tracked(sock, self, kind, port)
        if kind == "pjlink":
            with self.lock:
                self.open_pj += 1
                self.max_open_pj = max(self.max_open_pj, self.open_pj)
                self.pj.append(tracked)
        return tracked, outcome

    def udp(self, bind=("", 0), broadcast=False):
        if broadcast:
            raise AssertionError("a broadcast socket in a fake run")
        return _Tracked(super().udp(bind, broadcast), self, "udp", None)

    def icmp(self):
        raise AssertionError("ping in a fake run")

    def written(self, tracked, data):
        with self.lock:
            self.writes.append((tracked.kind, data))

    def datagram(self, address, data):
        if not ipaddress.ip_address(address[0]).is_loopback:
            raise AssertionError("a datagram to a non-loopback address")
        with self.lock:
            self.datagrams.append((address, data))

    def closed(self, tracked):
        if tracked.kind == "pjlink":
            with self.lock:
                self.open_pj -= 1


def free_udp_port():
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


@contextlib.contextmanager
def fake(scale=SCALE, **options):
    options.setdefault("start", "on")
    with server.start(profile="ltv3500pro", time_scale=scale, **options) as pj:
        yield pj


def target_for(pj, *, mac=None, listen=None, scale=SCALE):
    ports = dict(pj.ports)
    ports["listen"] = listen or 0
    return hwcheck.make_target("127.0.0.1", fake=True, mac=mac or pj.mac, scale=scale, ports=ports)


def press_power_when_asked(pj):
    def on_owner(text):
        if "press the power key" in text or "switch it on with its remote" in text:
            threading.Timer(0.02, pj.key, ["power"]).start()

    return on_owner


@dataclasses.dataclass
class Run:
    step: str
    status: int
    session: object
    lines: list
    out: str
    net: object
    pj: object = None


def run(pj, step, *, options=None, room=True, net=None, interrupt=None, on_owner=None, mac=None, listen=None,
        out=None, rng=None):  # fmt: skip
    lines = []
    out = out or tempfile.mkdtemp(prefix="hwcheck-test-")
    if listen is None:
        listen = free_udp_port()
    pj.search_reply_port = listen
    if step == "C12":
        pj.set_notify(("127.0.0.1", listen))
    net = net or RecordingNet(pj.ports["pjlink"])
    status, session = hwcheck.run_step(
        step,
        target_for(pj, mac=mac, listen=listen),
        out=out,
        room_is_free=room,
        options=options,
        interrupt=interrupt,
        echo=lines.append,
        net=net,
        on_owner=on_owner if on_owner is not None else press_power_when_asked(pj),
        rng=rng,
        lead_s=0,
    )
    return Run(step, status, session, lines, out, net, pj)


def declared_bytes(step):
    allowed = {hwcheck.PJLINK[name].line for name in step.lines}
    for name in step.frames:
        allowed.update(hwcheck.K01[name].writes)
    for name in step.datagrams:
        allowed.add(hwcheck.DATAGRAMS[name].line)
    return allowed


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


# Every runnable step, with what it needs; run once, in parallel, and shared by the tests of rules 1 to 5.
RUNS = (
    ("B1", {}),
    ("B2", {}),
    ("B3", {}),
    ("C1", {}),
    ("C2", {}),
    ("C3", {}),
    ("C4", {}),
    ("C5", {}),
    ("C7", {}),
    ("C8", {}),
    ("C9", {}),
    ("C10", {}),
    ("C11", {"off": "standby"}),
    ("C11", {"off": "remote"}),
    ("C12", {"off": "standby"}),
    ("C13", {"off": "standby"}),
    ("C13", {"off": "shutdown"}),
    ("C14-H19", {}),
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
                "--fake",
                "--time-scale",
                "--pjlink-port",
                "--k01-port",
                "--udp-port",
                "--wol-port",
                "--listen-port",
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
                self.assertIn(result.status, (0,), "\n".join(result.lines[-15:]))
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
                self.assertEqual(result.status, 0, "\n".join(result.lines[-10:]))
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
            watch(lambda: pj.get("laser") is False, stop.set)
            result = run(pj, "C5", interrupt=stop)
            self.assertEqual(result.status, 3, "\n".join(result.lines[-10:]))
            self.assertTrue(result.session.interrupted)
            restored(self, pj)
            self.assertIn("interrupted", [r["op"] for r in _records(result)])

    def test_rule4_interrupted_in_standby_wakes_it_and_restores_the_input(self):
        with fake() as pj:
            stop = threading.Event()
            watch(lambda: pj.get("power") == "standby", stop.set)
            result = run(pj, "C9", interrupt=stop)
            self.assertEqual(result.status, 3, "\n".join(result.lines[-10:]))
            restored(self, pj)
            self.assertEqual(pj.count(kind="rx", server="k01", frame="power_off"), 1)
            self.assertGreaterEqual(pj.count(kind="wol", verdict="woke"), 1)

    def test_rule4_interrupted_right_after_the_off_watches_before_it_decides(self):
        with fake() as pj:
            stop = threading.Event()
            watch(lambda: pj.count(kind="rx", server="k01", frame="power_off") >= 1, stop.set)
            result = run(pj, "C9", interrupt=stop)
            self.assertEqual(result.status, 3, "\n".join(result.lines[-10:]))
            restored(self, pj)
            restore = [r for r in _records(result) if r.get("op") == "restore"][-1]
            self.assertEqual(restore["done"].get("off_watched"), "silent")
            self.assertEqual(pj.count(kind="rx", server="k01", frame="power_off"), 1)

    def test_rule4_a_lost_reply_to_the_standby_is_never_repeated(self):
        with fake() as pj:
            pj.fault("lose_reply", server="k01", match="power_off")
            result = run(pj, "C9")
            self.assertEqual(result.status, 0, "\n".join(result.lines[-10:]))
            restored(self, pj)
            self.assertEqual(pj.count(kind="rx", server="k01", frame="power_off"), 1)
            self.assertEqual(pj.count(action="power:standby_key"), 1)
        with fake() as pj:  # lost replies to an input query and set after the home key: the read-back decides
            watch(
                lambda: pj.count(kind="rx", server="pjlink", cmd="RCNC 8") >= 1,
                lambda: pj.fault("lose_reply", server="pjlink", match="INPT", count=2),
            )
            result = run(pj, "C3")
            self.assertEqual(result.status, 0, "\n".join(result.lines[-10:]))
            restored(self, pj)
            self.assertEqual(pj.count(kind="rx", server="pjlink", cmd="RCNC 8"), 1)

    def test_rule4_an_off_that_does_not_land_is_not_repeated(self):
        with fake() as pj:
            # The standby waits ten minutes before it acts: inside the step's window the projector stays on.
            pj.fault("reply_delay", server="k01", match="power_off", ms=600000, phase="before_action")
            result = run(pj, "C13", options={"off": "standby"})
            self.assertEqual(result.status, 0, "\n".join(result.lines[-10:]))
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
                self.assertEqual(len(refusals), 1, "\n".join(result.lines[-10:]))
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
            self.assertEqual(result.status, 1)
            self.assertIn("error", [r["op"] for r in _records(result)])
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
        with fake(scale=20.0) as pj, tempfile.TemporaryDirectory() as out:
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
                "20",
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
    b"%1AVMT 21\r",
    b"%1AVMT 31\r",
)
V23_K01 = (
    b"k01sA000\r",
    b"k01sA001\r",
    b"k01sP050\r",
    b"k01sP200\r",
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
    b"k01sU009\r",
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


if __name__ == "__main__":
    unittest.main()

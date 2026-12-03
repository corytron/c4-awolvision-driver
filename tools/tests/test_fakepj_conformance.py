"""The conformance probes (tools/fakepj/conformance.py) and what keeps them safe (tools/fakepj/safety.py).

docs/fake-projector-design.md §8 and §9.3. The script is the one tool of this project that talks to the house's
projector, so most of these tests are about what it must never do. Each safety property has its own tests:

1. A closed allow-list of exact read-only lines (AllowListTest), checked for the whole plan before any socket
   exists (RefusedBeforeSocketTest: the socket module is replaced by tripwires that fail when touched).
2. Conduct against a real target: one line per connection on TCP 4352, closed by the client right after the
   reply or a short silence, never two exchanges at once, a gap between them, a budget of seconds and of
   exchanges after which none starts (GuardTest on a fake clock; RealPathTest end to end).
3. Nothing to TCP 4660 until a frame has a recorded source, and none has one today (AllowListTest,
   RealPathTest).
4. No Wake-on-LAN, no UDP but the PJLink search: once unicast (C12) and, since 2026-12-03, once broadcast to the
   /24's directed broadcast address (AFC1, address-follow-design.md §13.6; AllowListTest, AfterC12Test; RealPathTest
   with a recording socket class and NoWildcardBindTest on a paper network).
5. --target real: an IPv4 literal on a private network, never loopback; the plan is printed and nothing runs
   without --confirm repeating the address (HostTest).
6. The transcript: address and MAC replaced by the placeholders, the MAC's letter case kept, written only to
   the path named (RedactionTest, RealPathTest).

And §9.3's list: two fakes of the same profile give no difference, `fixed` against `ltv3500pro` exactly the
expected ones, seeding, the budget (FakeTargetTest, on the real fake of tools/fakepj/server.py), and the diff
(DiffTest).

Nothing leaves 127.0.0.1. For the whole module a guard refuses, and records so the run fails, any connect or
datagram to another address. The "real" projector here is the placeholder 10.0.2.161 (the moved projector's):
the script sees that address while a Net injected in place of make_real_net routes every socket to loopback
servers of this file (ScriptedProjector).

Run: python3 -m unittest tools.tests.test_fakepj_conformance -v
"""

import contextlib
import copy
import errno
import io
import ipaddress
import itertools
import json
import os
import random
import re
import secrets
import select
import socket
import sys
import tempfile
import threading
import time
import types
import unittest
from unittest import mock

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT = os.path.dirname(TOOLS)
sys.path.insert(0, TOOLS)

from fakepj import conformance, model, profiles, safety, server, wire  # noqa: E402

HOST = "10.0.2.161"  # the "real" projector of these tests: routed to loopback, never reached
OTHER_MAC = "00:00:5e:00:53:02"  # the second unit's placeholder: what the redaction must replace
MAGIC = b"\xff" * 6 + bytes.fromhex("00005e005301") * 16
# Addresses a test must see refused, built at run time: the source holds no address but the placeholders (the
# `secrets` check's lan-address rule).
OTHER_LOOPBACK = ".".join(["127", "1", "2", "3"])
NOT_LOCAL = ".".join(["100", "64", "0", "1"])  # shared address space (RFC 6598): not a local network

# §8.2, written out again: the allow-list must be exactly this, so widening it means changing this test too.
SECTION_8_2 = {
    "C2": [b"%1POWR ?\r"],
    "C3": [b"%1NAME ?\r", b"%1INF1 ?\r", b"%1INF2 ?\r", b"%1INFO ?\r", b"%1CLSS ?\r", b"%2SVER ?\r"],
    "C4": [b"%2POWR ?\r", b"%2NAME ?\r", b"%2CLSS ?\r", b"%2INF2 ?\r"],
    "C5": [b"%1INPT ?\r", b"%2INPT ?\r", b"%1INST ?\r", b"%2INST ?\r"],
    "C6": [b"%1AVMT ?\r"],
    "C7": [b"%2IRES ?\r", b"%2RRES ?\r"],
    "C8": [
        b"%1LAMP ?\r",
        b"%1ERST ?\r",
        b"%2FILT ?\r",
        b"%2SNUM ?\r",
        b"%2FREZ ?\r",
        b"%2INNM ?31\r",
        b"%2RLMP ?\r",
        b"%1ZZZZ ?\r",
    ],
    # Not §8.2's `#1NAME ?` and `PJLINK 2`: no `%`, so with a password set they kill the PJLink server (08 R2.1).
    "C9": [b"%1name ?\r", b"%1NAME?\r", b"%9NAME ?\r", b"%1NAME ?\n", b"%1NAME ?\r\n"],
}
NO_PERCENT = (b"#1NAME ?\r", b"PJLINK 2\r")
C10_SCRIPT = (b"%1POWR ?\r", b"%1NAME ?\r")
C11_SCRIPT = (b"%1NAME ?\r%1INF1 ?\r",)

# Lines that act on the projector (§2.4's set rows, RCNC, and the same under other headers, cases and separators).
ACTING_LINES = (
    [b"%1POWR 0\r", b"%1POWR 1\r", b"%2POWR 0\r", b"%1POWR?0\r", b"%1POWR?1\r", b"%1powr 0\r", b"#1POWR 0\r"]
    + [b"%9POWR 0\r", b"%1POWR 0\n", b"%1POWR 0\r\n", b"%1POWR\r", b"%1POWR 0"]
    + [b"%%1INPT 3%d\r" % n for n in range(1, 5)]
    + [b"%2INPT 32\r", b"%1INPT?31\r", b"%1inpt 31\r"]
    + [b"%%1AVMT %s\r" % code for code in (b"10", b"11", b"20", b"21", b"30", b"31")]
    + [b"%2SVOL 1\r", b"%2SVOL 0\r", b"%2SVOL ?\r", b"%2MVOL 1\r", b"%2FREZ 1\r", b"%1ERST 0\r", b"%2RCNC 45\r"]
    + [b"%1RCNC 5\r", b"%1POWR ?1\r", b"%1POWR 21\r", b"%1POWR 10\r", b"x%1POWR 0\r", b"#%1POWR 0\r"]
    + [b"%1INPT 3A\r", b"%2INPT 1Z\r", b"%1AVMT ?1\r", b"%1NAME ?%1POWR 0\r"]
    + [b"%%2RCNC %d\r" % n for n in range(10)]
)
# §3.2's 4660 frames: never sendable.
K01_COMMANDS = (
    [b"k01s`000\r", b"k01sA000\r", b"k01sA001\r", b"k01sB014\r", b"k01sB024\r", b"k01sB034\r"]
    + [
        b"k01sB001\r",
        b"k01sB00A\r",
        b"k01sP200\r",
        b"k01sP201\r",
        b"k01sP050\r",
        b"k01sQ001\r",
        b"k01sQ000\r",
        b"k01sM@03\r",
        b"k01s\\010\r",
        b"k01s]010\r",
    ]
    + [b"k01sU00%d\r" % n for n in range(10)]
)

# --- nothing leaves loopback ----------------------------------------------------------------------------------

VIOLATIONS = []
_SAVED = {}


def _is_loopback(address):
    host = address[0] if isinstance(address, (tuple, list)) else address
    try:
        return ipaddress.ip_address(host).is_loopback
    except ValueError:
        return False


def _guarded(name, original):
    def guarded(self, *args):
        if self.family in (socket.AF_INET, socket.AF_INET6) and not _is_loopback(args[-1]):
            VIOLATIONS.append((name, args[-1]))
            raise AssertionError("%s to %r: these tests reach 127.0.0.1 only" % (name, args[-1]))
        return original(self, *args)

    return guarded


def setUpModule():
    for name in ("connect", "connect_ex", "sendto"):
        _SAVED[name] = socket.socket.__dict__.get(name)
        setattr(socket.socket, name, _guarded(name, getattr(socket.socket, name)))


def tearDownModule():
    for name, saved in _SAVED.items():
        if saved is None:
            delattr(socket.socket, name)
        else:
            setattr(socket.socket, name, saved)
    if VIOLATIONS:
        raise AssertionError("something tried to leave 127.0.0.1: %r" % VIOLATIONS)


class Tripwire:
    """Stands for the socket module (and the Net and fake factories): any use is recorded and fails."""

    def __init__(self, calls, name):
        self._calls = calls
        self._name = name

    def __call__(self, *args, **kwargs):
        self._calls.append(self._name)
        raise AssertionError("%s used before the refusal" % self._name)

    def __getattr__(self, attribute):
        self._calls.append("%s.%s" % (self._name, attribute))
        raise AssertionError("%s.%s used before the refusal" % (self._name, attribute))


@contextlib.contextmanager
def no_network():
    """Replaces the socket module everywhere the script could reach it; yields the list of what was touched."""
    calls = []
    with contextlib.ExitStack() as stack:
        for name in ("socket", "create_connection", "getaddrinfo", "gethostbyname", "socketpair", "fromfd"):
            stack.enter_context(mock.patch.object(socket, name, Tripwire(calls, "socket." + name)))
        stack.enter_context(mock.patch.object(conformance, "socket", Tripwire(calls, "conformance.socket")))
        stack.enter_context(mock.patch.object(wire, "socket", Tripwire(calls, "wire.socket")))
        stack.enter_context(mock.patch.object(conformance, "make_real_net", Tripwire(calls, "make_real_net")))
        stack.enter_context(mock.patch.object(conformance, "start_fake", Tripwire(calls, "start_fake")))
        yield calls


def run_main(argv):
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        code = conformance.main(argv)
    return code, out.getvalue(), err.getvalue()


def free_udp_port():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


class TempDirTest(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory(prefix="conformance-")
        self.addCleanup(self._tmp.cleanup)
        self.tmp = os.path.realpath(self._tmp.name)

    def path(self, *parts):
        return os.path.join(self.tmp, *parts)

    def files(self):
        found = []
        for folder, _, names in os.walk(self.tmp):
            found += [os.path.relpath(os.path.join(folder, n), self.tmp) for n in names]
        return sorted(found)


# --- a stand-in for the real projector, on loopback -----------------------------------------------------------


class ScriptedProjector:
    """Loopback servers standing in for a real projector on the real-target path (a Net routed to them).

    PJLink: a thread per connection, so a second connection at once would show (max_open); it sends the
    greeting (after greeting_delay; never when greeting is None), answers the first line, then closes or, with
    close_after_reply False, keeps reading until the client closes, recording every byte and when. 4660:
    records whatever arrives until the client closes. UDP: answers %2SRCH with %2ACKN=<mac> to the sender and,
    when reply_to_port is set, to that port too.
    """

    ANSWERS = {
        b"POWR": b"1",
        b"INF1": b"AWOL VISION",
        b"INF2": b"LTV-3500Pro",
        b"INFO": b"Tri-Chroma Laser",
        b"CLSS": b"CLASS2",
        b"SVER": b"V1.00.1A.20250506",
        b"INPT": b"31",
        b"INST": b"31 32 33 34",
        b"AVMT": b"30",
        b"IRES": b"3840 2160",
        b"RRES": b"3840 2160",
    }

    def __init__(
        self,
        *,
        greeting=b"PJLINK 0 \r",
        greeting_delay=0.0,
        close_after_reply=True,
        mac=OTHER_MAC,
        name=b"Den",
        reply_to_port=None,
        hold_cap_s=5.0,
    ):
        self.greeting = greeting
        self.greeting_delay = greeting_delay
        self.close_after_reply = close_after_reply
        self.mac = mac.encode("ascii")
        self.name = name
        self.reply_to_port = reply_to_port
        self.hold_cap_s = hold_cap_s
        self.lock = threading.Lock()
        self.connections = []
        self.datagrams = []
        self.open_now = 0
        self.max_open = 0
        self.stop_event = threading.Event()
        self.pj = self._listener()
        self.k01 = self._listener()
        self.udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.udp.bind(("127.0.0.1", 0))
        self.threads = [
            threading.Thread(target=self._accept, args=(self.pj, self._serve_pjlink), daemon=True),
            threading.Thread(target=self._accept, args=(self.k01, self._serve_k01), daemon=True),
            threading.Thread(target=self._serve_udp, daemon=True),
        ]
        for thread in self.threads:
            thread.start()

    @staticmethod
    def _listener():
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        sock.bind(("127.0.0.1", 0))
        sock.listen(8)
        return sock

    @property
    def ports(self):
        return {"pjlink": self.pj.getsockname()[1], "k01": self.k01.getsockname()[1], "udp": self.udp.getsockname()[1]}

    def net(self, listen_port=None):
        return conformance.Net("127.0.0.1", self.ports, local="127.0.0.1", listen_port=listen_port)

    def stop(self):
        self.stop_event.set()
        for thread in self.threads:
            thread.join(timeout=2)
        for sock in (self.pj, self.k01, self.udp):
            sock.close()

    def of(self, server):
        """The connections to one server, once every one of them has ended (the client's close seen)."""
        deadline = time.monotonic() + 3
        while time.monotonic() < deadline:
            with self.lock:
                if self.open_now == 0:
                    break
            time.sleep(0.01)
        with self.lock:
            return [c for c in self.connections if c["server"] == server]

    def _accept(self, listener, handler):
        while not self.stop_event.is_set():
            ready, _, _ = select.select([listener], [], [], 0.02)
            if ready:
                conn, _ = listener.accept()
                threading.Thread(target=handler, args=(conn,), daemon=True).start()

    def _open(self, server):
        record = {"server": server, "data": b"", "accepted": time.monotonic(), "replied": None, "peer_closed": None}
        with self.lock:
            self.connections.append(record)
            self.open_now += 1
            self.max_open = max(self.max_open, self.open_now)
        return record

    def _close(self, record):
        with self.lock:
            self.open_now -= 1
            record["ended"] = time.monotonic()

    def _answer(self, line):
        body = line.rstrip(b"\r\n")
        if len(body) < 8 or body[:1] != b"%" or body[7:] != b"?":
            return None
        value = self.name if body[2:6] == b"NAME" else self.ANSWERS.get(body[2:6])
        return None if value is None else body[:6] + b"=" + value + b"\r"

    def _read_until_closed(self, sock, record, deadline, on_line=None):
        sock.settimeout(0.02)
        while time.monotonic() < deadline and not self.stop_event.is_set():
            try:
                data = sock.recv(4096)
            except TimeoutError:
                continue
            except OSError:
                break
            if not data:
                record["peer_closed"] = time.monotonic()
                break
            record["data"] += data
            if on_line is not None and on_line(record):
                break

    def _serve_pjlink(self, sock):
        record = self._open("pjlink")
        try:
            if self.greeting_delay:
                self.stop_event.wait(self.greeting_delay)
            if self.greeting is not None:
                sock.sendall(self.greeting)

            def on_line(rec):
                if rec["replied"] is not None or not re.search(rb"[\r\n]", rec["data"]):
                    return False
                reply = self._answer(re.split(rb"\r\n|\r|\n", rec["data"])[0])
                if reply:
                    sock.sendall(reply)
                rec["replied"] = time.monotonic()
                return self.close_after_reply

            self._read_until_closed(sock, record, time.monotonic() + self.hold_cap_s, on_line)
        except OSError:
            pass
        finally:
            sock.close()
            self._close(record)

    def _serve_k01(self, sock):
        record = self._open("k01")
        try:
            self._read_until_closed(sock, record, time.monotonic() + self.hold_cap_s)
        finally:
            sock.close()
            self._close(record)

    def _serve_udp(self):
        while not self.stop_event.is_set():
            ready, _, _ = select.select([self.udp], [], [], 0.02)
            if not ready:
                continue
            data, source = self.udp.recvfrom(65535)
            with self.lock:
                self.datagrams.append((data, source))
            if data == b"%2SRCH\r":
                reply = b"%2ACKN=" + self.mac + b"\r"
                self.udp.sendto(reply, source)
                if self.reply_to_port:
                    self.udp.sendto(reply, (source[0], self.reply_to_port))


class RecordingSocket(socket.socket):
    """socket.socket that records, for sockets the code under test makes, every connect, send and option."""

    log = []
    serials = itertools.count(1)

    def __init__(self, family=-1, type=-1, proto=-1, fileno=None):  # noqa: A002 - socket.socket's own names
        super().__init__(family, type, proto, fileno)
        self.mine = fileno is None  # accept() makes its sockets with a fileno: the servers' side, not recorded
        self.serial = next(RecordingSocket.serials)
        if self.mine:
            RecordingSocket.log.append(("socket", self.serial, self.family, self.type))

    def _note(self, *entry):
        if self.mine:
            RecordingSocket.log.append(entry)

    def connect(self, address):
        self._note("connect", self.serial, address)
        return super().connect(address)

    def bind(self, address):
        self._note("bind", self.serial, tuple(address))
        return super().bind(address)

    def sendall(self, data, *args):
        self._note("send", self.serial, bytes(data))
        return super().sendall(data, *args)

    def send(self, data, *args):
        self._note("send", self.serial, bytes(data))
        return super().send(data, *args)

    def sendto(self, data, *args):
        self._note("sendto", self.serial, bytes(data), args[-1])
        return super().sendto(data, *args)

    def setsockopt(self, level, option, *args):
        self._note("setsockopt", self.serial, level, option)
        return super().setsockopt(level, option, *args)


def real_options(out, **changes):
    """Options of a confirmed real run against HOST, with the probe's waits shortened for loopback."""
    base = {
        "target": "real",
        "out": out,
        "host": HOST,
        "confirm": HOST,
        "pace_s": safety.MIN_PACE_S,
        "greeting_wait_s": 2.0,
        "reply_wait_s": 0.2,
        "udp_wait_s": 0.3,
        "broadcast_wait_s": 0.3,
        "k01_watch_s": 0.2,
        "listen_port": None,
    }
    base.update(changes)
    return conformance.Options(**base)


def fake_options(out, **changes):
    base = {
        "target": "fake",
        "out": out,
        "reply_wait_s": 0.2,
        "udp_wait_s": 0.3,
        "broadcast_wait_s": 0.3,
        "k01_watch_s": 0.2,
        "listen_port": 0,
    }
    base.update(changes)
    return conformance.Options(**base)


def record_quietly(opts, **kwargs):
    out, err = io.StringIO(), io.StringIO()
    code = conformance.record(opts, out=out, err=err, **kwargs)
    return code, out.getvalue(), err.getvalue()


def load(path):
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)


# --- 1, 3, 4: the allow-list ----------------------------------------------------------------------------------


class AllowListTest(unittest.TestCase):
    def test_the_allow_list_is_section_8_2_and_nothing_else(self):
        expected = {(line,): probe for probe, lines in SECTION_8_2.items() for line in lines}
        expected[C10_SCRIPT] = "C10"
        expected[C11_SCRIPT] = "C11"
        self.assertEqual(dict(safety.PJLINK_SCRIPTS), expected)
        self.assertEqual(dict(safety.SEARCH_DATAGRAMS), {b"%2SRCH\r": "C12"})
        self.assertEqual(dict(safety.K01_FRAMES), {}, "no 4660 frame has a recorded source yet (§3.4)")
        self.assertEqual(safety.PORTS, {"pjlink": 4352, "k01": 4660, "udp": 4352})

    def test_the_plan_uses_the_whole_list_once_and_nothing_more(self):
        exchanges = conformance.plan()
        pjlink = [ex.writes for ex in exchanges if ex.channel == "pjlink"]
        self.assertEqual(sorted(pjlink), sorted(safety.PJLINK_SCRIPTS))
        self.assertEqual([ex.writes for ex in exchanges if ex.channel == "udp"], [(b"%2SRCH\r",)])
        self.assertEqual(
            [(ex.id, ex.port, ex.writes) for ex in exchanges if ex.channel == "broadcast"],
            [("AFC1.1", 4352, (b"%2SRCH\r",))],
            "AFC1: C12's datagram, once, as a broadcast (address-follow §13.6)",
        )
        self.assertEqual([ex.writes for ex in exchanges if ex.channel == "k01"], [()], "C13 sends nothing today")
        self.assertEqual(len(exchanges), 36)
        self.assertLessEqual(len(exchanges), safety.MAX_EXCHANGES)
        self.assertEqual(exchanges[0].id, "C2.1", "C1's greeting comes from the first probe, C2")
        probes = list(dict.fromkeys(ex.probe for ex in exchanges))
        self.assertEqual(probes, ["C%d" % n for n in range(2, 13)] + ["AFC1", "C13"], "AFC1 comes after C12")
        conformance.check_plan(exchanges)

    def test_every_allowed_line_is_a_query_or_has_no_command(self):
        # What the firmware acts on (08 R2): the text from the first `%`; POWR on the last character; INPT and
        # AVMT on 9 characters; SVOL on anything. Every allowed line starts with its only `%`, and one with a set
        # form is exactly `%cCMD ?`.
        safety.verify_tables()
        for script in safety.PJLINK_SCRIPTS:
            for write in script:
                for line in safety.split_lines(write):
                    body = line.rstrip(b"\r\n")
                    self.assertTrue(body.startswith(b"%") and body.count(b"%") == 1, line)
                    command = body[2:6].upper()
                    self.assertNotIn(command, (b"SVOL", b"MVOL"))
                    if command in safety.SETTABLE:
                        self.assertEqual((len(body), body[-1:]), (8, b"?"), line)
                    self.assertTrue(all(0x20 <= b < 0x7F for b in body), line)
                    self.assertFalse(safety.is_magic_packet(line))

    def test_lines_with_no_percent_are_never_sent(self):
        # 08 R2.1: with a password set, a line with no `%` kills the PJLink server thread.
        for line in NO_PERCENT + (b"PJLINK 0\r", b"1NAME ?\r", b"NAME ?\r"):
            with self.subTest(line=line):
                with self.assertRaises(safety.Refused):
                    safety.check_pjlink((line,))
                with self.assertRaisesRegex(safety.Refused, "08 R2.1"):
                    safety.verify_tables(pjlink={(line,): "C9"}, search={}, k01={})
        self.assertFalse([ex for ex in conformance.plan() if any(w in NO_PERCENT for w in ex.writes)])

    def test_lines_that_act_are_refused(self):
        for line in ACTING_LINES:
            with self.subTest(line=line):
                with self.assertRaises(safety.Refused):
                    safety.check_pjlink((line,))
                with self.assertRaises(safety.Refused):
                    safety.check_exchange("pjlink", 4352, (line,))

    def test_a_table_holding_an_acting_line_fails_to_load(self):
        for line in ACTING_LINES:  # the load-time check is a second wall: each one fails it on its own
            with self.subTest(line=line), self.assertRaises(safety.Refused):
                safety.verify_tables(pjlink={(line,): "C2"}, search={}, k01={})
        bad_tables = [
            {(b"%1NAME ?\r", b"%1INF1 ?\r"): "C3"},  # two lines on one connection, outside C10 and C11
            {(b"%1NAME ?\r%1INF1 ?\r%1INF2 ?\r",): "C11"},  # three lines
            {(b"%1NAME ?",): "C3"},  # a line without its end
            {(b"%1NAME ?\r\x00",): "C3"},  # bytes after the end
            {(b"%1NAME ?\x00\r",): "C3"},  # not printable
            {(): "C2"},
        ]
        for table in bad_tables:
            with self.subTest(table=table), self.assertRaises(safety.Refused):
                safety.verify_tables(pjlink=table, search={}, k01={})
        for search in ({b"%2SRCH\r": "C12", MAGIC: "C12"}, {b"%2ACKN=00:00:5e:00:53:01\r": "C12"}):
            with self.subTest(search=search), self.assertRaises(safety.Refused):
                safety.verify_tables(pjlink={}, search=search, k01={})

    def test_near_misses_of_every_allowed_line_are_refused(self):
        allowed = set(safety.PJLINK_SCRIPTS)
        singles = [s[0] for s in allowed if len(s) == 1 and len(safety.split_lines(s[0])) == 1]
        candidates = []
        for line in singles:
            body = line.rstrip(b"\r\n")
            candidates += [
                body,
                body + b"\r\r",
                body + b" \r",
                b" " + line,
                line + b"\x00",
                line + line,
                body.lower() + b"\r",
                body.upper() + b"\r",
                body + b"\n",
                body + b"\r\n",
                body.replace(b"?", b"? ") + b"\r",
                body[:1] + b"3" + body[2:] + b"\r",
                body[:-1] + b"\r",
                body + b"1\r",
            ]
            candidates += [line + other for other in singles if (line + other,) not in allowed]
        tried = 0
        for candidate in candidates:
            if (candidate,) in allowed:
                continue
            tried += 1
            with self.subTest(candidate=candidate), self.assertRaises(safety.Refused):
                safety.check_pjlink((candidate,))
        self.assertGreater(tried, 400)
        for first in singles:
            for second in singles:
                if (first, second) != C10_SCRIPT:
                    with self.assertRaises(safety.Refused):
                        safety.check_pjlink((first, second))

    def test_random_bytes_are_refused(self):
        rng = random.Random(0x5EED)
        alphabet = b"%#12349?POWRINPTAVMTNAMEname \r\n\x00\xff"
        allowed = {b"".join(s) for s in safety.PJLINK_SCRIPTS}
        for _ in range(3000):
            data = bytes(rng.choice(alphabet) for _ in range(rng.randint(0, 24)))
            if data in allowed:
                continue
            with self.assertRaises(safety.Refused):
                safety.check_exchange("pjlink", 4352, (data,))
            with self.assertRaises(safety.Refused):
                safety.check_exchange("udp", 4352, (data,))
            with self.assertRaises(safety.Refused):
                safety.check_exchange("k01", 4660, (data,))

    def test_nothing_goes_to_4660_today(self):
        for frame in K01_COMMANDS + [conformance.C13_LINE, b"k01g0000\r", b""]:
            with self.subTest(frame=frame), self.assertRaises(safety.Refused):
                safety.check_exchange("k01", 4660, (frame,))
        self.assertIsNone(safety.k01_source(conformance.C13_LINE))
        self.assertEqual(conformance.c13_writes(), ())
        safety.check_exchange("k01", 4660, ())  # C13 today: connect, watch, close

    def test_a_4660_frame_needs_a_recorded_source(self):
        line = conformance.C13_LINE
        for source in ("", None, "the owner said so", "C13", "G6"):
            with mock.patch.object(safety, "K01_FRAMES", {line: source}):
                self.assertIsNone(safety.k01_source(line), source)
                self.assertEqual(conformance.c13_writes(), ())
                with self.assertRaises(safety.Refused):
                    safety.check_exchange("k01", 4660, (line,))
                with self.assertRaises(safety.Refused):
                    safety.verify_tables()
        with mock.patch.object(safety, "K01_FRAMES", {line: "R1"}):
            self.assertEqual(safety.k01_source(line), "R1")
            self.assertEqual(conformance.c13_writes(), (line,))
            safety.check_exchange("k01", 4660, (line,))
            self.assertEqual([ex.writes for ex in conformance.plan() if ex.channel == "k01"], [(line,)])
        for frame in K01_COMMANDS:  # a command's shape is refused whatever source it claims
            with mock.patch.object(safety, "K01_FRAMES", {frame: "H1"}):
                self.assertIsNone(safety.k01_source(frame))
                with self.assertRaises(safety.Refused):
                    safety.check_exchange("k01", 4660, (frame,))

    def test_udp_is_only_the_search_to_4352_and_never_a_magic_packet(self):
        safety.check_exchange("udp", 4352, (b"%2SRCH\r",))
        refused = [
            ("udp", 9, (b"%2SRCH\r",)),
            ("udp", 7, (b"%2SRCH\r",)),
            ("udp", 8096, (b"%2SRCH\r",)),
            ("udp", 4352, (b"%2SRCH",)),
            ("udp", 4352, (b"%2SRCH\r\n",)),
            ("udp", 4352, (b"%2SRCH\r", b"%2SRCH\r")),
            ("udp", 4352, ()),
            ("udp", 4352, (MAGIC,)),
            ("udp", 9, (MAGIC,)),
            ("udp", 4352, (b"%2SRCH\r" + MAGIC,)),
            ("pjlink", 4352, (MAGIC,)),
            ("pjlink", 4352, (b"%1POWR ?\r" + MAGIC,)),
            ("k01", 4660, (MAGIC,)),
            ("wol", 9, (MAGIC,)),
            ("pjlink", 4660, (b"%1POWR ?\r",)),
            ("k01", 4352, ()),
            ("pjlink", 4352, ()),  # a connection that sends nothing holds the one thread (PJ3)
        ]
        for channel, port, writes in refused:
            with self.subTest(channel=channel, port=port, writes=writes), self.assertRaises(safety.Refused):
                safety.check_exchange(channel, port, writes)

    def test_neither_file_has_wake_on_lan_code_and_only_one_place_makes_a_broadcast(self):
        # is_magic_packet (the detector) is allowed; a builder or sender of one, a raw socket and the limited
        # broadcast name are not. safety.py has no broadcast at all (its own guard says so); conformance.py has
        # exactly one: AFC1's sender (Net.search with broadcast=True), which sets SO_BROADCAST on its own socket.
        forbidden = r"\b(?:send_magic|magic_packet|SOCK_RAW)\b|<broadcast>"
        counts = {}
        for name in ("conformance.py", "safety.py"):
            with open(os.path.join(TOOLS, "fakepj", name), encoding="utf-8") as fh:
                code = re.sub(r'"""[\s\S]*?"""', "", fh.read())  # the docstrings may name them
            found = [m.group(0) for m in re.finditer(forbidden, code)]
            self.assertEqual(found, [], "%s mentions %s" % (name, found))
            counts[name] = len(re.findall(r"\bSO_BROADCAST\b", code))
        self.assertEqual(counts, {"conformance.py": 1, "safety.py": 0})
        with open(os.path.join(TOOLS, "fakepj", "conformance.py"), encoding="utf-8") as fh:
            code = re.sub(r'"""[\s\S]*?"""', "", fh.read())
        self.assertEqual(code.count('"255.255.255.255"'), 1, "the limited broadcast is named once: to refuse it")


# --- 1, 5: refused before any socket --------------------------------------------------------------------------


class RefusedBeforeSocketTest(TempDirTest):
    FORBIDDEN = [
        ("pjlink", (b"%1POWR 0\r",)),
        ("pjlink", (b"%2RCNC 7\r",)),
        ("pjlink", (b"%1INPT 31\r",)),
        ("pjlink", (b"%1AVMT 11\r",)),
        ("pjlink", (b"%1NAME ?\r", b"%1POWR 0\r")),
        ("pjlink", (b"%1NAME ?\r%1POWR 0\r",)),
        ("pjlink", (b"%1POWR ?",)),
        ("pjlink", ()),
        ("k01", (b"k01s`000\r",)),
        ("k01", (conformance.C13_LINE,)),
        ("udp", (MAGIC,)),
        ("udp", (b"%2SRCH\r", b"%2SRCH\r")),
    ]

    def test_an_exchange_off_the_list_stops_the_run_before_any_socket(self):
        for target in ("real", "fake"):
            for channel, writes in self.FORBIDDEN:
                out = self.path("%s-%s.json" % (target, channel))
                argv = ["record", "--target", target, "--out", out]
                if target == "real":
                    argv += ["--host", HOST, "--confirm", HOST]
                # Last in the plan, so the check is of the whole plan before the first exchange, not lazily.
                probes = conformance.PROBES + (("C9", channel, (writes,)),)
                with self.subTest(target=target, channel=channel, writes=writes):
                    with mock.patch.object(conformance, "PROBES", probes), no_network() as calls:
                        code, stdout, stderr = run_main(argv)
                    self.assertEqual(code, 1)
                    self.assertIn("refused", stderr)
                    self.assertEqual(calls, [])
                    self.assertEqual(stdout, "", "the plan is not even printed")
                    self.assertFalse(os.path.exists(out))
        self.assertEqual(self.files(), [])

    def test_the_tripwires_fire_when_a_run_gets_that_far(self):
        # So the refusal tests above cannot pass for want of a working tripwire: a run past the checks trips them.
        out = self.path("ok.json")
        with no_network() as calls:
            code, _, err = run_main(["record", "--target", "fake", "--out", out, "--only", "C2"])
        self.assertEqual(code, 1)
        self.assertIn("start_fake", calls)
        with no_network() as calls, self.assertRaises(AssertionError):
            run_main(["record", "--target", "real", "--host", HOST, "--confirm", HOST, "--out", out, "--only", "C2"])
        self.assertIn("make_real_net", calls)
        opts = real_options(out)
        net = conformance.Net(HOST, dict(safety.PORTS), local=safety.PLACEHOLDER_VM, listen_port=None)
        for run in (lambda: net.pjlink((b"%1POWR ?\r",), opts), lambda: net.search(b"%2SRCH\r", opts)):
            with no_network() as calls, self.assertRaises(AssertionError):
                run()
            self.assertTrue(calls, "a socket was asked for, and the tripwire caught it")
        self.assertFalse(os.path.exists(out))

    def test_the_guard_refuses_again_before_each_exchange(self):
        # Were the plan check skipped, the guard would still stop the run at the exchange off the list: the
        # exchanges before it ran (on a Net that records), that one never reached the Net, nothing was written.
        reached = []

        class RecordingNet:
            local = "127.0.0.1"

            def run(self, exchange, opts):
                reached.append(exchange.writes)
                return {"connect": "ok", "greeting": b"PJLINK 0 \r", "reply": b"", "end": "fin", "sent": b""}

        probes = (("C2", "pjlink", ((b"%1POWR ?\r",), (b"%1POWR 0\r",), (b"%1NAME ?\r",))),)
        out = self.path("real.json")
        with mock.patch.object(conformance, "PROBES", probes), mock.patch.object(conformance, "check_plan"):
            code, _, stderr = record_quietly(
                real_options(out, pace_s=safety.MIN_PACE_S), net_factory=lambda host, opts: RecordingNet()
            )
        self.assertEqual(code, 1)
        self.assertIn("refused", stderr)
        self.assertEqual(reached, [(b"%1POWR ?\r",)])
        self.assertFalse(os.path.exists(out))


# --- 5: the real target's address, options and confirmation ---------------------------------------------------


class HostTest(TempDirTest):
    def test_loopback_names_and_other_non_device_addresses_are_refused_before_any_socket(self):
        hosts = [
            "127.0.0.1",
            OTHER_LOOPBACK,
            "localhost",
            "::1",
            "0.0.0.0",
            "255.255.255.255",
            "224.0.0.251",
            "projector.local",
            NOT_LOCAL,
            "10.0.2.161:4352",
            "010.000.002.161",  # octal-looking: refused, never guessed
            "",
        ]
        for host in hosts:
            out = self.path("real.json")
            with self.subTest(host=host), no_network() as calls:
                code, _, stderr = run_main(
                    ["record", "--target", "real", "--host", host, "--confirm", host, "--out", out]
                )
                self.assertIn(code, (1, 2))
                self.assertTrue("refused" in stderr or "needs --host" in stderr, stderr)
                self.assertEqual(calls, [])
                self.assertFalse(os.path.exists(out))
        for host in ("127.0.0.1", OTHER_LOOPBACK):
            with self.assertRaisesRegex(safety.Refused, "loopback"):
                safety.check_real_host(host)

    def test_the_plan_is_printed_and_nothing_runs_without_confirm(self):
        out = self.path("real.json")
        with no_network() as calls:
            code, stdout, stderr = run_main(["record", "--target", "real", "--host", HOST, "--out", out])
        self.assertEqual(code, 1)
        self.assertEqual(calls, [])
        self.assertFalse(os.path.exists(out))
        self.assertIn("projector at %s" % HOST, stdout)
        self.assertIn("at most about", stdout)
        self.assertIn("Never: Wake-on-LAN", stdout)
        self.assertIn("At least 250 ms between exchanges", stdout)
        self.assertIn("no exchange starts after 120 s or after %d exchanges" % len(conformance.plan()), stdout)
        self.assertIn("TCP 4660: one connection, nothing sent", stdout)
        for ex in conformance.plan():
            self.assertIn(ex.id, stdout)
        self.assertIn("%1POWR ?\\r + %1NAME ?\\r", stdout)
        self.assertIn("add --confirm %s" % HOST, stderr)

    def test_confirm_must_repeat_the_address(self):
        out = self.path("real.json")
        with no_network() as calls:
            code, _, stderr = run_main(
                ["record", "--target", "real", "--host", HOST, "--confirm", "10.0.2.160", "--out", out]
            )
        self.assertEqual(code, 1)
        self.assertIn("does not repeat", stderr)
        self.assertEqual(calls, [])

    def test_options_cannot_go_past_the_limits(self):
        cases = [
            ["--pace-ms", "100"],
            ["--pace-ms", "0"],
            ["--budget", "301"],
            ["--budget", "0"],
            ["--greeting-wait", "61"],
            ["--greeting-wait", "0"],
        ]
        for extra in cases:
            out = self.path("real.json")
            argv = ["record", "--target", "real", "--host", HOST, "--confirm", HOST, "--out", out] + extra
            with self.subTest(extra=extra), no_network() as calls:
                code, _, stderr = run_main(argv)
                self.assertEqual(code, 1)
                self.assertIn("refused", stderr)
                self.assertEqual(calls, [])

    def test_usage_errors(self):
        out = self.path("x.json")
        cases = [
            ["record", "--target", "real", "--out", out],
            ["record", "--target", "fake", "--host", HOST, "--out", out],
            ["record", "--target", "fake", "--confirm", HOST, "--out", out],
            ["record", "--target", "real", "--host", HOST, "--profile", "fixed", "--out", out],
            ["record", "--target", "real", "--host", HOST, "--seed", out, "--out", out],
            ["record", "--target", "fake", "--only", "C99", "--out", out],
            ["record", "--target", "fake"],
            ["record", "--target", "elsewhere", "--out", out],
            ["record", "--host", HOST, "--out", out],
            [],
        ]
        for argv in cases:
            with self.subTest(argv=argv), no_network() as calls:
                code, _, _ = run_main(argv)
                self.assertEqual(code, 2)
                self.assertEqual(calls, [])
        self.assertEqual(self.files(), [])


# --- 2: one at a time, paced, within a budget -----------------------------------------------------------------


class FakeClock:
    def __init__(self):
        self.now = 100.0
        self.sleeps = []

    def __call__(self):
        return self.now

    def sleep(self, seconds):
        self.sleeps.append(round(seconds, 6))
        self.now += seconds


class GuardTest(unittest.TestCase):
    LINE = (b"%1POWR ?\r",)

    def guard(self, **kwargs):
        self.clock = FakeClock()
        options = {"pace_s": 0.25, "budget_s": 10.0, "max_exchanges": 10}
        options.update(kwargs)
        return safety.Guard(clock=self.clock, sleep=self.clock.sleep, **options)

    def exchange(self, guard, took=0.1):
        with guard.exchange("pjlink", 4352, self.LINE):
            self.clock.now += took

    def test_a_gap_between_exchanges(self):
        guard = self.guard(pace_s=0.25)
        for _ in range(3):
            self.exchange(guard, took=0.1)
        self.assertEqual(self.clock.sleeps, [0.25, 0.25])
        self.clock.now += 1.0
        self.exchange(guard)
        self.assertEqual(self.clock.sleeps, [0.25, 0.25], "no wait when the gap is already longer")

    def test_no_new_exchange_once_the_seconds_are_spent(self):
        guard = self.guard(pace_s=0.0, budget_s=1.0)
        admitted = 0
        with self.assertRaisesRegex(safety.BudgetSpent, "seconds"):
            for _ in range(10):
                self.exchange(guard, took=0.4)
                admitted += 1
        self.assertEqual(admitted, 3, "started at 0, 0.4 and 0.8 s; none at 1.2 s")
        self.assertEqual(guard.count, 3)

    def test_the_wait_for_the_gap_counts_against_the_budget(self):
        guard = self.guard(pace_s=0.5, budget_s=0.6)
        self.exchange(guard, took=0.3)
        with self.assertRaises(safety.BudgetSpent):
            self.exchange(guard)
        self.assertEqual(guard.count, 1)

    def test_an_exchange_under_way_is_not_cut_by_the_budget(self):
        guard = self.guard(pace_s=0.0, budget_s=1.0)
        self.exchange(guard, took=5.0)  # a held greeting: it ends, then nothing starts
        with self.assertRaises(safety.BudgetSpent):
            self.exchange(guard)

    def test_no_new_exchange_past_the_count(self):
        guard = self.guard(pace_s=0.0, max_exchanges=2)
        self.exchange(guard)
        self.exchange(guard)
        with self.assertRaisesRegex(safety.BudgetSpent, "exchanges"):
            self.exchange(guard)
        with self.assertRaises(safety.Refused):
            safety.Guard(pace_s=0, budget_s=1, max_exchanges=safety.MAX_EXCHANGES + 1)

    def test_never_two_exchanges_at_once(self):
        guard = self.guard(pace_s=0.0)
        with guard.exchange("pjlink", 4352, self.LINE):
            with self.assertRaisesRegex(safety.Refused, "never two at once"):
                with guard.exchange("udp", 4352, (b"%2SRCH\r",)):
                    pass
            self.assertEqual(guard.open, 1)
        self.assertEqual(guard.open, 0)
        self.assertEqual(guard.count, 1, "the refused one did not count")

    def test_never_two_at_once_across_threads(self):
        guard = safety.Guard(pace_s=0.0, budget_s=10.0, max_exchanges=40)
        inside = threading.Event()
        release = threading.Event()
        results = []

        def first():
            with guard.exchange("pjlink", 4352, self.LINE):
                inside.set()
                release.wait(2)

        thread = threading.Thread(target=first)
        thread.start()
        self.assertTrue(inside.wait(2))
        try:
            with guard.exchange("pjlink", 4352, self.LINE):
                results.append("admitted")
        except safety.Refused:
            results.append("refused")
        release.set()
        thread.join(2)
        self.assertEqual(results, ["refused"])

    def test_each_exchange_is_checked_on_its_channel_and_port(self):
        guard = self.guard()
        for channel, port, writes in (
            ("pjlink", 4353, self.LINE),
            ("udp", 9, (b"%2SRCH\r",)),
            ("k01", 4352, ()),
            ("pjlink", 4352, (b"%1POWR 0\r",)),
        ):
            with self.assertRaises(safety.Refused), guard.exchange(channel, port, writes):
                self.fail("admitted")
        self.assertEqual(guard.count, 0)
        self.assertIsNone(guard.last_end)


# --- 2, 3, 4, 6 end to end: the real-target path against loopback stand-ins ----------------------------------


class RealPathTest(TempDirTest):
    def projector(self, **kwargs):
        pj = ScriptedProjector(**kwargs)
        self.addCleanup(pj.stop)
        return pj

    def record_real(self, pj, listen_port=None, **changes):
        seen = []
        out = self.path("real.json")

        def routed(host, opts):
            seen.append(host)
            return pj.net(listen_port)

        code, stdout, stderr = record_quietly(real_options(out, **changes), net_factory=routed)
        self.assertEqual(seen, [HOST], "the Net is made for the address named, once")
        doc = load(out) if os.path.exists(out) else None
        return code, doc, stdout, stderr

    def test_one_line_per_connection_one_at_a_time_closed_by_the_client(self):
        # The projector keeps every connection open after its reply: only the client's close ends it.
        pj = self.projector(close_after_reply=False)
        code, doc, _, _ = self.record_real(pj, only=("C2", "C10", "C11"))
        self.assertEqual(code, 0)
        conns = pj.of("pjlink")
        self.assertEqual([c["data"] for c in conns], [b"%1POWR ?\r", b"%1POWR ?\r%1NAME ?\r", b"%1NAME ?\r%1INF1 ?\r"])
        self.assertEqual(pj.max_open, 1)
        for conn in conns:
            self.assertIsNotNone(conn["peer_closed"], "the client closed it")
            self.assertLess(conn["peer_closed"] - conn["replied"], 0.2 + 0.35, "closed after a short silence")
        for before, after in zip(conns, conns[1:], strict=False):
            self.assertGreaterEqual(after["accepted"] - before["peer_closed"], safety.MIN_PACE_S - 0.05)
        self.assertEqual([e["end"] for e in doc["exchanges"]], ["open", "open", "open"])
        self.assertEqual(doc["exchanges"][1]["sent"], "%1POWR ?\\r%1NAME ?\\r")

    def test_a_projector_that_closes_is_left_at_once(self):
        pj = self.projector(close_after_reply=True)
        code, doc, _, _ = self.record_real(pj, only=("C2",), reply_wait_s=2.0)
        self.assertEqual(code, 0)
        entry = doc["exchanges"][0]
        self.assertEqual((entry["reply"], entry["end"]), ("%1POWR=1\\r", "fin"))
        self.assertLess(entry["t_end_ms"], 1000, "no wait for the silence when the projector closed")

    def test_nothing_is_sent_to_4660(self):
        pj = self.projector()
        code, doc, _, _ = self.record_real(pj, only=("C13",))
        self.assertEqual(code, 0)
        [conn] = pj.of("k01")
        self.assertEqual(conn["data"], b"")
        self.assertIsNotNone(conn["peer_closed"])
        self.assertLess(conn["peer_closed"] - conn["accepted"], 0.2 + 0.5)
        entry = doc["exchanges"][0]
        self.assertEqual((entry["id"], entry["sent"], entry["greeting"], entry["end"]), ("C13.1", "", "", "open"))

    def test_only_the_search_and_allowed_lines_leave_the_script(self):
        # The whole plan through a socket class that records every socket the script makes, every connect, send
        # and option: one datagram (the search, unicast), no broadcast, no Wake-on-LAN, no raw socket, TCP only
        # to the two ports, each 4352 connection exactly one allowed script, nothing to 4660.
        pj = self.projector()
        RecordingSocket.log = []
        with mock.patch.object(socket, "socket", RecordingSocket), mock.patch.object(safety, "MIN_PACE_S", 0.01):
            code, doc, _, _ = self.record_real(pj, pace_s=0.01)
        log = list(RecordingSocket.log)
        self.assertEqual(code, 0)
        self.assertEqual(len(doc["exchanges"]), len(conformance.plan()))
        kinds = {entry[0] for entry in log}
        self.assertLessEqual(kinds, {"socket", "connect", "bind", "send", "sendto", "setsockopt"})
        self.assertEqual({e[2][0] for e in log if e[0] == "bind"}, {"127.0.0.1"}, "only the address routed there")
        self.assertFalse([e for e in log if e[0] == "socket" and e[3] not in (socket.SOCK_STREAM, socket.SOCK_DGRAM)])
        self.assertFalse([e for e in log if e[0] == "setsockopt" and e[3] == socket.SO_BROADCAST], "simulated")
        datagrams = [(e[2], e[3]) for e in log if e[0] == "sendto"]
        # C12's unicast search and AFC1's: a loopback target has no broadcast address, so AFC1 goes unicast too
        self.assertEqual(datagrams, [(b"%2SRCH\r", ("127.0.0.1", pj.ports["udp"]))] * 2)
        connects = {e[1]: e[2] for e in log if e[0] == "connect"}
        self.assertLessEqual({address[1] for address in connects.values()}, {pj.ports["pjlink"], pj.ports["k01"]})
        sent = {}
        for entry in log:
            if entry[0] == "send":
                sent[entry[1]] = sent.get(entry[1], b"") + entry[2]
        to_pjlink = sorted(sent.get(s, b"") for s, a in connects.items() if a[1] == pj.ports["pjlink"])
        self.assertEqual(to_pjlink, sorted(b"".join(script) for script in safety.PJLINK_SCRIPTS))
        self.assertEqual([sent.get(s, b"") for s, a in connects.items() if a[1] == pj.ports["k01"]], [b""])
        self.assertFalse([e for e in log if e[0] in ("send", "sendto") and safety.is_magic_packet(e[2])])
        self.assertEqual([d for d, _ in pj.datagrams], [b"%2SRCH\r"] * 2)

    def test_the_budget_stops_new_probes(self):
        pj = self.projector(greeting_delay=0.3)
        code, doc, stdout, _ = self.record_real(pj, only=("C3",), budget_s=0.7)
        self.assertEqual(code, 0)
        ran = [e["id"] for e in doc["exchanges"]]
        self.assertGreaterEqual(len(ran), 1)
        self.assertLess(len(ran), 6)
        self.assertEqual(len(pj.of("pjlink")), len(ran), "no connection beyond the transcript's")
        self.assertEqual(ran + doc["meta"]["skipped"], ["C3.%d" % n for n in range(1, 7)])
        self.assertTrue(doc["meta"]["stopped"].startswith("budget"))
        conns = pj.of("pjlink")
        self.assertLess(conns[-1]["accepted"] - conns[0]["accepted"], 0.7 + 0.1)
        self.assertIn("stopped: budget", stdout)

    def test_a_slow_greeting_is_reported_as_held(self):
        pj = self.projector(greeting_delay=0.3)
        code, doc, _, _ = self.record_real(pj, only=("C2",), held_s=0.1)
        self.assertEqual(code, 0)
        entry = doc["exchanges"][0]
        self.assertTrue(entry["held"])
        self.assertIn("held by another client", entry["note"])
        self.assertEqual(doc["summary"]["C1"]["held"][0]["id"], "C2.1")
        self.assertEqual(entry["reply"], "%1POWR=1\\r", "the probe went on once the greeting came")

    def test_pjlink_is_left_alone_after_two_connections_without_a_greeting(self):
        pj = self.projector(greeting=None, hold_cap_s=1.0)
        code, doc, _, _ = self.record_real(pj, only=("C2", "C3", "C12"), greeting_wait_s=0.3)
        self.assertEqual(code, 0)
        self.assertEqual(len(pj.of("pjlink")), 2)
        self.assertEqual([e["id"] for e in doc["exchanges"]], ["C2.1", "C3.1", "C12.1"])
        self.assertEqual([e["sent"] for e in doc["exchanges"][:2]], ["", ""], "no line without a greeting")
        self.assertEqual(doc["meta"]["skipped"], ["C3.%d" % n for n in range(2, 7)])
        self.assertTrue(all(e["held"] for e in doc["exchanges"][:2]))

    def test_main_runs_the_confirmed_plan_on_the_address_named(self):
        pj = self.projector()
        out = self.path("build", "conformance", "real.json")
        made = []

        def routed(host, opts):
            made.append((host, opts.pace_s, opts.budget_s, opts.greeting_wait_s))
            return pj.net()

        with mock.patch.object(conformance, "make_real_net", routed):
            code, stdout, _ = run_main(
                ["record", "--target", "real", "--host", HOST, "--confirm", HOST, "--out", out, "--only", "C2,C11"]
            )
        self.assertEqual(code, 0)
        self.assertEqual(made, [(HOST, 0.25, 120.0, 35.0)])
        self.assertIn("projector at %s" % HOST, stdout)
        doc = load(out)
        self.assertEqual([e["id"] for e in doc["exchanges"]], ["C2.1", "C11.1"])
        self.assertEqual(doc["meta"]["target"], "real")
        self.assertEqual(doc["meta"]["host"], "10.0.2.160")


# --- 6: privacy -----------------------------------------------------------------------------------------------


class RedactionTest(TempDirTest):
    def test_the_redactor(self):
        r = safety.Redactor(HOST)
        self.assertEqual(r.data(b"%2ACKN=00:00:5E:00:53:02\r"), "%2ACKN=00:00:5E:00:53:01\\r")
        self.assertEqual(r.mac_case, "upper")
        self.assertEqual(r.text("bare 00005E005302, lower 00005e005302"), "bare 00005E005301, lower 00005e005301")
        self.assertEqual(r.text("dashes 00-00-5e-00-53-02"), "dashes 00-00-5e-00-53-01")
        self.assertEqual(r.text("another 00:00:5e:00:53:0a"), "another 00:00:5e:00:53:02", "the second MAC: ...:02")
        self.assertEqual(r.note("[Errno 111] %s:4352 refused" % HOST), "[Errno 111] 10.0.2.160:4352 refused")
        self.assertEqual(r.text("%s1 and 1%s" % (HOST, HOST)), "%s1 and 1%s" % (HOST, HOST), "only the address itself")
        self.assertEqual(r.data(b"%1NAME=Den\r"), "%1NAME=<name>\\r")
        self.assertEqual(r.data(b"%1NAME=AWOL\r%1name=Bedroom 2\r"), "%1NAME=AWOL\\r%1name=<name>\\r")
        self.assertEqual(r.data(b"%1NAME=ERR3\r"), "%1NAME=ERR3\\r")
        self.assertEqual(r.data(b"%2SVER=V1.00.1A.20250506\r"), "%2SVER=V1.00.1A.20250506\\r")
        self.assertEqual(r.text("version 1.2.3.4"), "version 1.2.3.4", "firmware strings stay")
        self.assertIsNone(r.data(None))
        lower = safety.Redactor(None)
        self.assertEqual(lower.data(b"%2ACKN=00:00:5e:00:53:02\r"), "%2ACKN=00:00:5e:00:53:01\\r")
        self.assertEqual(lower.mac_case, "lower")
        letterless = safety.Redactor(None)
        self.assertEqual(letterless.text("00:11:22:33:44:55"), "00:00:5e:00:53:01")
        self.assertEqual(letterless.mac_case, "none")

    def test_assert_clean_refuses_what_still_holds_the_address_or_a_mac(self):
        r = safety.Redactor(HOST)
        r.text("%2ACKN=00:00:5E:00:53:02")
        r.assert_clean('{"reply": "%2ACKN=00:00:5E:00:53:01", "host": "10.0.2.160"}')
        for leak in ('{"host": "%s"}' % HOST, '{"mac": "00-00-5e-00-53-02"}', '{"mac": "00005E005302"}'):
            with self.subTest(leak=leak), self.assertRaises(safety.Refused):
                r.assert_clean(leak)

    def projector(self, **kwargs):
        pj = ScriptedProjector(**kwargs)
        self.addCleanup(pj.stop)
        return pj

    def record(self, pj, out, listen_port=None):
        with mock.patch.object(safety, "MIN_PACE_S", 0.01):
            return record_quietly(
                real_options(out, pace_s=0.01, only=("C3", "C12"), listen_port=listen_port),
                net_factory=lambda host, opts: pj.net(listen_port),
            )

    def test_the_transcript_holds_only_placeholders_and_keeps_the_macs_case(self):
        for mac, case, expected in (
            ("00:00:5E:00:53:02", "upper", "00:00:5E:00:53:01"),
            ("00:00:5e:00:53:02", "lower", "00:00:5e:00:53:01"),
        ):
            with self.subTest(case=case):
                listen = free_udp_port()
                pj = self.projector(mac=mac, name=b"Den", reply_to_port=listen)
                out = self.path(case, "real.json")
                code, _, _ = self.record(pj, out, listen_port=listen)
                self.assertEqual(code, 0)
                with open(out, encoding="utf-8") as fh:
                    text = fh.read()
                self.assertNotIn(HOST, text)
                self.assertNotIn("Den", text)
                self.assertIsNone(re.search(r"(?i)00[:-]?00[:-]?5e[:-]?00[:-]?53[:-]?02", text), "the MAC is gone")
                doc = json.loads(text)
                self.assertEqual(doc["meta"]["host"], "10.0.2.160")
                self.assertEqual(doc["meta"]["mac_case"], case)
                [search] = [e for e in doc["exchanges"] if e["probe"] == "C12"]
                self.assertEqual(search["listener"], "ok")
                self.assertEqual(
                    sorted((r["via"], r["data"]) for r in search["replies"]),
                    [("4352", "%%2ACKN=%s\\r" % expected), ("source", "%%2ACKN=%s\\r" % expected)],
                )
                self.assertEqual(doc["exchanges"][0]["reply"], "%1NAME=<name>\\r")

    def test_written_only_to_the_path_named(self):
        pj = self.projector()
        out = self.path("deeper", "folder", "real.json")
        code, _, _ = self.record(pj, out)
        self.assertEqual(code, 0)
        self.assertEqual(self.files(), [os.path.join("deeper", "folder", "real.json")], "no other file, no temp left")

    def test_inside_the_repository_only_under_build(self):
        for path in ("docs/real.json", "tools/real.json", "real.json", "local/real.json", "build/../docs/real.json"):
            with self.subTest(path=path), self.assertRaises(safety.Refused):
                safety.check_out_path(os.path.join(ROOT, path), ROOT)
        for path in ("build/conformance/real.json", "build/real.json"):
            expected = os.path.join(os.path.realpath(ROOT), path)
            self.assertEqual(safety.check_out_path(os.path.join(ROOT, path), ROOT), expected)
        with self.assertRaises(safety.Refused):
            safety.check_out_path(self.tmp, ROOT)  # a directory
        out = os.path.join(ROOT, "docs", "real.json")
        with no_network() as calls:
            code, _, stderr = run_main(["record", "--target", "real", "--host", HOST, "--confirm", HOST, "--out", out])
        self.assertEqual(code, 1)
        self.assertIn("not under build/", stderr)
        self.assertEqual(calls, [])
        self.assertFalse(os.path.exists(out))

    def test_nothing_is_written_when_the_redaction_misses(self):
        pj = self.projector(mac="00:00:5E:00:53:02")
        out = self.path("real.json")
        with mock.patch.object(safety.Redactor, "text", lambda self, text: text):
            code, _, stderr = self.record(pj, out)
        self.assertEqual(code, 1)
        self.assertIn("refusing to write", stderr)
        self.assertEqual(self.files(), [])


# --- never the wildcard ---------------------------------------------------------------------------------------

LOCAL = ".".join(["10", "9", "8", "7"])  # the "VM's own address" the paper network routes to HOST (built: no literal)
BROADCAST = "10.0.2.255"  # HOST's /24 broadcast address: a documented placeholder


class PaperSocket:
    """socket.socket with no network under it: records every bind, connect and send. A socket connected
    without a bind reads back LOCAL, the address the system would route to the target (or the wildcard,
    with route_to_wildcard); binds to a port in refuse_bind fail with that errno; connects fail with
    ENETUNREACH while unreachable; a datagram is refused after it is logged with send_error's errno (a broadcast
    with no route to the /24, an output firewall): an errno for every destination, or {destination: errno}."""

    log = []
    serials = itertools.count(1)
    refuse_bind = {}
    unreachable = False
    route_to_wildcard = False
    send_error = None

    @classmethod
    def reset(cls, **settings):
        cls.log = []
        cls.refuse_bind = settings.get("refuse_bind", {})
        cls.unreachable = settings.get("unreachable", False)
        cls.route_to_wildcard = settings.get("route_to_wildcard", False)
        cls.send_error = settings.get("send_error")

    def __init__(self, family=-1, type=-1, proto=-1, fileno=None):  # noqa: A002 - socket.socket's own names
        self.serial = next(PaperSocket.serials)
        self.type = type
        self.name = ("0.0.0.0", 0)
        PaperSocket.log.append(("socket", self.serial, type))

    def bind(self, address):
        PaperSocket.log.append(("bind", self.serial, tuple(address)))
        code = PaperSocket.refuse_bind.get(address[1])
        if code:
            raise OSError(code, os.strerror(code))
        self.name = (address[0], address[1] or 40000 + self.serial)

    def connect(self, address):
        PaperSocket.log.append(("connect", self.serial, self.type, tuple(address)))
        if PaperSocket.unreachable:
            raise OSError(errno.ENETUNREACH, os.strerror(errno.ENETUNREACH))
        if self.name[0] == "0.0.0.0" and not PaperSocket.route_to_wildcard:
            self.name = (LOCAL, 50000 + self.serial)

    def getsockname(self):
        return self.name

    def sendto(self, data, *args):
        PaperSocket.log.append(("sendto", self.serial, bytes(data), args[-1]))
        failing = PaperSocket.send_error
        code = failing.get(args[-1][0]) if isinstance(failing, dict) else failing
        if code:
            raise OSError(code, os.strerror(code))
        return len(data)

    def sendall(self, data, *args):
        PaperSocket.log.append(("send", self.serial, bytes(data)))

    def send(self, data, *args):
        PaperSocket.log.append(("send", self.serial, bytes(data)))
        return len(data)

    def setsockopt(self, *args):
        PaperSocket.log.append(("setsockopt", self.serial) + args[:2])

    def settimeout(self, timeout):
        pass

    def setblocking(self, flag):
        pass

    def recv(self, size, *args):
        raise BlockingIOError

    def recvfrom(self, size, *args):
        raise BlockingIOError

    def fileno(self):
        return -1

    def close(self):
        pass

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()


def paper_select(readers, writers, errors, timeout=None):
    """select.select for a paper network: nothing is ever ready; the wait still passes, briefly."""
    time.sleep(min(max(timeout or 0.0, 0.0), 0.01))
    return [], [], []


@contextlib.contextmanager
def paper_network():
    """The socket module's socket replaced by PaperSocket (and select by paper_select): nothing can reach a
    network, whatever the code under test does. Its other entry points are tripwires."""
    calls = []
    with contextlib.ExitStack() as stack:
        stack.enter_context(mock.patch.object(socket, "socket", PaperSocket))
        stack.enter_context(mock.patch.object(select, "select", paper_select))
        for name in ("create_connection", "getaddrinfo", "gethostbyname", "socketpair", "fromfd"):
            stack.enter_context(mock.patch.object(socket, name, Tripwire(calls, "socket." + name)))
        stack.enter_context(mock.patch.object(safety, "MIN_PACE_S", 0.01))
        yield calls


def paper_options(out, **changes):
    quick = {
        "pace_s": 0.01,
        "greeting_wait_s": 0.05,
        "udp_wait_s": 0.05,
        "broadcast_wait_s": 0.05,
        "k01_watch_s": 0.05,
        "listen_port": safety.SEARCH_PORT,
    }
    quick.update(changes)
    return real_options(out, **quick)


class NoWildcardBindTest(TempDirTest):
    """The script never binds '' or 0.0.0.0, whatever its arguments: only the address routed to the target."""

    def test_the_wildcard_is_never_a_bind_address(self):
        for address in ("", "0.0.0.0", "0", "::", "255.255.255.255", "224.0.0.1", "localhost", None, 0):
            with self.subTest(address=address):
                with self.assertRaisesRegex(safety.Refused, "never the wildcard"):
                    safety.check_bind_address(address)
                with self.assertRaises(safety.Refused):
                    conformance.Net(HOST, dict(safety.PORTS), local=address, listen_port=None)
        self.assertEqual(safety.check_bind_address("127.0.0.1"), "127.0.0.1")
        self.assertEqual(safety.check_bind_address(LOCAL), LOCAL)

    def test_a_routed_placeholder_target_binds_only_the_address_routed_to_it(self):
        PaperSocket.reset()
        out = self.path("real.json")
        with paper_network() as calls:
            code, _, err = record_quietly(paper_options(out))
        self.assertEqual(code, 0, err)
        self.assertEqual(calls, [])
        log = list(PaperSocket.log)
        lookup = [e for e in log if e[0] == "connect" and e[2] == socket.SOCK_DGRAM]
        self.assertEqual([e[3] for e in lookup], [(HOST, 4352)], "one route lookup, a UDP connect (no packet)")
        self.assertFalse([e for e in log if e[0] in ("send", "sendto") and e[1] == lookup[0][1]])
        binds = [e[2] for e in log if e[0] == "bind"]
        self.assertFalse([b for b in binds if b[0] in ("", "0.0.0.0")], binds)
        self.assertEqual({b[0] for b in binds}, {LOCAL})
        self.assertIn((LOCAL, 4352), binds, "the listener, on the address the reply comes back to")
        self.assertIn((LOCAL, 0), binds, "the sender and the 4660 connection")
        # C12's unicast search to the projector, then AFC1's: the same datagram to the /24's broadcast address
        self.assertEqual(
            [(e[2], e[3]) for e in log if e[0] == "sendto"],
            [(b"%2SRCH\r", (HOST, 4352)), (b"%2SRCH\r", (BROADCAST, 4352))],
        )
        broadcasts = [e for e in log if e[0] == "setsockopt" and e[3] == socket.SO_BROADCAST]
        [afc1] = [e for e in log if e[0] == "sendto" and e[3][0] == BROADCAST]
        self.assertEqual([e[1] for e in broadcasts], [afc1[1]], "SO_BROADCAST on AFC1's own socket and no other")
        self.assertIn((LOCAL, 0), [e[2] for e in log if e[0] == "bind" and e[1] == afc1[1]])
        with open(out, encoding="utf-8") as fh:
            text = fh.read()
        self.assertNotIn(LOCAL, text)
        self.assertNotIn(HOST, text)
        self.assertNotIn(BROADCAST, text, "the broadcast address is never written")
        [search] = [e for e in json.loads(text)["exchanges"] if e["probe"] == "C12"]
        self.assertEqual(search["listener"], "ok")
        [broadcast] = [e for e in json.loads(text)["exchanges"] if e["probe"] == "AFC1"]
        self.assertEqual((broadcast["listener"], broadcast["broadcast"]), ("ok", "directed"))

    def test_a_taken_listener_port_is_reported_and_nothing_wider_is_bound(self):
        PaperSocket.reset(refuse_bind={4352: errno.EADDRINUSE})
        out = self.path("real.json")
        with paper_network():
            code, _, err = record_quietly(paper_options(out, only=("C12",)))
        self.assertEqual(code, 0, err)
        binds = [e[2] for e in PaperSocket.log if e[0] == "bind"]
        self.assertEqual([b for b in binds if b[1] == 4352], [(LOCAL, 4352)], "tried once, on that address only")
        self.assertFalse([b for b in binds if b[0] in ("", "0.0.0.0")])
        self.assertEqual(load(out)["exchanges"][0]["listener"], "unavailable: EADDRINUSE")

    def test_no_route_or_a_wildcard_route_stops_the_run_before_any_bind(self):
        for settings, message in (({"unreachable": True}, "no route"), ({"route_to_wildcard": True}, "wildcard")):
            PaperSocket.reset(**settings)
            out = self.path("real.json")
            with self.subTest(settings=settings), paper_network():
                code, _, err = record_quietly(paper_options(out))
                self.assertEqual(code, 1)
                self.assertIn(message, err)
                self.assertFalse([e for e in PaperSocket.log if e[0] in ("bind", "send", "sendto")])
                self.assertFalse(os.path.exists(out))

    def test_a_loopback_target_binds_only_127_0_0_1(self):
        taken = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)  # another tool on the listener's port
        taken.bind(("127.0.0.1", 0))
        self.addCleanup(taken.close)
        for listen_port, listener in ((0, "ok"), (taken.getsockname()[1], "unavailable: EADDRINUSE")):
            fake = start_test_fake("ltv3500pro")  # started before the recording class: its own binds are not ours
            self.addCleanup(fake.stop)
            RecordingSocket.log = []
            out = self.path("fake-%d.json" % listen_port)
            with self.subTest(listen_port=listen_port), mock.patch.object(socket, "socket", RecordingSocket):
                code, _, err = record_quietly(
                    fake_options(out, listen_port=listen_port), fake_factory=lambda p, f=fake: f
                )
            self.assertEqual(code, 0, err)
            binds = [e[2] for e in RecordingSocket.log if e[0] == "bind"]
            self.assertTrue(binds)
            self.assertEqual({b[0] for b in binds}, {"127.0.0.1"}, binds)
            [search] = [e for e in load(out)["exchanges"] if e["probe"] == "C12"]
            self.assertEqual(search["listener"], listener)


# --- AFC1: C12's search, once, broadcast (address-follow-design.md §13.6) --------------------------------------


class AfterC12Test(TempDirTest):
    """The probe added on 2026-12-03: the PJLink search sent once to the /24's directed broadcast address, replies
    collected for broadcast_wait_s (12 s on a real run). Read-only: the datagram is C12's, byte for byte, and the
    destination is checked here (safety.py, which has no broadcast, still admits the datagram and does the pacing)."""

    def test_the_broadcast_exchange_is_c12s_datagram_and_nothing_else(self):
        conformance.check_exchange("broadcast", 4352, (b"%2SRCH\r",))
        for port, writes in (
            (9, (b"%2SRCH\r",)),
            (7, (b"%2SRCH\r",)),
            (4660, (b"%2SRCH\r",)),
            (4352, ()),
            (4352, (b"%2SRCH\r", b"%2SRCH\r")),
            (4352, (b"%2SRCH",)),
            (4352, (b"%2SRCH\r\n",)),
            (4352, (MAGIC,)),
            (4352, (b"%2SRCH\r" + MAGIC,)),
            (4352, (b"%1POWR 0\r",)),
            (4352, (b"%2SRCH ?\r",)),
        ):
            with self.subTest(port=port, writes=writes), self.assertRaises(safety.Refused):
                conformance.check_exchange("broadcast", port, writes)
        for channel in ("broadcast", "broadcast "):  # safety.py itself knows no broadcast: the guard here adds it
            with self.assertRaises(safety.Refused):
                safety.check_exchange(channel, 4352, (b"%2SRCH\r",))
        self.assertEqual(dict(safety.SEARCH_DATAGRAMS), {b"%2SRCH\r": "C12"})

    def test_the_guard_admits_it_and_safetys_does_not(self):
        clock = FakeClock()
        kwargs = {"pace_s": 0.25, "budget_s": 100, "max_exchanges": 3, "clock": clock, "sleep": clock.sleep}
        with self.assertRaises(safety.Refused), safety.Guard(**kwargs).exchange("broadcast", 4352, (b"%2SRCH\r",)):
            pass
        guard = conformance.Guard(**kwargs)
        with guard.exchange("broadcast", 4352, (b"%2SRCH\r",)) as count:
            self.assertEqual(count, 1)
            with self.assertRaisesRegex(safety.Refused, "already open"):  # one at a time across every channel
                with guard.exchange("pjlink", 4352, (b"%1POWR ?\r",)):
                    pass
        with guard.exchange("pjlink", 4352, (b"%1POWR ?\r",)):
            pass
        self.assertEqual(clock.sleeps, [0.25], "paced after the broadcast like every other exchange")
        clock.sleeps.clear()
        for bad in (("broadcast", 9, (b"%2SRCH\r",)), ("broadcast", 4352, (b"%1POWR 0\r",)), ("udp", 4352, (MAGIC,))):
            with self.subTest(bad=bad), self.assertRaises(safety.Refused):
                with guard.exchange(*bad):
                    pass
        with guard.exchange("broadcast", 4352, (b"%2SRCH\r",)):
            pass  # the third and last exchange of the budget (max_exchanges=3)
        with self.assertRaises(safety.BudgetSpent), guard.exchange("broadcast", 4352, (b"%2SRCH\r",)):
            pass  # the broadcast counts against the budget like the rest
        self.assertEqual(guard.count, 3)

    def test_the_destination_is_a_private_directed_broadcast_never_the_limited_one(self):
        self.assertEqual(conformance.directed_broadcast(HOST), BROADCAST)
        self.assertEqual(conformance.directed_broadcast("10.0.2.160"), BROADCAST)
        for good in (
            BROADCAST,
            "192.0.2.255",
            ".".join(["10", "0", "255", "255"]),
            ".".join(["172", "16", "9", "255"]),
        ):
            with self.subTest(good=good):
                self.assertEqual(conformance.check_broadcast_address(good), good)
        for bad in (
            "255.255.255.255",
            ".".join(["127", "255", "255", "255"]),
            "224.0.0.255",
            HOST,
            ".".join(["10", "0", "2", "0"]),  # a network address, not its broadcast
            NOT_LOCAL,
            ".".join(["100", "64", "0", "255"]),
            ".".join(["8", "8", "8", "255"]),
            "0.0.0.0",
            "projector.local",
            "10.0.2.255:4352",
            "",
            None,
        ):
            with self.subTest(bad=bad), self.assertRaises(safety.Refused):
                conformance.check_broadcast_address(bad)

    def test_with_a_host_the_destination_is_that_hosts_own_24_and_no_other_network(self):
        # Another private network's .255 is a valid broadcast in itself and still refused for this host: the one
        # datagram that is not unicast stays on the projector's own segment.
        self.assertEqual(conformance.check_broadcast_address(BROADCAST, HOST), BROADCAST)
        self.assertEqual(conformance.check_broadcast_address(BROADCAST, "10.0.2.10"), BROADCAST)
        for elsewhere in (
            ".".join(["10", "9", "9", "255"]),
            ".".join(["172", "16", "255", "255"]),
            ".".join(["10", "255", "255", "255"]),
            ".".join(["169", "254", "255", "255"]),
            ".".join(["10", "0", "3", "255"]),  # the next /24
            "192.0.2.255",
        ):
            with self.subTest(elsewhere=elsewhere):
                self.assertEqual(conformance.check_broadcast_address(elsewhere), elsewhere, "valid on its own")
                with self.assertRaisesRegex(safety.Refused, "not the broadcast address of the /24"):
                    conformance.check_broadcast_address(elsewhere, HOST)
        for host in ("pj.example", "", None, "10.0.2"):
            with self.subTest(host=host):
                if host is None:  # no host: the structural checks only
                    self.assertEqual(conformance.check_broadcast_address(BROADCAST, host), BROADCAST)
                else:
                    with self.assertRaisesRegex(safety.Refused, "not an IPv4 address"):
                        conformance.check_broadcast_address(BROADCAST, host)
        for number in (5, True, 167772415):  # an integer or a boolean is not an address written out
            with self.subTest(number=number), self.assertRaises(safety.Refused):
                conformance.check_broadcast_address(number)

    def test_a_net_will_not_broadcast_anywhere_but_to_a_private_directed_broadcast(self):
        for bad in ("255.255.255.255", HOST, ".".join(["8", "8", "8", "8"]), "pj.example", ""):
            with self.subTest(bad=bad), self.assertRaises(safety.Refused):
                conformance.Net(HOST, dict(safety.PORTS), local="127.0.0.1", listen_port=None, broadcast_to=bad)
        for elsewhere in (".".join(["10", "9", "9", "255"]), ".".join(["172", "16", "255", "255"]), "192.0.2.255"):
            with self.subTest(elsewhere=elsewhere), self.assertRaisesRegex(safety.Refused, "not the broadcast"):
                conformance.Net(HOST, dict(safety.PORTS), local="127.0.0.1", listen_port=None, broadcast_to=elsewhere)
        net = conformance.Net(HOST, dict(safety.PORTS), local="127.0.0.1", listen_port=None, broadcast_to=BROADCAST)
        self.assertEqual(net.broadcast_to, BROADCAST)

    def test_the_plan_printed_before_confirmation_says_it_is_a_broadcast_and_where(self):
        out = self.path("real.json")
        with no_network() as calls:
            code, stdout, stderr = run_main(["record", "--target", "real", "--host", HOST, "--out", out])
        self.assertEqual((code, calls), (1, []))
        self.assertIn("AFC1", stdout)
        self.assertIn("BROADCAST to %s" % BROADCAST, stdout)
        self.assertIn("every PJLink device on this segment may answer", stdout)
        self.assertIn("never their addresses", stdout)
        self.assertIn("AFC1.1", stdout)
        self.assertIn("any datagram but that one search", stdout)
        self.assertNotIn("a broadcast, any other datagram", stdout, "the old promise is gone")
        self.assertFalse(os.path.exists(out))

    def test_only_afc1_and_the_time_it_takes(self):
        self.assertEqual(conformance.parse_only("afc1, c2"), ("AFC1", "C2"))
        self.assertEqual([ex.id for ex in conformance.plan(("AFC1",))], ["AFC1.1"])
        self.assertEqual([ex.id for ex in conformance.plan(("C12", "AFC1"))], ["C12.1", "AFC1.1"])
        self.assertIn("AFC1.1", [ex.id for ex in conformance.plan(("C14",))])
        with self.assertRaises(ValueError):
            conformance.parse_only("AFC2")
        opts = real_options(self.path("x.json"), broadcast_wait_s=12.0, budget_s=1.0)
        self.assertGreaterEqual(conformance.longest_s(opts, conformance.plan(("AFC1",))), 12.0)
        self.assertEqual(conformance.Options(target="real", out="x", host=HOST).broadcast_wait_s, 12.0)
        self.assertEqual(conformance.Options(target="fake", out="x").broadcast_wait_s, 3.0)

    def test_usage_and_refusals(self):
        out = self.path("x.json")
        for argv in (
            ["record", "--target", "fake", "--only", "AFC9", "--out", out],
            # AFC1's destination is the /24 broadcast of --host and nothing else: there is no option to move it
            ["record", "--target", "real", "--host", HOST, "--broadcast", BROADCAST, "--out", out],
            ["record", "--target", "real", "--host", HOST, "--broadcast", "192.0.2.255", "--out", out],
            ["record", "--target", "fake", "--broadcast", BROADCAST, "--out", out],
        ):
            with self.subTest(argv=argv), no_network() as calls:
                code, _, _ = run_main(argv)
                self.assertEqual((code, calls), (2, []))

    def test_a_directed_broadcast_on_a_paper_network_is_one_datagram_from_one_socket(self):
        PaperSocket.reset()
        out = self.path("real.json")
        with paper_network():
            code, _, err = record_quietly(paper_options(out, only=("AFC1",)))
        self.assertEqual(code, 0, err)
        log = list(PaperSocket.log)
        self.assertEqual([(e[2], e[3]) for e in log if e[0] == "sendto"], [(b"%2SRCH\r", (BROADCAST, 4352))])
        self.assertEqual(len([e for e in log if e[0] == "setsockopt" and e[3] == socket.SO_BROADCAST]), 1)
        self.assertFalse([e for e in log if e[0] == "bind" and e[2][0] in ("", "0.0.0.0", BROADCAST)])
        [entry] = load(out)["exchanges"]
        self.assertEqual((entry["id"], entry["channel"], entry["broadcast"]), ("AFC1.1", "broadcast", "directed"))
        self.assertEqual((entry["replies"], entry["others"], entry["others_detail"]), ([], 0, []))
        self.assertEqual(entry["sent"], "%2SRCH\\r")

    def test_a_datagram_the_system_will_not_send_costs_its_own_entry_and_nothing_else(self):
        # ENETUNREACH (no route to the /24), EPERM (an output firewall), EACCES: AFC1 sits in the middle of the real
        # run, so a failed broadcast must not lose the transcript or the probes after it.
        for code, name in ((errno.ENETUNREACH, "ENETUNREACH"), (errno.EPERM, "EPERM"), (errno.EACCES, "EACCES")):
            PaperSocket.reset(send_error={BROADCAST: code})
            out = self.path("broadcast-%s.json" % name)
            with self.subTest(errno=name), paper_network():
                run_code, stdout, err = record_quietly(paper_options(out))
                self.assertEqual(run_code, 0, err)
                with open(out, encoding="utf-8") as fh:
                    text = fh.read()
                doc = json.loads(text)
                probes = [e["probe"] for e in doc["exchanges"]]
                self.assertIn("AFC1", probes)
                self.assertEqual(probes[-1], "C13", "the probe after AFC1 still ran")
                self.assertFalse({"AFC1.1", "C13.1"} & set(doc["meta"]["skipped"]), "AFC1 and C13 were not skipped")
                [afc1] = [e for e in doc["exchanges"] if e["probe"] == "AFC1"]
                self.assertEqual(afc1["broadcast"], "error: " + name)
                self.assertEqual((afc1["replies"], afc1["others"], afc1["others_detail"]), ([], 0, []))
                self.assertFalse(afc1["sent"], "nothing went out")
                self.assertIn("not sent (error: %s)" % name, afc1["note"])
                notes = "\n".join(doc["summary"]["notes"])
                self.assertIn("AFC1 sent nothing (error: %s)" % name, notes)
                self.assertIn("(error: %s); listener on UDP 4352: ok" % name, notes)
                [c12] = [e for e in doc["exchanges"] if e["probe"] == "C12"]
                self.assertEqual(c12["sent"], "%2SRCH\\r", "C12's unicast datagram went out as always")
                for private in (HOST, BROADCAST, LOCAL):
                    self.assertNotIn(private, text)
                self.assertIn("AFC1 sent nothing", stdout, "the run says so on screen too")

    def test_any_nets_oserror_costs_its_probe_only(self):
        # A Net other than the real one (a stub, a wrapper) that raises at AFC1's exchange: record() still writes
        # the transcript, with that probe's entry and every other.
        class FailingNet:
            local = LOCAL

            def __init__(self, failing):
                self.failing = failing

            def run(self, exchange, opts):
                if exchange.probe in self.failing:
                    raise OSError(errno.ENETUNREACH, os.strerror(errno.ENETUNREACH))
                return {"connect": "refused", "sent": b"", "replies": []}

        for failing in (("AFC1",), ("C12",), ("C2", "C13", "AFC1")):
            out = self.path("failing-%s.json" % "-".join(failing))
            with self.subTest(failing=failing), mock.patch.object(safety, "MIN_PACE_S", 0.01):
                code, stdout, err = record_quietly(
                    real_options(out, pace_s=0.01), net_factory=lambda host, opts, f=failing: FailingNet(f)
                )
                self.assertEqual(code, 0, err)
                doc = load(out)
                # (PJLink is left alone after greetings that never came: those probes are skipped, as always)
                self.assertFalse({"C12.1", "AFC1.1", "C13.1"} & set(doc["meta"]["skipped"]))
                ids = [e["probe"] for e in doc["exchanges"]]
                self.assertEqual(ids[-1], "C13", "every probe after the failed one ran")
                for entry in doc["exchanges"]:
                    if entry["probe"] in failing:
                        self.assertIn("error: ENETUNREACH", entry["note"])
                        self.assertFalse(entry["sent"])
                        if entry["probe"] == "AFC1":
                            self.assertEqual(entry["broadcast"], "error: ENETUNREACH")
                if "AFC1" in failing:
                    self.assertIn("AFC1 sent nothing (error: ENETUNREACH)", "\n".join(doc["summary"]["notes"]))
                    self.assertIn("AFC1 sent nothing", stdout)

    def test_a_unicast_search_the_system_will_not_send_is_recorded_the_same_way(self):
        PaperSocket.reset(send_error={HOST: errno.ENETUNREACH})
        out = self.path("unicast.json")
        with paper_network():
            run_code, _, err = record_quietly(paper_options(out))
        self.assertEqual(run_code, 0, err)
        doc = load(out)
        [c12] = [e for e in doc["exchanges"] if e["probe"] == "C12"]
        self.assertEqual((c12["replies"], c12["sent"]), ([], ""))
        self.assertIn("not sent (error: ENETUNREACH)", c12["note"])
        self.assertEqual([e["probe"] for e in doc["exchanges"]][-2:], ["AFC1", "C13"])
        [afc1] = [e for e in doc["exchanges"] if e["probe"] == "AFC1"]
        self.assertEqual(afc1["broadcast"], "directed", "the broadcast went out on its own")

    def test_a_socket_that_will_not_bind_or_set_broadcast_is_recorded_too(self):
        PaperSocket.reset()
        out = self.path("setup.json")

        def refuse_broadcast_option(self, *args):
            if args[:2] == (socket.SOL_SOCKET, socket.SO_BROADCAST):
                raise OSError(errno.EPERM, os.strerror(errno.EPERM))

        with paper_network(), mock.patch.object(PaperSocket, "setsockopt", refuse_broadcast_option):
            run_code, _, err = record_quietly(paper_options(out, only=("AFC1",)))
        self.assertEqual(run_code, 0, err)
        [afc1] = load(out)["exchanges"]
        self.assertEqual(afc1["broadcast"], "error: EPERM")
        self.assertFalse([e for e in PaperSocket.log if e[0] == "sendto"], "nothing was sent")

    def test_the_summary_says_what_the_listener_was_when_the_projector_could_not_be_heard(self):
        # UDP 4352 taken on the VM (the live fake, the dev loop): the projector's reply to 4352 cannot be heard, and
        # the note must not read as if the projector ignored the broadcast.
        PaperSocket.reset(refuse_bind={4352: errno.EADDRINUSE})
        out = self.path("taken.json")
        with paper_network():
            run_code, stdout, err = record_quietly(paper_options(out, only=("AFC1",)))
        self.assertEqual(run_code, 0, err)
        notes = "\n".join(load(out)["summary"]["notes"])
        self.assertIn("(directed); listener on UDP 4352: unavailable: EADDRINUSE", notes)
        self.assertIn("AFC1 warning", notes)
        self.assertIn("could not be heard", notes)
        self.assertIn("does not mean the projector ignored the broadcast", notes)
        self.assertIn("AFC1 warning", stdout)
        PaperSocket.reset()
        out = self.path("heard.json")
        with paper_network():
            run_code, _, err = record_quietly(paper_options(out, only=("AFC1",)))
        self.assertEqual(run_code, 0, err)
        notes = "\n".join(load(out)["summary"]["notes"])
        self.assertIn("listener on UDP 4352: ok", notes)
        self.assertNotIn("AFC1 warning", notes)
        PaperSocket.reset()
        out = self.path("nolistener.json")
        with paper_network():
            run_code, _, err = record_quietly(paper_options(out, only=("AFC1",), listen_port=None))
        self.assertEqual(run_code, 0, err)
        notes = "\n".join(load(out)["summary"]["notes"])
        self.assertIn("listener on UDP 4352: off", notes)
        self.assertIn("AFC1 warning", notes)

    def test_the_replies_of_the_projector_and_of_other_devices(self):
        # The projector's own: from HOST's address (here loopback), to the sender and to the 4352 listener, timed.
        # Other devices (a datagram from another address) are counted, their payloads kept redacted when they are
        # PJLink's and only measured when not, and no address of theirs reaches the transcript.
        listen = free_udp_port()
        pj = ScriptedProjector(reply_to_port=listen, mac="00:00:5e:00:53:0c")
        self.addCleanup(pj.stop)
        other = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        other.bind((OTHER_LOOPBACK, 0))
        self.addCleanup(other.close)

        def another_device():
            time.sleep(0.1)
            other.sendto(b"%2ACKN=00:00:5e:00:53:0a\r", ("127.0.0.1", listen))
            other.sendto(b"%2LKUP=00:00:5E:00:53:0b\r", ("127.0.0.1", listen))
            other.sendto(b"private text, no PJLink about it", ("127.0.0.1", listen))

        thread = threading.Thread(target=another_device, daemon=True)
        thread.start()
        out = self.path("real.json")

        def routed(host, opts):
            return pj.net(listen)

        code, _, err = record_quietly(real_options(out, only=("AFC1",), broadcast_wait_s=0.5), net_factory=routed)
        thread.join(timeout=2)
        self.assertEqual(code, 0, err)
        with open(out, encoding="utf-8") as handle:
            text = handle.read()
        [entry] = json.loads(text)["exchanges"]
        self.assertEqual(entry["broadcast"], "simulated", "the injected Net has no broadcast address")
        self.assertEqual(
            sorted((r["via"], r["from"]) for r in entry["replies"]),
            [("4352", "server_port"), ("source", "server_port")],
        )
        self.assertEqual(entry["others"], 3)
        detail = entry["others_detail"]
        self.assertEqual([d["via"] for d in detail], ["4352"] * 3)
        self.assertEqual([d["length"] for d in detail], [25, 25, 32])
        self.assertEqual(detail[0]["data"], "%2ACKN=00:00:5e:00:53:02\\r", "a MAC of its own: the next placeholder")
        self.assertEqual(
            detail[1]["data"], "%2LKUP=00:00:5e:00:53:03\\r", "mixed letters: the case of the majority, a tie is lower"
        )
        self.assertIsNone(detail[2]["data"], "not a PJLink datagram: its length only")
        self.assertNotIn(OTHER_LOOPBACK, text)
        self.assertNotIn("private text", text)
        for original in ("0a", "0b", "0c"):
            self.assertNotIn("00:00:5e:00:53:" + original, text.lower())
        self.assertTrue(all(d["t_ms"] >= 0 for d in detail))
        self.assertIn(
            "AFC1: 2 reply(ies) from the projector, 3 from other devices (simulated)",
            "\n".join(load(out)["summary"]["notes"]),
        )


# --- §9.3 on the real fake ------------------------------------------------------------------------------------

# The profile's search reply goes to UDP 4352 of the sender (08 R2), a port a test may not bind (ports 0 only):
# these runs move it to the sender's own port, on both sides of every comparison.
TEST_SET = {"switches.udp.srch_reply_to": "source"}
PLAN = conformance.plan()
PJLINK_COUNT = sum(1 for ex in PLAN if ex.channel == "pjlink")


def start_test_fake(profile):
    return server.start(profile=profile, set=TEST_SET, start="on")


def predict(profile, exchange):
    """What F1's model, asked directly (no socket), says this exchange shows; in view()'s form."""
    projector = model.Projector(profiles.resolve(profile, set=TEST_SET), model.ManualClock(), start="on")
    if exchange.channel == "pjlink":
        conn = types.SimpleNamespace()
        greeting = projector.pjlink_greeting(conn)
        reply, end = b"", "open"
        for write in exchange.writes:
            for line in safety.split_lines(write):
                result = projector.pjlink_line(conn, line.rstrip(b"\r\n"), greeting.seed)
                reply += result.reply or b""
                if result.reply is None or result.close != "keep":
                    end = "closed"
                    break
            if end == "closed":
                break
        return {"greeting": safety.escape(greeting.data), "reply": safety.escape(reply) if reply else None, "end": end}
    if exchange.channel in ("udp", "broadcast"):
        out = projector.udp_in(exchange.writes[0], ("127.0.0.1", 50000))
        return {"replies": sorted(("source" if d[1] == 50000 else "4352", safety.escape(data)) for d, data, _ in out)}
    return {"k01": projector.ports()["k01"]}


def view(entry):
    """A recorded exchange in predict()'s form (an end by FIN or RST is "closed")."""
    if entry["channel"] == "pjlink":
        end = "closed" if entry["end"] in ("fin", "rst") else entry["end"]
        return {"greeting": entry["greeting"], "reply": entry["reply"], "end": end}
    if entry["channel"] in ("udp", "broadcast"):
        return {"replies": sorted((r["via"], r["data"]) for r in entry["replies"])}
    return {"k01": "serve" if entry["connect"] == "ok" and entry["end"] == "open" else entry["connect"]}


def expected_differences(a_profile, b_profile):
    """The differences compare() must find between recordings of two profiles: wherever the model answers
    differently, values compared by shape (two unseeded runs) and C10's FIN or RST as one end."""
    expected = set()
    for exchange in PLAN:
        pa, pb = predict(a_profile, exchange), predict(b_profile, exchange)
        if exchange.channel == "pjlink":
            for field in ("greeting", "reply"):
                if conformance.shape(pa[field]) != conformance.shape(pb[field]):
                    expected.add((exchange.id, field))
            if pa["end"] != pb["end"]:
                expected.add((exchange.id, "end"))
        elif pa != pb:
            expected.add((exchange.id, "replies" if exchange.channel in ("udp", "broadcast") else "connect"))
    return expected


class FakeTargetTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls._tmp = tempfile.TemporaryDirectory(prefix="conformance-fake-")
        cls.tmp = cls._tmp.name
        cls.docs = {}
        for name, profile in (("a", "ltv3500pro"), ("b", "ltv3500pro"), ("fixed", "fixed")):
            path = os.path.join(cls.tmp, name + ".json")
            code, _, err = record_quietly(fake_options(path, profile=profile), fake_factory=start_test_fake)
            if code != 0:
                raise AssertionError("recording %s failed: %s" % (name, err))
            cls.docs[name] = load(path)

    @classmethod
    def tearDownClass(cls):
        cls._tmp.cleanup()

    def test_each_recording_shows_what_the_model_answers(self):
        for name, profile in (("a", "ltv3500pro"), ("fixed", "fixed")):
            doc = self.docs[name]
            self.assertEqual([e["id"] for e in doc["exchanges"]], [ex.id for ex in PLAN])
            self.assertEqual((doc["meta"]["skipped"], doc["meta"]["stopped"]), ([], None))
            self.assertEqual(doc["meta"]["profile"], profile)
            for exchange, entry in zip(PLAN, doc["exchanges"], strict=True):
                with self.subTest(profile=profile, id=exchange.id):
                    self.assertEqual(view(entry), predict(profile, exchange))
                    self.assertEqual(entry["line"], conformance.line_text(exchange.writes))
        greetings = self.docs["a"]["summary"]["C1"]["greetings"]
        self.assertEqual(sum(greetings.values()), PJLINK_COUNT)

    def test_two_fakes_of_the_same_profile_give_no_difference(self):
        result = conformance.compare(self.docs["a"], self.docs["b"])
        self.assertEqual(result["differences"], [])
        self.assertEqual((result["only_a"], result["only_b"]), ([], []))
        self.assertEqual(len(result["timings"]), len(PLAN))

    def test_fixed_against_ltv3500pro_gives_exactly_the_expected_differences(self):
        expected = expected_differences("ltv3500pro", "fixed")
        # §2.5 itself: `fixed` keeps sessions (so every query's connection stays open) and answers ERR1.
        self.assertIn(("C2.1", "end"), expected)
        self.assertIn(("C8.1", "reply"), expected)
        self.assertIn(("C10.1", "reply"), expected, "a kept session answers C10's second line")
        result = conformance.compare(self.docs["a"], self.docs["fixed"])
        found = {(d["id"], d["field"]) for d in result["differences"]}
        self.assertEqual(found, expected)
        named = {(d["id"], d["field"]): d["bears_on"] for d in result["differences"]}
        self.assertIn("pjlink.sessions", named[("C2.1", "end")])
        self.assertIn("pjlink.errors", named[("C8.1", "reply")])
        self.assertIn("pjlink.sessions", named[("C10.1", "reply")])
        for (xid, field), keys in named.items():
            self.assertTrue(keys, "%s %s names what it bears on" % (xid, field))

    def test_the_diff_command(self):
        paths = {}
        for name, doc in self.docs.items():
            paths[name] = os.path.join(self.tmp, "cmd-%s.json" % name)
            with open(paths[name], "w", encoding="utf-8") as fh:
                json.dump(doc, fh)
        code, stdout, _ = run_main(["diff", paths["a"], paths["b"]])
        self.assertEqual(code, 0)
        self.assertIn("0 difference(s)", stdout)
        count = len(expected_differences("ltv3500pro", "fixed"))
        report = os.path.join(self.tmp, "report", "report.md")
        code, stdout, _ = run_main(["diff", paths["a"], paths["fixed"], "--report", report])
        self.assertEqual(code, 1)
        self.assertIn("%d difference(s)" % count, stdout)
        with open(report, encoding="utf-8") as fh:
            text = fh.read()
        self.assertIn("## Differences (%d)" % count, text)
        self.assertIn("`pjlink.sessions`", text)
        self.assertIn("## Timings", text)
        code, _, _ = run_main(["diff", paths["a"], os.path.join(self.tmp, "missing.json")])
        self.assertEqual(code, 2)
        code, _, err = run_main(["diff", paths["a"], paths["b"], "--report", os.path.join(ROOT, "docs", "r.md")])
        self.assertEqual(code, 1)
        self.assertIn("not under build/", err)

    def test_seeding(self):
        # A transcript that says another input, name, AVMT and signal (as the house's might); the fake seeded
        # from it answers the same, so with the link between them the value probes compare exactly.
        real = copy.deepcopy(self.docs["a"])
        real["meta"].update(target="real", host="10.0.2.160", profile=None, run_id=secrets.token_hex(8))
        changes = {"INPT": "32", "NAME": "<name>", "AVMT": "31", "IRES": "1920 1080"}
        for entry in real["exchanges"]:
            if entry["reply"]:
                for command, value in changes.items():
                    entry["reply"] = re.sub(r"(%s=)[^\\]*" % command, r"\g<1>" + value, entry["reply"])
        changed = {r["id"] for r, a in zip(real["exchanges"], self.docs["a"]["exchanges"], strict=True) if r != a}
        self.assertTrue({"C3.1", "C5.1", "C6.1", "C7.1"} <= changed)
        seed_path = os.path.join(self.tmp, "seed-real.json")
        with open(seed_path, "w", encoding="utf-8") as fh:
            json.dump(real, fh)
        out = os.path.join(self.tmp, "seeded.json")
        code, _, err = record_quietly(fake_options(out, seed=seed_path), fake_factory=start_test_fake)
        self.assertEqual(code, 0, err)
        seeded = load(out)
        self.assertEqual(seeded["meta"]["seed"]["run_id"], real["meta"]["run_id"])
        self.assertEqual(
            seeded["meta"]["seed"]["values"],
            {
                "source": "hdmi2",
                "foreground": "livetv",
                "settings.name": "<name>",
                "avmt_stored": "31",
                "signal.hdmi2": "1920 1080",
            },
        )
        self.assertEqual(seeded["meta"]["notes"], [])
        by_id = {e["id"]: e["reply"] for e in seeded["exchanges"]}
        self.assertEqual(by_id["C5.1"], "%1INPT=32\\r")
        self.assertEqual(by_id["C3.1"], "%1NAME=<name>\\r")
        self.assertEqual(by_id["C6.1"], "%1AVMT=31\\r")
        self.assertEqual(by_id["C7.1"], "%2IRES=1920 1080\\r")
        result = conformance.compare(real, seeded)
        self.assertEqual(result["values"], "exact")
        self.assertEqual(result["differences"], [])
        # The unseeded fake against the same transcript: compared by shape, so no difference either ...
        unseeded = conformance.compare(real, self.docs["a"])
        self.assertEqual((unseeded["values"], unseeded["differences"]), ("shape", []))
        # ... and compared exactly (as if seeded), exactly the lines whose values changed differ.
        linked = copy.deepcopy(self.docs["a"])
        linked["meta"]["seed"] = {"run_id": real["meta"]["run_id"], "values": {}}
        exact = conformance.compare(real, linked)
        self.assertEqual({(d["id"], d["field"]) for d in exact["differences"]}, {(i, "reply") for i in changed})

    def test_seed_values_from_other_states(self):
        def transcript(inpt, ires):
            lines = {"C5.1": ("%1INPT ?\\r", inpt), "C7.1": ("%2IRES ?\\r", ires)}
            return {"exchanges": [{"id": i, "line": line, "reply": reply} for i, (line, reply) in lines.items()]}

        values, notes = conformance.seed_values(transcript("%1INPT=ERR3\\r", "%2IRES=ERR3\\r"))
        self.assertEqual((values, notes), ([("foreground", "home")], []))
        values, _ = conformance.seed_values(transcript("%1INPT=0\\r", "%2IRES=1280 720\\r"))
        self.assertEqual(values, [("source", "other"), ("foreground", "livetv")], "the model keeps no other signal")
        values, _ = conformance.seed_values(transcript("%1INPT=34\\r", "%2IRES=ERR3\\r"))
        self.assertEqual(values, [("source", "av"), ("foreground", "livetv"), ("signal.av", "")])
        values, notes = conformance.seed_values(transcript("%1INPT=7\\r", None))
        self.assertEqual(values, [])
        self.assertTrue(notes)

    def test_the_budget_stops_new_probes_on_the_fake(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = os.path.join(tmp, "short.json")
            code, stdout, _ = record_quietly(fake_options(out, budget_s=0.05, pace_s=0.02))
            self.assertEqual(code, 0)
            doc = load(out)
        ran = [e["id"] for e in doc["exchanges"]]
        self.assertGreaterEqual(len(ran), 1)
        self.assertLess(len(ran), len(PLAN))
        self.assertEqual(ran + doc["meta"]["skipped"], [ex.id for ex in PLAN])
        self.assertTrue(doc["meta"]["stopped"].startswith("budget"))
        self.assertIn("not run", stdout)

    def test_a_fake_that_cannot_start_is_reported(self):
        def broken(profile):
            raise OSError("no port")

        with tempfile.TemporaryDirectory() as tmp:
            out = os.path.join(tmp, "x.json")
            code, _, err = record_quietly(fake_options(out), fake_factory=broken)
            self.assertEqual(code, 1)
            self.assertIn("could not start", err)
            self.assertFalse(os.path.exists(out))


# --- the diff on its own --------------------------------------------------------------------------------------


def entry(xid, line, *, channel="pjlink", **fields):
    base = {
        "id": xid,
        "probe": xid.split(".")[0],
        "channel": channel,
        "line": line,
        "sent": line,
        "connect": "ok",
        "t_connect_ms": 1,
        "greeting": "PJLINK 0 \\r",
        "t_greeting_ms": 2,
        "reply": None,
        "t_reply_ms": 3,
        "end": "fin",
        "t_end_ms": 4,
    }
    base.update(fields)
    return base


def doc(*entries, **meta):
    base = {"target": "fake", "host": "127.0.0.1", "run_id": secrets.token_hex(4), "seed": None, "mac_case": "lower"}
    base.update(meta)
    return {"format": conformance.FORMAT, "version": 1, "meta": base, "exchanges": list(entries), "summary": {}}


class DiffTest(unittest.TestCase):
    def test_timings_never_count(self):
        a = doc(entry("C2.1", "%1POWR ?\\r", reply="%1POWR=1\\r"))
        b = doc(entry("C2.1", "%1POWR ?\\r", reply="%1POWR=1\\r", t_greeting_ms=29000, t_reply_ms=29010))
        result = conformance.compare(a, b)
        self.assertEqual(result["differences"], [])
        self.assertEqual(result["timings"][0]["b"]["t_greeting_ms"], 29000)

    def test_c10_fin_against_rst_is_a_note_and_against_open_a_difference(self):
        line = "%1POWR ?\\r + %1NAME ?\\r"
        a = doc(entry("C10.1", line, reply="%1POWR=1\\r", end="fin"))
        b = doc(entry("C10.1", line, reply="%1POWR=1\\r", end="rst"))
        result = conformance.compare(a, b)
        self.assertEqual(result["differences"], [])
        self.assertTrue(any("FIN or RST" in n for n in result["notes"]))
        c = doc(entry("C10.1", line, reply="%1POWR=1\\r", end="open"))
        self.assertEqual([d["field"] for d in conformance.compare(a, c)["differences"]], ["end"])
        d = doc(entry("C2.1", "%1POWR ?\\r", end="fin"))
        e = doc(entry("C2.1", "%1POWR ?\\r", end="rst"))
        self.assertEqual([x["field"] for x in conformance.compare(d, e)["differences"]], ["end"], "only C10")

    def test_a_greeting_difference_is_c1s(self):
        a = doc(entry("C3.1", "%1NAME ?\\r"))
        b = doc(entry("C3.1", "%1NAME ?\\r", greeting="PJLINK 0\\r"))
        [difference] = conformance.compare(a, b)["differences"]
        self.assertEqual(difference["field"], "greeting")
        self.assertIn("PJ9", difference["rules"])
        self.assertIn("pjlink.seed_case", difference["bears_on"])

    def search(self, data, *, listener="ok", via="source", **meta):
        replies = [{"via": via, "from": "server_port", "data": data, "t_ms": 1}]
        e = entry("C12.1", "%2SRCH\\r", channel="udp", replies=replies, listener=listener, connect=None, end=None)
        return doc(e, **meta)

    def test_the_macs_case_is_a_difference_unless_the_mac_has_no_letter(self):
        a = self.search("%2ACKN=00:00:5E:00:53:01\\r", mac_case="upper")
        b = self.search("%2ACKN=00:00:5e:00:53:01\\r", mac_case="lower")
        [difference] = conformance.compare(a, b)["differences"]
        self.assertEqual(difference["field"], "replies")
        self.assertIn("udp.mac_case", difference["bears_on"])
        c = self.search("%2ACKN=00:00:5e:00:53:01\\r", mac_case="none")
        result = conformance.compare(a, c)
        self.assertEqual(result["differences"], [])
        self.assertTrue(any("no letter" in n for n in result["notes"]))

    def test_without_this_vms_listener_only_the_replies_to_the_sender_compare(self):
        a = self.search("%2ACKN=00:00:5e:00:53:01\\r", via="4352")
        b = self.search("%2ACKN=00:00:5e:00:53:01\\r", via="4352", listener="unavailable: EADDRINUSE")
        b["exchanges"][0]["replies"] = []
        result = conformance.compare(a, b)
        self.assertEqual(result["differences"], [])
        self.assertTrue(any("listener" in n for n in result["notes"]))
        b["exchanges"][0]["listener"] = "ok"
        self.assertEqual([d["field"] for d in conformance.compare(a, b)["differences"]], ["replies"])

    def broadcast(self, replies, *, listener="ok", **meta):
        e = entry(
            "AFC1.1", "%2SRCH\\r", channel="broadcast", replies=replies, listener=listener, connect=None, end=None
        )
        return doc(e, **meta)

    def test_afc1_compares_the_projectors_replies_like_c12_and_names_what_it_bears_on(self):
        reply = {"via": "4352", "from": "server_port", "data": "%2ACKN=00:00:5E:00:53:01\\r", "t_ms": 1}
        a = self.broadcast([reply], mac_case="upper")
        self.assertEqual(conformance.compare(a, self.broadcast([dict(reply, t_ms=9000)]))["differences"], [])
        self.assertEqual(conformance.compare(a, self.broadcast([]))["differences"][0]["field"], "replies")
        [difference] = conformance.compare(a, self.broadcast([dict(reply, data="%2ACKN=00:00:5e:00:53:01\\r")],
                                                             mac_case="lower"))["differences"]  # fmt: skip
        self.assertEqual((difference["id"], difference["probe"], difference["field"]), ("AFC1.1", "AFC1", "replies"))
        self.assertIn("udp.mac_case", difference["bears_on"])
        self.assertIn("udp.srch_filtered", difference["bears_on"])
        self.assertIn("F11", difference["rules"])
        self.assertEqual(conformance.compare(a, a)["differences"], [])
        # Other devices' answers (counted, redacted) are never compared: a real house has others, the fake none.
        b = self.broadcast([reply], mac_case="upper")
        b["exchanges"][0].update(others=4, others_detail=[{"via": "4352", "data": None, "length": 9, "t_ms": 5}])
        self.assertEqual(conformance.compare(a, b)["differences"], [])
        # Without this VM's listener only the replies to the sender compare, as C12's.
        c = self.broadcast([], listener="unavailable: EADDRINUSE")
        result = conformance.compare(a, c)
        self.assertEqual(result["differences"], [])
        self.assertTrue(any("AFC1.1" in n and "listener" in n for n in result["notes"]))

    def test_shapes(self):
        self.assertEqual(conformance.shape("%1INPT=31\\r"), "%1INPT=3x\\r")
        self.assertEqual(conformance.shape("%1INPT=ERR3\\r"), "%1INPT=ERR3\\r")
        self.assertEqual(conformance.shape("%1INPT=0\\r"), "%1INPT=0\\r")
        self.assertEqual(conformance.shape("%1POWR=1\\r%1NAME=AWOL\\r"), "%1POWR=1\\r%1NAME=<text>\\r")
        self.assertEqual(conformance.shape("%1AVMT=31\\r"), "%1AVMT=nn\\r")
        self.assertEqual(conformance.shape("%2IRES=1920 1080\\r"), "%2IRES=w h\\r")
        self.assertEqual(conformance.shape("%1CLSS=CLASS2\\r"), "%1CLSS=CLASS2\\r")
        self.assertIsNone(conformance.shape(None))

    def test_one_side_only_and_another_line(self):
        a = doc(entry("C2.1", "%1POWR ?\\r"), entry("C3.1", "%1NAME ?\\r"))
        b = doc(entry("C2.1", "%2POWR ?\\r"))
        result = conformance.compare(a, b)
        self.assertEqual(result["only_a"], ["C3.1"])
        self.assertEqual([d["field"] for d in result["differences"]], ["line"])

    def test_seeded_runs_link_either_way(self):
        a = doc()
        b = doc(seed={"run_id": a["meta"]["run_id"], "values": {}})
        self.assertTrue(conformance.linked(a, b))
        self.assertTrue(conformance.linked(b, a))
        self.assertFalse(conformance.linked(a, doc()))

    def test_a_file_that_is_not_a_transcript(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "x.json")
            with open(path, "w", encoding="utf-8") as fh:
                json.dump({"format": "other"}, fh)
            code, _, err = run_main(["diff", path, path])
        self.assertEqual(code, 2)
        self.assertIn("not a conformance transcript", err)


class EntryPointTest(unittest.TestCase):
    def test_runs_alone_under_python3_isolated(self):
        import subprocess

        script = os.path.join(TOOLS, "fakepj", "conformance.py")
        result = subprocess.run(
            [sys.executable, "-I", "-B", script, "record", "--target", "real", "--host", "127.0.0.1", "--out", "x"],
            capture_output=True,
            text=True,
            timeout=30,
            cwd=tempfile.gettempdir(),
        )
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("loopback", result.stderr)
        result = subprocess.run(
            [sys.executable, "-I", "-B", script, "--help"], capture_output=True, text=True, timeout=30
        )
        self.assertEqual(result.returncode, 0)
        self.assertIn("record", result.stdout)


if __name__ == "__main__":
    unittest.main()

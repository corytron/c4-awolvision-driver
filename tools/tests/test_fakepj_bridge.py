"""Unit tests for tools/fakepj/bridge.py, the socket bridge of docs/fake-projector-design.md §7.6: connect, send,
poll and close against a fake; the refused, silent (no event), reset and closed outcomes; UDP send, broadcast
routing and listen; from_host translation; a non-loopback target refused; the scaled now_ms.

Everything binds 127.0.0.1 on ports the system picks. The first group runs the bridge against small loopback
servers of its own (so each outcome is exact); the second against the fake projector itself (tools/fakepj/server.py),
skipped with the reason while that module cannot be imported.

Run: python3 -B -m unittest discover -s tools/tests -p test_fakepj_bridge.py -v
"""

import base64
import contextlib
import os
import socket
import struct
import sys
import threading
import time
import unittest
from unittest import mock

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)

from fakepj import bridge  # noqa: E402

try:
    from fakepj import server as fake_server  # noqa: E402
    from fakepj import wire  # noqa: E402

    SERVER_ERROR = None
except Exception as error:  # noqa: BLE001 - the reason the second group is skipped
    fake_server = wire = None
    SERVER_ERROR = "%s: %s" % (error.__class__.__name__, error)

HOST = "10.0.2.160"  # the placeholder projector (docs/scaffold-design.md)
MOVED = "10.0.2.161"


def b64(data):
    return base64.b64encode(data).decode("ascii")


def unb64(text):
    return base64.b64decode(text)


class FakeClock:
    """A monotonic clock the test moves."""

    def __init__(self):
        self.now = 1000.0
        self.lock = threading.Lock()

    def __call__(self):
        with self.lock:
            return self.now

    def advance(self, seconds):
        with self.lock:
            self.now += seconds


class StubTcp:
    """A loopback TCP server: `behaviour(conn)` runs per accepted connection in its own thread."""

    def __init__(self, behaviour):
        self.behaviour = behaviour
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.sock.bind(("127.0.0.1", 0))
        self.sock.listen(8)
        self.sock.settimeout(0.1)
        self.port = self.sock.getsockname()[1]
        self.received = []
        self.peers = []
        self.stopping = False
        self.threads = []
        self.thread = threading.Thread(target=self._loop, daemon=True)
        self.thread.start()

    def _loop(self):
        while not self.stopping:
            try:
                conn, peer = self.sock.accept()
            except (TimeoutError, OSError):
                continue
            self.peers.append(peer)
            t = threading.Thread(target=self._run, args=(conn,), daemon=True)
            self.threads.append(t)
            t.start()

    def _run(self, conn):
        conn.settimeout(0.5)  # a client the test leaves idle does not hold the clean-up long
        try:
            self.behaviour(self, conn)
        except OSError:
            pass
        finally:
            with contextlib.suppress(OSError):
                conn.close()

    def close(self):
        self.stopping = True
        self.thread.join(timeout=2)
        for t in self.threads:
            t.join(timeout=3)
        self.sock.close()


def pjlink_like(stub, conn):
    """Greeting, one line, one reply, close (FIN)."""
    conn.sendall(b"PJLINK 0 \r")
    line = b""
    while not line.endswith(b"\r"):
        chunk = conn.recv(100)
        if not chunk:
            return
        line += chunk
    stub.received.append(line)
    conn.sendall(b"%1POWR=1\r")


def k01_like(stub, conn):
    """No greeting; every chunk recorded and ACKed; kept until the client closes."""
    while True:
        chunk = conn.recv(100)
        if not chunk:
            stub.received.append(b"<eof>")
            return
        stub.received.append(chunk)
        conn.sendall(b"k01y\r")


def resets(stub, conn):
    conn.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))


def closes(stub, conn):
    conn.sendall(b"bye\r")


class StubUdp:
    """A loopback UDP socket that records datagrams and answers a search to the sender."""

    def __init__(self, answer=b"%2ACKN=00:00:5e:00:53:01\r"):
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.bind(("127.0.0.1", 0))
        self.sock.settimeout(0.1)
        self.port = self.sock.getsockname()[1]
        self.answer = answer
        self.received = []
        self.stopping = False
        self.thread = threading.Thread(target=self._loop, daemon=True)
        self.thread.start()

    def _loop(self):
        while not self.stopping:
            try:
                data, source = self.sock.recvfrom(65535)
            except (TimeoutError, OSError):
                continue
            self.received.append((data, source))
            if data.startswith(b"%2SRCH") and self.answer is not None:
                self.sock.sendto(self.answer, source)

    def send_to(self, address, data):
        self.sock.sendto(data, address)

    def close(self):
        self.stopping = True
        self.thread.join(timeout=2)
        self.sock.close()


def refusing_port(case):
    """A port that refuses: bound and never listening, held until the test ends, so no other test takes it."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.bind(("127.0.0.1", 0))
    case.addCleanup(sock.close)
    return sock.getsockname()[1]


class BridgeCase(unittest.TestCase):
    """A bridge over stub projectors: self.projectors[id] = {"id", "bind", "ports"}."""

    scale = 1.0

    def setUp(self):
        self.projectors = {}
        self.pointed = []
        self.bridge = bridge.Bridge(self.lookup, scale=self.scale, notify=self.notify).start()
        self.addCleanup(self.bridge.stop)

    def lookup(self, pj):
        if pj is None and len(self.projectors) == 1:
            return next(iter(self.projectors.values()))
        if pj not in self.projectors:
            raise LookupError("no projector %r" % (pj,))
        return self.projectors[pj]

    def notify(self, pj, target):
        self.pointed.append((pj, target))

    def add(self, pj="pj1", bind="127.0.0.1", **ports):
        ports.setdefault("wol", [])
        self.projectors[pj] = {"id": pj, "bind": bind, "ports": ports}
        return self.projectors[pj]

    def call(self, route, **body):
        status, answer = self.bridge.dispatch(route, body)
        self.assertEqual(status, 200, answer)
        return answer

    def refuse(self, route, **body):
        status, answer = self.bridge.dispatch(route, body)
        self.assertEqual(status, 400, answer)
        return answer["error"]

    def open(self, **body):
        return self.call("/open", **body)["session"]

    def events(self, session, until, timeout=3.0):
        """Poll until `until(events)` holds; every event seen, in order."""
        seen = []
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            seen += self.call("/poll", session=session, wait_ms=100)["events"]
            if until(seen):
                return seen
        self.fail("events never reached the condition: %r" % (seen,))

    @staticmethod
    def kinds(events, conn_id=None):
        return [e["kind"] for e in events if conn_id is None or e.get("id") == conn_id]


class TcpTest(BridgeCase):
    def test_connect_send_poll_close(self):
        stub = StubTcp(pjlink_like)
        self.addCleanup(stub.close)
        self.add(pjlink=stub.port, k01=None, udp=None)
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1", kind="fake")
        conn = self.call("/connect", session=s, host=HOST, port=4352)["id"]
        seen = self.events(s, lambda ev: b"PJLINK 0 \r" in b"".join(unb64(e.get("data_b64", "")) for e in ev))
        self.assertEqual(seen[0]["kind"], "connected")
        self.assertEqual(seen[0]["id"], conn)
        self.assertEqual(self.call("/send", session=s, id=conn, data_b64=b64(b"%1POWR ?\r")), {"ok": True})
        seen += self.events(s, lambda ev: "closed" in self.kinds(ev))
        data = b"".join(unb64(e["data_b64"]) for e in seen if e["kind"] == "data")
        self.assertEqual(data, b"PJLINK 0 \r%1POWR=1\r")
        self.assertEqual(self.kinds(seen)[-1], "closed")
        self.assertEqual(stub.received, [b"%1POWR ?\r"])
        # at_ms never goes back, and every event names the connection.
        self.assertEqual(sorted(e["at_ms"] for e in seen), [e["at_ms"] for e in seen])
        self.assertTrue(all(e["id"] == conn for e in seen))
        # A send after the end is refused with a reason, not an error.
        answer = self.call("/send", session=s, id=conn, data_b64=b64(b"x"))
        self.assertFalse(answer["ok"])
        self.assertEqual(self.call("/close", session=s, id=conn), {"ok": True})

    def test_one_send_is_one_chunk(self):
        stub = StubTcp(k01_like)
        self.addCleanup(stub.close)
        self.add(pjlink=None, k01=stub.port, udp=None)
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        conn = self.call("/connect", session=s, host=HOST, port=4660)["id"]
        self.events(s, lambda ev: "connected" in self.kinds(ev))
        self.call("/send", session=s, id=conn, data_b64=b64(b"k01sU008\rk01sU007\r"))
        self.events(s, lambda ev: "data" in self.kinds(ev))
        self.call("/send", session=s, id=conn, data_b64=b64(b"k01sU008\r"))
        self.events(s, lambda ev: "data" in self.kinds(ev))
        self.assertEqual(stub.received, [b"k01sU008\rk01sU007\r", b"k01sU008\r"])
        self.call("/close", session=s, id=conn)
        deadline = time.monotonic() + 2
        while stub.received[-1] != b"<eof>" and time.monotonic() < deadline:
            time.sleep(0.01)
        self.assertEqual(stub.received[-1], b"<eof>")

    def test_refused_port(self):
        self.add(pjlink=refusing_port(self), k01=None, udp=None)
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        conn = self.call("/connect", session=s, host=HOST, port=4352)["id"]
        seen = self.events(s, lambda ev: len(ev) >= 1)
        self.assertEqual([(e["kind"], e["id"]) for e in seen], [("refused", conn)])

    def test_refused_route(self):
        s = self.open()
        self.call("/route", session=s, host=HOST, kind="refused")
        conn = self.call("/connect", session=s, host=HOST, port=4352)["id"]
        seen = self.events(s, lambda ev: len(ev) >= 1)
        self.assertEqual([(e["kind"], e["id"]) for e in seen], [("refused", conn)])

    def test_reset_and_closed(self):
        rst = StubTcp(resets)
        fin = StubTcp(closes)
        self.addCleanup(rst.close)
        self.addCleanup(fin.close)
        self.add("pj1", pjlink=rst.port, k01=fin.port, udp=None)
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        a = self.call("/connect", session=s, host=HOST, port=4352)["id"]
        b = self.call("/connect", session=s, host=HOST, port=4660)["id"]
        seen = self.events(s, lambda ev: {"reset", "closed"} <= set(self.kinds(ev)))
        self.assertEqual(self.kinds(seen, a), ["connected", "reset"])
        self.assertEqual(self.kinds(seen, b), ["connected", "data", "closed"])

    def test_close_with_rst(self):
        got = []

        def reads(stub, conn):
            try:
                got.append(conn.recv(10))
            except ConnectionResetError:
                got.append("rst")

        stub = StubTcp(reads)
        self.addCleanup(stub.close)
        self.add(pjlink=stub.port, k01=None, udp=None)
        s = self.open()
        self.call("/route", session=s, host=HOST)
        conn = self.call("/connect", session=s, host=HOST, port=4352)["id"]
        self.events(s, lambda ev: "connected" in self.kinds(ev))
        self.call("/close", session=s, id=conn, rst=True)
        deadline = time.monotonic() + 2
        while not got and time.monotonic() < deadline:
            time.sleep(0.01)
        self.assertEqual(got, ["rst"])

    def test_unrouted_host_is_silent(self):
        s = self.open()
        with mock.patch.object(bridge, "_loopback", wraps=bridge._loopback) as guard:
            conn = self.call("/connect", session=s, host="10.0.2.170", port=4352)["id"]
            answer = self.call("/poll", session=s, wait_ms=300)
        self.assertEqual(answer["events"], [])
        guard.assert_not_called()  # no socket was even opened
        self.assertTrue(conn.startswith("c"))

    def test_silent_route_and_unmapped_port(self):
        stub = StubTcp(pjlink_like)
        self.addCleanup(stub.close)
        self.add(pjlink=stub.port, k01=None, udp=None)
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        self.call("/route", session=s, host=MOVED, kind="silent")
        self.call("/connect", session=s, host=HOST, port=80)
        self.call("/connect", session=s, host=MOVED, port=4352)
        self.assertEqual(self.call("/poll", session=s, wait_ms=300)["events"], [])
        self.assertEqual(stub.peers, [])

    def test_other_ports_follow_the_network(self):
        info = self.add(pjlink=refusing_port(self), k01=refusing_port(self), udp=None)
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        info["modes"] = {"pjlink": "serve", "k01": "serve"}  # the network answers: a closed port resets
        a = self.call("/connect", session=s, host=HOST, port=80)["id"]
        seen = self.events(s, lambda ev: len(ev) >= 1)
        self.assertEqual([(e["kind"], e["id"]) for e in seen], [("refused", a)])
        info["modes"] = {"pjlink": "silent", "k01": "silent"}  # standby: nothing answers
        self.call("/connect", session=s, host=HOST, port=80)
        self.assertEqual(self.call("/poll", session=s, wait_ms=200)["events"], [])

    def test_errors(self):
        self.assertIn("no such bridge session", self.refuse("/connect", session="s99", host=HOST, port=4352))
        s = self.open()
        self.assertIn("IPv4", self.refuse("/route", session=s, host="projector.example", pj="pj1"))
        self.assertIn("kind", self.refuse("/route", session=s, host=HOST, kind="direct"))
        self.assertIn("port", self.refuse("/connect", session=s, host=HOST, port=70000))
        self.assertIn("no such connection", self.refuse("/send", session=s, id="c42", data_b64=""))
        self.assertIn("base64", self.refuse("/send", session=s, id="c1", data_b64="***"))
        self.assertIn("scale", self.refuse("/open", scale=0))
        self.assertIn("LookupError", self.refuse("/route", session=s, host=HOST, pj="pj9"))
        status, answer = self.bridge.dispatch("/teleport", {"session": s})
        self.assertEqual(status, 404, answer)

    def test_poll_waits_at_most_a_second(self):
        s = self.open()
        started = time.monotonic()
        answer = self.call("/poll", session=s, wait_ms=60000)
        self.assertLess(time.monotonic() - started, 1.6)
        self.assertEqual(answer["events"], [])

    def test_close_session(self):
        stub = StubTcp(k01_like)
        self.addCleanup(stub.close)
        self.add(pjlink=None, k01=stub.port, udp=None)
        s = self.open()
        self.call("/route", session=s, host=HOST)
        self.call("/connect", session=s, host=HOST, port=4660)
        self.events(s, lambda ev: "connected" in self.kinds(ev))
        self.assertEqual(self.call("/close_session", session=s), {"ok": True})
        deadline = time.monotonic() + 2
        while (not stub.received or stub.received[-1] != b"<eof>") and time.monotonic() < deadline:
            time.sleep(0.01)
        self.assertEqual(stub.received[-1:], [b"<eof>"])
        self.assertIn("no such bridge session", self.refuse("/poll", session=s))
        self.assertEqual(self.bridge.sessions(), [])


class NonLoopbackTest(BridgeCase):
    def test_route_to_a_lan_bound_projector_refused(self):
        self.add("pj1", bind="192.0.2.7", pjlink=4352, k01=4660, udp=4352)
        self.add("pj2", bind="0.0.0.0", pjlink=4352, k01=4660, udp=4352)
        s = self.open()
        self.assertIn("127.0.0.1", self.refuse("/route", session=s, host=HOST, pj="pj1"))
        self.assertIn("127.0.0.1", self.refuse("/route", session=s, host=HOST, pj="pj2"))
        # Nothing was routed: the host stays silent, no socket opens.
        with mock.patch.object(bridge, "_loopback", wraps=bridge._loopback) as guard:
            self.call("/connect", session=s, host=HOST, port=4352)
            self.call("/udp_send", session=s, host=HOST, port=4352, data_b64=b64(b"%2SRCH\r"))
            self.call("/udp_send", session=s, host="255.255.255.255", port=9, data_b64=b64(b"\xff" * 6))
        guard.assert_not_called()

    def test_the_guard(self):
        self.assertEqual(bridge._loopback(("127.0.0.1", 4352)), ("127.0.0.1", 4352))
        for address in (("10.0.2.160", 4352), ("192.0.2.7", 80), ("0.0.0.0", 1), ("198.51.100.7", 1), None):
            with self.assertRaises(bridge.BridgeError):
                bridge._loopback(address)

    def test_every_socket_goes_to_loopback(self):
        stub = StubTcp(pjlink_like)
        udp = StubUdp()
        self.addCleanup(stub.close)
        self.addCleanup(udp.close)
        self.add(pjlink=stub.port, k01=None, udp=udp.port, wol=[udp.port])
        s = self.open()
        self.call("/route", session=s, host=HOST)
        with mock.patch.object(bridge, "_loopback", wraps=bridge._loopback) as guard:
            self.call("/connect", session=s, host=HOST, port=4352)
            self.call("/udp_listen", session=s, port=4352)
            self.call("/udp_send", session=s, host=HOST, port=4352, data_b64=b64(b"%2SRCH\r"))
            self.call("/udp_send", session=s, host="255.255.255.255", port=9, data_b64=b64(b"\xff" * 6))
            self.events(s, lambda ev: "datagram" in self.kinds(ev))
        self.assertGreaterEqual(guard.call_count, 4)
        for call in guard.call_args_list:
            self.assertEqual(call.args[0][0], "127.0.0.1")


class UdpTest(BridgeCase):
    def test_search_reply_with_from_host(self):
        udp = StubUdp()
        self.addCleanup(udp.close)
        self.add(pjlink=None, k01=None, udp=udp.port)
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        answer = self.call("/udp_send", session=s, host=HOST, port=4352, data_b64=b64(b"%2SRCH\r"))
        self.assertEqual(answer["delivered"], 1)
        seen = self.events(s, lambda ev: "datagram" in self.kinds(ev))
        dgram = [e for e in seen if e["kind"] == "datagram"][0]
        self.assertEqual(unb64(dgram["data_b64"]), b"%2ACKN=00:00:5e:00:53:01\r")
        self.assertEqual(dgram["from_host"], HOST)  # never 127.0.0.1
        self.assertEqual(dgram["from_port"], 4352)  # the projector's UDP socket, as the driver sees it
        self.assertEqual(udp.received[0][0], b"%2SRCH\r")

    def test_search_from_a_listened_port(self):
        udp = StubUdp()
        self.addCleanup(udp.close)
        self.add(pjlink=None, k01=None, udp=udp.port)
        s = self.open()
        self.call("/route", session=s, host=HOST)
        self.call("/udp_listen", session=s, port=4352)
        self.call("/udp_send", session=s, host=HOST, port=4352, data_b64=b64(b"%2SRCH\r"), source_port=4352)
        seen = self.events(s, lambda ev: "datagram" in self.kinds(ev))
        dgram = [e for e in seen if e["kind"] == "datagram"][0]
        self.assertEqual(dgram["port"], 4352)
        self.assertEqual(dgram["from_host"], HOST)

    def test_listen_points_notifications_and_translates(self):
        udp = StubUdp()
        self.addCleanup(udp.close)
        self.add(pjlink=None, k01=None, udp=udp.port)
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        self.call("/udp_listen", session=s, port=4352)
        self.assertEqual(len(self.pointed), 1)
        pj, target = self.pointed[0]
        self.assertEqual(pj, "pj1")
        self.assertEqual(target[0], "127.0.0.1")
        # A notification from the projector's UDP socket, and one from an ephemeral socket.
        udp.send_to(target, b"%2LKUP=00:00:5e:00:53:01\r")
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as other:
            other.bind(("127.0.0.1", 0))
            other.sendto(b"%2POWR=1\r", target)
            other_port = other.getsockname()[1]
            seen = self.events(s, lambda ev: self.kinds(ev).count("datagram") >= 2)
        got = [(unb64(e["data_b64"]), e["port"], e["from_host"], e["from_port"]) for e in seen]
        self.assertEqual(
            got,
            [
                (b"%2LKUP=00:00:5e:00:53:01\r", 4352, HOST, 4352),
                (b"%2POWR=1\r", 4352, HOST, other_port),
            ],
        )
        # One listener per port.
        self.assertIn("one listener per port", self.refuse("/udp_listen", session=s, port=4352))
        # Unlisten points the notifications back.
        self.call("/udp_unlisten", session=s, port=4352)
        self.assertEqual(self.pointed[-1], ("pj1", None))
        self.call("/udp_listen", session=s, port=4352)
        self.assertEqual(self.pointed[-1][0], "pj1")
        self.call("/close_session", session=s)
        self.assertEqual(self.pointed[-1], ("pj1", None))

    def test_broadcast_routing(self):
        one, two, three = StubUdp(), StubUdp(), StubUdp()
        for u in (one, two, three):
            self.addCleanup(u.close)
        self.add("pj1", pjlink=None, k01=None, udp=one.port, wol=[one.port])
        self.add("pj2", pjlink=None, k01=None, udp=two.port, wol=[two.port])
        self.add("pj3", pjlink=None, k01=None, udp=three.port, wol=[three.port])
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        self.call("/route", session=s, host=MOVED, pj="pj2")
        self.call("/route", session=s, host="198.51.100.160", pj="pj3")
        magic = b"\xff" * 6 + bytes.fromhex("00005e005301") * 16
        a = self.call("/udp_send", session=s, host="255.255.255.255", port=9, data_b64=b64(magic), broadcast=True)
        self.assertEqual(a["delivered"], 3)
        b = self.call("/udp_send", session=s, host="10.0.2.255", port=8096, data_b64=b64(magic), broadcast=True)
        self.assertEqual(b["delivered"], 2)  # pj3 is on another /24
        c = self.call("/udp_send", session=s, host="10.0.2.255", port=4352, data_b64=b64(b"%2SRCH\r"))
        self.assertEqual(c["delivered"], 2)
        d = self.call("/udp_send", session=s, host="10.0.2.255", port=5555, data_b64=b64(b"x"))
        self.assertEqual(d["delivered"], 0)  # no projector port there
        seen = self.events(s, lambda ev: self.kinds(ev).count("datagram") >= 2)
        self.assertEqual(sorted(e["from_host"] for e in seen if e["kind"] == "datagram"), [HOST, MOVED])
        deadline = time.monotonic() + 2
        while (len(one.received) < 3 or len(two.received) < 3 or not three.received) and time.monotonic() < deadline:
            time.sleep(0.01)
        self.assertEqual([d for d, _ in one.received], [magic, magic, b"%2SRCH\r"])
        self.assertEqual([d for d, _ in two.received], [magic, magic, b"%2SRCH\r"])
        self.assertEqual([d for d, _ in three.received], [magic])

    def test_unrouted_datagram_goes_nowhere(self):
        s = self.open()
        answer = self.call("/udp_send", session=s, host="10.0.2.170", port=4352, data_b64=b64(b"%2SRCH\r"))
        self.assertEqual(answer, {"ok": True, "delivered": 0})

    def test_move_host(self):
        udp = StubUdp()
        stub = StubTcp(pjlink_like)
        self.addCleanup(udp.close)
        self.addCleanup(stub.close)
        self.add(pjlink=stub.port, k01=None, udp=udp.port)
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        self.call("/udp_listen", session=s, port=4352)
        self.assertEqual(self.bridge.move_host("pj1", MOVED), 1)
        # The old address is silent now; the new one answers, and its datagrams name it.
        self.call("/connect", session=s, host=HOST, port=4352)
        self.assertEqual(self.call("/poll", session=s, wait_ms=200)["events"], [])
        conn = self.call("/connect", session=s, host=MOVED, port=4352)["id"]
        seen = self.events(s, lambda ev: "connected" in self.kinds(ev))
        self.assertEqual(seen[0]["id"], conn)
        target = self.pointed[-1][1]
        udp.send_to(target, b"%2INPT=31\r")
        seen = self.events(s, lambda ev: "datagram" in self.kinds(ev))
        self.assertEqual([e["from_host"] for e in seen if e["kind"] == "datagram"], [MOVED])


class AddressTest(BridgeCase):
    """2026-12-03 (address-follow §12.7): search replies at the driver's 4352 listener, notifications that follow a
    projector, a projector at two hosts, projectors that a network filters, forged datagrams."""

    SECOND = "10.0.2.162"

    def stub(self, pj="pj1", answer=None):
        udp = StubUdp(answer=answer)
        self.addCleanup(udp.close)
        self.add(pj, pjlink=None, k01=None, udp=udp.port)
        return udp

    def listener_port(self, pj="pj1"):
        return [target for name, target in self.pointed if name == pj][-1][1]

    def sources(self, udp, n):
        deadline = time.monotonic() + 2
        while len(udp.received) < n and time.monotonic() < deadline:
            time.sleep(0.005)
        self.assertGreaterEqual(len(udp.received), n)
        return [source for _data, source in udp.received[:n]]

    def search(self, s, host, **extra):
        return self.call("/udp_send", session=s, host=host, port=4352, data_b64=b64(b"%2SRCH\r"), **extra)

    # the reply ------------------------------------------------------------------------------------------------

    def test_a_search_reply_goes_to_the_4352_listener_of_the_host_the_search_went_to(self):
        udp = self.stub()
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        self.call("/udp_listen", session=s, port=4352)
        self.search(s, HOST)
        (source,) = self.sources(udp, 1)
        self.assertEqual(self.bridge.search_reply_port(source), self.listener_port())
        # What the firmware does: an answer to port 4352 of the sender, which is this port, reaches the driver
        # as a datagram to its 4352 from the host, whichever socket the search left from.
        udp.send_to(("127.0.0.1", self.bridge.search_reply_port(source)), b"%2ACKN=00:00:5E:00:53:01")
        seen = self.events(s, lambda ev: "datagram" in self.kinds(ev))
        dgram = [e for e in seen if e["kind"] == "datagram"][0]
        self.assertEqual((dgram["port"], dgram["from_host"], dgram["from_port"]), (4352, HOST, 4352))

    def test_a_projector_at_two_hosts_answers_each_search_at_its_own_address(self):
        udp = self.stub()
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        self.call("/route", session=s, host=MOVED, pj="pj1")  # dual-homed: two hosts, one projector
        self.call("/udp_listen", session=s, port=4352)
        self.assertEqual(self.search(s, "10.0.2.255", broadcast=True)["delivered"], 2)
        sources = self.sources(udp, 2)
        ports = {self.bridge.search_reply_port(source) for source in sources}
        self.assertEqual(len(ports), 2, "one listener a host")
        for source in sources:
            udp.send_to(("127.0.0.1", self.bridge.search_reply_port(source)), b"%2ACKN=00:00:5E:00:53:01")
        seen = self.events(s, lambda ev: self.kinds(ev).count("datagram") >= 2)
        self.assertEqual(sorted(e["from_host"] for e in seen if e["kind"] == "datagram"), [HOST, MOVED])
        self.assertEqual({e["port"] for e in seen if e["kind"] == "datagram"}, {4352})

    def test_the_reply_is_lost_when_the_session_listens_on_nothing_and_unknown_sockets_are_none(self):
        udp = self.stub()
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        self.search(s, HOST)
        (source,) = self.sources(udp, 1)
        self.assertEqual(self.bridge.search_reply_port(source), 0, "no listener to carry it")
        self.call("/udp_listen", session=s, port=4352)
        self.assertGreater(self.bridge.search_reply_port(source), 0)
        self.call("/udp_unlisten", session=s, port=4352)
        self.assertEqual(self.bridge.search_reply_port(source), 0)
        self.assertIsNone(self.bridge.search_reply_port(("127.0.0.1", 9)), "no socket of the bridge's")
        self.assertIsNone(self.bridge.search_reply_port(("10.0.2.10", source[1])), "not a loopback source")
        self.assertIsNone(self.bridge.search_reply_port(None))
        self.call("/close_session", session=s)
        self.assertIsNone(self.bridge.search_reply_port(source), "its socket is closed")

    def test_two_sessions_each_hear_their_own_searches_answers(self):
        udp = self.stub()
        one, two = self.open(), self.open()
        for session in (one, two):
            self.call("/route", session=session, host=HOST, pj="pj1")
            self.call("/udp_listen", session=session, port=4352)
        self.search(one, HOST)
        (source,) = self.sources(udp, 1)
        udp.send_to(("127.0.0.1", self.bridge.search_reply_port(source)), b"%2ACKN=00:00:5E:00:53:01")
        self.events(one, lambda ev: "datagram" in self.kinds(ev))
        self.assertEqual(self.call("/poll", session=two, wait_ms=100)["events"], [])

    # the filter -----------------------------------------------------------------------------------------------

    def test_a_filtered_network_drops_a_broadcast_search_and_nothing_else(self):
        udp = self.stub()
        self.projectors["pj1"]["srch_filtered"] = True
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        self.assertEqual(self.search(s, "255.255.255.255", broadcast=True)["delivered"], 0)
        self.assertEqual(self.search(s, "10.0.2.255")["delivered"], 0, "a directed broadcast alike")
        magic = b"\xff" * 6 + bytes.fromhex("00005e005301") * 16
        self.assertEqual(
            self.call("/udp_send", session=s, host="255.255.255.255", port=9, data_b64=b64(magic), broadcast=True)[
                "delivered"
            ],
            0,
            "no wake port is mapped on this stub",
        )
        self.assertEqual(self.search(s, HOST)["delivered"], 1, "a unicast search gets through")
        self.assertEqual(
            self.call("/udp_send", session=s, host="255.255.255.255", port=4352, data_b64=b64(b"%2POWR=1\r"))[
                "delivered"
            ],
            1,
            "only a search is filtered",
        )
        self.sources(udp, 2)
        self.assertEqual([data for data, _ in udp.received], [b"%2SRCH\r", b"%2POWR=1\r"])
        self.projectors["pj1"]["srch_filtered"] = False
        self.assertEqual(self.search(s, "255.255.255.255", broadcast=True)["delivered"], 1)

    # notifications follow the projector -----------------------------------------------------------------------

    def test_notifications_come_from_the_first_host_and_move_with_it(self):
        self.stub()
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        self.call("/route", session=s, host=MOVED, pj="pj1")
        self.call("/udp_listen", session=s, port=4352)
        first = self.listener_port()
        self.call("/route", session=s, host=HOST, kind="silent")  # the first host goes: its listener closes
        self.assertNotEqual(self.listener_port(), first, "pointed at the host that is left")
        self.assertEqual(self.pointed[-1][0], "pj1")
        self.call("/route", session=s, host=MOVED, kind="silent")
        self.assertEqual(self.pointed[-1], ("pj1", None), "no listener left: back at the run's own target")

    def test_the_address_event_leaves_the_notifications_at_the_new_host_only(self):
        udp = self.stub()
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        self.call("/udp_listen", session=s, port=4352)
        self.bridge.move_host("pj1", MOVED)
        self.assertEqual(self.pointed[-1][0], "pj1")
        self.assertIsNotNone(self.pointed[-1][1])
        udp.send_to(self.pointed[-1][1], b"%2LKUP=00:00:5E:00:53:01\r")
        seen = self.events(s, lambda ev: "datagram" in self.kinds(ev))
        self.assertEqual([e["from_host"] for e in seen if e["kind"] == "datagram"], [MOVED])
        self.assertEqual(self.bridge.move_host("pj1", MOVED), 0, "already there")
        self.assertEqual(self.bridge.move_host("pj9", HOST), 0, "no such projector routed")
        self.refuse_move()

    def refuse_move(self):
        with self.assertRaises(bridge.BridgeError):
            self.bridge.move_host("pj1", "a name")

    def routes(self, session_id):
        """The session's routes as {host: (kind, pj)}."""
        session = self.bridge._session(session_id)
        return {h: (r["kind"], r["pj"]) for h, r in session.routes.items()}

    def test_move_host_checks_the_label_as_route_does(self):
        self.stub()
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        # The same label check as route(): no broadcast, loopback, unspecified or multicast label, and no names
        other_loopback = ".".join(["127", "9", "9", "9"])  # built: the secrets check allows only 127.0.0.1 as a literal
        for label, word in (("10.0.2.255", "broadcast"), ("255.255.255.255", "broadcast"),
                            ("127.0.0.1", "loopback"), (other_loopback, "loopback"), ("0.0.0.0", "unspecified"),
                            ("224.0.0.9", "multicast")):  # fmt: skip
            with self.subTest(label=label):
                with self.assertRaisesRegex(bridge.BridgeError, word):
                    self.bridge.move_host("pj1", label)
                self.assertIn(word, self.refuse("/route", session=s, host=label, pj="pj1"))
                self.assertIn(word, self.refuse("/inject", data_b64=b64(b"x"), from_host=label))
        for label in ("a name", 5, True, None, ["10.0.2.161"]):
            with self.subTest(label=label), self.assertRaises(bridge.BridgeError):
                self.bridge.move_host("pj1", label)
        self.assertEqual(self.routes(s), {HOST: ("fake", "pj1")}, "nothing moved")

    def test_move_host_leaves_the_other_address_of_a_dual_homed_projector_alone(self):
        # The model's `hosts` keeps the other label and so does the Lua fake: only the address the projector
        # leaves is replaced, not every route it has.
        self.stub()
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        self.call("/route", session=s, host=self.SECOND, pj="pj1")
        self.call("/udp_listen", session=s, port=4352)
        self.assertEqual(self.bridge.move_host("pj1", MOVED, keep=(self.SECOND,)), 1)
        self.assertEqual(self.routes(s), {MOVED: ("fake", "pj1"), self.SECOND: ("fake", "pj1")})
        self.assertEqual(self.search(s, "10.0.2.255", broadcast=True)["delivered"], 2, "still two addresses")
        # without a keep list every route of the projector moves (a projector with one address)
        self.assertEqual(self.bridge.move_host("pj1", HOST), 2)
        self.assertEqual(self.routes(s), {HOST: ("fake", "pj1")})

    def test_a_move_onto_an_address_another_projector_holds_is_refused_and_changes_nothing(self):
        self.stub("pj1")
        self.stub("pj2")
        s, t = self.open(), self.open()
        for session in (s, t):
            self.call("/route", session=session, host=HOST, pj="pj1")
            self.call("/route", session=session, host=self.SECOND, pj="pj2")
        self.call("/route", session=t, host=MOVED, pj="pj2")  # t holds pj2 at two addresses
        with self.assertRaisesRegex(bridge.BridgeError, "already routed to projector pj2"):
            self.bridge.move_host("pj1", self.SECOND)
        with self.assertRaisesRegex(bridge.BridgeError, "already routed"):
            self.bridge.move_host("pj1", self.SECOND, dry_run=True)
        self.assertEqual(self.routes(s), {HOST: ("fake", "pj1"), self.SECOND: ("fake", "pj2")})
        self.assertEqual(self.routes(t), {HOST: ("fake", "pj1"), self.SECOND: ("fake", "pj2"), MOVED: ("fake", "pj2")})
        # a session that has no route of the projector to move is no collision; a silent route there is replaced
        self.call("/route", session=t, host="10.0.2.170", kind="silent")
        self.assertEqual(self.bridge.move_host("pj1", "10.0.2.170"), 2)
        self.assertEqual(self.routes(s)["10.0.2.170"], ("fake", "pj1"))
        self.assertEqual(self.routes(t)["10.0.2.170"], ("fake", "pj1"))

    def test_a_dry_run_moves_nothing_and_counts_what_would(self):
        self.stub()
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        self.assertEqual(self.bridge.move_host("pj1", MOVED, dry_run=True), 1)
        self.assertEqual(self.routes(s), {HOST: ("fake", "pj1")})
        self.assertEqual(self.bridge.move_host("pj1", HOST, dry_run=True), 0, "already there")
        self.assertEqual(self.bridge.move_host("pj9", MOVED, dry_run=True), 0, "no such projector routed")

    def test_two_projectors_in_one_session_have_their_own_listeners_and_notifications(self):
        one, two = self.stub("pj1"), self.stub("pj2")
        s = self.open()
        self.call("/route", session=s, host=HOST, pj="pj1")
        self.call("/route", session=s, host=self.SECOND, pj="pj2")
        self.call("/udp_listen", session=s, port=4352)
        self.assertNotEqual(self.listener_port("pj1"), self.listener_port("pj2"))
        one.send_to(("127.0.0.1", self.listener_port("pj1")), b"%2LKUP=00:00:5E:00:53:01\r")
        two.send_to(("127.0.0.1", self.listener_port("pj2")), b"%2LKUP=00:00:5E:00:53:02\r")
        seen = self.events(s, lambda ev: self.kinds(ev).count("datagram") >= 2)
        got = {e["from_host"]: unb64(e["data_b64"]) for e in seen if e["kind"] == "datagram"}
        self.assertEqual(got, {HOST: b"%2LKUP=00:00:5E:00:53:01\r", self.SECOND: b"%2LKUP=00:00:5E:00:53:02\r"})
        self.assertEqual(self.search(s, "255.255.255.255", broadcast=True)["delivered"], 2)
        self.sources(one, 1)
        self.sources(two, 1)

    # forged datagrams -----------------------------------------------------------------------------------------

    def test_a_forged_datagram_is_heard_from_a_host_nobody_routed(self):
        s, t = self.open(), self.open()
        self.call("/udp_listen", session=s, port=4352)
        answer = self.call("/inject", data_b64=b64(b"%2LKUP=00:00:5E:00:53:01\r"), from_host=self.SECOND)
        self.assertEqual(answer, {"ok": True, "delivered": 1}, "only the session that listens")
        seen = self.events(s, lambda ev: "datagram" in self.kinds(ev))
        got = [(unb64(e["data_b64"]), e["port"], e["from_host"], e["from_port"]) for e in seen]
        self.assertEqual(got, [(b"%2LKUP=00:00:5E:00:53:01\r", 4352, self.SECOND, 4352)])
        self.assertEqual(self.call("/poll", session=t, wait_ms=100)["events"], [])

    def test_a_forged_datagram_may_name_its_ports_and_its_session(self):
        s, t = self.open(), self.open()
        for session in (s, t):
            self.call("/udp_listen", session=session, port=4352)
            self.call("/udp_listen", session=session, port=5000)
        answer = self.call("/inject", data_b64=b64(b"x"), from_host=HOST, port=5000, from_port=1234, session=t)
        self.assertEqual(answer["delivered"], 1)
        seen = self.events(t, lambda ev: "datagram" in self.kinds(ev))
        self.assertEqual([(e["port"], e["from_port"]) for e in seen], [(5000, 1234)])
        self.assertEqual(self.call("/poll", session=s, wait_ms=100)["events"], [])
        self.assertEqual(self.bridge.inject(HOST, b"y", port=4352), 2, "every session that listens")

    def test_a_forged_datagram_nobody_listens_for_reaches_no_one(self):
        self.open()
        self.assertEqual(self.call("/inject", data_b64=b64(b"x"), from_host=HOST)["delivered"], 0)

    def test_forgery_refusals(self):
        s = self.open()
        self.call("/udp_listen", session=s, port=4352)
        self.assertIn("IPv4", self.refuse("/inject", data_b64=b64(b"x"), from_host="a name"))
        self.assertIn("IPv4", self.refuse("/inject", data_b64=b64(b"x")))
        self.assertIn("base64", self.refuse("/inject", data_b64="not base64!", from_host=HOST))
        self.assertIn("port", self.refuse("/inject", data_b64=b64(b"x"), from_host=HOST, port=0))
        self.assertIn("from_port", self.refuse("/inject", data_b64=b64(b"x"), from_host=HOST, from_port=70000))
        self.assertIn(
            "no such bridge session", self.refuse("/inject", data_b64=b64(b"x"), from_host=HOST, session="s99")
        )
        self.assertIn("at most", self.refuse("/inject", data_b64=b64(b"x" * 70000), from_host=HOST))
        self.assertEqual(self.call("/poll", session=s, wait_ms=100)["events"], [])


class ClockTest(BridgeCase):
    def setUp(self):
        self.clock = FakeClock()
        self.projectors = {}
        self.pointed = []
        self.bridge = bridge.Bridge(self.lookup, scale=20, notify=self.notify, clock=self.clock).start()
        self.addCleanup(self.bridge.stop)

    def test_scaled_now_ms(self):
        s = self.open()
        self.assertEqual(self.call("/poll", session=s)["now_ms"], 0)
        self.clock.advance(1.5)
        self.assertEqual(self.call("/poll", session=s)["now_ms"], 30000)  # 1.5 s at scale 20
        t = self.open(scale=2)
        self.clock.advance(0.25)
        self.assertEqual(self.call("/poll", session=t)["now_ms"], 500)
        self.assertEqual(self.call("/poll", session=s)["now_ms"], 35000)

    def test_event_times_are_scaled(self):
        udp = StubUdp()
        self.addCleanup(udp.close)
        self.add(pjlink=None, k01=None, udp=udp.port)
        s = self.open(scale=10)
        self.call("/route", session=s, host=HOST)
        self.clock.advance(0.7)
        self.call("/udp_send", session=s, host=HOST, port=4352, data_b64=b64(b"%2SRCH\r"))
        seen = self.events(s, lambda ev: "datagram" in self.kinds(ev))
        self.assertEqual([e["at_ms"] for e in seen], [7000])

    def test_timeout_after_120_fake_seconds(self):
        s = self.open(scale=10)
        conn = self.call("/connect", session=s, host="10.0.2.170", port=4352)["id"]
        self.clock.advance(11.9)  # 119 fake seconds
        self.bridge._wake()
        self.assertEqual(self.call("/poll", session=s, wait_ms=200)["events"], [])
        self.clock.advance(0.1)
        self.bridge._wake()
        seen = self.events(s, lambda ev: len(ev) >= 1)
        self.assertEqual(seen, [{"at_ms": 120000, "kind": "timeout", "id": conn}])


@unittest.skipIf(fake_server is None, "tools/fakepj/server.py cannot be imported yet: %s" % SERVER_ERROR)
class AgainstTheFakeTest(unittest.TestCase):
    """The bridge in front of the fake projector's real servers (§7.4)."""

    def start(self, **kwargs):
        pj = fake_server.start(**kwargs)
        self.addCleanup(pj.stop)
        return pj

    def make_bridge(self, pj, scale=1.0):
        pointed = []

        def notify(pj_id, target):
            pointed.append(target)
            pj.set_notify(target)

        b = bridge.Bridge(lambda pj_id: pj.info(), scale=scale, notify=notify).start()
        self.addCleanup(b.stop)
        return b, pointed

    def poll_until(self, b, s, until, timeout=3.0):
        seen = []
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            status, answer = b.dispatch("/poll", {"session": s, "wait_ms": 100})
            self.assertEqual(status, 200, answer)
            seen += answer["events"]
            if until(seen):
                return seen
        self.fail("events never reached the condition: %r" % (seen,))

    def test_pjlink_exchange(self):
        pj = self.start(profile="ltv3500pro", start="on", time_scale=20)
        b, _ = self.make_bridge(pj)
        s = b.open()["session"]
        b.route(s, HOST)
        conn = b.connect(s, HOST, 4352)["id"]
        self.poll_until(b, s, lambda ev: any(e["kind"] == "data" for e in ev))
        b.send(s, conn, b64(b"%1POWR ?\r"))
        seen = self.poll_until(b, s, lambda ev: any(e["kind"] in ("closed", "reset") for e in ev))
        self.assertEqual(b"".join(unb64(e["data_b64"]) for e in seen if e["kind"] == "data"), b"%1POWR=1\r")
        self.assertEqual(seen[-1]["kind"], "closed")
        self.assertEqual(pj.count(kind="rx", cmd="POWR ?"), 1)

    def test_k01_ack(self):
        pj = self.start(profile="ltv3500pro", start="on", time_scale=20)
        b, _ = self.make_bridge(pj)
        s = b.open()["session"]
        b.route(s, HOST)
        conn = b.connect(s, HOST, 4660)["id"]
        self.poll_until(b, s, lambda ev: any(e["kind"] == "connected" for e in ev))
        b.send(s, conn, b64(b"k01sU008\r"))
        seen = self.poll_until(b, s, lambda ev: any(e["kind"] == "data" for e in ev))
        self.assertEqual(b"".join(unb64(e["data_b64"]) for e in seen if e["kind"] == "data"), b"k01y\r")
        b.close(s, conn)

    def test_standby_is_silent(self):
        pj = self.start(profile="ltv3500pro", start="standby", time_scale=20)
        if not getattr(pj, "silent_supported", True):
            self.skipTest("silent is not supported on this kernel")
        b, _ = self.make_bridge(pj)
        s = b.open()["session"]
        b.route(s, HOST)
        b.connect(s, HOST, 4352)
        _, answer = b.dispatch("/poll", {"session": s, "wait_ms": 500})
        self.assertEqual(answer["events"], [])

    def test_pjlink_off_is_refused(self):
        pj = self.start(profile="ltv3500pro", start="on", time_scale=20, set={"settings.pjlink": False})
        b, _ = self.make_bridge(pj)
        s = b.open()["session"]
        b.route(s, HOST)
        conn = b.connect(s, HOST, 4352)["id"]
        seen = self.poll_until(b, s, lambda ev: len(ev) >= 1)
        self.assertEqual([(e["kind"], e["id"]) for e in seen], [("refused", conn)])

    def test_wake_notifications_and_search(self):
        # The search reply goes where udp.srch_reply_to says: with the firmware's 4352 that is port 4352 of the
        # sender's address, which on loopback is no socket the bridge can stand for; `source` brings it back to
        # the socket the search left from.
        pj = self.start(
            profile="ltv3500pro", start="standby", time_scale=20, set={"switches.udp.srch_reply_to": "source"}
        )
        b, pointed = self.make_bridge(pj)
        s = b.open()["session"]
        b.route(s, HOST)
        b.udp_listen(s, 4352)  # the driver's notification port: the projector's notifications now point here
        self.assertEqual(pj.get("settings.notify_ip"), "127.0.0.1")
        magic = b"\xff" * 6 + bytes.fromhex("00005e005301") * 16
        self.assertEqual(b.udp_send(s, "255.255.255.255", 9, b64(magic), broadcast=True)["delivered"], 1)
        pj.wait("power", "on", timeout_s=10)
        # Every notification the fake sent (which ones is the model's business, PU5) reaches the session, in order,
        # from the projector's address to the driver's port.
        sent = [
            wire.unescape(e["bytes"])
            for e in pj.entries(kind="datagram_out", server="udp")
            if (e.get("note") or "").startswith("notify")
        ]
        self.assertTrue(sent)
        self.assertEqual(sent[0], b"%2POWR=1\r")  # a wake from standby sends both (UNIT, C12)
        self.assertTrue(sent[1].upper().startswith(b"%2LKUP=00:00:5E:00:53:01"))
        seen = self.poll_until(b, s, lambda ev: sum(e["kind"] == "datagram" for e in ev) >= len(sent))
        notes = [e for e in seen if e["kind"] == "datagram"]
        self.assertEqual([unb64(e["data_b64"]) for e in notes], sent)
        self.assertTrue(all(e["from_host"] == HOST and e["port"] == 4352 for e in notes))
        b.udp_send(s, HOST, 4352, b64(b"%2SRCH\r"))
        seen = self.poll_until(b, s, lambda ev: any(e["kind"] == "datagram" for e in ev))
        dgram = [e for e in seen if e["kind"] == "datagram"][0]
        self.assertTrue(unb64(dgram["data_b64"]).upper().startswith(b"%2ACKN=00:00:5E:00:53:01"))
        self.assertEqual((dgram["from_host"], dgram["from_port"]), (HOST, 4352))
        b.close_session(s)
        self.assertEqual(pj.get("settings.notify_ip"), "")  # pointed back at the run's own target (none)


if __name__ == "__main__":
    unittest.main()

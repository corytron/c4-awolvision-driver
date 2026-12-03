"""Unit tests for tools/fakepj/net.py and the port modes of tools/fakepj/server.py (docs/fake-projector-design.md §1.2,
§2.1 PJ8, §7.1, §9.3): each mode as a real client sees it, every transition between modes, the RST to connections
waiting when `silent` ends, the start-up self-test and its fallback, and what the server does with the connections
it holds when the model's port modes change. A few tests run the server on a stub model of this file, so the server
layer is tested on its own as well as with tools/fakepj/model.py.

Everything binds 127.0.0.1 on ports the system picks; nothing else is contacted.

Run: python3 -m unittest discover -s tools/tests -p test_fakepj_net.py -v
"""

import os
import select
import socket
import sys
import threading
import time
import unittest
from typing import NamedTuple
from unittest import mock

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)

from fakepj import net, pjlink, server, wire, wol  # noqa: E402

HOST = "127.0.0.1"
SILENT = net.silent_supported()
NEEDS_SILENT = unittest.skipUnless(SILENT, "a full accept queue does not make this kernel drop SYNs")


def connect(port, timeout=0.5):
    """'ok' with the socket, 'refused' or 'silent'."""
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.bind((HOST, 0))
    sock.settimeout(timeout)
    try:
        sock.connect((HOST, port))
    except ConnectionRefusedError:
        sock.close()
        return "refused", None
    except TimeoutError:
        sock.close()
        return "silent", None
    sock.settimeout(None)
    return "ok", sock


def wait_for(predicate, timeout=2.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return True
        time.sleep(0.005)
    return predicate()


def outcome(sock, timeout=0.3):
    """What the client reads within `timeout`: ('data', bytes), ('fin', b''), ('rst', b'') or ('none', None)."""
    readable, _, _ = select.select([sock], [], [], timeout)
    if not readable:
        return "none", None
    try:
        data = sock.recv(4096)
    except ConnectionResetError:
        return "rst", b""
    return ("data", data) if data else ("fin", b"")


class TcpPortTest(unittest.TestCase):
    def setUp(self):
        self.port = net.TcpPort(HOST, 0)
        self.socks = []

    def tearDown(self):
        for sock in self.socks:
            sock.close()
        self.port.close()

    def client(self, timeout=0.5):
        result, sock = connect(self.port.port, timeout)
        if sock is not None:
            self.socks.append(sock)
        return result, sock

    def sees(self, timeout=0.5):
        result, sock = self.client(timeout)
        if result == "ok" and self.port.mode == "serve":
            got = self.port.accept()
            self.assertIsNotNone(got)
            got[0].close()
        return result

    def test_binds_loopback_only(self):
        self.assertEqual(self.port.listener.getsockname()[0], HOST)
        self.port.set_mode("refused")
        self.assertEqual(self.port.holder.getsockname()[0], HOST)

    def test_serve_accepts(self):
        result, sock = self.client()
        self.assertEqual(result, "ok")
        self.assertTrue(self.port.wait(0.5))
        got = self.port.accept()
        self.assertIsNotNone(got)
        conn, peer = got
        self.assertEqual(peer, sock.getsockname())
        conn.sendall(b"PJLINK 0 \r")
        self.assertEqual(outcome(sock), ("data", b"PJLINK 0 \r"))
        conn.close()

    def test_backlog_completes_the_connect_and_sends_nothing(self):
        self.port.set_mode("backlog")
        result, sock = self.client()
        self.assertEqual(result, "ok")
        self.assertEqual(outcome(sock, 0.2), ("none", None))
        self.assertIsNone(self.port.accept())

    def test_refused(self):
        self.assertEqual(self.port.set_mode("refused")["mode"], "refused")
        self.assertEqual(self.client()[0], "refused")

    @NEEDS_SILENT
    def test_silent_connects_time_out(self):
        self.assertEqual(self.port.set_mode("silent")["mode"], "silent")
        self.assertEqual(self.client(0.3)[0], "silent")
        self.assertIsNone(self.port.accept())

    def test_every_transition(self):
        modes = ["serve", "backlog", "refused"] + (["silent"] if SILENT else [])
        expect = {"serve": "ok", "backlog": "ok", "refused": "refused", "silent": "silent"}
        for old in modes:
            for new in modes:
                if old == new:
                    continue
                with self.subTest(old=old, new=new):
                    self.assertEqual(self.port.set_mode(old)["mode"], old)
                    self.assertEqual(self.sees(0.3), expect[old])
                    result = self.port.set_mode(new)
                    self.assertEqual(result["mode"], new)
                    self.assertIsNone(result["error"])
                    self.assertEqual(self.sees(0.3), expect[new])
                    # Leave the queue empty for the next pair: a backlog client was never accepted.
                    self.port.set_mode("refused")
                    self.port.set_mode("serve")

    def test_backlog_to_serve_serves_in_arrival_order(self):
        self.port.set_mode("backlog")
        clients = [self.client()[1] for _ in range(3)]
        self.port.set_mode("serve")
        for sock in clients:
            self.assertTrue(self.port.wait(0.5))
            conn, peer = self.port.accept()
            self.assertEqual(peer, sock.getsockname())
            conn.close()

    def test_serve_to_refused_resets_the_waiting(self):
        self.port.set_mode("backlog")
        _, sock = self.client()
        result = self.port.set_mode("refused")
        self.assertEqual(result["reset"], 1)
        self.assertEqual(outcome(sock)[0], "rst")

    @NEEDS_SILENT
    def test_leaving_silent_resets_the_waiting_when_asked(self):
        self.port.set_mode("backlog")
        waiting = [self.client()[1] for _ in range(2)]
        self.port.set_mode("silent")
        self.assertEqual(self.client(0.3)[0], "silent")
        result = self.port.set_mode("serve", reset_waiting=True)
        self.assertEqual(result["reset"], 2)
        for sock in waiting:
            self.assertEqual(outcome(sock)[0], "rst")
        self.assertEqual(self.sees(), "ok")

    @NEEDS_SILENT
    def test_leaving_silent_keeps_the_waiting_otherwise(self):
        self.port.set_mode("backlog")
        _, sock = self.client()
        self.port.set_mode("silent")
        result = self.port.set_mode("serve")
        self.assertEqual(result["reset"], 0)
        self.assertTrue(self.port.wait(0.5))
        conn, peer = self.port.accept()
        self.assertEqual(peer, sock.getsockname())
        conn.close()

    @NEEDS_SILENT
    def test_silent_filler_is_never_accepted(self):
        self.port.set_mode("silent")
        self.assertIsNotNone(self.port.filler)
        self.port.set_mode("serve")
        self.assertIsNone(self.port.filler)
        self.assertFalse(self.port.wait(0.1))
        self.assertIsNone(self.port.accept())

    @NEEDS_SILENT
    def test_silent_never_waits_for_its_filler(self):
        # The race behind a minute of fake silence after a wake: a client's SYN took the one place in the queue just
        # before the filler's, so the filler's SYN was dropped and set_mode waited for it (0.5 s real, 100 s of
        # fake time at scale 200) on the ticker, which applies every port mode. Forced here by hiding the waiting
        # client from the first look at the queue.
        self.port.set_mode("backlog")
        _, waiting = self.client()
        real = net.queue_length
        looks = []

        def first_look_empty(listener):
            looks.append(1)
            return (0, 0) if len(looks) == 1 else real(listener)

        with mock.patch.object(net, "queue_length", side_effect=first_look_empty):
            started = time.monotonic()
            self.assertEqual(self.port.set_mode("silent")["mode"], "silent")
            self.assertLess(time.monotonic() - started, 0.1)
        self.port.maintain()  # the queue is full with the client: the filler that lost its place goes
        self.assertIsNone(self.port.filler)
        self.assertEqual(self.client(0.3)[0], "silent")
        self.port.set_mode("serve", reset_waiting=True)
        self.assertEqual(outcome(waiting)[0], "rst")
        self.assertEqual(self.sees(), "ok")

    @NEEDS_SILENT
    def test_maintain_refills_an_emptied_queue(self):
        self.port.set_mode("backlog")
        _, waiting = self.client()
        self.port.set_mode("silent")
        self.assertIsNone(self.port.filler)  # the waiting client fills the queue
        conn, _ = self.port.listener.accept()  # the client leaves the queue (as if it had been served)
        conn.close()
        self.port.maintain()
        self.assertIsNotNone(self.port.filler)
        self.assertTrue(wait_for(lambda: (self.port.maintain(), self.port.filler_done)[1]))
        self.assertEqual(self.client(0.3)[0], "silent")

    def test_reset_queue(self):
        self.port.set_mode("backlog")
        _, sock = self.client()
        self.assertEqual(self.port.reset_queue(), 1)
        self.assertEqual(outcome(sock)[0], "rst")

    def test_move_keeps_the_mode(self):
        self.port.set_mode("refused")
        old = self.port.port
        new = self.port.move(0)
        self.assertNotEqual(new, old)
        self.assertEqual(self.port.mode, "refused")
        self.assertEqual(self.client()[0], "refused")
        self.port.set_mode("serve")
        self.assertEqual(self.sees(), "ok")

    def test_fallback_without_the_silent_technique(self):
        port = net.TcpPort(HOST, 0, silent=False)
        try:
            self.assertFalse(port.silent_ok)
            self.assertEqual(port.set_mode("silent")["mode"], "refused")
            self.assertEqual(connect(port.port)[0], "refused")
        finally:
            port.close()


class AddressTest(unittest.TestCase):
    """Nothing binds the wildcard address unless it must hear broadcasts in a live run."""

    def test_bind_address(self):
        for wildcard in ("", "0.0.0.0", None):
            for live in (False, True):
                with self.subTest(host=wildcard, live=live), self.assertRaises(ValueError):
                    net.bind_address(wildcard, live)
        self.assertEqual(net.bind_address(HOST), HOST)
        with self.assertRaises(ValueError):
            net.bind_address("192.0.2.7")
        self.assertEqual(net.bind_address("192.0.2.7", live=True), "192.0.2.7")
        with self.assertRaises(ValueError):
            net.TcpPort("0.0.0.0", 0)

    def test_a_fake_refuses_the_wildcard(self):
        for wildcard in ("", "0.0.0.0"):
            for live in (False, True):
                with self.subTest(bind=wildcard, live=live), self.assertRaises(ValueError):
                    server.ProjectorServer(bind=wildcard, live=live)
        with self.assertRaises(ValueError):
            server.ProjectorServer(bind="192.0.2.7")

    def test_only_the_live_broadcast_listeners_take_the_wildcard(self):
        for where in (pjlink.search_listen_address, wol.listen_address):
            with self.subTest(where=where.__name__):
                self.assertEqual(where(HOST, False), HOST)
                for wildcard in ("", "0.0.0.0"):
                    with self.assertRaises(ValueError):
                        where(wildcard, False)
                self.assertEqual(where("192.0.2.7", True), "0.0.0.0")  # live: it must hear a broadcast

    def test_clients_never_bind_the_wildcard(self):
        self.assertEqual(wire._default_bind(HOST), HOST)
        self.assertEqual(net.source_address(HOST), HOST)
        with server.start() as pj:
            for wildcard in ("", "0.0.0.0"):
                with self.subTest(bind_host=wildcard):
                    with self.assertRaises(ValueError):
                        wire.K01Conn(HOST, pj.ports["k01"], bind_host=wildcard)
                    with self.assertRaises(ValueError):
                        wire.udp_exchange(HOST, pj.ports["udp"], b"%2SRCH\r", timeout=0, bind_host=wildcard)
                    with self.assertRaises(ValueError):
                        wire.send_magic(HOST, pj.ports["wol"][0], "00:00:5e:00:53:01", bind_host=wildcard)
            self.assertEqual(pj.count(kind="accept"), 0)
            self.assertEqual(pj.count(kind="datagram_in"), 0)
            self.assertEqual(pj.count(kind="wol"), 0)


class HelpersTest(unittest.TestCase):
    def test_self_test_is_cached(self):
        first = net.silent_supported()
        started = time.monotonic()
        self.assertEqual(net.silent_supported(), first)
        self.assertLess(time.monotonic() - started, 0.05)

    def test_unread_and_rst_close(self):
        port = net.TcpPort(HOST, 0)
        try:
            _, client = connect(port.port)
            self.assertTrue(port.wait(0.5))
            conn, _ = port.accept()
            self.assertFalse(net.unread(conn))
            client.sendall(b"x")
            deadline = time.monotonic() + 1
            while not net.unread(conn) and time.monotonic() < deadline:
                time.sleep(0.005)
            self.assertTrue(net.unread(conn))
            net.rst_close(conn)
            self.assertEqual(outcome(client)[0], "rst")
            client.close()
        finally:
            port.close()


# --- the server's port modes, on a stub model -------------------------------------------------------------------


class _Greeting(NamedTuple):
    data: bytes
    seed: object
    auth_timeout_s: object


class _Line(NamedTuple):
    reply: object
    close: str
    delay_s: float
    order: str
    cmd: object
    verdict: str
    actions: list


class _Chunk(NamedTuple):
    reply: object
    row: object
    verdict: str
    delay_s: float
    order: str
    actions: list


class StubModel:
    """Just enough of model.Projector for the server: ports the test sets, a greeting, an echo per line and an ACK
    per 4660 chunk."""

    def __init__(self, clock):
        self.clock = clock
        self.modes = {"pjlink": "serve", "k01": "serve", "udp": "serve"}
        self.power = "on"
        self.actions = []
        self.history = []
        self.lines = []

    def sync(self):
        pass

    def next_due(self):
        return None

    def ports(self):
        return dict(self.modes)

    def pjlink_greeting(self, conn):
        return _Greeting(b"PJLINK 0 \r", None, None)

    def pjlink_line(self, conn, line, seed):
        self.lines.append(line)
        return _Line(b"%1STUB=" + line[2:6] + b"\r", "fin", 0.0, "act_first", "STUB", "ok", [])

    def k01_chunk(self, conn, chunk):
        return _Chunk(b"k01y\r", "stub", "ok", 0.0, "act_first", [])

    def udp_in(self, data, src):
        return []

    def wol_in(self, data):
        return None

    def take_outbox(self):
        return []

    def get(self, path):
        if path == "power":
            return self.power
        raise ValueError(path)

    def set(self, path, value):
        pass

    def state(self):
        return {"power": self.power, "ports": dict(self.modes), "switches": {}}

    def model_fault(self, kind, **params):
        pass

    def clear_model_fault(self, kind=None):
        return 0


class StubServerTest(unittest.TestCase):
    def setUp(self):
        self.pj = server.start(model_factory=StubModel, time_scale=10)
        self.addCleanup(self.pj.stop)
        self.model = self.pj.model

    def modes(self, power=None, **modes):
        def change(m):
            m.modes.update(modes)
            if power:
                m.power = power

        self.pj.call(change)

    def test_follows_the_model(self):
        t = wire.pjlink_exchange(HOST, self.pj.ports["pjlink"], b"%1ABCD ?\r")
        self.assertEqual(wire.unescape(t["reply"]), b"%1STUB=ABCD\r")
        self.modes(pjlink="refused")
        self.assertEqual(wire.pjlink_exchange(HOST, self.pj.ports["pjlink"], b"%1POWR ?\r")["connect"], "refused")
        self.modes(pjlink="backlog")
        t = wire.pjlink_exchange(HOST, self.pj.ports["pjlink"], b"%1POWR ?\r", greeting_timeout=0.2)
        self.assertEqual((t["connect"], t["greeting"], t["end"]), ("ok", None, "open"))
        self.modes(pjlink="serve")
        t = wire.pjlink_exchange(HOST, self.pj.ports["pjlink"], b"%1POWR ?\r")
        self.assertEqual(wire.unescape(t["reply"]), b"%1STUB=POWR\r")
        self.assertGreaterEqual(self.pj.count(kind="mode", server="pjlink"), 3)

    def test_refused_resets_the_open_connections(self):
        with wire.K01Conn(HOST, self.pj.ports["k01"]) as k:
            k.write(b"x")
            self.assertEqual(k.read(1), b"k01y\r")
            self.modes(k01="refused")
            self.assertEqual(k.read(1), b"")
            self.assertEqual(k.end, "rst")
        self.assertEqual(self.pj.count(kind="end", server="k01", how="rst"), 1)

    @NEEDS_SILENT
    def test_silent_while_not_on_abandons_then_resets_at_the_wake(self):
        k = wire.K01Conn(HOST, self.pj.ports["k01"])
        self.addCleanup(k.close)
        k.write(b"x")
        self.assertEqual(k.read(1), b"k01y\r")
        self.modes(power="standby", k01="silent")
        self.assertEqual(connect(self.pj.ports["k01"], 0.3)[0], "silent")
        k.write(b"y")
        self.assertIsNone(k.read(0.2))  # abandoned: no reply, no FIN
        self.assertEqual(self.pj.count(kind="end", server="k01", how="abandon"), 1)
        self.modes(power="on", k01="serve")
        self.assertEqual(k.read(1), b"")
        self.assertEqual(k.end, "rst")

    @NEEDS_SILENT
    def test_silent_while_on_pauses(self):
        k = wire.K01Conn(HOST, self.pj.ports["k01"])
        self.addCleanup(k.close)
        self.modes(k01="silent")  # a link drop: power stays on
        k.write(b"x")
        self.assertIsNone(k.read(0.2))
        self.modes(k01="serve")
        self.assertEqual(k.read(1), b"k01y\r")
        self.assertEqual(self.pj.count(kind="end", server="k01"), 0)

    def test_backlog_pauses_the_open_connections(self):
        k = wire.K01Conn(HOST, self.pj.ports["k01"])
        self.addCleanup(k.close)
        self.modes(k01="backlog")
        k.write(b"x")
        self.assertIsNone(k.read(0.2))
        self.modes(k01="serve")
        self.assertEqual(k.read(1), b"k01y\r")

    def test_without_the_silent_technique_silent_is_refused(self):
        with mock.patch.object(net, "silent_supported", return_value=False):
            pj = server.start(model_factory=StubModel)
        self.addCleanup(pj.stop)
        self.assertFalse(pj.state()["silent_supported"])
        pj.call(lambda m: m.modes.update(pjlink="silent"))
        self.assertEqual(pj.applied_ports()["pjlink"], "refused")
        self.assertEqual(connect(pj.ports["pjlink"])[0], "refused")


# --- the server's port modes, with the model -------------------------------------------------------------------


class ModelPortsTest(unittest.TestCase):
    def test_nothing_binds_another_address(self):
        with self.assertRaises(ValueError):
            server.ProjectorServer(bind="0.0.0.0")
        with server.start(wol_ports=[0, 0]) as pj:
            for port in pj.tcp.values():
                self.assertEqual(port.listener.getsockname()[0], HOST)
            self.assertEqual(pj.udp.sock.getsockname()[0], HOST)
            for listener in pj.wol:
                self.assertEqual(listener.sock.getsockname()[0], HOST)
            self.assertEqual(pj.info()["bind"], HOST)

    def test_serve_greets(self):
        with server.start() as pj:
            t = wire.pjlink_exchange(HOST, pj.ports["pjlink"], b"%1POWR ?\r")
            self.assertEqual((t["connect"], t["greeting"]), ("ok", "PJLINK 0 \\r"))

    @NEEDS_SILENT
    def test_standby_is_silent_and_the_held_connection_is_reset_at_the_wake(self):
        with server.start(profile="round_timing", time_scale=1) as pj:
            held = socket.create_connection((HOST, pj.ports["pjlink"]), timeout=1)
            self.addCleanup(held.close)
            self.assertEqual(outcome(held), ("data", b"PJLINK 0 \r"))
            pj.key("power")
            pj.event("advance", s=5)
            self.assertEqual(pj.get("power"), "standby")
            self.assertEqual(pj.applied_ports(), {"pjlink": "silent", "k01": "silent"})
            self.assertEqual(outcome(held, 0.2), ("none", None))  # abandoned: no FIN
            self.assertEqual(connect(pj.ports["pjlink"], 0.3)[0], "silent")
            pj.key("power")  # PW4: resume
            pj.event("advance", s=10)
            pj.wait("power", "on", timeout_s=2)
            self.assertEqual(outcome(held)[0], "rst")
            t = wire.pjlink_exchange(HOST, pj.ports["pjlink"], b"%1POWR ?\r")
            self.assertEqual(t["reply"], "%1POWR=1\\r")
            notes = [e.get("note", "") for e in pj.entries(kind="mode", server="pjlink")]
            self.assertTrue(any("reset 1 abandoned" in n for n in notes), notes)

    def test_standby_and_wake_loop_under_a_prober(self):
        # Fifty standby and wake cycles at the hardware checks' scale (200) while a client probes 4352 as fast as
        # it can with scaled timeouts, as tools/hwcheck.py does: every wake is served as soon as the model is on,
        # and no port mode change ever waits (the filler race made one wait 0.5 s real, 100 s of fake time).
        scale = 200.0
        durations = []
        real_set_mode = net.TcpPort.set_mode

        def timed(port, mode, reset_waiting=False):
            started = time.monotonic()
            try:
                return real_set_mode(port, mode, reset_waiting)
            finally:
                durations.append(time.monotonic() - started)

        with mock.patch.object(net.TcpPort, "set_mode", timed), server.start(time_scale=scale) as pj:
            stop = threading.Event()

            def prober():
                while not stop.is_set():
                    wire.pjlink_exchange(HOST, pj.ports["pjlink"], b"%1INPT ?\r", connect_timeout=1.5 / scale,
                                         greeting_timeout=3 / scale, reply_timeout=5 / scale)  # fmt: skip

            thread = threading.Thread(target=prober, daemon=True)
            thread.start()
            self.addCleanup(thread.join)
            self.addCleanup(stop.set)
            for cycle in range(50):
                with self.subTest(cycle=cycle):
                    pj.key("power")
                    pj.wait("power", "standby", timeout_s=5)
                    wire.send_magic(HOST, pj.ports["wol"][0], pj.mac)
                    pj.wait("power", "on", timeout_s=5)
                    pj.wait("ports.pjlink", "serve", timeout_s=5)
                    t = None
                    for _ in range(20):  # the prober may hold the one thread for one exchange
                        t = wire.pjlink_exchange(HOST, pj.ports["pjlink"], b"%1POWR ?\r", reply_timeout=0.5)
                        if t["reply"]:
                            break
                    self.assertEqual(t["reply"], "%1POWR=1\\r", t)
            stop.set()
        self.assertTrue(durations)
        self.assertLess(max(durations), 0.25)

    def test_standby_refused_by_switch(self):
        with server.start(start="standby", set={"switches.standby.ports": "refused"}) as pj:
            self.assertEqual(pj.applied_ports(), {"pjlink": "refused", "k01": "refused"})
            self.assertEqual(connect(pj.ports["k01"])[0], "refused")


class FleetTest(unittest.TestCase):
    def test_two_projectors_one_log(self):
        fleet = server.Fleet([{"pj_id": "pj1"}, {"pj_id": "pj2", "mac": "00:00:5e:00:53:02", "start": "standby"}])
        with fleet:
            one, two = fleet.find("pj1"), fleet.find("pj2")
            self.assertIs(one.log, two.log)
            self.assertEqual(two.mac, "00:00:5e:00:53:02")
            self.assertEqual(wire.pjlink_exchange(HOST, one.ports["pjlink"], b"%1POWR ?\r")["reply"], "%1POWR=1\\r")
            self.assertEqual(two.get("power"), "standby")
            seqs = [e["seq"] for e in one.log.entries()]
            self.assertEqual(seqs, sorted(set(seqs)))
            self.assertEqual({e["pj"] for e in one.log.entries() if e.get("pj")}, {"pj1", "pj2"})
            self.assertEqual(one.count(kind="rx"), 1)
            self.assertEqual(two.count(kind="rx"), 0)
            with self.assertRaises(LookupError):
                fleet.find()
            with self.assertRaises(LookupError):
                fleet.find("pj3")
        self.assertTrue(one.stopping and two.stopping)

    def test_duplicate_ids_refused(self):
        with self.assertRaises(ValueError):
            server.Fleet([{"pj_id": "pj1"}, {"pj_id": "pj1"}])

    def test_control_starts_and_stops_with_the_server(self):
        with server.start() as pj:
            control = pj.control()
            self.assertTrue(control.port)
        # The listening socket is closed. A connection to its port is no proof of it: under many processes at once
        # another one may have taken the freed port, and a connection to that one succeeds.
        self.assertEqual(control._httpd.socket.fileno(), -1)
        self.assertIsNone(control._thread)


if __name__ == "__main__":
    unittest.main()

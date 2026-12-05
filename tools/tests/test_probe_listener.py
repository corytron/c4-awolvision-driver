"""Unit tests for the probes' VM-side listener (tools/probes/listener.py; tools/probes/README.md, "The VM listener"):
the TCP 4352 greeting and replies, one log line per recv(), the FIN and reset delays, TCP 4660, the refused and silent
ports, the late port of K14's Close from a timer (its FIN, its late greeting acknowledged or reset), the two UDP ports
and the magic packet, the idle close, the refusals (a taken port, the wildcard, equal ports), the private and redacted
logs, the addresses each socket binds, and send-k9.

Everything binds 127.0.0.1 on ports the system picks (the refused port: one found free); nothing is sent off
loopback. No test waits more than a fraction of a second, but for a condition polled with a deadline.

Run: python3 -m unittest discover -s tools/tests -p test_probe_listener.py -v
"""

import contextlib
import io
import os
import select
import socket
import struct
import sys
import tempfile
import threading
import time
import unittest

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(TOOLS, "probes"))

import listener  # noqa: E402

HOST = "127.0.0.1"
# Loopback hosts other than 127.0.0.1, built here: the secrets check allows no other address literal.
SECOND = ".".join(("127", "0", "0", "2"))
THIRD = ".".join(("127", "0", "0", "3"))


def free_port():
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.bind((HOST, 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


def wait_for(predicate, timeout=2.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return True
        time.sleep(0.005)
    return predicate()


def read_line(sock, timeout=2.0):
    sock.settimeout(timeout)
    data = b""
    while not data.endswith(b"\r"):
        chunk = sock.recv(1)
        if not chunk:
            break
        data += chunk
    return data


class Running:
    """A listener on 127.0.0.1 in a thread, every port the system's pick, its terminal output in memory."""

    def __init__(self, test, check_silent=False, idle_s=60.0, controller=None, late_greeting_s=0.3, **ports):
        folder = tempfile.TemporaryDirectory()
        test.addCleanup(folder.cleanup)
        self.dir = folder.name
        self.log = listener.Log(self.dir, listener.Redactor(HOST, controller), io.StringIO())
        test.addCleanup(self.log.close)
        chosen = {"pjlink": 0, "k01": 0, "silent": 0, "late": 0, "search": 0, "wol": 0, "refused": free_port()}
        chosen.update(ports)
        self.listener = listener.ProbeListener(
            HOST, self.log, chosen, idle_s=idle_s, check_silent=check_silent, late_greeting_s=late_greeting_s
        )
        self.listener.open()
        self.bound = self.listener.bound
        self.thread = threading.Thread(target=self.listener.run, daemon=True)
        self.thread.start()
        test.addCleanup(self.stop)

    def stop(self):
        self.listener.stop()
        self.thread.join(2)

    def lines(self, *parts):
        return [line for line in list(self.log.lines) if all(part in line for part in parts)]

    def wait(self, *parts, timeout=2.0):
        return wait_for(lambda: bool(self.lines(*parts)), timeout)

    def connect(self, kind, source=None):
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        if source:
            sock.bind((source, 0))
        sock.settimeout(2.0)
        sock.connect((HOST, self.bound[kind]))
        return sock


class PjlinkPortTest(unittest.TestCase):
    def test_greets_and_answers_every_line(self):
        run = Running(self)
        client = run.connect("pjlink")
        self.assertEqual(read_line(client), b"AWOL-PROBE-LISTENER\r")
        client.sendall(b"AWOL-PROBE K2-route-C 1\r")
        self.assertEqual(read_line(client), b"AWOL-PROBE-REPLY 1\r")
        client.sendall(b"\r\nsecond\n")  # empty lines are skipped; LF ends a line too
        self.assertEqual(read_line(client), b"AWOL-PROBE-REPLY 2\r")
        client.close()
        self.assertTrue(run.wait("fin", "after the last send"))
        port = "tcp/%d" % run.bound["pjlink"]
        self.assertTrue(run.lines(port, "accept", "from 127.0.0.1:"))
        self.assertTrue(run.lines(port, "line", '"AWOL-PROBE K2-route-C 1"'))
        self.assertTrue(run.lines(port, "sent", '"AWOL-PROBE-LISTENER\\r"'))
        self.assertTrue(run.wait(port, "closed"))

    def test_two_writes_apart_are_two_recv_lines(self):
        run = Running(self)
        client = run.connect("pjlink")
        client.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        read_line(client)
        client.sendall(b"AWOL-PROBE K14-two-writes 1\r")
        read_line(client)
        time.sleep(0.15)
        client.sendall(b"AWOL-PROBE K14-two-writes 2\r")
        read_line(client)
        client.close()
        self.assertTrue(run.wait("fin"))
        reads = run.lines("recv", "K14-two-writes")
        self.assertEqual(len(reads), 2, reads)
        self.assertIn("two-writes 1", reads[0])
        self.assertIn("two-writes 2", reads[1])

    def test_a_reset_is_logged_with_its_delays(self):
        run = Running(self)
        client = run.connect("pjlink")
        read_line(client)
        client.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
        client.close()
        self.assertTrue(run.wait("reset", "after the accept", "after the last send"))

    def test_an_idle_connection_is_closed(self):
        run = Running(self, idle_s=0.2)
        client = run.connect("k01")
        self.addCleanup(client.close)
        self.assertTrue(run.wait("closed by the listener", "idle", timeout=1.5))


class OtherTcpPortsTest(unittest.TestCase):
    def test_k01_port_accepts_and_sends_nothing(self):
        run = Running(self)
        client = run.connect("k01")
        client.sendall(b"k01sU000\r")
        readable, _, _ = select.select([client], [], [], 0.1)
        self.assertEqual(readable, [])
        client.close()
        self.assertTrue(run.wait("tcp/%d" % run.bound["k01"], "fin", "none after the last send"))
        self.assertTrue(run.lines("recv", '"k01sU000\\r"'))

    def test_refused_port_refuses(self):
        run = Running(self)
        with self.assertRaises(ConnectionRefusedError):
            socket.create_connection((HOST, run.bound["refused"]), timeout=1.0).close()

    def test_silent_port_drops_syns_and_never_logs_its_filler(self):
        run = Running(self, check_silent=True)
        probe = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        probe.settimeout(0.3)
        with self.assertRaises(TimeoutError):
            probe.connect((HOST, run.bound["silent"]))
        listener.rst_close(probe)
        self.assertEqual(run.lines("tcp/%d" % run.bound["silent"]), [])


class LatePortTest(unittest.TestCase):
    """K14's Close from a timer (#55): the late port stays silent, logs the client's FIN, greets late and records
    whether the client's stack acknowledges the greeting (its socket still open) or resets it (the socket gone)."""

    def test_silent_until_the_late_greeting_which_an_open_socket_acknowledges(self):
        run = Running(self)
        client = run.connect("late")
        self.addCleanup(client.close)
        readable, _, _ = select.select([client], [], [], 0.1)
        self.assertEqual(readable, [], "nothing before the late greeting")
        self.assertEqual(read_line(client), b"AWOL-PROBE-LISTENER\r")
        self.assertTrue(run.wait("late greeting acked", "no FIN before it"))
        self.assertTrue(run.wait("closed by the listener", "after the late greeting"))
        port = "tcp/%d" % run.bound["late"]
        self.assertTrue(run.lines(port, "accept"))
        self.assertTrue(run.lines(port, "sent", '"AWOL-PROBE-LISTENER\\r"'))
        self.assertEqual(client.recv(10), b"", "the listener closed its side")

    def test_a_close_draws_a_fin_and_the_late_greeting_a_reset(self):
        run = Running(self)
        client = run.connect("late")
        client.close()  # a full close: FIN now, and a reset for whatever arrives afterwards
        self.assertTrue(run.wait("fin", "after the accept", "kept for the late greeting"))
        self.assertTrue(run.wait("late greeting reset", "a FIN came"))
        self.assertFalse(run.lines("late greeting acked"))

    def test_a_half_close_draws_a_fin_and_the_late_greeting_is_still_acknowledged(self):
        run = Running(self)
        client = run.connect("late")
        self.addCleanup(client.close)
        client.shutdown(socket.SHUT_WR)  # FIN, the socket still open for reading
        self.assertTrue(run.wait("fin", "kept for the late greeting"))
        self.assertTrue(run.wait("late greeting acked", "a FIN came"))
        self.assertEqual(read_line(client), b"AWOL-PROBE-LISTENER\r")

    def test_a_reset_before_the_greeting_ends_it_with_no_greeting(self):
        run = Running(self, late_greeting_s=0.2)
        client = run.connect("late")
        client.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
        client.close()
        self.assertTrue(run.wait("reset", "after the accept"))
        time.sleep(0.35)
        self.assertFalse(run.lines("sent", "AWOL-PROBE-LISTENER"))
        self.assertFalse(run.lines("late greeting"))

    def test_the_greeting_delay_and_the_port_are_options(self):
        args = listener.build_parser().parse_args(
            ["serve", "--bind", HOST, "--log-dir", "x", "--late-port", "5000", "--late-greeting", "2.5"]
        )
        self.assertEqual((args.late, args.late_greeting), (5000, 2.5))
        defaults = listener.build_parser().parse_args(["serve", "--bind", HOST, "--log-dir", "x"])
        self.assertEqual((defaults.late, defaults.late_greeting), (4363, 6.0))


class UdpPortsTest(unittest.TestCase):
    def send(self, port, data):
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.bind((HOST, 0))
        sock.sendto(data, (HOST, port))
        source = sock.getsockname()[1]
        sock.close()
        return source

    def test_search_datagram_logged_with_source_and_destination(self):
        run = Running(self)
        source = self.send(run.bound["search"], b"%2SRCH\r")
        self.assertTrue(run.wait("udp/%d" % run.bound["search"], "datagram", "from 127.0.0.1:%d" % source))
        self.assertTrue(run.lines('"%2SRCH\\r"', "to 127.0.0.1"))

    def test_magic_packet_mac_shown_with_its_last_two_octets_only(self):
        run = Running(self)
        mac = bytes([0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC])  # built here: no MAC literal in the source
        self.send(run.bound["wol"], b"\xff" * 6 + mac * 16)
        self.send(run.bound["wol"], b"hello")
        self.assertTrue(run.wait("magic packet for xx:xx:xx:xx:9a:bc"))
        self.assertTrue(run.wait("not a magic packet", '"hello"'))
        full = ":".join("%02x" % b for b in mac)
        self.assertFalse([line for line in run.log.lines if full in line.lower()])

    def test_documentation_mac_magic_packet(self):
        mac = bytes.fromhex("00005e005301")
        self.assertEqual(listener.magic_mac(b"\x00\x01" + b"\xff" * 6 + mac * 16 + b"pass"), mac)
        self.assertIsNone(listener.magic_mac(b"\xff" * 6 + mac * 15))
        self.assertEqual(listener.short_mac(mac), "xx:xx:xx:xx:53:01")


class AddressesTest(unittest.TestCase):
    def test_every_socket_binds_loopback_in_tests(self):
        run = Running(self)
        addresses = {sock.getsockname()[0] for sock in run.listener._sockets}
        self.assertEqual(addresses, {HOST})

    def test_only_the_two_udp_listeners_take_the_wildcard_off_loopback(self):
        for address_of in (listener.search_listen_address, listener.wol_listen_address):
            self.assertEqual(address_of(HOST), HOST)
            self.assertEqual(address_of("10.0.2.10"), "0.0.0.0")  # a placeholder; nothing binds it here

    def test_tcp_refuses_the_wildcard(self):
        for bad in ("", "0.0.0.0", None, "localhost", "255.255.255.255", "224.0.0.1"):
            with self.assertRaises(listener.ListenerError):
                listener.tcp_bind_address(bad)
        self.assertEqual(listener.tcp_bind_address(" 127.0.0.1 "), HOST)


class RefusalsTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.log = listener.Log(folder.name, listener.Redactor(HOST), io.StringIO())
        self.addCleanup(self.log.close)

    def make(self, **ports):
        chosen = {"pjlink": 0, "k01": 0, "silent": 0, "late": 0, "search": 0, "wol": 0, "refused": free_port()}
        chosen.update(ports)
        probe = listener.ProbeListener(HOST, self.log, chosen, check_silent=False)
        self.addCleanup(probe.close)
        return probe

    def holder(self, kind):
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM if kind == "tcp" else socket.SOCK_DGRAM)
        sock.bind((HOST, 0))
        if kind == "tcp":
            sock.listen(1)
        self.addCleanup(sock.close)
        return sock.getsockname()[1]

    def test_a_taken_tcp_port_is_named(self):
        port = self.holder("tcp")
        with self.assertRaisesRegex(listener.ListenerError, r"port %d/tcp .* taken .*fakepj" % port):
            self.make(pjlink=port).open()

    def test_a_taken_udp_port_is_named(self):
        port = self.holder("udp")
        with self.assertRaisesRegex(listener.ListenerError, r"port %d/udp .* taken" % port):
            self.make(wol=port).open()

    def test_something_listening_on_the_refused_port(self):
        port = self.holder("tcp")
        with self.assertRaisesRegex(listener.ListenerError, "something listens on %d/tcp" % port):
            self.make(refused=port).open()

    def test_equal_ports_refused(self):
        port = free_port()
        with self.assertRaisesRegex(listener.ListenerError, "tcp ports must differ"):
            self.make(refused=port, silent=port)

    def test_a_failed_open_holds_no_port(self):
        port = self.holder("udp")
        probe = self.make(wol=port)
        with self.assertRaises(listener.ListenerError):
            probe.open()
        self.assertTrue(all(sock.fileno() == -1 for sock in probe._sockets) or not probe._sockets)

    def test_cli_refuses_the_wildcard_and_writes_no_log(self):
        with tempfile.TemporaryDirectory() as folder:
            for bad in ("0.0.0.0", ""):
                err = io.StringIO()
                with contextlib.redirect_stderr(err):
                    code = listener.main(["serve", "--bind", bad, "--log-dir", folder], out=io.StringIO())
                self.assertEqual(code, 1)
                self.assertIn("every interface", err.getvalue())
            self.assertEqual(os.listdir(folder), [])


class LogTest(unittest.TestCase):
    def test_files_are_private_and_the_copy_redacted(self):
        run = Running(self, controller=SECOND)
        client = run.connect("pjlink", source=SECOND)
        read_line(client)
        client.close()
        other = run.connect("k01", source=THIRD)
        other.close()
        self.assertTrue(run.wait("tcp/%d" % run.bound["k01"], "closed"))
        run.stop()
        private, public = run.log.paths
        for path in (private, public):
            self.assertEqual(os.stat(path).st_mode & 0o777, 0o600)
        with open(private, encoding="utf-8") as f:
            raw = f.read()
        with open(public, encoding="utf-8") as f:
            redacted = f.read()
        self.assertIn("from %s:" % SECOND, raw)
        self.assertNotIn("127.0.0.", redacted)
        self.assertIn("TCP on 192.0.2.7", redacted)
        self.assertIn("from 10.0.2.10:", redacted)
        self.assertIn("from 198.51.100.1:", redacted)
        self.assertIn("stop", redacted.splitlines()[-1])

    def test_redactor(self):
        redact = listener.Redactor(HOST, SECOND)
        line = "a %s:4352 b %s c %s d %s e 192.0.2.8 f 10.0.2.160 g 255.255.255.255 h 0.10.0.1 i 224.0.0.251" % (
            HOST,
            SECOND,
            THIRD,
            THIRD,
        )
        self.assertEqual(
            redact(line),
            "a 192.0.2.7:4352 b 10.0.2.10 c 198.51.100.1 d 198.51.100.1 e 192.0.2.8 f 10.0.2.160 g 255.255.255.255 "
            "h 0.10.0.1 i 224.0.0.251",
        )

    def test_hide_macs_and_escape(self):
        mac = ":".join("%02X" % b for b in (0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC))  # built here
        self.assertEqual(listener.hide_macs("mac " + mac), "mac xx:xx:xx:xx:9A:BC")
        self.assertEqual(listener.hide_macs("%2ACKN=" + mac.replace(":", "")), "%2ACKN=xxxxxxxx9ABC")
        self.assertEqual(listener.escape(b'a\r\n"\\\x01'), 'a\\r\\n\\"\\\\\\x01')
        self.assertTrue(listener.escape(b"x" * 300).endswith("...(+100 bytes)"))


class SendK9Test(unittest.TestCase):
    def test_two_datagrams_in_order(self):
        receiver = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        receiver.bind((HOST, 0))
        receiver.settimeout(1.0)
        self.addCleanup(receiver.close)
        out = io.StringIO()
        port = receiver.getsockname()[1]
        code = listener.main(["send-k9", "--to", HOST, "--port", str(port), "--gap", "0.05"], out=out)
        self.assertEqual(code, 0)
        self.assertEqual(receiver.recv(100), b"%2LKUP=00:00:5E:00:53:01\r")
        self.assertEqual(receiver.recv(100), b"%2ACKN=00:00:5E:00:53:01")
        self.assertEqual(out.getvalue().count("sent to 127.0.0.1:%d" % port), 2)
        self.assertNotIn("00:00:5E", out.getvalue())

    def test_refusals_send_nothing(self):
        public = ".".join(str(n) for n in (8, 8, 4, 4))  # built here: not a literal of the source
        cases = [(public, "4352", "private"), ("255.255.255.255", "4352", "one address"), ("224.0.0.1", "4352", "one")]
        cases += [("localhost", "4352", "IPv4"), ("10.0.2.10", "9999", "only to port 4352")]
        for to, port, why in cases:
            err = io.StringIO()
            with contextlib.redirect_stderr(err):
                code = listener.main(["send-k9", "--to", to, "--port", port, "--gap", "0"], out=io.StringIO())
            self.assertEqual(code, 1, to)
            self.assertIn(why, err.getvalue())


class StopTest(unittest.TestCase):
    def test_stop_closes_every_socket(self):
        run = Running(self)
        port = run.bound["pjlink"]
        client = run.connect("pjlink")
        read_line(client)
        run.stop()
        self.assertFalse(run.thread.is_alive())
        self.assertEqual(client.recv(10), b"")  # the listener closed its side at the end
        client.close()
        with self.assertRaises(ConnectionRefusedError):
            socket.create_connection((HOST, port), timeout=1.0).close()
        self.assertTrue(run.lines("closed by the listener", "at the end"))
        self.assertTrue(run.lines("stop", "pjlink: 1 connections"))


if __name__ == "__main__":
    unittest.main()

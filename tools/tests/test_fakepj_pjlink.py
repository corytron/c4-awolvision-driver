"""Unit tests for tools/fakepj/pjlink.py's TCP side through real sockets (docs/fake-projector-design.md §2.1 to §2.5,
§9.3; docs/research/08-firmware-reread.md R2.1): the greeting's exact bytes at once, one line one reply and a FIN, a
second line lost (FIN) or unread (RST), a line split over two writes, the line ends, an idle client blocking the
next, the holder leaving without a line and the leaked socket, unknown commands, the password path, PJLink switched
off and on, the `fixed` profile's kept sessions, a port moved by the `address` event, and that every reply is
exactly the bytes the model returns (a reference model on a manual clock says what they are).

Everything binds 127.0.0.1 on ports the system picks. Fake durations are scaled down; the tests assert order, not
wall time. Placeholders only: password TEST-PASSWORD-NOT-REAL.

Run: python3 -m unittest discover -s tools/tests -p test_fakepj_pjlink.py -v
"""

import json
import os
import select
import socket
import sys
import time
import unittest
from unittest import mock

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)

from fakepj import model, pjlink, profiles, server, wire  # noqa: E402

HOST = "127.0.0.1"
PASSWORD = "TEST-PASSWORD-NOT-REAL"
MALFORMED_SWITCH = "switches.pjlink.malformed_with_password"


class Conn:
    """A connection object for the reference model."""


def reference(profile="ltv3500pro", overrides=None):
    return model.Projector(profile, model.ManualClock(), overrides=overrides)


def expected(lines, profile="ltv3500pro", overrides=None):
    """The replies a reference model gives to `lines`, each on a new connection (None: no reply)."""
    ref = reference(profile, overrides)
    out = []
    for line in lines:
        conn = Conn()
        ref.pjlink_greeting(conn)
        body = line.rstrip(b"\r\n")
        out.append(ref.pjlink_line(conn, body, None).reply)
    return out


def wait_for(predicate, timeout=2.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return True
        time.sleep(0.005)
    return predicate()


def read(sock, timeout=0.5):
    readable, _, _ = select.select([sock], [], [], timeout)
    if not readable:
        return None
    try:
        return sock.recv(4096)
    except ConnectionResetError:
        return "rst"


class PJLinkTest(unittest.TestCase):
    def start(self, **options):
        options.setdefault("time_scale", 10)
        pj = server.start(**options)
        self.addCleanup(pj.stop)
        return pj

    def raw(self, pj):
        sock = socket.create_connection((HOST, pj.ports["pjlink"]), timeout=1)
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.addCleanup(sock.close)
        return sock

    def exchange(self, pj, line, **options):
        return wire.pjlink_exchange(HOST, pj.ports["pjlink"], line, **options)

    # --- PJ9, PJ16, PJ1 ---------------------------------------------------------------------------------------

    def test_greeting_exact_bytes_at_once(self):
        pj = self.start()
        sock = self.raw(pj)
        self.assertEqual(read(sock), b"PJLINK 0 \r")
        self.assertEqual(reference().pjlink_greeting(Conn()).data, b"PJLINK 0 \r")

    def test_one_line_one_reply_fin(self):
        pj = self.start()
        t = self.exchange(pj, b"%1POWR ?\r")
        self.assertEqual(t["connect"], "ok")
        self.assertEqual(t["greeting"], "PJLINK 0 \\r")
        self.assertEqual(wire.unescape(t["reply"]), expected([b"%1POWR ?\r"])[0])
        self.assertEqual(t["end"], "fin")
        self.assertTrue(wait_for(lambda: pj.count(kind="end", how="fin") == 1))
        rx = pj.entries(kind="rx")
        self.assertEqual(len(rx), 1)
        self.assertEqual(
            (rx[0]["bytes"], rx[0]["cmd"], rx[0]["class"], rx[0]["verdict"]), ("%1POWR ?\\r", "POWR ?", "1", "ok")
        )
        self.assertEqual(pj.count(kind="rx", cmd="POWR ?"), 1)
        kinds = [e["kind"] for e in pj.entries(conn="p1")]
        self.assertEqual(kinds, ["accept", "greeting", "rx", "tx", "end"])

    def test_class_digit_and_actions(self):
        pj = self.start()
        t = self.exchange(pj, b"%2INPT 32\r")
        self.assertEqual(wire.unescape(t["reply"]), expected([b"%2INPT 32\r"])[0])
        self.assertTrue(wait_for(lambda: pj.count(kind="end") == 1))
        execs = pj.entries(kind="exec", server="pjlink")
        self.assertIn("source:hdmi2", [e["action"] for e in execs])
        self.assertTrue(all(e["conn"] == "p1" and e["channel"] == "pjlink" for e in execs))
        kinds = [e["kind"] for e in pj.entries(conn="p1")]
        ref = reference()
        conn = Conn()
        ref.pjlink_greeting(conn)
        if ref.pjlink_line(conn, b"%2INPT 32", None).order == "reply_first":  # 08 R2.2: OK before the switch
            self.assertLess(kinds.index("tx"), kinds.index("exec"))
        else:
            self.assertLess(kinds.index("exec"), kinds.index("tx"))
        self.assertEqual(pj.get("source"), "hdmi2")

    def test_power_off_replies_before_it_acts(self):
        pj = self.start()
        t = self.exchange(pj, b"%1POWR 0\r")
        self.assertEqual(wire.unescape(t["reply"]), expected([b"%1POWR 0\r"])[0])
        self.assertTrue(wait_for(lambda: pj.count(kind="exec", action="power:shutdown") == 1))
        kinds = [e["kind"] for e in pj.entries(conn="p1")]
        self.assertLess(kinds.index("tx"), kinds.index("exec"))  # PW3: the reply, then the shutdown
        self.assertEqual(pj.get("power"), "shutting_down")

    def test_replies_are_exactly_the_models_bytes(self):
        lines = [b"%2RCNC 5\r", b"%2SVOL 1\r", b"xx%1POWR ?\r", b"%1name ?\r", b"%1NAME ?\r", b"%2INST ?\r"]
        pj = self.start()
        want = expected(lines)
        for line, reply in zip(lines, want, strict=True):
            with self.subTest(line=line):
                t = self.exchange(pj, line)
                self.assertEqual(wire.unescape(t["reply"]) if t["reply"] is not None else None, reply)
                self.assertIn(t["end"], ("fin", "rst"))

    # --- PJ5, PJ6 ---------------------------------------------------------------------------------------------

    def test_second_line_after_the_reply_gets_nothing(self):
        pj = self.start()
        t = self.exchange(pj, b"%1POWR ?\r", then_send=b"%1NAME ?\r")
        self.assertEqual(len(t["replies"]), 1)
        self.assertIn(t["end"], ("fin", "rst"))
        self.assertEqual(pj.count(kind="rx", cmd="NAME ?"), 0)

    def test_second_line_read_after_the_first_is_unread_rst(self):
        pj = self.start()
        pj.fault("reply_delay", ms=3000)  # the thread holds the reply for 0.3 s
        sock = self.raw(pj)
        self.assertEqual(read(sock), b"PJLINK 0 \r")
        sock.sendall(b"%1POWR ?\r")
        self.assertTrue(wait_for(lambda: pj.count(kind="rx") == 1))
        sock.sendall(b"%1NAME ?\r")  # arrives after the line was read: unread at the close
        got = b""
        while True:
            data = read(sock, 2)
            if data in (None, "rst", b""):
                break
            got += data
        self.assertEqual(got, b"%1POWR=1\r")
        self.assertEqual(data, "rst")
        self.assertTrue(wait_for(lambda: pj.count(kind="end", how="rst") == 1))
        self.assertEqual(pj.count(kind="rx", cmd="NAME ?"), 0)

    def test_two_lines_in_one_write_one_reply_fin(self):
        pj = self.start()
        t = self.exchange(pj, b"%1NAME ?\r", then_send=b"%1INF1 ?\r", same_write=True)
        self.assertEqual(len(t["replies"]), 1)
        self.assertTrue(t["replies"][0].startswith("%1NAME="))
        self.assertEqual(t["end"], "fin")
        self.assertTrue(wait_for(lambda: pj.count(kind="end") == 1))
        discarded = pj.entries(kind="rx", verdict="discarded")
        self.assertEqual([e["bytes"] for e in discarded], ["%1INF1 ?\\r"])
        self.assertEqual(pj.count(kind="end", how="fin"), 1)

    def test_line_split_over_two_writes_is_answered(self):
        pj = self.start()
        sock = self.raw(pj)
        self.assertEqual(read(sock), b"PJLINK 0 \r")
        sock.sendall(b"%1PO")
        time.sleep(0.05)
        sock.sendall(b"WR ?\r")
        self.assertEqual(read(sock, 1), expected([b"%1POWR ?\r"])[0])

    def test_lf_and_crlf_end_a_line(self):
        pj = self.start()
        for line in (b"%1POWR ?\n", b"%1POWR ?\r\n"):
            with self.subTest(line=line):
                t = self.exchange(pj, line)
                self.assertEqual(wire.unescape(t["reply"]), b"%1POWR=1\r")
                self.assertEqual(t["end"], "fin")
        self.assertTrue(wait_for(lambda: pj.count(kind="end") == 2))
        self.assertEqual(pj.count(kind="rx", verdict="discarded"), 0)
        self.assertEqual([e["bytes"] for e in pj.entries(kind="rx")], ["%1POWR ?\\n", "%1POWR ?\\r\\n"])

    def test_partial_line_at_end_of_file_is_the_command(self):
        pj = self.start()
        sock = self.raw(pj)
        self.assertEqual(read(sock), b"PJLINK 0 \r")
        sock.sendall(b"%1POWR ?")
        sock.shutdown(socket.SHUT_WR)
        self.assertEqual(read(sock, 1), b"%1POWR=1\r")

    # --- PJ1 to PJ4 -------------------------------------------------------------------------------------------

    def test_an_idle_client_blocks_the_next(self):
        pj = self.start()
        first = self.raw(pj)
        self.assertEqual(read(first), b"PJLINK 0 \r")
        second = self.raw(pj)  # the handshake completes: it waits in the backlog
        self.assertIsNone(read(second, 0.2))
        first.close()  # an end of file with no line: the thread moves on, the socket leaks (PJ4)
        self.assertEqual(read(second, 1), b"PJLINK 0 \r")
        second.sendall(b"%1POWR ?\r")
        self.assertEqual(read(second, 1), b"%1POWR=1\r")
        leak = pj.entries(kind="end", how="leak")
        self.assertEqual([e["conn"] for e in leak], ["p1"])
        greeting2 = pj.entries(kind="greeting", conn="p2")[0]
        self.assertGreater(greeting2["seq"], leak[0]["seq"])
        self.assertEqual(len(pj.pj_server.leaked), 1)

    def test_holder_leaves_without_a_line_and_the_next_is_served(self):
        pj = self.start()
        pj.fault("holder", hold_s=2, repeat=1)  # 0.2 s at this scale
        self.assertTrue(wait_for(lambda: pj.count(kind="greeting", holder=True) == 1))
        t = self.exchange(pj, b"%1POWR ?\r", greeting_timeout=2)
        self.assertEqual(t["greeting"], "PJLINK 0 \\r")
        self.assertEqual(t["reply"], "%1POWR=1\\r")
        held = pj.entries(holder=True)
        self.assertEqual([e["kind"] for e in held if e["kind"] != "exec"][:3], ["accept", "greeting", "end"])
        self.assertEqual(held[2]["how"], "leak")
        self.assertTrue(all(e["fault"] == "holder#1" for e in held))
        client = pj.entries(kind="greeting", holder=None)
        self.assertEqual(len([e for e in client if not e.get("holder")]), 1)
        self.assertGreater(pj.entries(kind="accept")[-1]["seq"], held[2]["seq"] - 10)

    def test_close_on_eof_switch(self):
        pj = self.start(set={"switches.pjlink.close_on_eof": True})
        sock = self.raw(pj)
        self.assertEqual(read(sock), b"PJLINK 0 \r")
        sock.shutdown(socket.SHUT_WR)
        self.assertEqual(read(sock, 1), b"")
        self.assertEqual(pj.count(kind="end", how="leak"), 0)

    def test_leaked_sockets_are_capped(self):
        pj = self.start()
        with mock.patch.object(pjlink, "MAX_LEAKED", 2):
            for _ in range(4):
                sock = socket.create_connection((HOST, pj.ports["pjlink"]), timeout=1)
                self.assertEqual(read(sock), b"PJLINK 0 \r")
                sock.close()
            self.assertTrue(wait_for(lambda: pj.count(kind="end", how="leak") == 4))
            self.assertEqual(len(pj.pj_server.leaked), 2)

    # --- PJ14 -------------------------------------------------------------------------------------------------

    def test_unknown_command_closed_with_no_bytes(self):
        pj = self.start()
        t = self.exchange(pj, b"%1ZZZZ ?\r")
        self.assertIsNone(t["reply"])
        self.assertEqual(t["end"], "fin")
        self.assertTrue(wait_for(lambda: pj.count(kind="end") == 1))
        self.assertEqual(pj.entries(kind="rx")[0]["verdict"], "unknown")
        self.assertEqual(pj.count(kind="tx"), 0)

    # --- PJ10, ST2 --------------------------------------------------------------------------------------------

    def test_password_good_and_bad(self):
        pj = self.start(set={"settings.password": PASSWORD})
        good = self.exchange(pj, b"%1POWR ?\r", password=PASSWORD)
        self.assertTrue(good["greeting"].startswith("PJLINK 1 "))
        self.assertEqual(len(good["seed"]), 8)
        self.assertEqual(good["reply"], "%1POWR=1\\r")
        bad = self.exchange(pj, b"%1POWR ?\r", digest="0" * 32)
        self.assertEqual(bad["reply"], "PJLINK ERRA\\r")
        self.assertEqual(bad["end"], "fin")
        upper = self.exchange(pj, b"%1POWR ?\r", password=None, digest=None)
        self.assertEqual(upper["reply"], "PJLINK ERRA\\r")  # no digest at all: a short line
        self.assertTrue(wait_for(lambda: pj.count(kind="end") == 3))
        shown = [e["bytes"] for e in pj.entries(kind="rx")]
        self.assertEqual(shown[0], "<digest ok>%1POWR ?\\r")
        self.assertTrue(shown[1].startswith("<digest wrong>"))
        self.assertEqual([e["verdict"] for e in pj.entries(kind="rx")], ["ok", "auth_failed", "auth_failed"])
        text = json.dumps(pj.entries())
        self.assertNotIn(PASSWORD, text)
        self.assertNotIn(wire.digest(good["seed"], PASSWORD), text)

    def test_upper_case_digest_is_accepted(self):
        pj = self.start(set={"settings.password": PASSWORD})
        sock = self.raw(pj)
        greeting = read(sock)
        seed = greeting[9:17].decode()
        sock.sendall(wire.digest(seed, PASSWORD).upper().encode() + b"%1POWR ?\r")
        self.assertEqual(read(sock, 1), b"%1POWR=1\r")

    def test_password_timeout_when_the_switch_has_one(self):
        pj = self.start(set={"settings.password": PASSWORD, "switches.pjlink.auth_timeout_s": 2})
        sock = self.raw(pj)
        self.assertTrue(read(sock).startswith(b"PJLINK 1 "))
        self.assertEqual(read(sock, 2), b"PJLINK ERRA\r")
        self.assertTrue(wait_for(lambda: pj.count(kind="rx", verdict="auth_timeout") == 1))

    def test_advance_fires_the_password_timeout(self):
        pj = self.start(time_scale=1, set={"settings.password": PASSWORD, "switches.pjlink.auth_timeout_s": 30})
        sock = self.raw(pj)
        self.assertTrue(read(sock).startswith(b"PJLINK 1 "))
        pj.event("advance", s=31)  # fake time: the wait ends at once, and advance returns once it was answered
        self.assertEqual(pj.count(kind="rx", verdict="auth_timeout"), 1)
        self.assertEqual(read(sock, 1), b"PJLINK ERRA\r")

    def test_advance_closes_an_idle_fixed_session(self):
        pj = self.start(profile="fixed", time_scale=1)  # session_idle_s 30
        sock = self.raw(pj)
        self.assertEqual(read(sock), b"PJLINK 0 \r")
        sock.sendall(b"%1POWR ?\r")
        self.assertTrue(read(sock, 1).startswith(b"%1POWR="))
        self.assertEqual(pj.count(kind="end"), 0)
        pj.event("advance", s=31)
        self.assertEqual([e["how"] for e in pj.entries(kind="end")], ["fin"])
        self.assertEqual(read(sock, 1), b"")

    def test_no_password_timeout_without_one(self):
        try:
            pj = self.start(set={"settings.password": PASSWORD, "switches.pjlink.auth_timeout_s": None})
        except ValueError:
            self.skipTest("this model has no null pjlink.auth_timeout_s yet (08 R2.1)")
        sock = self.raw(pj)
        self.assertTrue(read(sock).startswith(b"PJLINK 1 "))
        self.assertIsNone(read(sock, 0.3))  # holds the thread like any idle client
        self.assertEqual(pj.count(kind="rx"), 0)

    def test_a_line_with_no_percent_kills_the_thread_with_a_password(self):
        if "pjlink.malformed_with_password" not in profiles.SWITCHES:
            self.skipTest("this model has no pjlink.malformed_with_password yet (08 R2.1)")
        pj = self.start(set={"settings.password": PASSWORD, MALFORMED_SWITCH: "server_dies"})
        sock = self.raw(pj)
        self.assertTrue(read(sock).startswith(b"PJLINK 1 "))
        sock.sendall(b"no percent sign here\r")
        self.assertIsNone(read(sock, 0.2))  # no reply and no FIN: the thread died holding the socket
        self.assertTrue(wait_for(lambda: pj.count(kind="end", how="leak") == 1))
        self.assertEqual(pj.entries(kind="rx")[0]["verdict"], "server_died")
        self.assertNotIn(PASSWORD, json.dumps(pj.entries()))
        self.assertTrue(wait_for(lambda: pj.applied_ports()["pjlink"] == pj.get("ports.pjlink")))
        self.assertNotEqual(pj.get("ports.pjlink"), "serve")
        t = self.exchange(pj, b"%1POWR ?\r", greeting_timeout=0.2, connect_timeout=0.3)
        self.assertIsNone(t["greeting"])

    # --- ST1, §2.5, the address event -------------------------------------------------------------------------

    def test_pjlink_switched_off_and_on(self):
        pj = self.start()
        pj.set("settings.pjlink", False)
        self.assertEqual(self.exchange(pj, b"%1POWR ?\r")["connect"], "refused")
        pj.set("settings.pjlink", True)
        self.assertEqual(self.exchange(pj, b"%1POWR ?\r")["reply"], "%1POWR=1\\r")

    def test_fixed_sessions_and_their_idle_close(self):
        pj = self.start(profile="fixed", set={"switches.pjlink.session_idle_s": 2})
        t = self.exchange(pj, b"%1POWR ?\r", then_send=b"%1NAME ?\r", reply_timeout=1)
        self.assertEqual(len(t["replies"]), 2)
        self.assertEqual(t["end"], "fin")  # closed by the server after 2 fake s idle
        self.assertTrue(wait_for(lambda: pj.count(kind="end") == 1))
        end = pj.entries(kind="end")[0]
        self.assertEqual((end["how"], end.get("note")), ("fin", "session idle"))
        self.assertEqual(pj.count(kind="rx", verdict="ok"), 2)

    def test_fixed_password_failure_waits_then_closes(self):
        pj = self.start(profile="fixed", set={"settings.password": PASSWORD, "switches.pjlink.session_idle_s": 2})
        t = self.exchange(pj, b"%1POWR ?\r", digest="0" * 32, reply_timeout=0.1)
        self.assertEqual((t["reply"], t["end"]), ("PJLINK ERRA\\r", "open"))  # PJ11: it waits for the client
        t = self.exchange(pj, b"%1POWR ?\r", digest="0" * 32, reply_timeout=1)
        self.assertEqual((t["reply"], t["end"]), ("PJLINK ERRA\\r", "fin"))  # and closes when idle
        good = self.exchange(pj, b"%1POWR ?\r", password=PASSWORD, then_send=b"%1NAME ?\r", reply_timeout=1)
        self.assertEqual(len(good["replies"]), 2)  # a session that authenticated keeps that (PJ11)

    def test_profile_switched_live(self):
        pj = self.start()
        answer = pj.set_profile("fixed")
        self.assertEqual((answer["profile"], answer["switches"]["pjlink.sessions"]), ("fixed", "kept"))
        t = self.exchange(pj, b"%1POWR ?\r", then_send=b"%1NAME ?\r", reply_timeout=0.3)
        self.assertEqual(len(t["replies"]), 2)
        answer = pj.set_profile(set={"pjlink.sessions": "one_line"})
        self.assertEqual(answer["switches"]["pjlink.sessions"], "one_line")
        t = self.exchange(pj, b"%1POWR ?\r", then_send=b"%1NAME ?\r", reply_timeout=0.3)
        self.assertEqual(len(t["replies"]), 1)
        pj.reset()  # the run's start state, with the profile now in force
        self.assertEqual(pj.get("profile"), "fixed")
        self.assertEqual(pj.get("switches.pjlink.sessions"), "one_line")

    def test_port_change_by_address(self):
        pj = self.start()
        old = pj.ports["pjlink"]
        # Not "port 0": once the old listener is closed the system may hand the same port back.
        wanted = old
        while wanted == old:
            with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
                probe.bind((HOST, 0))
                wanted = probe.getsockname()[1]
        pj.event("address", ports={"pjlink": wanted})
        new = pj.ports["pjlink"]
        self.assertEqual(new, wanted)
        self.assertNotEqual(new, old)
        self.assertEqual(wire.pjlink_exchange(HOST, new, b"%1POWR ?\r")["reply"], "%1POWR=1\\r")
        self.assertIn(
            wire.pjlink_exchange(HOST, old, b"%1POWR ?\r", connect_timeout=0.3)["connect"], ("refused", "silent")
        )


if __name__ == "__main__":
    unittest.main()

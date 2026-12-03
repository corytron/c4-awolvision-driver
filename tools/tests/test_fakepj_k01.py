"""Unit tests for tools/fakepj/k01.py through real sockets (docs/fake-projector-design.md §3, §9.3;
docs/research/08-firmware-reread.md R3): three commands on one kept connection, two frames in one write and one
frame in two writes (nothing matched, nothing run), two connections at once, the volume rows and a NAK, the port
modes through a standby and a boot, 4660 serving while the PJLink holder holds, the accept pause, the reply order
the model asks for, and a closed peer's socket left open. What a chunk means is the model's: a reference model on a
manual clock, fed the same chunks, says what each reply must be, byte for byte.

Everything binds 127.0.0.1 on ports the system picks; the tests assert order and fake time, not wall time.

Run: python3 -m unittest discover -s tools/tests -p test_fakepj_k01.py -v
"""

import os
import socket
import sys
import time
import unittest

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)

from fakepj import model, net, profiles, server, wire  # noqa: E402

HOST = "127.0.0.1"
SILENT = net.silent_supported()


class Conn:
    """A connection object for the reference model."""


def wait_for(predicate, timeout=2.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return True
        time.sleep(0.005)
    return predicate()


def connect_outcome(port, timeout=0.3):
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.bind((HOST, 0))
    sock.settimeout(timeout)
    try:
        sock.connect((HOST, port))
        return "ok"
    except ConnectionRefusedError:
        return "refused"
    except TimeoutError:
        return "silent"
    finally:
        sock.close()


class K01Test(unittest.TestCase):
    def start(self, **options):
        options.setdefault("time_scale", 10)
        pj = server.start(**dict({"profile": "round_timing"}, **options))
        self.addCleanup(pj.stop)
        self.ref = model.Projector(pj.profile, model.ManualClock(), overrides=options.get("set"))
        self.ref_conn = Conn()
        return pj

    def conn(self, pj):
        k = wire.K01Conn(HOST, pj.ports["k01"])
        self.addCleanup(k.close)
        return k

    def expect(self, chunk):
        return self.ref.k01_chunk(self.ref_conn, chunk)

    def check(self, k, chunk, timeout=0.3):
        """Write one chunk; the reply must be the reference model's, or nothing when it has none."""
        want = self.expect(chunk)
        k.write(chunk)
        got = k.read(1 if want.reply else timeout, until=want.reply)
        self.assertEqual(got, want.reply, chunk)
        return want

    def test_three_commands_on_one_kept_connection(self):
        pj = self.start()
        k = self.conn(pj)
        for chunk in (b"k01sU008\r", b"k01sU007\r", b"k01sU000\r"):
            self.assertEqual(self.check(k, chunk).reply, b"k01y\r")
        self.assertTrue(wait_for(lambda: pj.count(kind="tx") == 3))
        rows = [e["cmd"] for e in pj.entries(kind="rx")]
        self.assertEqual(rows, ["key_settings", "key_back", "key_up"])
        self.assertEqual(rows, [e["frame"] for e in pj.entries(kind="rx")])
        self.assertEqual(pj.count(kind="accept"), 1)
        self.assertEqual(pj.count(kind="end"), 0)
        self.assertEqual(pj.get("foreground"), "livetv")

    def test_two_frames_in_one_write_match_nothing(self):
        pj = self.start()
        k = self.conn(pj)
        want = self.check(k, b"k01sU008\rk01sU007\r")
        self.assertIsNone(want.reply)
        self.assertTrue(wait_for(lambda: pj.count(kind="rx") == 1))
        self.assertEqual(pj.entries(kind="rx")[0]["verdict"], "unmatched")
        self.assertEqual(pj.count(kind="exec", server="k01"), 0)
        self.assertEqual(pj.get("foreground"), "livetv")

    def test_one_frame_in_two_writes_matches_nothing(self):
        pj = self.start()
        k = self.conn(pj)
        k.write(b"k01sU0")
        self.assertTrue(wait_for(lambda: pj.count(kind="rx") == 1))
        k.write(b"08\r")
        self.assertIsNone(k.read(0.3))
        self.assertTrue(wait_for(lambda: pj.count(kind="rx") == 2))
        self.assertEqual([e["verdict"] for e in pj.entries(kind="rx")], ["unmatched", "unmatched"])
        self.assertEqual(pj.count(kind="exec", server="k01"), 0)

    def test_two_connections_at_once(self):
        pj = self.start()
        a, b = self.conn(pj), self.conn(pj)
        b.write(b"k01sU001\r")
        self.assertEqual(b.read(1), b"k01y\r")
        a.write(b"k01sU002\r")
        self.assertEqual(a.read(1), b"k01y\r")
        b.write(b"k01sU003\r")
        self.assertEqual(b.read(1), b"k01y\r")
        self.assertEqual(pj.count(kind="accept"), 2)
        self.assertEqual(len({e["conn"] for e in pj.entries(kind="rx")}), 2)

    def test_volume_rows_and_a_nak(self):
        pj = self.start()
        k = self.conn(pj)
        chunks = [b"k01sP201\r", b"k01sP201\r", b"k01sP200\r", b"k01sP050\r", b"k01sP150\r", b"k01s\\005\r"]
        replies = []
        for chunk in chunks:
            replies.append(self.check(k, chunk).reply)
            self.assertTrue(wait_for(lambda: pj.get("volume") == self.ref.volume))
        self.assertEqual(replies[:3], [b"k01y\r"] * 3)
        self.assertIn(b"k01n\r", replies)  # some value row NAKs (which one is the firmware's: K6, 08 R1.2)
        self.assertEqual(pj.get("volume"), self.ref.volume)
        self.assertEqual(pj.get("sdr_mode"), self.ref.sdr_mode)

    def test_the_volume_steps_are_acknowledged_unless_k01_ack_volume_says_not(self):
        # 2026-12-03 (AV9, H30): whether every step is acknowledged is unknown; the step happens either way.
        pj = self.start(set={"switches.k01.ack_volume": False})
        k = self.conn(pj)
        for chunk, volume in ((b"k01sP201\r", 21), (b"k01sP201\r", 22), (b"k01sP200\r", 21)):
            want = self.check(k, chunk)
            self.assertIsNone(want.reply, chunk)
            self.assertTrue(wait_for(lambda want=volume: pj.get("volume") == want), (chunk, pj.get("volume")))
        self.assertEqual(self.check(k, b"k01sU008\r").reply, b"k01y\r", "every other frame still answers")
        self.assertEqual(pj.count(kind="tx", server="k01"), 1)
        pj.set_profile(set={"k01.ack_volume": True})
        k.write(b"k01sP201\r")
        self.assertEqual(k.read(1, until=b"k01y\r"), b"k01y\r")

    def test_a_volume_step_while_muted_does_nothing_with_the_switch_and_is_still_acknowledged(self):
        pj = self.start(set={"switches.volume.reachable_while_muted": False})
        k = self.conn(pj)
        k.write(b"k01sU009\r")  # the mute key
        self.assertEqual(k.read(1, until=b"k01y\r"), b"k01y\r")
        self.assertTrue(wait_for(lambda: pj.get("muted") is True))
        k.write(b"k01sP201\r")
        self.assertEqual(k.read(1, until=b"k01y\r"), b"k01y\r")
        self.assertEqual(pj.get("volume"), 20)
        self.assertEqual((pj.get("muted_key"), pj.get("muted_avmt")), (True, True), "one state while shared")
        k.write(b"k01sU009\r")
        self.assertEqual(k.read(1, until=b"k01y\r"), b"k01y\r")
        k.write(b"k01sP201\r")
        self.assertEqual(k.read(1, until=b"k01y\r"), b"k01y\r")
        self.assertTrue(wait_for(lambda: pj.get("volume") == 21))

    def test_actions_are_logged_when_they_run(self):
        # #16, as the Lua fake: what a chunk did follows its rx at once, whatever the model's order; the reply is
        # logged as tx when it is sent.
        pj = self.start()
        k = self.conn(pj)
        counts = [len(self.check(k, chunk).actions) for chunk in (b"k01sU008\r", b"k01sB024\r")]
        self.assertTrue(wait_for(lambda: pj.count(kind="tx") == 2))
        entries = pj.entries(conn="k1")
        rxs = [i for i, e in enumerate(entries) if e["kind"] == "rx"]
        for at, n in zip(rxs, counts, strict=True):
            self.assertTrue(n >= 1)
            self.assertEqual([e["kind"] for e in entries[at + 1 : at + 2 + n]], ["exec"] * n + ["tx"])

    def test_standby_and_boot_port_modes(self):
        options = {"timing.resume.listen_s": 4, "timing.resume.accept_s": 6}
        pj = self.start(time_scale=1, set=options)
        port = pj.ports["k01"]
        k = self.conn(pj)
        k.write(b"k01s`000\r")  # Power_Off: standby (PW2)
        self.assertEqual(k.read(1), b"k01y\r")
        pj.event("advance", s=3)
        self.assertEqual(pj.get("power"), "standby")
        self.assertEqual(pj.applied_ports()["k01"], "silent" if SILENT else "refused")
        self.assertEqual(connect_outcome(port), "silent" if SILENT else "refused")
        pj.key("power")  # PW4: resume
        steps = [(1, "silent" if SILENT else "refused"), (2.5, "refused"), (1.5, "backlog"), (2, "serve")]
        for advance, mode in steps:
            pj.event("advance", s=advance)
            self.assertEqual(pj.applied_ports()["k01"], mode, pj.get("phase"))
        k2 = self.conn(pj)
        k2.write(b"k01sU008\r")
        self.assertEqual(k2.read(1), b"k01y\r")

    def test_serving_while_the_pjlink_holder_holds(self):
        pj = self.start()
        pj.fault("holder", hold_s=30)
        self.assertTrue(wait_for(lambda: pj.count(kind="greeting", holder=True) == 1))
        t = wire.pjlink_exchange(HOST, pj.ports["pjlink"], b"%1POWR ?\r", greeting_timeout=0.2)
        self.assertEqual((t["connect"], t["greeting"]), ("ok", None))
        k = self.conn(pj)
        k.write(b"k01sU008\r")
        self.assertEqual(k.read(1), b"k01y\r")

    def test_accept_pause(self):
        if "k01.accept_pause_ms" not in profiles.SWITCHES:
            self.skipTest("this model has no k01.accept_pause_ms yet (08 R3.3)")
        pj = self.start(set={"switches.k01.accept_pause_ms": 1000})  # 0.1 s at this scale
        clients = [self.conn(pj) for _ in range(3)]
        for k in clients:
            k.write(b"k01sU008\r")
        for k in clients:
            self.assertEqual(k.read(2), b"k01y\r")
        accepts = [e["t_ms"] for e in pj.entries(kind="accept")]
        self.assertEqual(len(accepts), 3)
        for earlier, later in zip(accepts, accepts[1:], strict=False):
            self.assertGreaterEqual(later - earlier, 900)

    def test_accept_pause_ends_with_an_advance(self):
        if "k01.accept_pause_ms" not in profiles.SWITCHES:
            self.skipTest("this model has no k01.accept_pause_ms yet (08 R3.3)")
        pj = self.start(time_scale=1, set={"switches.k01.accept_pause_ms": 60000})  # a minute of fake time
        first, second = self.conn(pj), self.conn(pj)
        first.write(b"k01sU008\r")
        self.assertEqual(first.read(1), b"k01y\r")
        second.write(b"k01sU008\r")
        self.assertIsNone(second.read(0.2))  # waits in the backlog while the loop pauses
        pj.event("advance", s=61)
        self.assertEqual(second.read(1), b"k01y\r")

    def test_peer_close_leaves_the_socket_open(self):
        pj = self.start()
        k = wire.K01Conn(HOST, pj.ports["k01"])
        k.write(b"k01sU008\r")
        self.assertEqual(k.read(1), b"k01y\r")
        k.close()
        self.assertTrue(wait_for(lambda: pj.count(kind="end", how="peer_fin") == 1))
        self.assertEqual(len(pj.k01_server.left_open), 1)


if __name__ == "__main__":
    unittest.main()

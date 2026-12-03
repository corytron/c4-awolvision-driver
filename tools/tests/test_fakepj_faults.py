"""Unit tests for tools/fakepj/faults.py and every fault of docs/fake-projector-design.md §5 through the servers
(§9.3): holder, wedged, greeting_delay, reply_delay, lose_reply, reset_mid_reply, boot_silent, boot_hang, slow_boot,
hung, refuse, blackhole, ui_busy, k01_close, udp_drop and wol_ignore, with `count`, `match`, `server`, clearing, the
refusals, and the "<kind>#<id>" mark on the log entries a fault altered.

Everything binds 127.0.0.1 on ports the system picks. Fake durations are scaled down; where a test needs to see a
delay it reads the log's fake times (t_ms), not the wall clock.

Run: python3 -m unittest discover -s tools/tests -p test_fakepj_faults.py -v
"""

import os
import select
import socket
import sys
import time
import unittest

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)

from fakepj import faults, net, server, wire  # noqa: E402

HOST = "127.0.0.1"
MAC = "00:00:5e:00:53:01"
SILENT = net.silent_supported()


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


class RecordsTest(unittest.TestCase):
    def test_defaults_and_marks(self):
        f = faults.Faults()
        record = f.add("holder")
        self.assertEqual(record["params"], {"hold_s": 30.0, "gap_s": 0.1, "repeat": None, "ends_with": "close"})
        self.assertEqual(faults.mark(record), "holder#1")
        self.assertEqual(f.add("wol_ignore")["count"], 1)
        self.assertEqual(faults.param(f.add("lose_reply"), "then", "k01"), "keep")
        self.assertEqual(faults.param(f.items[-1], "then", "pjlink"), "fin")

    def test_refusals(self):
        f = faults.Faults()
        bad = [
            (("nosuch",), {}),
            (("holder",), {"server": "k01"}),
            (("hung",), {"count": 2}),
            (("reply_delay",), {"count": 0}),
            (("reply_delay",), {"phase": "sometime"}),
            (("reply_delay",), {"colour": "red"}),
            (("lose_reply",), {"server": "k01", "then": "hold"}),
            (("holder",), {"match": "POWR"}),
            (("greeting_delay",), {"ms": -1}),
            (("udp_drop",), {"what": "everything"}),
        ]
        for args, kwargs in bad:
            with self.subTest(args=args, kwargs=kwargs), self.assertRaises(ValueError):
                f.add(*args, **kwargs)
        self.assertEqual(f.items, [])

    def test_count_match_server_and_clear(self):
        f = faults.Faults()
        a = f.add("reply_delay", server="pjlink", count=2, match="POWR")
        f.add("hung")
        self.assertIsNone(f.find("reply_delay", "k01", "POWR 0"))
        self.assertIsNone(f.find("reply_delay", "pjlink", "NAME ?"))
        found = f.find("reply_delay", "pjlink", "POWR 0")
        self.assertEqual(found["id"], a["id"])
        self.assertFalse(f.use(found))
        self.assertTrue(f.use(found))
        self.assertIsNone(f.find("reply_delay", "pjlink", "POWR ?"))
        self.assertEqual(len(f.active("hung", "k01")), 1)
        self.assertEqual(len(f.active("hung", "pjlink")), 1)
        self.assertEqual(f.clear("hung"), 1)
        self.assertEqual(f.clear(), 0)
        self.assertTrue(faults.cmd_matches("POWR 0", "POWR 0"))
        self.assertFalse(faults.cmd_matches("POWR 0", "POWR 1"))
        self.assertTrue(faults.cmd_matches("power_off", "power_off"))


class FaultTest(unittest.TestCase):
    def start(self, **options):
        options.setdefault("time_scale", 10)
        pj = server.start(**dict({"profile": "round_timing"}, **options))
        self.addCleanup(pj.stop)
        return pj

    def raw(self, pj, port="pjlink"):
        sock = socket.create_connection((HOST, pj.ports[port]), timeout=1)
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.addCleanup(sock.close)
        return sock

    def k01(self, pj):
        k = wire.K01Conn(HOST, pj.ports["k01"])
        self.addCleanup(k.close)
        return k

    def exchange(self, pj, line, **options):
        return wire.pjlink_exchange(HOST, pj.ports["pjlink"], line, **options)

    def one(self, pj, **filters):
        self.assertTrue(wait_for(lambda: pj.count(**filters) >= 1), filters)
        return pj.entries(**filters)[0]

    # --- holder, wedged, greeting_delay ----------------------------------------------------------------------

    def test_holder_rounds_and_count(self):
        pj = self.start()
        fault = pj.fault("holder", hold_s=1, gap_s=0.5, count=2)
        mark = faults.mark(fault)
        self.assertTrue(wait_for(lambda: pj.count(kind="end", holder=True) == 2))
        self.assertTrue(wait_for(lambda: pj.state()["faults"] == []))
        held = pj.entries(holder=True)
        self.assertTrue(all(e["fault"] == mark for e in held))
        self.assertEqual(pj.count(kind="accept", holder=True), 2)
        self.assertEqual(self.exchange(pj, b"%1POWR ?\r")["reply"], "%1POWR=1\\r")

    def test_advance_ends_a_hold(self):
        pj = self.start(time_scale=1)
        pj.fault("holder", repeat=1)  # hold_s 30, the unit's
        self.one(pj, kind="greeting", holder=True)
        pj.event("advance", s=31)
        self.assertEqual([e["how"] for e in pj.entries(kind="end", holder=True)], ["leak"])

    def test_holder_ends_with_a_line(self):
        pj = self.start()
        pj.fault("holder", hold_s=1, repeat=1, ends_with="%1POWR ?")
        rx = self.one(pj, kind="rx", holder=True)
        self.assertEqual((rx["bytes"], rx["cmd"]), ("%1POWR ?\\r", "POWR ?"))
        self.assertTrue(wait_for(lambda: pj.count(kind="tx", holder=True) == 1))

    def test_holder_cleared_lets_the_client_in(self):
        pj = self.start()
        pj.fault("holder", hold_s=300)
        self.one(pj, kind="greeting", holder=True)
        client = self.raw(pj)
        self.assertIsNone(read(client, 0.2))
        self.assertEqual(pj.clear_faults("holder"), 1)
        self.assertEqual(read(client, 2), b"PJLINK 0 \r")

    def test_wedged_until_cleared(self):
        pj = self.start()
        fault = pj.fault("wedged")
        self.one(pj, kind="greeting", holder=True)
        t = self.exchange(pj, b"%1POWR ?\r", greeting_timeout=0.3)
        self.assertEqual((t["connect"], t["greeting"]), ("ok", None))
        self.assertEqual(pj.state()["faults"][0]["id"], fault["id"])
        pj.clear_faults()
        self.assertEqual(self.exchange(pj, b"%1POWR ?\r")["reply"], "%1POWR=1\\r")

    def test_wedged_ends_when_the_projector_restarts(self):
        pj = self.start(time_scale=1)
        pj.fault("wedged")
        self.one(pj, kind="greeting", holder=True)
        pj.key("power")
        pj.event("advance", s=5)
        self.assertEqual(pj.get("power"), "standby")
        pj.key("power")
        pj.event("advance", s=10)
        pj.wait("power", "on", timeout_s=2)
        self.assertTrue(wait_for(lambda: pj.state()["faults"] == []))
        self.assertEqual(self.exchange(pj, b"%1POWR ?\r")["reply"], "%1POWR=1\\r")

    def test_greeting_delay_with_count(self):
        pj = self.start()
        fault = pj.fault("greeting_delay", ms=2000, count=1)
        first = self.exchange(pj, b"%1POWR ?\r")
        second = self.exchange(pj, b"%1POWR ?\r")
        self.assertEqual((first["greeting"], second["greeting"]), ("PJLINK 0 \\r", "PJLINK 0 \\r"))
        accepts = pj.entries(kind="accept")
        greetings = pj.entries(kind="greeting")
        self.assertGreaterEqual(greetings[0]["t_ms"] - accepts[0]["t_ms"], 1900)
        self.assertLess(greetings[1]["t_ms"] - accepts[1]["t_ms"], 1900)
        self.assertEqual(greetings[0]["fault"], faults.mark(fault))
        self.assertNotIn("fault", greetings[1])

    # --- reply_delay, lose_reply, reset_mid_reply -------------------------------------------------------------

    def test_reply_delay_after_action_with_match(self):
        pj = self.start()
        fault = pj.fault("reply_delay", ms=2000, match="INPT")
        self.assertEqual(self.exchange(pj, b"%1NAME ?\r")["reply"], "%1NAME=AWOL\\r")
        t = self.exchange(pj, b"%1INPT 32\r", reply_timeout=2)
        self.assertIn("INPT=OK", t["reply"])
        rx = pj.entries(kind="rx", cmd="INPT 32")[0]
        tx = pj.entries(kind="tx", conn=rx["conn"])[0]
        ex = [e for e in pj.entries(kind="exec", conn=rx["conn"]) if e["action"] == "source:hdmi2"][0]
        self.assertGreaterEqual(tx["t_ms"] - rx["t_ms"], 1900)
        self.assertLess(ex["t_ms"] - rx["t_ms"], 1900)  # the command ran on time
        self.assertEqual((rx["fault"], tx["fault"]), (faults.mark(fault),) * 2)
        self.assertNotIn("fault", pj.entries(kind="rx", cmd="NAME ?")[0])

    def test_reply_delay_before_action(self):
        pj = self.start()
        pj.fault("reply_delay", ms=2000, phase="before_action", count=1)
        t = self.exchange(pj, b"%1INPT 33\r", reply_timeout=2)
        self.assertIn("INPT=OK", t["reply"])
        rx = pj.entries(kind="rx")[0]
        ex = [e for e in pj.entries(kind="exec", conn=rx["conn"]) if e["action"] == "source:hdmi3"][0]
        self.assertGreaterEqual(ex["t_ms"] - rx["t_ms"], 1900)  # the whole command waited

    def test_reply_delay_on_k01_only(self):
        pj = self.start()
        pj.fault("reply_delay", server="k01", ms=2000, match="key_settings")
        self.assertEqual(self.exchange(pj, b"%1POWR ?\r")["reply"], "%1POWR=1\\r")
        k = self.k01(pj)
        k.write(b"k01sU007\r")
        self.assertEqual(k.read(1), b"k01y\r")
        k.write(b"k01sU008\r")
        self.assertEqual(k.read(2), b"k01y\r")
        rx = pj.entries(kind="rx", cmd="key_settings")[0]
        tx = [e for e in pj.entries(kind="tx", conn="k1") if e["seq"] > rx["seq"]][0]
        self.assertGreaterEqual(tx["t_ms"] - rx["t_ms"], 1900)
        self.assertEqual(tx["fault"], "reply_delay#1")

    def test_reply_delay_before_action_on_k01_with_match(self):
        pj = self.start()
        pj.fault("reply_delay", server="k01", ms=2000, phase="before_action", match="key_back")
        k = self.k01(pj)
        k.write(b"k01sU008\r")
        self.assertEqual(k.read(1), b"k01y\r")
        k.write(b"k01sU007\r")
        self.assertEqual(k.read(2), b"k01y\r")
        held = pj.entries(kind="rx", fault="reply_delay#1")
        self.assertEqual([e["bytes"] for e in held], ["k01sU007\\r"])

    # --- #16: an action is in the log when it runs, whatever happens to the reply -----------------------------

    def test_a_held_reply_does_not_hold_the_action(self):
        pj = self.start(time_scale=1, set={"timing.to_standby.ports_close_s": 5, "timing.to_standby.done_s": 5.5})
        pj.fault("reply_delay", server="k01", match="power_off", ms=8000)
        k = self.k01(pj)
        k.write(b"k01s`000\r")  # Power_Off: ACK first, then key 26, the ACK held 8 s
        self.assertIsNone(k.read(0.3))
        self.assertTrue(wait_for(lambda: pj.count(kind="exec", action="power:standby_key") == 1, 0.5))
        self.assertEqual(pj.count(kind="tx"), 0)
        self.assertEqual(pj.get("power"), "shutting_down")
        pj.event("advance", s=6)  # past ports_close (5 s: the connection is reset) and done (5.5 s)
        self.assertEqual(pj.get("power"), "standby")
        self.assertEqual(pj.count(kind="exec", action="power:standby_key"), 1)
        self.assertEqual(pj.count(kind="tx"), 0)  # cut at ports_close: the reply was never sent, never logged
        entries = pj.entries(conn="k1")
        kinds = [e["kind"] for e in entries]
        self.assertEqual(kinds[kinds.index("rx") + 1], "exec")
        seqs = [e["seq"] for e in pj.entries()]
        self.assertEqual(seqs, sorted(seqs))
        t_ms = [e["t_ms"] for e in entries]
        self.assertEqual(t_ms, sorted(t_ms))  # in time order

    def test_a_lost_reply_does_not_hold_the_action(self):
        pj = self.start(time_scale=1)
        pj.fault("lose_reply", server="pjlink", match="POWR", then="hold", hold_s=30)
        t = self.exchange(pj, b"%1POWR 0\r", reply_timeout=0.3)
        self.assertEqual((t["reply"], t["end"]), (None, "open"))  # still held
        self.assertEqual(pj.count(kind="exec", action="power:shutdown"), 1)
        self.assertEqual(pj.count(kind="tx"), 0)

    def test_a_reset_reply_logs_the_action_first(self):
        pj = self.start()
        pj.fault("reset_mid_reply", server="k01", count=1)
        k = self.k01(pj)
        k.write(b"k01sB024\r")
        self.assertEqual(k.read(1, until=b"never"), b"k0")
        self.assertTrue(wait_for(lambda: pj.count(kind="end", server="k01") == 1))
        kinds = [e["kind"] for e in pj.entries(conn="k1")]
        rx = kinds.index("rx")
        self.assertEqual(kinds[rx + 1], "exec")
        self.assertEqual(kinds[-2:], ["tx", "end"])

    def test_nothing_runs_or_is_logged_before_a_before_action_hold_ends(self):
        pj = self.start(time_scale=1)
        pj.fault("reply_delay", server="k01", match="key_settings", ms=3000, phase="before_action")
        k = self.k01(pj)
        k.write(b"k01sU008\r")
        self.assertIsNone(k.read(0.2))
        self.assertEqual(pj.count(kind="exec", server="k01"), 0)
        self.assertEqual(pj.get("foreground"), "livetv")
        pj.event("advance", s=3)
        self.assertEqual(pj.count(kind="exec", action="key:settings"), 1)
        self.assertEqual(k.read(1), b"k01y\r")

    def test_the_notification_of_a_held_input_goes_out_at_once(self):
        listener = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.addCleanup(listener.close)
        listener.bind((HOST, 0))
        pj = self.start(time_scale=1, notify=(HOST, listener.getsockname()[1]))
        pj.fault("reply_delay", server="k01", match="input_hdmi2", ms=8000)
        k = self.k01(pj)
        k.write(b"k01sB024\r")
        listener.settimeout(1)
        self.assertEqual(listener.recvfrom(100)[0], b"%2INPT=32\r")
        self.assertIsNone(k.read(0.1))  # the ACK still held
        actions = [e["action"] for e in pj.entries(kind="exec", conn="k1")]
        self.assertIn("source:hdmi2", actions)
        self.assertIn("notify:%2INPT=32", actions)

    def test_lose_reply_pjlink(self):
        pj = self.start()
        for then, end in (("fin", "fin"), ("rst", "rst"), ("hold", "fin")):
            with self.subTest(then=then):
                mark = pj.mark(then)
                pj.fault("lose_reply", server="pjlink", count=1, then=then, hold_s=2)
                t = self.exchange(pj, b"%1INPT 34\r", reply_timeout=2)
                self.assertIsNone(t["reply"])
                self.assertEqual(t["end"], end)
                self.assertTrue(wait_for(lambda m=mark: pj.count(kind="end", since=m) == 1))
                self.assertEqual(pj.count(kind="exec", action="source:av", since=mark), 1)  # the command ran
                if then == "hold":
                    rx = pj.entries(kind="rx", since=mark)[0]
                    ended = pj.entries(kind="end", since=mark)[0]
                    self.assertGreaterEqual(ended["t_ms"] - rx["t_ms"], 1900)
                pj.set("source", "hdmi1")

    def test_lose_reply_k01(self):
        pj = self.start()
        pj.fault("lose_reply", server="k01", count=1)  # then: keep
        k = self.k01(pj)
        k.write(b"k01sU008\r")
        self.assertIsNone(k.read(0.3))
        k.write(b"k01sU007\r")
        self.assertEqual(k.read(1), b"k01y\r")  # the connection stayed
        for then in ("fin", "rst"):
            with self.subTest(then=then):
                pj.fault("lose_reply", server="k01", count=1, then=then)
                k2 = self.k01(pj)
                k2.write(b"k01sU008\r")
                self.assertEqual(k2.read(1), b"")
                self.assertEqual(k2.end, then)

    def test_reset_mid_reply(self):
        pj = self.start()
        pj.fault("reset_mid_reply", server="pjlink", count=1)
        t = self.exchange(pj, b"%1NAME ?\r")
        self.assertEqual((t["reply"], t["end"]), ("%1NAME", "rst"))  # half of %1NAME=AWOL\r
        pj.fault("reset_mid_reply", server="k01", bytes=3)
        k = self.k01(pj)
        k.write(b"k01sU008\r")
        self.assertEqual(k.read(1, until=b"never"), b"k01")
        self.assertEqual(k.read(1), b"")
        self.assertEqual(k.end, "rst")
        self.assertEqual(self.one(pj, kind="end", server="k01")["fault"], "reset_mid_reply#2")

    # --- boot_silent, boot_hang, slow_boot, ui_busy ------------------------------------------------------------

    def resume_to(self, pj, until_s):
        pj.key("power")
        pj.event("advance", s=until_s)

    def test_boot_silent_then_serve(self):
        pj = self.start(time_scale=1, start="standby")
        fault = pj.fault("boot_silent", server="pjlink", s=3, count=1)
        self.resume_to(pj, 4.5)  # resume: the model serves from 4 s
        self.assertEqual(pj.get("ports.pjlink"), "serve")
        self.assertEqual(pj.applied_ports(), {"pjlink": "backlog", "k01": "serve"})
        client = self.raw(pj)
        self.assertIsNone(read(client, 0.2))
        pj.event("advance", s=3)
        pj.pump()
        self.assertEqual(pj.applied_ports()["pjlink"], "serve")
        self.assertEqual(read(client, 1), b"PJLINK 0 \r")  # served in order
        modes = pj.entries(kind="mode", server="pjlink", fault=faults.mark(fault))
        self.assertTrue(modes)
        self.assertTrue(wait_for(lambda: pj.state()["faults"] == []))

    def test_boot_silent_then_reset(self):
        pj = self.start(time_scale=1, start="standby")
        pj.fault("boot_silent", s=3, then="reset")
        self.resume_to(pj, 4.5)
        self.assertEqual(pj.applied_ports(), {"pjlink": "backlog", "k01": "backlog"})
        client = self.raw(pj, "k01")
        pj.event("advance", s=3)
        pj.pump()
        self.assertEqual(read(client, 1), "rst")
        self.assertEqual(pj.applied_ports(), {"pjlink": "serve", "k01": "serve"})

    def test_boot_hang(self):
        pj = self.start(time_scale=1, start="standby")
        pj.fault("boot_hang")
        self.resume_to(pj, 20)
        self.assertEqual(pj.get("power"), "booting")
        self.assertEqual(pj.applied_ports(), {"pjlink": "refused", "k01": "refused"})
        self.assertEqual(self.exchange(pj, b"%1POWR ?\r")["connect"], "refused")

    def test_slow_boot(self):
        pj = self.start(time_scale=1, start="standby")
        pj.fault("slow_boot", factor=3)
        self.resume_to(pj, 5)  # unslowed, the boot would be over
        self.assertEqual(pj.get("power"), "booting")
        pj.event("advance", s=12)
        self.assertEqual(pj.get("power"), "on")

    def test_ui_busy(self):
        pj = self.start()
        pj.fault("ui_busy", ms=2000, count=1)
        t = self.exchange(pj, b"%2RCNC 7\r", reply_timeout=2)
        self.assertTrue(t["reply"].startswith("%2RCNC=OK"))
        rx = pj.entries(kind="rx")[0]
        tx = pj.entries(kind="tx")[0]
        self.assertGreaterEqual(tx["t_ms"] - rx["t_ms"], 1900)
        pj.clear_faults("ui_busy")

    # --- hung, refuse, blackhole, k01_close -------------------------------------------------------------------

    def test_hung(self):
        pj = self.start()
        k = self.k01(pj)
        fault = pj.fault("hung")
        self.assertEqual(pj.applied_ports(), {"pjlink": "backlog", "k01": "backlog"})
        client = self.raw(pj)
        self.assertIsNone(read(client, 0.2))
        k.write(b"k01sU008\r")
        self.assertIsNone(k.read(0.2))
        modes = pj.entries(kind="mode", fault=faults.mark(fault))
        self.assertEqual(len(modes), 2)
        pj.clear_faults("hung")
        self.assertEqual(read(client, 1), b"PJLINK 0 \r")
        self.assertEqual(k.read(1), b"k01y\r")

    def test_refuse(self):
        pj = self.start()
        k = self.k01(pj)
        pj.fault("refuse", server="k01")
        self.assertEqual(k.read(1), b"")
        self.assertEqual(k.end, "rst")
        self.assertEqual(pj.applied_ports(), {"pjlink": "serve", "k01": "refused"})
        with self.assertRaises(ConnectionRefusedError):
            wire.K01Conn(HOST, pj.ports["k01"])
        pj.clear_faults()
        self.k01(pj).write(b"k01sU008\r")

    @unittest.skipUnless(SILENT, "a full accept queue does not make this kernel drop SYNs")
    def test_blackhole(self):
        pj = self.start()
        k = self.k01(pj)
        pj.fault("blackhole", server="pjlink")
        self.assertEqual(pj.applied_ports(), {"pjlink": "silent", "k01": "serve"})
        t = self.exchange(pj, b"%1POWR ?\r", connect_timeout=0.3)
        self.assertEqual(t["connect"], "silent")
        k.write(b"k01sU008\r")
        self.assertEqual(k.read(1), b"k01y\r")
        pj.clear_faults("blackhole")
        self.assertEqual(self.exchange(pj, b"%1POWR ?\r")["reply"], "%1POWR=1\\r")

    def test_k01_close(self):
        pj = self.start()
        a, b = self.k01(pj), self.k01(pj)
        a.write(b"k01sU008\r")
        self.assertEqual(a.read(1), b"k01y\r")
        self.assertTrue(wait_for(lambda: pj.count(kind="accept", server="k01") == 2))
        fault = pj.fault("k01_close")
        for k in (a, b):
            self.assertEqual(k.read(1), b"")
            self.assertEqual(k.end, "fin")
        ends = pj.entries(kind="end", server="k01")
        self.assertEqual([e["fault"] for e in ends], [faults.mark(fault)] * 2)
        self.assertEqual(pj.state()["faults"], [])
        self.k01(pj).write(b"k01sU008\r")

    # --- udp_drop, wol_ignore (their own files test them in depth) --------------------------------------------

    def test_udp_drop_and_wol_ignore(self):
        pj = self.start(start="standby", set={"switches.udp.srch_reply_to": "source"})
        pj.fault("wol_ignore")
        wire.send_magic(HOST, pj.ports["wol"][0], MAC)
        entry = self.one(pj, kind="wol")
        self.assertEqual((entry["verdict"], entry["fault"]), ("ignored", "wol_ignore#1"))
        pj.set("power", "on")
        pj.fault("udp_drop", what="ackn", count=1)
        self.assertEqual(wire.udp_exchange(HOST, pj.ports["udp"], b"%2SRCH\r", timeout=0.2), [])
        self.assertEqual(len(wire.udp_exchange(HOST, pj.ports["udp"], b"%2SRCH\r", timeout=1, count=1)), 1)

    # --- the control side ------------------------------------------------------------------------------------

    def test_faults_in_state_and_clearing(self):
        pj = self.start()
        pj.fault("hung", server="k01")
        pj.fault("reply_delay", ms=10, count=3, match="POWR")
        pj.fault("ui_busy", ms=10)
        kinds = [f["kind"] for f in pj.state()["faults"]]
        self.assertEqual(kinds, ["hung", "reply_delay", "ui_busy"])
        self.assertEqual(pj.clear_faults("hung"), 1)
        self.assertEqual(pj.applied_ports()["k01"], "serve")
        self.assertEqual(pj.clear_faults(), 2)
        self.assertEqual(pj.state()["faults"], [])
        added = pj.entries(kind="fault", server="control")
        self.assertEqual(len(added), 2)
        with self.assertRaises(ValueError):
            pj.fault("hung", server="udp")


if __name__ == "__main__":
    unittest.main()

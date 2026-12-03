"""Unit tests for tools/fakepj/wol.py and the Wake-on-LAN path of tools/fakepj/server.py (docs/fake-projector-design.md
§4, §9.3): the parser, a magic packet to the listener from standby starting the resume, another MAC and other bytes,
the menu's Wake-on-LAN switch with and without the 4660 app's re-arm, several listener ports, a burst starting one
boot, and the wol_ignore fault.

Everything binds 127.0.0.1 on ports the system picks. Placeholders only: MAC 00:00:5e:00:53:01 (and :02).

Run: python3 -m unittest discover -s tools/tests -p test_fakepj_wol.py -v
"""

import os
import sys
import time
import unittest

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)

from fakepj import server, wire, wol  # noqa: E402

HOST = "127.0.0.1"
MAC = "00:00:5e:00:53:01"
OTHER = "00:00:5e:00:53:02"


def wait_for(predicate, timeout=2.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return True
        time.sleep(0.005)
    return predicate()


class ParserTest(unittest.TestCase):
    def test_magic_packet(self):
        packet = wire.magic_packet(MAC)
        self.assertEqual(len(packet), 102)
        self.assertEqual(packet[:6], b"\xff" * 6)
        self.assertEqual(packet[6:12], bytes.fromhex("00005e005301"))
        self.assertEqual(packet, wol.magic_packet("00-00-5E-00-53-01"))

    def test_mac_forms(self):
        raw = bytes.fromhex("00005e005301")
        for text in (MAC, MAC.upper(), "00-00-5e-00-53-01", "0000.5e00.5301", "00005e005301", raw):
            self.assertEqual(wol.parse_mac(text), raw)
        self.assertEqual(wol.format_mac(raw), MAC)
        self.assertEqual(wol.format_mac(raw, upper=True), MAC.upper())
        with self.assertRaises(ValueError):
            wol.parse_mac("00:00:5e:00:53")

    def test_find_and_classify(self):
        packet = wol.magic_packet(MAC)
        self.assertEqual(wol.find_magic(packet), [wol.parse_mac(MAC)])
        self.assertEqual(wol.classify(b"\x00" * 7 + packet + b"secure", MAC), "magic")  # embedded, SecureOn tail
        self.assertEqual(wol.classify(b"\xff" + packet, MAC), "magic")  # seven FF bytes: the sync starts at one
        self.assertEqual(wol.classify(wol.magic_packet(OTHER), MAC), "other_mac")
        self.assertEqual(wol.classify(packet[:-1], MAC), "not_magic")
        self.assertEqual(wol.classify(b"hello", MAC), "not_magic")


class WolServerTest(unittest.TestCase):
    def start(self, **options):
        options.setdefault("time_scale", 10)
        pj = server.start(**dict({"profile": "round_timing"}, **options))
        self.addCleanup(pj.stop)
        return pj

    def send(self, pj, data=None, index=0):
        before = pj.count(kind="wol")
        port = pj.ports["wol"][index]
        if data is None:
            wire.send_magic(HOST, port, MAC)
        else:
            wire.udp_exchange(HOST, port, data, timeout=0)
        self.assertTrue(wait_for(lambda: pj.count(kind="wol") == before + 1))
        return pj.entries(kind="wol")[-1]

    def test_magic_packet_from_standby_starts_the_resume(self):
        pj = self.start(start="standby")
        entry = self.send(pj)
        self.assertEqual(entry["verdict"], "woke")
        self.assertEqual(entry["conn"], "w1")
        self.assertIn(MAC, entry["note"])
        self.assertEqual(pj.get("power"), "booting")
        execs = pj.entries(kind="exec", server="wol")
        self.assertTrue(execs)
        self.assertTrue(all(e["conn"] == "w1" for e in execs))
        pj.wait("power", "on", timeout_s=3)

    def test_another_mac_and_other_bytes(self):
        pj = self.start(start="standby")
        self.assertEqual(self.send(pj, wol.magic_packet(OTHER))["verdict"], "other_mac")
        self.assertEqual(self.send(pj, b"not a magic packet")["verdict"], "not_magic")
        self.assertEqual(pj.get("power"), "standby")

    def test_secure_on_tail_is_ignored(self):
        pj = self.start(start="standby")
        self.assertEqual(self.send(pj, wol.magic_packet(MAC) + b"\x01\x02\x03\x04\x05\x06")["verdict"], "woke")

    def test_already_on(self):
        pj = self.start()
        entry = self.send(pj)
        self.assertEqual(entry["verdict"], "ignored")
        self.assertIn("already on", entry["note"])

    def test_menu_off_with_the_rearm(self):
        pj = self.start(time_scale=1)
        pj.set("settings.wol", False)
        self.assertFalse(pj.get("wol_armed"))
        pj.event("connectivity_change", down_s=1)
        pj.event("advance", s=2)  # the network comes up: the 4660 app re-arms (ST3)
        self.assertTrue(pj.get("wol_armed"))
        pj.key("power")
        pj.event("advance", s=5)
        self.assertEqual(pj.get("power"), "standby")
        self.assertEqual(self.send(pj)["verdict"], "woke")

    def test_menu_off_without_the_rearm(self):
        pj = self.start(time_scale=1, set={"switches.wol.rearm_at_network_up": False})
        pj.set("settings.wol", False)
        pj.event("connectivity_change", down_s=1)
        pj.event("advance", s=2)
        self.assertFalse(pj.get("wol_armed"))
        pj.key("power")
        pj.event("advance", s=5)
        entry = self.send(pj)
        self.assertEqual(entry["verdict"], "ignored")
        self.assertIn("not armed", entry["note"])
        self.assertEqual(pj.get("power"), "standby")

    def test_several_ports(self):
        pj = self.start(start="standby", wol_ports=[0, 0])
        ports = pj.ports["wol"]
        self.assertEqual(len(ports), 2)
        self.assertNotEqual(ports[0], ports[1])
        first = self.send(pj, index=1)
        second = self.send(pj, index=0)
        self.assertEqual(first["verdict"], "woke")
        self.assertIn("port %d" % ports[1], first["note"])
        self.assertEqual(second["verdict"], "ignored")
        self.assertIn("port %d" % ports[0], second["note"])

    def test_a_burst_starts_one_boot(self):
        pj = self.start(start="standby")
        port = pj.ports["wol"][0]
        for _ in range(5):
            wire.send_magic(HOST, port, MAC)
        self.assertTrue(wait_for(lambda: pj.count(kind="wol") == 5))
        verdicts = [e["verdict"] for e in pj.entries(kind="wol")]
        self.assertEqual(verdicts.count("woke"), 1)
        self.assertEqual(verdicts.count("ignored"), 4)
        self.assertTrue(all("in a transition" in e["note"] for e in pj.entries(kind="wol", verdict="ignored")))
        boots = [e for e in pj.entries(kind="transition") if "boot" in e.get("note", "")]
        self.assertTrue(boots)

    def test_wol_ignore_fault(self):
        pj = self.start(start="standby")
        fault = pj.fault("wol_ignore", count=2)
        self.assertEqual(self.send(pj, wol.magic_packet(OTHER))["verdict"], "other_mac")  # not for the MAC: no use
        for _ in range(2):
            entry = self.send(pj)
            self.assertEqual((entry["verdict"], entry["fault"]), ("ignored", "wol_ignore#%d" % fault["id"]))
        self.assertEqual(pj.get("power"), "standby")
        self.assertEqual(self.send(pj)["verdict"], "woke")
        self.assertEqual(pj.state()["faults"], [])


if __name__ == "__main__":
    unittest.main()

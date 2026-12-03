"""Unit tests for UDP 4352 of the fake projector (tools/fakepj/pjlink.py UdpServer and tools/fakepj/server.py;
docs/fake-projector-design.md §2.6, §9.3; docs/research/08-firmware-reread.md R2.4): search replies with each
switch (where they go, the MAC's case, the delay), datagrams ignored or dropped, notifications to a test socket at a
cold boot, a resume, a link-up and source changes by each channel, the notification's source port, the udp_drop
fault, and that nothing is ever sent off loopback. The payloads are the model's: a reference model on a manual clock
says what a search reply must be, and every `notify:` action the server logs must arrive as one datagram.

Everything binds 127.0.0.1 on ports the system picks. A search reply the firmware sends to port 4352 of the sender
goes, in these tests, to a test socket (the server's search_reply_port), since port 4352 is not ours to bind.

Run: python3 -m unittest discover -s tools/tests -p test_fakepj_udp.py -v
"""

import os
import select
import socket
import sys
import time
import unittest

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)

from fakepj import model, server, wire  # noqa: E402

HOST = "127.0.0.1"
SRCH = b"%2SRCH\r"


def wait_for(predicate, timeout=2.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return True
        time.sleep(0.005)
    return predicate()


class Receiver:
    """A loopback UDP socket that collects what arrives."""

    def __init__(self):
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.bind((HOST, 0))
        self.port = self.sock.getsockname()[1]
        self.got = []

    def take(self, n=1, timeout=1.0):
        """Wait until n datagrams arrived in all (or `timeout`); every one so far, as (data, (host, port))."""
        deadline = time.monotonic() + timeout
        while len(self.got) < n:
            left = deadline - time.monotonic()
            if left <= 0:
                break
            readable, _, _ = select.select([self.sock], [], [], left)
            if readable:
                data, src = self.sock.recvfrom(65535)
                self.got.append((data, src[:2]))
        return list(self.got)

    def payloads(self, n=0, timeout=0.3):
        return [data for data, _ in self.take(n, timeout)]

    def close(self):
        self.sock.close()


def search_reply(overrides=None, src=(HOST, 40000)):
    """What a reference model answers to a search."""
    ref = model.Projector("ltv3500pro", model.ManualClock(), overrides=overrides)
    replies = ref.udp_in(SRCH, src)
    return replies[0] if replies else None


class UdpTest(unittest.TestCase):
    def start(self, **options):
        options.setdefault("time_scale", 10)
        pj = server.start(**options)
        self.addCleanup(pj.stop)
        return pj

    def receiver(self):
        r = Receiver()
        self.addCleanup(r.close)
        return r

    def notified(self, pj):
        """The notification payloads the model queued (its notify: actions), with their CR."""
        return [e["action"][len("notify:") :].encode("latin-1") + b"\r" for e in pj.entries(kind="exec")
                if e["action"].startswith("notify:")]  # fmt: skip

    # --- PU2, PU3, PU1 ----------------------------------------------------------------------------------------

    def test_search_reply_to_the_source_port(self):
        overrides = {"switches.udp.srch_reply_to": "source"}
        pj = self.start(set=overrides)
        got = wire.udp_exchange(HOST, pj.ports["udp"], SRCH, timeout=1, count=1)
        self.assertEqual(len(got), 1)
        data, src = got[0]
        self.assertEqual(data, search_reply(overrides)[1])
        self.assertEqual(src, (HOST, pj.ports["udp"]))  # from the server's own socket
        self.assertTrue(wait_for(lambda: pj.count(kind="datagram_out") == 1))
        self.assertEqual(pj.entries(kind="datagram_in")[0]["bytes"], "%2SRCH\\r")

    def test_search_reply_to_port_4352_of_the_sender(self):
        overrides = {"switches.udp.srch_reply_to": "4352"}
        listener = self.receiver()
        pj = self.start(set=overrides, search_reply_port=listener.port)
        dest, payload, _ = search_reply(overrides)
        self.assertEqual(dest[1], 4352)  # the firmware's port; the test's socket stands in for it
        sender = wire.udp_exchange(HOST, pj.ports["udp"], SRCH, timeout=0.2)
        self.assertEqual(sender, [])
        self.assertEqual(listener.payloads(1, 1), [payload])
        self.assertEqual(pj.entries(kind="datagram_out")[0]["peer"], "%s:%d" % (HOST, listener.port))

    def test_default_search_reply_goes_to_4352(self):
        pj = self.start()
        dest, payload, _ = search_reply()
        sender = wire.udp_exchange(HOST, pj.ports["udp"], SRCH, timeout=0.2)
        self.assertEqual(sender, [])  # not to the sender's port (08 R2.4)
        self.assertTrue(wait_for(lambda: pj.count(kind="datagram_out") == 1))
        out = pj.entries(kind="datagram_out")[0]
        self.assertEqual((out["peer"], out["bytes"]), ("%s:%d" % (HOST, dest[1]), wire.escape(payload)))

    def test_mac_case_both_ways(self):
        for case in ("lower", "upper"):
            with self.subTest(case=case):
                overrides = {"switches.udp.mac_case": case, "switches.udp.srch_reply_to": "source"}
                pj = self.start(set=overrides)
                got = wire.udp_exchange(HOST, pj.ports["udp"], SRCH, timeout=1, count=1)
                payload = search_reply(overrides)[1]
                self.assertEqual(got[0][0], payload)
                mac = "00:00:5e:00:53:01"
                self.assertIn((mac.upper() if case == "upper" else mac).encode(), payload)

    def test_search_delay(self):
        overrides = {"switches.udp.srch_reply_to": "source", "switches.udp.srch_delay_ms": 2000}  # 0.2 s here
        pj = self.start(set=overrides)
        got = wire.udp_exchange(HOST, pj.ports["udp"], SRCH, timeout=2, count=1)
        self.assertEqual(len(got), 1)
        t_in = pj.entries(kind="datagram_in")[0]["t_ms"]
        t_out = pj.entries(kind="datagram_out")[0]["t_ms"]
        self.assertGreaterEqual(t_out - t_in, 1900)

    def test_anything_else_is_ignored(self):
        pj = self.start(set={"switches.udp.srch_reply_to": "source"})
        self.assertEqual(wire.udp_exchange(HOST, pj.ports["udp"], b"%2XXXX\r", timeout=0.2), [])
        self.assertEqual(pj.count(kind="datagram_in"), 1)
        self.assertEqual(pj.count(kind="datagram_out"), 0)

    def test_nothing_in_standby_or_with_pjlink_off(self):
        pj = self.start(start="standby", set={"switches.udp.srch_reply_to": "source"})
        self.assertEqual(wire.udp_exchange(HOST, pj.ports["udp"], SRCH, timeout=0.2), [])
        self.assertTrue(wait_for(lambda: pj.count(kind="datagram_in") == 2))
        self.assertIn("does not answer", pj.entries(kind="datagram_in")[-1]["note"])
        pj2 = self.start(set={"switches.udp.srch_reply_to": "source", "settings.pjlink": False})
        self.assertEqual(wire.udp_exchange(HOST, pj2.ports["udp"], SRCH, timeout=0.2), [])

    # --- PU4, PU5, PU6 ----------------------------------------------------------------------------------------

    def test_notifications_at_a_cold_boot(self):
        r = self.receiver()
        pj = self.start(time_scale=1, start="off", notify=(HOST, r.port))
        pj.key("power")  # PW5: a cold boot
        pj.event("advance", s=60)
        pj.wait("power", "on", timeout_s=2)
        want = self.notified(pj)
        self.assertTrue(want, "the model queued no notification at network-up")
        self.assertTrue(any(p.startswith(b"%2LKUP=") for p in want))
        self.assertEqual(sorted(r.payloads(len(want), 1)), sorted(want))

    def test_notifications_at_a_resume(self):
        r = self.receiver()
        pj = self.start(time_scale=1, start="standby", notify=(HOST, r.port))
        pj.key("power")  # PW4
        pj.event("advance", s=10)
        pj.wait("power", "on", timeout_s=2)
        want = self.notified(pj)
        self.assertEqual(sorted(r.payloads(len(want), 1)), sorted(want))
        self.assertEqual(len(r.payloads()), len(want))

    def test_notifications_at_link_up(self):
        r = self.receiver()
        pj = self.start(time_scale=1, notify=(HOST, r.port))
        mark = pj.mark("link")
        pj.event("connectivity_change", down_s=1)
        pj.event("advance", s=2)
        self.assertTrue(wait_for(lambda: pj.count(kind="datagram_out", since=mark) >= 1))
        want = [e["action"][7:].encode() + b"\r" for e in pj.entries(kind="exec", since=mark)
                if e["action"].startswith("notify:")]  # fmt: skip
        self.assertTrue(any(p.startswith(b"%2LKUP=") for p in want))
        self.assertEqual(sorted(r.payloads(len(want), 1)), sorted(want))

    def test_notifications_on_source_changes_by_each_channel(self):
        r = self.receiver()
        pj = self.start(notify=(HOST, r.port))
        wire.pjlink_exchange(HOST, pj.ports["pjlink"], b"%1INPT 32\r")
        self.assertEqual(r.payloads(1, 1)[-1:], [b"%2INPT=32\r"])
        with wire.K01Conn(HOST, pj.ports["k01"]) as k:
            k.write(b"k01sB034\r")
            self.assertEqual(k.read(1), b"k01y\r")
        self.assertEqual(r.payloads(2, 1)[-1:], [b"%2INPT=33\r"])
        pj.key("pick_av")
        self.assertEqual(r.payloads(3, 1)[-1:], [b"%2INPT=34\r"])
        self.assertEqual(r.payloads(), self.notified(pj))
        channels = [e["channel"] for e in pj.entries(kind="exec") if e["action"].startswith("notify:")]
        self.assertEqual(channels, ["pjlink", "k01", "remote"])

    def test_notification_source_port(self):
        for source in ("ephemeral", "4352"):
            with self.subTest(source=source):
                r = self.receiver()
                pj = self.start(notify=(HOST, r.port), set={"switches.udp.notify_from": source})
                pj.key("pick_hdmi2")
                got = r.take(1, 1)
                self.assertEqual(len(got), 1)
                port = got[0][1][1]
                if source == "4352":
                    self.assertEqual(port, pj.ports["udp"])
                else:
                    self.assertNotEqual(port, pj.ports["udp"])

    def test_udp_drop(self):
        r = self.receiver()
        pj = self.start(notify=(HOST, r.port), set={"switches.udp.srch_reply_to": "source"})
        fault = pj.fault("udp_drop", count=1)  # what: notify
        pj.key("pick_hdmi2")
        pj.key("pick_hdmi3")
        self.assertEqual(r.payloads(2, 0.5), [b"%2INPT=33\r"])
        dropped = [e for e in pj.entries(kind="fault", server="udp") if e["note"].startswith("dropped")]
        self.assertEqual([(e["bytes"], e["fault"]) for e in dropped], [("%2INPT=32\\r", "udp_drop#%d" % fault["id"])])
        self.assertEqual(len(wire.udp_exchange(HOST, pj.ports["udp"], SRCH, timeout=1, count=1)), 1)
        pj.fault("udp_drop", what="ackn")
        self.assertEqual(wire.udp_exchange(HOST, pj.ports["udp"], SRCH, timeout=0.2), [])
        pj.key("pick_av")
        self.assertEqual(r.payloads(2, 1)[-1], b"%2INPT=34\r")
        pj.fault("udp_drop", what="all")
        pj.key("pick_hdmi1")
        self.assertEqual(len(r.payloads(3, 0.3)), 2)
        self.assertEqual(pj.clear_faults("udp_drop"), 2)
        self.assertEqual(len(wire.udp_exchange(HOST, pj.ports["udp"], SRCH, timeout=1, count=1)), 1)

    def test_nothing_leaves_loopback(self):
        pj = self.start()
        pj.set("settings.notify_ip", "10.0.2.10")
        pj.key("pick_hdmi2")
        self.assertTrue(wait_for(lambda: pj.count(kind="fault", server="udp") == 1))
        self.assertIn("not loopback", pj.entries(kind="fault", server="udp")[0]["note"])
        self.assertEqual(pj.count(kind="datagram_out"), 0)


if __name__ == "__main__":
    unittest.main()

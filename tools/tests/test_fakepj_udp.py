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
        pj = server.start(**dict({"profile": "round_timing"}, **options))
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
        self.assertTrue(wait_for(lambda: pj.count(kind="datagram_out") == 1))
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
        self.assertTrue(wait_for(lambda: pj.count(kind="datagram_out") == 1))  # the log follows the send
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

    # --- 2026-12-03: PU7 (the filtered network, the delay's range), PW13 (the address event), the redirect --------

    def test_pu7_a_filtered_broadcast_search_is_not_answered_and_a_unicast_one_is(self):
        pj = self.start(set={"switches.udp.srch_reply_to": "source", "switches.udp.srch_filtered": True})
        self.assertEqual(len(wire.udp_exchange(HOST, pj.ports["udp"], SRCH, timeout=1, count=1)), 1)
        # the server thread sends the reply and then logs it: the client has the reply before the log has the entry
        self.assertTrue(wait_for(lambda: pj.count(kind="datagram_out") == 1), "the unicast answer is logged")
        pj.udp_datagram(
            SRCH, (HOST, 40000), broadcast=True
        )  # a loopback socket cannot see a broadcast: the bridge says
        self.assertEqual(pj.count(kind="datagram_in"), 1, "it never arrived: no trace in the log")
        self.assertEqual(pj.count(kind="datagram_out"), 1, "the broadcast got no answer")
        pj.set_profile(set={"udp.srch_filtered": False})
        sink = self.receiver()
        pj.udp_datagram(SRCH, (HOST, sink.port), broadcast=True)
        self.assertEqual(sink.payloads(1, 1), [search_reply({"switches.udp.srch_reply_to": "source"})[1]])

    def test_pu7_a_range_for_the_search_delay_is_drawn_per_search_on_the_fake_clock(self):
        sink = self.receiver()
        pj = self.start(set={"switches.udp.srch_reply_to": "source", "switches.udp.srch_delay_ms": [200, 400]},
                        time_scale=1)  # fmt: skip
        started = time.monotonic()
        pj.udp_datagram(SRCH, (HOST, sink.port))
        pj.udp_datagram(SRCH, (HOST, sink.port))
        self.assertEqual(len(sink.payloads(2, 2)), 2)
        self.assertGreaterEqual(time.monotonic() - started, 0.19)
        self.assertLess(time.monotonic() - started, 3.0, "a delay of the range, not a stuck one")

    def test_a_search_reply_redirect_may_be_a_function_of_the_source(self):
        mine, other = self.receiver(), self.receiver()
        seen = []

        def redirect(src):
            seen.append(src)
            return {mine.port: other.port}.get(src[1])  # None: not a source it knows

        pj = self.start(search_reply_port=redirect)  # the firmware's reply to port 4352 of the sender
        pj.udp_datagram(SRCH, (HOST, mine.port))
        self.assertEqual(other.payloads(1, 1), [search_reply()[1]])
        self.assertEqual(seen, [(HOST, mine.port)])
        self.assertEqual(pj.entries(kind="datagram_out")[0]["peer"], "%s:%d" % (HOST, other.port))

    def test_a_redirect_that_answers_zero_loses_the_reply_and_none_leaves_it_alone(self):
        sink = self.receiver()
        pj = self.start(search_reply_port=lambda src: 0)
        pj.udp_datagram(SRCH, (HOST, sink.port))
        self.assertEqual(sink.payloads(1, 0.3), [])
        # A reply that was not sent is no `datagram_out` (what the projector sent): it is a fault entry
        self.assertTrue(any("not sent" in e["note"] for e in pj.entries(kind="fault")))
        self.assertEqual(pj.count(kind="datagram_out"), 0, "an unsent reply is not counted as a sent one")
        pj.search_reply_port = lambda src: None  # the reply goes where the model sent it: port 4352 of the sender
        pj.udp_datagram(SRCH, (HOST, sink.port))
        self.assertTrue(wait_for(lambda: len(pj.entries(kind="datagram_out")) == 1))
        self.assertEqual(pj.entries(kind="datagram_out")[-1]["peer"], "%s:4352" % HOST)

    def test_pw13_the_address_event_notifies_from_the_new_address_after_the_outage(self):
        r = self.receiver()
        pj = self.start(notify=(HOST, r.port), time_scale=20)
        moved = []
        pj.address_hook = lambda host, keep=(), dry_run=False: moved.append((host, keep, dry_run))
        pj.event("address", host="10.0.2.161", down_s=40)  # 2 s on this clock: the ports are silent till then
        self.assertEqual(
            moved,
            [("10.0.2.161", (), True), ("10.0.2.161", (), False)],
            "the controller's hook checks the move, then moves the bridge's routes, first (no other address to keep)",
        )
        self.assertEqual(pj.host, "10.0.2.161")
        self.assertEqual(pj.state()["host"], "10.0.2.161")
        self.assertEqual(pj.applied_ports(), {"pjlink": "silent", "k01": "silent"})
        self.assertEqual(r.payloads(1, 10), [("%2LKUP=00:00:5E:00:53:01\r").encode()])
        self.assertEqual(self.notified(pj)[-1], b"%2LKUP=00:00:5E:00:53:01\r")
        self.assertEqual(pj.applied_ports(), {"pjlink": "serve", "k01": "serve"})

    def test_pu8_inject_logs_one_control_entry_hands_the_datagram_to_the_hook_and_takes_no_part(self):
        pj = self.start(notify=(HOST, self.receiver().port))
        got = []
        pj.inject_hook = lambda *args: got.append(args) or 2
        self.assertEqual(pj.inject("10.0.2.162", b"%2LKUP=00:00:5E:00:53:01\r"), 2)
        self.assertEqual(pj.inject("10.0.2.162", "%2ACKN=00:00:5E:00:53:01", 40001, port=5000, session="s1"), 2)
        self.assertEqual(
            got,
            [
                ("10.0.2.162", b"%2LKUP=00:00:5E:00:53:01\r", 4352, 4352, None),
                ("10.0.2.162", b"%2ACKN=00:00:5E:00:53:01", 5000, 40001, "s1"),
            ],
        )
        # PU8: the projector counts no notification, changes no state and logs one `control` entry, as the Lua twin
        # does; a `datagram_out` entry would be counted as a datagram the projector sent.
        entries = [e for e in pj.entries(kind="control") if e["note"].startswith("inject from ")]
        self.assertEqual([e["peer"] for e in entries], ["10.0.2.162:4352", "10.0.2.162:40001"])
        self.assertEqual(entries[0]["bytes"], "%2LKUP=00:00:5E:00:53:01\\r")
        self.assertEqual(entries[0]["note"], "inject from 10.0.2.162: %2LKUP=00:00:5E:00:53:01\\r (to 2 session(s))")
        self.assertEqual({e["server"] for e in entries}, {"control"})
        self.assertEqual(pj.count(kind="datagram_out"), 0, "nothing the projector sent")
        self.assertEqual(pj.count(kind="exec"), 0, "the projector took no part in it")
        self.assertEqual(self.notified(pj), [], "and counted no notification")
        pj.inject_hook = None
        self.assertEqual(pj.inject("10.0.2.162", b"x"), 0, "no bridge: nobody hears it")
        # A label is an address in text: a number or a boolean is not one, though ipaddress would take it
        for bad in (("a name", b"x"), ("10.0.2.162", "\u20ac"), (5, b"x"), (True, b"x"), (2130706433, b"x"),
                    (None, b"x"), (b"10.0.2.162", b"x")):  # fmt: skip
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                pj.inject(*bad)

    def test_pw13_a_host_alone_moves_instantly_and_silently(self):
        r = self.receiver()
        pj = self.start(notify=(HOST, r.port))
        pj.event("address", host="10.0.2.161")
        self.assertEqual(pj.applied_ports(), {"pjlink": "serve", "k01": "serve"})
        self.assertEqual(r.payloads(1, 0.3), [])
        self.assertEqual((pj.host, pj.state()["hosts"]), ("10.0.2.161", ["10.0.2.161"]))

    def test_pw13_notify_false_and_the_switch_off_send_nothing(self):
        r = self.receiver()
        pj = self.start(notify=(HOST, r.port), time_scale=20)
        pj.event("address", host="10.0.2.161", down_s=1, notify=False)
        self.assertEqual(r.payloads(1, 0.5), [])
        pj.set_profile(set={"udp.lkup_on_address_change": False})
        pj.event("address", host="10.0.2.162", down_s=1)
        self.assertEqual(r.payloads(1, 0.5), [])
        pj.set_profile(set={"udp.lkup_on_address_change": True})
        pj.event("address", host="10.0.2.160", down_s=1)
        self.assertEqual(r.payloads(1, 2), [b"%2LKUP=00:00:5E:00:53:01\r"])

    def test_pw13_the_connections_open_to_the_old_address_are_abandoned(self):
        pj = self.start(time_scale=20)
        k01 = wire.K01Conn(HOST, pj.ports["k01"])
        self.addCleanup(k01.close)
        self.assertTrue(wait_for(lambda: len(pj.conns["k01"]) == 1))
        pj.event("address", host="10.0.2.161")  # a test shortcut: nothing is dropped
        self.assertEqual(len(pj.conns["k01"]), 1)
        pj.event("address", host="10.0.2.161", down_s=1)  # the same address: no change of address, nothing dropped
        self.assertEqual(len(pj.conns["k01"]), 1)
        self.assertEqual(pj.count(kind="end", how="abandon"), 0)
        pj.event("address", host="10.0.2.162", down_s=1)
        self.assertTrue(wait_for(lambda: pj.count(kind="end", how="abandon") == 1))
        try:
            k01.write(b"k01sU008\r")
            answer = k01.read(timeout=0.3)
        except OSError:  # reset when the port wakes (PJ8): the old address is gone
            answer = None
        self.assertIn(answer, (None, b""), "an abandoned connection is never answered")
        self.assertEqual(pj.count(kind="tx", server="k01"), 0)

    def test_the_address_event_validates_before_it_moves_anything(self):
        pj = self.start()
        moved = []
        pj.address_hook = lambda host, keep=(), dry_run=False: moved.append((host, keep, dry_run))
        # An integer or a boolean is no address, though ipaddress would take 5 for 0.0.0.5 and True for 0.0.0.1
        for args in ({"host": "a name"}, {"host": "10.0.2.161", "down_s": -1}, {"host": "10.0.2.161", "notify": 1},
                     {"host": "10.0.2.161", "colour": "red"}, {"ports": "none"}, {"host": 5}, {"host": True},
                     {"host": 2130706433}, {"host": 167772321}, {"host": ["10.0.2.161"]}):  # fmt: skip
            with self.subTest(args=args), self.assertRaises(ValueError):
                pj.event("address", **args)
        self.assertEqual((moved, pj.host), ([], None))

    def test_the_bridges_refusal_comes_before_anything_moves(self):
        # The hook's dry run refuses (a label that is no projector's, an address another projector holds): the
        # listeners, the model and the open connections are as they were.
        pj = self.start(time_scale=20)
        ports = pj.ports

        def hook(host, keep=(), dry_run=False):
            if host == "192.0.2.99":
                raise ValueError("%s is already routed to projector pj2" % host)

        pj.address_hook = hook
        before = pj.state()["host"]
        with self.assertRaisesRegex(ValueError, "already routed"):
            pj.event("address", host="192.0.2.99", ports={"pjlink": 0}, down_s=1)
        self.assertEqual((pj.state()["host"], pj.host, pj.ports), (before, None, ports))
        self.assertFalse([e for e in pj.entries(kind="control") if e["note"].startswith("address host")])
        pj.event("address", host="192.0.2.98")
        self.assertEqual(pj.state()["host"], "192.0.2.98")

    def test_a_live_fake_is_refused_a_new_host_until_the_rebind_exists(self):
        # A live fake's sockets stay bound to the address they have: the event would relabel the model, take the
        # link down and send %2LKUP from the old address (as the live notification does), a check that sees the
        # fake did not move. A host that is no move, and the listeners' ports, are still fine.
        pj = self.start(live=True, time_scale=20)
        moved = []
        pj.address_hook = lambda host, keep=(), dry_run=False: moved.append((host, keep, dry_run))
        with self.assertRaisesRegex(ValueError, "live fake.*cannot move.*alias rebind is not built"):
            pj.event("address", host="10.0.2.161")
        with self.assertRaises(ValueError):
            pj.event("address", host="10.0.2.161", down_s=1, notify=True)
        self.assertEqual((moved, pj.host, pj.state()["host"]), ([], None, "10.0.2.160"))
        pj.event("address", host="10.0.2.160", down_s=0)  # no move
        pj.event("address", ports={"pjlink": 0})
        self.assertEqual(pj.state()["host"], "10.0.2.160")

    def test_a_reset_puts_the_address_and_the_routes_back(self):
        pj = self.start(time_scale=20)
        moves = []
        pj.address_hook = lambda host, keep=(), dry_run=False: moves.append((host, keep, dry_run))
        pj.event("address", host="10.0.2.161")
        pj.reset()
        self.assertEqual((pj.host, pj.state()["host"]), (None, "10.0.2.160"))
        self.assertEqual(
            moves[2:],
            [("10.0.2.160", (), True), ("10.0.2.160", (), False)],
            "the routes move back to the address the run began at",
        )
        del moves[:]
        pj.reset()
        self.assertEqual(moves, [], "nothing moved, nothing to put back")
        other = self.start(host="10.0.2.162", time_scale=20)  # a run with an address of its own
        other.address_hook = lambda host, keep=(), dry_run=False: moves.append((host, keep, dry_run))
        other.event("address", host="10.0.2.161", down_s=1)
        del moves[:]
        other.reset()
        self.assertEqual((other.host, other.state()["host"]), ("10.0.2.162", "10.0.2.162"))
        self.assertEqual(moves, [("10.0.2.162", (), True), ("10.0.2.162", (), False)])

    def test_a_dual_homed_projectors_other_address_is_kept_when_it_moves_and_when_it_is_reset(self):
        pj = self.start(host="10.0.2.160", also_at=("10.0.2.162",), time_scale=20)
        self.assertEqual(pj.state()["hosts"], ["10.0.2.160", "10.0.2.162"])
        moves = []
        pj.address_hook = lambda host, keep=(), dry_run=False: moves.append((host, keep, dry_run))
        pj.event("address", host="10.0.2.161")
        self.assertEqual(moves, [("10.0.2.161", ("10.0.2.162",), True), ("10.0.2.161", ("10.0.2.162",), False)])
        self.assertEqual(pj.state()["hosts"], ["10.0.2.161", "10.0.2.162"])
        del moves[:]
        pj.reset()
        self.assertEqual(moves, [("10.0.2.160", ("10.0.2.162",), True), ("10.0.2.160", ("10.0.2.162",), False)])
        self.assertEqual(pj.state()["hosts"], ["10.0.2.160", "10.0.2.162"])

    def test_a_reset_the_bridge_would_refuse_changes_nothing(self):
        pj = self.start(time_scale=20)
        pj.event("address", host="10.0.2.161")
        pj.set("volume", 7)

        def hook(host, keep=(), dry_run=False):
            if dry_run:
                raise ValueError("%s is held by another projector" % host)

        pj.address_hook = hook
        with self.assertRaisesRegex(ValueError, "held by another projector"):
            pj.reset()
        self.assertEqual((pj.state()["host"], pj.state()["volume"]), ("10.0.2.161", 7), "the model was not replaced")


if __name__ == "__main__":
    unittest.main()

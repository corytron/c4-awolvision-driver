"""Unit tests for tools/fakepj/control.py, the fake projector's control API (docs/fake-projector-design.md §6): the
token, a wrong Host and a missing token (403); every route of §6.2; `wait` bounded; the `count` and `actions`
filters; server.json's mode 0600 and its removal; two fakes with separate state directories at once.

Every fake runs in this process on 127.0.0.1, every port the system's pick, its clock scaled (tools/fakepj/server.py,
§7.4); requests go over real HTTP through control.Client, or through http.client where a header must be wrong.

Run: python3 -B -m unittest discover -s tools/tests -p test_fakepj_control.py -v
"""

import base64
import contextlib
import http.client
import json
import os
import socket
import stat
import sys
import tempfile
import threading
import time
import unittest
from unittest import mock

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)

from fakepj import control, wire  # noqa: E402
from fakepj import server as fake_server  # noqa: E402

SCALE = 20  # fake seconds per real second: a 3 s resume takes 0.15 s
MAC = "00:00:5e:00:53:01"


def raw(port, method, path, headers, body=None):
    """(status, decoded answer) of one request with exactly these headers (http.client adds no Host of its own)."""
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
    try:
        conn.putrequest(method, path, skip_host=True, skip_accept_encoding=True)
        for name, value in headers.items():
            conn.putheader(name, value)
        data = json.dumps(body).encode("utf-8") if body is not None else None
        if data is not None:
            conn.putheader("Content-Length", str(len(data)))
        conn.endheaders(data)
        response = conn.getresponse()
        return response.status, json.loads(response.read().decode("utf-8"))
    finally:
        conn.close()


class Fake:
    """One fake projector with its control API and a state directory holding its server.json."""

    def __init__(self, case, **options):
        options.setdefault("time_scale", SCALE)
        self.pj = fake_server.start(**options)
        case.addCleanup(self.pj.stop)
        self.stopped = threading.Event()
        self.ctl = self.pj.control()
        self.ctl.controller.on_stop = self.stopped.set
        case.addCleanup(self.ctl.stop)
        self.dir = tempfile.mkdtemp(prefix="fakepj-control-")
        case.addCleanup(self._remove_dir)
        control.write_state(
            self.dir, {"pid": os.getpid(), "control_url": self.ctl.url, "token": self.ctl.token, "projectors": []}
        )
        self.client = control.Client(self.dir)

    def _remove_dir(self):
        for name in os.listdir(self.dir):
            os.unlink(os.path.join(self.dir, name))
        os.rmdir(self.dir)

    def get(self, route, **query):
        return self.client.call("GET", route, query=query)

    def post(self, route, **body):
        return self.client.call("POST", route, body)


class AccessTest(unittest.TestCase):
    def setUp(self):
        self.fake = Fake(self)
        self.port = self.fake.ctl.port
        self.token = self.fake.ctl.token

    def headers(self, **extra):
        out = {"Host": "127.0.0.1:%d" % self.port, control.TOKEN_HEADER: self.token}
        out.update(extra)
        return {k: v for k, v in out.items() if v is not None}

    def test_the_token_opens_it(self):
        status, answer = raw(self.port, "GET", "/projectors", self.headers())
        self.assertEqual(status, 200, answer)
        status, _ = raw(self.port, "GET", "/projectors", self.headers(Host="localhost:%d" % self.port))
        self.assertEqual(status, 200)

    def test_a_missing_or_wrong_token(self):
        for token in (None, "", "0" * 64, self.token[:-1]):
            status, answer = raw(self.port, "GET", "/state", self.headers(**{control.TOKEN_HEADER: token}))
            self.assertEqual(status, 403, token)
            self.assertNotIn(self.token, json.dumps(answer))
        status, _ = raw(self.port, "POST", "/stop", self.headers(**{control.TOKEN_HEADER: None}), body={})
        self.assertEqual(status, 403)
        self.assertFalse(self.fake.stopped.is_set())

    def test_a_wrong_host(self):
        for host in (None, "", "example.test:%d" % self.port, "127.0.0.1:%d" % (self.port + 1), "127.0.0.1",
                     "192.0.2.7:%d" % self.port, "localhost"):  # fmt: skip
            status, _ = raw(self.port, "GET", "/projectors", self.headers(Host=host))
            self.assertEqual(status, 403, host)

    def test_listens_on_loopback_only(self):
        self.assertEqual(self.fake.ctl.url, "http://127.0.0.1:%d" % self.port)
        self.assertEqual(self.fake.ctl._httpd.server_address[0], "127.0.0.1")

    def test_body_errors(self):
        status, answer = raw(self.port, "POST", "/set", self.headers(), body=[1, 2])
        self.assertEqual(status, 400)
        self.assertIn("not a JSON object", answer["error"])
        status, answer = raw(self.port, "POST", "/set", self.headers(**{"Content-Length": str(control.MAX_BODY + 1)}))
        self.assertEqual(status, 413)

    def test_unknown_route(self):
        with self.assertRaises(control.ControlError) as caught:
            self.fake.client.call("GET", "/teleport")
        self.assertIn("no such control request", str(caught.exception))
        with self.assertRaises(control.ControlError):
            self.fake.client.call("GET", "/bridge/poll")  # the bridge takes POST only


class RoutesTest(unittest.TestCase):
    def setUp(self):
        self.fake = Fake(self)
        self.pj = self.fake.pj

    def refuse(self, method, route, body=None, query=None):
        with self.assertRaises(control.ControlError) as caught:
            self.fake.client.call(method, route, body, query)
        return str(caught.exception)

    def test_projectors(self):
        answer = self.fake.get("/projectors")
        self.assertEqual(len(answer["projectors"]), 1)
        one = answer["projectors"][0]
        self.assertEqual(
            (one["id"], one["profile"], one["mac"], one["bind"], one["notify"]),
            ("pj1", "ltv3500pro", MAC, "127.0.0.1", None),
        )
        self.assertEqual(one["ports"], self.pj.ports)

    def test_state(self):
        state = self.fake.get("/state")
        self.assertEqual(state["power"], "on")
        self.assertEqual(state["faults"], [])
        self.assertIn("silent_supported", state)
        self.assertNotIn("password", state["settings"])
        self.assertEqual(self.fake.get("/state", path="power"), {"path": "power", "value": "on"})
        self.assertEqual(self.fake.get("/state", path="ports.pjlink")["value"], "serve")
        self.assertEqual(self.fake.get("/state", path="settings.pjlink")["value"], True)
        self.assertEqual(self.fake.get("/state", path="switches.wol.from_off")["value"], True)  # UNIT, 2026-12-03
        self.assertEqual(self.fake.get("/state", path="faults")["value"], [])
        self.assertIn("no such path", self.refuse("GET", "/state", query={"path": "nowhere.at.all"}))
        self.assertIn("no projector", self.refuse("GET", "/state", query={"pj": "pj9"}))

    def test_key_and_wait(self):
        answer = self.fake.post("/key", key="power")
        self.assertTrue(answer["ok"])
        self.assertEqual(answer["state"]["power"], "shutting_down")
        waited = self.fake.post("/wait", path="power", equals="standby", timeout_s=10)
        self.assertEqual((waited["ok"], waited["value"]), (True, "standby"))
        self.assertEqual(self.fake.get("/state", path="ports.pjlink")["value"], "silent")
        self.assertIn("unknown key", self.refuse("POST", "/key", {"key": "teleport"}))
        self.assertIn("repeat", self.refuse("POST", "/key", {"key": "up", "repeat": 1000}))

    def test_key_repeat(self):
        self.fake.post("/key", key="vol_up", repeat=3)
        self.assertEqual(self.fake.get("/state", path="volume")["value"], 23)

    def test_wait_in_and_timeout(self):
        answer = self.fake.post("/wait", path="power", **{"in": ["standby", "on"]}, timeout_s=1)
        self.assertEqual((answer["ok"], answer["value"]), (True, "on"))
        started = time.monotonic()
        answer = self.fake.post("/wait", path="power", equals="off", timeout_s=0.3)
        self.assertFalse(answer["ok"])
        self.assertEqual(answer["value"], "on")
        self.assertGreaterEqual(answer["waited_s"], 0.3)
        self.assertLess(time.monotonic() - started, 2)
        self.assertIn("one of equals or in", self.refuse("POST", "/wait", {"path": "power"}))
        self.assertIn("timeout_s", self.refuse("POST", "/wait", {"path": "power", "equals": "on", "timeout_s": -1}))

    def test_wait_is_bounded(self):
        with mock.patch.object(control, "MAX_WAIT_S", 0.3):
            started = time.monotonic()
            answer = self.fake.post("/wait", path="power", equals="off", timeout_s=3600)
        self.assertFalse(answer["ok"])
        self.assertLess(time.monotonic() - started, 2)
        self.assertEqual(control.MAX_WAIT_S, 60.0)  # the contract's bound (§6.2)

    def test_event(self):
        answer = self.fake.post("/event", name="signal", args={"source": "hdmi2", "timing": "1920 1080"})
        self.assertTrue(answer["ok"])
        self.assertEqual(answer["state"]["signal"]["hdmi2"], "1920 1080")
        self.assertIn("unknown event", self.refuse("POST", "/event", {"name": "lightning"}))
        self.assertIn("args", self.refuse("POST", "/event", {"name": "signal", "args": [1]}))

    def test_event_address_moves_ports_and_routes(self):
        before = dict(self.pj.ports)
        s = self.fake.post("/bridge/open")["session"]
        self.fake.post("/bridge/route", session=s, host="10.0.2.160", pj="pj1")
        answer = self.fake.post("/event", name="address", args={"host": "10.0.2.161", "ports": {"pjlink": 0}})
        self.assertTrue(answer["ok"])
        after = self.fake.get("/projectors")["projectors"][0]["ports"]
        self.assertNotEqual(after["pjlink"], before["pjlink"])
        self.assertEqual(after["k01"], before["k01"])
        # The bridge followed: the new address answers on the moved port, the old one is silent.
        new = self.fake.post("/bridge/connect", session=s, host="10.0.2.161", port=4352)["id"]
        old = self.fake.post("/bridge/connect", session=s, host="10.0.2.160", port=4352)["id"]
        seen = []
        deadline = time.monotonic() + 3
        while not any(e["kind"] == "data" for e in seen) and time.monotonic() < deadline:
            seen += self.fake.post("/bridge/poll", session=s, wait_ms=100)["events"]
        self.assertEqual([e["kind"] for e in seen if e["id"] == new][:2], ["connected", "data"])
        self.assertEqual([e for e in seen if e["id"] == old], [])
        self.assertIn("host", self.refuse("POST", "/event", {"name": "address", "args": {}}))
        self.assertIn("IPv4", self.refuse("POST", "/event", {"name": "address", "args": {"host": "pj.example"}}))

    def test_set(self):
        self.assertEqual(self.fake.post("/set", path="settings.name", value="Theatre"), {"ok": True})
        self.assertEqual(self.fake.get("/state", path="settings.name")["value"], "Theatre")
        self.fake.post("/set", path="power", value="standby")
        self.assertEqual(self.fake.get("/state", path="power")["value"], "standby")
        self.assertIn("cannot set", self.refuse("POST", "/set", {"path": "nowhere", "value": 1}))
        self.assertIn("needs a value", self.refuse("POST", "/set", {"path": "settings.name"}))

    def test_profile(self):
        answer = self.fake.post("/profile", set={"switches.pjlink.errors": "spec"})
        self.assertTrue(answer["ok"])
        self.assertEqual(answer["switches"]["pjlink.errors"], "spec")
        answer = self.fake.post("/profile", name="fixed")
        self.assertEqual(answer["profile"], "fixed")
        self.assertEqual(answer["switches"]["pjlink.sessions"], "kept")
        self.assertIn("set", self.refuse("POST", "/profile", {"set": [1]}))

    def test_fault_and_clear(self):
        answer = self.fake.post("/fault", kind="greeting_delay", params={"ms": 50}, count=2)
        self.assertTrue(answer["ok"])
        fault = answer["fault"]
        self.assertEqual((fault["kind"], fault["count"], fault["params"]["ms"]), ("greeting_delay", 2, 50))
        self.assertIn("id", fault)
        self.assertEqual([f["kind"] for f in self.fake.get("/state")["faults"]], ["greeting_delay"])
        self.fake.post("/fault", kind="reply_delay", server="k01", match="power_off")
        self.assertEqual(self.fake.post("/clear", kind="reply_delay"), {"ok": True, "cleared": 1})
        self.assertEqual(self.fake.post("/clear"), {"ok": True, "cleared": 1})
        self.assertEqual(self.fake.get("/state")["faults"], [])
        self.assertIn("no fault", self.refuse("POST", "/fault", {"kind": "gremlins"}))
        self.assertIn("count", self.refuse("POST", "/fault", {"kind": "holder", "count": 0}))

    def test_log_count_actions_and_mark(self):
        seq = self.fake.post("/mark", label="before")["seq"]
        transcript = wire.pjlink_exchange("127.0.0.1", self.pj.ports["pjlink"], b"%1POWR ?\r")
        self.assertEqual(transcript["reply"], "%1POWR=1\\r")
        self.fake.post("/key", key="home")
        k01 = self.pj.ports["k01"]
        with wire.K01Conn("127.0.0.1", k01) as conn:
            conn.write(b"k01sU007\r")
            conn.read(timeout=1)
        # count: each filter narrows.
        self.assertEqual(self.fake.get("/count", kind="rx", cmd="POWR ?", since=seq)["count"], 1)
        self.assertEqual(self.fake.get("/count", kind="rx", cmd="POWR 0", since=seq)["count"], 0)
        self.assertEqual(self.fake.get("/count", kind="rx", server="k01", since=seq)["count"], 1)
        self.assertEqual(self.fake.get("/count", kind="rx", frame="key_back", since=seq)["count"], 1)
        self.assertEqual(self.fake.get("/count", action="foreground:home", since=seq)["count"], 1)
        self.assertEqual(self.fake.get("/count", kind="accept", server="pjlink", since=seq)["count"], 1)
        later = self.fake.post("/mark", label="later")["seq"]
        self.assertEqual(self.fake.get("/count", kind="rx", since=later)["count"], 0)
        # actions: the remote's home, then 4660's back.
        actions = self.fake.get("/actions", since=seq)["actions"]
        self.assertEqual([a["action"] for a in actions if a["action"].startswith("foreground:")][:2],
                         ["foreground:home", "foreground:livetv"])  # fmt: skip
        self.assertEqual({a["channel"] for a in actions} >= {"remote", "k01"}, True)
        for a in actions:
            self.assertEqual(set(a), {"seq", "t_ms", "channel", "conn", "action"})
            self.assertGreater(a["seq"], seq)
        self.assertEqual(self.fake.get("/actions", since=later)["actions"], [])
        # log: n, since, server, kind, conn.
        entries = self.fake.get("/log", since=seq, n=1000)["entries"]
        self.assertEqual(entries[0]["seq"], seq + 1)
        self.assertEqual([e["seq"] for e in entries], sorted(e["seq"] for e in entries))
        self.assertEqual(len(self.fake.get("/log", n=3)["entries"]), 3)
        rx = self.fake.get("/log", since=seq, kind="rx", server="pjlink")["entries"]
        self.assertEqual([(e["cmd"], e["verdict"]) for e in rx], [("POWR ?", "ok")])
        conn = rx[0]["conn"]
        self.assertTrue(all(e["conn"] == conn for e in self.fake.get("/log", conn=conn, n=100)["entries"]))
        self.assertIn("n", self.refuse("GET", "/log", query={"n": "many"}))

    def test_reset(self):
        self.fake.post("/set", path="settings.name", value="Theatre")
        self.fake.post("/fault", kind="refuse", server="k01")
        seq = self.fake.post("/mark", label="before reset")["seq"]
        self.assertEqual(self.fake.post("/reset"), {"ok": True})
        state = self.fake.get("/state")
        self.assertEqual((state["settings"]["name"], state["faults"]), ("AWOL", []))
        self.assertTrue(any(e["seq"] == seq for e in self.fake.get("/log", n=1000)["entries"]))  # the log is kept

    def test_stop(self):
        self.assertEqual(self.fake.post("/stop"), {"ok": True})
        self.assertTrue(self.fake.stopped.is_set())

    def test_bridge_is_mounted(self):
        opened = self.fake.post("/bridge/open")
        self.assertTrue(opened["session"])
        self.assertEqual(opened["scale"], SCALE)  # the fake's own scale by default
        self.assertEqual(self.fake.post("/bridge/poll", session=opened["session"])["events"], [])
        self.assertIn("no such bridge session", self.refuse("POST", "/bridge/poll", {"session": "s999"}))


def b64(data):
    return base64.b64encode(data).decode("ascii")


class AddressTest(unittest.TestCase):
    """2026-12-03 (address-follow §12.7): the address event through the controller and the bridge it made, the search
    answered at the driver's 4352 listener, the filtered network, forged datagrams, a second projector."""

    OLD, NEW, SECOND = "10.0.2.160", "10.0.2.161", "10.0.2.162"

    def setUp(self):
        self.fake = Fake(self)
        self.pj = self.fake.pj
        self.session = self.fake.post("/bridge/open")["session"]
        self.fake.post("/bridge/route", session=self.session, host=self.OLD, pj="pj1")
        self.fake.post("/bridge/udp_listen", session=self.session, port=4352)

    def refuse(self, route, body):
        with self.assertRaises(control.ControlError) as caught:
            self.fake.client.call("POST", route, body)
        return str(caught.exception)

    def datagrams(self, until, timeout=3.0):
        seen, deadline = [], time.monotonic() + timeout
        while time.monotonic() < deadline:
            seen += [
                e for e in self.fake.post("/bridge/poll", session=self.session, wait_ms=100)["events"]
                if e["kind"] == "datagram"
            ]  # fmt: skip
            if until(seen):
                return seen
        return seen

    @staticmethod
    def text(event):
        return base64.b64decode(event["data_b64"])

    def test_the_controller_hands_its_projectors_the_hooks(self):
        self.assertTrue(callable(self.pj.address_hook))
        self.assertTrue(callable(self.pj.inject_hook))
        self.assertEqual(self.pj.search_reply_port, self.fake.ctl.controller.bridge.search_reply_port)

    def test_an_explicit_search_reply_port_is_kept(self):
        pj = fake_server.start(time_scale=SCALE, search_reply_port=4999)
        self.addCleanup(pj.stop)
        ctl = pj.control()
        self.addCleanup(ctl.stop)
        self.assertEqual(pj.search_reply_port, 4999)

    def test_the_address_event_with_down_s_moves_the_routes_then_notifies_from_the_new_host(self):
        answer = self.fake.post("/event", name="address", args={"host": self.NEW, "down_s": 2})
        self.assertTrue(answer["ok"])
        self.assertEqual((answer["state"]["host"], answer["state"]["hosts"]), (self.NEW, [self.NEW]))
        got = self.datagrams(lambda seen: len(seen) >= 1)
        self.assertEqual([(self.text(e), e["from_host"], e["port"]) for e in got],
                         [(b"%2LKUP=00:00:5E:00:53:01\r", self.NEW, 4352)])  # fmt: skip
        old = self.fake.post("/bridge/connect", session=self.session, host=self.OLD, port=4352)["id"]
        new = self.fake.post("/bridge/connect", session=self.session, host=self.NEW, port=4352)["id"]
        seen = []
        end = time.monotonic() + 3
        while not any(e["kind"] == "data" for e in seen) and time.monotonic() < end:
            seen += self.fake.post("/bridge/poll", session=self.session, wait_ms=100)["events"]
        self.assertEqual([e["kind"] for e in seen if e["id"] == new][:2], ["connected", "data"])
        self.assertEqual([e for e in seen if e["id"] == old], [], "the old address is silent")

    def test_a_host_alone_moves_the_routes_and_sends_nothing(self):
        self.fake.post("/event", name="address", args={"host": self.NEW})
        self.assertEqual(self.datagrams(lambda seen: bool(seen), timeout=0.5), [])
        got = self.fake.post("/bridge/udp_send", session=self.session, host=self.NEW, port=4352,
                             data_b64=b64(b"%2SRCH\r"))  # fmt: skip
        self.assertEqual(got["delivered"], 1)

    def test_the_arguments_are_checked_before_anything_moves(self):
        for args, word in (
            ({"host": "pj.example"}, "IPv4"),
            ({"host": 5}, "IPv4"),  # a number or a boolean is no address, though ipaddress takes 5 for 0.0.0.5
            ({"host": True}, "IPv4"),
            ({"host": 2130706433}, "IPv4"),
            ({"host": self.NEW, "down_s": "long"}, "down_s"),
            ({"host": self.NEW, "down_s": -1}, "down_s"),
            ({"host": self.NEW, "notify": "yes"}, "notify"),
            ({"host": self.NEW, "colour": "red"}, "colour"),
            ({"ports": [1]}, "ports"),
        ):
            with self.subTest(args=args):
                self.assertIn(word, self.refuse("/event", {"name": "address", "args": args}))
        self.assertEqual(self.pj.host, None, "no route moved")
        got = self.fake.post("/bridge/udp_send", session=self.session, host=self.OLD, port=4352,
                             data_b64=b64(b"%2SRCH\r"))  # fmt: skip
        self.assertEqual(got["delivered"], 1)

    def test_a_reset_puts_the_routes_back_where_the_projector_is(self):
        # The model goes back to the run's own address; the bridge's routes follow it, or the projector is
        # unreachable at the address it reports (POST /reset between two flows).
        self.fake.post("/event", name="address", args={"host": self.NEW})
        self.assertEqual(self.fake.get("/state")["host"], self.NEW)
        self.assertEqual(self.reach(self.NEW), 1)
        self.assertEqual(self.reach(self.OLD), 0, "the old address is gone")
        self.fake.post("/reset")
        self.assertEqual(self.fake.get("/state")["host"], self.OLD)
        self.assertEqual((self.reach(self.OLD), self.reach(self.NEW)), (1, 0), "routed where it reports it is")
        self.fake.post("/reset")  # nothing to put back
        self.assertEqual((self.reach(self.OLD), self.reach(self.NEW)), (1, 0))
        # And it can move again, and the notifications come from the new host
        self.fake.post("/event", name="address", args={"host": self.NEW, "down_s": 1})
        got = self.datagrams(lambda seen: bool(seen))
        self.assertEqual([e["from_host"] for e in got], [self.NEW])

    def reach(self, host):
        """How many projectors a datagram to `host`'s UDP 4352 reaches in this session."""
        sent = self.fake.post("/bridge/udp_send", session=self.session, host=host, port=4352, data_b64=b64(b"x"))
        return sent["delivered"]

    def test_the_bridge_refuses_a_move_it_could_not_make_before_anything_moves(self):
        for host, word in (("10.0.2.255", "broadcast"), ("127.0.0.1", "loopback"), ("0.0.0.0", "unspecified"),
                           ("224.0.0.1", "multicast"), ("255.255.255.255", "broadcast")):  # fmt: skip
            with self.subTest(host=host):
                self.assertIn(word, self.refuse("/event", {"name": "address", "args": {"host": host, "down_s": 1}}))
        self.assertEqual((self.fake.get("/state")["host"], self.pj.host), (self.OLD, None), "nothing moved")
        self.assertEqual((self.reach(self.OLD), self.reach(self.NEW)), (1, 0))
        # Nor a label route() would refuse
        for host in ("10.0.2.255", "127.0.0.1", "0.0.0.0", "224.0.0.1"):
            with self.subTest(route=host):
                self.assertIn("not a projector", self.refuse("/bridge/route", {"session": self.session, "host": host,
                                                                                   "pj": "pj1"}))  # fmt: skip

    def test_a_search_is_answered_at_the_listener_of_the_driver_with_the_firmwares_port(self):
        self.assertEqual(self.pj.get("switches.udp.srch_reply_to"), "4352")
        sent = self.fake.post("/bridge/udp_send", session=self.session, host="255.255.255.255", port=4352,
                              data_b64=b64(b"%2SRCH\r"), broadcast=True)  # fmt: skip
        self.assertEqual(sent["delivered"], 1)
        got = self.datagrams(lambda seen: bool(seen))
        self.assertEqual([(self.text(e), e["from_host"], e["port"], e["from_port"]) for e in got],
                         [(b"%2ACKN=00:00:5E:00:53:01", self.OLD, 4352, 4352)])  # fmt: skip

    def test_the_filtered_network_reaches_the_bridge_through_the_lookup(self):
        self.fake.post("/profile", set={"udp.srch_filtered": True})
        sent = self.fake.post("/bridge/udp_send", session=self.session, host="255.255.255.255", port=4352,
                              data_b64=b64(b"%2SRCH\r"), broadcast=True)  # fmt: skip
        self.assertEqual(sent["delivered"], 0)
        sent = self.fake.post("/bridge/udp_send", session=self.session, host=self.OLD, port=4352,
                              data_b64=b64(b"%2SRCH\r"))  # fmt: skip
        self.assertEqual(sent["delivered"], 1)
        self.assertEqual([self.text(e) for e in self.datagrams(lambda seen: bool(seen))], [b"%2ACKN=00:00:5E:00:53:01"])

    def inject(self, **body):
        return self.fake.post("/inject", **body)

    def test_inject(self):
        answer = self.inject(**{"from": self.SECOND, "data": "%2LKUP=00:00:5E:00:53:01\r"})
        self.assertEqual(answer, {"ok": True, "delivered": 1})
        got = self.datagrams(lambda seen: bool(seen))
        self.assertEqual([(self.text(e), e["from_host"], e["from_port"], e["port"]) for e in got],
                         [(b"%2LKUP=00:00:5E:00:53:01\r", self.SECOND, 4352, 4352)])  # fmt: skip
        # PU8: one `control` entry, the Lua twin's; a `datagram_out` is what the projector sent
        [entry] = [e for e in self.pj.entries(kind="control") if e["note"].startswith("inject from ")]
        self.assertTrue(entry["note"].startswith("inject from %s: %%2LKUP=" % self.SECOND), entry["note"])
        self.assertEqual(entry["peer"], "%s:4352" % self.SECOND)
        self.assertEqual(self.pj.count(kind="datagram_out"), 0)
        self.assertEqual(self.pj.count(kind="exec", action="notify:%2LKUP=00:00:5E:00:53:01"), 0, "no part in it")
        # data_b64 (bytes that are not text), other ports, and a session
        answer = self.inject(**{"from": self.SECOND, "data_b64": b64(b"\x00\xff"), "from_port": 40000, "port": 4352,
                                "session": self.session})  # fmt: skip
        self.assertEqual(answer["delivered"], 1)
        got = self.datagrams(lambda seen: bool(seen))
        self.assertEqual([(self.text(e), e["from_port"]) for e in got], [(b"\x00\xff", 40000)])
        self.assertEqual(self.inject(**{"from": self.SECOND, "data": "x", "port": 5000})["delivered"], 0)

    def test_there_is_one_name_for_it(self):
        # The names are the contract between the twins: POST /inject and `from`; the first draft's other names
        # (/inject_datagram, from_host) were in no contract and are gone.
        self.assertIn("no such control request", self.refuse("/inject_datagram", {"from": self.SECOND, "data": "x"}))
        self.assertIn("IPv4", self.refuse("/inject", {"from_host": self.SECOND, "data": "x"}))
        self.assertEqual(self.datagrams(lambda seen: bool(seen), timeout=0.3), [])

    def test_inject_refusals(self):
        for body, word in (
            ({"from": self.SECOND}, "data"),
            ({"from": self.SECOND, "data": "x", "data_b64": "eA=="}, "not both"),
            ({"from": self.SECOND, "data": "\u20ac"}, "one byte"),
            ({"from": self.SECOND, "data": 5}, "text"),
            ({"from": self.SECOND, "data_b64": "!!"}, "base64"),
            ({"data": "x"}, "IPv4"),
            ({"from": "a name", "data": "x"}, "IPv4"),
            ({"from": 5, "data": "x"}, "IPv4"),
            ({"from": True, "data": "x"}, "IPv4"),
            ({"from": 2130706433, "data": "x"}, "IPv4"),
            ({"from": "127.0.0.1", "data": "x"}, "loopback"),
            ({"from": "10.0.2.255", "data": "x"}, "broadcast"),
            ({"from": self.SECOND, "data": "x", "port": 0}, "port"),
            ({"from": self.SECOND, "data": "x", "session": "s99"}, "no such bridge session"),
        ):
            with self.subTest(body=body):
                self.assertIn(word, self.refuse("/inject", body))

    def test_a_second_projector_in_one_session_moves_by_itself(self):
        fleet = fake_server.Fleet(
            [{"pj_id": "pj1", "time_scale": SCALE}, {"pj_id": "pj2", "time_scale": SCALE, "mac": "00:00:5e:00:53:02"}]
        ).start()
        self.addCleanup(fleet.stop)
        ctl = fleet.control()
        self.addCleanup(ctl.stop)
        d = tempfile.mkdtemp(prefix="fakepj-control-")
        self.addCleanup(lambda: (os.unlink(os.path.join(d, "server.json")), os.rmdir(d)))
        control.write_state(d, {"pid": os.getpid(), "control_url": ctl.url, "token": ctl.token})
        client = control.Client(d)
        s = client.call("POST", "/bridge/open")["session"]
        client.call("POST", "/bridge/route", {"session": s, "host": self.OLD, "pj": "pj1"})
        client.call("POST", "/bridge/route", {"session": s, "host": self.SECOND, "pj": "pj2"})
        client.call("POST", "/bridge/udp_listen", {"session": s, "port": 4352})
        client.call("POST", "/event", {"pj": "pj2", "name": "address", "args": {"host": self.NEW, "down_s": 1}})
        seen, end = [], time.monotonic() + 3
        while not seen and time.monotonic() < end:
            seen += [e for e in client.call("POST", "/bridge/poll", {"session": s, "wait_ms": 100})["events"]
                     if e["kind"] == "datagram"]  # fmt: skip
        self.assertEqual([(base64.b64decode(e["data_b64"]), e["from_host"]) for e in seen],
                         [(b"%2LKUP=00:00:5E:00:53:02\r", self.NEW)])  # fmt: skip
        sent = client.call("POST", "/bridge/udp_send", {"session": s, "host": "255.255.255.255", "port": 4352,
                           "data_b64": b64(b"%2SRCH\r"), "broadcast": True})  # fmt: skip
        self.assertEqual(sent["delivered"], 2, "pj1 at its address, pj2 at its new one; nothing at the old")
        seen, end = [], time.monotonic() + 3
        while len(seen) < 2 and time.monotonic() < end:
            seen += [e for e in client.call("POST", "/bridge/poll", {"session": s, "wait_ms": 100})["events"]
                     if e["kind"] == "datagram"]  # fmt: skip
        answers = sorted((e["from_host"], base64.b64decode(e["data_b64"])) for e in seen)
        self.assertEqual(answers, [(self.OLD, b"%2ACKN=00:00:5E:00:53:01"), (self.NEW, b"%2ACKN=00:00:5E:00:53:02")])


class FleetTest(unittest.TestCase):
    def test_pj_names_one_of_several(self):
        fleet = fake_server.Fleet(
            [{"pj_id": "pj1", "time_scale": SCALE}, {"pj_id": "pj2", "time_scale": SCALE, "mac": "00:00:5e:00:53:02"}]
        ).start()
        self.addCleanup(fleet.stop)
        ctl = fleet.control()
        self.addCleanup(ctl.stop)
        d = tempfile.mkdtemp(prefix="fakepj-control-")
        self.addCleanup(lambda: (os.unlink(os.path.join(d, "server.json")), os.rmdir(d)))
        control.write_state(d, {"pid": os.getpid(), "control_url": ctl.url, "token": ctl.token})
        client = control.Client(d)
        ids = [p["id"] for p in client.call("GET", "/projectors")["projectors"]]
        self.assertEqual(ids, ["pj1", "pj2"])
        with self.assertRaises(control.ControlError) as caught:
            client.call("GET", "/state")
        self.assertIn("name one", str(caught.exception))
        client.call("POST", "/set", {"pj": "pj2", "path": "settings.name", "value": "Second"})
        self.assertEqual(client.call("GET", "/state", query={"pj": "pj1", "path": "settings.name"})["value"], "AWOL")
        self.assertEqual(client.call("GET", "/state", query={"pj": "pj2", "path": "identity.mac"})["value"],
                         "00:00:5e:00:53:02")  # fmt: skip
        seq = client.call("POST", "/mark", {"label": "both"})["seq"]
        client.call("POST", "/key", {"pj": "pj1", "key": "home"})
        client.call("POST", "/key", {"pj": "pj2", "key": "home"})
        both = client.call("GET", "/log", query={"since": seq, "kind": "exec", "n": 100})["entries"]
        self.assertEqual({e["pj"] for e in both}, {"pj1", "pj2"})
        one = client.call("GET", "/log", query={"pj": "pj2", "since": seq, "kind": "exec", "n": 100})["entries"]
        self.assertEqual({e["pj"] for e in one}, {"pj2"})


class StateFileTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="fakepj-state-")
        self.addCleanup(self._clean)

    def _clean(self):
        for name in os.listdir(self.dir):
            os.unlink(os.path.join(self.dir, name))
        os.rmdir(self.dir)

    def test_mode_0600_and_replaced_whole(self):
        path = os.path.join(self.dir, "server.json")
        with open(path, "w", encoding="utf-8") as handle:
            handle.write("{}")
        os.chmod(path, 0o644)
        control.write_state(self.dir, {"pid": 1, "control_url": "http://127.0.0.1:1", "token": "t" * 64})
        self.assertEqual(stat.S_IMODE(os.stat(path).st_mode), 0o600)
        self.assertEqual(control.read_state(self.dir)["token"], "t" * 64)
        self.assertEqual(os.listdir(self.dir), ["server.json"])  # no temporary file left

    def test_removed_only_when_ours(self):
        control.write_state(self.dir, {"pid": 4242})
        control.remove_state(self.dir, pid=4343)
        self.assertTrue(os.path.exists(os.path.join(self.dir, "server.json")))
        control.remove_state(self.dir, pid=4242)
        self.assertFalse(os.path.exists(os.path.join(self.dir, "server.json")))
        control.remove_state(self.dir, pid=4242)  # gone already: no error

    def test_client_refusals(self):
        with self.assertRaises(control.ControlError) as caught:
            control.Client(self.dir)
        self.assertIn("no fake running", str(caught.exception))
        control.write_state(self.dir, {"pid": 1, "control_url": "http://192.0.2.7:8095", "token": "x"})
        with self.assertRaises(control.ControlError) as caught:
            control.Client(self.dir)
        self.assertIn("127.0.0.1 only", str(caught.exception))
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))  # bound, never listening: refuses, and no other test can take the port
            port = s.getsockname()[1]
            control.write_state(self.dir, {"pid": 1, "control_url": "http://127.0.0.1:%d" % port, "token": "x"})
            with self.assertRaises(control.ControlError) as caught:
                control.Client(self.dir).call("GET", "/projectors")
        self.assertIn("does not answer", str(caught.exception))
        # Something else on the port (here a PJLink greeting) is no answer either.
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            s.listen(1)
            port = s.getsockname()[1]
            control.write_state(self.dir, {"pid": 1, "control_url": "http://127.0.0.1:%d" % port, "token": "x"})

            def greet():
                conn, _ = s.accept()
                with conn:
                    conn.sendall(b"PJLINK 0 \r")
                    conn.recv(4096)

            t = threading.Thread(target=greet, daemon=True)
            t.start()
            with self.assertRaises(control.ControlError) as caught:
                control.Client(self.dir, timeout=2).call("GET", "/projectors")
            t.join(timeout=3)
        self.assertIn("does not answer", str(caught.exception))

    def test_server_json_of_a_served_fake(self):
        """What tools/fakepj.py serve writes, and that stopping removes it (the CLI's tests run the real process)."""
        fake = Fake(self)
        info = control.read_state(fake.dir)
        self.assertEqual(stat.S_IMODE(os.stat(control.state_path(fake.dir)).st_mode), 0o600)
        self.assertEqual(info["control_url"], fake.ctl.url)
        control.remove_state(fake.dir, pid=os.getpid())
        self.assertFalse(os.path.exists(control.state_path(fake.dir)))


class TwoFakesTest(unittest.TestCase):
    def test_two_at_once(self):
        one, two = Fake(self), Fake(self)
        self.assertNotEqual(one.dir, two.dir)
        self.assertNotEqual(one.ctl.port, two.ctl.port)
        self.assertNotEqual(one.ctl.token, two.ctl.token)
        one.post("/set", path="settings.name", value="One")
        two.post("/set", path="settings.name", value="Two")
        self.assertEqual(one.get("/state", path="settings.name")["value"], "One")
        self.assertEqual(two.get("/state", path="settings.name")["value"], "Two")
        # One's token does not open the other.
        status, _ = raw(two.ctl.port, "GET", "/state", {"Host": "127.0.0.1:%d" % two.ctl.port,
                                                         control.TOKEN_HEADER: one.ctl.token})  # fmt: skip
        self.assertEqual(status, 403)
        one.post("/key", key="power")
        self.assertTrue(one.post("/wait", path="power", equals="standby", timeout_s=10)["ok"])
        self.assertEqual(two.get("/state", path="power")["value"], "on")


class NothingLeaksTest(unittest.TestCase):
    def test_no_thread_left(self):
        before = {t.ident for t in threading.enumerate()}
        with contextlib.ExitStack() as stack:
            pj = fake_server.start(time_scale=SCALE)
            stack.callback(pj.stop)
            ctl = pj.control()
            stack.callback(ctl.stop)
            ctl.controller.bridge.open()
        deadline = time.monotonic() + 3
        while time.monotonic() < deadline:
            left = [t for t in threading.enumerate() if t.ident not in before and t.is_alive()]
            if not left:
                break
            time.sleep(0.05)
        self.assertEqual([t.name for t in left], [])


if __name__ == "__main__":
    unittest.main()

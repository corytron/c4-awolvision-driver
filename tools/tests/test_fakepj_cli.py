"""Unit tests for tools/fakepj.py, the fake projector's command line (docs/fake-projector-design.md §6.3): each
subcommand through `python3 -I tools/fakepj.py` against a fake on free ports, and the exit codes (0 on success, 1 on
a refusal or an unreachable fake, 2 on usage).

One fake runs per test class (`serve` on 127.0.0.1, every port 0, its own temporary state directory, --time-scale
20); the commands run as separate processes, as an owner or tools/e2e_projector.sh runs them. The token never shows
in any command's output.

Run: python3 -B -m unittest discover -s tools/tests -p test_fakepj_cli.py -v
"""

import base64
import contextlib
import importlib.util
import io
import json
import os
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, TOOLS)

from fakepj import control  # noqa: E402

ROOT = os.path.dirname(TOOLS)
CLI = os.path.join(TOOLS, "fakepj.py")
SPEC = "ltv3500pro,pjlink=0,k01=0,udp=0,wol=0"
SCALE = "20"


def load_cli():
    """tools/fakepj.py as a module (its name is the package's, so it is loaded from its path)."""
    spec = importlib.util.spec_from_file_location("fakepj_cli", CLI)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def run(state_dir, *args, timeout=30):
    """(exit code, stdout, stderr) of one command."""
    done = subprocess.run(
        [sys.executable, "-I", CLI, "--state-dir", state_dir, *args],
        capture_output=True,
        text=True,
        timeout=timeout,
        cwd=ROOT,
    )
    return done.returncode, done.stdout, done.stderr


class Serve:
    """`fakepj.py serve` in the background with its own state directory; stopped and cleaned at the end."""

    def __init__(self, case, *extra):
        self.dir = tempfile.mkdtemp(prefix="fakepj-cli-")
        case.addCleanup(shutil.rmtree, self.dir, True)
        self.out = open(os.path.join(self.dir, "serve.out"), "w+", encoding="utf-8")  # noqa: SIM115
        case.addCleanup(self.out.close)
        args = ["serve", "--control-port", "0", "--pj", SPEC, "--time-scale", SCALE, "--quiet", *extra]
        self.proc = subprocess.Popen(
            [sys.executable, "-I", CLI, "--state-dir", os.path.join(self.dir, "state"), *args],
            stdout=self.out,
            stderr=subprocess.STDOUT,
            cwd=ROOT,
        )
        case.addCleanup(self.kill)
        self.state = os.path.join(self.dir, "state")
        self.server_json = os.path.join(self.state, "server.json")
        deadline = time.monotonic() + 20
        while not os.path.exists(self.server_json):
            if self.proc.poll() is not None or time.monotonic() > deadline:
                self.kill()
                raise AssertionError("serve did not start:\n" + self.output())
            time.sleep(0.05)
        with open(self.server_json, encoding="utf-8") as handle:
            self.info = json.load(handle)

    def output(self):
        self.out.flush()
        with open(self.out.name, encoding="utf-8") as handle:
            return handle.read()

    def kill(self):
        if self.proc.poll() is None:
            self.proc.send_signal(signal.SIGTERM)
            try:
                self.proc.wait(10)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait(5)


class CliTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        holder = unittest.TestCase()
        cls.fake = Serve(holder)
        cls._holder = holder

    @classmethod
    def tearDownClass(cls):
        cls._holder.doCleanups()

    def cli(self, *args, code=0, timeout=30):
        rc, out, err = run(self.fake.state, *args, timeout=timeout)
        self.assertEqual(rc, code, "fakepj.py %s -> %d\nstdout: %s\nstderr: %s" % (" ".join(args), rc, out, err))
        self.assertNotIn(self.fake.info["token"], out + err)
        return out, err

    def test_server_json(self):
        self.assertEqual(stat.S_IMODE(os.stat(self.fake.server_json).st_mode), 0o600)
        info = self.fake.info
        self.assertTrue(info["control_url"].startswith("http://127.0.0.1:"))
        self.assertEqual(info["pid"], self.fake.proc.pid)
        self.assertFalse(info["live"])
        self.assertIn("silent_supported", info)
        (pj,) = info["projectors"]
        self.assertEqual((pj["id"], pj["profile"], pj["mac"], pj["bind"]), ("pj1", "ltv3500pro", "00:00:5e:00:53:01",
                                                                             "127.0.0.1"))  # fmt: skip
        for name in ("pjlink", "k01", "udp"):
            self.assertGreater(pj["ports"][name], 0)
        self.assertEqual(len(pj["ports"]["wol"]), 1)
        self.assertNotIn(info["token"], self.fake.output())

    def test_projectors_and_state(self):
        out, _ = self.cli("projectors")
        self.assertEqual(json.loads(out)["projectors"][0]["id"], "pj1")
        out, _ = self.cli("state")
        self.assertIn("power", json.loads(out))
        out, _ = self.cli("state", "--path", "identity.inf2", "--pj", "pj1")
        self.assertEqual(json.loads(out), {"path": "identity.inf2", "value": "LTV-3500Pro"})
        _, err = self.cli("state", "--pj", "pj9", code=1)
        self.assertIn("no projector", err)

    def test_set_key_event_wait(self):
        self.cli("set", "settings.name", "Theatre")
        out, _ = self.cli("state", "--path", "settings.name")
        self.assertEqual(json.loads(out)["value"], "Theatre")
        self.cli("set", "settings.name", "AWOL")
        out, _ = self.cli("key", "vol_down", "--repeat", "2")
        self.assertTrue(json.loads(out)["ok"])
        self.cli("key", "vol_up", "--repeat", "2")
        out, _ = self.cli("event", "signal", "source=hdmi3", "timing=1920 1080")
        self.assertEqual(json.loads(out)["state"]["signal"]["hdmi3"], "1920 1080")
        out, _ = self.cli("wait", "volume", "20", "--timeout", "5")
        self.assertTrue(json.loads(out)["ok"])
        _, err = self.cli("wait", "power", "off", "--timeout", "0.2", code=1)
        self.assertIn("still", err)
        _, err = self.cli("key", "teleport", code=1)
        self.assertIn("unknown key", err)
        _, err = self.cli("event", "signal", "notpair", code=2)
        self.assertIn("KEY=VALUE", err)

    def test_fault_profile(self):
        out, _ = self.cli("fault", "greeting_delay", "ms=50", "--count", "2")
        fault = json.loads(out)["fault"]
        self.assertEqual((fault["kind"], fault["count"], fault["params"]["ms"]), ("greeting_delay", 2, 50))
        out, _ = self.cli("fault", "reply_delay", "--server", "k01", "--match", "power_off")
        self.assertEqual(json.loads(out)["fault"]["match"], "power_off")
        out, _ = self.cli("fault", "clear", "reply_delay")
        self.assertEqual(json.loads(out)["cleared"], 1)
        out, _ = self.cli("fault", "clear")
        self.assertEqual(json.loads(out)["cleared"], 1)
        _, err = self.cli("fault", "gremlins", code=1)
        self.assertIn("no fault", err)
        out, _ = self.cli("profile", "--set", "pjlink.errors=spec")
        self.assertEqual(json.loads(out)["switches"]["pjlink.errors"], "spec")
        out, _ = self.cli("profile", "ltv3500pro")
        self.assertEqual(json.loads(out)["profile"], "ltv3500pro")

    def test_mark_log_count(self):
        out, _ = self.cli("mark", "cli test")
        seq = int(out)
        self.cli("key", "home")
        self.cli("key", "back")
        out, _ = self.cli("count", "--action", "foreground:home", "--since", str(seq))
        self.assertEqual(out.strip(), "1")
        out, _ = self.cli("count", "--kind", "exec", "--server", "pjlink", "--since", str(seq))
        self.assertEqual(out.strip(), "0")
        out, _ = self.cli("log", "--since", str(seq), "--json", "-n", "100")
        entries = [json.loads(line) for line in out.splitlines()]
        self.assertTrue(entries)
        self.assertTrue(all(e["seq"] > seq for e in entries))
        out, _ = self.cli("log", "--since", str(seq - 1), "--kind", "mark")
        self.assertIn("cli test", out)
        self.assertEqual(len(out.splitlines()), 1)
        out, _ = self.cli("log", "-n", "2")
        self.assertEqual(len(out.splitlines()), 2)

    def test_usage_errors(self):
        _, err = self.cli("teleport", code=2)
        self.assertIn("invalid choice", err)
        self.cli(code=2)
        self.cli("key", code=2)
        self.cli("count", "--since", "x", code=2)

    def test_log_follow(self):
        proc = subprocess.Popen(
            [sys.executable, "-I", CLI, "--state-dir", self.fake.state, "log", "--follow", "-n", "0", "--json"],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            cwd=ROOT,
        )
        try:
            time.sleep(0.5)
            self.cli("mark", "followed")
            deadline = time.monotonic() + 5
            line = ""
            while "followed" not in line and time.monotonic() < deadline:
                line = proc.stdout.readline()
            self.assertIn("followed", line)
        finally:
            proc.terminate()
            proc.communicate(timeout=5)


class StopTest(unittest.TestCase):
    def test_stop_removes_server_json(self):
        fake = Serve(self)
        rc, out, err = run(fake.state, "stop")
        self.assertEqual(rc, 0, err)
        self.assertEqual(json.loads(out), {"ok": True})
        self.assertEqual(fake.proc.wait(10), 0)
        self.assertFalse(os.path.exists(fake.server_json))
        self.assertIn("fakepj: stopped", fake.output())
        rc, _, err = run(fake.state, "state")
        self.assertEqual(rc, 1)
        self.assertIn("no fake running", err)

    def test_sigterm_removes_server_json(self):
        fake = Serve(self)
        fake.proc.send_signal(signal.SIGTERM)
        self.assertEqual(fake.proc.wait(10), 0)
        self.assertFalse(os.path.exists(fake.server_json))

    def test_unreachable(self):
        d = tempfile.mkdtemp(prefix="fakepj-cli-")
        self.addCleanup(shutil.rmtree, d, True)
        rc, _, err = run(d, "projectors")
        self.assertEqual(rc, 1)
        self.assertIn("no fake running", err)
        fake = Serve(self)
        fake.proc.kill()  # gone without removing server.json
        fake.proc.wait(10)
        rc, _, err = run(fake.state, "projectors")
        self.assertEqual(rc, 1)
        self.assertIn("does not answer", err)


class ServeRefusalsTest(unittest.TestCase):
    """Refused before anything binds: exit 2, no server.json."""

    def refuse(self, *args):
        d = tempfile.mkdtemp(prefix="fakepj-cli-")
        self.addCleanup(shutil.rmtree, d, True)
        rc, out, err = run(d, "serve", "--control-port", "0", *args, timeout=20)
        self.assertEqual(rc, 2, out + err)
        self.assertFalse(os.path.exists(os.path.join(d, "server.json")))
        return err

    def test_refusals(self):
        self.assertIn("needs --live", self.refuse("--bind", "192.0.2.7", "--pj", SPEC))
        self.assertIn("needs --live", self.refuse("--notify", "10.0.2.10:4352", "--pj", SPEC))
        self.assertIn("IPv4", self.refuse("--bind", "projector.example", "--pj", SPEC))
        self.assertIn("starts with its profile", self.refuse("--pj", "pjlink=0"))
        self.assertIn("--pj takes", self.refuse("--pj", "ltv3500pro,colour=red"))
        self.assertIn("share an id", self.refuse("--pj", SPEC + ",id=a", "--pj", SPEC + ",id=a"))
        self.assertIn("port", self.refuse("--pj", "ltv3500pro,pjlink=70000"))
        self.assertIn("above 0", self.refuse("--pj", SPEC, "--time-scale", "0"))

    def test_unknown_profile_is_a_refusal(self):
        d = tempfile.mkdtemp(prefix="fakepj-cli-")
        self.addCleanup(shutil.rmtree, d, True)
        rc, out, err = run(d, "serve", "--control-port", "0", "--pj", "nosuchprofile,pjlink=0,k01=0,udp=0,wol=0")
        self.assertEqual(rc, 1, out + err)
        self.assertFalse(os.path.exists(os.path.join(d, "server.json")))


class HostLabelsTest(unittest.TestCase):
    def test_serve_reports_the_labels_of_each_projector(self):
        fake = Serve.__new__(Serve)  # Serve takes one fixed --pj: start two projectors by hand
        fake.dir = tempfile.mkdtemp(prefix="fakepj-cli-")
        self.addCleanup(shutil.rmtree, fake.dir, True)
        state = os.path.join(fake.dir, "state")
        out = open(os.path.join(fake.dir, "serve.out"), "w+", encoding="utf-8")  # noqa: SIM115
        self.addCleanup(out.close)
        proc = subprocess.Popen(
            [sys.executable, "-I", CLI, "--state-dir", state, "serve", "--control-port", "0", "--time-scale", SCALE,
             "--quiet", "--pj", "ltv3500pro,id=pj1,host=10.0.2.160,pjlink=0,k01=0,udp=0,wol=0",
             "--pj", "ltv3500pro,id=pj2,mac=00:00:5e:00:53:02,host=10.0.2.162,also=10.0.2.161,pjlink=0,k01=0,udp=0"],
            stdout=out, stderr=subprocess.STDOUT, cwd=ROOT,
        )  # fmt: skip
        self.addCleanup(lambda: (proc.terminate(), proc.wait(10)))
        deadline = time.monotonic() + 20
        while not os.path.exists(os.path.join(state, "server.json")):
            self.assertIsNone(proc.poll(), "serve exited")
            self.assertLess(time.monotonic(), deadline, "serve did not start")
            time.sleep(0.05)
        rc, text, err = run(state, "state", "--pj", "pj2")
        self.assertEqual(rc, 0, err)
        document = json.loads(text)
        self.assertEqual((document["host"], document["hosts"]), ("10.0.2.162", ["10.0.2.161", "10.0.2.162"]))
        rc, text, _ = run(state, "state", "--pj", "pj1", "--path", "hosts")
        self.assertEqual((rc, json.loads(text)["value"]), (0, ["10.0.2.160"]))


class TwoServesTest(unittest.TestCase):
    def test_two_fakes_with_their_own_state(self):
        one, two = Serve(self), Serve(self, "--start", "standby")
        self.assertNotEqual(one.info["control_url"], two.info["control_url"])
        rc, out, _ = run(one.state, "state", "--path", "power")
        self.assertEqual((rc, json.loads(out)["value"]), (0, "on"))
        rc, out, _ = run(two.state, "state", "--path", "power")
        self.assertEqual((rc, json.loads(out)["value"]), (0, "standby"))


class AddressCliTest(unittest.TestCase):
    """The address event and a forged datagram from the command line (2026-12-03, address-follow §12.7)."""

    OLD, NEW, SECOND = "10.0.2.160", "10.0.2.161", "10.0.2.162"

    def setUp(self):
        self.fake = Serve(self)
        self.client = control.Client(self.fake.state)
        self.session = self.client.call("POST", "/bridge/open")["session"]
        self.client.call("POST", "/bridge/route", {"session": self.session, "host": self.OLD, "pj": "pj1"})
        self.client.call("POST", "/bridge/udp_listen", {"session": self.session, "port": 4352})

    def cli(self, *args, code=0):
        rc, out, err = run(self.fake.state, *args)
        self.assertEqual(rc, code, "fakepj.py %s -> %d\nstdout: %s\nstderr: %s" % (" ".join(args), rc, out, err))
        self.assertNotIn(self.fake.info["token"], out + err)
        return out, err

    def datagrams(self, until, timeout=5.0):
        seen, end = [], time.monotonic() + timeout
        while time.monotonic() < end:
            events = self.client.call("POST", "/bridge/poll", {"session": self.session, "wait_ms": 100})["events"]
            seen += [e for e in events if e["kind"] == "datagram"]
            if until(seen):
                break
        return [(base64.b64decode(e["data_b64"]), e["from_host"], e["from_port"], e["port"]) for e in seen]

    def test_event_address_with_down_s_and_notify(self):
        out, _ = self.cli("event", "address", "host=" + self.NEW, "down_s=1", "notify=true")
        self.assertEqual(json.loads(out)["state"]["host"], self.NEW)
        got = self.datagrams(bool)  # each notification leaves a socket of its own: the source port is not 4352
        self.assertEqual([(data, host, port) for data, host, _from_port, port in got],
                         [(b"%2LKUP=00:00:5E:00:53:01\r", self.NEW, 4352)])  # fmt: skip

    def test_event_address_with_a_host_alone_notifies_nothing(self):
        self.cli("event", "address", "host=" + self.NEW)
        self.assertEqual(self.datagrams(bool, timeout=0.5), [])

    def test_event_address_refusals_are_exit_1(self):
        out, err = self.cli("event", "address", "host=pj.example", code=1)
        self.assertIn("IPv4", err)
        for number in ("5", "true", "2130706433"):  # JSON on the command line: a number is no address
            out, err = self.cli("event", "address", "host=" + number, code=1)
            self.assertIn("IPv4", err)
        out, err = self.cli("inject", "5", "x", code=1)
        self.assertIn("IPv4", err)
        self.cli("event", "address", "down_s=1", code=1)

    def test_inject(self):
        out, _ = self.cli("inject", self.SECOND, "%2LKUP=00:00:5E:00:53:01\\r")
        self.assertEqual(json.loads(out), {"delivered": 1, "ok": True})
        self.assertEqual(self.datagrams(bool), [(b"%2LKUP=00:00:5E:00:53:01\r", self.SECOND, 4352, 4352)])
        self.cli("inject", self.SECOND, "\\x00\\xffA", "--from-port", "40000", "--port", "4352")
        self.assertEqual(self.datagrams(bool), [(b"\x00\xffA", self.SECOND, 40000, 4352)])
        out, _ = self.cli("inject", self.SECOND, "x", "--port", "5000")
        self.assertEqual(json.loads(out)["delivered"], 0, "nobody listens on 5000")
        out, _ = self.cli("inject", self.SECOND, "y", "--session", self.session, "--pj", "pj1")
        self.assertEqual(json.loads(out)["delivered"], 1)
        self.assertEqual(self.datagrams(bool), [(b"y", self.SECOND, 4352, 4352)])
        # PU8: each forgery is one `control` entry; none is a datagram the projector sent
        rc, out, _ = run(self.fake.state, "count", "--kind", "control", "--server", "control")
        self.assertGreaterEqual(int(out), 4, "each forgery is in the log")
        rc, out, _ = run(self.fake.state, "log", "--kind", "control", "-n", "100")
        self.assertEqual(out.count("inject from %s" % self.SECOND), 4)
        rc, out, _ = run(self.fake.state, "count", "--kind", "datagram_out", "--server", "udp")
        self.assertEqual((rc, int(out)), (0, 0), "the projector sent none of them")

    def test_there_is_one_name_for_the_forged_datagram(self):
        rc, _, err = run(self.fake.state, "inject-datagram", self.SECOND, "x")
        self.assertEqual(rc, 2, err)
        self.assertIn("invalid choice", err)

    def test_inject_usage(self):
        rc, _, err = run(self.fake.state, "inject", self.SECOND, "bad\\q")
        self.assertEqual(rc, 2, err)
        self.assertIn("DATA", err)
        rc, _, err = run(self.fake.state, "inject", "a name", "x")
        self.assertEqual(rc, 1, err)
        self.assertIn("IPv4", err)
        rc, _, _ = run(self.fake.state, "inject", self.SECOND)
        self.assertEqual(rc, 2, "DATA is needed")


class InProcessTest(unittest.TestCase):
    """What needs no fake: the SPEC parser and the forwarding of `conform`."""

    def setUp(self):
        self.cli = load_cli()

    def test_spec(self):
        spec = self.cli.parse_spec("fixed,id=b,mac=00:00:5e:00:53:02,pjlink=0,k01=14660,udp=0,wol=9", 1)
        self.assertEqual(
            spec,
            {"profile": "fixed", "id": "b", "mac": "00:00:5e:00:53:02",
             "ports": {"pjlink": 0, "k01": 14660, "udp": 0}, "wol": [9], "host": None, "also": []},
        )  # fmt: skip
        self.assertEqual(self.cli.parse_spec("ltv3500pro", 2)["id"], "pj2")
        for bad in ("", "pjlink=0", "ltv3500pro,id=", "ltv3500pro,id=a b", "ltv3500pro,pjlink", "x,k01=-1"):
            with self.assertRaises(self.cli.UsageError):
                self.cli.parse_spec(bad, 1)

    def test_spec_host_labels(self):
        spec = self.cli.parse_spec("ltv3500pro,id=pj2,host=10.0.2.162,also=10.0.2.161+10.0.2.170", 2)
        self.assertEqual((spec["host"], spec["also"]), ("10.0.2.162", ["10.0.2.161", "10.0.2.170"]))
        for bad in ("host=pj.example", "host=", "also=10.0.2.161+x", "also=", "host=10.0.2.1621"):
            with self.subTest(bad=bad), self.assertRaises(self.cli.UsageError):
                self.cli.parse_spec("ltv3500pro," + bad, 1)

    def test_values_are_json_when_they_parse(self):
        self.assertEqual(
            self.cli._pairs(["a=1", "b=true", 'c="x"', "d=text", 'e={"k": 2}', "f=a=b"]),
            {"a": 1, "b": True, "c": "x", "d": "text", "e": {"k": 2}, "f": "a=b"},
        )

    def test_conform_forwards(self):
        fake_conformance = mock.Mock()
        fake_conformance.main.return_value = 0
        package = sys.modules.get("fakepj")
        with mock.patch.dict(sys.modules, {"fakepj.conformance": fake_conformance}):
            if package is not None:
                with mock.patch.object(package, "conformance", fake_conformance, create=True):
                    rc = self.cli.main(["conform", "diff", "a.json", "b.json", "--report", "r.md"])
            else:
                rc = self.cli.main(["conform", "diff", "a.json", "b.json", "--report", "r.md"])
        self.assertEqual(rc, 0)
        fake_conformance.main.assert_called_once_with(["diff", "a.json", "b.json", "--report", "r.md"])

    def test_usage_exit_code(self):
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as caught:
            self.cli.main(["serve", "--start", "sideways"])
        self.assertEqual(caught.exception.code, 2)


if __name__ == "__main__":
    unittest.main()

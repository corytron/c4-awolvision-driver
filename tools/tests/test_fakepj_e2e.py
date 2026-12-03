"""Unit tests for tools/e2e_projector.sh's reading of a script's own settings (docs/fake-projector-design.md §7.6,
the amendment of 2026-12-03): the `-- e2e:fake` lines that make the script's fake (one --pj each: a second projector in
the one session) and the `-- e2e:routes` line that routes the script's bridge session at its start.

The runner is run for real on small Lua scripts of this file (written to a temporary directory), against fakes on
127.0.0.1 with the ports the system picks: it needs lua5.1, curl and listening sockets, so the tests skip without
them, as the `e2e` check does not run in CI. A bad setting must stop the run before any fake starts (exit 2).

Placeholders only: projectors 10.0.2.160 and 10.0.2.162, MAC 00:00:5e:00:53:02.

Run: python3 -m unittest tools.tests.test_fakepj_e2e -v
"""

import os
import re
import shutil
import subprocess
import tempfile
import unittest

TOOLS = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ROOT = os.path.dirname(TOOLS)
RUNNER = os.path.join(TOOLS, "e2e_projector.sh")

NEEDED = ("lua5.1", "curl", "python3", "bash")
MISSING = [tool for tool in NEEDED if shutil.which(tool) is None]
if not MISSING:  # the Lua side needs dkjson (busted's own), which a CI job without busted may lack
    _probe = subprocess.run(
        ["lua5.1", "-e", "package.path = 'tests/?.lua;src/?.lua;' .. package.path; require('helpers.real_net')"],
        capture_output=True,
        text=True,
        cwd=ROOT,
        check=False,
    )
    if _probe.returncode != 0:
        MISSING = ["helpers.real_net (its Lua libraries)"]

# What a script of this file does: say what its session was given (the projectors of its fake, the routes it holds,
# which of them answers), then print the summary the runner reads.
CHECKER = r"""
package.path = "tests/?.lua;src/?.lua;" .. package.path
local fake = require("helpers.fake_c4")
local real_net = require("helpers.real_net")
local c4 = fake.install_c4()
local T = real_net.new({ state_dir = os.getenv("E2E_STATE_DIR"), c4 = c4 })
local ids = {}
for _, p in ipairs(T:control_get("projectors").projectors) do
	ids[#ids + 1] = p.id .. "=" .. p.mac
end
print("PASS projectors " .. table.concat(ids, ","))
print("PASS routes [" .. tostring(os.getenv("E2E_ROUTES")) .. "]")
local answered = {}
for _, host in ipairs({ "10.0.2.160", "10.0.2.162" }) do
	T:tcp_connect({ id = host, host = host, port = 4352 })
	local up = false
	T.on_event = function(ev) if ev.id == host and ev.kind == "connected" then up = true end end
	T:run_until(function() return up end, 3000)
	answered[#answered + 1] = host .. ":" .. tostring(up)
end
print("PASS answers " .. table.concat(answered, ","))
local state = T:control_get("state", { pj = "pj1", path = "host" }).value
print("PASS host " .. tostring(state))
T:close()
print("e2e: 4 passed, 0 failed, 0 skipped")
"""


@unittest.skipIf(MISSING, "needs %s" % ", ".join(MISSING))
class SettingsTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="fakepj-e2e-test-")
        self.addCleanup(shutil.rmtree, self.tmp, True)

    def script(self, settings, name="check.lua", body=CHECKER):
        path = os.path.join(self.tmp, name)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write("\n".join(settings) + "\n" + body)
        return path

    def run_runner(self, *scripts, timeout=60):
        env = dict(os.environ, E2E_FAKEPJ_TIME_SCALE="20", TMPDIR=self.tmp)
        args = []
        for script in scripts:
            args += ["--script", script]
        done = subprocess.run(
            ["bash", RUNNER, *args], capture_output=True, text=True, timeout=timeout, cwd=ROOT, env=env, check=False
        )
        return done.returncode, done.stdout, done.stderr

    def test_a_script_without_settings_gets_one_projector_and_no_routes(self):
        code, out, err = self.run_runner(self.script([]))
        self.assertEqual(code, 0, out + err)
        self.assertRegex(out, r"PASS projectors pj1=00:00:5e:00:53:01\n")
        self.assertIn("PASS routes []", out)
        self.assertIn("PASS answers 10.0.2.160:false,10.0.2.162:false", out, "nothing routed: every address silent")

    def test_the_fake_and_the_routes_are_the_scripts_own(self):
        settings = [
            "-- e2e:fake --pj ltv3500pro,id=pj1,host=10.0.2.160,pjlink=0,k01=0,udp=0,wol=0",
            "-- e2e:fake --pj ltv3500pro,id=pj2,mac=00:00:5e:00:53:02,host=10.0.2.162,pjlink=0,k01=0,udp=0,wol=0",
            "-- e2e:routes 10.0.2.160=pj1,10.0.2.162=pj2",
        ]
        code, out, err = self.run_runner(self.script(settings))
        self.assertEqual(code, 0, out + err)
        self.assertRegex(out, r"PASS projectors pj1=00:00:5e:00:53:01,pj2=00:00:5e:00:53:02\n")
        self.assertIn("PASS routes [10.0.2.160=pj1,10.0.2.162=pj2]", out)
        self.assertIn("PASS answers 10.0.2.160:true,10.0.2.162:true", out)
        self.assertIn("PASS host 10.0.2.160", out)

    def test_several_routes_lines_add_up_and_a_kind_may_follow(self):
        settings = [
            "-- e2e:fake --pj ltv3500pro,id=pj1,pjlink=0,k01=0,udp=0,wol=0",
            "-- e2e:routes 10.0.2.160=pj1",
            "-- e2e:routes 10.0.2.162=pj1:silent",
        ]
        code, out, err = self.run_runner(self.script(settings))
        self.assertEqual(code, 0, out + err)
        self.assertIn("PASS routes [10.0.2.160=pj1,10.0.2.162=pj1:silent]", out)
        self.assertIn("PASS answers 10.0.2.160:true,10.0.2.162:false", out)

    def test_each_script_has_its_own_fake(self):
        one = self.script(["-- e2e:fake --pj ltv3500pro,id=pj1,pjlink=0,k01=0,udp=0,wol=0"], "one.lua")
        two = self.script(
            [
                "-- e2e:fake --pj ltv3500pro,id=pj1,pjlink=0,k01=0,udp=0,wol=0",
                "-- e2e:fake --pj ltv3500pro,id=pj2,mac=00:00:5e:00:53:02,pjlink=0,k01=0,udp=0,wol=0",
            ],
            "two.lua",
        )
        code, out, err = self.run_runner(one, two)
        self.assertEqual(code, 0, out + err)
        self.assertEqual(len(re.findall(r"PASS projectors ", out)), 2)
        self.assertIn("pj1=00:00:5e:00:53:01\n", out)
        self.assertIn("pj1=00:00:5e:00:53:01,pj2=00:00:5e:00:53:02\n", out)
        self.assertIn("e2e total: 8 passed, 0 failed, 0 skipped", out)

    def test_fake_arguments_that_a_script_may_carry(self):
        settings = ["-- e2e:fake --pj ltv3500pro,id=pj1,pjlink=0,k01=0,udp=0,wol=0 --start standby"]
        code, out, err = self.run_runner(self.script(settings))
        self.assertEqual(code, 0, out + err)

    def test_a_bad_setting_stops_the_run_before_any_fake_starts(self):
        for settings, words in (
            (["-- e2e:fake --live"], "may carry"),
            (["-- e2e:fake --bind 192.0.2.7"], "may carry"),
            (["-- e2e:fake --control-port 8095"], "may carry"),
            (["-- e2e:fake --state-dir x"], "may carry"),
            (["-- e2e:fake --time-scale 1"], "may carry"),
            (["-- e2e:fake --pj"], "ends after"),
            (["-- e2e:fake --pj ltv3500pro;touch_x"], "not a plain word"),
            (["-- e2e:fake --pj $(id)"], "not a plain word"),
            (["-- e2e:routes nonsense"], "is not HOST=PJ"),
            (["-- e2e:routes 10.0.2.160"], "is not HOST=PJ"),
            (["-- e2e:routes 10.0.2.160=pj1;x"], "is not HOST=PJ"),
            (["-- e2e:routes 10.0.2.160=pj1:Silent"], "is not HOST=PJ"),
        ):
            with self.subTest(settings=settings):
                code, out, err = self.run_runner(self.script(settings))
                self.assertEqual(code, 2, out + err)
                self.assertIn(words, err)
                self.assertNotIn("fakepj:", out + err, "no fake started")
        self.assertFalse(os.path.exists(os.path.join(self.tmp, "touch_x")))

    def test_a_setting_that_contradicts_the_scripts_own_projectors_stops_the_run_too(self):
        # The shell is the one place a mistake stops the run before the fakes are up: a route to a projector the
        # script does not declare, a kind that is none, two --pj on one address, a host twice (which would
        # silently overwrite its route), an address the bridge would refuse.
        two = [
            "-- e2e:fake --pj ltv3500pro,id=pj1,host=10.0.2.160,pjlink=0",
            "-- e2e:fake --pj ltv3500pro,id=pj2,host=10.0.2.162,pjlink=0",
        ]
        for settings, words in (
            (["-- e2e:fake --pj ltv3500pro,id=pj1", "-- e2e:routes 10.0.2.160=pj2"], "none of the script's projectors"),
            (["-- e2e:fake --pj ltv3500pro", "-- e2e:routes 10.0.2.160=pj2"], "none of the script's projectors"),
            (["-- e2e:fake --pj ltv3500pro", "-- e2e:routes 10.0.2.160=pj1:quiet"], "fake, silent or refused"),
            (["-- e2e:fake --pj ltv3500pro", "-- e2e:routes 10.0.2.160=pj1:fake,10.0.2.160=pj1"], "routed twice"),
            (
                ["-- e2e:fake --pj ltv3500pro", "-- e2e:routes 10.0.2.160=pj1", "-- e2e:routes 10.0.2.160=pj1:silent"],
                "routed twice",
            ),  # fmt: skip
            (["-- e2e:fake --pj ltv3500pro", "-- e2e:routes 127.0.0.1=pj1"], "not an address the bridge can route"),
            (["-- e2e:fake --pj ltv3500pro", "-- e2e:routes 10.0.2.255=pj1"], "not an address the bridge can route"),
            (["-- e2e:fake --pj ltv3500pro", "-- e2e:routes 224.0.0.9=pj1"], "not an address the bridge can route"),
            (["-- e2e:fake --pj ltv3500pro", "-- e2e:routes 192.0.2.300=pj1"], "not an address the bridge can route"),
            (["-- e2e:fake --pj ltv3500pro", "-- e2e:routes 10.0.02.160=pj1"], "not an address the bridge can route"),
            (
                ["-- e2e:fake --pj ltv3500pro,host=10.0.2.160", "-- e2e:fake --pj ltv3500pro,id=b,host=10.0.2.160"],
                "another --pj's too",
            ),  # fmt: skip
            (
                [
                    "-- e2e:fake --pj ltv3500pro,host=10.0.2.160,also=10.0.2.162",
                    "-- e2e:fake --pj ltv3500pro,id=b,host=10.0.2.161,also=192.0.2.163+10.0.2.162",
                ],
                "another --pj's too",
            ),  # fmt: skip
            (["-- e2e:fake --pj ltv3500pro,host=127.0.0.1"], "not an address the bridge can route"),
            (["-- e2e:fake --pj ltv3500pro,host=10.0.2.255"], "not an address the bridge can route"),
            (["-- e2e:fake --pj ltv3500pro,also=10.0.2.161+10.0.2.161"], "another --pj's too"),
            (["-- e2e:fake --pj ltv3500pro,id=a", "-- e2e:fake --pj ltv3500pro,id=a"], "share the id a"),
            (two + ["-- e2e:routes 10.0.2.160=pj1,10.0.2.162=pj3"], "none of the script's projectors"),
        ):
            with self.subTest(settings=settings):
                code, out, err = self.run_runner(self.script(settings))
                self.assertEqual(code, 2, out + err)
                self.assertIn(words, err)
                self.assertNotIn("fakepj:", out + err, "no fake started")

    def test_the_routes_that_do_agree_with_the_scripts_projectors_pass_the_shell(self):
        settings = [
            "-- e2e:fake --pj ltv3500pro,id=pj1,host=10.0.2.160,also=10.0.2.161+192.0.2.163,pjlink=0,k01=0,udp=0,wol=0",
            "-- e2e:fake --pj ltv3500pro,id=other,mac=00:00:5e:00:53:02,host=10.0.2.162,pjlink=0,k01=0,udp=0,wol=0",
            "-- e2e:routes 10.0.2.160=pj1,10.0.2.162=other:refused,10.0.2.170=other:silent",
        ]
        code, out, err = self.run_runner(self.script(settings))
        self.assertEqual(code, 0, out + err)
        self.assertIn("PASS routes [10.0.2.160=pj1,10.0.2.162=other:refused,10.0.2.170=other:silent]", out)
        # the ids follow the order when none is given: the second --pj is pj2
        settings = [
            "-- e2e:fake --pj ltv3500pro,pjlink=0,k01=0,udp=0,wol=0,host=10.0.2.160",
            "-- e2e:fake --pj ltv3500pro,mac=00:00:5e:00:53:02,pjlink=0,k01=0,udp=0,wol=0,host=10.0.2.162",
            "-- e2e:routes 10.0.2.160=pj1,10.0.2.162=pj2",
        ]
        code, out, err = self.run_runner(self.script(settings))
        self.assertEqual(code, 0, out + err)

    def test_settings_are_read_from_the_first_sixty_lines_only(self):
        late = ["-- nothing"] * 60 + ["-- e2e:fake --live"]
        code, out, err = self.run_runner(self.script(late))
        self.assertEqual(code, 0, out + err)

    def test_the_help_says_what_the_settings_are(self):
        done = subprocess.run(["bash", RUNNER, "--help"], capture_output=True, text=True, cwd=ROOT, check=False)
        self.assertEqual(done.returncode, 0)
        for word in ("-- e2e:fake ARGS", "-- e2e:routes LIST", "E2E_ROUTES", "dual-homed", "--control-port"):
            self.assertIn(word, done.stdout)


class RealNetRoutesTest(unittest.TestCase):
    """real_net.lua's reading of E2E_ROUTES, which needs no fake: the parser alone, run in lua5.1."""

    @unittest.skipIf(MISSING, "needs %s" % ", ".join(MISSING))
    def test_parse_routes(self):
        code = r"""
package.path = "tests/?.lua;src/?.lua;" .. package.path
local real_net = require("helpers.real_net")
local function show(routes)
	local out = {}
	for _, r in ipairs(routes) do out[#out + 1] = r.host .. "=" .. r.pj .. ":" .. r.kind end
	return table.concat(out, ",")
end
print(show(real_net.parse_routes("10.0.2.160=pj1,10.0.2.162=pj2:silent 10.0.2.161=pj1:refused")))
print(show(real_net.parse_routes("")))
print(show(real_net.parse_routes(nil)))
print(pcall(real_net.parse_routes, "nonsense") and "accepted" or "refused")
print(pcall(real_net.parse_routes, "10.0.2.160=") and "accepted" or "refused")
"""
        done = subprocess.run(["lua5.1", "-e", code], capture_output=True, text=True, cwd=ROOT, check=False)
        self.assertEqual(done.returncode, 0, done.stderr)
        self.assertEqual(
            done.stdout.splitlines(),
            ["10.0.2.160=pj1:fake,10.0.2.162=pj2:silent,10.0.2.161=pj1:refused", "", "", "refused", "refused"],
        )


if __name__ == "__main__":
    unittest.main()

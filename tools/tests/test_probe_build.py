"""Tests of tools/probes/build.sh, the builder of the Composer probes (tools/probes/README.md, "Building"; V64):
what it refuses before it stages anything, that a refusal changes nothing, what a failed run leaves behind, the
update-in-place options, and the packages it makes. The Python program embedded in build.sh is run in this process
(its refusals are `sys.exit(message)` calls, caught here) and the script itself is run end to end over scratch
copies of the tree, so the repository's own build/ is never touched. Nothing is sent to any network; the packager
(dp3) is needed only by the tests that build real packages, which skip without it.

Run: python3 -m unittest discover -s tools/tests -p test_probe_build.py -v
"""

import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
import zipfile
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BUILD_SH = os.path.join(ROOT, "tools", "probes", "build.sh")
DP3 = os.environ.get("DP3", os.path.expanduser("~/c4-tools/drivers-driverpackager/dp3/driverpackager.py"))
NEEDS_DP3 = unittest.skipUnless(os.path.isfile(DP3), "the dp3 packager is not installed")
TV_CALL = 'call("AllowExecute", false)'
NET_CALL = 'call(C4, "AllowExecute", false)'
ICON_SM = "src/awol_ltv3500/www/images/devices_sm/awol_ltv3500_16.png"
ICON_LG = "src/awol_ltv3500/www/images/devices_lg/awol_ltv3500_32.png"


def load_embedded():
    """The Python program of build.sh as a namespace, without the line that runs its command line."""
    with open(BUILD_SH, encoding="utf-8") as f:
        source = re.search(r"<<'PY_END' \|\| true\n(.*?)\nPY_END\n", f.read(), re.S).group(1)
    source = source.rsplit("\nmain(sys.argv[1:])", 1)[0] + "\n"
    namespace = {"__name__": "probe_build_embedded"}
    exec(compile(source, "build.sh:PROBE_PY", "exec"), namespace)
    return namespace


EMBEDDED = load_embedded()


def copy_tree(dest):
    """What build.sh reads, in a scratch folder: the probes, src/, LICENSE, NOTICE and make_icons.py."""
    shutil.copytree(
        os.path.join(ROOT, "tools", "probes"),
        os.path.join(dest, "tools", "probes"),
        ignore=shutil.ignore_patterns("__pycache__", "*.pyc"),
    )
    shutil.copytree(os.path.join(ROOT, "src"), os.path.join(dest, "src"))
    for name in ("LICENSE", "NOTICE", os.path.join("tools", "make_icons.py")):
        shutil.copy(os.path.join(ROOT, name), os.path.join(dest, name))


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def write(path, text):
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


class Tree(unittest.TestCase):
    """A scratch copy of the tree per test, and helpers to change it and to run the builder over it."""

    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="probe-build-test-")
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        self.root = os.path.join(self.tmp, "tree")
        copy_tree(self.root)
        self.navigator = os.path.join(self.tmp, "navigator")
        os.mkdir(self.navigator)

    def path(self, *parts):
        return os.path.join(self.root, *parts)

    def edit(self, rel, old, new):
        path = self.path(*rel.split("/"))
        text = read(path)
        self.assertEqual(text.count(old), 1, "%s: %r is not in the file once" % (rel, old))
        write(path, text.replace(old, new))

    def refusal(self, probes, icons="declared", powerdelay="10"):
        """The message of check() on the scratch tree, which must refuse."""
        releases = [self.path("src", d, "driver.xml") for d in sorted(os.listdir(self.path("src")))]
        releases = [r for r in releases if os.path.isfile(r)]
        options = {"navigator": self.navigator, "icons": icons, "powerdelay": powerdelay}
        with self.assertRaises(SystemExit) as caught:
            EMBEDDED["check"](self.root, options, list(probes), releases)
        return str(caught.exception.code)

    def accepts(self, probes):
        releases = [self.path("src", "awol_ltv3500", "driver.xml")]
        options = {"navigator": self.navigator, "icons": "declared", "powerdelay": "10"}
        EMBEDDED["check"](self.root, options, list(probes), releases)

    def build(self, *args, env=None, dp3=None):
        run_env = dict(os.environ, DP3=dp3 or DP3, PROBE_VERSION="1234")
        run_env.update(env or {})
        return subprocess.run(
            ["bash", self.path("tools", "probes", "build.sh"), *args],
            capture_output=True,
            text=True,
            env=run_env,
            check=False,
        )

    def built(self):
        folder = self.path("build", "probes")
        return sorted(f for f in os.listdir(folder) if f.endswith(".c4z")) if os.path.isdir(folder) else []


class EveryProbeChecks(Tree):
    """The tree as committed passes check(), for every probe."""

    def test_the_tree_as_committed_is_accepted(self):
        self.accepts(EMBEDDED["ORDER"])


class AllowExecute(Tree):
    SPELLINGS = (
        "AllowExecute(true)",
        "C4:AllowExecute(true)",
        'call("AllowExecute", true)',
        'call(C4, "AllowExecute", true)',
        "C4.AllowExecute(C4, true)",
        'call("AllowExecute", flag)',
        'call("AllowExecute", false_flag)',
        "AllowExecute (  true )",
    )

    def test_only_false_is_accepted_in_either_probe_lua(self):
        for rel, probe, call in (
            ("tools/probes/awol_probe_tv/driver.lua", "awol_probe_tv", TV_CALL),
            ("tools/probes/awol_probe_net/driver.lua", "awol_probe_net", NET_CALL),
        ):
            for spelling in self.SPELLINGS:
                with self.subTest(probe=probe, spelling=spelling):
                    self.edit(rel, call, spelling)
                    self.assertIn("AllowExecute", self.refusal([probe]))
                    self.edit(rel, spelling, call)
            self.accepts([probe])

    def test_the_dev_loops_flag_is_refused(self):
        rel = "tools/probes/awol_probe_tv/driver.lua"
        self.edit(rel, TV_CALL, TV_CALL + "\n\tlocal dev = gIsDevelopmentVersionOfDriver")
        self.assertIn("gIsDevelopmentVersionOfDriver", self.refusal(["awol_probe_tv"]))

    def test_the_sdk_page_name_in_a_comment_is_no_call(self):
        pattern = EMBEDDED["OPENS_WINDOW"]
        self.assertIsNone(pattern.search(b"-- [22_miscellaneous/_2-AllowExecute.md, safe in OnDriverInit]"))
        self.assertIsNone(pattern.search(b'call("AllowExecute", false)'))
        self.assertIsNone(pattern.search(b'call(C4, "AllowExecute", false)'))
        self.assertIsNone(pattern.search(b"C4:AllowExecute(false)"))
        self.assertIsNotNone(pattern.search(b"AllowExecute, C4, true"))


class Declarations(Tree):
    def test_an_icon_outside_the_icons_probe_is_refused(self):
        self.edit(
            "tools/probes/awol_probe_tv/driver.xml",
            "<version>1</version>",
            '<version>1</version><small image_source="c4z">images/devices_sm/awol_ltv3500_16.png</small>',
        )
        self.assertIn("declares an icon", self.refusal(["awol_probe_tv"]))

    def test_navigator_display_option_is_refused(self):
        self.edit(
            "tools/probes/awol_probe_icons/driver.xml", "<capabilities>", "<capabilities><navigator_display_option/>"
        )
        self.assertIn("navigator_display_option", self.refusal(["awol_probe_icons"]))

    def test_a_display_folder_with_its_own_lua_or_an_icon_is_refused(self):
        write(self.path("tools", "probes", "awol_probe_projector", "driver.lua"), "-- mine\n")
        self.assertIn("driver.lua", self.refusal(["awol_probe_projector"]))
        os.remove(self.path("tools", "probes", "awol_probe_projector", "driver.lua"))
        write(self.path("tools", "probes", "awol_probe_projector", "icon.png"), "x")
        self.assertIn("icon", self.refusal(["awol_probe_projector"]))

    def test_a_variant_beyond_its_delta_is_refused(self):
        self.edit("tools/probes/awol_probe_projector/driver.xml", ">projector</proxy>", ">tv</proxy>")
        self.assertIn("beyond its declared delta", self.refusal(["awol_probe_projector"]))

    def test_the_fallback_is_the_base_with_four_flags_false_and_nothing_else(self):
        self.edit("tools/probes/awol_probe_fallback/driver.xml", "<has_audio>False<", "<has_audio>True<")
        self.assertIn("beyond its declared delta", self.refusal(["awol_probe_fallback"]))
        self.edit("tools/probes/awol_probe_fallback/driver.xml", "<has_audio>True<", "<has_audio>False<")
        self.edit(
            "tools/probes/awol_probe_fallback/driver.xml",
            "<has_up_down_bass_control>False<",
            "<has_up_down_bass_control>True<",
        )
        self.assertIn("beyond its declared delta", self.refusal(["awol_probe_fallback"]))

    def test_names_must_be_unique_prefixed_and_the_projects(self):
        net = "tools/probes/awol_probe_net/driver.xml"
        tv = read(self.path("tools", "probes", "awol_probe_tv", "driver.xml"))
        tv_name = re.search(r"<name>(.*?)</name>", tv).group(1)
        net_name = re.search(r"<name>(.*?)</name>", read(self.path(*net.split("/")))).group(1)
        self.edit(net, "<name>%s</name>" % net_name, "<name>%s</name>" % tv_name)
        self.assertIn("is also", self.refusal(["awol_probe_tv", "awol_probe_net"]))
        self.edit(net, "<name>%s</name>" % tv_name, "<name>Other: network</name>")
        self.assertIn('must start "AWOL probe: "', self.refusal(["awol_probe_net"]))
        self.edit(net, "<name>Other: network</name>", "<name>%s</name>" % net_name)
        self.edit(net, "<creator>c4-awolvision-driver</creator>", "<creator>someone</creator>")
        self.assertIn("<creator>", self.refusal(["awol_probe_net"]))

    def test_a_missing_probe_folder_is_refused(self):
        shutil.rmtree(self.path("tools", "probes", "awol_probe_fallback"))
        self.assertIn("missing", self.refusal(["awol_probe_fallback"]))


class BaseFrame(Tree):
    """K12, K13 and K19 are measured on a frame that must stay the real driver's."""

    def test_a_dropped_connection_is_refused(self):
        text = read(self.path("tools", "probes", "awol_probe_tv", "driver.xml"))
        block = re.search(
            r'\t\t<connection proxybindingid="5001">\s*<id>4001</id>.*?</connection>\n', text, re.S
        ).group(0)
        write(self.path("tools", "probes", "awol_probe_tv", "driver.xml"), text.replace(block, ""))
        message = self.refusal(["awol_probe_tv"])
        self.assertIn("<connections>", message)
        self.assertIn("4001", message)

    def test_a_changed_capability_is_refused(self):
        self.edit(
            "tools/probes/awol_probe_tv/driver.xml",
            "<has_up_down_bass_control>False<",
            "<has_up_down_bass_control>True<",
        )
        self.assertIn("<capabilities>", self.refusal(["awol_probe_tv"]))

    def test_the_four_audio_flags_and_the_proxy_connections_name_may_differ(self):
        # The committed tree already differs in both (the real driver has the flags False, the probe True).
        self.accepts(["awol_probe_tv"])
        self.edit(
            "src/awol_ltv3500/driver.xml",
            "<connectionname>AWOL LTV-3500 Pro</connectionname>",
            "<connectionname>Other</connectionname>",
        )
        self.accepts(["awol_probe_tv"])

    def test_the_real_drivers_navigator_icons_are_not_the_probes_frame(self):
        """2.0 declares navigator_display_option in the real driver's <capabilities> (docs/projector-driver-design.md
        F4); no probe may (K17's control), so the comparison leaves it out on both sides, with or without it."""
        real = self.path("src", "awol_ltv3500", "driver.xml")
        text = read(real)
        block = re.search(r"\s*<navigator_display_option\b.*?</navigator_display_option>", text, re.S)
        self.assertIsNotNone(block, "the real driver declares the Navigator icons (F4)")
        self.accepts(["awol_probe_tv"])
        write(real, text.replace(block.group(0), ""))
        self.accepts(["awol_probe_tv"])
        # A capability the real driver gains beside it is still a difference.
        write(real, text.replace(block.group(0), block.group(0) + "\n\t\t<has_feedback>False</has_feedback>"))
        self.assertIn("has_feedback", self.refusal(["awol_probe_tv"]))

    def test_a_real_driver_connection_the_probe_lacks_is_refused(self):
        self.edit(
            "src/awol_ltv3500/driver.xml",
            "<connectionname>HDMI 2 eARC Out</connectionname>",
            "<connectionname>X</connectionname>",
        )
        self.assertIn("<connections>", self.refusal(["awol_probe_tv"]))


class Icons(Tree):
    def test_each_missing_or_wrong_icon_stops_the_build(self):
        for rel in (ICON_SM, ICON_LG):
            with self.subTest(rel=rel):
                path = self.path(*rel.split("/"))
                with open(path, "rb") as f:
                    saved = f.read()
                os.remove(path)
                self.assertIn("is missing", self.refusal(["awol_probe_icons"]))
                with open(path, "wb") as f:
                    f.write(saved)
        path = self.path(*ICON_SM.split("/"))
        with open(path, "rb") as f:
            saved = f.read()
        with open(self.path(*ICON_LG.split("/")), "rb") as f:
            large = f.read()
        with open(path, "wb") as f:
            f.write(large)  # a 32 px file where the 16 px one belongs
        self.assertIn("not a 16x16 PNG", self.refusal(["awol_probe_icons"]))

    def test_make_icons_failing_or_writing_nothing_stops_the_build(self):
        maker = self.path("tools", "make_icons.py")
        write(maker, "import sys\nsys.exit(3)\n")
        self.assertIn("make_icons.py --navigator failed", self.refusal(["awol_probe_icons"]))
        write(maker, "pass\n")
        self.assertIn("did not write", self.refusal(["awol_probe_icons"]))

    def test_other_probes_do_not_need_the_icons(self):
        os.remove(self.path(*ICON_SM.split("/")))
        self.accepts(["awol_probe_net", "awol_probe_tv", "awol_probe_powerdelay"])


class Options(Tree):
    def test_the_options_are_proved_to_change_that_and_nothing_else(self):
        base = EMBEDDED["parse"](self.path("tools", "probes", "awol_probe_tv", "driver.xml"))
        for name, icons, delay in (
            ("awol_probe_icons", "none", "10"),
            ("awol_probe_powerdelay", "declared", "none"),
            ("awol_probe_powerdelay", "declared", "45"),
            ("awol_probe_powerdelay", "declared", "0"),
        ):
            with self.subTest(name=name, icons=icons, delay=delay):
                text = EMBEDDED["final_text"](self.root, base, name, icons, delay)
                tree = ET.fromstring(text)
                if icons == "none":
                    self.assertFalse(EMBEDDED["declares_icons"](tree))
                    self.assertIn("<small", text)  # the comment that names it stays
                else:
                    self.assertEqual(
                        [
                            e.text
                            for e in tree.findall("config/power_delay") + tree.findall("config/power_command_delay")
                        ],
                        [] if delay == "none" else [delay, delay],
                    )

    def test_an_option_that_cannot_apply_is_refused(self):
        # An XML whose power elements the line-edit cannot find: the builder must refuse, not build a wrong probe.
        self.edit(
            "tools/probes/awol_probe_powerdelay/driver.xml",
            "<power_delay>10</power_delay>",
            "<power_delay\n>10</power_delay>",
        )
        self.assertIn("did not give the expected file", self.refusal(["awol_probe_powerdelay"], powerdelay="none"))

    def test_bad_option_values_are_usage_errors(self):
        for env in (
            {"PROBE_ICONS": "maybe"},
            {"PROBE_ICONS_INVERT": "2"},
            {"PROBE_POWERDELAY": "121"},
            {"PROBE_POWERDELAY": "abc"},
            {"JOBS": "0"},
        ):
            with self.subTest(env=env):
                run = self.build("tv", env=env, dp3=sys.executable)
                self.assertEqual(run.returncode, 2, run.stderr)


class RefusalsChangeNothing(Tree):
    """The script, end to end, with a dp3 that must never run."""

    def sentinels(self):
        folder = self.path("build", "probes")
        os.makedirs(folder)
        for name in ("awol_probe_icons.c4z", "awol_probe_tv.c4z", "SHA256SUMS.txt"):
            write(os.path.join(folder, name), "from an earlier run\n")

    def assertUntouched(self):
        for name in ("awol_probe_icons.c4z", "awol_probe_tv.c4z", "SHA256SUMS.txt"):
            self.assertEqual(read(self.path("build", "probes", name)), "from an earlier run\n", name)

    def test_a_refusal_before_staging_leaves_the_last_run_as_it_was(self):
        self.sentinels()
        os.remove(self.path(*ICON_SM.split("/")))
        run = self.build(dp3=sys.executable)  # every probe, so six pass and icons refuses
        self.assertEqual(run.returncode, 1, run.stdout + run.stderr)
        self.assertIn("is missing", run.stderr)
        self.assertNotIn("built build/probes", run.stdout)
        self.assertUntouched()
        self.assertFalse(os.path.exists(self.path("build", "probes", "stage")))

    def test_a_check_failure_in_any_probe_stops_every_probe(self):
        self.sentinels()
        self.edit("tools/probes/awol_probe_tv/driver.lua", TV_CALL, 'call("AllowExecute", true)')
        run = self.build("net", "tv", dp3=sys.executable)
        self.assertEqual(run.returncode, 1)
        self.assertIn("AllowExecute", run.stderr)
        self.assertUntouched()

    def test_a_failed_package_takes_every_package_of_the_run_away(self):
        self.sentinels()
        stub = os.path.join(self.tmp, "dp3_fails.py")
        write(stub, "import sys\nsys.exit(1)\n")
        run = self.build("net", "tv", dp3=stub)
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("every package of this run was removed", run.stderr)
        self.assertEqual(self.built(), ["awol_probe_icons.c4z"])  # an earlier package of a probe outside the run stays
        self.assertFalse(os.path.exists(self.path("build", "probes", "SHA256SUMS.txt")))

    @NEEDS_DP3
    def test_one_failing_package_removes_the_ones_that_built(self):
        self.sentinels()
        stub = os.path.join(self.tmp, "dp3_one_fails.py")
        write(
            stub,
            "import subprocess, sys\n"
            "if any(a.endswith('awol_probe_icons.c4zproj') for a in sys.argv):\n"
            "    sys.exit(1)\n"
            "sys.exit(subprocess.call([sys.executable, %r] + sys.argv[1:]))\n" % DP3,
        )
        run = self.build("net", "icons", "tv", dp3=stub)
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("built build/probes/awol_probe_net.c4z", run.stdout)  # it did build; it is taken away again
        self.assertEqual(self.built(), [])
        self.assertFalse(os.path.exists(self.path("build", "probes", "SHA256SUMS.txt")))


@NEEDS_DP3
class Packages(Tree):
    def build_ok(self, *args, env=None):
        run = self.build(*args, env=env)
        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
        return run

    def package(self, name):
        return zipfile.ZipFile(self.path("build", "probes", "awol_probe_%s.c4z" % name))

    def test_all_seven_build_with_the_right_files(self):
        run = self.build_ok()
        self.assertEqual(len(self.built()), 7)
        sums = read(self.path("build", "probes", "SHA256SUMS.txt")).splitlines()
        self.assertEqual(len(sums), 7)
        self.assertIn("awol_probe_net.c4z", run.stdout)
        plain = {"driver.xml", "driver.lua", "LICENSE", "NOTICE"}
        tv_lua = read(self.path("tools", "probes", "awol_probe_tv", "driver.lua")).encode()
        for name in ("net", "tv", "projector", "fallback", "powerdelay", "avswitch"):
            with self.subTest(name=name), self.package(name) as z:
                self.assertEqual(set(z.namelist()), plain)
                self.assertNotIn(b"AllowExecute(true", z.read("driver.lua"))
                if name != "net":
                    self.assertEqual(z.read("driver.lua"), tv_lua)
        with self.package("icons") as z:
            self.assertEqual(len(z.namelist()), 4 + 7)
            self.assertIn("www/images/devices_sm/awol_ltv3500_16.png", z.namelist())
            self.assertIn("www/icons/device/experience_1024.png", z.namelist())

    def test_a_package_without_a_declared_icon_is_refused_by_the_check_of_the_packed_file(self):
        self.build_ok("icons")
        package = self.path("build", "probes", "awol_probe_icons.c4z")
        stage = self.path("build", "probes", "stage", "awol_probe_icons")
        damaged = package + ".damaged"
        with zipfile.ZipFile(package) as old, zipfile.ZipFile(damaged, "w") as new:
            for info in old.infolist():
                if not info.filename.endswith("awol_ltv3500_16.png"):
                    new.writestr(info, old.read(info))
        with self.assertRaises(SystemExit) as caught:
            EMBEDDED["verify"](self.root, "awol_probe_icons", damaged, stage, "1234", "declared")
        self.assertIn("not www/images/devices_sm/awol_ltv3500_16.png in the package", str(caught.exception.code))

    def test_icons_none_keeps_the_files_and_drops_the_declaration(self):
        self.build_ok("icons", env={"PROBE_ICONS": "none"})
        with self.package("icons") as z:
            tree = ET.fromstring(z.read("driver.xml"))
            self.assertFalse(EMBEDDED["declares_icons"](tree))
            self.assertIn("www/images/devices_sm/awol_ltv3500_16.png", z.namelist())
        self.build_ok("icons")
        with self.package("icons") as z:
            self.assertTrue(EMBEDDED["declares_icons"](ET.fromstring(z.read("driver.xml"))))

    def test_powerdelay_options(self):
        for delay, expected in (("none", []), ("45", ["45", "45"]), ("0", ["0", "0"]), ("10", ["10", "10"])):
            with self.subTest(delay=delay):
                self.build_ok("powerdelay", env={"PROBE_POWERDELAY": delay})
                with self.package("powerdelay") as z:
                    tree = ET.fromstring(z.read("driver.xml"))
                    found = [e.text for e in tree.find("config") if e.tag in ("power_command_delay", "power_delay")]
                    self.assertEqual(found, expected)

    def test_inverted_icons_are_the_pair_inverted_pixel_by_pixel_with_alpha_kept(self):
        self.build_ok("icons")
        with self.package("icons") as z:
            plain = {
                n: z.read("www/" + n)
                for n in (ICON_SM[len("src/awol_ltv3500/www/") :], ICON_LG[len("src/awol_ltv3500/www/") :])
            }
            navigator = z.read("www/icons/device/experience_70.png")
        self.build_ok("icons", env={"PROBE_ICONS_INVERT": "1"})
        with self.package("icons") as z:
            for path, data in plain.items():
                with self.subTest(path=path):
                    before, after = decode(data), decode(z.read("www/" + path))
                    self.assertEqual(before[:2], after[:2])
                    self.assertEqual(after[2], [(255 - r, 255 - g, 255 - b, a) for r, g, b, a in before[2]])
            self.assertEqual(z.read("www/icons/device/experience_70.png"), navigator)  # only the pair is inverted

    def test_list_names_every_probe_and_delta(self):
        run = self.build("--list", dp3=sys.executable)
        self.assertEqual(run.returncode, 0)
        for name in EMBEDDED["ORDER"]:
            self.assertIn(name, run.stdout)


class Png(unittest.TestCase):
    """invert_png against pictures made here with every filter type, read back by a second decoder."""

    @staticmethod
    def encode(pixels, width, height, filters):
        """An 8-bit RGBA PNG whose row y uses PNG filter filters[y % len(filters)]."""
        bpp, stride, raw, prior = 4, width * 4, bytearray(), bytearray(width * 4)
        for y in range(height):
            line = bytearray(c for p in pixels[y * width : (y + 1) * width] for c in p)
            kind = filters[y % len(filters)]
            out = bytearray()
            for i in range(stride):
                a = line[i - bpp] if i >= bpp else 0
                b = prior[i]
                c = prior[i - bpp] if i >= bpp else 0
                if kind == 0:
                    guess = 0
                elif kind == 1:
                    guess = a
                elif kind == 2:
                    guess = b
                elif kind == 3:
                    guess = (a + b) // 2
                else:
                    p = a + b - c
                    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                    guess = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                out.append((line[i] - guess) & 255)
            raw += bytes([kind]) + out
            prior = line

        def chunk(tag, body):
            return struct.pack(">I", len(body)) + tag + body + struct.pack(">I", zlib.crc32(tag + body) & 0xFFFFFFFF)

        header = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
        return (
            b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", header)
            + chunk(b"IDAT", zlib.compress(bytes(raw)))
            + chunk(b"IEND", b"")
        )

    def test_every_filter_type_round_trips(self):
        width, height = 7, 10
        pixels = [
            ((x * 37 + y * 11) % 256, (x * 5 + y * 91) % 256, (x * 13 + y * 3) % 256, (x * y * 7) % 256)
            for y in range(height)
            for x in range(width)
        ]
        for filters in ([0], [1], [2], [3], [4], [0, 1, 2, 3, 4], [4, 3, 2, 1, 0, 4]):
            with self.subTest(filters=filters):
                png = self.encode(pixels, width, height, filters)
                self.assertEqual(decode(png)[2], pixels)
                inverted = EMBEDDED["invert_png"](png)
                self.assertEqual(decode(inverted)[2], [(255 - r, 255 - g, 255 - b, a) for r, g, b, a in pixels])

    def test_an_unsupported_picture_is_refused(self):
        png = bytearray(self.encode([(1, 2, 3, 4)], 1, 1, [0]))
        png[24] = 16  # a bit depth of 16 (the chunk's CRC is left wrong: the builder reads the header only)
        with self.assertRaises(SystemExit) as caught:
            EMBEDDED["invert_png"](bytes(png))
        self.assertIn("8-bit", str(caught.exception.code))


def decode(data):
    """(width, height, [(r, g, b, a)]) of an 8-bit RGBA PNG, not interlaced (a second, plain decoder)."""
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    pos, idat, size = 8, b"", None
    while pos < len(data):
        (length,) = struct.unpack(">I", data[pos : pos + 4])
        tag, body = data[pos + 4 : pos + 8], data[pos + 8 : pos + 8 + length]
        pos += 12 + length
        if tag == b"IHDR":
            size = struct.unpack(">IIBBBBB", body)
            assert size[2:] == (8, 6, 0, 0, 0), size
        elif tag == b"IDAT":
            idat += body
    width, height = size[0], size[1]
    raw, rows, prior, at = zlib.decompress(idat), [], [0] * (width * 4), 0
    for _ in range(height):
        kind, line = raw[at], list(raw[at + 1 : at + 1 + width * 4])
        at += 1 + width * 4
        for i in range(len(line)):
            a = line[i - 4] if i >= 4 else 0
            b = prior[i]
            c = prior[i - 4] if i >= 4 else 0
            if kind == 1:
                line[i] = (line[i] + a) & 255
            elif kind == 2:
                line[i] = (line[i] + b) & 255
            elif kind == 3:
                line[i] = (line[i] + (a + b) // 2) & 255
            elif kind == 4:
                p = a + b - c
                best = min((abs(p - a), 0, a), (abs(p - b), 1, b), (abs(p - c), 2, c))
                line[i] = (line[i] + best[2]) & 255
        rows.append(line)
        prior = line
    pixels = [tuple(row[x * 4 : x * 4 + 4]) for row in rows for x in range(width)]
    return width, height, pixels


if __name__ == "__main__":
    unittest.main()

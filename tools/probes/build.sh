#!/usr/bin/env bash
# Build the throwaway Composer probes of docs/v1-design.md section 11.5
# (tools/probes/README.md is their runbook): build/probes/<name>.c4z, one per
# tools/probes/awol_probe_*/ folder. They are never the house's driver and
# never a release: they live outside src/, so tools/build.sh, build/manifest.json
# and the Release workflow never see them, and this script writes under
# build/probes/ only.
#
# Usage: tools/probes/build.sh [--list] [net|tv|projector|fallback|icons|powerdelay|avswitch]...
#   With no argument every probe is built (V64: build every variant before
#   installing any); with names only those (a rebuild of one for the
#   update-in-place steps). --list prints each probe and its declared delta.
#
# The probes (V64):
#   net          awol_probe_net: its own driver.xml and driver.lua (K1, K2, K3, K8, K9, K14, K15, K16)
#   tv           the BASE display probe (the tv proxy, the audio frame; K3, K4, K5, K6, K8, K12,
#                K13, K19, AFK1, PTK1) and the only driver.lua of the display probes
#   projector    the base with the <proxy> text projector (K12)
#   fallback     the base with the four volume and mute flags False (K13, K19)
#   icons        the base with the icon pair declared and www/ holding the pair and the Navigator
#                group, no navigator_display_option (K17)
#   powerdelay   the base with <power_command_delay> and <power_delay> in <config> (PTK2)
#   avswitch     a logging avswitch device, PTK1's other device on the path; the base's driver.lua
# A display variant's driver.xml is the base's with that ONE delta (comments, <name>, <model>,
# <created>, <modified> and <version> aside) and its package carries the base's driver.lua; the
# build refuses anything else, so two display probes differ in their delta and in nothing else.
# The variants are CHECKED COPIES of the base, not generated from it (V64): each folder holds its own
# driver.xml, and an edit of the base's must be made in every variant, or the build names the first
# difference and refuses. They stay files so that each probe is readable, and diffable, on its own.
#
# Release-style only: dp3 runs without --allowexecute, so no package opens the
# Lua command window, and nothing of the dev loop or its key is staged (a probe
# package holds driver.xml, driver.lua, LICENSE and NOTICE, nothing else, except
# icons' www/; each is opened again after packing and checked). Every package
# carries LICENSE and NOTICE (Apache License 2.0, section 4).
#
# It refuses: a probe name the release uses in build/ or that exists under
# src/; a <name> or <model> that is a release driver's or another probe's, or a
# <name> that does not start "AWOL probe: "; a <creator> other than
# c4-awolvision-driver; a driver.lua that names AllowExecute with anything but
# false after it, in any spelling of the call (or the dev loop's own flag); a
# symbolic link among its inputs or its output folder; a display probe that
# differs from the base beyond its declared delta, or whose folder holds a
# driver.lua of its own or an icon; a base display probe whose <capabilities> or
# <connections> differ from src/awol_ltv3500/driver.xml's (but for the four
# audio flags, the proxy connection's name and the real driver's own
# navigator_display_option of 2.0: K12, K13 and K19 are read on that frame);
# a navigator_display_option in any probe (a capability, so a reboot,
# and K17 is measured without it); an icon declaration in any probe but icons
# (V55: the others are K17's control); an icons probe whose Composer pair is not
# in src/awol_ltv3500/www at 16 and 32 px, or whose Navigator group
# make_icons.py does not draw at its sizes; and, in every package, a declared
# image_source="c4z" icon path that is not under www/ in the package
# (icons-design 8.5: a missing icon is silent in Composer).
#
# Every one of those but the last is checked for every probe of the run before any
# package is staged, so a refusal changes nothing under build/probes/. Once
# staging starts, the run first removes the packages it is about to build and the
# last SHA256SUMS.txt, and if any package then fails (the packager, the package
# check) it removes every package of the run: a failed run leaves nothing stale
# or partial to be served.
#
# The icons probe takes the Composer pair from src/awol_ltv3500/www (the files
# the real driver ships) and the Navigator group from
# `tools/make_icons.py --navigator --out <scratch>`; no icon is copied under
# tools/probes/.
#
# The version: <version> is the number of minutes since 2026-01-01 UTC (or
# PROBE_VERSION), so every rebuild is newer and Composer's "Add or Update
# Driver or Agent..." updates an installed probe in place. dp3 stamps it and
# <modified>. build/probes/SHA256SUMS.txt lists what this run built, for the
# brief (python3 -I tools/serve_install.py --label probes build/probes/*.c4z).
#
# The probes are staged and packed at the same time, each in its own stage
# and its own dp3 run, at most JOBS at once (default: nproc; JOBS=1 builds
# one after the other); their output is printed in the order above.
#
# Environment: DP3 (the packager's dp3/driverpackager.py, default under
# ~/c4-tools/drivers-driverpackager), PROBE_VERSION, JOBS, and the two options
# of the update-in-place builds:
#   PROBE_ICONS=none       the icons probe without its icon declaration (no <small>, <large> or proxy
#                          image attributes; www/ still holds the files): K17 step 4's first build,
#                          installed before the declaring build and then updated in place with it
#   PROBE_ICONS_INVERT=1   the icons probe with its 16 and 32 px palette inverted (K17 step 3:
#                          a visibly different icon, installed over the first build)
#   PROBE_POWERDELAY=N|none  the powerdelay probe with another N (0 to 120) or without the two
#                          elements (PTK2: install "none" first, then update in place with the
#                          elements, to see whether Composer asks to restart Director)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="$ROOT/build/probes"
STAGE_ROOT="$OUT/stage"
DP3="${DP3:-$HOME/c4-tools/drivers-driverpackager/dp3/driverpackager.py}"
ALL=(awol_probe_net awol_probe_tv awol_probe_projector awol_probe_fallback awol_probe_icons awol_probe_powerdelay
	awol_probe_avswitch)
EPOCH_2026=1767225600 # 2026-01-01T00:00:00Z

# The checks, the staging and the verification, in Python (standard library only).
IFS= read -r -d '' PROBE_PY <<'PY_END' || true
"""The checks, the staging and the verification of tools/probes/build.sh (embedded there; V64).

  check ROOT --navigator DIR --icons declared|none --powerdelay N|none PROBE... -- RELEASE_DRIVER_XML...
                                                  what every source file, and every file a package takes from
                                                  elsewhere, must be, before anything is staged or packed
  stage ROOT NAME STAGE VERSION ICONS INVERT POWERDELAY NAVIGATOR_DIR
                                                  one probe's stage: its files, its icons, its manifest
  verify ROOT NAME PACKAGE STAGE VERSION ICONS    the packed .c4z opened again and compared with its stage
  list ROOT                                       the probes and each one's declared delta

A probe is one of three kinds. net: its own driver.xml and driver.lua. display: the base display probe
(awol_probe_tv) or one of its variants, whose driver.xml is the base's with ONE declared delta (DELTAS below;
comments, <name>, <model>, <created>, <modified> and <version> aside) and whose package carries the base's
driver.lua. support: a device that only logs what Director sends it (awol_probe_avswitch, PTK1's other device
on the path), own driver.xml, the base's driver.lua. Nothing here contacts anything; it reads files, runs
tools/make_icons.py for the icons probe and writes under the folders it is given.
"""

import copy
import os
import re
import stat
import struct
import subprocess
import sys
import xml.etree.ElementTree as ET
import zipfile
import zlib

BASE = "awol_probe_tv"
OWN_LUA = ("awol_probe_net", BASE)
IGNORED = ("name", "model", "created", "modified", "version")
# The Lua command window opens through AllowExecute only. Every mention of the name must be followed by the
# argument false, in any spelling of the call (AllowExecute(false), C4:AllowExecute(false),
# call("AllowExecute", false), call(C4, "AllowExecute", false)); true, a variable or anything else is refused,
# and so is the dev loop's own flag. The SDK page's file name (AllowExecute.md, cited in comments) is no call.
# A check of the text, not a parser: a name assembled at run time ("Allow" .. "Execute") is not found, and no
# probe does that.
OPENS_WINDOW = re.compile(rb"AllowExecute(?!\.md\b|\W+(?:C4\W+)?false\b)|gIsDevelopmentVersionOfDriver")
ICON_SM, ICON_LG = "images/devices_sm/awol_ltv3500_16.png", "images/devices_lg/awol_ltv3500_32.png"
NAVIGATOR = {size: "icons/device/experience_%d.png" % size for size in (70, 90, 300, 512, 1024)}
CAPABILITY_FLAGS = ("has_audio", "has_up_down_volume_control", "has_discrete_mute_control", "has_toggle_mute_control")
# What the real driver's <capabilities> carries that no probe may (check() refuses it in every probe): the Navigator
# icons of 2.0 (docs/projector-driver-design.md F4). The frame comparison leaves it out on both sides, so the base
# display probe still measures the real frame (K12, K13, K19) without it.
REAL_DRIVER_ONLY = ("navigator_display_option",)
PNG = b"\x89PNG\r\n\x1a\n"


def fail(message):
    sys.exit("tools/probes/build.sh: " + message)


def parse(path):
    try:
        return ET.parse(path).getroot()
    except (ET.ParseError, OSError) as error:
        fail("%s does not parse: %s" % (path, error))


def proxy_of(root):
    proxies = root.findall("proxies/proxy")
    if len(proxies) != 1:
        fail("a display probe's driver.xml must declare exactly one proxy, not %d" % len(proxies))
    return proxies[0]


# The declared deltas (V64): each takes the base display probe's tree and returns the variant's.
def delta_proxy(kind, name):
    def apply(root):
        proxy = proxy_of(root)
        proxy.text = kind
        proxy.set("name", name)

    return apply


def delta_fallback(root):
    delta_proxy("tv", "AWOL Probe Fallback")(root)
    for flag in CAPABILITY_FLAGS:
        root.find("capabilities/" + flag).text = "False"


def delta_icons(root):
    delta_proxy("tv", "AWOL Probe Icons")(root)
    at = list(root).index(root.find("version"))
    for offset, (tag, path) in enumerate((("small", ICON_SM), ("large", ICON_LG)), start=1):
        icon = ET.Element(tag, {"image_source": "c4z"})
        icon.text = path
        root.insert(at + offset, icon)
    proxy = proxy_of(root)
    proxy.set("image_source", "c4z")
    proxy.set("small_image", ICON_SM)
    proxy.set("large_image", ICON_LG)


def delta_powerdelay(root):
    delta_proxy("tv", "AWOL Probe Power Delay")(root)
    config = root.find("config")
    for at, tag in enumerate(("power_command_delay", "power_delay")):
        element = ET.Element(tag)
        element.text = "10"
        config.insert(at, element)


DELTAS = {
    BASE: (
        delta_proxy("tv", "AWOL Probe TV"),
        "none: the base, the tv proxy and the audio frame (K3 K4 K5 K6 K8 K12 K13 K19 AFK1 PTK1)",
    ),
    "awol_probe_projector": (delta_proxy("projector", "AWOL Probe Projector"), "<proxy> text projector (K12)"),
    "awol_probe_fallback": (
        delta_fallback,
        "has_audio, has_up_down_volume_control, has_discrete_mute_control and has_toggle_mute_control False (K13, K19)",
    ),
    "awol_probe_icons": (
        delta_icons,
        "<small> and <large> after <version>, image_source, small_image and large_image on the proxy, www/ with the "
        "icon pair and the Navigator group, no navigator_display_option (K17)",
    ),
    "awol_probe_powerdelay": (
        delta_powerdelay,
        "<power_command_delay>10</power_command_delay> and <power_delay>10</power_delay> first in <config> (PTK2)",
    ),
}
SUPPORT = {"awol_probe_avswitch": ("avswitch", "own driver.xml, the avswitch proxy (PTK1's other device on the path)")}
ORDER = [
    "awol_probe_net",
    BASE,
    "awol_probe_projector",
    "awol_probe_fallback",
    "awol_probe_icons",
    "awol_probe_powerdelay",
    "awol_probe_avswitch",
]
# What a probe's own folder may hold.
FOLDER_FILES = {
    "awol_probe_net": {"driver.xml", "driver.lua"},
    BASE: {"driver.xml", "driver.lua"},
}


def lua_source(root, name):
    return os.path.join(root, "tools", "probes", name if name in OWN_LUA else BASE, "driver.lua")


def normal(tree):
    tree = copy.deepcopy(tree)
    for tag in IGNORED:
        element = tree.find(tag)
        if element is not None:
            element.text = ""
    return tree


def first_difference(a, b, path=""):
    here = path + "/" + a.tag
    if a.tag != b.tag:
        return "%s: <%s> where the base's delta puts <%s>" % (path or "/", b.tag, a.tag)
    if a.attrib != b.attrib:
        return "%s: attributes %s where the delta puts %s" % (here, dict(b.attrib), dict(a.attrib))
    if (a.text or "").strip() != (b.text or "").strip():
        return "%s: text %r where the delta puts %r" % (here, (b.text or "").strip(), (a.text or "").strip())
    for x, y in zip(a, b, strict=False):
        found = first_difference(x, y, here)
        if found:
            return found
    if len(a) != len(b):
        longer = b if len(b) > len(a) else a
        extra = longer[min(len(a), len(b))]
        return "%s: %d children where the delta puts %d (the first extra is <%s>)" % (here, len(b), len(a), extra.tag)
    return None


def png_size(path):
    with open(path, "rb") as f:
        head = f.read(24)
    if head[:8] != PNG or head[12:16] != b"IHDR":
        return None
    return struct.unpack(">II", head[16:24])


def icon_paths(root):
    """The icon paths a driver.xml takes from the package (image_source c4z): header and proxies."""
    paths = []
    for tag in ("small", "large"):
        element = root.find(tag)
        if element is not None and element.get("image_source") == "c4z" and (element.text or "").strip():
            paths.append(element.text.strip())
    for proxy in root.iter("proxy"):
        if proxy.get("image_source") == "c4z":
            paths += [proxy.get(a) for a in ("small_image", "large_image") if proxy.get(a)]
    return sorted(set(paths))


def declares_icons(root):
    return bool(
        root.find("small") is not None
        or root.find("large") is not None
        or any(p.get(a) for p in root.iter("proxy") for a in ("image_source", "small_image", "large_image"))
    )


def undeclare(root):
    """The tree of the icons probe with its icon declaration taken off (PROBE_ICONS=none)."""
    for tag in ("small", "large"):
        element = root.find(tag)
        if element is not None:
            root.remove(element)
    for proxy in root.iter("proxy"):
        for attribute in ("image_source", "small_image", "large_image"):
            proxy.attrib.pop(attribute, None)


def options_tree(base, name, icons, powerdelay):
    """What a probe's driver.xml must parse to once the update-in-place options are applied: the base, the
    probe's declared delta, then PROBE_ICONS=none (no declaration) or PROBE_POWERDELAY (no elements, or N)."""
    tree = copy.deepcopy(base)
    DELTAS[name][0](tree)
    if name == "awol_probe_icons" and icons == "none":
        undeclare(tree)
    if name == "awol_probe_powerdelay":
        for tag in ("power_command_delay", "power_delay"):
            element = tree.find("config/" + tag)
            if powerdelay == "none":
                tree.find("config").remove(element)
            else:
                element.text = powerdelay
    return tree


def options_text(text, name, icons, powerdelay):
    """The driver.xml text of a probe with the options applied, by editing the lines it holds (comments stay;
    an element is touched only at the start of its line, so a comment that names one is not)."""
    if name == "awol_probe_icons" and icons == "none":
        text = re.sub(r"(?m)^[ \t]*<(small|large)\b[^>]*>[^<]*</\1>[ \t]*\n", "", text)
        text = re.sub(
            r"(?m)^[ \t]*<proxy\b[^>]*>",
            lambda m: re.sub(r'\s+(?:image_source|small_image|large_image)="[^"]*"', "", m.group(0)),
            text,
        )
    if name == "awol_probe_powerdelay":
        element = r"<(power_(?:command_)?delay)>\s*\d+\s*</\1>"
        if powerdelay == "none":
            text = re.sub(r"(?m)^[ \t]*" + element + r"[ \t]*\n", "", text)
        else:
            text = re.sub(element, lambda m: "<%s>%s</%s>" % (m.group(1), powerdelay, m.group(1)), text)
    return text


def final_text(root, base, name, icons, powerdelay):
    """A display probe's driver.xml as it goes into its package: the file, the options applied, and proved to
    parse to what the declared delta and the options say, so no option can change anything else."""
    path = os.path.join(root, "tools", "probes", name, "driver.xml")
    with open(path, "r", encoding="utf-8") as f:
        text = f.read()
    changed = options_text(text, name, icons, powerdelay)
    if changed != text:
        try:
            found = ET.fromstring(changed)
        except ET.ParseError as error:
            fail("%s with the options applied does not parse: %s" % (name, error))
        difference = first_difference(normal(options_tree(base, name, icons, powerdelay)), normal(found))
        if difference:
            fail(
                "%s: the options PROBE_ICONS=%s PROBE_POWERDELAY=%s did not give the expected file: %s"
                % (name, icons, powerdelay, difference)
            )
    return changed


def section(root, tag, where):
    found = root.find(tag)
    if found is None:
        fail("%s has no <%s>" % (where, tag))
    return found


def frame_of(root, where):
    """The parts of a driver.xml the base display probe must share with the real driver: its <capabilities>
    (but the four audio flags and the real driver's Navigator icons) by tag, and its <connections> by id, with the
    proxy's own connection (the one the proxy binds to) nameless, since each driver names that one itself."""
    capabilities = {
        e.tag: e
        for e in section(root, "capabilities", where)
        if e.tag not in CAPABILITY_FLAGS and e.tag not in REAL_DRIVER_ONLY
    }
    proxy_binding = proxy_of(root).get("proxybindingid")
    connections = {}
    for connection in section(root, "connections", where):
        connection = copy.deepcopy(connection)
        key = (connection.findtext("id") or "").strip()
        if key == proxy_binding:
            connection.find("connectionname").text = ""
        connections[key] = connection
    return {"<capabilities>": capabilities, "<connections>": connections}


def check_frame(root, base):
    """K12, K13 and K19 are measured on the base display probe, which must stay the real driver's frame
    (docs/v1-design.md 3.2, 3.3, 3.12): the same <capabilities> and <connections>, but for the four audio
    flags, which the probes vary, the name of the proxy's connection, which each driver gives itself, and the
    real driver's navigator_display_option, which no probe declares."""
    path = os.path.join(root, "src", "awol_ltv3500", "driver.xml")
    if os.path.islink(path) or not os.path.isfile(path):
        fail("src/awol_ltv3500/driver.xml is missing or a link: the base probe's frame cannot be compared with it")
    mine, theirs = frame_of(base, "the base display probe"), frame_of(parse(path), "src/awol_ltv3500/driver.xml")
    for label in mine:
        if sorted(mine[label]) != sorted(theirs[label]):
            fail(
                "the base display probe's %s and src/awol_ltv3500/driver.xml's differ in %s: the probe measures a"
                " frame the driver does not have (K12, K13 and K19 are read on it)"
                % (label, sorted(set(mine[label]) ^ set(theirs[label])))
            )
        for key in sorted(mine[label]):
            difference = first_difference(theirs[label][key], mine[label][key])
            if difference:
                fail(
                    "the base display probe's %s differs from src/awol_ltv3500/driver.xml's at %s: %s (the probe"
                    " must keep the real frame, but for the four audio flags and the proxy connection's name)"
                    % (label, key, difference)
                )


def draw_navigator(root, out):
    """tools/make_icons.py --navigator --out OUT: the Navigator group, the pixels the real package would ship."""
    maker = os.path.join(root, "tools", "make_icons.py")
    if not os.path.isfile(maker) or os.path.islink(maker):
        fail("tools/make_icons.py is missing or a link: the Navigator group cannot be drawn")
    run = subprocess.run(
        [sys.executable, "-I", maker, "--navigator", "--out", out], capture_output=True, text=True, check=False
    )
    if run.returncode != 0:
        fail(
            "tools/make_icons.py --navigator failed (%d): %s"
            % (run.returncode, (run.stderr or run.stdout).strip()[-300:])
        )


def icon_files(root, tree, navigator):
    """The files the icons package takes from elsewhere, [(path under www/, source file)], each one checked: the
    two icons driver.xml declares must be the Composer pair of src/awol_ltv3500/www, at 16 and 32 px, and
    the five Navigator files must be what make_icons.py drew, at their sizes. check() runs this before anything
    is staged; stage() runs it again for the files it copies."""
    real = os.path.join(root, "src", "awol_ltv3500", "www")
    declared = icon_paths(tree)
    if sorted(declared) != sorted((ICON_SM, ICON_LG)):
        fail("awol_probe_icons/driver.xml names the icons %s, not %s" % (declared, [ICON_SM, ICON_LG]))
    files = []
    for path, size in ((ICON_SM, 16), (ICON_LG, 32)):
        source = os.path.join(real, path)
        if not os.path.isfile(source) or os.path.islink(source):
            fail("driver.xml declares the icon %s but src/awol_ltv3500/www/%s is missing" % (path, path))
        if png_size(source) != (size, size):
            fail("src/awol_ltv3500/www/%s is not a %dx%d PNG" % (path, size, size))
        files.append((path, source))
    for size, path in NAVIGATOR.items():
        source = os.path.join(navigator, "src", "awol_ltv3500", "www", path)
        if not os.path.isfile(source) or os.path.islink(source):
            fail("tools/make_icons.py --navigator did not write %s" % path)
        if png_size(source) != (size, size):
            fail("tools/make_icons.py wrote %s as %s, not %dx%d" % (path, png_size(source), size, size))
        files.append((path, source))
    return files


def check(root, options, probes, releases):
    taken = {}
    for path in releases:
        release = parse(path)
        for tag in ("name", "model"):
            taken.setdefault(tag, set()).add((release.findtext(tag) or "").strip())
    src = os.path.join(root, "tools", "probes")
    seen = {}
    base = parse(os.path.join(src, BASE, "driver.xml"))
    icons, powerdelay = options["icons"], options["powerdelay"]
    for name in probes:
        folder = os.path.join(src, name)
        if os.path.islink(folder) or not os.path.isdir(folder):
            fail("tools/probes/%s is missing or a link" % name)
        held = set(os.listdir(folder))
        wanted = FOLDER_FILES.get(name, {"driver.xml"})
        if held != wanted:
            problem = "holds %s, not exactly %s" % (sorted(held), sorted(wanted))
            if name not in OWN_LUA:
                problem += " (a display probe's Lua is %s/driver.lua; the builder copies it into every package)" % BASE
            if "www" in held or any(f.endswith(".png") for f in held):
                problem += (
                    " (an icon is never copied under tools/probes/: the builder takes it from src/ and make_icons.py)"
                )
            fail("tools/probes/%s %s" % (name, problem))
        for file in wanted:
            path = os.path.join(folder, file)
            if os.path.islink(path) or not os.path.isfile(path):
                fail("tools/probes/%s/%s is missing or a link" % (name, file))
        tree = parse(os.path.join(folder, "driver.xml"))
        for tag in ("name", "model"):
            mine = (tree.findtext(tag) or "").strip()
            if not mine or mine in taken.get(tag, set()):
                fail("%s: <%s> %r is empty or a release driver's" % (name, tag, mine))
            if mine in seen.get(tag, {}):
                fail("%s: <%s> %r is also %s's" % (name, tag, mine, seen[tag][mine]))
            seen.setdefault(tag, {})[mine] = name
        if not tree.findtext("name").strip().startswith("AWOL probe: "):
            fail('%s: <name> must start "AWOL probe: "' % name)
        if (tree.findtext("creator") or "").strip() != "c4-awolvision-driver":
            fail("%s: <creator> must be c4-awolvision-driver" % name)
        script = tree.find("config/script")
        if script is None or script.get("file") != "driver.lua":
            fail('%s: <config> must carry <script jit="1" file="driver.lua"/>' % name)
        with open(lua_source(root, name), "rb") as f:
            found = OPENS_WINDOW.search(f.read())
        if found:
            fail(
                "%s's driver.lua opens the Lua command window (%s: AllowExecute only with false); probes are"
                " release-style" % (name, found.group(0).decode())
            )
        if re.search(rb"navigator_display_option", ET.tostring(tree)):
            fail(
                "%s declares navigator_display_option: a capability (a controller reboot); K17 is measured without it"
                % name
            )
        if declares_icons(tree) and name != "awol_probe_icons":
            fail("%s declares an icon: only awol_probe_icons does (V55); the other probes are K17's control" % name)
        if name in DELTAS:
            expected = copy.deepcopy(base)
            DELTAS[name][0](expected)
            found = first_difference(normal(expected), normal(tree))
            if found:
                fail(
                    "%s differs from the base display probe beyond its declared delta (%s): %s"
                    % (name, DELTAS[name][1], found)
                )
            final_text(root, base, name, icons, powerdelay)
        elif name in SUPPORT:
            kind = SUPPORT[name][0]
            proxies = tree.findall("proxies/proxy")
            if len(proxies) != 1 or (proxies[0].text or "").strip() != kind:
                fail("%s must declare exactly one proxy, %s" % (name, kind))
        if name == "awol_probe_icons":
            # Everything the icons package takes from elsewhere, checked now so that a missing or wrong icon
            # stops the whole build before any package is staged (icons-design 8.5).
            draw_navigator(root, options["navigator"])
            icon_files(root, tree, options["navigator"])
    if any(name in DELTAS for name in probes):
        check_frame(root, base)


def stage(root, name, stage_dir, version, icons, invert, powerdelay, navigator):
    src = os.path.join(root, "tools", "probes", name)
    os.makedirs(stage_dir)
    files = ["driver.xml", "driver.lua", "LICENSE", "NOTICE"]
    if name in DELTAS:
        text = final_text(
            root, parse(os.path.join(root, "tools", "probes", BASE, "driver.xml")), name, icons, powerdelay
        )
    else:
        with open(os.path.join(src, "driver.xml"), "r", encoding="utf-8") as f:
            text = f.read()
    with open(os.path.join(stage_dir, "driver.xml"), "w", encoding="utf-8", newline="") as f:
        f.write(text)
    for target, source in (
        ("driver.lua", lua_source(root, name)),
        ("LICENSE", os.path.join(root, "LICENSE")),
        ("NOTICE", os.path.join(root, "NOTICE")),
    ):
        if os.path.islink(source):
            fail("%s is a symbolic link; refusing to read through it" % source)
        with open(source, "rb") as f, open(os.path.join(stage_dir, target), "wb") as g:
            g.write(f.read())
    directories = []
    if name == "awol_probe_icons":
        stage_icons(
            root, os.path.join(stage_dir, "www"), parse(os.path.join(src, "driver.xml")), invert == "1", navigator
        )
        directories.append("www")
    with open(os.path.join(stage_dir, name + ".c4zproj"), "w", encoding="utf-8") as f:
        f.write('<Driver type="c4z" name="%s" squishLua="false">\n<Items>\n' % name)
        for item in files:
            f.write('\t<Item type="file" name="%s"/>\n' % item)
        for item in directories:
            f.write('\t<Item type="dir" name="%s" recurse="true"/>\n' % item)
        f.write("</Items>\n</Driver>\n")


def read_png(path):
    if os.path.islink(path) or not os.path.isfile(path):
        fail("the icon %s is missing, not a file or a link" % path)
    with open(path, "rb") as f:
        return f.read()


def stage_icons(root, www, tree, invert, navigator):
    """The Composer pair from src/awol_ltv3500/www (the files the real driver ships) and the Navigator group
    drawn into NAVIGATOR by make_icons.py (never a second copy under tools/probes/), after icon_files has
    checked them again. The pair's 16 and 32 px files are inverted for K17 step 3 when asked."""
    for path, source in icon_files(root, tree, navigator):
        target = os.path.join(www, path)
        os.makedirs(os.path.dirname(target), exist_ok=True)
        data = read_png(source)
        with open(target, "wb") as f:
            f.write(invert_png(data) if invert and path in (ICON_SM, ICON_LG) else data)


def chunks_of(data):
    if data[:8] != PNG:
        fail("not a PNG")
    pos = 8
    while pos < len(data):
        (length,) = struct.unpack(">I", data[pos : pos + 4])
        yield data[pos + 4 : pos + 8], data[pos + 8 : pos + 8 + length]
        pos += 12 + length


def chunk(kind, body):
    return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)


def unfilter(raw, width, height, bpp):
    stride, rows, prior, pos = width * bpp, [], bytearray(width * bpp), 0
    for _ in range(height):
        filter_type, line = raw[pos], bytearray(raw[pos + 1 : pos + 1 + stride])
        pos += 1 + stride
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0
            b = prior[i]
            c = prior[i - bpp] if i >= bpp else 0
            if filter_type == 1:
                line[i] = (line[i] + a) & 255
            elif filter_type == 2:
                line[i] = (line[i] + b) & 255
            elif filter_type == 3:
                line[i] = (line[i] + (a + b) // 2) & 255
            elif filter_type == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[i] = (line[i] + (a if pa <= pb and pa <= pc else (b if pb <= pc else c))) & 255
        rows.append(line)
        prior = line
    return rows


def invert_png(data):
    """The palette inverted (every colour 255 minus itself, alpha kept): K17 step 3's visibly different 16 px
    file for the update in place. 8-bit RGB, RGBA and palette PNGs, not interlaced."""
    parts = list(chunks_of(data))
    width, height, depth, ctype, _, _, interlace = struct.unpack(">IIBBBBB", dict(parts)[b"IHDR"])
    if depth != 8 or interlace != 0 or ctype not in (2, 3, 6):
        fail("PROBE_ICONS_INVERT: the icon is not an 8-bit RGB, RGBA or palette PNG without interlacing")
    out, wrote_data = [PNG], False
    idat = b"".join(body for kind, body in parts if kind == b"IDAT")
    if ctype != 3:
        bpp = 3 if ctype == 2 else 4
        rows = unfilter(zlib.decompress(idat), width, height, bpp)
        packed = bytearray()
        for line in rows:
            packed.append(0)
            for i in range(0, len(line), bpp):
                packed += bytes(255 - line[i + k] for k in range(3)) + bytes(line[i + 3 : i + bpp])
        idat = zlib.compress(bytes(packed), 9)
    for kind, body in parts:
        if kind == b"PLTE" and ctype == 3:
            body = bytes(255 - b for b in body)
        if kind == b"IDAT":
            if wrote_data:
                continue
            wrote_data, body = True, idat
        out.append(chunk(kind, body))
    return b"".join(out)


def verify(root, name, package, stage_dir, version, icons):
    problems, staged, packed = [], {}, {}
    for folder, dirs, files in os.walk(stage_dir):
        for item in dirs + files:
            path = os.path.join(folder, item)
            rel = os.path.relpath(path, stage_dir).replace(os.sep, "/")
            if os.path.islink(path):
                problems.append("%s is a symbolic link in the stage" % rel)
            elif item in files and not rel.endswith(".c4zproj"):
                staged[rel] = path
    with zipfile.ZipFile(package) as z:
        names = [info.filename for info in z.infolist()]
        for dup in sorted({n for n in names if names.count(n) > 1}):
            problems.append("%s is in the package more than once" % dup)
        for info in z.infolist():
            parts = info.filename.split("/")
            if info.filename.startswith("/") or "\\" in info.filename or ".." in parts or "" in parts:
                problems.append("%r is no path inside the package" % info.filename)
            elif stat.S_ISLNK(info.external_attr >> 16):
                problems.append("%s is a symbolic link in the package" % info.filename)
            else:
                packed[info.filename] = z.read(info)
    for item in sorted(set(packed) - set(staged)):
        problems.append("%s is in the package but not in the stage" % item)
    for item in sorted(set(staged) - set(packed)):
        problems.append("%s is in the stage but not in the package" % item)
    expected = {"driver.xml", "driver.lua", "LICENSE", "NOTICE"}
    if name == "awol_probe_icons":
        expected |= {"www/" + p for p in (ICON_SM, ICON_LG, *NAVIGATOR.values())}
    if set(packed) != expected:
        problems.append("holds %s, not exactly %s" % (sorted(packed), sorted(expected)))
    for item in sorted(set(packed) & set(staged)):
        data = packed[item]
        with open(staged[item], "rb") as f:
            source = f.read()
        if item == "driver.xml":
            try:
                package_root = ET.fromstring(data)
                stamp = {tag: package_root.findtext(tag) for tag in ("version", "modified")}
                stage_root = ET.fromstring(source)
                for tag, value in stamp.items():
                    stage_root.find(tag).text = value
                same = ET.canonicalize(ET.tostring(stage_root, encoding="unicode")) == ET.canonicalize(
                    ET.tostring(package_root, encoding="unicode")
                )
            except (ET.ParseError, AttributeError) as error:
                problems.append("driver.xml does not parse: %s" % error)
                continue
            if stamp["version"] != version:
                problems.append("<version> is %r, not %s" % (stamp["version"], version))
            if not same:
                problems.append("driver.xml differs from the stage beyond its <version> and <modified>")
        elif data != source:
            problems.append("%s differs from its stage" % item)
        if item.endswith((".lua", ".xml")) and OPENS_WINDOW.search(data):
            problems.append("%s opens the Lua command window" % item)
    if "driver.lua" in packed:
        with open(lua_source(root, name), "rb") as f:
            if f.read() != packed["driver.lua"]:
                problems.append("driver.lua is not tools/probes/%s/driver.lua" % (name if name in OWN_LUA else BASE))
    if "driver.xml" in packed:
        try:
            tree = ET.fromstring(packed["driver.xml"])
        except ET.ParseError:
            tree = None
        if tree is not None:
            # icons-design 8.5: every icon the package takes from itself must be in it, since a missing icon
            # is silent in Composer and cannot be put right for a device that exists.
            for path in icon_paths(tree):
                if "www/" + path not in packed:
                    problems.append("driver.xml names the icon %s, which is not www/%s in the package" % (path, path))
            declared = name == "awol_probe_icons" and icons != "none"
            if declares_icons(tree) != declared:
                problems.append(
                    "the icon declaration is %s in a probe where V55 says it is %s"
                    % ("there" if declares_icons(tree) else "missing", "required" if declared else "forbidden")
                )
    if problems:
        sys.exit("tools/probes/build.sh: %s:\n  %s" % (os.path.basename(package), "\n  ".join(problems)))


def main(argv):
    command = argv[0]
    if command == "check":
        cut, at, options = argv.index("--"), 2, {}
        while at < cut and argv[at].startswith("--"):
            options[argv[at][2:]] = argv[at + 1]
            at += 2
        if sorted(options) != ["icons", "navigator", "powerdelay"]:
            fail("check wants --navigator, --icons and --powerdelay, got %s" % sorted(options))
        check(argv[1], options, argv[at:cut], argv[cut + 1 :])
    elif command == "stage":
        stage(*argv[1:9])
    elif command == "verify":
        verify(*argv[1:7])
    elif command == "list":
        for name in ORDER:
            kind = "net" if name == "awol_probe_net" else ("display" if name in DELTAS else "support")
            lua = name if name in OWN_LUA else BASE
            delta = (
                DELTAS[name][1]
                if name in DELTAS
                else (SUPPORT[name][1] if name in SUPPORT else "own driver.xml, own driver.lua")
            )
            print("%-22s %-8s lua from %-15s delta: %s" % (name, kind, lua, delta))
    else:
        fail("unknown command " + command)


main(sys.argv[1:])
PY_END

probe_py() {
	python3 -I -c "$PROBE_PY" "$@"
}

usage() {
	echo "usage: tools/probes/build.sh [--list] [net|tv|projector|fallback|icons|powerdelay|avswitch]..." >&2
	exit 2
}

probes=()
list_only=no
for arg in "$@"; do
	if [[ "$arg" == --list ]]; then
		list_only=yes
		continue
	fi
	found=no
	for candidate in "${ALL[@]}"; do
		if [[ "$arg" == "$candidate" || "awol_probe_$arg" == "$candidate" ]]; then
			found=yes
			already=no
			for have in "${probes[@]+"${probes[@]}"}"; do
				[[ "$have" != "$candidate" ]] || already=yes
			done
			[[ "$already" == yes ]] || probes+=("$candidate")
		fi
	done
	[[ "$found" == yes ]] || usage
done
if [[ "$list_only" == yes ]]; then
	probe_py list "$ROOT"
	exit 0
fi
if [[ ${#probes[@]} -eq 0 ]]; then
	probes=("${ALL[@]}")
fi

if [[ -n "${JOBS:-}" ]]; then
	if [[ ! "$JOBS" =~ ^[1-9][0-9]*$ ]]; then
		echo "build.sh: JOBS must be a whole number from 1 (JOBS=1 builds serially), not '$JOBS'" >&2
		exit 2
	fi
	max_jobs="$JOBS"
else
	max_jobs="$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 1)"
fi

icons="${PROBE_ICONS:-declared}"
icons_invert="${PROBE_ICONS_INVERT:-0}"
powerdelay="${PROBE_POWERDELAY:-10}"
if [[ "$icons" != declared && "$icons" != none ]]; then
	echo "build.sh: PROBE_ICONS must be declared or none, not '$icons'" >&2
	exit 2
fi
if [[ ! "$icons_invert" =~ ^[01]$ ]]; then
	echo "build.sh: PROBE_ICONS_INVERT must be 0 or 1, not '$icons_invert'" >&2
	exit 2
fi
if [[ "$powerdelay" != none ]] && { [[ ! "$powerdelay" =~ ^[0-9]{1,3}$ ]] || [[ "$((10#$powerdelay))" -gt 120 ]]; }; then
	echo "build.sh: PROBE_POWERDELAY must be none or a whole number from 0 to 120, not '$powerdelay'" >&2
	exit 2
fi
[[ "$powerdelay" == none ]] || powerdelay="$((10#$powerdelay))"

# What the release writes in build/ (tools/build.sh, tools/deploy.py,
# tools/collect.py, the dev loop and the Release workflow), and one package
# per src/*/driver.xml; the probes keep out of all of it.
release_names=(manifest.json changelog.html release-notes.md SHA256SUMS.txt attestations.sigstore.json
	awol-drivers.intoto.jsonl stage release dev collect)
release_xmls=()
for xml in "$ROOT"/src/*/driver.xml; do
	[[ -f "$xml" ]] || continue
	release_xmls+=("$xml")
	release_names+=("$(basename "$(dirname "$xml")")" "$(basename "$(dirname "$xml")").c4z")
done

refuse() {
	echo "tools/probes/build.sh: $*" >&2
	exit 1
}

for name in probes "${ALL[@]}"; do
	for taken in "${release_names[@]}"; do
		[[ "$name" != "$taken" && "$name.c4z" != "$taken" ]] || refuse "$name: the release uses that name in build/"
	done
done
for name in "${ALL[@]}"; do
	[[ ! -e "$ROOT/src/$name" ]] || refuse "src/$name exists: a probe is never in src/, which tools/build.sh releases"
done
for input in build build/probes LICENSE NOTICE tools/probes tools/make_icons.py src; do
	[[ ! -L "$ROOT/$input" ]] || refuse "$input is a symbolic link; refusing to read or write through it"
done
for required in LICENSE NOTICE; do
	[[ -f "$ROOT/$required" ]] || refuse "$required is missing: every package carries LICENSE and NOTICE"
done
[[ -f "$DP3" ]] || refuse "the dp3 packager is not at $DP3 (set DP3=...)"

logs="$(mktemp -d)"
trap 'rm -rf "$logs"' EXIT
mkdir "$logs/navigator"

# Every source file is what its probe's declaration says it is (the common rules,
# the declared delta of each display variant, the base's frame against the real driver's), and every
# file a package takes from elsewhere is there and the size it must be (the icons: the pair from src/,
# the Navigator group drawn into $logs/navigator), all before anything is staged or packed. A refusal
# here has changed nothing under build/probes/.
probe_py check "$ROOT" --navigator "$logs/navigator" --icons "$icons" --powerdelay "$powerdelay" \
	"${probes[@]}" -- "${release_xmls[@]}"

version="${PROBE_VERSION:-$((($(date -u +%s) - EPOCH_2026) / 60))}"
[[ "$version" =~ ^[1-9][0-9]{0,8}$ ]] || refuse "the version must be a whole number from 1 to 999999999, not $version"

# From here the run changes build/probes/: the packages it is about to build and the hashes of the
# last run go first, so that no older package of the same name can be served as this run's.
mkdir -p "$OUT"
rm -rf "${STAGE_ROOT:?}"
mkdir -p "$STAGE_ROOT"
rm -f "$OUT/SHA256SUMS.txt"
for name in "${probes[@]}"; do
	rm -f "$OUT/$name.c4z"
done

# Stage one probe (its files, with LICENSE and NOTICE, and the manifest dp3
# builds from: dp3 stamps <version> only then), pack it with no
# --allowexecute, and check the package against its stage.
build_probe() {
	local name="$1" stage="$STAGE_ROOT/$1"
	probe_py stage "$ROOT" "$name" "$stage" "$version" "$icons" "$icons_invert" "$powerdelay" "$logs/navigator"
	python3 "$DP3" --driver-version "$version" --update-modified "$stage" "$OUT" "$name.c4zproj" >/dev/null
	[[ -f "$OUT/$name.c4z" && ! -L "$OUT/$name.c4z" ]] || refuse "dp3 did not produce build/probes/$name.c4z"
	probe_py verify "$ROOT" "$name" "$OUT/$name.c4z" "$stage" "$version" "$icons"
	echo "built build/probes/$name.c4z (version $version)"
}

pids=()
for index in "${!probes[@]}"; do
	while [[ "$(jobs -rp | wc -l)" -ge "$max_jobs" ]]; do
		wait -n 2>/dev/null || true
	done
	(build_probe "${probes[$index]}") >"$logs/$index.log" 2>&1 &
	pids[index]=$!
done
status=0
for index in "${!probes[@]}"; do
	rc=0
	wait "${pids[$index]}" || rc=$?
	cat "$logs/$index.log"
	[[ "$rc" == 0 || "$status" != 0 ]] || status="$rc"
done
if [[ "$status" != 0 ]]; then
	# One package failed: take every package of this run away (the ones that built too), so that no
	# partial set and no stale package is left to be served; SHA256SUMS.txt was removed above.
	for name in "${probes[@]}"; do
		rm -f "$OUT/$name.c4z"
	done
	echo "tools/probes/build.sh: a package failed; every package of this run was removed and no SHA256SUMS.txt" \
		"was written" >&2
	exit "$status"
fi

(cd "$OUT" && sha256sum "${probes[@]/%/.c4z}") >"$OUT/SHA256SUMS.txt"
sed 's/^/  /' "$OUT/SHA256SUMS.txt"
echo "wrote build/probes/SHA256SUMS.txt; serve with: python3 -I tools/serve_install.py --label probes" \
	"$(printf 'build/probes/%s.c4z ' "${probes[@]}")"

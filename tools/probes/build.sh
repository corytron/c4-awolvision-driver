#!/usr/bin/env bash
# Build the throwaway Composer probes of docs/v1-design.md section 11.5
# (tools/probes/README.md is their runbook): build/probes/awol_probe_net.c4z,
# awol_probe_tv.c4z and awol_probe_projector.c4z, one per
# tools/probes/awol_probe_*/ folder. They are never the house's driver and
# never a release: they live outside src/, so tools/build.sh, build/manifest.json
# and the Release workflow never see them, and this script writes under
# build/probes/ only.
#
# Usage: tools/probes/build.sh [net|tv|projector]...
#   With no argument all three are built; with names only those (a second
#   build of awol_probe_net for the update-in-place steps of K1, K3 and K9).
#
# Release-style only: dp3 runs without --allowexecute, so no package opens the
# Lua command window, and nothing of the dev loop or its key is staged (a probe
# package holds driver.xml, driver.lua, LICENSE and NOTICE, nothing else; each
# is opened again after packing and checked). Every package carries LICENSE
# and NOTICE (Apache License 2.0, section 4).
#
# It refuses: a probe name the release uses in build/ or that exists under
# src/; a <name> or <model> that is a release driver's, or a <name> that does
# not start "AWOL probe: "; a <creator> other than c4-awolvision-driver; a
# driver.lua that calls AllowExecute(true); a symbolic link among its inputs or
# its output folder; and, when it builds either display probe, two display
# probes whose driver.lua files differ or whose driver.xml files differ in
# anything but <name>, <model> and the <proxy> element (K12 compares the
# proxy and nothing else).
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
# ~/c4-tools/drivers-driverpackager), PROBE_VERSION, JOBS.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SRC="$ROOT/tools/probes"
OUT="$ROOT/build/probes"
STAGE_ROOT="$OUT/stage"
DP3="${DP3:-$HOME/c4-tools/drivers-driverpackager/dp3/driverpackager.py}"
ALL=(awol_probe_net awol_probe_tv awol_probe_projector)
EPOCH_2026=1767225600 # 2026-01-01T00:00:00Z

probes=()
for arg in "$@"; do
	case "$arg" in
		net | tv | projector) probes+=("awol_probe_$arg") ;;
		awol_probe_net | awol_probe_tv | awol_probe_projector) probes+=("$arg") ;;
		*)
			echo "usage: tools/probes/build.sh [net|tv|projector]..." >&2
			exit 2
			;;
	esac
done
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
for input in build build/probes LICENSE NOTICE tools/probes; do
	[[ ! -L "$ROOT/$input" ]] || refuse "$input is a symbolic link; refusing to read or write through it"
done
for name in "${probes[@]}"; do
	for file in driver.xml driver.lua; do
		[[ -f "$SRC/$name/$file" && ! -L "$SRC/$name/$file" ]] || refuse "tools/probes/$name/$file is missing or a link"
	done
done
for required in LICENSE NOTICE; do
	[[ -f "$ROOT/$required" ]] || refuse "$required is missing: every package carries LICENSE and NOTICE"
done
[[ -f "$DP3" ]] || refuse "the dp3 packager is not at $DP3 (set DP3=...)"

# Each probe's driver.xml parses, names itself a probe, is no release driver,
# and its Lua opens no command window; the two display probes differ in their
# proxy and names only, and share one driver.lua.
check_display=no
for name in "${probes[@]}"; do
	[[ "$name" == awol_probe_net ]] || check_display=yes
done
python3 -I - "$SRC" "$check_display" "${probes[@]}" -- "${release_xmls[@]}" <<'PY'
import os
import re
import sys
import xml.etree.ElementTree as ET

src, check_display = sys.argv[1], sys.argv[2] == "yes"
cut = sys.argv.index("--")
probes, releases = sys.argv[3:cut], sys.argv[cut + 1 :]
OPENS_WINDOW = re.compile(r"AllowExecute\s*\(\s*(?:C4\s*,\s*)?true|AllowExecute\s*,\s*C4\s*,\s*true|gIsDevelopmentVersionOfDriver")


def fail(message):
    sys.exit("tools/probes/build.sh: " + message)


def parse(path):
    try:
        return ET.parse(path).getroot()
    except ET.ParseError as error:
        fail("%s does not parse: %s" % (path, error))


taken = {}
for path in releases:
    root = parse(path)
    for tag in ("name", "model"):
        taken.setdefault(tag, set()).add((root.findtext(tag) or "").strip())

for name in probes:
    folder = os.path.join(src, name)
    root = parse(os.path.join(folder, "driver.xml"))
    for tag in ("name", "model"):
        mine = (root.findtext(tag) or "").strip()
        if not mine or mine in taken.get(tag, set()):
            fail("%s: <%s> %r is empty or a release driver's" % (name, tag, mine))
    if not root.findtext("name").strip().startswith("AWOL probe: "):
        fail('%s: <name> must start "AWOL probe: "' % name)
    if (root.findtext("creator") or "").strip() != "c4-awolvision-driver":
        fail("%s: <creator> must be c4-awolvision-driver" % name)
    with open(os.path.join(folder, "driver.lua"), encoding="utf-8") as f:
        if OPENS_WINDOW.search(f.read()):
            fail("%s/driver.lua opens the Lua command window (AllowExecute(true)); probes are release-style" % name)

if check_display:
    tv, projector = (os.path.join(src, n) for n in ("awol_probe_tv", "awol_probe_projector"))
    with open(os.path.join(tv, "driver.lua"), "rb") as a, open(os.path.join(projector, "driver.lua"), "rb") as b:
        if a.read() != b.read():
            fail("awol_probe_tv/driver.lua and awol_probe_projector/driver.lua differ: K12 needs the same Lua")

    def frame(folder):
        root = parse(os.path.join(folder, "driver.xml"))
        for tag in ("name", "model"):
            root.find(tag).text = ""
        proxies = root.findall("proxies/proxy")
        if len(proxies) != 1:
            fail("%s/driver.xml must declare exactly one proxy" % folder)
        kind = (proxies[0].text or "").strip()
        proxies[0].text, proxies[0].attrib["name"] = "", ""
        return kind, ET.canonicalize(ET.tostring(root, encoding="unicode"), strip_text=True)

    (tv_kind, tv_frame), (pj_kind, pj_frame) = frame(tv), frame(projector)
    if (tv_kind, pj_kind) != ("tv", "projector"):
        fail("the display probes must declare the tv and the projector proxy, not %s and %s" % (tv_kind, pj_kind))
    if tv_frame != pj_frame:
        fail("the two display probes' driver.xml differ beyond <name>, <model> and the <proxy> element")
PY

version="${PROBE_VERSION:-$((($(date -u +%s) - EPOCH_2026) / 60))}"
[[ "$version" =~ ^[1-9][0-9]{0,8}$ ]] || refuse "the version must be a whole number from 1 to 999999999, not $version"

mkdir -p "$OUT"
rm -rf "${STAGE_ROOT:?}"
mkdir -p "$STAGE_ROOT"
rm -f "$OUT/SHA256SUMS.txt"
logs="$(mktemp -d)"
trap 'rm -rf "$logs"' EXIT

# Stage one probe (its two files with LICENSE and NOTICE, and the manifest dp3
# builds from: dp3 stamps <version> only then), pack it with no
# --allowexecute, and check the package against its stage.
build_probe() {
	local name="$1" stage="$STAGE_ROOT/$1" item
	mkdir -p "$stage"
	cp "$SRC/$name/driver.xml" "$SRC/$name/driver.lua" "$ROOT/LICENSE" "$ROOT/NOTICE" "$stage/"
	{
		echo "<Driver type=\"c4z\" name=\"$name\" squishLua=\"false\">"
		echo "<Items>"
		for item in driver.xml driver.lua LICENSE NOTICE; do
			echo "	<Item type=\"file\" name=\"$item\"/>"
		done
		echo "</Items>"
		echo "</Driver>"
	} >"$stage/$name.c4zproj"
	rm -f "$OUT/$name.c4z"
	python3 "$DP3" --driver-version "$version" --update-modified "$stage" "$OUT" "$name.c4zproj" >/dev/null
	[[ -f "$OUT/$name.c4z" && ! -L "$OUT/$name.c4z" ]] || refuse "dp3 did not produce build/probes/$name.c4z"
	python3 -I - "$OUT/$name.c4z" "$stage" "$version" <<'PY'
import os
import re
import sys
import xml.etree.ElementTree as ET
import zipfile

package, stage, version = sys.argv[1:4]
FILES = {"driver.xml", "driver.lua", "LICENSE", "NOTICE"}
OPENS_WINDOW = re.compile(rb"AllowExecute\s*\(\s*(?:C4\s*,\s*)?true|AllowExecute\s*,\s*C4\s*,\s*true|gIsDevelopmentVersionOfDriver")
problems = []
with zipfile.ZipFile(package) as z:
    names = [info.filename for info in z.infolist()]
    if sorted(names) != sorted(FILES):
        problems.append("holds %s, not exactly %s" % (sorted(names), sorted(FILES)))
    packed = {name: z.read(name) for name in FILES & set(names)}
for name, data in packed.items():
    if OPENS_WINDOW.search(data):
        problems.append("%s opens the Lua command window" % name)
    with open(os.path.join(stage, name), "rb") as f:
        staged = f.read()
    if name == "driver.xml":
        root = ET.fromstring(data)
        if root.findtext("version") != version:
            problems.append("<version> is %r, not %s" % (root.findtext("version"), version))
    elif data != staged:
        problems.append("%s differs from its stage" % name)
if problems:
    sys.exit("tools/probes/build.sh: %s:\n  %s" % (os.path.basename(package), "\n  ".join(problems)))
PY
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
[[ "$status" == 0 ]] || exit "$status"

(cd "$OUT" && sha256sum "${probes[@]/%/.c4z}") >"$OUT/SHA256SUMS.txt"
sed 's/^/  /' "$OUT/SHA256SUMS.txt"
echo "wrote build/probes/SHA256SUMS.txt; serve with: python3 -I tools/serve_install.py --label probes" \
	"$(printf 'build/probes/%s.c4z ' "${probes[@]}")"

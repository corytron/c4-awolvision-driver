#!/usr/bin/env bash
# The projector end to end against the Python fake projector (docs/fake-projector-design.md
# §7.6): Lua run in lua5.1 with the fake runtime (tests/helpers/fake_c4.lua), its network
# calls over real loopback TCP and UDP through the fake's socket bridge
# (tests/helpers/real_net.lua, tools/fakepj/bridge.py), against tools/fakepj.py serve.
# Until the driver exists the script is tests/e2e/bridge_selftest.lua (a PJLink exchange,
# a 4660 ACK, a search, a wake and its notifications); tests/e2e/projector_e2e.lua, the
# driver's own flows, runs beside it once it exists. Not part of `busted tests` or CI: it
# needs curl and listening sockets. tools/check.sh --only e2e runs it.
#
# Usage: tools/e2e_projector.sh [--script FILE]... [--trace] [--keep]
#   --script  run this Lua script instead of the default ones (repeatable)
#   --trace   print every bridge call of the transport
#   --keep    keep the temporary directory (the fakes' logs and state, the scripts' output)
#
# What it does, in a private temporary directory (several runs at once do not meet: their
# own state directories, every port of 127.0.0.1 the system's pick):
#   1. one fake per script (tools/fakepj.py serve: one ltv3500pro on ports 0, the control
#      API on port 0, --time-scale E2E_FAKEPJ_TIME_SCALE, its own state directory), all
#      started at once, each ready once its server.json answers;
#   2. the scripts, each a lua5.1 of its own beside the others (JOBS at a time), with
#      E2E_STATE_DIR (its fake's state directory, where real_net finds the control URL and
#      the token), E2E_TIME_SCALE, E2E_TRACE and TMPDIR set; each prints PASS, FAIL and SKIP
#      lines and a summary "e2e: N passed, N failed, N skipped", printed here in the order of
#      the scripts once all have ended, then a total;
#   3. the fakes stopped (also on failure or interruption).
# Exit 0 when every check passed, 1 when one failed, 2 when the run could not start (a tool
# or file missing, a fake not starting).
#
# Environment:
#   E2E_FAKEPJ_TIME_SCALE  the fakes' --time-scale, which the bridge's sessions take too
#                          (default 20: the 3 s of a resume take 0.15 s)
#   JOBS                   how many scripts run at once (default: nproc)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

SCRIPTS=()
TRACE=""
KEEP=""
while [[ $# -gt 0 ]]; do
	case "$1" in
	--script)
		[[ $# -ge 2 ]] || {
			echo "e2e: --script needs a file" >&2
			exit 2
		}
		SCRIPTS+=("$2")
		shift 2
		;;
	--trace)
		TRACE=1
		shift
		;;
	--keep)
		KEEP=1
		shift
		;;
	-h | --help)
		sed -n '2,/^set -euo/p' "$0" | sed -e '$d' -e 's/^# \{0,1\}//'
		exit 0
		;;
	*)
		echo "e2e: unknown argument $1 (see --help)" >&2
		exit 2
		;;
	esac
done

SCALE="${E2E_FAKEPJ_TIME_SCALE:-20}"
if ! [[ "$SCALE" =~ ^[0-9]+([.][0-9]+)?$ ]] || [[ "$SCALE" =~ ^0+([.]0+)?$ ]]; then
	echo "e2e: E2E_FAKEPJ_TIME_SCALE must be a number above 0, not $SCALE" >&2
	exit 2
fi

if [[ ${#SCRIPTS[@]} -eq 0 ]]; then
	SCRIPTS=(tests/e2e/bridge_selftest.lua)
	if [[ -f tests/e2e/projector_e2e.lua ]]; then
		SCRIPTS+=(tests/e2e/projector_e2e.lua)
	fi
fi

for tool in curl lua5.1 python3; do
	if ! command -v "$tool" >/dev/null 2>&1; then
		echo "e2e: $tool is not installed" >&2
		exit 2
	fi
done
for file in tools/fakepj.py tools/fakepj/server.py tools/fakepj/bridge.py tests/helpers/real_net.lua \
	tests/helpers/fake_c4.lua tests/fixtures/fake_projector.json "${SCRIPTS[@]}"; do
	if [[ ! -f "$file" ]]; then
		echo "e2e: $file is missing (docs/fake-projector-design.md §9.1)" >&2
		exit 2
	fi
done

WORK="$(mktemp -d "${TMPDIR:-/tmp}/c4e2e-pj.XXXXXX")"
case "$WORK" in
*[[:space:]]*)
	echo "e2e: the temporary directory $WORK holds white space; set TMPDIR to a path without" >&2
	rm -rf "$WORK"
	exit 2
	;;
esac
FAKE_PIDS=()

fakepj() {
	local i="$1"
	shift
	python3 -I tools/fakepj.py --state-dir "$WORK/state-$i" "$@"
}

# shellcheck disable=SC2317,SC2329 # run by the EXIT trap
cleanup() {
	local pid
	for pid in "${FAKE_PIDS[@]}"; do
		kill "$pid" 2>/dev/null || true
		wait "$pid" 2>/dev/null || true
	done
	if [[ -n "$KEEP" ]]; then
		echo "e2e: kept $WORK"
	else
		rm -rf "$WORK"
	fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM

# 1. The fakes, one per script, every port the system's pick.
for i in "${!SCRIPTS[@]}"; do
	fakepj "$i" serve --control-port 0 --pj ltv3500pro,pjlink=0,k01=0,udp=0,wol=0 --time-scale "$SCALE" \
		--quiet >"$WORK/fake-$i.log" 2>&1 &
	FAKE_PIDS[i]=$!
done
for i in "${!SCRIPTS[@]}"; do
	started=""
	for _ in $(seq 1 100); do
		if [[ -s "$WORK/state-$i/server.json" ]] && fakepj "$i" projectors >/dev/null 2>&1; then
			started=1
			break
		fi
		if ! kill -0 "${FAKE_PIDS[$i]}" 2>/dev/null; then
			echo "e2e: the fake for ${SCRIPTS[$i]} exited at start:" >&2
			cat "$WORK/fake-$i.log" >&2
			exit 2
		fi
		sleep 0.2
	done
	if [[ -z "$started" ]]; then
		echo "e2e: the fake for ${SCRIPTS[$i]} did not start within 20 s:" >&2
		cat "$WORK/fake-$i.log" >&2
		exit 2
	fi
done

# 2. The scripts, each a lua5.1 of its own, JOBS at a time.
run_script() {
	local i="$1"
	set +e
	E2E_STATE_DIR="$WORK/state-$i" \
		E2E_TIME_SCALE="$SCALE" \
		E2E_TRACE="$TRACE" \
		TMPDIR="$WORK" \
		lua5.1 "${SCRIPTS[$i]}" >"$WORK/out-$i.txt" 2>&1
	echo "$?" >"$WORK/exit-$i"
}

JOBS="${JOBS:-$(nproc 2>/dev/null || echo 4)}"
[[ "$JOBS" =~ ^[1-9][0-9]*$ ]] || JOBS=1
pids=()
for i in "${!SCRIPTS[@]}"; do
	while [[ "$(jobs -rp | wc -l)" -gt "$((JOBS + ${#FAKE_PIDS[@]} - 1))" ]]; do
		wait -n 2>/dev/null || true
	done
	run_script "$i" &
	pids+=("$!")
done
for pid in "${pids[@]}"; do
	wait "$pid" 2>/dev/null || true
done

status=0
total_pass=0
total_fail=0
total_skip=0
for i in "${!SCRIPTS[@]}"; do
	echo "e2e: ${SCRIPTS[$i]}"
	cat "$WORK/out-$i.txt"
	code="$(cat "$WORK/exit-$i" 2>/dev/null || echo 2)"
	summary="$(grep -E '^e2e: [0-9]+ passed, [0-9]+ failed, [0-9]+ skipped$' "$WORK/out-$i.txt" | tail -n 1 || true)"
	if [[ -z "$summary" ]]; then
		echo "e2e: ${SCRIPTS[$i]} ended without its summary (exit $code)"
		status=1
		continue
	fi
	read -r p f k <<<"$(sed -E 's/^e2e: ([0-9]+) passed, ([0-9]+) failed, ([0-9]+) skipped$/\1 \2 \3/' <<<"$summary")"
	total_pass=$((total_pass + p))
	total_fail=$((total_fail + f))
	total_skip=$((total_skip + k))
	if [[ "$code" -ne 0 || "$f" -ne 0 ]]; then
		status=1
	fi
done
if [[ ${#SCRIPTS[@]} -gt 1 ]]; then
	echo "e2e total: $total_pass passed, $total_fail failed, $total_skip skipped"
fi

# 3. The fakes stopped (the trap kills them on any other way out).
for i in "${!SCRIPTS[@]}"; do
	fakepj "$i" stop >/dev/null 2>&1 || true
done
for i in "${!SCRIPTS[@]}"; do
	for _ in $(seq 1 50); do
		if ! kill -0 "${FAKE_PIDS[$i]}" 2>/dev/null; then
			break
		fi
		sleep 0.1
	done
done
if [[ "$status" -ne 0 ]]; then
	for i in "${!SCRIPTS[@]}"; do
		echo "e2e: the last lines of the fake for ${SCRIPTS[$i]}:"
		tail -n 20 "$WORK/fake-$i.log" || true
	done
	if [[ -z "$KEEP" ]]; then
		echo "e2e: run again with --keep to keep the fakes' logs and state"
	fi
fi
exit "$status"

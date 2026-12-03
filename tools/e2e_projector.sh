#!/usr/bin/env bash
# The projector end to end against the Python fake projector (docs/fake-projector-design.md
# §7.6): Lua run in lua5.1 with the fake runtime (tests/helpers/fake_c4.lua), its network
# calls over real loopback TCP and UDP through the fake's socket bridge
# (tests/helpers/real_net.lua, tools/fakepj/bridge.py), against tools/fakepj.py serve.
# The scripts are tests/e2e/bridge_selftest.lua (the bridge itself: a PJLink exchange, a 4660
# ACK, a search, a wake and its notifications, an adoption and a follow after the `address`
# event, two projectors in one session) and tests/e2e/projector_e2e.lua, the driver's own flows.
# Not part of `busted tests` or CI: it needs curl and listening sockets.
# tools/check.sh --only e2e runs it.
#
# Usage: tools/e2e_projector.sh [--script FILE]... [--trace] [--keep]
#   --script  run this Lua script instead of the default ones (repeatable)
#   --trace   print every bridge call of the transport
#   --keep    keep the temporary directory (the fakes' logs and state, the scripts' output)
#
# What it does, in a private temporary directory (several runs at once do not meet: their
# own state directories, every port of 127.0.0.1 the system's pick):
#   1. one fake per script (tools/fakepj.py serve, the control API on port 0,
#      --time-scale E2E_FAKEPJ_TIME_SCALE, its own state directory), all started at once,
#      each ready once its server.json answers. What the fake is, and which host labels the
#      script's bridge session routes to which of its projectors, are the SCRIPT's settings,
#      in comment lines in its first 60 lines (below); a script with none gets one
#      ltv3500pro on ports 0 and routes its own hosts;
#   2. the scripts, each a lua5.1 of its own beside the others (JOBS at a time), with
#      E2E_STATE_DIR (its fake's state directory, where real_net finds the control URL and
#      the token), E2E_TIME_SCALE, E2E_ROUTES, E2E_TRACE and TMPDIR set; each prints PASS,
#      FAIL and SKIP lines and a summary "e2e: N passed, N failed, N skipped", printed here
#      in the order of the scripts once all have ended, then a total;
#   3. the fakes stopped (also on failure or interruption).
# Exit 0 when every check passed, 1 when one failed, 2 when the run could not start (a tool
# or file missing, a fake not starting).
#
# A script's settings, comment lines of its first 60 lines (a Lua script writes them `-- e2e:...`):
#   -- e2e:fake ARGS     arguments of `tools/fakepj.py serve` for this script's fake: --pj SPEC
#                        (PROFILE[,id=ID][,mac=MAC][,pjlink=PORT][,k01=PORT][,udp=PORT][,wol=PORT]),
#                        --set SWITCH=VALUE, --start on|standby|off, --notify HOST:PORT,
#                        --wol-port N. The lines of one script add up, in order: one --pj each makes
#                        a second projector in the one session. Words are separated by white space
#                        and hold no quotes. Not allowed (the harness sets them): --live, --bind,
#                        --control-port, --state-dir, --time-scale, --quiet. A --pj's host= and also=
#                        labels are IPv4 addresses the bridge can route (no loopback, broadcast,
#                        0.x or multicast address) and no two --pj of a script share one.
#                        Default: --pj ltv3500pro,pjlink=0,k01=0,udp=0,wol=0
#   -- e2e:routes LIST   HOST=PJ[:KIND],HOST=PJ[:KIND]... the host labels the script's bridge session
#                        routes at its start (tests/helpers/real_net.lua applies E2E_ROUTES): HOST an
#                        IPv4 label of the same kind (placeholders only; a host twice would overwrite
#                        its route), PJ a projector id of the --pj SPECs (id= of each, else pj1, pj2...
#                        by their order), KIND fake (default), silent or refused. Several hosts may
#                        name one projector (dual-homed). Default: none, the script routes its own.
#   A setting the shell cannot make sense of exits 2 before any fake starts, naming the script and the line.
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

# The settings of each script (see the header): FAKE_ARGS[i] the words of its `serve` command,
# ROUTES[i] its E2E_ROUTES. Read before anything starts; a bad one is a usage error.
DEFAULT_FAKE_ARGS="--pj ltv3500pro,pjlink=0,k01=0,udp=0,wol=0"
FAKE_ARGS=()
ROUTES=()
setting_lines() {
	head -n 60 "$1" | sed -n -E "s/^-- e2e:$2[[:space:]]+(.*[^[:space:]])[[:space:]]*\$/\1/p"
}
# An address label the bridge can route (tools/fakepj/bridge.py _label): a dotted IPv4 literal, no leading
# zeros, that is no loopback, 0.x, multicast or broadcast (a.b.c.255) address.
valid_label() {
	local o1 o2 o3 o4
	[[ "$1" =~ ^(0|[1-9][0-9]{0,2})(\.(0|[1-9][0-9]{0,2})){3}$ ]] || return 1
	IFS=. read -r o1 o2 o3 o4 <<<"$1"
	((o1 <= 255 && o2 <= 255 && o3 <= 255 && o4 <= 255)) || return 1
	((o1 != 0 && o1 != 127 && o1 < 224 && o4 != 255))
}
fail_setting() {
	echo "e2e: $1: $2" >&2
	exit 2
}
for i in "${!SCRIPTS[@]}"; do
	args=""
	while IFS= read -r line; do
		[[ -n "$line" ]] && args+="${args:+ }$line"
	done < <(setting_lines "${SCRIPTS[$i]}" fake)
	args="${args:-$DEFAULT_FAKE_ARGS}"
	read -r -a words <<<"$args"
	specs=()
	for ((w = 0; w < ${#words[@]}; w++)); do
		word="${words[$w]}"
		case "$word" in
		--pj | --set | --start | --notify | --wol-port)
			[[ $((w + 1)) -lt ${#words[@]} ]] || {
				echo "e2e: ${SCRIPTS[$i]}: '-- e2e:fake' ends after $word" >&2
				exit 2
			}
			w=$((w + 1))
			[[ "${words[$w]}" =~ ^[A-Za-z0-9_.,=:+/@-]+$ ]] || {
				echo "e2e: ${SCRIPTS[$i]}: '${words[$w]}' after $word is not a plain word" >&2
				exit 2
			}
			if [[ "$word" == --pj ]]; then
				specs+=("${words[$w]}")
			fi
			;;
		*)
			echo "e2e: ${SCRIPTS[$i]}: '-- e2e:fake' may carry --pj, --set, --start, --notify and --wol-port, not '$word'" >&2
			exit 2
			;;
		esac
	done
	FAKE_ARGS[i]="$args"
	# The projectors the script declares: their ids (id=, else pj1, pj2... by order) and labels (host=, also=)
	ids=" "
	labels=" "
	n=0
	for spec in "${specs[@]}"; do
		n=$((n + 1))
		IFS=, read -r -a parts <<<"$spec"
		id="pj$n"
		given=""
		for part in "${parts[@]:1}"; do
			case "$part" in
			id=*) id="${part#id=}" ;;
			host=*) given+=" ${part#host=}" ;;
			also=*) given+=" ${part#also=}" ;;
			esac
		done
		given="${given//+/ }"
		[[ "$ids" != *" $id "* ]] || fail_setting "${SCRIPTS[$i]}" "two --pj share the id $id"
		ids+="$id "
		for label in $given; do
			valid_label "$label" || fail_setting "${SCRIPTS[$i]}" \
				"--pj $spec: $label is not an address the bridge can route (a dotted IPv4 literal; no loopback, broadcast, 0.x or multicast address)"
			[[ "$labels" != *" $label "* ]] || fail_setting "${SCRIPTS[$i]}" \
				"--pj $spec: the address $label is another --pj's too (host= and also= labels are one projector's each)"
			labels+="$label "
		done
	done
	routes=""
	while IFS= read -r line; do
		[[ -n "$line" ]] && routes+="${routes:+,}$line"
	done < <(setting_lines "${SCRIPTS[$i]}" routes)
	if [[ -n "$routes" && ! "$routes" =~ ^[0-9.]+=[A-Za-z0-9_-]+(:[a-z]+)?(,[0-9.]+=[A-Za-z0-9_-]+(:[a-z]+)?)*$ ]]; then
		echo "e2e: ${SCRIPTS[$i]}: '-- e2e:routes $routes' is not HOST=PJ[:KIND],HOST=PJ..." >&2
		exit 2
	fi
	# Each route against what the script declares: the shell is the one place a mistake can still stop the run
	# before the fakes are up (a Lua error then comes late; a host twice would silently overwrite its route)
	routed=" "
	for item in ${routes//,/ }; do
		rhost="${item%%=*}"
		rest="${item#*=}"
		rpj="${rest%%:*}"
		rkind=fake
		[[ "$rest" != *:* ]] || rkind="${rest#*:}"
		valid_label "$rhost" || fail_setting "${SCRIPTS[$i]}" \
			"-- e2e:routes: $rhost is not an address the bridge can route (a dotted IPv4 literal; no loopback, broadcast, 0.x or multicast address)"
		case "$rkind" in
		fake | silent | refused) ;;
		*) fail_setting "${SCRIPTS[$i]}" "-- e2e:routes: the kind of $item is fake, silent or refused, not $rkind" ;;
		esac
		[[ "$ids" == *" $rpj "* ]] || fail_setting "${SCRIPTS[$i]}" \
			"-- e2e:routes: $item names $rpj, which is none of the script's projectors (${ids})"
		[[ "$routed" != *" $rhost "* ]] || fail_setting "${SCRIPTS[$i]}" \
			"-- e2e:routes: $rhost is routed twice (the second would overwrite the first)"
		routed+="$rhost "
	done
	ROUTES[i]="$routes"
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

# 1. The fakes, one per script, as the script's settings say.
for i in "${!SCRIPTS[@]}"; do
	read -r -a words <<<"${FAKE_ARGS[$i]}"
	fakepj "$i" serve --control-port 0 "${words[@]}" --time-scale "$SCALE" --quiet \
		>"$WORK/fake-$i.log" 2>&1 &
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
		E2E_ROUTES="${ROUTES[$i]}" \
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

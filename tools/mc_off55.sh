#!/usr/bin/env bash
# #55 Monte Carlo on the whole driver (tests/mc/off55_mc.lua) across processes: tools/mc_off55.sh [N per seed] [seeds]
# [first seed]. Writes one line per trial to build/mc/off55-<seed>.log and prints the totals and every failure.
set -euo pipefail
cd "$(dirname "$0")/.."
n=${1:-500}; seeds=${2:-8}; first=${3:-1}
eval "$(luarocks --lua-version 5.1 path)"
mkdir -p build/mc
for s in $(seq "$first" $((first + seeds - 1))); do
	MC_SEED=$s MC_N=$n busted --pattern=_mc tests/mc > "build/mc/off55-$s.log" 2>&1 &
done
wait || true
ok=$(cat build/mc/off55-*.log | grep -c '^MC ok' || true)
bad=$(cat build/mc/off55-*.log | grep -c '^MC FAIL' || true)
echo "off55 Monte Carlo: $ok ok, $bad failed, $((ok + bad)) trials"
grep -h '^MC FAIL' build/mc/off55-*.log | head -50 || true

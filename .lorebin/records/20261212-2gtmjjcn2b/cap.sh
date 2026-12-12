#!/bin/bash
# Compares the loader capped at four tasks with the uncapped builds on a JSC login node.
# Usage: bash cap.sh, after login.sh has built bin-8f3be97 and bin-overlap in the same directory.
set -euo pipefail
base=$SCRATCH_atmlaml/$USER/lorebin-test
export ZIG_GLOBAL_CACHE_DIR=$base/zig-cache PATH=$base/zig:$PATH
record=.lorebin/records/20261212-2gtmjjcn2b
cd "$base/repo"
echo "== $(hostname), $(nproc) CPUs in the affinity mask, load $(cut -d' ' -f1-3 /proc/loadavg)"
zig build -Doptimize=ReleaseSafe --prefix "$base/bin-cap4"
builds=("cache=$base/bin-8f3be97/bin/lorebin" "overlap=$base/bin-overlap/bin/lorebin" "cap4=$base/bin-cap4/bin/lorebin")
echo "== benchmark on scratch"
python3 -I "$record/hpc_bench.py" "$base/work" "${builds[@]}"
rm -rf "$base/work"
local=/tmp/lorebin-bench-$USER-$$
echo "== benchmark in $local"
python3 -I "$record/hpc_bench.py" "$local" "${builds[@]}"
rm -rf "$local"
echo "== done, load $(cut -d' ' -f1-3 /proc/loadavg)"

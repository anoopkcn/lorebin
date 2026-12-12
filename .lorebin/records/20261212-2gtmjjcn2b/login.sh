#!/bin/bash
# Tests and benchmarks lorebin on a JSC login node, on GPFS scratch and in local /tmp.
# Usage: bash login.sh, with the repository in $SCRATCH_atmlaml/$USER/lorebin-test/repo and
# Zig 0.17.1 in $SCRATCH_atmlaml/$USER/lorebin-test/zig, as set up for this record.
set -euo pipefail
base=$SCRATCH_atmlaml/$USER/lorebin-test
export ZIG_GLOBAL_CACHE_DIR=$base/zig-cache PATH=$base/zig:$PATH
record=.lorebin/records/20261212-2gtmjjcn2b
cd "$base/repo"
echo "== $(hostname), $(uname -m), $(. /etc/os-release; echo "$PRETTY_NAME"), $(rpm -q sqlite-libs)"
echo "   $(nproc) CPUs in the affinity mask, user CPU quota $(cat /sys/fs/cgroup/user.slice/user-$(id -u).slice/cpu.max), load $(cut -d' ' -f1-3 /proc/loadavg)"
df -hT "$base" /tmp | sed 's/^/   /'
touch "$base/stamp-probe"; stat -c '   scratch timestamps: mtime %y, ctime %z' "$base/stamp-probe"; rm "$base/stamp-probe"

echo "== zig build test (CLI tests in /tmp)"
if zig build test --summary all > "$base/test.log" 2>&1; then echo "passed"; else echo "FAILED"; fi
grep -E 'Build Summary|tests passed|failed|error' "$base/test.log" | grep -vE 'failed command|invalid STATUS' | head -20
zig build
echo "== cli.sh with temporary files on scratch"
mkdir -p "$base/tmp"
if TMPDIR=$base/tmp sh tests/cli.sh zig-out/bin/lorebin > "$base/cli-scratch.log" 2>&1; then echo "passed"; else echo "FAILED"; tail -n 20 "$base/cli-scratch.log"; fi

echo "== ReleaseSafe builds"
for rev in 9a174ea a767c8a 8f3be97; do
    rm -rf "$base/src-$rev" && mkdir "$base/src-$rev"
    git archive "$rev" | tar -x -C "$base/src-$rev"
    (cd "$base/src-$rev" && zig build -Doptimize=ReleaseSafe --prefix "$base/bin-$rev")
done
zig build -Doptimize=ReleaseSafe --prefix "$base/bin-overlap"
echo "built"

echo "== benchmark on scratch"
python3 -I "$record/hpc_bench.py" "$base/work" \
    "original=$base/bin-9a174ea/bin/lorebin" "onefile=$base/bin-a767c8a/bin/lorebin" \
    "cache=$base/bin-8f3be97/bin/lorebin" "overlap=$base/bin-overlap/bin/lorebin" \
    "overlap-allcpu=taskset -c 0-$(($(nproc) - 1)) $base/bin-overlap/bin/lorebin" \
    "overlap-20cpu=taskset -c 0-19 $base/bin-overlap/bin/lorebin"
rm -rf "$base/work"
local=/tmp/lorebin-bench-$USER-$$
echo "== benchmark in $local"
python3 -I "$record/hpc_bench.py" "$local" \
    "cache=$base/bin-8f3be97/bin/lorebin" "overlap=$base/bin-overlap/bin/lorebin"
rm -rf "$local"

echo "== eight concurrent loops of append, ls and search on scratch"
stress=$base/stress
rm -rf "$stress" "$stress".err.*
python3 -I -c 'import importlib.util, pathlib, sys
spec = importlib.util.spec_from_file_location("b", sys.argv[1])
b = importlib.util.module_from_spec(spec); spec.loader.exec_module(b); b.generate(pathlib.Path(sys.argv[2]), 1000)' \
    .lorebin/records/20261211-kzsqjw6nyw/bench.py "$stress"
sh "$record/stress.sh" "$base/bin-overlap/bin/lorebin" "$stress"
rm -rf "$stress" "$stress".err.*
echo "== done, load $(cut -d' ' -f1-3 /proc/loadavg)"

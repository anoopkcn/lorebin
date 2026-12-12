"""Time lorebin with settled record files, before and after the record cache.

Usage: python bench.py OLD_BINARY NEW_BINARY WORK_DIR

Generates the projects of ../20261211-kzsqjw6nyw/bench.py, waits until every file is older
than the cache's two-second window, checks that both binaries print the same `ls --json` and
`search --json`, then reports median times in ms for each binary.
"""
import importlib.util
import json
import shutil
import statistics
import subprocess
import sys
import time
from pathlib import Path

spec = importlib.util.spec_from_file_location("base", Path(__file__).parent / "../20261211-kzsqjw6nyw/bench.py")
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
RUNS = {100: 21, 1000: 21, 10000: 11}


def output(binary: str, root: Path, *args: str) -> str:
    return base.run(binary, root, *args)[1]


def measure(binary: str, root: Path, n: int, expected: set[str]) -> dict:
    cache = root / ".lorebin" / "cache"
    edited = root / ".lorebin" / "records" / base.huid(1) / "RECORD.md"
    times = {"ls": [], "search": [], "ls after one edit": [], "ls without index": [], "search without index": []}
    base.run(binary, root, "search", base.RARE)  # build the index and warm the file cache
    time.sleep(2.5)
    base.run(binary, root, "ls")  # trust the settled stamps
    for r in range(RUNS[n]):
        times["ls"].append(base.run(binary, root, "ls")[0])
        t, out = base.run(binary, root, "search", base.RARE, "--json")
        base.check(out, expected)
        times["search"].append(t)
        with edited.open("a") as f:
            f.write(f"\nEdit {r}.\n")
        times["ls after one edit"].append(base.run(binary, root, "ls")[0])
        shutil.rmtree(cache)
        times["ls without index"].append(base.run(binary, root, "ls")[0])
        shutil.rmtree(cache, ignore_errors=True)
        t, out = base.run(binary, root, "search", base.RARE, "--json")
        base.check(out, expected)
        times["search without index"].append(t)
    return {name: statistics.median(values) * 1000 for name, values in times.items()}


def main() -> None:
    old, new, work = sys.argv[1], sys.argv[2], Path(sys.argv[3])
    for n in base.SIZES:
        roots = {}
        for name in ("old", "new"):
            roots[name] = work / f"settled-{name}-{n}"
            shutil.rmtree(roots[name], ignore_errors=True)
            expected = base.generate(roots[name], n)
        time.sleep(2.5)
        for args in (("ls", "--json"), ("search", base.RARE, "--json")):
            if output(old, roots["old"], *args) != output(new, roots["new"], *args):
                raise SystemExit(f"outputs differ for {args} at {n} records")
            if output(new, roots["new"], *args) != output(new, roots["new"], *args):
                raise SystemExit(f"cached output differs for {args} at {n} records")
        row = {"records": n, "runs": RUNS[n]}
        for name, binary in (("old", old), ("new", new)):
            for key, value in measure(binary, roots[name], n, expected).items():
                row[f"{name} {key}"] = round(value, 1)
        print(json.dumps(row), flush=True)


if __name__ == "__main__":
    main()

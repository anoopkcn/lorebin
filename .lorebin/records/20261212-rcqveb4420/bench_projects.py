import argparse
import importlib.util
import json
import statistics
import tempfile
import time
from pathlib import Path


generator = Path(__file__).resolve().parents[1] / "20261211-kzsqjw6nyw/bench.py"
spec = importlib.util.spec_from_file_location("bench", generator)
bench = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bench)


def measure(binary, command, roots, case, run):
    total = 0
    results = []
    term = "cache" if case == "broad" else bench.RARE
    if case == "edited":
        term = f"probe{run:06d}"
    args = ("--file", "src/file1.zig") if case == "file" else (term,)
    for root in roots:
        if case == "missing":
            (root / ".lorebin/cache/index.sqlite").unlink()
        elif case == "edited":
            path = root / ".lorebin/records" / bench.huid(0) / "RECORD.md"
            with path.open("r+b") as record:
                record.seek(-len(term) - 1, 2)
                record.write(term.encode())
        elapsed, output = bench.run(binary, root, command, *args, "--json")
        total += elapsed * 1000
        results.append(output)
        if case == "edited":
            assert [m["record"]["id"] for m in json.loads(output)["result"]["matches"]] == [bench.huid(0)]
    return total, results


def compare(work, builds, count, size, runs):
    groups = [[work / str(build) / str(i) for i in range(count)] for build in range(2)]
    expected = {}
    for roots in groups:
        for root in roots:
            expected[root] = bench.generate(root, size)
            with (root / ".lorebin/records" / bench.huid(0) / "RECORD.md").open("ab") as record:
                record.write(b"\nplaceholder\n")
    time.sleep(2.5)
    sizes = []
    for (binary, command), roots in zip(builds, groups):
        for root in roots:
            output = bench.run(binary, root, command, bench.RARE, "--json")[1]
            bench.check(output, expected[root])
        sizes.append(sum((root / ".lorebin/cache/index.sqlite").stat().st_size for root in roots))
    print(f"{count} x {size} index (bytes) {sizes[0]} -> {sizes[1]}", flush=True)
    for case in ("selective", "broad", "file", "missing", "edited"):
        samples = [[], []]
        for run in range(runs):
            outputs = []
            for i in (run % 2, 1 - run % 2):
                elapsed, results = measure(*builds[i], groups[i], case, run)
                outputs.append(results)
                samples[i].append(elapsed)
            if outputs[0] != outputs[1]:
                raise ValueError(f"Different JSON for {count} x {size}, {case}, run {run}")
        medians = [round(statistics.median(values), 2) for values in samples]
        print(f"{count} x {size} {case} (ms) {medians[0]} -> {medians[1]}", flush=True)


def main():
    parser = argparse.ArgumentParser(description="Compare sequential Lorebin queries across generated projects.")
    parser.add_argument("baseline", type=Path)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--runs", type=int, default=9)
    args = parser.parse_args()
    builds = [(b, bench.ranked_command(b)) for b in (args.baseline.resolve(), args.candidate.resolve())]
    for count, size in ((20, 200), (4, 1000), (1, 10000)):
        with tempfile.TemporaryDirectory() as work:
            compare(Path(work), builds, count, size, args.runs)


if __name__ == "__main__":
    main()

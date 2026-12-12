import argparse
import json
import os
import statistics
import sys
import tempfile
import time
from pathlib import Path


sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "20261211-kzsqjw6nyw"))
import bench

edited = Path(".lorebin/records") / bench.huid(0) / "RECORD.md"


def measure(binary, roots, combined, case, run):
    term = "cache" if case == "broad" else bench.RARE
    if case == "missing":
        for root in roots:
            (root / ".lorebin/cache/index.sqlite").unlink()
    if case == "edited":
        term = f"probe{run:05d}{int(combined)}"
        for root in roots:
            with (root / edited).open("r+b") as record:
                record.seek(-len(term) - 1, 2)
                record.write(term.encode())
    args = ("--file", "src/file1.zig") if case == "file" else (term,)
    if combined:
        args += ("--global",)
    elapsed = size = passages = 0
    for root in roots[:1] if combined else roots:
        duration, output = bench.run(binary, root, "search", *args, "--json")
        elapsed += duration * 1000
        size += len(output.encode())
        result = json.loads(output)["result"]
        hits = result["matches"]
        passages += result["omitted"] + sum(len(hit["passages"]) for hit in hits)
        assert hits
        if case == "edited":
            assert all(hit["record"]["id"] == bench.huid(0) for hit in hits)
        if combined:
            assert sum(len(p["heading"].encode()) + len(p["text"].encode())
                       for hit in hits for p in hit["passages"]) <= 8000
    return elapsed, size, passages


def compare(work, count, size, args):
    os.environ["XDG_DATA_HOME"] = str(work / "data")
    roots = [work / str(i) for i in range(count)]
    for root in roots:
        bench.generate(root, size)
        with (root / edited).open("ab") as record:
            record.write(b"\nplaceholder\n")
        bench.run(args.candidate, root, "project", "upgrade")
    time.sleep(2.5)
    for root in roots:
        bench.run(args.baseline, root, "search", bench.RARE)
    for case in ("selective", "broad", "file", "missing", "edited"):
        samples = [[], []]
        for run in range(args.runs):
            for i in (run % 2, 1 - run % 2):
                binary = args.candidate if i else args.baseline
                samples[i].append(measure(binary, roots, bool(i), case, run))
            assert samples[0][-1][2] == samples[1][-1][2]
        times = [round(statistics.median(row[0] for row in group), 2) for group in samples]
        lengths = [statistics.median(row[1] for row in group) for group in samples]
        print(f"{count} x {size} {case} (ms) {times} (bytes) {lengths}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Compare separate local searches with one global search.")
    parser.add_argument("baseline", type=Path)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--runs", type=int, default=9)
    args = parser.parse_args()
    for count, size in ((20, 200), (4, 1000), (1, 10000)):
        with tempfile.TemporaryDirectory() as work:
            compare(Path(work), count, size, args)

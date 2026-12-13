import argparse
import json
import os
import runpy
import statistics
import tempfile
import time
from pathlib import Path


bench = runpy.run_path(str(Path(__file__).resolve().parents[1] / "20261211-kzsqjw6nyw/bench.py"))
run = bench["run"]
rare = bench["RARE"]


def measure(binary, root, size, runs):
    expected = bench["generate"](root, size)
    run(binary, root, "init")
    refresh = ("--refresh",) if "--refresh" in run(binary, root, "help", "search")[1] else ()
    records = root / ".lorebin/records"
    index = root / ".lorebin/cache/index.sqlite"
    edited = records / min(expected) / "RECORD.md"
    original = edited.read_bytes()
    updated = original.replace(b"zircon build failed", b"zircon build passed")
    if original == updated or len(original) != len(updated):
        raise ValueError("Expected a same-size edit in a matching record")
    total = broad_hits = 0
    for path in records.glob("*/RECORD.md"):
        text = path.read_bytes()
        total += len(text)
        broad_hits += b"cache" in text.lower()

    def search(term, *options):
        elapsed, output = run(binary, root, "search", term, "--json", *options)
        if term == rare:
            bench["check"](output, expected)
        return elapsed * 1000, output

    time.sleep(2.5)
    search(rare)
    index_size = index.stat().st_size
    samples = {key: [] for key in ("selective", "broad", "edited", "rebuild")}
    for trial in range(runs):
        elapsed, reference = search(rare)
        samples["selective"].append(elapsed)
        elapsed, output = search("cache")
        samples["broad"].append(elapsed)
        result = json.loads(output)["result"]
        if not result["matches"] or not result["omitted"] or "cache" not in output.lower():
            raise ValueError("Expected a broad search with omitted passages")
        edited.write_bytes(original if trial % 2 else updated)
        elapsed, output = search(rare, *refresh)
        samples["edited"].append(elapsed)
        phrase = "zircon build failed" if trial % 2 else "zircon build passed"
        if output == reference or phrase not in output:
            raise ValueError("The search missed the edit")
        index.unlink()
        elapsed, rebuilt = search(rare)
        samples["rebuild"].append(elapsed)
        if rebuilt != output:
            raise ValueError("Rebuilding the index changed the search results")

    return {
        "records": size,
        "markdown_bytes": total,
        "index_bytes": index_size,
        "broad_hits": broad_hits,
        "median_ms": {key: round(statistics.median(values), 2) for key, values in samples.items()},
        "samples_ms": {key: [round(x, 4) for x in values] for key, values in samples.items()},
    }


def main():
    parser = argparse.ArgumentParser(description="Measure local Lorebin searches in temporary projects.")
    parser.add_argument("binary", type=Path)
    parser.add_argument("--runs", type=int, default=11)
    parser.add_argument("--sizes", type=int, nargs="+", default=[100, 1000, 10000, 100000])
    args = parser.parse_args()
    for size in args.sizes:
        with tempfile.TemporaryDirectory() as work:
            os.environ["XDG_DATA_HOME"] = work
            result = measure(args.binary.resolve(), Path(work) / "project", size, args.runs)
            print(json.dumps(result), flush=True)


if __name__ == "__main__":
    main()

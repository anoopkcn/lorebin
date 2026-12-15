"""Time lorebin search on generated projects of 100, 1000 and 10000 records.

Usage: python bench.py LOREBIN_BINARY WORK_DIR
"""
import json
import random
import shutil
import statistics
import subprocess
import sys
import time
from pathlib import Path

ALPHABET = "0123456789abcdefghjkmnpqrstvwxyz"
WORDS = """cache index record resolver wheel module package build failure
stale revision branch commit environment python cluster node job queue
memory timeout parser token section heading passage budget query search
retry lock writer reader stream buffer offset file path directory link
version schema migration test fixture assert release debug compiler
linker symbol target platform toolchain network socket request response""".split()
RARE = "zircon"  # appears in exactly RARE_COUNT records
RARE_COUNT = 5
SIZES = [100, 1000, 10000]
RUNS = {100: 21, 1000: 21, 10000: 11}


def huid(i: int) -> str:
    return "".join(ALPHABET[(i >> (5 * k)) & 31] for k in range(12))


def paragraph(rng: random.Random, words: int) -> str:
    text = " ".join(rng.choice(WORDS) for _ in range(words))
    return text[0].upper() + text[1:] + "."


def generate(root: Path, n: int) -> set[str]:
    rng = random.Random(n)
    records = root / ".lorebin" / "records"
    records.mkdir(parents=True)
    rare = set(rng.sample(range(n), RARE_COUNT))
    expected = set()
    for i in range(n):
        rid = huid(i)
        findings = paragraph(rng, 60)
        if i in rare:
            findings += f" The {RARE} build failed on the cluster."
            expected.add(rid)
        body = (
            f"# {paragraph(rng, 6)[:-1]}\n\n"
            f"- TYPE: task\n- STATUS: {'CLOSED' if i % 3 else 'OPEN'}\n"
            f"- CREATED: 2026-12-01T00:00:00.000Z\n- TAGS: bench\n- FILES: src/file{i % 50}.zig\n\n"
            f"## Findings\n\n{findings}\n\n{paragraph(rng, 50)}\n\n"
            f"## Resolution\n\n{paragraph(rng, 50)}\n\n"
            f"## Next step\n\n{paragraph(rng, 30)}\n"
        )
        (records / rid).mkdir()
        (records / rid / "RECORD.md").write_text(body)
    return expected


def run(binary: str, root: Path, *args: str) -> tuple[float, str]:
    start = time.perf_counter()
    proc = subprocess.run([binary, "--root", str(root), *args], capture_output=True, text=True)
    elapsed = time.perf_counter() - start
    if proc.returncode != 0:
        raise SystemExit(f"{args} failed ({proc.returncode}): {proc.stderr}")
    return elapsed, proc.stdout


def ranked_command(binary):
    legacy = subprocess.run([binary, "help", "context"], capture_output=True)
    return "context" if legacy.returncode == 0 else "search"


def check(stdout: str, expected: set[str]) -> None:
    result = json.loads(stdout)["result"]
    matches = result["matches"] if isinstance(result, dict) else result
    ids = {m["record"]["id"] for m in matches}
    if ids != expected:
        raise SystemExit(f"unexpected IDs: {sorted(ids ^ expected)}")
    for m in matches:
        if "lines" in m:
            if not m["lines"] or not all(RARE in line["text"] for line in m["lines"]):
                raise SystemExit(f"bad excerpt for {m['record']['id']}: {m['lines']}")
        elif not any(RARE in p["text"] for p in m["passages"]):
            raise SystemExit(f"missing passage for {m['record']['id']}")


def main() -> None:
    binary, work = sys.argv[1], Path(sys.argv[2])
    report = []
    for n in SIZES:
        root = work / f"p{n}"
        shutil.rmtree(root, ignore_errors=True)
        expected = generate(root, n)
        size = sum(p.stat().st_size for p in (root / ".lorebin" / "records").glob("*/RECORD.md"))
        cache = root / ".lorebin" / "cache"
        edited = root / ".lorebin" / "records" / huid(0) / "RECORD.md"
        times = {"ls": [], "first search": [], "repeat search": [], "after one edit": []}
        run(binary, root, "ls")  # warm the OS file cache once
        for r in range(RUNS[n]):
            times["ls"].append(run(binary, root, "ls")[0])
            shutil.rmtree(cache, ignore_errors=True)
            t, out = run(binary, root, "search", RARE, "--json")
            check(out, expected)
            times["first search"].append(t)
            t, out = run(binary, root, "search", RARE, "--json")
            check(out, expected)
            times["repeat search"].append(t)
            with edited.open("a") as f:
                f.write(f"\nEdit {r}.\n")
            t, out = run(binary, root, "search", RARE, "--json")
            check(out, expected)
            times["after one edit"].append(t)
        index_size = (cache / "index.sqlite").stat().st_size
        row = {"records": n, "markdown_mb": size / 1e6, "index_mb": index_size / 1e6, "runs": RUNS[n]}
        for name, values in times.items():
            row[name] = statistics.median(values) * 1000
            row[name + " min"] = min(values) * 1000
            row[name + " max"] = max(values) * 1000
        report.append(row)
        print(json.dumps(row), flush=True)


if __name__ == "__main__":
    main()

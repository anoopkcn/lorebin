"""Run from the repository root with one or more release binaries as arguments."""
import json
import runpy
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

TASK = "r3nw8v2bk5ft"
NOTE = "k7mx4p9q2v8d"
EXTRA = [
    ("Cache", "A checksum failed during the download."),
    ("Reader", "Use loadRecord for the catalog."),
    ("Parser", "The parser rejects a malformed dependency_list."),
    ("Writer", "The lock serializes concurrent-writes."),
    ("Manual", "The manual mentions the checksum."),
    ("Log", "The log displays a checksum."),
    ("Output", "Print the checksum on a new line."),
    ("Checksum mismatch", "Reject a damaged archive."),
    ("Nightly", "The scheduler retries stalled jobs."),
    ("Bootstrap", "The tool creates an empty environment."),
]
CASES = [
    ("reinstall", TASK), ("reinstalls", TASK), ("uv reinstalls torch", TASK),
    ("version constraint", NOTE), ("pin", TASK), ("load record", 1),
    ("load_record", 1), ("dependencyList", 2), ("concurrentWrites", 3),
    ("checksum", 7), ("retry", 8), ("why is the scheduler stalled", 8),
    ("why is the glacier melting", None), ("quartzite", None),
    ("second copy", TASK), ("duplicate installations", TASK),
    (TASK, TASK), ("2.9.1+cu128", TASK),
]


def record_id(i):
    return f"{i:012d}" if isinstance(i, int) else i


def generate(root, enriched):
    records = root / ".lorebin/records"
    for src in Path("tests/zenv/.lorebin/records").glob("*/RECORD.md"):
        target = records / src.parent.name / src.name
        target.parent.mkdir(parents=True)
        text = src.read_text()
        if enriched and src.parent.name == TASK:
            text += "\n## Symptoms\n\nDuplicate installations leave a second copy of PyTorch.\n"
        target.write_text(text)
    for i, (title, body) in enumerate(EXTRA):
        folder = records / record_id(i)
        folder.mkdir()
        (folder / "RECORD.md").write_text(f"# {title}\n\n- TYPE: note\n- CREATED: 2026-12-01T00:00:00.000Z\n\n{body}\n")


def measure(binary, root, command):
    def query(q):
        output = subprocess.check_output([binary, "--root", root, command, q, "--json"])
        return [m["record"]["id"] for m in json.loads(output)["result"]["matches"]]

    top, unrelated, times = 0, 0, []
    for q, expected in CASES:
        ids = query(q)
        wanted = record_id(expected)
        relevant = {TASK, NOTE} if wanted in (TASK, NOTE) else {wanted}
        top += wanted in ids[:3]
        unrelated += len(set(ids) - relevant)
        print(q, ids)
        for _ in range(7):
            start = time.perf_counter()
            result = query(q)
            times.append((time.perf_counter() - start) * 1000)
            assert result == ids
    index = root / ".lorebin/cache/index.sqlite"
    print(binary, Path(binary).stat().st_size, "bytes, index", index.stat().st_size,
          "bytes, top 3", top, "/", sum(x is not None for _, x in CASES),
          "unrelated", unrelated, "median ms", round(statistics.median(times), 3))


def measure_large(binary, root, search):
    bench["generate"](root, 1000)
    # Lorebin rereads files written within the last two seconds.
    time.sleep(2.1)
    for query in ("zircon", "cache"):
        command = [binary, "--root", root, search, query, "--json"]
        expected = subprocess.check_output(command)
        times = []
        for _ in range(11):
            start = time.perf_counter()
            result = subprocess.check_output(command)
            times.append((time.perf_counter() - start) * 1000)
            assert result == expected
        index = root / ".lorebin/cache/index.sqlite"
        print(binary, query, "index", index.stat().st_size, "bytes, median ms", round(statistics.median(times), 3))


bench = runpy.run_path(".lorebin/records/sy4zby8j0r9z/bench.py")
for binary in sys.argv[1:]:
    command = bench["ranked_command"](binary)
    for enriched in (False, True):
        print("Enriched", enriched)
        with tempfile.TemporaryDirectory() as work:
            generate(Path(work), enriched)
            measure(binary, Path(work), command)
    with tempfile.TemporaryDirectory() as work:
        measure_large(binary, Path(work), command)

"""Time several lorebin builds on settled projects, as run on the JUPITER and JURECA login nodes for this record.

Usage: python3 -I hpc_bench.py WORK_DIR NAME=COMMAND [NAME=COMMAND ...]

COMMAND is a lorebin binary, optionally behind a wrapper such as `taskset -c 0-19`. Each build gets its own
project of 100, 1000 and 10000 generated records (the generator of ../20261211-kzsqjw6nyw/bench.py) in
WORK_DIR. Every run times each build in turn, starting with a different build each run, so that load from
other users affects all builds alike. After the files settle, every build must find a same-size in-place
edit and every appended edit at once, and all builds must print the same `ls --json` and `search --json` at
the end. Prints one JSON line per size with median times in ms.
"""
import importlib.util
import json
import shlex
import shutil
import statistics
import subprocess
import sys
import time
from pathlib import Path

spec = importlib.util.spec_from_file_location("base", Path(__file__).parent / "../20261211-kzsqjw6nyw/bench.py")
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
RUNS = {100: 11, 1000: 11, 10000: 7}
KEYS = ("ls", "search", "ls after one edit", "ls without index", "search without index")


def run(command: list[str], root: Path, *args: str) -> tuple[float, str]:
    start = time.perf_counter()
    proc = subprocess.run([*command, "--root", str(root), *args], capture_output=True, text=True)
    elapsed = time.perf_counter() - start
    if proc.returncode != 0:
        raise SystemExit(f"{command} {args} failed ({proc.returncode}): {proc.stderr}")
    return elapsed, proc.stdout


def expect_found(name: str, command: list[str], root: Path, query: str, rid: str) -> None:
    result = json.loads(run(command, root, "search", query, "--json")[1])["result"]
    matches = result["matches"] if isinstance(result, dict) else result
    found = {m["record"]["id"] for m in matches}
    if found != {rid}:
        raise SystemExit(f"{name}: search {query} found {sorted(found)}, expected {rid}")


def same_size_edit(path: Path) -> str:
    """Replaces the first word of the Findings paragraph with a new token of the same length."""
    text = path.read_text()
    start = text.index("## Findings\n\n") + len("## Findings\n\n")
    word = text[start:].split(" ")[0]
    token = ("zq" + "x" * len(word))[: len(word)]
    edited = text[:start] + token + text[start + len(word):]
    assert len(edited) == len(text)
    with path.open("r+") as f:
        f.write(edited)
    return token


def prepare(builds: dict, roots: dict) -> None:
    for name, command in builds.items():
        run(command, roots[name], "search", base.RARE)  # build the index and warm the file cache
    time.sleep(2.5)
    for name, command in builds.items():
        root = roots[name]
        run(command, root, "ls")  # trust the settled stamps
        token = same_size_edit(root / ".lorebin" / "records" / base.huid(2) / "RECORD.md")
        expect_found(name, command, root, token, base.huid(2))


def one_run(name: str, command: list[str], root: Path, n: int, r: int, expected: set[str], times: dict) -> None:
    cache = root / ".lorebin" / "cache"
    times["ls"].append(run(command, root, "ls")[0])
    t, out = run(command, root, "search", base.RARE, "--json")
    base.check(out, expected)
    times["search"].append(t)
    with (root / ".lorebin" / "records" / base.huid(1) / "RECORD.md").open("a") as f:
        f.write(f"\nEdit tok{r}y{n}.\n")
    times["ls after one edit"].append(run(command, root, "ls")[0])
    expect_found(name, command, root, f"tok{r}y{n}", base.huid(1))
    shutil.rmtree(cache, ignore_errors=True)
    times["ls without index"].append(run(command, root, "ls")[0])
    shutil.rmtree(cache, ignore_errors=True)
    t, out = run(command, root, "search", base.RARE, "--json")
    base.check(out, expected)
    times["search without index"].append(t)


def main() -> None:
    work = Path(sys.argv[1])
    builds = {name: shlex.split(command) for name, command in (arg.split("=", 1) for arg in sys.argv[2:])}
    names = list(builds)
    for n in base.SIZES:
        roots = {name: work / f"{name}-{n}" for name in names}
        expected = set()
        for root in roots.values():
            shutil.rmtree(root, ignore_errors=True)
            expected = base.generate(root, n)
        prepare(builds, roots)
        times = {name: {key: [] for key in KEYS} for name in names}
        for r in range(RUNS[n]):
            for k in range(len(names)):
                name = names[(r + k) % len(names)]
                one_run(name, builds[name], roots[name], n, r, expected, times[name])
        for args in (("ls", "--json"), ("search", base.RARE, "--json")):
            outputs = {name: run(command, roots[name], *args)[1] for name, command in builds.items()}
            if len(set(outputs.values())) != 1:
                raise SystemExit(f"outputs differ for {args} at {n} records")
        row = {"records": n, "runs": RUNS[n]}
        for name in names:
            for key in KEYS:
                row[f"{name} {key}"] = round(statistics.median(times[name][key]) * 1000, 1)
        print(json.dumps(row), flush=True)
        for root in roots.values():
            shutil.rmtree(root)


if __name__ == "__main__":
    main()

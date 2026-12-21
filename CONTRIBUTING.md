# Contributing to `lorebin`

This guide explains how to build `lorebin` from source, run the tests and publish a release. To try Lorebin in your own project, start with the [README quick start](README.md#quick-start) or the [documentation](https://lorebin.io/docs/).

## Build `lorebin` from source

Use the Zig toolchain listed under `.minimum_zig_version` in [the build manifest](build.zig.zon). On the first build, Zig downloads the SQLite source pinned in that file and compiles it into `lorebin` with FTS5 full-text search enabled. You can build and run `lorebin` without installing SQLite.

On Linux and macOS, run these commands from the `lorebin` repository to build the executable and make it available in your current shell.

```sh
zig build
export PATH="$PWD/zig-out/bin:$PATH"
lorebin --version
```

On Windows x64, run these commands in PowerShell with Git and Zig on your `PATH`.

```powershell
git clone https://github.com/anoopkcn/lorebin.git
Set-Location lorebin
zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseSafe
$env:Path = "$PWD\zig-out\bin;$env:Path"
lorebin --version
```

For future sessions, copy `lorebin` or `lorebin.exe` from `zig-out/bin/` to a directory on your `PATH`. To prepare for an offline build, run `zig build --fetch` while connected and keep the downloaded sources in `zig-pkg/`.

The [CI workflow](https://github.com/anoopkcn/lorebin/actions/workflows/ci.yml) runs only on tag pushes. To try a tagged Windows build without Zig, sign in to GitHub, open the successful run for that tag and download `lorebin-x86_64-windows` under **Artifacts**. Extract the ZIP and run `lorebin.exe --version`. The release checksums apply only to the files on the corresponding release page.

## Run the tests

On Linux and macOS, run the full suite from the `lorebin` repository. It uses Git, a POSIX shell, `realpath` and `jq`.

```sh
zig build test
```

The installer copies [SKILL.md](skills/lorebin/SKILL.md) verbatim. When revising a released guide, add the previous file's SHA-256 digest to `previous_sha256` in [src/skill.zig](src/skill.zig) so setup can upgrade unchanged copies. The [skill tests](tests/skill.sh) also check that setup protects local edits.

The [memory test](tests/memory.sh) saves an incident measurement, replaces the decision based on it and recovers both in a fresh checkout. It checks conflicting advice, verification warnings, handoffs and Git changes with and without matching identifiers. Run it separately with `sh tests/memory.sh zig-out/bin/lorebin` after `zig build`.

The [timeline test](tests/timeline.sh) checks revision binding, conditional plans, ownership and recovery after an index rebuild.

The [task lifecycle test](tests/lifecycle.sh) checks optional review in a standalone project and runs an author and a reviewer in separate Git worktrees against one host. The reviewer checks out the submitted commit, finds a defect and verifies the fix. The dependent task stays blocked until the review passes.

The [first session test](tests/first-session.sh) exercises work handoffs across two local Git checkouts with separate home directories. It checks that one search and one summary recover the failed fix, then traces a changed line back to the closed task. Run it separately with `sh tests/first-session.sh zig-out/bin/lorebin` after `zig build`. The Windows smoke test runs it too.

The [line history test](tests/history.sh) creates a temporary Git repository and a shallow clone on the same machine. It checks that a line still leads to the original task after a rename and that text retrieval works when Git cannot identify the change.

The [change review tests](tests/changes.sh) stage one edit and leave another in the same file. They check the exact ranges for each view and confirm that reviewing them preserves the index and working files. The tests also compare removing the worker limit with reindenting the same line. Run `sh tests/changes.sh zig-out/bin/lorebin` to exercise these cases separately.

The [rule tests](tests/rules.sh) check how Lorebin reports competing replacements, follows later revisions and clears the warning after a decision replaces both branches. Run them separately with `sh tests/rules.sh zig-out/bin/lorebin` after `zig build`.

The [relation tests](tests/relations.sh) check link types, task prerequisites, impact traces and optional advice. They compare graph results before and after a cited revision changes, with and without the SQLite index.

Run `zig build benchmark` with Node.js 20 or later to compare Lorebin with two file-based baselines, replay misspelled questions and check persistence across restarts. Run `npm ci --prefix tests/benchmark --ignore-scripts` once for exact token counts. The [benchmark](benchmark/README.md) runs independently of Lorebin. The [integration guide](tests/benchmark/README.md) explains how to compare a saved run with `--baseline`.

On Windows x64, run the CI smoke test from Git Bash. It checks record updates, search, concurrent writes, file paths and project skill installation in a temporary directory.

```sh
zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseSafe
bash tests/smoke.sh zig-out/bin/lorebin.exe
```

## Check the record model

`zig build test` runs [the graph test](tests/graph.sh) in a temporary project. It checks all four memory types, scoped choices, conflicting decisions, traversal in both directions and rebuilding SQLite from Markdown.

## Try the sample investigation

Run these commands from the repository root. The sample project in `tests/zenv` already contains closed tasks and a fact, so you can skip `lorebin project --init`.

```sh
lorebin --root tests/zenv recall --broad "reinstall" --max-bytes 300
lorebin --root tests/zenv show r3nw
```

The first `recall --broad` result matches `reinstall` to `reinstalls` in a closed task's title. Its findings explain why pinning the version failed. The resolution describes the workaround. The second command uses the short ID `r3nw` to show the handoff summary. Add `--full` to read the Markdown.

To find every record that lists `src/envbuild.zig`, query the sample checkout's index.

```sh
lorebin --root tests/zenv sync
lorebin --root tests/zenv query --json --stdin <<'SQL'
SELECT id, kind, status
FROM records JOIN files USING (doc)
WHERE path = 'src/envbuild.zig'
ORDER BY created, id;
SQL
```

The `result` object shows closed work and a fact. The fact has no status, so its third value is `null`.

```json
{
  "columns": ["id", "kind", "status"],
  "rows": [
    ["r3nw8v2bk5ft", "task", "CLOSED"],
    ["k7mx4p9q2v8d", "fact", null]
  ]
}
```

## Package a release

Set the candidate version in `build.zig.zon`. On Linux or macOS, run these checks from the repository root with Node.js 20 or later, `tar`, `zip`, `unzip` and `shasum` on your `PATH`.

```sh
zig build test
zig build benchmark
zig build release
(cd zig-out/releases && shasum -a 256 *.tar.gz *.zip > SHA256SUMS)
version=$(sed -n 's/^ *\.version = "\([^"]*\)",$/\1/p' build.zig.zon)
sh tests/release.sh "v$version"
```

The [package test](tests/release.sh) checks five archives in `zig-out/releases/`. Linux and macOS each get `x86_64` and `aarch64` tarballs. Windows x64 gets `lorebin-x86_64-windows.zip`. Each archive must contain only the executable and the license. The Linux binaries link statically against musl.

The test serves the local archives to the installer through a temporary replacement for `curl`. It checks the installed version, runs the smoke test, compares the embedded guides with their sources and verifies that a corrupt download leaves the previous binary intact. Only the package for the host platform runs.

To check a candidate without publishing, run the [Release workflow](.github/workflows/release.yml) manually on its branch. The build job tests the Linux x86-64 package. The other [hosted runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) test Linux ARM64, both macOS packages and Windows x64. Review the benchmark report and the results for each platform before tagging.

Publishing requires a separate tag push. The tag must match the committed version prefixed with `v`. After the package checks pass, the tag workflow verifies the checksums again and publishes the five archives and `SHA256SUMS` on GitHub Releases.

## Edit the website

The website and documentation at [lorebin.io](https://lorebin.io) are the static files in `website/`. The [Pages workflow](.github/workflows/static.yml) publishes them on every push to `main`. The documentation in `website/docs/index.html` is written by hand for people who use Lorebin. It follows one example from start to finish, so run the commands of a section you change and paste their real output. Detailed syntax belongs in `lorebin --help`, and guidance for coding agents belongs in `skills/lorebin/SKILL.md`.

The site has a light and a dark theme. Colors in `website/style.css` are `light-dark()` pairs, so check a visual change in both themes with the switch in the header.

Describe current behavior in the documentation and README. Leave out release numbers, changes from past releases and backward compatibility notes.

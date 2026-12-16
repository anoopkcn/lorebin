# Contributing to `lorebin`

This guide explains how to build `lorebin` from source, run the tests and publish a release. To try Lorebin in your own project, start with the [README walkthrough](README.md#get-started) or the [command reference](https://lorebin.io/docs/#command-reference).

## Build `lorebin` from source

Use the Zig toolchain listed under `.minimum_zig_version` in [the build manifest](build.zig.zon). On the first build, Zig downloads the SQLite source pinned in that file and compiles it into `lorebin` with FTS5 full-text search enabled. You can build and run `lorebin` without installing SQLite.

On Linux and macOS, run these commands from the `lorebin` repository to build the executable and make it available in your current shell.

```sh
zig build
export PATH="$PWD/zig-out/bin:$PATH"
lorebin version
```

On Windows x64, run these commands in PowerShell with Git and Zig on your `PATH`.

```powershell
git clone https://github.com/anoopkcn/lorebin.git
Set-Location lorebin
zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseSafe
$env:Path = "$PWD\zig-out\bin;$env:Path"
lorebin version
```

For future sessions, copy `lorebin` or `lorebin.exe` from `zig-out/bin/` to a directory on your `PATH`. To prepare for an offline build, run `zig build --fetch` while connected and keep the downloaded sources in `zig-pkg/`.

The [CI workflow](https://github.com/anoopkcn/lorebin/actions/workflows/ci.yml) runs only on tag pushes. To try a tagged Windows build without Zig, sign in to GitHub, open the successful run for that tag and download `lorebin-x86_64-windows` under **Artifacts**. Extract the ZIP and run `lorebin.exe version`. The release checksums apply only to the files on the corresponding release page.

## Run the tests

On Linux and macOS, run the full suite from the `lorebin` repository. It uses Git, a POSIX shell, `realpath` and `jq`.

```sh
zig build test
```

The [first session test](tests/first-session.sh) follows the README example across two local Git checkouts with separate home directories. It checks that one search and one summary recover the failed fix, then traces a changed line back to the closed task. Run it separately with `sh tests/first-session.sh zig-out/bin/lorebin` after `zig build`. The Windows smoke test runs it too.

The [line history test](tests/history.sh) creates a temporary Git repository and a shallow clone on the same machine. It checks that a line still leads to the original task after a rename and that text retrieval works when Git cannot identify the change.

The [change review tests](tests/changes.sh) stage one edit and leave another in the same file. They check the exact ranges for each view and confirm that reviewing them preserves the index and working files. The tests also compare removing the worker limit with reindenting the same line. Run `sh tests/changes.sh zig-out/bin/lorebin` to exercise these cases separately.

The [decision tests](tests/decisions.sh) check how Lorebin reports competing replacements, follows later revisions and clears the warning after a decision replaces both branches. Run them separately with `sh tests/decisions.sh zig-out/bin/lorebin` after `zig build`.

To compare search ranking across builds, run `zig build ranking`. It copies 32 closed tasks from [the fixed test project](tests/ranking/.lorebin/records) into a temporary directory. Each [query](tests/ranking/queries.tsv) names its source, expected record, file and search text. A dash marks an unused field. The benchmark uses local search with an 8,000-byte passage budget and does not need Git.

The report shows where each expected record ranked, how often it appeared in the first three results and the mean reciprocal rank. A first-place result contributes 1, a second-place result contributes 0.5 and a missing result contributes 0. The report counts queries that should return nothing separately. It also checks whether the expected record appears among the five titles from `search --brief`.

For queries with an expected match, the benchmark measures plain text output from both search modes and both summaries of the expected record. It also measures `skill show`. By default it estimates tokens from the byte count at four bytes per token. For model-specific counts, set `LOREBIN_TOKEN_COUNTER` to an executable that accepts file paths as arguments and prints one token count per file, in order, on separate lines. The counts exclude tool calls, agent responses and reasoning.

`zig build ranking` also reports whether a search starting from a line of code finds the passage that explains it. The script adds [seven records, two source excerpts and two synthetic examples](tests/ranking/locations) to two fresh copies of the fixed project. It searches by file alone, then adds the identifier from the line, first intact and then split at underscores. The two copies must produce identical JSON for every search. These results do not affect the original scores.

Each [case](tests/ranking/locations/cases.tsv) lists the location in the excerpt, the expected identifier, the target passage and any other supporting passages. A passage reference uses `RECORD_ID:LINE`. The report shows the target record's rank and whether the search returned the exact text at the target line. It lists a record as unsupported if none of its returned passages match the case. A dash in the target column means the line has no documented explanation, so every match counts as unsupported.

The `why` rows run `lorebin why PATH:LINE` in the same two directories without Git history. The command looks for a compound identifier, another spelling of that name or two distinct words from it with at most three intervening words in the same clause. If the line has no compound identifier, Lorebin looks for whole dotted calls such as `project.read` and quoted hyphenated names such as `"ls-files"`. The benchmark fails if the expected passage is missing from the first three results or if a negative case returns any matches. To run just the location cases after `zig build`, use `sh tests/ranking/locations.sh zig-out/bin/lorebin`.

With Git installed, `zig build ranking` also compares line, unstaged and staged lookups on the same identifiers in two independent repositories. Run `sh tests/ranking/reviews.sh zig-out/bin/lorebin` for this comparison alone. It uses the seven location records, [short excerpts](tests/ranking/reviews/records.tsv) and the [additional cases](tests/ranking/reviews/cases.tsv). Each lookup returns up to three records within 8,000 bytes. A hit must match both the record ID and the passage line. The report counts how many returned records are relevant (precision), how many expected records were found (recall) and how often a negative case returned nothing. It compares the ordered results across both copies.

The [agent evaluation](tests/agents/README.md) compares fixes and handoffs in fresh sessions with different access to project history. It needs a full clone so it can recreate the source and records available before a historical fix. Run it separately from the ranking tests.

On Windows x64, run the CI smoke test from Git Bash. It checks record updates, search, concurrent writes, file paths and project skill installation in a temporary directory.

```sh
zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseSafe
bash tests/smoke.sh zig-out/bin/lorebin.exe
```

## Test an upgrade

The [upgrade check](tests/upgrade.sh) takes the candidate binary first and a historical binary second. It needs `jq` and the `sqlite3` command. It creates private projects and registries, so it can exercise a failed upgrade without touching your own records. From a clone with the release tags, run the following commands in a POSIX shell.

```sh
(
    set -eu
    zig build
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    for tag in v0.4.6 v0.7.2 v0.7.5 v0.9.0; do
        mkdir "$tmp/$tag"
        git archive "$tag" build.zig build.zig.zon skills src | tar -xf - -C "$tmp/$tag"
        (cd "$tmp/$tag" && zig build -Doptimize=ReleaseSafe)
        sh tests/upgrade.sh zig-out/bin/lorebin "$tmp/$tag/zig-out/bin/lorebin"
    done
)
```

The `v0.4.6` check expects a refusal and verifies the previous binary can still read the records and inbox. The other cases compare JSON, check that unrelated Markdown and attachments survive an edit, rebuild an incompatible index and restore failed upgrades. See the [upgrade guide](UPGRADING.md) for recovery steps.

## Try the sample investigation

Run these commands from the repository root. The sample project in `tests/zenv` already contains a closed task and a note, so you can skip `lorebin init`.

```sh
lorebin --root tests/zenv search "reinstall" --max-bytes 300
lorebin --root tests/zenv show r3nw
```

The first `search` result matches `reinstall` to `reinstalls` in a closed task's title. Its findings explain why pinning the version failed. The resolution describes the workaround. The second command uses the short ID `r3nw` to show the handoff summary. Add `--full` to read the Markdown.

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

The `result` object shows a closed task and a note. The note has no status, so its third value is `null`.

```json
{
  "columns": ["id", "kind", "status"],
  "rows": [
    ["r3nw8v2bk5ft", "task", "CLOSED"],
    ["k7mx4p9q2v8d", "note", null]
  ]
}
```

## Package a release

Set the candidate version in `build.zig.zon`. On Linux or macOS, run these checks from the repository root with `tar`, `zip`, `unzip` and `shasum` on your `PATH`.

```sh
zig build test
zig build ranking
zig build release
(cd zig-out/releases && shasum -a 256 *.tar.gz *.zip > SHA256SUMS)
version=$(sed -n 's/^ *\.version = "\([^"]*\)",$/\1/p' build.zig.zon)
sh tests/release.sh "v$version"
```

The [package test](tests/release.sh) checks five archives in `zig-out/releases/`. Linux and macOS each get `x86_64` and `aarch64` tarballs. Windows x64 gets `lorebin-x86_64-windows.zip`. Each archive must contain only the executable and the license. The Linux binaries link statically against musl.

The test serves the local archives to the installer through a temporary replacement for `curl`. It checks the installed version, runs the smoke test, compares the embedded guides with their sources and verifies that a corrupt download leaves the previous binary intact. Only the package for the host platform runs. [Test the upgrade](#test-an-upgrade) separately on disposable data.

To check a candidate without publishing, run the [Release workflow](.github/workflows/release.yml) manually on its branch. The build job tests the Linux x86-64 package. The other [hosted runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) test Linux ARM64, both macOS packages and Windows x64. Review the ranking report and the results for each platform before tagging.

Publishing requires a separate tag push. The tag must match the committed version prefixed with `v`. After the package checks pass, the tag workflow verifies the checksums again and publishes the five archives and `SHA256SUMS` on GitHub Releases.

## Edit the website

The website and documentation at [lorebin.io](https://lorebin.io) are the static files in `website/`. The [Pages workflow](.github/workflows/static.yml) publishes them on every push to `main`. The command reference in `website/docs/index.html` is written by hand, so update it when a command, option or output changes.

Describe current behavior in the documentation and README. Leave out release numbers, changes from past releases and backward compatibility notes.

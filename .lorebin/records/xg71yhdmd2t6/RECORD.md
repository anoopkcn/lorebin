# 0.8 - Show the evidence behind a line with lorebin why

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-15T22:03:11.751Z
- UPDATED: 2026-12-15T23:17:31.537Z
- SLUG: why-command
- TAGS: roadmap, v0.8
- FILES: src/main.zig, src/help.zig, tests/cli.sh, website/docs/index.html
- DEPENDS-ON: 1akenpw9qhmw, q7xxtm3sgk18
- SOURCE: bcnkcfdnqtwd, c8jpvx35wx5f
- FILES: src/why.zig
- FILES: src/identifiers.zig
- FILES: src/history.zig
- FILES: src/source.zig
- FILES: src/retrieval.zig
- FILES: build.zig
- FILES: tests/history.sh
- FILES: tests/smoke.sh
- FILES: tests/ranking.sh
- FILES: tests/ranking/locations.sh
- FILES: README.md
- FILES: CONTRIBUTING.md
- VERIFIED: 2026-12-15

## Objective

Give someone reading code a single offline command to find the investigation behind a line. Start with `lorebin why PATH:LINE` and provide an unambiguous way to supply paths that contain a colon.

## Acceptance criteria

- Combine explicit Git links and identifier matches without repeating records. Show a short passage, the record ID, the reason for the match and any supporting commit in terminal and JSON output.
- Distinguish a documented trade-off from speculation. The tag example must explain the cost of filtering without claiming that 2048 is the optimal cutoff.
- Report absent evidence, unavailable history and invalid locations distinctly. Test a plain directory, a Windows path, a tight byte budget and repeated runs with the same input.
- Document a working example and run `zig build test` and the location benchmarks. Record results for both positive and negative cases.

## Resolution

Run `lorebin why PATH:LINE` or `lorebin why --file PATH --line LINE` in the current checkout. Both forms use a project-relative path and a one-based line number. The second form keeps a colon in the filename separate from the line number.

Read the line once and resolve Git references and identifier matches in the same local index transaction. Show records supported by both first, then other Git links, then text matches alone. Keep each current record once and quote its passage with the line number. The default limits are three records and 8,000 bytes across headings and passages.

The JSON result reports Git history separately from the matches. An empty list with no omissions means the search found no evidence. With omissions, the byte budget excluded every matching passage. Invalid locations produce a diagnostic and a nonzero exit code.

The [location benchmark](../../../tests/ranking/locations.sh) and [Git history tests](../../../tests/history.sh) now run the public command. The separate test executable is no longer needed.

## Verification

In this checkout, `lorebin why src/index.zig:29 --limit 2` returned note `c8jpvx35wx5f` at line 10 and task `8z90c28yemj8` at line 26. The commit was `ac689b8092e852c37dd379a3143c73cb30ea9821`. Checking a common tag first increased the five-hit search time from 2 ms to 12 ms. The record documents the 2,048-row cutoff but the measurement does not establish an optimum. At `src/Catalog.zig:115` the commit had no task ID and the text match still found `xq3ywxafmprm` at line 24.

Repeated runs of `zig build ranking` produced identical reports. Both expected passages ranked first in the two fresh copies of the benchmark project. Neither negative case returned a match. Across the four cases, `why` returned zero unsupported records. Ordinary search kept 18 of 20 targets in the first three results with a mean reciprocal rank of 0.9250.

On arm64 macOS with Zig 0.17.1, Debug and ReleaseSafe each passed 39 unit tests and three shell suites. The smoke test passed. The CLI tests covered a plain directory, Windows-style separators, a colon in a filename, invalid locations, byte limits and repeated JSON output. The Windows x64 build compiled. Windows and Linux execution were not tested.

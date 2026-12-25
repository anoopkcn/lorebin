# 0.8 - Show the evidence behind a line with lorebin why

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:03:11.751Z
- UPDATED: 2026-12-15T23:17:31.537Z
- SLUG: why-command
- TAGS: roadmap, v0.8
- FILES: src/main.zig, src/help.zig, tests/cli.sh, website/docs/index.html
- REQUIRES: 1akenpw9qhmw, q7xxtm3sgk18
- SOURCE: bcnkcfdnqtwd, c8jpvx35wx5f
- FILES: src/why.zig
- FILES: src/identifiers.zig
- FILES: src/history.zig
- FILES: src/source.zig
- FILES: src/retrieval.zig
- FILES: build.zig
- FILES: tests/history.sh
- FILES: tests/smoke.sh
- FILES: README.md
- FILES: CONTRIBUTING.md
- VERIFIED: 2026-12-15
- ACTION: {"id":"xg71yhdmd2t6","action":"create","statement":"ce7c5459237bf8b3c635c3a7cec40fdb7a528070f64576f09abb1e0bf0c4da9e","created":{"at":"2026-12-15T22:03:11.751Z"},"data":{}}
- ACTION: {"id":"import-xg71yhdmd2t6","action":"close","statement":"ce7c5459237bf8b3c635c3a7cec40fdb7a528070f64576f09abb1e0bf0c4da9e","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Give someone reading code a single offline command to find the investigation behind a line. Start with `lorebin why PATH:LINE` and provide an unambiguous way to supply paths that contain a colon.

## Acceptance criteria

- Combine explicit Git links and identifier matches without repeating records. Show a short passage, the record ID, the reason for the match and any supporting commit in terminal and JSON output.
- Distinguish a documented trade-off from speculation. The tag example must explain the cost of filtering without claiming that 2048 is the optimal cutoff.
- Report absent evidence, unavailable history and invalid locations distinctly. Test a plain directory, a Windows path, a tight byte budget and repeated runs with the same input.
- Document a working example and run `zig build test` and record results for both positive and negative cases.

## Resolution

Run `lorebin why PATH:LINE` or `lorebin why --file PATH --line LINE` in the current checkout. Both forms use a project-relative path and a one-based line number. The second form keeps a colon in the filename separate from the line number.

Read the line once and resolve Git references and identifier matches in the same local index transaction. Show records supported by both first, then other Git links, then text matches alone. Keep each current record once and quote its passage with the line number. The default limits are three records and 8,000 bytes across headings and passages.

The JSON result reports Git history separately from the matches. An empty list with no omissions means the search found no evidence. With omissions, the byte budget excluded every matching passage. Invalid locations produce a diagnostic and a nonzero exit code.

The [Git history tests](../../../tests/history.sh) now run the public command. The separate test executable is no longer needed.

## Verification

On arm64 macOS with Zig 0.17.1, Debug and ReleaseSafe each passed 39 unit tests and three shell suites. The smoke test passed. The CLI tests covered a plain directory, Windows-style separators, a colon in a filename, invalid locations, byte limits and repeated JSON output. The Windows x64 build compiled. Windows and Linux execution were not tested.

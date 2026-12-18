# Filter timestamp-only Git entries before pairing paths with patch sections

- TYPE: finding
- CREATED: 2026-12-18T04:49:24.796Z
- UPDATED: 2026-12-18T04:49:24.796Z
- FILES: src/diff.zig, tests/changes.sh
- SOURCE: 6r4dra50he69

With diff.autoRefreshIndex=false, rewriting a tracked file with identical bytes can leave an M entry in git diff --raw without a patch section. A later real change then fails review or can be paired with the wrong filename. For unstaged changes, request --numstat in the same Git process and match its NUL-delimited paths against the raw entries.

## Evidence

Git 2.56.0 on macOS rewrote the index with automatic refresh enabled even with GIT_OPTIONAL_LOCKS=0. With refresh disabled, tests/changes.sh verifies the index bytes before and after reviewing a touched file, a tab in a filename, a binary change and a rename.

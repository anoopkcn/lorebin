# Fix source TODO scanning, missing --file handling and ref SQLite overhead

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T00:22:05.793Z
- TAGS: bug, performance
- FILES: src/source.zig, tests/cli.sh
- ACTION: {"id":"4qs1d3q5aa9t","action":"create","statement":"eba71b72eac7874db0d2fc410ff798cf771269e365975313666efc004b0a4f29","created":{"at":"2026-12-12T00:22:05.793Z"},"data":{}}
- ACTION: {"id":"import-4qs1d3q5aa9t","action":"close","statement":"eba71b72eac7874db0d2fc410ff798cf771269e365975313666efc004b0a4f29","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Findings

- `source.scan` ran SQLite `index.search` for `ref` even though `Catalog.load` already held every record in memory.
- `todoMarker` matched only the first `TODO` on a line, falsely matched `;` statement terminators, Markdown `# TODO:` headings, and `--` in non-comment contexts, missed `//! TODO:` and `TODO(author):`, tripped on apostrophes/lifetimes, and left trailing code after inline `*/`.
- `todo --file` silently exited `0` on missing paths or `./` prefixes, pruned directories without checking the path separator, and returned the pre-edit revision after `--apply`.
- Walking source files allocated via `page_allocator` per file, read `.unlimited` bytes before detecting binary files, and hashed files containing `TODO` even with zero matching markers.

## Resolution

- Removed `index.zig` from `source.zig` and scanned already-loaded `Catalog` records directly for `ref`.
- Rewrote `todoMarker` to scan all occurrences per line, restrict `#`/`;`/`--` by extension, support `//!`, `TODO(...)`, and inline `*/`, and avoid apostrophe/lifetime false negatives.
- Normalized leading `./` on `--file`, enforced separator boundaries during pruning, returned `FileNotFound` (exit 3) when `--file` matches nothing, and updated hit revisions to the post-edit hash after `--apply`.
- Reused a single buffer across walked files, inspected the first 8 KB for NUL bytes before reading full files, and deferred Blake3 hashing until a file matches.

## Verification

`zig build && zig build test --summary all` passed (7/7 steps, 5/5 unit tests), covering `todoMarker` unit tests, `./` normalization, missing `--file` exit 3, and chaining the post-edit revision from `todo --apply --json`.

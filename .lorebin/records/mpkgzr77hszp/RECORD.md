# Fix resume dependency path boundary, SUPERSEDES expansion order and parsing edge cases

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T02:42:42.462Z
- TAGS: bug
- FILES: src/Project.zig, src/retrieval.zig, src/Record.zig, src/source.zig, src/main.zig, tests/cli.sh
- ACTION: {"id":"mpkgzr77hszp","action":"create","statement":"b7d9f55ba9f6acc758cd054f8c6c382a77ab598c16725fe4bf20cb2b0a9b1986","created":{"at":"2026-12-12T02:42:42.462Z"},"data":{}}
- ACTION: {"id":"import-mpkgzr77hszp","action":"close","statement":"b7d9f55ba9f6acc758cd054f8c6c382a77ab598c16725fe4bf20cb2b0a9b1986","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Findings

- `Project.read` passed `id` directly to `records.openDir`, so `resume` followed `DEPENDS-ON` values containing `../` or absolute paths outside `.lorebin/records/` and could treat an outside `RECORD.md` as a resolved dependency, disagreeing with `ready` and `doctor`.
- In `retrieval.retrieve`, the one-hop link expansion loop checked `source.priority != .none or target.priority != .none` for `SUPERSEDES` edges while mutating `.none` to `.linked` in place. When a newest decision `C` matched directly and its ID sorted before `B` (`C -> B -> A`), setting `B` to `.linked` caused the later `B -> A` step to pull in `A` as a two-hop result and sort `A` ahead of `B`.
- `Record.parse` kept empty `- VERIFIED:` values as `""` instead of `null`, causing `resume` to print a blank line instead of `Not recorded`.
- `Record.edited(.append)` only normalized `\r\n` when appending into CRLF records, so CRLF stdin written into an LF record introduced mixed line endings and caused subsequent appends to treat the record as CRLF.
- `todoMarker` trimmed `:` from both ends of TODO titles, stripping trailing colons (e.g. `// TODO: support IPv6 ::`).
- `src/main.zig` omitted `_ = Catalog;` from its root `test` block, relying on transitive discovery through `index.zig`.

## Resolution (2026-12-12)

- Guarded `Project.read` with `if (!isId(id)) return error.MissingRecord;`.
- Checked `source.priority != .none and source.priority != .linked` for `SUPERSEDES` edges in `retrieval.retrieve` so one-hop expansion is invariant under ID sort order.
- Ignored empty `VERIFIED` values in `Record.parse` and normalized CRLF input unconditionally before re-applying CRLF for CRLF records in `Record.edited(.append)`.
- Trimmed leading `:` separately from trailing whitespace in `todoMarker`.
- Added `_ = Catalog;` to the root `test` block in `src/main.zig`.

## Verification (2026-12-12)

- Confirmed the baseline binary (`87ec64d`) fails the new `resume` traversal regression test in `tests/cli.sh`.
- `zig build && zig build test --summary all` passes all 7/7 steps and 7/7 unit tests, including unit tests for empty `VERIFIED`, CRLF-into-LF append, and trailing colons in `todoMarker`, plus CLI tests for `resume` dependency traversal and ID-order-independent `SUPERSEDES` one-hop expansion.

# Return the starting line of each passage in search JSON

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-14T00:15:49.233Z
- TAGS: retrieval, editors
- FILES: src/Record.zig, src/index.zig, src/retrieval.zig, tests/cli.sh, README.md, website/docs/index.html, DESIGN.md
- VERIFIED: 2026-12-14
- SOURCE: wd7009ta144k, bjgdvm6qg98w
- ACTION: {"id":"bcnkcfdnqtwd","action":"create","statement":"2446df40fbcb826eceaf2ba3cf43acdbc356a33937c01157a5a09c06604ed43c","created":{"at":"2026-12-14T00:15:49.233Z"},"data":{}}
- ACTION: {"id":"import-bcnkcfdnqtwd","action":"close","statement":"2446df40fbcb826eceaf2ba3cf43acdbc356a33937c01157a5a09c06604ed43c","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Let editors jump directly to a passage by including its one-based starting line in `lorebin search --json`.

## Findings

The local `lorebin.nvim` plugin already consumes ranked passages. Its `lua/lorebin/results.lua` rereads each Markdown file and searches for the passage text. If it cannot locate the passage, it opens the first line. The editor navigation question in `DESIGN.md` still describes the older plugin.

## Acceptance criteria

- Each entry in `.result.matches[].passages[]` includes the starting line of its text in the corresponding `RECORD.md`. A title-only result points to the title.
- Tests distinguish repeated paragraphs and cover fenced code, CRLF line endings and passages selected under a tight byte limit.
- Line numbers refer to the revision that supplied the passage. After an external edit moves a paragraph, `--cached` retains the old line until the index refreshes. Document this behavior for editor clients.
- Preserve the existing heading and text fields, ranking, byte budget and plain text output.

## Resolution

`search --json` returns the one-based `line` of each passage. Lorebin counts newlines between selected passages in the Markdown for `record.revision`. It can distinguish identical paragraphs without reopening files or changing the index schema. A title-only result uses the title's own line, including when a record starts with blank lines.

## Verification

On macOS with Zig 0.17.1, the Debug and ReleaseSafe suites passed all eight steps, including 13 unit tests, the CLI suite and the embedded skill checks. The new CLI checks cover duplicate paragraphs, CRLF, fences, title-only records, cached edits and tight byte limits across projects. The smoke test and formatting checks passed.

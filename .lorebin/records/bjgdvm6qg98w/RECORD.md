# Fix retrieval SUPERSEDES chains, passage splitting and doctor cycles

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T00:17:48.354Z
- TAGS: bug
- FILES: src/retrieval.zig, src/Catalog.zig, tests/cli.sh
- ACTION: {"id":"bjgdvm6qg98w","action":"create","statement":"aac0f008b374ee616bdce646dd896a73beba5af87294a90ff5ca8bc11acb2d5c","created":{"at":"2026-12-12T00:17:48.354Z"},"data":{}}
- ACTION: {"id":"import-bjgdvm6qg98w","action":"close","statement":"aac0f008b374ee616bdce646dd896a73beba5af87294a90ff5ca8bc11acb2d5c","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Findings

- `retrieval.retrieve` unconditionally ran `index.search(project, catalog, query orelse file.?)` and discarded `hits` whenever `query == null`, causing unnecessary SQLite write locks and breaking `context --file` on read-only `.lorebin/` directories.
- `SUPERSEDES` propagation ran once in ID order while mutating `priority` in place: a multi-hop chain `C -> B -> A` dropped `C` whenever `C` sorted before `B`, leaked 1-hop expansion into 2 hops, could degrade rank via `superseded` comparison, and filtered replacement bodies against the old query terms.
- Paragraph splitting broke on mixed LF/CRLF sections and split fenced code blocks containing blank lines.
- `Catalog.problems` ignored `SUPERSEDES` cycles and `Catalog.unresolved` did not deduplicate repeated `DEPENDS-ON` targets.

## Resolution

- Moved `index.search` inside `if (query)` and deduplicated query terms once per call.
- Propagated `SUPERSEDES` chains to a fixed point independent of ID order, kept 1-hop expansion bounded to direct matches, skipped self-links, and preserved bodies of records included via `SUPERSEDES`.
- Replaced `splitSequence` paragraph splitting with fence-aware blank-line splitting.
- Extended `Catalog.problems` to detect `SUPERSEDES` cycles and deduplicated `Catalog.unresolved`.

## Verification

`zig build && zig build test --summary all` passed (7/7 steps), covering read-only `context --file`, ID-order-independent 3-record `SUPERSEDES` chain with body preservation, and `doctor` `supersedes cycle` detection.

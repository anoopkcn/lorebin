# 0.8 - Find relevant passages from identifiers near a source line

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:03:11.688Z
- UPDATED: 2026-12-15T22:43:38.139Z
- SLUG: why-identifiers
- TAGS: roadmap, v0.8
- FILES: src/ContextQuery.zig, src/retrieval.zig, src/index.zig
- SOURCE: tn8s7yza9avh, wd7009ta144k, 8z90c28yemj8
- FILES: src/identifiers.zig
- FILES: src/source.zig
- FILES: src/main.zig
- FILES: build.zig
- FILES: CONTRIBUTING.md
- VERIFIED: 2026-12-15
- ACTION: {"id":"1akenpw9qhmw","action":"create","statement":"731e16b4b60fe6a42fefc8c57957ab4c555a59836086b961ef5a40bf0e99cc79","created":{"at":"2026-12-15T22:03:11.688Z"},"data":{}}
- ACTION: {"id":"import-1akenpw9qhmw","action":"close","statement":"731e16b4b60fe6a42fefc8c57957ab4c555a59836086b961ef5a40bf0e99cc79","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Turn a source location into a small set of search terms. Rank evidence about the code above records that happen to name the same file.

## Acceptance criteria

- Read a bounded portion of a project file. Reuse existing identifier splitting for snake case, camel case and acronyms. Keep exact identifiers available for ranking.
- Return the matching terms and passage locations. Respect the byte budget, current replacements and stable ordering. Compare existing search results and timings before and after the change.

## Findings

Ordinary search requires all parts of an identifier to match one record. When the words are supplied separately, any word can bring a record into the result. A file association can also bring in a record on its own. The tag filtering note lacks one part of the name, while splitting the invoice example matches unrelated records on a single word.

Requiring two matches in a paragraph still admitted words from unrelated identifiers. Checking whole words removed three unsupported matches across the two positive cases. In the live checkout, two tasks that quoted the tag cutoff while discussing future work initially ranked above the note. Giving notes, decisions and the main investigation sections of tasks priority over incidental mentions moved the explanation to first place.

## Resolution

Use `identifiers.search(project, path, line, max_bytes)` for local text evidence. It reads through the requested line with a 16 KiB line buffer and an 8 MiB scan limit. It extracts up to six compound ASCII identifiers of at most 96 bytes from that line. It keeps the original name and uses the existing splitter for snake case, camel case and acronyms. Names with more than six parts use only their exact spelling.

The full-text index finds candidates by name or by pairs of parts. Rank one whole passage per record using the identifier, its spelling variants or at least two distinct words from it. Return the matching terms, the passage and its line number. The byte budget includes headings. When a match reaches a current replacement through an older record, `via` identifies the original record and line. Direct matches take priority.

## Verification

With Zig 0.17.1 on arm64 macOS, Debug and ReleaseSafe each passed 37 unit tests and both shell suites.

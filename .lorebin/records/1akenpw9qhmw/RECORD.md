# 0.8 - Find relevant passages from identifiers near a source line

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:03:11.688Z
- UPDATED: 2026-12-15T22:43:38.139Z
- SLUG: why-identifiers
- TAGS: roadmap, v0.8
- FILES: src/ContextQuery.zig, src/retrieval.zig, src/index.zig
- DEPENDS-ON: acafrvnnp1p6
- SOURCE: tn8s7yza9avh, wd7009ta144k, 8z90c28yemj8
- FILES: src/identifiers.zig
- FILES: src/source.zig
- FILES: src/main.zig
- FILES: build.zig
- FILES: tests/ranking.sh
- FILES: tests/ranking/locations.sh
- FILES: tests/ranking/locations.zig
- FILES: CONTRIBUTING.md
- VERIFIED: 2026-12-15

## Objective

Turn a source location into a small set of search terms. Rank evidence about the code above records that happen to name the same file.

## Acceptance criteria

- Read a bounded portion of a project file. Reuse existing identifier splitting for snake case, camel case and acronyms. Keep exact identifiers available for ranking.
- Find the tag filtering note and the worker limit investigation among the first three results for their respective fixtures. A common word alone must not count as an explanation.
- Return the matching terms and passage locations. Respect the byte budget, current replacements and stable ordering. Compare existing search results and timings before and after the change.

## Findings

Ordinary search requires all parts of an identifier to match one record. When the words are supplied separately, any word can bring a record into the result. A file association can also bring in a record on its own. The tag filtering note lacks one part of the name, while splitting the invoice example matches unrelated records on a single word.

Requiring two matches in a paragraph still admitted words from unrelated identifiers. Checking whole words removed three unsupported matches across the two positive cases. In the live checkout, two tasks that quoted the tag cutoff while discussing future work initially ranked above the note. Giving notes, decisions and the main investigation sections of tasks priority over incidental mentions moved the explanation to first place.

## Resolution

Use `identifiers.search(project, path, line, max_bytes)` for local text evidence. It reads through the requested line with a 16 KiB line buffer and an 8 MiB scan limit. It extracts up to six compound ASCII identifiers of at most 96 bytes from that line. It keeps the original name and uses the existing splitter for snake case, camel case and acronyms. Names with more than six parts use only their exact spelling.

The full-text index finds candidates by name or by pairs of parts. Rank one whole passage per record using the identifier, its spelling variants or at least two distinct words from it. Return the matching terms, the passage and its line number. The byte budget includes headings. When a match reaches a current replacement through an older record, `via` identifies the original record and line. Direct matches take priority.

The test executable adds source line results to `zig build ranking`. Git history and the public command are separate tasks.

## Verification

With Zig 0.17.1 on arm64 macOS, Debug and ReleaseSafe each passed 37 unit tests and both shell suites. Two runs of `zig build ranking` agreed byte for byte. The new path ranked `c8jpvx35wx5f:10` and `xq3ywxafmprm:24` first and returned no unsupported records across the four frozen examples. The two negative cases returned nothing. The original ranking report was unchanged.

Compared with the Debug binary built before the change at `1598a85`, all 102 ordinary search JSON responses agreed. The comparison covered the 22 original queries and the 12 location queries in normal mode, brief mode and with a 250-byte budget.

On the 39-record fixture, each median below covers 31 timed invocations per Debug binary after two warmups. The order alternated between rounds. The timings include process startup and reading the JSON output.

| Ordinary search | Before (ms) | After (ms) |
|---|---|---|
| `max_tag_rows` with the index file | 8.793 | 8.764 |
| `max tag rows` with the index file | 12.869 | 12.807 |
| `max_tasks` with the catalog file | 9.629 | 9.647 |
| `max tasks` with the catalog file | 12.941 | 12.976 |
| `--brief task` | 12.389 | 12.499 |

These measurements cover local search on a small warm project. They do not establish performance on large projects or other platforms.

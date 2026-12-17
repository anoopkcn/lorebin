# Avoid combining parts of unrelated identifiers in passage matches

- TYPE: finding
- CREATED: 2026-12-15T22:42:51.593Z
- UPDATED: 2026-12-15T22:42:51.593Z
- FILES: src/identifiers.zig, src/ContextQuery.zig
- SOURCE: 1akenpw9qhmw

A record can contain two parts of a source identifier without explaining it. One passage described a task and the `--max-bytes` option. Another described the earlier `max_checkers` setting and mentioned tasks. Counting `max` from either name as a separate word made both passages look relevant to the worker limit.

Keep the full identifier and its alternate spellings available. For a match based on prose, require at least two distinct words from the same name in one paragraph. Check word boundaries in the original passage because the tokenizer splits at underscores and hyphens. A file association alone supplies no explanation.

Run `zig build ranking` to compare the source line with the three ordinary search variants. The frozen examples catch misleading word matches. Also check live results because a task that quotes an identifier while planning a benchmark can outrank the investigation that explains it.

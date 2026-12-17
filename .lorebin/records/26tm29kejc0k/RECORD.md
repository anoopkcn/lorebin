# Recover misspelled queries and reduce repeated recall output

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-17T22:13:13.593Z
- UPDATED: 2026-12-17T22:28:04.612Z
- FILES: src/memory.zig, src/index.zig
- FILES: tests/benchmark/measure.cjs
- FILES: src/spelling.zig
- FILES: src/List.zig

## Resolution

Added conservative one-edit correction for text queries and shared repeated output metadata. The unchanged and misspelled packs both reached 52/52 complete results. See 8f7nw2bfyc40 for the first-result tradeoff and dnqbr3hhngt6 for the reader costs.

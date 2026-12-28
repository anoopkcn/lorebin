# Sharing the context index cut a linked task lookup from 201 ms to 21 ms without a saved index

- TYPE: note
- CREATED: 2026-12-28T11:01:22.945Z
- UPDATED: 2026-12-28T11:01:22.945Z
- FILES: src/search/sync.zig, src/search/context.zig, src/search/Index.zig
- REVISITS: jntspazgxw4t
- DATA: {"baseline_ms":201.266,"shared_ms":21.443}
- CONTEXT: os=macos
- CONTEXT: arch=arm64
- COMMAND: zig build prototype -Doptimize=ReleaseSafe && node prototype/compare.cjs --held
- ACTION: {"id":"3czbnbdx8edk","action":"create","statement":"2161ebe30f63629eba74156824b68d9a71b4082ec51bfda7364a37d6d5f9d8fa","created":{"at":"2026-12-28T11:01:22.945Z","actor":"akc"},"data":{"command":"zig build prototype -Doptimize=ReleaseSafe && node prototype/compare.cjs --held"}}

I compared the ReleaseSafe binary at c18fd52 with the version that shares one index read and replacement history per checkout. Each measurement used nine timed CLI runs per binary after warm-up, alternating their order on an Apple M6 with Zig 0.17.1. The checkout contained the 283 records at c18fd52.

For task 8pegt7ydrwwc, the median time for read-only context fell from 201.266 ms to 21.443 ms without an index and from 10.030 ms to 7.258 ms with one. Both binaries returned identical JSON. With 10,000 synthetic facts in 5,000 supersession pairs, one task and 12 file filters, indexed context fell from 94.499 ms to 9.153 ms. Peak resident memory in separate runs fell from 63.8 MiB to 11.6 MiB.

The open and held-out comparisons matched the baseline after excluding timings and build metadata. The index test checks that file filters reuse the same database and replacement history with a saved, pending or missing index.

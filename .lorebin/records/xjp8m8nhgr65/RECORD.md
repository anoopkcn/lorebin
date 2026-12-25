# Reusing rankings made a repeated expanded search 124 times faster on 50012 records

- TYPE: note
- CREATED: 2026-12-25T15:29:58.056Z
- UPDATED: 2026-12-25T15:29:58.056Z
- TAGS: performance
- FILES: src/search/RankingCache.zig, src/search/Index.zig, src/search/sync.zig, benchmark/offline/latency.cjs, benchmark/offline/RESULTS.md
- REVISITS: t8pve57j358b
- DATA: {"records":50012,"repeats":9,"expanded_before_ms":301.33,"expanded_after_ms":2.43,"expanded_first_before_ms":301.51,"expanded_first_after_ms":276.16,"long_before_ms":178.93,"long_after_ms":2.35,"filtered_before_ms":75.97,"filtered_after_ms":6.86,"index_10k_before_ms":171,"index_10k_after_ms":112}
- CONTEXT: tool.zig=0.17.1
- CONTEXT: build=ReleaseSafe
- CONTEXT: platform=macos-arm64
- COMMAND: node benchmark/offline/latency.cjs --baseline PATH_TO_B107932 --lorebin zig-out/bin/lorebin
- ACTION: {"id":"xjp8m8nhgr65","action":"create","statement":"8c870d6487285e02d011cb1e291badcfc7b9c7cd6740fc77540104584462f18f","created":{"at":"2026-12-25T15:29:58.056Z","actor":"akc"},"data":{"command":"node benchmark/offline/latency.cjs --baseline PATH_TO_B107932 --lorebin zig-out/bin/lorebin"}}

Compared with b107932 on an Apple M6. The latency benchmark alternated builds on 50000 generated facts and 12 notes, including CLI startup and JSON output. Only a repeated long question with --expand exceeded 100x. Without saved rankings the short search was unchanged. Records with Git evidence still require fresh checks. Reading the next batch during insertion cut indexing time on the 10000-record Cost benchmark, whose median recall went from 11.4 to 9.3 ms over six runs. Small projects saw little change.

## Evidence

All 1216 CLI comparisons matched byte for byte. The offline benchmark kept the same grades and record IDs across 1994 default cases, 110 expanded searches and 216 focused traces.

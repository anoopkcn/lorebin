# Recall and similar speedups, and why recall sometimes waits on git log

- TYPE: note
- CREATED: 2026-12-22T16:07:53.707Z
- UPDATED: 2026-12-22T16:07:53.707Z
- TAGS: performance
- FILES: src/ContextQuery.zig, src/verification.zig, src/evidence.zig, src/Project.zig
- SOURCE: 8z90c28yemj8
- DATA: {"similar_before_ms":7.24,"similar_after_ms":2.17,"recall_20k_before_ms":191.5,"recall_20k_after_ms":127.8,"stale_before_ms":59.8,"stale_after_ms":36.1}
- CONTEXT: tool.zig=0.17.1
- ACTION: {"id":"t8pve57j358b","action":"create","statement":"ed813e91b3090b17181966453c9e1b4fcd8268263fbc980a9f231c2f94a877f4","created":{"at":"2026-12-22T16:07:53.707Z","actor":"akc"},"data":{}}

Medians against 0befebe, ReleaseSafe on arm64 macOS. In this repository about half of title queries returned records that need a git log to check verification dates, and that log cost 20 to 35 ms, far more than the search. Reading now stops once every file has a commit past its cutoff. A file with no later commit still forces a full read. Scoring skips words whose first letter matches no query stem and reuses stems, since porter only changes suffixes. A larger SQLite page cache, mmap and disabling memory statistics were tried and rejected: gains were small or mixed and the first two nearly doubled memory. Building without C sanitizer checks gained 5 to 12 percent on large projects and was left out to keep the hardening. A Debug build is about five times slower than ReleaseSafe. All 1568 compared recall outputs and 47 git-related outputs matched.

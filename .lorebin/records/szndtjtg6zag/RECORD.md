# Keep local evidence visible in connected text recall

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-18T16:43:12.384Z
- UPDATED: 2026-12-22T01:05:00.084Z
- FILES: src/memory.zig, tests/memory.sh
- PRODUCES: hpq25d91fz8m
- ACTION: {"id":"create","action":"create","revision":"6a77a22a4af09a65d8d6fbf98fd30f8dce6e134ccc09594535544023dde4a4d7","created":{"at":"2026-12-18T16:43:12.384Z"},"data":{}}
- ACTION: {"id":"11zs3110wj3y","action":"edit","revision":"a74839105fafd25ed1236644ea72a4fda8658e780a4027bf2d7dd3fa67817522","created":{"at":"2026-12-22T00:46:02.804Z","actor":"akc"},"data":{}}
- ACTION: {"id":"va9pmkgr2dfs","action":"edit","revision":"5738c6c86f0ffe058ffbb32792cb0992aff9d687f14f50fed7a000ba56343e43","created":{"at":"2026-12-22T01:05:00.084Z","actor":"akc"},"data":{}}

## Resolution

Implemented opt-in connected text recall. The best local match gets first use of the shared budget. Outside leads carry project and revision IDs. Coverage reports skipped projects, deferred candidates and limits. Local recall and resolution stay local. Tests cover duplicate results, independent measurements, byte limits and ambiguous or unavailable checkouts. All 14 build steps and 45 Node tests passed. See hpq25d91fz8m for the six offline replays and lookup timings.

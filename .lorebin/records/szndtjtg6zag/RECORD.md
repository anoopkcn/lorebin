# Keep local evidence visible in connected text recall

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-18T16:43:12.384Z
- UPDATED: 2026-12-22T01:05:00.084Z
- FILES: src/memory.zig, tests/memory.sh
- PRODUCES: hpq25d91fz8m
- ACTION: {"id":"szndtjtg6zag","action":"create","statement":"6a77a22a4af09a65d8d6fbf98fd30f8dce6e134ccc09594535544023dde4a4d7","created":{"at":"2026-12-18T16:43:12.384Z"},"data":{}}
- ACTION: {"id":"11zs3110wj3y","action":"edit","statement":"d5b8a20baf2c15018f0908583b4676c1040905d721dc272361b53a43abb9a5b5","created":{"at":"2026-12-22T00:46:02.804Z","actor":"akc"},"data":{}}
- ACTION: {"id":"va9pmkgr2dfs","action":"edit","statement":"d40661f850322ab4083c63f1a3efdfda65d7c35e7f235e076a4f8adfbd780e7e","created":{"at":"2026-12-22T01:05:00.084Z","actor":"akc"},"data":{}}
- ACTION: {"id":"import-szndtjtg6zag","action":"close","statement":"d40661f850322ab4083c63f1a3efdfda65d7c35e7f235e076a4f8adfbd780e7e","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Resolution

Implemented opt-in connected text recall. The best local match gets first use of the shared budget. Outside leads carry project and revision IDs. Coverage reports skipped projects, deferred candidates and limits. Local recall and resolution stay local. Tests cover duplicate results, independent measurements, byte limits and ambiguous or unavailable checkouts. All 14 build steps and 45 Node tests passed. See hpq25d91fz8m for the six offline replays and lookup timings.

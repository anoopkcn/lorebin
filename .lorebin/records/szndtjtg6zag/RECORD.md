# Keep local evidence visible in connected text recall

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-18T16:43:12.384Z
- UPDATED: 2026-12-18T16:54:45.252Z
- FILES: src/memory.zig, tests/memory.sh
- BASED-ON: z429p0tbw5yn

## Resolution

Implemented opt-in connected text recall. The best local match gets first use of the shared budget. Outside leads carry project and revision IDs. Coverage reports skipped projects, deferred candidates and limits. Local recall and resolution stay local. Tests cover duplicate results, independent measurements, byte limits and ambiguous or unavailable checkouts. All 14 build steps and 45 Node tests passed. See hpq25d91fz8m for the six offline replays and lookup timings.

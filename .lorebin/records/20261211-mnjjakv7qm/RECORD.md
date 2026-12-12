# lorebin id's sortable to most recent?

- TYPE: task
- STATUS: CLOSED


 multiple items in a single day should be sortable

## Resolution (2026-12-12)

New IDs keep the form `YYYYMMDD-` plus ten characters, but the first four characters now give the UTC time of day in 2^20 steps of about 82 ms (`formatId` in `src/Project.zig`). The last six characters are random, giving 30 random bits instead of 50. The alphabet is in ASCII order, so IDs created on one day sort by creation time, as does `ls`, which sorts by ID. IDs created within the same 82 ms step sort randomly among themselves.

Existing IDs stay valid and keep their place by date. Within the day they were created, they do not sort by time among the new ones. `convert-tatr.zig` still makes fully random suffixes, because tatr records carry no time of day.

The trade-off is that records created at a similar time of day share leading characters, so a short abbreviation such as `k7` matches more records than before. The local `DESIGN.md`, which Git ignores, now describes the new format and this trade-off.

## Verification (2026-12-12)

A unit test checks that midnight formats as `20261211-0000000000`, that the last millisecond of the day formats as `20261211-zzzzzzzzzz` and that the next day rolls over. It also checks that across the day, an ID with the highest random characters always sorts before an ID 83 ms later with the lowest. Five tasks created 100 ms apart listed in creation order, and the time characters of the first (`10pf`) decoded to 00:45:59 UTC, matching `date -u`. `zig build test` passes all 7 steps and 6 unit tests.

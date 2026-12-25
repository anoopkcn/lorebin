# lorebin id's sortable to most recent?

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-11T23:53:26.112Z
- ACTION: {"id":"8hpyejj22aek","action":"create","statement":"b788f5b4651970a6ef8ebdca83f1cbdbd47d7105ea3775cc2993db8f50155211","created":{"at":"2026-12-11T23:53:26.112Z"},"data":{}}
- ACTION: {"id":"import-8hpyejj22aek","action":"close","statement":"b788f5b4651970a6ef8ebdca83f1cbdbd47d7105ea3775cc2993db8f50155211","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

 multiple items in a single day should be sortable

## Resolution (2026-12-12)

At the time of this change, new IDs kept the form `YYYYMMDD-` plus ten characters, but the first four characters gave the UTC time of day in 2^20 steps of about 82 ms (`formatId` in `src/Project.zig`). The last six characters are random, giving 30 random bits instead of 50. The alphabet is in ASCII order, so IDs created on one day sort by creation time, as does `ls`, which sorts by ID. IDs created within the same 82 ms step sort randomly among themselves.

Existing IDs stay valid and keep their place by date. Within the day they were created, they do not sort by time among the new ones.

The trade-off is that records created at a similar time of day share leading characters, so a short abbreviation such as `k7` matches more records than before. The local `DESIGN.md`, which Git ignores, now describes the new format and this trade-off.

## Verification (2026-12-12)

The original unit test checked the first and last time intervals of the day and the transition to the following day. It also checks that across the day, an ID with the highest random characters always sorts before an ID 83 ms later with the lowest. Five tasks created 100 ms apart listed in creation order, and the time characters of the first (`10pf`) decoded to 00:45:59 UTC, matching `date -u`. `zig build test` passes all 7 steps and 6 unit tests.

## Resolution (2026-12-15)

Lorebin now sorts records by the UTC time in `CREATED` and uses the full ID to break ties. Records created together used to share the same first four time characters. Random IDs make those prefixes useful for quick lookups. Record IDs contain 12 random characters. Suggestions use `s-` followed by 12 random characters, and projects use `p-` followed by 16. Saved links keep full IDs.

The migration used directory creation times for 86 records. One directory had a creation time several minutes later than its ID indicated. That record uses the start of the time interval encoded in the old ID. The connected zenv project had an import table with the original creation times to the second. Its 21 timestamps matched the intervals in the old IDs.

## Verification (2026-12-15)

The Debug and ReleaseSafe suites passed all 24 unit tests and both shell suites on macOS. The smoke test passed.

The migration preserved 87 Lorebin records, 94 links, 15 attachments and four suggestions with their review histories. All full IDs and four-character prefixes resolved to the expected records in this checkout. `lorebin doctor` passed in Lorebin, zenv and hay. Connected search found the expected zenv record, and both its project slug and its full project ID resolved to the same record.

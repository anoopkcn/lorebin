# Show what a link says when add or edit saves it

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-26T10:25:34.774Z
- UPDATED: 2026-12-26T10:29:03.980Z
- FILES: src/interfaces/cli/records.zig
- BASED-ON: yam8t752n7v5
- ACTION: {"id":"b12p99sj74sy","action":"create","statement":"167ccd78842331cf8d04b9e327b038ca57d7b44e7df0b03c91f9e4e4ede0bfd7","created":{"at":"2026-12-26T10:25:34.774Z","actor":"akc"},"data":{}}
- ACTION: {"id":"rayz1pfv9qhc","action":"edit","statement":"b447bda76e83011ac2f03a356a805e25f59c84ee6a36d1eb7736a7cb8591f9f6","created":{"at":"2026-12-26T10:29:03.980Z","actor":"akc"},"data":{}}
- ACTION: {"id":"v1wc4sbe95eg","action":"close","statement":"b447bda76e83011ac2f03a356a805e25f59c84ee6a36d1eb7736a7cb8591f9f6","created":{"at":"2026-12-26T10:29:03.980Z","actor":"akc"},"data":{"claim":"c-5988yhcrf1jj","result":"completed"}}

`add --link` prints only the new ID, and the `edit` preview shows two IDs and a verb. A wrong target or direction is easy to miss. On 2026-12-26 an agent saved "task produces note" for a note that had prompted the task.

Print each link as a sentence with both types and titles. Keep standard output unchanged so scripts can still read the ID. Add no new commands or verbs.


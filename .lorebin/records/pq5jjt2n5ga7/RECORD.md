# Context returned the exact evidence on 9 of 18 held-out questions, up from 6 with brief recall

- TYPE: note
- CREATED: 2026-12-28T09:25:38.699Z
- UPDATED: 2026-12-28T09:25:38.699Z
- FILES: skills/lorebin/guide.md, src/interfaces/cli/context.zig, prototype/README.md, prototype/results.json, prototype/compare.cjs
- REVISITS: jntspazgxw4t
- DATA: {"questions":18,"brief":6,"context":9}
- COMMAND: zig build prototype -Doptimize=ReleaseSafe && node prototype/compare.cjs --held
- ACTION: {"id":"pq5jjt2n5ga7","action":"create","statement":"dd2baa36c7b32b7d3c3ea69ef68ca21838a4713b2f6d57a218d09f15699f9975","created":{"at":"2026-12-28T09:25:38.699Z","actor":"akc"},"data":{"command":"zig build prototype -Doptimize=ReleaseSafe && node prototype/compare.cjs --held"}}

The guide now starts with `context QUESTION`. On all 18 held-out project questions the ordered record IDs matched `recall --brief`. The additional passages provided the missing sentence for project-08, project-20 and project-22. Median terminal output grew from 2,892 to 3,722 bytes. Both commands covered 34 of 44 held-out questions about links.

Use `context TASK --json` to resume work. A check receipt includes `.task_at_save.context`. The integrated reader still handled all 12 scripted handoffs in one call. The retired handoff reader handled 6 in one read or all 12 in four reads. These comparisons measure CLI responses with scripted readers. Live agent decisions remain unmeasured.

Set `LOREBIN_BASELINE` to a previous binary with `show ID --handoff` to include the historical readers. On the Apple M6 the comparison took 16.80 seconds before sharing CSV setup and batching Node workers. It took 3.93, 3.93 and 4.07 seconds afterward with the same cases and an extra brief recall comparison. See prototype/results.json for the binary hashes and scores.

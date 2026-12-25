# Dropped proposal for a dedicated experiment format

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:04:22.141Z
- UPDATED: 2026-12-16T02:09:40.484Z
- SLUG: experiment-format
- FILES: DESIGN.md, src/Record.zig
- REQUIRES: 5q9xdm994nrp
- SOURCE: c8jpvx35wx5f, 8z90c28yemj8
- SOURCE: 21sxdh72g88y
- TAGS: dropped
- ACTION: {"id":"8twas93qbzs4","action":"create","statement":"95d33ce98f83151eb85a2cb38ab620889e780cba740114819a0021d5c22521d0","created":{"at":"2026-12-15T22:04:22.141Z"},"data":{}}
- ACTION: {"id":"import-8twas93qbzs4","action":"close","statement":"95d33ce98f83151eb85a2cb38ab620889e780cba740114819a0021d5c22521d0","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Give experiments a portable representation that connects a question, a series of runs and the conclusion. Reuse the verification fields for code and environment details.

## Acceptance criteria

- Represent a run identifier, workload, inputs, metric, units, observed values and outcome. Keep repeated samples distinct from reported summaries and mark failed runs with a reason.
- Try a section in an existing record and a separate experiment record against the same examples. Document the trade-offs for search, editing and older readers before choosing a format.
- Show how relative attachments and links to the original investigation survive copying the project and rebuilding its index. The Markdown must remain understandable without Lorebin.

## Resolution

Dropped from scope. Use existing tasks and notes to describe the workload, baseline, result and limits.

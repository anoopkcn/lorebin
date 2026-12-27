# Find which connected projects a change affects

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-27T14:52:55.606Z
- UPDATED: 2026-12-27T15:05:22.404Z
- SOURCE: teryt9f06jw6
- SENDER: lorebin
- SUGGESTION: s-9gdenvxmrds6
- TAGS: connections
- ACTION: {"id":"zx0g1trsa9hn","action":"create","statement":"f93f2b85cd912956b5008618cd7a1a5d032f307c39ae40d8d5382021587bb98f","created":{"at":"2026-12-27T14:52:55.606Z","actor":"akc"},"source":{"project_id":"p-v7kbfb0561rgjj0a","name":"lorebin","record_id":"teryt9f06jw6"},"data":{"suggestion":"s-9gdenvxmrds6"}}
- ACTION: {"id":"xw760z3ecb0b","action":"edit","statement":"feaed33b280d52f00c9ea4d63ed4b52a339538c1833d3fdbad0e993f82f3ef21","created":{"at":"2026-12-27T14:54:59.334Z","actor":"akc"},"data":{}}
- ACTION: {"id":"chcpswvvb6h3","action":"close","statement":"feaed33b280d52f00c9ea4d63ed4b52a339538c1833d3fdbad0e993f82f3ef21","created":{"at":"2026-12-27T14:54:59.334Z","actor":"akc"},"data":{"claim":"c-3x09w1mvxtc6","result":"completed"}}
- ACTION: {"id":"0b9g62vz73bg","action":"edit","statement":"00f1dc099dd48d2ecb1dfcf6097e483885cf11cda11e65ffebcc3e799c19a20b","created":{"at":"2026-12-27T15:05:22.404Z","actor":"akc"},"data":{}}

Descriptions in .lorebin/connections now tell an agent what a connected project uses, but only where someone has written one. On 2026-12-26 one agent sent nothing until the user asked.

Let `review --diff` and `review --commit` also search the records of connected projects for the names that changed, and list the projects that mention them. The agent can then send a suggestion that cites the match.

The notify benchmark case does not measure this, because it tells the agent which project breaks. A test needs a case where the agent has to find that out.

Measure false matches first. Common names could make the list too noisy to help.

## Resolution

Do not build this. Searching connected projects for changed names finds almost nothing true, and a one-line description of each connection works much better.

I replayed up to 150 recent commits of each project against copies of the records of the projects it is connected to.

| Search | Flagged | Correct |
| --- | ---: | ---: |
| 'review --commit' as it is, records of the four connected projects | 935 matches | not judged, mostly shared common words |
| Exact names a commit removed from this project, same records | 20 matches | 0 |
| Exact names a commit removed, source of the four connected projects | 10 commits | 2 |

Records say little about what a project uses from another. The breaks that reached lorebin.nvim and temporal-memory-protocol were commands such as 'link' and 'report' and the JSON field 'attempt', which appear in their source. The source search found the removal of 'already_linked' and '--discard'. It missed 'report', 'attempt', the JSON version and the 'link' call in temporal-memory-protocol.

The new benchmark case 'affected' connects two projects and does not say which one a renamed column breaks. With descriptions, 20 of 20 trials sent one suggestion to the right project. Without them, 0 of 20 sent any. Each count is 10 trials with claude-opus-5-6 and 10 with claude-sonnet-5-5 at medium effort. Only 5 of the 20 passed the whole case, because the others did not read the sent suggestion back.

Limits: one group of real projects, and I judged the matches alone. The case has two projects with clear descriptions. None of this project's own connections had a description when I checked on 2026-12-27.

The prototypes and trials are in benchmark/runs/agent-rules-2026-12-27, which Git ignores.

# Use tasks and notes for measurements, with details on request

- TYPE: rule
- CREATED: 2026-12-16T01:23:42.649Z
- UPDATED: 2026-12-16T01:24:38.965Z
- SOURCE: c8jpvx35wx5f
- ACTION: {"id":"21sxdh72g88y","action":"create","statement":"fa6f7412cc6fc9268c179a7e2804e3540e378b791e4ca5a3889542a813ac05e6","created":{"at":"2026-12-16T01:23:42.649Z"},"data":{}}

## Decision

Use tasks and notes for measurements. Keep experiment tracking and comparisons in the tools that run the checks. Agents should start with `search --brief`, read relevant matches with `show ID --brief` and fetch details only when needed.

## Why

People can read and edit the result without learning a new record type or command. Use `Attempts` for failed approaches and `Findings` for the results and their limits.

Short replies save little if an agent has to repeat a search. Measure how much context the whole lookup uses and whether the agent found the evidence and avoided a repeated mistake.

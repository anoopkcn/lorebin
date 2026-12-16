# Use tasks and notes for measurements, with details on request

- TYPE: decision
- CREATED: 2026-12-16T01:23:42.649Z
- UPDATED: 2026-12-16T01:24:38.965Z
- SOURCE: c8jpvx35wx5f

## Decision

Use tasks and notes for measurements. Keep experiment tracking and comparisons in the tools that run the checks. Agents should start with `search --brief`, read relevant matches with `show ID --brief` and fetch details only when needed.

## Why

People can read and edit the result without learning a new record type or command. Use `Attempts` for failed approaches and `Findings` for the results and their limits.

Short replies save little if an agent has to repeat a search. Measure how much context the whole lookup uses and whether the agent found the evidence and avoided a repeated mistake.

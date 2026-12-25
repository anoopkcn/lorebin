# Keep the matching passage when context has a tight byte limit

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-11T23:47:53.714Z
- TAGS: bug, context
- FILES: src/retrieval.zig, tests/cli.sh
- SOURCE: t7pj24e3kmbp
- ACTION: {"id":"pm2dwmw1jamg","action":"create","statement":"861136c9b339cb21bd98d1e85e0fa39fdbc982301928ab0a1ad577a3e141e2b3","created":{"at":"2026-12-11T23:47:53.714Z"},"data":{}}
- ACTION: {"id":"import-pm2dwmw1jamg","action":"close","statement":"861136c9b339cb21bd98d1e85e0fa39fdbc982301928ab0a1ad577a3e141e2b3","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Findings

In an empty project, create a task with two short sections. Only the resolution contains the search term.

```sh
id=$(lorebin new "Find the cause of the failure" --file src/main.zig)
echo "An early observation." | lorebin append "$id" --section Findings --stdin
echo "The cache was stale." | lorebin append "$id" --section Resolution --stdin
lorebin context stale --file src/main.zig --max-bytes 32
```

The result says it matched `stale` but prints only the earlier observation. The resolution and its heading fit in 32 bytes. Raising the budget to 80 returns both passages. In `retrieve`, the budget is spent in document order within each record.

## Resolution (2026-12-12)

`retrieve` in `src/retrieval.zig` now fills each record's budget in two passes. The first pass takes passages whose text or heading mentions a query term, and the second takes the rest. The kept passages are still printed in reading order. Without query terms, or when every passage fits, the result is the same as before. The match test is `Passage.mentions`, which the passage filter also uses.

## Verification (2026-12-12)

`tests/cli.sh` builds the two-section task from the findings in its own project. At `--max-bytes 32`, `context stale` returns only "The cache was stale." and reports one omitted passage. At 80 bytes it returns both passages in reading order with no omission. With the retrieval change stashed, `sh tests/cli.sh zig-out/bin/lorebin` fails on the 32-byte check. With the change, `zig build test` passes all 7 steps.

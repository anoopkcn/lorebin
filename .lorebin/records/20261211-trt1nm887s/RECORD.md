# Keep the matching passage when context has a tight byte limit

- TYPE: task
- STATUS: OPEN
- TAGS: bug, context
- FILES: src/retrieval.zig, tests/cli.sh
- SOURCE: 20261211-hfefd6zw2x

## Findings

In an empty project, create a task with two short sections. Only the resolution contains the search term.

```sh
id=$(lorebin new "Find the cause of the failure" --file src/main.zig)
echo "An early observation." | lorebin append "$id" --section Findings --stdin
echo "The cache was stale." | lorebin append "$id" --section Resolution --stdin
lorebin context stale --file src/main.zig --max-bytes 32
```

The result says it matched `stale` but prints only the earlier observation. The resolution and its heading fit in 32 bytes. Raising the budget to 80 returns both passages. In `retrieve`, the budget is spent in document order within each record.

## Next step

Add the 32-byte case to the CLI tests. Give the matching passage priority when both passages cannot fit. Check that the result still reports one omission and that a larger budget preserves the original reading order.

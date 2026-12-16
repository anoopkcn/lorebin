# Test diff reviews for unrelated matches on common identifier words

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-16T04:55:49.713Z
- UPDATED: 2026-12-16T04:56:12.772Z
- FILES: src/diff.zig
- FILES: src/identifiers.zig
- FILES: tests/agents/prepare.sh
- SOURCE: mknpat8q699z

## Findings

Two of three automatic reviews for the reverse flag returned unrelated records. Both matched the test variable `open_tasks` to separate occurrences of the words "open" and "task". Neither record explains ordering. The third patch used different names and had no matches. All three source line lookups were empty, as expected.

I reproduced this with the [agent evaluation](../../../tests/agents/README.md) binaries and a fresh copy of the historical records. After preparing `baseline` and `candidate`, run these commands from the repository root.

```sh
runs=$(mktemp -d)
sh tests/agents/prepare.sh automatic "$runs/probe" "$baseline" "$candidate"
printf '\nopen_tasks=expected\n' >>"$runs/probe/repo/tests/cli.sh"
sh "$runs/probe/lookup.sh" review
```

The two matches are a header parser fix (`001xm4gpdagw`, line 19) and a project workflow (`00hfefd6zw2x`, line 11). The lookup uses the migrated IDs in the temporary checkout.

## Next step

Add the single-line change as a negative diff test. Compare how often common word pairs occur in the corpus before changing the ranking. Check that the output fix still finds `writerStreaming` and that the existing positive cases for pairs of words still pass.

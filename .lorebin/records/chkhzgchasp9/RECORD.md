# 0.13 - Measure missed and unrelated matches in line and diff reviews

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-16T04:55:49.713Z
- UPDATED: 2026-12-16T21:53:38.885Z
- FILES: src/diff.zig
- FILES: src/identifiers.zig
- FILES: tests/agents/prepare.sh
- SOURCE: mknpat8q699z
- SLUG: why-baseline
- TAGS: roadmap
- TAGS: v0.13
- FILES: tests/changes.sh
- FILES: tests/ranking.sh
- FILES: tests/ranking/locations/cases.tsv
- SOURCE: acafrvnnp1p6
- SOURCE: vydpkteke9by
- FILES: tests/ranking/reviews.sh
- FILES: tests/ranking/reviews/records.tsv
- FILES: tests/ranking/reviews/cases.tsv
- FILES: CONTRIBUTING.md
- VERIFIED: 2026-12-16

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

## Objective

Establish how often `lorebin why` finds the records that explain a line or a change and how often it returns unrelated records. Keep the ranking code unchanged while measuring the baseline.

## Acceptance criteria

- Reproduce both unrelated matches for `open_tasks` in an isolated checkout. Add a second common word pair that should return nothing and a change with both useful and misleading matches.
- Include `writerStreaming`, a valid match on separate words and the existing [line cases](/tests/ranking/locations/cases.tsv). Mark the relevant record IDs and supporting passages for each case before scoring it.
- Run the same cases twice against independent copies with fixed result and byte limits. Report the counts of relevant, unrelated and missed records for line lookups, staged changes and unstaged changes. Report precision as the share of returned records that are relevant and recall as the share of relevant records found. Count correct empty results separately.
- Save the baseline revision, commands and scores here. Confirm that `zig build ranking` still reports the existing search scores and that `zig build test` passes.

## Resolution

The [review benchmark](/tests/ranking/reviews.sh) runs nine cases in each mode in two isolated repositories. The original 11-record checkout returned two records for `open_tasks` and one for `writerStreaming`. In the review fixture, four records matched `open_tasks` before the result limit, two matched the useful `tag rows` pair and one mentioned `writerStreaming`. Frequency alone cannot tell whether the passage explains the identifier.

At `e3cfe43` each mode returned 6 relevant and 10 unrelated records and missed 2 supporting records. Precision was 37.5% and recall was 75%. Two of four negative cases were empty. The two misses are the additional measurements behind `max_tasks`. The passages explain the limit through thread counts without naming the variable. The direct explanation ranked first.

## Verification

I reproduced both original IDs with the archived `v0.7.5` search tool and the current binary. I ran `zig build ranking` before and after adding the cases. Both runs placed 18 of 20 search targets in the first three results with mean reciprocal rank 0.925 and two correct empty results. Both review copies returned the same ordered IDs and passage lines with a limit of three records and 8,000 bytes. All 12 steps of `zig build test --summary all` passed on macOS.

## Verification conditions (2026-12-16T21:53:16.681Z)

- Observed platform: aarch64-macos
- Observed commit: e3cfe43c78cd0ca0b68293d38cccc25ca9d6195d
- Observed local edits: yes

# 0.12 - Verify the release candidate and document remaining risks

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-15T22:04:53.637Z
- UPDATED: 2026-12-16T02:15:13.193Z
- SLUG: release-0-12
- TAGS: roadmap
- FILES: CONTRIBUTING.md, build.zig.zon, tests/release.sh, .github/workflows/release.yml
- DEPENDS-ON: mknpat8q699z, 85b2nmzg9p3g, vd0vrkypds8b
- SOURCE: rrbdk9rxgwj7, 9m4kyt0tt19j, axxqhx2dp070
- SOURCE: 21sxdh72g88y
- TAGS: v0.12
- SOURCE: d56ry9n1tp2d

## Objective

Check whether `v0.12` is ready to ship. Review the results of CLI consistency, compatibility, onboarding and agent evaluation tests alongside the release checks. Leave 1.0 unscheduled until maintainers have reviewed the test results and are confident Lorebin is ready for a stable release.

## Acceptance criteria

- Review the outcomes for `v0.8`, `v0.9`, `v0.10`, `v0.11` and `v0.12` with `lorebin list --all --tag TAG`. Link the completed evidence, outstanding problems and any scope decisions.
- Run `zig build test`, `zig build ranking` and `zig build release` on the candidate. Verify version consistency, archive contents, checksums, installation and the smoke tests on the supported platforms. Distinguish cross-compilation from execution.
- Test an upgrade from `v0.7.5` on disposable data. Prepare release notes, recovery instructions and a recommendation that lists remaining blockers or untested cases. Keep publishing separate from this readiness check.

## Next step

Collect the results from the compatibility, onboarding and agent evaluation tasks. Match each release claim to a check that a maintainer can repeat.

## Roadmap to 0.12

After verification in `v0.10`, focus on CLI consistency in `v0.11` before broader testing in `v0.12`. Use `lorebin list --ready --tag roadmap` to find work that can start now or `lorebin list --all --tag v0.11 --reverse` to see the CLI tasks in order.

| Milestone | Task | Outcome |
|---|---|---|
| 0.8 | [`acafrvnnp1p6`](../acafrvnnp1p6/RECORD.md) | Test which investigations a source line should find. |
| 0.8 | [`1akenpw9qhmw`](../1akenpw9qhmw/RECORD.md) | Find passages from the identifiers around a line. |
| 0.8 | [`q7xxtm3sgk18`](../q7xxtm3sgk18/RECORD.md) | Follow a line through Git to the original task. |
| 0.8 | [`xg71yhdmd2t6`](../xg71yhdmd2t6/RECORD.md) | Show the evidence with `lorebin why`. |
| 0.9 | [`d58kg6qc2vzr`](../d58kg6qc2vzr/RECORD.md) | Read staged and unstaged changes separately. |
| 0.9 | [`07q2aea6359z`](../07q2aea6359z/RECORD.md) | Find past failures and decisions for each change. |
| 0.9 | [`mbr15fxfm40f`](../mbr15fxfm40f/RECORD.md) | Review a diff from the terminal or an agent. |
| 0.10 | [`5q9xdm994nrp`](../5q9xdm994nrp/RECORD.md) | Record the conditions of each check. |
| 0.10 | [`8p3yvv7ee5nm`](../8p3yvv7ee5nm/RECORD.md) | Compare those conditions with the current checkout. |
| 0.10 | [`r52xeppwtnv4`](../r52xeppwtnv4/RECORD.md) | Show which findings to revisit after a change. |
| 0.11 | [`vh41wf5wky2j`](../vh41wf5wky2j/RECORD.md) | Show the valid flags and explain errors for each operation. |
| 0.11 | [`eg5tapk01wtb`](../eg5tapk01wtb/RECORD.md) | Apply shared flag rules consistently across commands. |
| 0.11 | [`cfg49f6d71kr`](../cfg49f6d71kr/RECORD.md) | Group suggestion workflows under `suggestion` and combine both queues in `suggestion list`. |
| 0.11 | [`qrb0hy9qacp7`](../qrb0hy9qacp7/RECORD.md) | Check compatibility, documentation and how much context agents use. |
| 0.12 | [`nwz193t4g55g`](../nwz193t4g55g/RECORD.md) | Capture the `v0.7.5` search baseline for fresh agent sessions. |
| 0.12 | [`mknpat8q699z`](../mknpat8q699z/RECORD.md) | Measure how much context agents use and whether they avoid repeated mistakes. |
| 0.12 | [`85b2nmzg9p3g`](../85b2nmzg9p3g/RECORD.md) | Test the upgrade path and document compatibility. |
| 0.12 | [`vd0vrkypds8b`](../vd0vrkypds8b/RECORD.md) | Verify the first session for developers and agents. |
| 0.12 | `8pegt7ydrwwc` | Check the release candidate against the evidence gathered above. |

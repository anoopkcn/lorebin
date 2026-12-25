# 0.12 - Verify the release candidate and document remaining risks

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:04:53.637Z
- UPDATED: 2026-12-16T11:44:06.064Z
- SLUG: release-0-12
- TAGS: roadmap
- FILES: CONTRIBUTING.md, build.zig.zon, tests/release.sh, .github/workflows/release.yml
- REQUIRES: 85b2nmzg9p3g, vd0vrkypds8b
- SOURCE: rrbdk9rxgwj7, 9m4kyt0tt19j, axxqhx2dp070
- SOURCE: 21sxdh72g88y
- TAGS: v0.12
- SOURCE: d56ry9n1tp2d
- FILES: build.zig
- FILES: tests/upgrade.sh
- FILES: tests/smoke.sh
- FILES: UPGRADING.md
- VERIFIED: 2026-12-16
- ACTION: {"id":"8pegt7ydrwwc","action":"create","statement":"1e635aaebd9ba072e97e845de2c0cab6ca31723b5e8bd4b99f874e60f2d44549","created":{"at":"2026-12-15T22:04:53.637Z"},"data":{}}
- ACTION: {"id":"import-8pegt7ydrwwc","action":"close","statement":"1e635aaebd9ba072e97e845de2c0cab6ca31723b5e8bd4b99f874e60f2d44549","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Check whether `v0.12` is ready to ship. Review the results of CLI consistency, compatibility and onboarding tests alongside the release checks. Leave 1.0 unscheduled until maintainers have reviewed the test results and are confident Lorebin is ready for a stable release.

## Acceptance criteria

- Review the outcomes for `v0.8`, `v0.9`, `v0.10`, `v0.11` and `v0.12` with `lorebin list --all --tag TAG`. Link the completed evidence, outstanding problems and any scope decisions.
- Run `zig build test` and `zig build release` on the candidate. Verify version consistency, archive contents, checksums, installation and the smoke tests on the supported platforms. Distinguish cross-compilation from execution.
- Test an upgrade from `v0.7.5` on disposable data. Prepare release notes, recovery instructions and a recommendation that lists remaining blockers or untested cases. Keep publishing separate from this readiness check.

## Roadmap to 0.12

I ran `lorebin list --all --tag TAG` for each milestone and read the linked records. All 20 other tasks were closed. The 0.8 list included two tasks outside the original roadmap, covering commit lookup and competing decisions.

| Milestone | Evidence and outcome |
|---|---|
| 0.8 | [Line lookup](../xg71yhdmd2t6/RECORD.md) combines [identifier matches](../1akenpw9qhmw/RECORD.md) with [Git links](../q7xxtm3sgk18/RECORD.md). [Decision checks](../zy3zm116ezvp/RECORD.md) flag competing replacements without adding a required key. |
| 0.9 | [Staged and unstaged ranges](../d58kg6qc2vzr/RECORD.md) stay separate. [Ranking](../07q2aea6359z/RECORD.md) found evidence for a deleted limit and ignored reindentation. [Read-only reviews](../mbr15fxfm40f/RECORD.md) report skipped changes and preserve the index and working files. |
| 0.10 | [Recorded conditions](../5q9xdm994nrp/RECORD.md) support [comparisons](../8p3yvv7ee5nm/RECORD.md) and [retest reports](../r52xeppwtnv4/RECORD.md). Unknown conditions alone produce no warning. |
| 0.11 | [Help](../vh41wf5wky2j/RECORD.md) follows the selected operation. [Flag validation](../eg5tapk01wtb/RECORD.md) rejects invalid combinations. [Suggestion commands](../cfg49f6d71kr/RECORD.md) replaced the separate queue commands. The [CLI review](../qrb0hy9qacp7/RECORD.md) checked 41 reference entries and confirmed that brief lookup still takes two commands. |

The [CLI decision](../d56ry9n1tp2d/RECORD.md) keeps verification under `show` and uses one `suggestion` group. Scripts using the old commands need changes. The [measurement decision](../21sxdh72g88y/RECORD.md) keeps results in tasks and notes.

## Release checks

I tested the working tree based on `98d9585`, including the first session changes, with Zig 0.17.1 and Git 2.56.0 on macOS 27.2.1 ARM64. The manifest now says `0.12.0`. I followed the [local packaging steps](../../../CONTRIBUTING.md#package-a-release) and checked the [release workflow](../../../.github/workflows/release.yml) without pushing a tag or running hosted jobs.

- Debug and ReleaseSafe each passed 44 unit tests and six shell suites. The packaged Linux ARM64 binary also passed the six shell suites.
- `zig build release` completed all 26 steps. Linux exposed extra AppleDouble files that the default macOS archive listing hid. Building the tarballs in ustar format removed them. The updated test lists hidden members on macOS too. All five archives contained only the executable and the matching license. I checked the executable formats, architectures and embedded version strings. The [local checksums](local-SHA256SUMS) identify this build only. Generate fresh sums for the artifacts that ship.
- Negative cases rejected a wrong version argument, an installed version that disagreed with the manifest, a corrupt archive, missing or duplicate checksum entries, extra files, hidden metadata, a changed license and a missing execute bit. The installer used local copies of the archives and preserved the previous executable after a corrupt download.
- `actionlint` 1.7.12 passed. I ran the workflow's version step locally. It accepted a manual branch run and a simulated push of `v0.12.0` and rejected `v0.9.0`. The publication job requires a tag push and successful package jobs. A manual run cannot publish.

| Package | Execution evidence |
|---|---|
| macOS ARM64 | The installed binary reported 0.12.0. The smoke test, embedded guides and installer recovery passed on the host. |
| Linux ARM64 | The installed binary reported 0.12.0. Installation, recovery and smoke checks passed in an Alpine 3.22 container on an ARM64 Linux VM. |
| Linux x86-64 | OrbStack's Rosetta translation stopped with `bss_size overflow`. The same executable reported 0.12.0 and passed the smoke test under QEMU 10.0.0. Native execution and the installer still need an x86-64 runner. |
| macOS x86-64 | This host rejected the Intel executable with `bad CPU type`. I verified the archive and Mach-O architecture only. |
| Windows x64 | ZIP integrity, contents, license, checksum and PE architecture passed. The PowerShell installation and smoke test have not run on this candidate. |

I ran the [upgrade checks](../../../CONTRIBUTING.md#test-an-upgrade) against the packaged macOS ARM64 executable on disposable data. The `v0.7.5` comparison also passed against Debug. All 14 sample JSON results matched after updating suggestion commands. Records, IDs, links, attachments, settings and pending reviews survived. The checks recovered from a bad index and missing creation time and rejected unsupported registry versions without rewriting the files. The `v0.7.2` and `v0.9.0` comparisons passed. The candidate refused the `v0.4.6` date-based IDs and the old binary still read the project and inbox.

## Remaining risks

Before tagging, run the manual workflow on the exact candidate revision. Require native results for Linux x86-64, Intel macOS and Windows x64, and review any difference from the local results. The previous Windows job for 0.7.4 does not cover this build.

The [filename defect](../vwkpbh9d7tpn/RECORD.md) is fixed in the rebuilt candidate. Both `v0.7.5` and the initial candidate saved just `two` for a file named `two` followed by a newline and `lines.zig`. On the rebuilt package, the JSON preview retained the full name and conversion exited with code 2. A second valid file also remained unchanged. The task list and `list --file two` were empty. Selecting the valid file explicitly worked. The fix does not repair tasks written by older binaries.

Two other limits should remain explicit.

- Common words in a diff can return unrelated results. Treat text matches as leads.
- [Date-based projects](../85b2nmzg9p3g/RECORD.md) still require their old binary. Local suggestion `s-8w6mxeyqpznn` leaves the converter decision to maintainers. Rollback after concurrent writes was not tested. Stop writers and keep matching backups of the project and shared registry.

## Resolution

The filename fix passed. Hold 0.12.0 until the manual workflow verifies the remaining native packages. The [draft release notes](release-notes.md) cover the fix, script changes and [recovery](../../../UPGRADING.md#recover-after-a-failure). Nothing was tagged or published. Leave 1.0 unscheduled pending maintainer review.

## Verification

I rebuilt all five packages after the filename fix and refreshed the local checksums. The macOS and Linux ARM64 builds ran natively. The Linux x86-64 smoke test passed under QEMU. Four upgrade cases passed. Native Linux x86-64, Intel macOS and Windows x64 remain unverified.

During final review, I replaced one digest with invalid text. The default checksum check warned and returned success after checking only four packages. Strict verification rejected that manifest. The package test also rejected missing and duplicate entries and a wrong version. The original five checksums still matched after rebuilding.

## Verification conditions (2026-12-16T10:55:35.443Z)

- Observed platform: aarch64-macos
- Observed commit: 98d958591d83783a06db0124c2ba79300a48acb6
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied tool: git=2.56.0
- Supplied tool: actionlint=1.7.12
- Supplied input: build.zig.zon
- Supplied input: build.zig
- Supplied input: tests/release.sh
- Supplied input: tests/upgrade.sh
- Supplied input: tests/smoke.sh
- Supplied input: tests/first-session.sh
- Supplied input: install.sh
- Supplied input: .github/workflows/release.yml
- Supplied input: CONTRIBUTING.md
- Supplied input: UPGRADING.md

## Verification conditions (2026-12-16T11:08:05.551Z)

- Observed platform: aarch64-macos
- Observed commit: 98d958591d83783a06db0124c2ba79300a48acb6
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied tool: git=2.56.0
- Supplied input: build.zig.zon
- Supplied input: build.zig
- Supplied input: src/source.zig
- Supplied input: src/Record.zig
- Supplied input: src/main.zig
- Supplied input: src/help.zig
- Supplied input: tests/cli.sh
- Supplied input: tests/release.sh
- Supplied input: tests/upgrade.sh
- Supplied input: tests/smoke.sh
- Supplied input: tests/first-session.sh
- Supplied input: install.sh
- Supplied input: .github/workflows/release.yml

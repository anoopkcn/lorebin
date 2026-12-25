# 0.12 - Test upgrades and document compatibility

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:04:53.578Z
- UPDATED: 2026-12-16T09:34:13.308Z
- SLUG: stable-formats
- TAGS: roadmap
- FILES: DESIGN.md, src/Record.zig, src/index.zig, src/main.zig, tests/cli.sh
- REQUIRES: r52xeppwtnv4
- SOURCE: w0tp5m2hnc4a, bcnkcfdnqtwd, cvssjqnyn8v9
- TAGS: v0.12
- REQUIRES: qrb0hy9qacp7
- FILES: src/Project.zig
- FILES: src/Registry.zig
- FILES: src/sqlite.zig
- FILES: tests/upgrade.sh
- FILES: UPGRADING.md
- FILES: README.md
- FILES: CONTRIBUTING.md
- FILES: website/docs/index.html
- SOURCE: 8hpyejj22aek
- SOURCE: d56ry9n1tp2d
- VERIFIED: 2026-12-16
- FILES: src/help.zig
- ACTION: {"id":"85b2nmzg9p3g","action":"create","statement":"063bce90ae25fda08d9e7f9d11e1f0c17b52f763f525deb4d1f021f7aa6bf9de","created":{"at":"2026-12-15T22:04:53.578Z"},"data":{}}
- ACTION: {"id":"import-85b2nmzg9p3g","action":"close","statement":"063bce90ae25fda08d9e7f9d11e1f0c17b52f763f525deb4d1f021f7aa6bf9de","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Test which Markdown records, IDs, links, CLI behavior and JSON output survive an upgrade to `v0.12`. Document what changed, what needs migration and which parts of the index Lorebin can rebuild.

## Acceptance criteria

- Inventory the public formats and specify how readers handle missing fields, new fields, unknown versions and changes that need migration. Include the persistent project registry and pending suggestions in the upgrade plan.
- Use copies of older projects, including `v0.7.5`, to test reading, editing, search, replacement links, attachments and an index rebuild. Verify that unrelated Markdown survives and record IDs remain stable.
- Exercise a failed upgrade in a disposable copy. Document recovery and test that the previous records remain readable. Record any unresolved compatibility decision for maintainer review.

## Findings

The development checkout at `ef772c4` still printed `lorebin 0.9.0`. I used the Git tag and separate executable paths to distinguish the released build from the candidate. I tested projects made by four historical binaries. The project copies and registries were private to the tests.

| Baseline | Original index | Original registry | Outcome with local changes |
|---|---|---|---|
| `v0.4.6` (`29d103b`) | 10 | 4 | The candidate refused the date-based IDs. The old executable read the same record and pending proposal afterward. |
| `v0.7.2` (`007b718`) | 11 | 7 | Sync rebuilt the index at version 12. Missing `UPDATED` defaulted to `CREATED` until the first edit. |
| `v0.7.5` (`1598a85`) | 12 | 7 | All 14 sample JSON results matched after adapting the suggestion commands. |
| `v0.9.0` (`7993736`) | 12 | 7 | All 14 sample JSON results matched after adapting the suggestion commands. |

### Failure before the fix

A `v0.4.6` project had 19-character record IDs, a date-based project ID and no `CREATED` field. The initial candidate rejected that project ID. Running `project list` still upgraded the shared registry from version 4 to 7. The pending row remained, but the old binary then failed to list its inbox. In a separate copy without the project ID, `sync` and `doctor` returned success with zero records. Assigning a new project ID left the existing record invisible.

With the registry version set to 999, the initial candidate reported `CorruptIndex`. A populated SQLite file with no version was treated as a fresh registry. These are persistent user data. Rebuilding the checkout's search index cannot restore them.

### Script compatibility

The normal `show` text changed its layout and field labels. The JSON envelope still uses version 1. The tested records gained no required JSON fields. A verification can add `checks` and a competing decision can add `conflicts_with`. Readers need to distinguish unavailable replacement information from an empty list.

Replace `list --inbox` and `list --outbox` with `suggestion list` and select the direction using sender and recipient IDs. Replace `show ID --history` with `suggestion history ID` and `show ID --similar` with `similar --id ID`. Move proposal creation, labels, review, replies, acceptance, dismissal and withdrawal to the `suggestion` group. The [upgrade guide](../../../UPGRADING.md) lists the current forms.

## Resolution

Projects from the three tested releases with 12-character IDs kept those IDs, links, Markdown, attachments and pending reviews. The [upgrade test](../../../tests/upgrade.sh) compares each historical binary with the candidate on the same checkout copy and verifies recovery with the old binary.

Full record scans now report a date-based directory that contains a record. A project with those records cannot acquire a misleading new ID through `project upgrade`. Before changing an older registry schema, Lorebin checks for date-based checkout and suggestion IDs. It leaves unsupported registry versions and populated unversioned databases untouched. Empty databases still initialize normally.

The remaining decision for maintainers is whether to provide a separate converter for date-based projects or document a support cutoff. I saved local suggestion `s-8w6mxeyqpznn`. The current checks preserve the previous binary's access. They do not convert IDs or recover an already upgraded registry. See [8hpyejj22aek](../8hpyejj22aek/RECORD.md) for the earlier manual migration.

## Verification

On macOS arm64, I built the tagged binaries in ReleaseSafe mode and ran the [four comparisons](../../../CONTRIBUTING.md#test-an-upgrade) against Debug and ReleaseSafe builds of the working tree. All eight runs passed. The candidate still reports version `0.9.0`. Repeat the comparisons on the actual release build before publishing.

Each compatible project contained two decisions, a note, two tasks and a pending proposal with a private review. I compared the full and ready lists, task summary, full record, replaced decision, local search, SQL results, proposal, inbox, review history, project identity, acceptance policy, scope and doctor output. For `v0.7.2`, I supplied the missing JSON update time from the creation time for comparison. The Markdown stayed unchanged during sync. A subsequent edit preserved an unfamiliar header property, CRLF line endings, a fenced heading, a relative link and the binary attachment. The old binary could read the edited text and pending inbox. Retrying the write with a stale revision returned 5.

I forced the index version to 999 and checked that a rebuild recovered all five records. I separately set the registry version to 999 and 0, checked for exit 1 and compared the rejected files byte for byte. I restored the saved registry, removed a required creation time from a record and checked that sync failed with exit 2. Restoring the original file and syncing reproduced all 14 results. The `v0.4.6` test compared the registry and project before and after the refused upgrade.

The main checkout passed `zig build test` with 44 tests and 11 build steps. The ReleaseSafe smoke test, shell syntax, Zig formatting, `git diff --check` and `lorebin doctor` passed. Linux and Windows execution, a converter for old IDs and rollback after concurrent writes remain untested.

I checked the project ID change separately in `e841bc8` and repeated all eight comparisons with the registry checks in `88f34ff`. Project ID assignment now checks the directory names under its write lock without copying or sorting the IDs. The CLI suite covers a checkout missing its project ID and confirms that a directory with only an attachment still allows the upgrade.

## Verification conditions (2026-12-16T05:17:23.787Z)

- Observed platform: aarch64-macos
- Observed commit: ef772c4ddd36ed1a8474d9506b82aa0b72440f7e
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied tool: git=2.56.0
- Supplied tool: sqlite3=3.54.0
- Supplied tool: jq=1.7.1-apple
- Supplied dependency: sqlite=3.55.0
- Supplied input: tests/upgrade.sh
- Supplied input: tests/cli.sh
- Supplied input: build.zig.zon

## Verification conditions (2026-12-16T09:34:13.308Z)

- Observed platform: aarch64-macos
- Observed commit: 88f34ff1f3846d8b243825b278e46b05b3fb2641
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied tool: git=2.56.0
- Supplied tool: sqlite3=3.54.0
- Supplied tool: jq=1.7.1-apple
- Supplied dependency: sqlite=3.55.0
- Supplied input: tests/upgrade.sh
- Supplied input: tests/cli.sh
- Supplied input: build.zig.zon

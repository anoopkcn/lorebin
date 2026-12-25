# 0.11 - Show only the flags valid for each operation

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-16T02:08:22.986Z
- UPDATED: 2026-12-22T00:46:02.551Z
- SLUG: cli-help
- TAGS: roadmap, v0.11
- FILES: src/main.zig, src/help.zig, tests/cli.sh
- REQUIRES: r52xeppwtnv4
- SOURCE: d56ry9n1tp2d, 2rz9bqw3je9z, r52xeppwtnv4
- VERIFIED: 2026-12-16
- IMPLEMENTS: d56ry9n1tp2d
- ACTION: {"id":"vh41wf5wky2j","action":"create","statement":"230089599fd9999d6593ca1e2f4abcf9b392490cddaaaa228427940e2ecd68fc","created":{"at":"2026-12-16T02:08:22.986Z"},"data":{}}
- ACTION: {"id":"h5e9denywaep","action":"edit","statement":"a43b252f992daa9e49a8d8575c1113cd41a7a8aa2abf7d92f98aac69598018ad","created":{"at":"2026-12-22T00:46:02.551Z","actor":"akc"},"data":{}}
- ACTION: {"id":"import-vh41wf5wky2j","action":"close","statement":"a43b252f992daa9e49a8d8575c1113cd41a7a8aa2abf7d92f98aac69598018ad","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Let a reader discover the right flags without reading the whole command reference. Start with the two verification views under `show`.

## Acceptance criteria

- In `lb help`, make `Project` the first command section after usage. List `init`, `project` and `skill` there. Put `Records` second. Order its commands as `new`, `list, ls`, `show`, `edit` and `remove`. Once the `suggestion` group is available, put it last under `Records` and keep its actions in `lb help suggestion`.
- Make `lorebin help show --evidence` and `lorebin show --evidence -h` agree. Do the same for `--stale`. Help must work outside a project without looking up a record.
- Describe each view's arguments, allowed flags and conflicts once. Use those rules for help and validation. Explain why `--limit` and `--since` only apply to the project report when comparing these views.
- Preserve successful output, JSON, literal arguments after `--` and lookup of a record named `stale`. Invalid combinations should exit 2 with a specific correction on standard error.

## Resolution

The command menu starts with `Project`, then `Records`, `Discovery`, `Maintenance` and `Help`. `Records` starts with `new` and ends with `suggestion`. Each `show` view defines the options used for validation and focused help. Both help spellings work without opening a project.

## Verification

The CLI tests check the section and command order, aliases, JSON, literal arguments, a record named `stale`, invalid options and missing roots. `help show` fell from 3,152 to 1,137 bytes. Direct help for `--evidence` is 659 bytes and `--stale` is 995 bytes.

## Verification conditions (2026-12-16T02:54:41.982Z)

- Observed platform: aarch64-macos
- Observed commit: ee152be2701f2e5b2b78e5e71dc77ecedb407b27
- Observed local edits: yes
- Supplied tool: zig=0.17.1

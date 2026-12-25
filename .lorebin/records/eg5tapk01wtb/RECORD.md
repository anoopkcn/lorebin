# 0.11 - Make shared CLI flags behave consistently

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-16T02:08:23.019Z
- UPDATED: 2026-12-22T00:46:02.455Z
- SLUG: cli-flags
- TAGS: roadmap, v0.11
- FILES: src/main.zig, src/help.zig, src/index.zig, tests/cli.sh, tests/changes.sh
- REQUIRES: vh41wf5wky2j
- SOURCE: d56ry9n1tp2d, 8134qvebzdgr, 941zdc1kdvaz
- VERIFIED: 2026-12-16
- IMPLEMENTS: 8134qvebzdgr
- ACTION: {"id":"eg5tapk01wtb","action":"create","statement":"86e16c61777e45b8a485aaacc5c377d1bfbf95bdfa024b40b11e1b35537fac15","created":{"at":"2026-12-16T02:08:23.019Z"},"data":{}}
- ACTION: {"id":"2efyrpcgemn7","action":"edit","statement":"182cff32ac58b7973afb5d3566648e6623e9da5f0807e6a34de29a4f48bdd43a","created":{"at":"2026-12-22T00:46:02.455Z","actor":"akc"},"data":{}}
- ACTION: {"id":"import-eg5tapk01wtb","action":"close","statement":"182cff32ac58b7973afb5d3566648e6623e9da5f0807e6a34de29a4f48bdd43a","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Use the same rules for flags that do the same job. Explain differences where operations have different inputs, results or scopes.

## Acceptance criteria

- Make `list` and `search` reject task states with notes or decisions consistently. Distinguish invalid filters from a successful empty result. Keep the default list focused on open tasks.
- Check result counts, passage budgets, scope and version flags across `search`, `similar`, `show` and `why`. Give a useful correction for a conflicting, missing or repeated argument. Preserve repeatable flags and existing checkout boundaries.
- Compare the two ways to find related work by title and by ID. Choose one documented route for each without adding redundant commands. Test literal titles, qualified IDs and the exclusion of the input record.

## Resolution

`list` and `search` reject task status filters on notes and decisions. Result counts start at one, passage budgets can be zero and brief search accepts a count only. `similar TITLE` searches by title and `similar --id ID` uses an existing item and excludes it. `why` accepts a line, a commit, `--diff` or `--staged`. Version comparisons apply only to local Git changes and verification views.

## Verification

The CLI and changes suites passed. They cover invalid combinations, repeated arguments, scoped searches, literal titles, qualified IDs and the exclusion of the input item. A matching note is returned without the task status filter. The invalid filter exits 2 with a correction.

## Verification conditions (2026-12-16T02:54:42.099Z)

- Observed platform: aarch64-macos
- Observed commit: ee152be2701f2e5b2b78e5e71dc77ecedb407b27
- Observed local edits: yes
- Supplied tool: zig=0.17.1

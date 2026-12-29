# Rework every text output to follow the approved style

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-29T04:17:55.034Z
- UPDATED: 2026-12-29T04:46:27.608Z
- SLUG: apply-output-style
- TAGS: cli
- FILES: src/interfaces/cli/Output.zig
- IMPLEMENTS: 8y9f2v8xm2dk
- ACTION: {"id":"9vfhx69kj55x","action":"create","statement":"3b8c0dcd920a05adf6f29733b53ce21ed6bacfbd9839b34e82c1583808b0335b","created":{"at":"2026-12-29T04:17:55.034Z","actor":"akc"},"data":{}}
- ACTION: {"id":"kekg9yb4g8dc","action":"edit","statement":"fe1e1e538c6f05904e6bad773c36b1e51b67869997df58608418874b0a53ad31","created":{"at":"2026-12-29T04:46:24.334Z","actor":"akc"},"data":{}}
- ACTION: {"id":"gjs8p7zgw2m3","action":"edit","statement":"cb1ae4b2f3e7c798eb80422ff0e22b13365407eca27943acb1f0213b399cd94e","created":{"at":"2026-12-29T04:46:27.608Z","actor":"akc"},"data":{}}
- ACTION: {"id":"v54zagfq7f8j","action":"close","statement":"cb1ae4b2f3e7c798eb80422ff0e22b13365407eca27943acb1f0213b399cd94e","created":{"at":"2026-12-29T04:46:27.608Z","actor":"akc"},"data":{"claim":"c-2ms44248xszf","result":"completed"}}

Includes context --all, short hashes in show --revision, the tests that check text and the examples in website/docs/index.html.

## Resolution

Every text output now follows the approved style, through the shared formatter in `Output.zig`. `context` shows counts and lists everything with `--all`. `show --revision` accepts 4 or more characters of a hash. A dry run lists link changes on stdout with the exact revision.

`zig build test` passed on 2026-12-29. On this project, `--json` output of 53 commands matched the build from before the change, apart from ages and durations. The shell tests now check the new layout, and the examples in the documentation come from one run of the documented commands.

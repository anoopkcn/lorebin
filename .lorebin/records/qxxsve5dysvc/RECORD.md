# The 0.20.0 release candidate spent 10 minutes 36 seconds in zig build check-release

- TYPE: note
- CREATED: 2026-12-25T16:09:53.274Z
- UPDATED: 2026-12-25T16:09:53.274Z
- TAGS: performance
- FILES: .github/workflows/release.yml, build.zig
- DATA: {"workflow_seconds":695,"check_release_seconds":636,"tmp_test_seconds":14}
- CONTEXT: tool.zig=0.17.1
- CONTEXT: commit=2d9ea02
- CONTEXT: event=workflow_dispatch
- COMMAND: gh run view 51809617711 --json jobs,createdAt,updatedAt
- ACTION: {"id":"qxxsve5dysvc","action":"create","statement":"c648083f4c5fd62c75b0c8437ad8ab4f17a8be5a40af709ac214a3a8cb29a7d6","created":{"at":"2026-12-25T16:09:53.274Z","actor":"akc"},"data":{"command":"gh run view 51809617711 --json jobs,createdAt,updatedAt"}}

The [manual release run](https://github.com/anoopkcn/lorebin/actions/runs/51809617711) took 11 minutes 35 seconds before the builds were split across runners. One Ubuntu runner ran the tests, built five ReleaseSafe packages and checked the installer. The Node tests for the Temporal Memory Protocol ran in parallel and finished in 14 seconds.

## Evidence

The combined step ran from 15:48:31 to 15:59:07 UTC. GitHub did not report separate times for the tests and individual targets. Compare the elapsed time of a manual run after the split with the full 695 seconds, since the jobs overlap.

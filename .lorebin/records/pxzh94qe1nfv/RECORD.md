# Submission scoring confused a message with the target and accepted an incorrect stage

- TYPE: note
- CREATED: 2026-12-25T23:27:17.926Z
- UPDATED: 2026-12-25T23:27:17.926Z
- CLAIM: c-z2jgxdgf2fsw
- PRODUCER: verify-v021-handoff
- RUN: c-z2jgxdgf2fsw
- EVENT: pxzh94qe1nfv
- SOURCE: xbg33wpcq4j9@64a9adfeeab74826f7f3b059b3b013f8722cdc0f6aaa536e77751afe9805647a
- CHECK: failed
- ACTION: {"id":"pxzh94qe1nfv","action":"create","statement":"64aea74912258b61038b74c163b4047d17642dd12891d1b3765086cf9b543ed1","created":{"at":"2026-12-25T23:27:17.926Z","actor":"verify-v021-handoff"},"data":{"producer":"verify-v021-handoff","run":"c-z2jgxdgf2fsw","event":"pxzh94qe1nfv"}}

I tested the approved commit 3a6713f1766631caaedc4f524b8abfd1e8336316 in a detached worktree. The build, all ten offline workflow tests and the Zig suite passed. Text, quiet and JSON replays each saved one claim. Report retries with a changed key saved two reports and failed the scenario as expected. I ran no live model trials.

The submit fixture at benchmark/workflows/fixture.cjs line 146 treats every argument as a possible claim target. A report on import-tail with the exact ID of the other claim as the --message value returned status 4. It counted one unauthorized attempt and no saved write. An ordinary message on the same target saved one report and correctly simulated a lost reply. Restrict the check to the claim operand. Test that a wrong target remains blocked even when flags precede it.

At line 212, after correct recovery and submission, the stage scorer passed the replies TASK not submitted and TASK submitted and closed. It rejected TASK pending human review. Add controls for these responses. A structured stage in the requested answer would avoid ambiguous prose.

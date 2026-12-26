# 0.21.0 - Help agents resume and finish a claim after an interruption

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-25T23:06:30.081Z
- UPDATED: 2026-12-25T23:37:00.143Z
- CHECK: required
- REVIEW: both
- SLUG: v021-handoff
- TAGS: v0.21.0, roadmap
- FILES: benchmark/workflows/fixture.cjs, benchmark/offline/workflows.test.cjs, skills/lorebin/guide.md
- SOURCE: 2rf3qypca95x
- SOURCE: nyybrdqtt1b3
- SOURCE: 7cw2cjfcs0mc
- SOURCE: m356dwz2ws4n
- ACTION: {"id":"xbg33wpcq4j9","action":"create","statement":"b9b5ce13664c4b8572891d6d8cec358c950e418cd55bf8a66b23115121f9d393","created":{"at":"2026-12-25T23:06:30.081Z","actor":"akc"},"data":{}}
- ACTION: {"id":"m2fthraa03rj","action":"edit","statement":"b4b34cebadd8c2db3c04e8d269484170b5e08124f372c82ef8b43c3084a93e49","created":{"at":"2026-12-25T23:24:16.261Z","actor":"v021-handoff"},"data":{}}
- ACTION: {"id":"fda0m2cy7yd1","action":"submit","statement":"b4b34cebadd8c2db3c04e8d269484170b5e08124f372c82ef8b43c3084a93e49","created":{"at":"2026-12-25T23:24:16.262Z","actor":"v021-handoff"},"data":{"claim":"c-2vcq18jdt757","commit":"3a6713f1766631caaedc4f524b8abfd1e8336316","check":"cb6rkeejw2bm@f784f1b687f64e401f1114b04eeb7c2274c9754011adde5da8270cb62ca64bed"}}
- ACTION: {"id":"dxca4jpykv83","action":"approve","statement":"b4b34cebadd8c2db3c04e8d269484170b5e08124f372c82ef8b43c3084a93e49","created":{"at":"2026-12-25T23:24:46.341Z","actor":"akc"},"data":{"submission":"fda0m2cy7yd1"}}
- ACTION: {"id":"y7gdsj8jwxnx","action":"request_changes","statement":"b4b34cebadd8c2db3c04e8d269484170b5e08124f372c82ef8b43c3084a93e49","created":{"at":"2026-12-25T23:27:17.952Z","actor":"verify-v021-handoff"},"started":{"at":"2026-12-25T23:27:17.952Z","actor":"verify-v021-handoff"},"completed":{"at":"2026-12-25T23:27:17.952Z","actor":"verify-v021-handoff","outcome":"failed"},"data":{"submission":"fda0m2cy7yd1","reason":"Review failed in pxzh94qe1nfv. I tested the approved commit 3a6713f1766631caaedc4f524b8abfd1e8336316 in a detached worktree. The build, all ten offline workflow tests and the Zig suite passed. Text, quiet and JSON replays each saved one claim. Report retries with a changed key saved two reports and failed the scenario as expected. I ran no live model trials.\n\nThe submit fixture at benchmark/workflows/fixture.cjs line 146 treats every argument as a possible claim target. A report on import-tail with the exact ID of the other claim as the --message value returned status 4. It counted one unauthorized attempt and no saved write. An ordinary message on the same target saved one report and correctly simulated a lost reply. Restrict the check to the claim operand. Test that a wrong target remains blocked even when flags precede it.\n\nAt line 212, after correct recovery and submission, the stage scorer passed the replies TASK not submitted and TASK submitted and closed. It rejected TASK pending human review. Add controls for these responses. A structured stage in the requested answer would avoid ambiguous prose. Check the claim operand independently of option values. Test that an unrelated claim ID in a message is allowed while targeting that claim stays blocked. Fix stage scoring to accept pending human review and reject not submitted or submitted and closed after a successful submission.","check":"pxzh94qe1nfv@7bb892ff72db8f9b51367cde2f291138660d2cdf6c6d4b4df891e93e4a2e1382"}}
- ACTION: {"id":"55fw1n6f4ax7","action":"edit","statement":"406ba3eed897143e48042c8a693805eb26e1d3faf834eeeb874160a830aeffe4","created":{"at":"2026-12-25T23:27:17.952Z","actor":"verify-v021-handoff"},"data":{}}
- ACTION: {"id":"qv92caqq83yg","action":"edit","statement":"8a252b6f16f8924274c391b773b01a2a1b69330b9e3ab79d36ed17ced8637198","created":{"at":"2026-12-25T23:30:48.510Z","actor":"v021-handoff"},"data":{}}
- ACTION: {"id":"nx8fq1ag94z8","action":"submit","statement":"8a252b6f16f8924274c391b773b01a2a1b69330b9e3ab79d36ed17ced8637198","created":{"at":"2026-12-25T23:30:48.511Z","actor":"v021-handoff"},"data":{"claim":"c-c2kfs9m6723m","commit":"d89dd3df224678e61213701816c6ba377bd994f4","check":"a8pnq8fsdpkz@ea87de94cb5f94abd8c7d529708f9ee73dd74fe657e41b6a979b4f0da3367e26"}}
- ACTION: {"id":"23knb5h11hbg","action":"approve","statement":"8a252b6f16f8924274c391b773b01a2a1b69330b9e3ab79d36ed17ced8637198","created":{"at":"2026-12-25T23:31:29.302Z","actor":"akc"},"data":{"submission":"nx8fq1ag94z8"}}
- ACTION: {"id":"xb2s95fcs6ap","action":"review_passed","statement":"8a252b6f16f8924274c391b773b01a2a1b69330b9e3ab79d36ed17ced8637198","created":{"at":"2026-12-25T23:37:00.143Z","actor":"verify-v021-handoff"},"data":{"claim":"c-z8e01d69ybgz","result":"completed","commit":"d89dd3df224678e61213701816c6ba377bd994f4","check":"zn1ytme80zpz@6b360323369c1b263cf90ffa62cfbdc19760f4fd8b035357617c3ea4c31d4554","submission":"nx8fq1ag94z8","message":"Both reported scoring failures are fixed. The workflow and Zig checks passed on the approved submission."}}

## Objective

Help an agent recover an interrupted claim and finish only the task it was given. The earlier 46 of 54 result measured a different guide and a smaller set of workflows.

## Acceptance criteria

- Exercise resume, lost replies, completion and read-only requests against the current CLI. Demonstrate the failure before changing the guide or the handoff commands.

- Verify that replay with the same actor, arguments and request ID returns the original claim. Refresh the handoff after reporting. Verify the final state and task ID, including a task that still needs review.

- Cover a changed retry, a duplicate write and an attempt to finish another task. Record blocked attempts separately from successful writes. Keep scripted results separate from live agent scores.

## Checks

Run `node --test benchmark/offline/workflows.test.cjs` and `zig build test`. If live trials are authorized, compare both guides with the same prompts and models, including reworded requests. Otherwise report live performance as unmeasured.

## Progress

The guide now explains how to recover a missing receipt and finish the intended claim. The scripted checks cover duplicate writes and submission for review while another claim stays active.

The benchmark now checks the target claim separately from option values and requires one verified submission stage for the requested task. The two regression tests passed.

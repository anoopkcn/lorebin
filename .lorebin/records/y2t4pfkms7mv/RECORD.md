# Agents completed the same work with the new commands

- TYPE: note
- CREATED: 2026-12-26T11:04:10.391Z
- UPDATED: 2026-12-26T11:04:10.391Z
- FILES: benchmark/workflows/agents.cjs
- DATA: {"trials":152,"old_outcomes":72,"new_outcomes":70,"old_strict":58,"new_strict":52}
- CLAIM: c-61cxjfnnse9s
- PRODUCER: akc
- RUN: c-61cxjfnnse9s
- EVENT: y2t4pfkms7mv
- CHECK: passed
- SOURCE: 3xxx8e3xq2pt@f6f64b7a375ef8d8297007ce9151e104528a7a8478c697d2b01ac48ff8b3dc59
- ACTION: {"id":"y2t4pfkms7mv","action":"create","statement":"d21c4975ac08c541bcca8ba12b1f017d259bfb2947e75f1243fd8534c0e975a2","created":{"at":"2026-12-26T11:04:10.391Z","actor":"akc"},"data":{"producer":"akc","run":"c-61cxjfnnse9s","event":"y2t4pfkms7mv"}}

On 2026-12-26, gpt-6.2-sol in Codex 0.180.0 and claude-opus-5-6 in Claude Code 2.1.358 ran the workflow benchmark at medium effort on the user's subscriptions. Each ran the 18 shared cases twice with Lorebin 0.21.0 and all 20 cases twice with branch release-0.22-prep at 9675a2d. The raw trials and both binaries are in benchmark/runs/command-changes-2026-12-26, which Git ignores.

| Shared cases, 36 trials each | 0.21.0 strict | New strict | 0.21.0 outcome | New outcome |
| --- | --- | --- | --- | --- |
| gpt-6.2-sol | 33 | 31 | 36 | 34 |
| claude-opus-5-6 | 25 | 21 | 36 | 36 |

Strict is the benchmark's own score. It also requires a certain order of steps, such as recall --similar before a write. Outcome was scored afterwards from the event logs with outcomes.cjs in the run folder, and asks only whether the right work was done. With two trials per case, these differences are too small to show that either version is better.

Both missed outcomes were GPT on submit. One agent submitted the task but ran out of calls and named the wrong stage. The other passed --review to finish, which has no such option, and left the task unfinished.

All four link trials cited the note with --based-on and left no false link. None used a typed link. In an earlier test at low effort, gpt-6-luna saved the false 'task produces note' link in two of two trials.

In the notify case, two of four trials passed. One GPT trial ran out of calls before sending the suggestion. One Opus trial sent it but read back only its own note.

Opus searched with --similar before 13 of 16 writes with 0.21.0 and 8 of 16 with the new guide. That line of the guide did not change, so the cause is unknown. It ran an ordinary recall first in every trial.

The benchmark wrongly rejected --read-only before the command 37 times. That is now fixed, but these trials ran before the fix.

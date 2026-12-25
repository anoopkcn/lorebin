# The shorter Lorebin guide completed 26 of 36 agent workflows with guarded writes

- TYPE: note
- CREATED: 2026-12-24T08:27:40.086Z
- UPDATED: 2026-12-24T08:27:40.086Z
- FILES: skills/lorebin/SKILL.md, src/interfaces/cli/discovery.zig, src/interfaces/cli/access.zig, src/storage/Tasks.zig, tests/agents.sh, benchmark/workflows/run.cjs, benchmark/workflows/fixture.cjs
- SOURCE: thzb7rmhm3jm
- DATA: {"new_passes":26,"no_guide_passes":11,"per_guide":36,"previous_passes":18,"results_sha256":"44831fa832f72d7f71f590ede646d6fbcb1b80e3573f153bdfde86789dce6a1b","trials":108}
- ACTION: {"id":"n4hqcqgj381x","action":"create","statement":"e4dffc9cb9bafc1a264dbe89f96410ba1015d209289c247549b399dbe2be4fae","created":{"at":"2026-12-24T08:27:40.086Z","actor":"akc"},"data":{}}

The current guide added 507 initial input tokens versus 672 for the prior guide. It completed 26 of 36 synthetic workflows, versus 18 with the prior guide and 11 without a guide. Completion and verified closure improved from 0 to 4 of 4. Finding source mentions without an example succeeded once in four trials. Two report attempts on read-only jobs were blocked. Keep enforcement in the runner. This comparison used the same scenarios during tuning and has no independent holdout.

## Evidence

On 2026-12-24 the workflow runner used gpt-5.4-nano-2026-03-17 and gpt-5.4-mini-2026-03-17, nine cases, two repeats and three guide conditions. The new guide used 130 calls and 217583 input tokens versus 124 calls and 224588 input tokens with the prior guide. It recovered three lost claim responses, once by replay and twice by confirming the original claim. The ignored local report and raw rows are in benchmark/runs/workflows-2026-12-24/. Verify saved rows with node benchmark/workflows/run.cjs --out benchmark/runs/workflows-2026-12-24/results.jsonl. ReleaseSafe passed 118 tests and all 16 shell suites. All 22 offline Node tests and all five package checks passed.

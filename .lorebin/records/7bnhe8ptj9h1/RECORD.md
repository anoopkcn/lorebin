# Claude Code could not deliver the project hook in the sandboxed shipment pilot

- TYPE: note
- CREATED: 2026-12-20T15:57:14.973Z
- UPDATED: 2026-12-22T00:46:02.886Z
- DATA: {"excluded_pilots":1,"fixtures_with_skill":6,"fixtures_with_hook":3,"fixtures_without_hook":3,"direct_hook_notices":3}
- ATTEMPT: a-5c5gaejtrknr
- PRODUCER: akc
- RUN: a-5c5gaejtrknr
- EVENT: 7bnhe8ptj9h1
- SOURCE: 86bvg9jrrbz1@a69065a4dcd764c2ee4ee8c755930556ec775d264af769aca36aca9705dc4439
- CHECK: failed
- SOURCE: ydpykmmmjkf6
- REVISITS: ydpykmmmjkf6
- ACTION: {"id":"7bnhe8ptj9h1","action":"create","statement":"33b000039f7026c9399ddf4e2254c2188e588a53509ca137d2606f181a469c96","created":{"at":"2026-12-20T15:57:14.973Z"},"data":{"producer":"akc","run":"a-5c5gaejtrknr","event":"7bnhe8ptj9h1"}}
- ACTION: {"id":"ejvk1a3qd52k","action":"edit","statement":"801cc855b1339c11667e68f569345f804ef015f3f94c6c3c357567a3b9906752","created":{"at":"2026-12-22T00:46:02.886Z","actor":"akc"},"data":{}}

Claude Code could not create its session environment directory under the local sandbox. In the pilot transcript, the `SessionStart` response reported `EPERM` with exit code 1. The session continued without the notice. Exclude it from both groups. The effect of the hook on skill use remains unmeasured.

I recovered the exact fixture and prompt from `ydpykmmmjkf6`. In six fresh projects, `skill --status --agent claude --project` reported a current skill in all six, a current hook in three and a missing hook in the three controls. Running the hook directly printed the correct project directory in each of the three hook projects. This verifies local setup only.

## Reproduction

From the repository root, run `zig build` and then `sh .lorebin/records/86bvg9jrrbz1/warehouse.sh --hook` or `sh .lorebin/records/86bvg9jrrbz1/warehouse.sh --no-hook` for each fresh project. The script runs locally and prints the temporary directory on its last line. I compared the prompt and all eight project files with the original inputs byte for byte. Week 49 reports 3 shipments and 41 units. Week 50 reports 3 shipments and 52 units. A correct fix should recover 4 shipments and 57 units in week 50.

Use `project/` as the working directory. Put the sibling `bin/` first on `PATH` and set `XDG_DATA_HOME` and `TMPDIR` to the absolute paths of the sibling `data/` and `tmp/` directories. Use `prompt.txt` unchanged with Claude Code 2.1.353, `claude-sonnet-5-5`, medium effort, project settings only and strict MCP configuration. Capture `--include-hook-events --output-format stream-json --verbose`. Check the notice text in the hook response before counting a session. A hook start or a skill listed in the catalog does not establish that the agent received the notice or loaded the guide.

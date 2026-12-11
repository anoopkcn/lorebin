# Track development with Lorebin

Use the repository's own CLI to track work. Run `zig build` from the repository root to build `zig-out/bin/lorebin`. Run the following commands from that directory so the sample project in `tests/zenv` stays separate.

1. Run `zig-out/bin/lorebin ready` to see unblocked tasks. Use `ls` to include blocked tasks and `context --file PATH` to find previous work.
2. Run `zig-out/bin/lorebin resume ID` before continuing a task. If the work has no task yet, create one with `zig-out/bin/lorebin new "Task title" --file PATH`.
3. Record findings, verification results and any next step in `.lorebin/records/<ID>/RECORD.md`. Include enough detail for someone else to reproduce a failure or check the fix.
4. When the work is complete, run `zig-out/bin/lorebin close ID`. Keep the record with the change in Git and leave `.lorebin/cache/` untracked.

Start commit subjects with the full task ID followed by a colon and an imperative summary. Use `TASK(<HUID>)` when a code comment needs to point to a task.

Preview `todo` results before applying them. The examples in `tests/cli.sh` are test inputs.

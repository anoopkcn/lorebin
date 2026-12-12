# Repository conventions

- From the repository root, run `zig build` and use `zig-out/bin/lorebin` for project records.
- Run `zig build test` to verify changes.
- Do not write comments in code, tests, scripts or config files. This includes doc comments and `TASK(<HUID>)` markers.
- Prefix commit subjects with the full task ID and a colon only for changes tied to a tracked task.
- Leave the `TODO` examples in `tests/cli.sh` intact. They are test inputs.

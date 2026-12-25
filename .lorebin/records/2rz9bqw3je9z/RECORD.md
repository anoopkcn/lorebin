# fix the lorebin help

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T11:44:11.876Z
- FILES: src/help.zig, src/main.zig, tests/cli.sh, tests/skill.sh, README.md
- ACTION: {"id":"2rz9bqw3je9z","action":"create","statement":"267e76b454e054ae18bf34042d3bc9dde9cf2430c57e4f5e93639ce0e6a6e2c3","created":{"at":"2026-12-12T11:44:11.876Z"},"data":{}}
- ACTION: {"id":"import-2rz9bqw3je9z","action":"close","statement":"267e76b454e054ae18bf34042d3bc9dde9cf2430c57e4f5e93639ce0e6a6e2c3","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Findings

`lorebin help ls`, `lorebin ls --help` and `lorebin help unknown` all printed the same list of command signatures. Help ignored the requested command.

## Resolution

The menu follows Rex's layout with commands grouped by purpose and a short description for each. Both `help COMMAND` and `COMMAND --help` show usage and options for that command, including nested commands such as `skill setup`. Running `lorebin skill` lists its subcommands. Unknown help topics exit with code 2.

## Verification

`zig build test --summary all` and `zig build test -Doptimize=ReleaseSafe --summary all` passed with Zig 0.17.1. The CLI tests cover JSON output, invalid topics, literal `--help` after `--` and help requests that must leave the project untouched. A separate check confirmed that `help`, `-h` and `--help` agree for all 20 command and subcommand pages and that each page fits within 80 columns.

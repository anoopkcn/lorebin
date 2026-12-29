# Accept ls as a short name for list

- TYPE: rule
- CREATED: 2026-12-29T03:24:18.071Z
- UPDATED: 2026-12-29T03:24:18.071Z
- TAGS: cli
- FILES: src/interfaces/cli/arguments.zig
- EXTENDS: 8h8wbxvkp0r9
- ACTION: {"id":"hws2adagd8h5","action":"create","statement":"d09c4e6f9b4c34933930e4335d29983db4869f6b20c62424aeca7956e34e2670","created":{"at":"2026-12-29T03:24:18.071Z","actor":"akc"},"data":{}}

Treat `lorebin ls` as `lorebin list` with the same flags and output. Show the alias in `list --help` and the website docs. Leave it out of the command menu, command suggestions from Tab and `help --json`, so `list` stays the main name. This decision covers `ls` only.

## Rationale

The user asked for the alias on 2026-12-29. The same alias was added on 2026-12-15 in commit c425821 and dropped two days later when commands were consolidated. The older advice to avoid aliases was in veb50bvwr86k, which b8j81jbhndbk has replaced.

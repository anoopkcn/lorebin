# Change some defaults

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-13T15:21:39.446Z
- FILES: src/Registry.zig, src/help.zig, tests/cli.sh, skills/lorebin/SKILL.md, README.md, website/docs/index.html, website/index.html
- VERIFIED: 2026-12-13
- ACTION: {"id":"5xpd9pvgp7gm","action":"create","statement":"f51de96c9467fb5b9831a074f74924230f038b2ec2bfded81b938228cd140f61","created":{"at":"2026-12-13T15:21:39.446Z"},"data":{}}
- ACTION: {"id":"import-5xpd9pvgp7gm","action":"close","statement":"f51de96c9467fb5b9831a074f74924230f038b2ec2bfded81b938228cd140f61","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

- make the project acceptance option agent mode by default
- search should search all connected by default (right now it is --local I think)

## Resolution

The default acceptance policy is `agent`. Ordinary searches include the current checkout and all enabled direct connections. Following connections beyond the first hop still requires `--connected --depth N`.

Registry schema 3 stores both search scopes explicitly and preserves saved acceptance policies. Older versions deleted the scope setting when a user chose `local`. Users who want to keep searches local must run `lorebin project scope local` again after upgrading.

## Verification

On macOS with Zig 0.17.1, `zig build test`, `zig build test -Doptimize=ReleaseSafe` and `sh tests/smoke.sh zig-out/bin/lorebin` passed. The CLI tests cover multiple direct connections, explicit overrides, moves, clones, forks and local search when the registry is unavailable.

Temporary registries upgraded from schemas 1 and 2 retained connections and checkout preferences. The schema 2 upgrade also preserved the inbox and explicit acceptance policies. The new default search returned the same JSON as the previous build with `--connected`.

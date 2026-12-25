# lorebin leaves PATH when zenv deactivates an environment

- TYPE: fact
- CREATED: 2026-12-20T00:35:31.963Z
- UPDATED: 2026-12-20T04:04:42.729Z
- SLUG: zenv-deactivate-path
- TAGS: agents
- BASED-ON: 86bvg9jrrbz1
- ACTION: {"id":"xtxzwee7fq90","action":"create","statement":"f0f9593463d65c3096cf9689a2ba5ef8d5c20a2eea98eb023ad8febc380131da","created":{"at":"2026-12-20T00:35:31.963Z"},"data":{}}

The `lorebin` command disappeared from a zsh session with `command not found`, although `~/.zshrc` added its directory to `PATH`. The cause was the order of two lines in `~/.zshrc`, combined with the way zenv 0.36.0 deactivates an environment.

## Findings

`~/.zshrc` ran `eval "$(zenv hook zsh)"` on line 68 and prepended `~/develop/lorebin/zig-out/bin` to `PATH` on its last line.

The hook calls `_zenv_hook` as soon as it is loaded. In a terminal that opens inside a zenv project, it sources the project's `activate.sh` at that point. The script saves `PATH` in `_OLD_VIRTUAL_PATH`, before the Lorebin entry exists.

`deactivate` assigns the saved value back to `PATH`. Changing to another zenv project, or leaving the project, therefore drops every entry that was added after activation. Terminals that open outside a zenv project keep the entry, so the command was missing only in some sessions.

## Verification

I reproduced the failure on 2026-12-20 on macOS arm64 with zsh and zenv 0.36.0. A login shell started with `env -i` and a minimal `PATH` inside one zenv project found `lorebin`. After `cd` to a second zenv project, `whence lorebin` found nothing. A shell started in the home directory that visited the same two projects kept the command. A shell that inherits a `PATH` already containing the entry does not reproduce the failure.

## Resolution

The entry now sits in the `path=( … )` array at the top of `~/.zshrc`, above the hook. The same sequence then found `lorebin` at the start, after the change of project and after leaving both projects.

## Why it matters for Lorebin

The session hook installed by `lorebin skill --setup` runs `lorebin skill --hook`. That command fails silently when `lorebin` is missing from `PATH` (see 86bvg9jrrbz1). An agent started from a shell in this state receives no notice that the project has records.

## Limits

Only zsh on macOS was tested. A directory added to `PATH` before the zenv hook runs is unaffected. The change in `~/.zshrc` is a workaround for one machine. A change to zenv's `deactivate` is proposed to the zenv project separately.

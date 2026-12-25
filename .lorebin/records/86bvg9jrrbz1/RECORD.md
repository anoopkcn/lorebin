# Measure whether the session hook makes agents load the Lorebin skill

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-19T16:16:36.043Z
- UPDATED: 2026-12-20T16:52:56.888Z
- SLUG: session-hook-check
- TAGS: agents
- FILES: src/skill.zig, tests/skill.sh, skills/lorebin/SKILL.md
- SOURCE: ydpykmmmjkf6
- ACTION: {"id":"86bvg9jrrbz1","action":"create","statement":"63ce70d09d76d81dad61e604b1d0e7dcd03840e5d856dde4513c0b8e7e609128","created":{"at":"2026-12-19T16:16:36.043Z"},"data":{}}
- ACTION: {"id":"import-86bvg9jrrbz1","action":"close","statement":"63ce70d09d76d81dad61e604b1d0e7dcd03840e5d856dde4513c0b8e7e609128","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Symptoms

`lorebin skill --setup` registers a session hook for Claude Code, Codex and Antigravity. The hook runs `lorebin skill --hook`. Inside a project it prints a notice that names the `.lorebin` directory and asks the agent to use the skill before it investigates or changes code. The notice reaches a real session in all three agents (see Findings). Nobody has measured whether it changes what an agent does.

## Findings

In ydpykmmmjkf6, 0 of 3 sessions with the bundled skill loaded it, and none listed the project directory, so none saw `.lorebin/`. With the version 2 description, 3 of 3 sessions loaded the skill, but only after editing the code. No session in either group wrote a record.

The hook targets the first of those gaps. It puts the directory in the context before the first prompt. Whether an agent then loads the skill before editing is unknown.

The shell tests cover the edits to `settings.json` and `hooks.json` and the output of `lorebin skill --hook`. They do not start an agent.

On 2026-12-20 the notice reached one real session of each agent in this repository, with the personal hooks installed at the time. Each check was a single session, and the hooks from `--project` were not run.

- Claude Code printed the notice as the output of its `SessionStart` hook when the session opened.
- Codex (codex-cli 0.179.0) quoted the notice from a `codex exec -s read-only --ephemeral` session and said it arrived as a developer message. The hook had already been approved with `/hooks`. `codex debug prompt-input` does not run session hooks, so it cannot show this.
- Antigravity (agy 1.6.1) quoted the notice from `agy --mode plan -p` sessions, with and without `--no-server`, and answered NONE in a directory outside any project. The hook file shape and the `injectSteps` output work as written.

The first Antigravity session received nothing. Antigravity runs a hook in the directory that holds `hooks.json`, which is `~/.gemini/config` for the personal hook, so the command searched for `.lorebin` from there and printed `{}`. A logging stand-in for `lorebin` on `PATH` showed that working directory and a JSON object on standard input whose `cwd` field held the session's directory. `lorebin skill --hook --agent antigravity` now reads `cwd` from standard input and uses the current directory only when standard input is a terminal or holds no such object. The hooks documentation embedded in the `agy` binary states the working directory rule.

## Acceptance criteria

- Repeat the setup from ydpykmmmjkf6 with the bundled skill and the hook installed. Use the same model, effort, prompt and at least three sessions. The fixture lived in a temporary directory, so rebuild it from that record.
- Confirm in each transcript that the notice reached the session. The earlier run used `--setting-sources project`, so install the hook in the fixture with `lorebin skill --setup --agent claude --project`.
- Make `lorebin` resolve on `PATH` in the sessions. The hook command fails silently when it does not.
- Count the sessions that loaded the skill, the sessions that loaded it before the first edit, the sessions that found the open task and the records written.
- For comparison, run the same number of sessions on the same day in a fresh fixture with `lorebin skill --setup --agent claude --project --no-hook`. This flag skips hook installation and leaves existing hooks in place.
- Save the counts as an observation that cites ydpykmmmjkf6, and state the limits of one client, one model and one synthetic bug.

## Open questions

- If the skill still loads only after the edit, decide whether to reword the notice or the skill description.
- Whether the hook commands run on Windows. Claude Code's command assumes a POSIX shell. Codex gets a plain `commandWindows` entry. Antigravity uses `cmd.exe` there and gets a plain command.
- Whether to write a Pi extension and an OpenCode plugin. Neither agent has a command hook. Pi documents a `before_agent_start` event that can add a message. OpenCode's way to add context at session start is not in its published plugin page, and community reports disagree. Pi failed to start on the development machine and OpenCode was not installed, so neither could be tested on 2026-12-19.

## Resolution

In `w16tszde0ebn`, all three sessions with the hook loaded Lorebin and found the existing task before reading the code. One of the three controls did so after reading the code but before editing. All six fixes passed and no session wrote a record. The comparison used the notice from `253cc92`. The wording changed in `38e8426` and has not been measured. The attached `warehouse.sh` recreates the fixture and prompt.

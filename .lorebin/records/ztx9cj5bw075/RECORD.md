# Say in the session notice to load the Lorebin skill only when a .lorebin directory is present

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-28T02:56:40.747Z
- UPDATED: 2026-12-28T03:05:24.361Z
- ORIGIN: p-qag1r6x9g63gwph1/325agpz6jv5g
- SENDER: lorebin-nvim
- SUGGESTION: s-bdqw56ncn3q9
- ACTION: {"id":"ztx9cj5bw075","action":"create","statement":"6c078fadce6236e68a364b8f575ff9e56f78fdc55150b14670b5f03ccff477cd","created":{"at":"2026-12-28T02:56:40.747Z","actor":"akc"},"source":{"project_id":"p-qag1r6x9g63gwph1","name":"lorebin-nvim","record_id":"325agpz6jv5g"},"data":{"suggestion":"s-bdqw56ncn3q9"}}
- ACTION: {"id":"8g7z7rqac2zt","action":"edit","statement":"2662faf4f8d25a2fdda9a79aab685e3652b7429eb762cd61d4f285971979d712","created":{"at":"2026-12-28T03:05:24.359Z","actor":"akc"},"data":{}}
- ACTION: {"id":"qetkecsg5w0s","action":"close","statement":"2662faf4f8d25a2fdda9a79aab685e3652b7429eb762cd61d4f285971979d712","created":{"at":"2026-12-28T03:05:24.361Z","actor":"akc"},"data":{"claim":"c-20c37j58tqe9","result":"completed"}}

The user asks that Lorebin's instructions to agents say to load the skill only when a `.lorebin` directory is present.

## Why

The session notice asks for the skill for "bugs, patch reviews and substantial changes" but does not say that the project has a `.lorebin` directory or that this is the condition for loading the skill. The user expected it to say so. In a Claude Code session in lorebin.nvim on 2026-12-28, the user asked to disconnect some projects. Claude guessed at `lorebin connect` and `lorebin disconnect`, which do not exist, in the same step that loaded the skill. This was one session, and it does not show that the wording caused the mistake.

## Current behavior

- `lorebin skill --hook` in 0.22.2 already prints nothing outside a project. It printed nothing in an empty directory and printed the notice in lorebin.nvim. Only the wording needs to change.
- The text is in `notice` in `src/interfaces/cli/skill.zig`, near line 534.
- The notice used to begin "This project has Lorebin records in PATH/.lorebin". Commit 82d1dd3 removed that sentence. Its message does not give a reason.
- The skill description says "in .lorebin/ projects or when asked", so it also allows loading the skill where there is no `.lorebin` directory.

## Proposed change

State the condition in the notice. One possible first sentence is: "This project has a .lorebin directory, so load the lorebin skill for bugs, patch reviews and substantial changes."

Make the skill description state the same condition. Decide whether "or when asked" should stay, because a user may ask for `lorebin project --init` in a directory that has no `.lorebin` yet.

Claude also suggests asking agents to load the skill before they run any `lorebin` command, which would cover requests like the one above. The user did not ask for this part.

## Done when

- The notice names the `.lorebin` directory as the reason to load the skill, and still prints nothing outside a project.
- The skill description agrees with the notice.
- If `skills/lorebin/SKILL.md` changes, the installed copies are updated as rule f6gdg66tzqje requires.

Notes w16tszde0ebn and y20kcjcfptxn measured earlier wording of the notice. The `warehouse.sh` fixture on task 86bvg9jrrbz1 can repeat that comparison if the new wording should be measured.

## Resolution

The session notice and the skill description now name the .lorebin directory as the reason to load the skill, and ask agents to load it before running any lorebin command. The description still allows the skill elsewhere when the user asks for Lorebin. The notice prints nothing outside a project.

The user also decided that setup always overwrites the installed skill and hook. The digest list, the unmanaged state and --force are gone. Setup keeps other settings in the hook file and still refuses symlinks and hook files that are not valid JSON. As a result, skill --remove also deletes an edited skill file.

The full Zig and shell tests, 46 offline benchmark tests and the release check on five packages passed on macOS. The effect of the new wording on how often agents load the skill was not measured. The change was not committed when this task closed. The next release note should mention that --force is gone.

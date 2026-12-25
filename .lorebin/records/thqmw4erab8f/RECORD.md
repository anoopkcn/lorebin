# 0.13 - Teach agents when to check project history during a change

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-16T21:47:38.380Z
- UPDATED: 2026-12-22T00:46:02.566Z
- SLUG: skill-retrieval
- TAGS: roadmap, v0.13
- FILES: skills/lorebin/SKILL.md, skills/lorebin/references/records.md, skills/lorebin/references/handoff.md, tests/skill.sh
- REQUIRES: 8tahx6we9b88
- SOURCE: 21sxdh72g88y, k35zp617errb
- VERIFIED: 2026-12-16
- IMPLEMENTS: 21sxdh72g88y
- ACTION: {"id":"thqmw4erab8f","action":"create","statement":"e7aabb4978f3f5d87b026730f716b098c2f7988dc9f207513064cafb5b20898c","created":{"at":"2026-12-16T21:47:38.380Z"},"data":{}}
- ACTION: {"id":"cwx8pj36e80h","action":"edit","statement":"c75ee6400fe9cc6acd8672b1d84e590ccd7505fc04a5aecf09d336d836289cb0","created":{"at":"2026-12-22T00:46:02.566Z","actor":"akc"},"data":{}}
- ACTION: {"id":"import-thqmw4erab8f","action":"close","statement":"c75ee6400fe9cc6acd8672b1d84e590ccd7505fc04a5aecf09d336d836289cb0","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Help an agent find relevant history during substantial work without a reminder from the user. Use the existing CLI and keep the default guide short.

## Acceptance criteria

- Before editing, guide the agent to search by symptom or file with `search --brief` and inspect likely matches with `show ID --brief`. Check for failed attempts, decisions and constraints that affect the requested change.
- When a specific line matters, use `why PATH:LINE` to check what the cited passage explains. Distinguish Git links from text matches. Stop when a lookup adds no useful evidence.
- Before finishing a change, check the relevant staged or unstaged diff with `why --staged` or `why --diff`. Follow up on changed verification inputs with `show ID --evidence`. Explain what needs retesting and flag unresolved conflicts.
- Keep routine edits lightweight and read-only requests free of record or suggestion changes. Exercise the guide in temporary projects with useful history, unrelated matches and no records. Check the installed guide with [the skill tests](/tests/skill.sh) and run `zig build test`.

## Resolution

The default guide now describes when to look for constraints and failed attempts, how to check a source line and when to review staged and unstaged changes. It points to verification details when the diff warns about changed inputs. The records guide explains how to distinguish Git links from text matches and when to stop. The handoff guide asks the agent to report conflicts and checks that need repeating.

## Verification

The [skill test](/tests/skill.sh) checked the installed guide and exercised an empty search, an unrelated record, a useful text match and a changed input in staged and unstaged reviews. The reads preserved the record files and left the inbox empty. The full `zig build test --summary all` passed on macOS. I also built a clean copy with only the staged edits and reran the skill test. Its default guide contained 164 words. These tests check the commands and guide contents. The agent comparison will test whether agents actually follow them.

## Verification conditions (2026-12-16T21:57:50.722Z)

- Observed platform: aarch64-macos
- Observed commit: f653ccac2a5354cd6b466486fdd9957cf560df46
- Observed local edits: yes
- Supplied input: tests/skill.sh

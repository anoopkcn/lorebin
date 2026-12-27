# Both sides of a suggestion between projects now see when they are needed

- TYPE: note
- CREATED: 2026-12-27T01:46:57.098Z
- UPDATED: 2026-12-27T01:46:57.098Z
- FILES: tests/suggestions.sh, src/storage/Registry.zig
- PROMPTS: teryt9f06jw6
- CONTEXT: os=macos
- CLAIM: c-x0vc17s4rg1p
- PRODUCER: akc
- RUN: c-x0vc17s4rg1p
- EVENT: pkgtcx1rn3dr
- CHECK: passed
- SOURCE: teryt9f06jw6@8bd9f6518ff078c2dc7fea8ea8135ffa736cef5fddca8f08420ddb18b1a7da83
- ACTION: {"id":"pkgtcx1rn3dr","action":"create","statement":"fb1746ac298d637fc35124b7605c7dad7298f8ccc9e31102f0694595a98c4bd2","created":{"at":"2026-12-27T01:46:57.098Z","actor":"akc"},"data":{"producer":"akc","run":"c-x0vc17s4rg1p","event":"pkgtcx1rn3dr"}}

On 2026-12-27, the uncommitted change on top of f0f8b09 passed 127 unit tests, 20 shell scripts, 44 offline benchmark checks and the 10 TMP checks on macOS. The unit and shell tests ran in parallel rather than through one `zig build test`.

In a copy of the machine's registry, `project --list` went from 38 rows to 31. The two accepted suggestions whose tasks have a recorded result showed `completed` to Lorebin, the sender.

The renumbering was simulated by changing the stored device number. It was not tested across a restart, and Linux was not tested. No agent has been measured with the new notice.

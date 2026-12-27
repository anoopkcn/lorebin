# Show that a rule continues after its first paragraph

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-27T14:35:05.757Z
- UPDATED: 2026-12-27T15:05:22.464Z
- FILES: src/interfaces/cli/browse.zig
- ACTION: {"id":"pbd3kca7gf8s","action":"create","statement":"030163e293fa39bcae8cb3a8b202d3578d42af00852e3d708f3f346fc696fe3c","created":{"at":"2026-12-27T14:35:05.757Z","actor":"akc"},"data":{}}
- SOURCE: naw86g22a59h
- ACTION: {"id":"3e6t8xmwj49b","action":"edit","statement":"13096280fcc11d18fb429fb9f00d69b236b2c9b62e82a611d9b576da2524d626","created":{"at":"2026-12-27T14:35:15.456Z","actor":"akc"},"data":{}}
- ACTION: {"id":"sb34nbhatd0d","action":"edit","statement":"09c706918cb9ce8a55268d26bcc81ec1c7d9f7bbe2e0b3b29225c04923f567b0","created":{"at":"2026-12-27T14:40:30.395Z","actor":"akc"},"data":{}}
- ACTION: {"id":"bakxjr3yx224","action":"close","statement":"09c706918cb9ce8a55268d26bcc81ec1c7d9f7bbe2e0b3b29225c04923f567b0","created":{"at":"2026-12-27T14:40:30.396Z","actor":"akc"},"data":{"claim":"c-5qhvcwca9fc3","result":"completed"}}
- ACTION: {"id":"42ref50pp8ra","action":"edit","statement":"38aba0f7a5dc57951425caafc2625533f9287f09a6bae69d8c0828efeb14c660","created":{"at":"2026-12-27T15:05:22.464Z","actor":"akc"},"data":{}}

On 2026-12-27, 'show' and 'recall --brief' printed only the first paragraph of a rule with two, and nothing said that more text followed. The skill now tells agents to follow approved rules, so an agent could miss a condition in a later paragraph.

## Resolution

'show ID' now prints the whole rule, including sections such as Recovery that it used to leave out. 'show --brief' ends with ' ...' when a rule continues.

'recall' prints its existing More context line, and sets .omitted_context, when it returns only part of a rule. That costs about 71 bytes per flagged rule. Printing whole rules in recall was rejected because they would use up the byte limit shared by all matches. The connected coverage field byte_limit_reached still reports only the byte limit.

11 of this project's 28 rules had text that 'show' left out. Notes and facts still show their first paragraph only.

'zig build test' passed on macOS with 129 unit tests, including new checks in tests/rules.sh.

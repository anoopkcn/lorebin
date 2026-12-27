# Show that a rule continues after its first paragraph

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-27T14:35:05.757Z
- UPDATED: 2026-12-27T14:35:15.456Z
- FILES: src/interfaces/cli/browse.zig
- ACTION: {"id":"pbd3kca7gf8s","action":"create","statement":"030163e293fa39bcae8cb3a8b202d3578d42af00852e3d708f3f346fc696fe3c","created":{"at":"2026-12-27T14:35:05.757Z","actor":"akc"},"data":{}}
- SOURCE: naw86g22a59h
- ACTION: {"id":"3e6t8xmwj49b","action":"edit","statement":"13096280fcc11d18fb429fb9f00d69b236b2c9b62e82a611d9b576da2524d626","created":{"at":"2026-12-27T14:35:15.456Z","actor":"akc"},"data":{}}

On 2026-12-27, 'show' and 'recall --brief' printed only the first paragraph of a rule with two, and nothing said that more text followed. The skill now tells agents to follow approved rules, so an agent could miss a condition in a later paragraph.

## Next step

Decide between printing the whole body of a rule and ending the preview with a line that names 'show ID --full'.

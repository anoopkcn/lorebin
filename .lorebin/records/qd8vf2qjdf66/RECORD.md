# Keep suggestion status separate from memory type

- TYPE: rule
- CREATED: 2026-12-20T19:28:31.680Z
- UPDATED: 2026-12-25T22:30:04.111Z
- FILES: src/Suggestion.zig, src/Registry.zig
- SUBJECT: suggestions.state
- DATA: {"incoming":"inbox","outgoing":"outbox","types":["task","note","fact","rule"]}
- ACTION: {"id":"qd8vf2qjdf66","action":"create","statement":"2bc81dcc10db21558e6ba7c4e135957c90302ecc4ab754e64ca6fa2cc20f1c2a","created":{"at":"2026-12-20T19:28:31.680Z","actor":"akc"},"data":{}}
- EXTENDS: tvd9mm3y3waj+supersedes
- ACTION: {"id":"hmn62a8pe9dj","action":"edit","statement":"aac9174e6738d202c06fe81e515ea62b19fc6825ff3c858b4c396f9a869edbf4","created":{"at":"2026-12-24T03:19:42.014Z","actor":"akc"},"data":{}}
- ACTION: {"id":"vqmwkr83pcyp","action":"edit","statement":"d39fa85daf4adb58e8a72b7fe737d7263ac84cf63af8a2dadba71d20bf012f43","created":{"at":"2026-12-25T22:30:04.111Z","actor":"akc"},"data":{}}

Use add TITLE --inbox to suggest a local memory, or add TITLE --to PROJECT --source ID --message TEXT to send it to another project. Any of the four types can be suggested. Use `list --inbox` to see open tasks and incoming suggestions together. Use `list --inbox --status pending` for pending suggestions alone and `list --outbox` for sent suggestions. A pending rule has no effect on resolution. Review and accept a rule explicitly with accept ID --type rule.

## Rationale

Keeping the message, sender name and source reference lets the recipient review a suggestion even after a temporary project disappears. The original source content stays with its project.

# Keep suggestion status separate from memory type

- TYPE: rule
- CREATED: 2026-12-20T19:28:31.680Z
- UPDATED: 2026-12-24T03:19:42.014Z
- FILES: src/Suggestion.zig, src/Registry.zig
- SUBJECT: suggestions.state
- DATA: {"incoming":"inbox","outgoing":"outbox","types":["task","note","fact","rule"]}
- ACTION: {"id":"create","action":"create","revision":"7f523d4bd0b27f0cae7cdde85768e3725fbecb6bb2a7f994dbf467a3221939fe","created":{"at":"2026-12-20T19:28:31.680Z","actor":"akc"},"data":{}}
- EXTENDS: tvd9mm3y3waj+supersedes
- ACTION: {"id":"hmn62a8pe9dj","action":"edit","revision":"d7151ae0b9b653e3af4cef17bf5f7045a4400b7c234acafb3221df943959343a","created":{"at":"2026-12-24T03:19:42.014Z","actor":"akc"},"data":{}}

Use add TITLE --inbox to suggest a local memory, or add TITLE --to PROJECT --source ID --message TEXT to send it to another project. Any of the four types can be suggested. List incoming suggestions with list --inbox and sent suggestions with list --outbox. A pending rule has no effect on resolution. Review and accept a rule explicitly with accept ID --type rule.

## Rationale

Keeping the message, sender name and source reference lets the recipient review a suggestion even after a temporary project disappears. The original source content stays with its project.

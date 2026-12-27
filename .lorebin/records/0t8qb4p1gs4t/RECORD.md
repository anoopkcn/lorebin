# Show answered suggestions only when --status asks for them

- TYPE: rule
- CREATED: 2026-12-27T15:27:01.365Z
- UPDATED: 2026-12-27T15:27:01.365Z
- TAGS: suggestions
- FILES: src/interfaces/cli/listing.zig, src/Overview.zig, src/storage/Suggestion.zig
- EXTENDS: qd8vf2qjdf66
- ACTION: {"id":"0t8qb4p1gs4t","action":"create","statement":"476c65685a5fb137ca200e32b4103198ee6ecf556189e5cafee6f7dd09e4599d","created":{"at":"2026-12-27T15:27:01.365Z","actor":"akc"},"data":{}}

Leave accepted, dismissed and withdrawn suggestions out of every list, including --all, --inbox --all and --outbox --all. 'list --status STATUS' shows only suggestions with that status in both directions. Repeat --status to combine statuses and add --inbox or --outbox to choose a direction. Keep the suggestions themselves, because an identical suggestion returns the earlier answer and the sender can still read it with 'show ID'. 'list --needs-me' still announces an answer to its sender once.

Shared hosts and clients of the same API version reject unknown fields, so a shared client asks for every status and filters the reply when --status is repeated. A host that has not been upgraded still returns answered suggestions for 'list --all'.

## Rationale

The user decided this on 2026-12-27. An accepted suggestion is already saved as a record, so listing both showed the same rule twice. A dismissed one looked like an open suggestion because rows do not show the status.

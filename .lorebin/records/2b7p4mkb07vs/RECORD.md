# Point people who type search to recall

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-26T11:04:10.447Z
- UPDATED: 2026-12-26T11:04:10.447Z
- FILES: src/interfaces/cli/application.zig
- BASED-ON: y2t4pfkms7mv
- ACTION: {"id":"2b7p4mkb07vs","action":"create","statement":"b5432c6875711c2831b06defef6e2819639ccc9174fc7426da28ad9c2cae673b","created":{"at":"2026-12-26T11:04:10.447Z","actor":"akc"},"data":{}}

Claude Opus 5.6 tried 'lorebin search' in 8 of its 76 benchmark trials on 2026-12-26. Lorebin only answers that the command is unknown and points to the full help. Naming recall would save the agent a step.

## Next step

Add a hint for search beside the hints for report, draft, link and unlink, then test it in tests/cli.sh.

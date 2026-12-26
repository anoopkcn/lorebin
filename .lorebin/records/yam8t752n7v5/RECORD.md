# An agent read the saving instruction but saved nothing until the user asked

- TYPE: note
- CREATED: 2026-12-26T10:18:45.230Z
- UPDATED: 2026-12-26T10:29:03.931Z
- FILES: skills/lorebin/guide.md
- CONTEXT: model=claude-opus-5-6
- ACTION: {"id":"yam8t752n7v5","action":"create","statement":"2cc11632b8ef9f804b1d4343a165e811ee7588a00ebe5b1d5ee952261bc8e192","created":{"at":"2026-12-26T10:18:45.230Z","actor":"akc"},"data":{}}
- PROMPTS: rcvvdh4q8c0k
- ACTION: {"id":"ze30vdrhemq3","action":"edit","statement":"c6c172e932f64a70a29d47bd9f7cec654318cda3800c5fb6d15570bf3306f150","created":{"at":"2026-12-26T10:29:03.931Z","actor":"akc"},"data":{}}

During the 2026-12-26 work that removed `report`, `draft`, `link` and `unlink`, the agent printed the guide before it started building. The guide says to save new, useful information without waiting for a reminder when authorized. The agent claimed no task and saved no findings. It listed the follow-ups in its replies and asked for permission instead.

The break in the TMP check affected a connected project. The agent offered several times to edit that repository, but sent a suggestion only after the user asked about one. The guide does not mention connected projects or `add --to`.

This is one session with one model, so it does not show how often this happens.

## Evidence

The session transcript shows the guide's saving instruction printed before implementation began, and no record or suggestion before the user approved one.

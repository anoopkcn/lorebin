# Keep coordination state separate from Lorebin's search cache

- TYPE: fact
- CREATED: 2026-12-18T19:32:24.307Z
- UPDATED: 2026-12-25T22:30:04.038Z
- FILES: src/State.zig, src/coordination.zig, src/share.zig, tests/coordination.sh
- BASED-ON: jzn7581t6yg4, xjp3apwbamqh
- ACTION: {"id":"04dh4v37wf10","action":"create","statement":"2a8cc3bb663871e75c78a3cb4064b5cf4cd8d9c4e9246155449853200eebcff7","created":{"at":"2026-12-18T19:32:24.307Z"},"data":{}}
- ACTION: {"id":"n9rhngm13hwn","action":"edit","statement":"ef036e1894c611ea677534ee015627c100705031014f7af40d5e78fad9be2ecf","created":{"at":"2026-12-25T22:30:04.038Z","actor":"akc"},"data":{}}

The search index is disposable. Back up .lorebin/state along with the records. The same operations enforce work leases locally and through an optional host. Use the claim ID from `lorebin claim TASK` to renew or release the claim, report a check or finish the work. Use an SSH tunnel or an HTTPS proxy for other machines. Shared grants cover an entire project.

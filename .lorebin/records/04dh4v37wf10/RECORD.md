# Keep coordination state separate from Lorebin's search cache

- TYPE: finding
- CREATED: 2026-12-18T19:32:24.307Z
- UPDATED: 2026-12-18T19:32:24.307Z
- FILES: src/State.zig, src/coordination.zig, src/share.zig, tests/coordination.sh
- BASED-ON: jzn7581t6yg4, xjp3apwbamqh

The search index is disposable. Back up .lorebin/state along with the records. The same operations enforce work leases locally and through an optional host. Work claim returns an attempt ID for renew, report, release and finish. Use an SSH tunnel or an HTTPS proxy for other machines. Shared grants cover an entire project.

# Keep a replaced rule or fact replaced after its successor is removed

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-26T10:33:44.180Z
- UPDATED: 2026-12-26T10:48:47.065Z
- FILES: src/storage/Records.zig, tests/temporal.sh
- SOURCE: pke6q2bn4tbt
- ACTION: {"id":"2zaqczc6yf7e","action":"create","statement":"c5331de4399c2a65449cb116e85681864a267d1a07196cc479256f20e96f5d8a","created":{"at":"2026-12-26T10:33:44.180Z","actor":"akc"},"data":{}}
- ACTION: {"id":"g5xgdc0ybpwh","action":"edit","statement":"2bd47338bdb51160a341f5371dcc6ec6f807268a2d023258043b5fa52bd7c0f5","created":{"at":"2026-12-26T10:48:47.065Z","actor":"akc"},"data":{}}
- ACTION: {"id":"je9dc07hxh49","action":"close","statement":"2bd47338bdb51160a341f5371dcc6ec6f807268a2d023258043b5fa52bd7c0f5","created":{"at":"2026-12-26T10:48:47.065Z","actor":"akc"},"data":{"claim":"c-1wjxxf1enf4j","result":"completed"}}

On 2026-12-26, removing a rule that superseded another made the older rule apply again. `resolve` returned the old value with status `resolved`. A superseded fact also lost its replaced state. Lorebin 0.20.2 and the current build behave the same way in a standalone project. A shared host was not tested.

TMP 0.2.0 says removal cannot reverse an accepted replacement, and that a missing successor cannot revive its predecessor. The 0.1.0 draft already had the second requirement.

To reproduce, add a rule with `--subject s.two --data '{"n":1}'`, add another with the same subject, `--data '{"n":2}'` and `--supersedes OLD`, remove the second and run `lorebin resolve s.two`.

Withdrawing the new rule behaves correctly. `resolve` then reports `withdrawn`.


# Teach the guide to send follow-ups to connected projects

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-26T10:18:45.244Z
- UPDATED: 2026-12-26T10:21:52.656Z
- FILES: skills/lorebin/guide.md
- PRODUCES: yam8t752n7v5
- ACTION: {"id":"rcvvdh4q8c0k","action":"create","statement":"0d3a199886187dd7a903ac773f225578a9febd48db171d0cbb7b08b19d289457","created":{"at":"2026-12-26T10:18:45.244Z","actor":"akc"},"data":{}}
- ACTION: {"id":"38c1v4895m9m","action":"edit","statement":"e3ce49843076bff3821640b277f866c921b18c6b6e1e12defc8ffa704539e27e","created":{"at":"2026-12-26T10:21:52.656Z","actor":"akc"},"data":{}}
- ACTION: {"id":"4ea58e84ncs6","action":"close","statement":"e3ce49843076bff3821640b277f866c921b18c6b6e1e12defc8ffa704539e27e","created":{"at":"2026-12-26T10:21:52.656Z","actor":"akc"},"data":{"claim":"c-wjfzs3ejcnxt","result":"completed"}}

The guide does not tell agents what to do when a change affects a connected project. Commit 82d1dd3 removed the last mention of connected projects and of `add --to` when it rewrote the guide.

Tell agents to check `project --connections` when a change breaks or informs another project, and to send a suggestion there with `add --to PROJECT --source ID`. A suggestion waits for the recipient to accept it.

Also clarify "When authorized" in the Memory section. State what counts as permission to save, so that agents do not ask again for each record.


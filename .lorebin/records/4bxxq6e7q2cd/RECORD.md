# Tell the sender once when a suggestion is dismissed or its task is finished

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-27T14:57:32.305Z
- UPDATED: 2026-12-27T15:05:22.366Z
- SOURCE: teryt9f06jw6
- SENDER: lorebin
- SUGGESTION: s-7br94w816gsk
- TAGS: connections
- ACTION: {"id":"4bxxq6e7q2cd","action":"create","statement":"4c35d74d52266e7c6e3df39c28bd3705db7fc07e367b36778cd7cfe65f656f51","created":{"at":"2026-12-27T14:57:32.305Z","actor":"akc"},"source":{"project_id":"p-v7kbfb0561rgjj0a","name":"lorebin","record_id":"teryt9f06jw6"},"data":{"suggestion":"s-7br94w816gsk"}}
- ACTION: {"id":"9ff2nnyda069","action":"edit","statement":"f1fce183af57464788eb726147f50672822b834bb95dd6594e985e4809946c38","created":{"at":"2026-12-27T15:00:56.324Z","actor":"akc"},"data":{}}
- ACTION: {"id":"yrbv818s3sts","action":"close","statement":"f1fce183af57464788eb726147f50672822b834bb95dd6594e985e4809946c38","created":{"at":"2026-12-27T15:00:56.324Z","actor":"akc"},"data":{"claim":"c-5dfrtqhmmf3f","result":"completed"}}
- ACTION: {"id":"jq31tw218j8s","action":"edit","statement":"1296782ba1277d9b5027e6438303ad0e81e1e8b194b1cf26d8717fda63b402fa","created":{"at":"2026-12-27T15:05:22.366Z","actor":"akc"},"data":{}}

A sender sees the reason for a dismissal or the outcome of a task only by opening the suggestion. On 2026-12-27 lorebin.nvim dismissed s-z1y0twvyaseq with a useful reason, and nothing in Lorebin pointed to it.

Showing the answer once needs a saved mark for what each project has seen. Two choices need approval:

- Whether `show ID` sets the mark, which makes a read command write, or a separate command does.
- How to store it. The registry has no upgrade path and rejects any schema version other than 9, so a new table needs either a migration or lazy creation.

## Resolution

The sender now hears once when a suggestion is dismissed or the task it became is finished.

'list --needs-me' shows the sent suggestion with the dismissal reason or the outcome, and the session notice counts it. In JSON its action is 'read'. Reading it with 'show ID', in the short, brief, full or JSON form, removes it from both. Accepted notes, facts and rules are not announced.

The user chose 'show ID' as the way to mark an answer as seen. The mark is a setting in the sending checkout's own .lorebin/state database, so the registry format is unchanged. An event in the registry was rejected because every existing version stops with CorruptIndex on an event name it does not know.

Read-only mode and write limits leave the mark alone. Another checkout of the same project announces the answer again. A task that is reopened and finished a second time is not announced again. The outcome of a task needs an enabled connection, but a dismissal does not. Shared projects with a host are not covered.

After the upgrade, every old answer counts as new until it is read. This project had 4.

'zig build test' passed on macOS with 129 unit tests, including new checks in tests/suggestions.sh.

# Tell both projects when a cross-project suggestion needs them

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-27T01:37:32.333Z
- UPDATED: 2026-12-27T01:47:02.237Z
- TAGS: connections
- FILES: src/Overview.zig, src/storage/Registry.zig, src/interfaces/cli/skill.zig
- ACTION: {"id":"teryt9f06jw6","action":"create","statement":"5e681242c539d93d05263d3c4c2fb3a84b7a539aebd8dd1eb43c94d7f8c7bfdd","created":{"at":"2026-12-27T01:37:32.333Z","actor":"akc"},"data":{}}
- ACTION: {"id":"efvq4zf6cnk1","action":"edit","statement":"3c105e2c8e6d0bbab7500a98fded9d222732b6796f109d83b9474a029757d793","created":{"at":"2026-12-27T01:37:40.489Z","actor":"akc"},"data":{}}
- SOURCE: gjw8p9vkbqhm
- ACTION: {"id":"rr16dr4cqc2c","action":"edit","statement":"04a1528cad32eb2d96aa9cd707ab1e8d04e7536ebdc10997b5041de1e036ea2c","created":{"at":"2026-12-27T01:37:40.512Z","actor":"akc"},"data":{}}
- ACTION: {"id":"a7rnpcyvef2t","action":"edit","statement":"9797ac67875f9993c1fe51a19ff7a2a0eeb179cc66c159da82fdce66f78a3b37","created":{"at":"2026-12-27T01:46:57.158Z","actor":"akc"},"data":{}}
- ACTION: {"id":"4j5fd183azn9","action":"close","statement":"9797ac67875f9993c1fe51a19ff7a2a0eeb179cc66c159da82fdce66f78a3b37","created":{"at":"2026-12-27T01:46:57.159Z","actor":"akc"},"data":{"claim":"c-x0vc17s4rg1p","result":"completed"}}
- ACTION: {"id":"p80r2rwf47md","action":"edit","statement":"7eade7ca5ab3d5677f5b331c14db06efcfebff0f0f3261b22abb18ccdfdf8134","created":{"at":"2026-12-27T01:47:02.237Z","actor":"akc"},"data":{}}

Suggestions between connected projects work, but neither side learns that the other is waiting.

## Findings

Tested on 2026-12-27 with Lorebin 0.22.1 in two disposable projects on macOS.

- When the recipient ran `review ID --request`, the sender's `list` and `list --needs-me` stayed empty. The request appeared only in `show ID`.
- After `accept`, the sender's default outbox dropped the suggestion. When the recipient finished the accepted task, nothing in the sender's project showed it.
- The session hook prints the same text whether or not suggestions are waiting.
- Connections, preferred checkouts and search scopes are keyed to a stamp that includes the volume's device number. Changing that number in a copy of the registry removed the connection, and `add --to` failed with a message to connect again.

The machine's registry held 5 suggestions between projects. Lorebin sent all of them and received none. It also listed 7 of its real checkouts twice, under device numbers 16777234 and 16777230.

## Resolution

- `list --needs-me` shows a sent suggestion while the recipient's request is unanswered. JSON gives `action` as `reply` and the request in `reason`.
- `show SUGGESTION` and `list --outbox --json` give the sender an `outcome` of `open`, `completed`, `cancelled` or `unknown` for an accepted task. The value is read from the recipient's checkout. It is null when the projects are not connected or the record cannot be read.
- The session hook counts suggestions waiting for a review or a reply in a standalone project. It leaves out titles, because text from another project would enter the agent's context.
- When only the device number of a checkout's stamp changes, the new stamp takes over its connections, preference and search scope. Other checkouts resolve before anyone visits them. `project --list` shows each directory once.

A joined or hosted project gets no counts in the hook. Dismissals and finished tasks still wait for the sender to look.

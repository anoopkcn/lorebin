# The task tree showed all 149 tasks and six shared prerequisites

- TYPE: note
- CREATED: 2027-01-02T09:48:58.753Z
- UPDATED: 2027-01-02T09:48:58.753Z
- FILES: src/search/TaskTree.zig, src/interfaces/cli/browse.zig, tests/relations.sh
- REVISITS: rqe15vm049cn
- COMMAND: zig build test --summary all
- ACTION: {"id":"kk0dqmcc05y9","action":"create","statement":"a7df9d2dc2740a043630195e33a2c618388b69f21b13a7e0bc84120604c67ca6","created":{"at":"2027-01-02T09:48:58.753Z","actor":"akc"},"data":{"command":"zig build test --summary all"}}

In this checkout, tree --all showed 155 rows. Six were repeat references marked ↩. Sorting the IDs from tree --all --quiet and list --type task --all --quiet gave identical lists of 149 tasks. The hierarchy follows requires links from a goal to its prerequisites. Completed tasks are hidden by default. A cancelled prerequisite or one with an unknown outcome still blocks its parent.

With a memory ID, tree follows the same links as show ID --trace. Branch labels read from parent to child, so the same link reads implements from a task and implemented by from a rule. The two commands produced identical text and JSON for 9vfh. All 131 Zig tests and 23 shell suites passed.

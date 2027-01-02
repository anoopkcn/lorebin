# A shared prerequisite can appear above the branch that expands it

- TYPE: note
- CREATED: 2027-01-02T10:06:41.777Z
- UPDATED: 2027-01-02T10:06:41.777Z
- FILES: src/search/TaskTree.zig, src/interfaces/cli/browse.zig, src/interfaces/cli/Output.zig
- REVISITS: kk0dqmcc05y9
- COMMAND: zig build test --summary all
- ACTION: {"id":"mp5v6dnd6a99","action":"create","statement":"50a64a21fefebe6bc0d0ebd103a6f6bb56fd802e974631b644843461ffdb86c5","created":{"at":"2027-01-02T10:06:41.777Z","actor":"akc"},"data":{"command":"zig build test --summary all"}}

The task search visits each depth in turn, but the terminal prints each branch in full. A deeper reference under one goal can print before the shorter path under another goal. The renderer uses the repeated flag from the search to decide which rows to dim. Each ID keeps its usual highlight. Without color, the repeated rows use [shared task].

Across 120 terminal renders from 32 to 120 columns, the IDs and connectors matched the previous build. Repeated titles and slugs stayed dim across line breaks. All 24 JSON and quiet outputs matched byte for byte on the same records. All 35 build and test steps passed.

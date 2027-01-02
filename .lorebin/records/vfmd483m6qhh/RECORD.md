# Wrapped tree rows keep the line to each visible child

- TYPE: note
- CREATED: 2027-01-02T09:57:42.623Z
- UPDATED: 2027-01-02T09:57:42.623Z
- FILES: src/interfaces/cli/browse.zig, src/interfaces/cli/Output.zig, tests/relations.sh
- REVISITS: kk0dqmcc05y9
- COMMAND: zig build test --summary all
- ACTION: {"id":"vfmd483m6qhh","action":"create","statement":"4b007be8182753b9ed6a85c0debe89c22d81560ec7dceb3f59e212aa14745f2d","created":{"at":"2027-01-02T09:57:42.623Z","actor":"akc"},"data":{"command":"zig build test --summary all"}}

At 97 columns a parent slug wrapped onto a line with a blank left margin. The renderer knew about later siblings but did not check whether the row had visible children. It now draws the child line through wrapped titles, slugs and status fields. All rows use the same branch width for the visible depth. At 32 and 40 columns the full task tree also needed wrapping for closed tasks with an unknown outcome.

With color on and off, tree --all in this checkout fit each of seven terminal widths from 32 to 120 columns. All 35 build and test steps passed.

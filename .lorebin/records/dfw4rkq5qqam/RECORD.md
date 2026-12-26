# The Neovim plugin rejects JSON version 3 and still calls four removed commands

- TYPE: note
- CREATED: 2026-12-26T10:39:53.813Z
- UPDATED: 2026-12-26T10:39:53.813Z
- PROMPTS: 7wjhjcdk8hgq
- CONTEXT: lorebin.nvim=ab83fb9
- ACTION: {"id":"dfw4rkq5qqam","action":"create","statement":"79a1de4a95d078ec03d8a2ef2d2ab785e837481b1c8e47473e10125c90fa0755","created":{"at":"2026-12-26T10:39:53.813Z","actor":"akc"},"data":{}}

On 2026-12-26 the plugin at commit `ab83fb9` was run headless in Neovim 0.13.0 with Lorebin 0.20.2 and with commit `9437233`. Commands such as `link` and `add` failed on both with "Unsupported Lorebin JSON response. Check the CLI version." `lua/lorebin/cli.lua` accepts only JSON version 2. Release 0.20.0 used version 2, and commit c335c7d raised it to 3 after that release.

The plugin also has its own handling for `link`, `unlink`, `report` and `draft`, which commits 0dbeaab, 21f8a17 and 8282260 removed. With the current build, `report` and `draft` show the replacement command.

The plugin checks the exact JSON version, so a client like this fails with a clear message when the version changes and misreads renamed fields when it does not.

# Lorebin passes the TMP 0.2.0 check at the pinned commit

- TYPE: note
- CREATED: 2026-12-26T10:34:12.355Z
- UPDATED: 2026-12-26T10:34:12.355Z
- FILES: .github/workflows/tmp.yml
- CONTEXT: tmp=0.2.0
- COMMAND: node --test implementations/check-lorebin.cjs
- CLAIM: c-jm4wx1xek8nz
- PRODUCER: akc
- RUN: c-jm4wx1xek8nz
- EVENT: sz8967x61f7p
- CHECK: passed
- SOURCE: mbgrtcfyk8bm@4b9f5171002709e86442930cb9e82afbad098618f757542a802b67751abd19a8
- ACTION: {"id":"sz8967x61f7p","action":"create","statement":"8c36ec8c6907fb1fa222509ae977b9eb1eb1fa506d7b9677bacdac3576fabab7","created":{"at":"2026-12-26T10:34:12.355Z","actor":"akc"},"data":{"command":"node --test implementations/check-lorebin.cjs","producer":"akc","run":"c-jm4wx1xek8nz","event":"sz8967x61f7p"}}

On 2026-12-26 the unmodified check from TMP commit `f620776` passed 10 of 10 tests against the CLI built from `116a1ff` on macOS. Commit 3df6905 moves the pin and does not change the CLI.

Separate probes of the 0.2.0 text on condition matching, obsolete base rules, prerequisite cycles, withdrawn successors and competing successors gave the required results. Removing a successor did not. Task 2zaqczc6yf7e covers that.

The Lorebin workflow has not run on GitHub with the new pin because the commit is not pushed.

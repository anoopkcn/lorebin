# The CLI names recall when someone types search

- TYPE: note
- CREATED: 2026-12-27T01:18:01.610Z
- UPDATED: 2026-12-27T01:22:53.100Z
- CLAIM: c-7x14m533s5jk
- PRODUCER: akc
- RUN: c-7x14m533s5jk
- EVENT: x2fejnpeqnkr
- CHECK: passed
- SOURCE: 2b7p4mkb07vs@bd1846cff9f6365b71b778664fe6280d86f682f2ec710568abfbb98ad9a59fbe
- ACTION: {"id":"x2fejnpeqnkr","action":"create","statement":"bd05e86ea08c15b52994f3968b06ccd4ced0d92021248d497f1a5930097dcfdb","created":{"at":"2026-12-27T01:18:01.610Z","actor":"akc"},"data":{"producer":"akc","run":"c-7x14m533s5jk","event":"x2fejnpeqnkr"}}
- ACTION: {"id":"qc7txeayvhgc","action":"edit","statement":"cab6871440c73af77e839a4780674a21a7664a8aa85b2375b09f3df288a64b2a","created":{"at":"2026-12-27T01:22:53.100Z","actor":"akc"},"data":{}}

Both 'lorebin search QUERY' and 'lorebin search --help' now exit with code 2 and name 'lorebin recall QUERY'. The JSON error carries the same message. The unit tests and 19 shell suites passed on macOS. No agent benchmark has measured whether the hint saves a step.

## Correction

On 2026-12-27 I reread the saved trials in benchmark/runs/command-changes-2026-12-26. Opus tried search in 12 of 76 trials, not 8. The earlier count probably missed the four that put --read-only first. The benchmark rejects search before Lorebin runs, so a rerun cannot show the effect of this hint. Every attempt was the first Lorebin command after the guide, and the next one was always recall. GPT never tried search.

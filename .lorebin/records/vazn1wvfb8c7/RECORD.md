# A line break in a name causes a false warning

- TYPE: note
- CREATED: 2026-12-25T23:33:53.505Z
- UPDATED: 2026-12-25T23:33:53.505Z
- CLAIM: c-7sqw7r62976p
- PRODUCER: verify-v021-warnings
- RUN: c-7sqw7r62976p
- EVENT: vazn1wvfb8c7
- SOURCE: t3wdfe867sas@2dcb8583289318094766fbba19b6fca43b1cdf0783d302a7a05619ec5fa2ce42
- CHECK: failed
- ACTION: {"id":"vazn1wvfb8c7","action":"create","statement":"18a2ee9eb8303f1034d2ad4d63d145b6d29adf0c4e9bfe8c1a15dbb050041fc6","created":{"at":"2026-12-25T23:33:53.505Z","actor":"verify-v021-warnings"},"data":{"producer":"verify-v021-warnings","run":"c-7sqw7r62976p","event":"vazn1wvfb8c7"}}

Commit `40706f311af4b4a7dbad5ca2b7e15a0dea302b75` adds a false warning for an exact answer when a single Markdown line break splits a name. In `src/search/recall_query.zig:291`, `mentionsTarget` treats each newline as a sentence boundary.

Create a project with 51 unrelated facts and one fact titled "Catalog snapshot" containing "Use the nightly export command to save the catalog snapshot as JSON\nLines." Replace `\n` with a single newline. Run `lorebin recall --local "Can I export the catalog snapshot as JSON Lines?"` with and without `--expand`. Both binaries return the same sole record with no unmatched words. Only the candidate warns in text and JSON. Replace the newline with a space and neither warns. Keep the two words together across soft line breaks while preserving real sentence boundaries. Add a regression test for the wrapped answer.

`zig build -Doptimize=ReleaseSafe`, `zig build test` (124/124) and `node --test benchmark/offline/*.test.cjs` (32/32) passed. Against 0.20.2, `node benchmark/offline/warnings.cjs --baseline "$BASELINE"` improved detection from 0/6 to 6/6 on the open pairs with 0/6 false warnings in both versions. All 44 comparisons preserved IDs and text and JSON evidence. I left the new reserved pairs unscored.

`node benchmark/offline/run.cjs --only weak,typed --baseline "$BASELINE"` improved detection from 7/10 to 9/10 for unanswered Lorebin questions. Existing invented projects stayed at 6/6 open and 1/4 held. False warnings stayed at 5/71 open and 4/49 held. All 220 linked and expanded result lists kept the same ordered IDs.

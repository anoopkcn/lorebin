# Make engineering memory the main Lorebin workflow

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-17T02:27:32.625Z
- UPDATED: 2026-12-17T02:59:30.006Z
- FILES: src/main.zig, src/help.zig
- FILES: src/memory.zig
- FILES: src/evidence.zig
- FILES: src/index.zig
- FILES: src/retrieval.zig
- FILES: src/why.zig
- FILES: skills/lorebin/SKILL.md
- FILES: README.md
- FILES: website/index.html
- FILES: website/docs/index.html
- FILES: tests/memory.sh
- FILES: tests/ranking.sh
- SOURCE: xe0zajcrjhq0
- SOURCE: 5xpmwj1cvntr
- SOURCE: d56ry9n1tp2d
- VERIFIED: 2026-12-17

Help fresh agents recall applicable findings, keep past observations when guidance changes and resume unfinished investigations. Preserve existing project records and command compatibility.

## Findings

A replacement can hide a measurement in an older recommendation. Saving the measurement in a finding and citing it from each decision preserves its lifetime. For older mixed records, text recall can also quote the historical passage and identify its replacements. A change to a numeric setting exposed a separate gap in identifier lookup. The file contained no identifier, so change review now checks explicit file associations and labels the connection.

## Resolution

The main help and agent guide center on recall, remember, show, resume, verify and review. Findings use notes and unfinished work uses tasks. Existing commands remain available through `help --all`. This branch adds `verify` to the main workflow while preserving the original `show` views. Inspection never refreshes verification. Only record a check after running it.

Recall is local to the checkout. It distinguishes an empty index from a search with no hits and reports omitted records and context. It separates checks on recorded conditions from decision conflicts and replacements. Agents must still judge whether a finding applies and whether a proposal has been approved.

## Verification

On macOS arm64, `zig build`, `zig build test --summary all`, `zig build ranking`, `sh tests/smoke.sh zig-out/bin/lorebin`, Zig formatting and Git whitespace checks passed. All 45 unit tests and seven CLI scripts passed. The memory script covers two checkouts, unchanged, unknown and changed conditions, competing replacements, handoffs, file associations and read-only review. I also ran the README example in a temporary project and checked the homepage and documentation in headless Chrome at 320, 390, 768 and 1280 pixels.

Default recall found 18 of 20 designated records and returned no records on both negative queries. The two misses also ranked fourth in ordinary search. These fixed cases measure retrieval, not whether fresh agents use the evidence correctly. The local diff exceeded the identifier and candidate scan limits. I reviewed the changed paths separately. No fresh model trials or other operating systems were tested.

## Verification conditions (2026-12-17T02:59:30.006Z)

- Observed platform: aarch64-macos
- Observed commit: 63e1489bc022c339a546b6c9fe6dfebaa6d421de
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied input: src/memory.zig
- Supplied input: src/main.zig
- Supplied input: src/why.zig
- Supplied input: src/retrieval.zig
- Supplied input: src/evidence.zig
- Supplied input: tests/memory.sh
- Supplied input: tests/ranking.sh

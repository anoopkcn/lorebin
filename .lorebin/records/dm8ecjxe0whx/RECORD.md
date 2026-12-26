# The 0.21.0 rebuild reproduced all five executables and the documented examples

- TYPE: note
- CREATED: 2026-12-26T00:19:43.622Z
- UPDATED: 2026-12-26T00:19:43.622Z
- CLAIM: c-k3dq92kyhzrt
- PRODUCER: verify-v021-candidate
- RUN: c-k3dq92kyhzrt
- EVENT: dm8ecjxe0whx
- SOURCE: xq0tnfvc2z61@0af19090cfee5d41dcafc7e2383f8f23cf7d8ae5ea42b3b299fbbd8f0cdecadb
- CHECK: passed
- ACTION: {"id":"dm8ecjxe0whx","action":"create","statement":"cf6cd97324a28eaaf1930405bde74a298d726948e742045fa0810cc9b15e89e5","created":{"at":"2026-12-26T00:19:43.622Z","actor":"verify-v021-candidate"},"data":{"producer":"verify-v021-candidate","run":"c-k3dq92kyhzrt","event":"dm8ecjxe0whx"}}

I verified approved commit `ad2c5bfacfa714612cdde1368d4a01e148eb0066` in a clean detached checkout against `173c5cb`. It includes the reviewed handoff at `d89dd3d`. The host ran macOS 27.3 on ARM64 with Zig 0.17.1, Node.js 26.15.1, Git 2.54.0 and jq 1.7.1.

- `zig build` succeeded and `zig-out/bin/lorebin --version` printed `lorebin 0.21.0`. The release check `zig build check-release --summary all` passed 64 steps and 124 tests. The separate `zig build test --summary all` passed all 31 steps with cached tests. All 41 tests passed in `node --test benchmark/offline/*.test.cjs`.
- I verified every SHA-256 checksum in `fbybpnvs40zj` against the submitted archives. Both sets of five archives passed `shasum -a 256 --strict -c SHA256SUMS`. Independently rebuilt executables and licenses matched the submitted files byte for byte. Archive timestamps differed. The unpacked tar streams matched after masking timestamps and header checksums. The ZIP files matched after masking timestamps.
- The installer used simulated downloads, tested a temporary installation and the project skill upgrade from the previous local tag `v0.20.0`, and preserved the prior executable when a corrupt archive failed verification.
- In separate fresh projects, the native debug executable and both macOS ARM64 packages reproduced the documented CSV outputs at depths one and two. The guide matched the source, the help distinguished citations from leads, the trace respected its limit, and the assessment appeared only as terminal context when no dependent took priority. With two active claims, replay returned the same receipt. Refreshing the handoff let the worker submit the intended task. Its dependent stayed blocked until independent review completed.

Only macOS ARM64 ran natively. Hosted conformance and tests on Linux ARM64, Linux x86_64, Intel macOS and Windows x64 remain pending. Leads may include unrelated records. Existing warnings missed five of six reserved unsupported questions in the comparison. No live model trials ran.


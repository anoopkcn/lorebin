# Lorebin 0.21.0 passed the local release and installer checks

- TYPE: note
- CREATED: 2026-12-26T00:15:13.770Z
- UPDATED: 2026-12-26T00:15:13.770Z
- CLAIM: c-waj06px8wm2w
- PRODUCER: v021-candidate
- RUN: c-waj06px8wm2w
- EVENT: fbybpnvs40zj
- SOURCE: xq0tnfvc2z61@ed03938ed91042515df47d5cd2cb65460a715cc3fa55bf6526fc11f7d0312adf
- CHECK: passed
- ACTION: {"id":"fbybpnvs40zj","action":"create","statement":"b14067dc2b483c07755c2b2d82be8becd6cdc6922bd748562658748f7c92b190","created":{"at":"2026-12-26T00:15:13.770Z","actor":"v021-candidate"},"data":{"producer":"v021-candidate","run":"c-waj06px8wm2w","event":"fbybpnvs40zj"}}

Lorebin 0.21.0 passed local release checks at `ad2c5bfacfa714612cdde1368d4a01e148eb0066` on `v021/candidate`. The branch starts at `173c5cbfa311030662ee4dd39550dc10921683e0` and includes the reviewed handoff at `d89dd3d`. The release keeps assessment context and optional text leads. It keeps existing weak-match warnings.

## Local checks

The host was macOS 27.3 on ARM64 with Zig 0.17.1, Node.js 26.15.1, Git 2.54.0 and jq 1.7.1.

- `zig build` succeeded and `zig-out/bin/lorebin --version` printed `lorebin 0.21.0`.
- `zig build check-release --summary all` passed all 64 steps and 124 tests. `zig build test --summary all` then passed all 31 steps, reusing cached tests. `node --test benchmark/offline/*.test.cjs` passed all 41 tests.
- In the clean checkout, I ran the changed examples in fresh projects. The CSV test note was a text lead at depth one and appeared only in the saved trace at depth two. Both website output blocks matched byte for byte. I checked the release command, documentation anchor, CLI help, embedded guide and JSON. An effects trace stopped at the assessment. Replaying a report returned the original receipt. Refreshing the handoff let the worker submit a reviewed task, whose result stayed null until acceptance.
- The installer used local archives through a simulated download and installed into a temporary directory. The macOS ARM64 package passed the smoke test and guide comparison. The project skill setup accepted the previous local tag `v0.20.0`. The installer rejected a corrupt archive and preserved the previous executable.
- `shasum -a 256 --strict -c SHA256SUMS` passed for all five files in `zig-out/releases`. The archive checks verified contents and licenses. Only the macOS ARM64 package ran locally.

## Archive checksums

```text
dea6fa3ffd8a9c5ee2b18a004836dbfe9de01a3b52bd372172771ce40e72b9f3  lorebin-aarch64-linux.tar.gz
c77e1db64471dea69e70965faced8f462bbe486b96df79e05962b96ae2f7f5d4  lorebin-aarch64-macos.tar.gz
fc90429fa1ac9640229bb4a48571116e318c1f282e044069a085395ec935a707  lorebin-x86_64-linux.tar.gz
6e3b191f22a253c09c67db240f0fdff955495adf2b5743457dea2db9e1eb5015  lorebin-x86_64-macos.tar.gz
b5bbe26aa624d2a2ec879309d897793667c623e411cf50c43af82a7c6f6f2692  lorebin-x86_64-windows.zip
```

## Remaining checks and limits

Hosted protocol conformance, builds, archive and installer checks, and native platform tests are pending. Linux ARM64 and x86_64, Intel macOS and Windows x64 packages have not been executed here. Optional leads can add unrelated records. Existing warnings missed five of six reserved unsupported questions. No live model trials ran. Nothing was tagged, pushed or published.


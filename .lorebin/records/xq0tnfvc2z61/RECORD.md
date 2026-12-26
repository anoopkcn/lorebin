# 0.21.0 - Document and verify the release candidate locally

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-25T23:06:30.326Z
- UPDATED: 2026-12-26T00:19:51.414Z
- CHECK: required
- REVIEW: both
- SLUG: v021-candidate
- TAGS: v0.21.0, roadmap
- FILES: build.zig.zon, tests/release.sh, website/docs/index.html
- SOURCE: 2rf3qypca95x
- SOURCE: qsd3xf4t7zpz
- SOURCE: kw81f1rza0cv
- SOURCE: nccdgsvhm2pc
- REQUIRES: 4xn6c7473ebg
- REQUIRES: xbg33wpcq4j9
- ACTION: {"id":"xq0tnfvc2z61","action":"create","statement":"6fc063b436235d99e8771a8110c5a6b0942b848ccc33dcb83c6ab8b43be9c308","created":{"at":"2026-12-25T23:06:30.326Z","actor":"akc"},"data":{}}
- ACTION: {"id":"c5chcmrd76da","action":"edit","statement":"80c25e38d7f9400fcbc697f146f94a6254e25994903aa9471fe50fc4f4c1f80d","created":{"at":"2026-12-26T00:15:21.887Z","actor":"v021-candidate"},"data":{}}
- ACTION: {"id":"a44vm9v9bpsa","action":"submit","statement":"80c25e38d7f9400fcbc697f146f94a6254e25994903aa9471fe50fc4f4c1f80d","created":{"at":"2026-12-26T00:15:21.887Z","actor":"v021-candidate"},"data":{"claim":"c-waj06px8wm2w","commit":"ad2c5bfacfa714612cdde1368d4a01e148eb0066","check":"fbybpnvs40zj@403e620347d279d46b692e9700590a5c9049e96e8caa40247dca06486f3fff56"}}
- ACTION: {"id":"zbf87zdtgd4r","action":"approve","statement":"80c25e38d7f9400fcbc697f146f94a6254e25994903aa9471fe50fc4f4c1f80d","created":{"at":"2026-12-26T00:16:10.688Z","actor":"akc"},"data":{"submission":"a44vm9v9bpsa"}}
- ACTION: {"id":"8xtz15a9dd7h","action":"review_passed","statement":"80c25e38d7f9400fcbc697f146f94a6254e25994903aa9471fe50fc4f4c1f80d","created":{"at":"2026-12-26T00:19:51.414Z","actor":"verify-v021-candidate"},"data":{"claim":"c-k3dq92kyhzrt","result":"completed","commit":"ad2c5bfacfa714612cdde1368d4a01e148eb0066","check":"dm8ecjxe0whx@604ea44425f81c6f85d5659c036d551e5ea2c76d2cbdfcc19586554b54f34808","submission":"a44vm9v9bpsa","message":"Independent review passed for Lorebin 0.21.0. All five packaged executables matched the fresh build, and the installer and documented examples passed on macOS ARM64. Hosted and remaining platform checks are pending."}}

## Objective

Prepare a locally verified 0.21.0 release candidate. Stop before tagging, pushing or publishing.

## Acceptance criteria

- Set the version in `build.zig.zon` and write `releases/v0.21.0.md`. Document only the behavior selected for release. Explain how readers can distinguish a lead from a saved relationship and a submission from a completed task.

- Run the changed examples in a clean checkout. Check CLI help, the bundled guide, documentation and JSON against the same binary. Use actual command output in the website examples.

- Record the commit, tool versions, five archive checksums and installer results. Distinguish locally executed tests from packages built for other platforms. List pending hosted checks and any remaining release risks.

## Checks

Run `zig build`, `zig-out/bin/lorebin --version`, `zig build test`, `node --test benchmark/offline/*.test.cjs` and `zig build check-release`. Verify that the version is 0.21.0 and each archive matches `SHA256SUMS`.

## Progress

The local 0.21.0 candidate passed the release, installer and documentation checks. All five archive checksums match. Hosted checks and execution on the other platforms remain pending.

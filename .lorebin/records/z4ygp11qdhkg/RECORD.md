# The pinned Zig setup action changes only the Node.js runtime declaration

- TYPE: note
- CREATED: 2026-12-30T03:01:49.937Z
- UPDATED: 2026-12-30T03:01:49.937Z
- TAGS: ci
- FILES: .github/workflows/ci.yml, .github/workflows/release.yml, .github/workflows/benchmark.yml, .github/workflows/tmp.yml
- ACTION: {"id":"z4ygp11qdhkg","action":"create","statement":"b9b75750b97379830d03a1316f3389199624013967464e134b15c0ac551a9e05","created":{"at":"2026-12-30T03:01:49.937Z","actor":"akc"},"data":{}}

GitHub ran `mlugg/setup-zig@v2` on Node.js 24 and warned once per job because the action declared Node.js 20. [Release run 52663171638](https://github.com/anoopkcn/lorebin/actions/runs/52663171638) passed with seven such warnings.

[The pinned Zed Industries commit](https://github.com/zed-industries/setup-zig/commit/d34190b9e8551bb56b44a146e426775415a9a40f) changes only `runs.using` to `node24` in `action.yml`. Its parent is `mlugg/setup-zig` v2.2.1, the exact commit used in [CI run 52663171396](https://github.com/anoopkcn/lorebin/actions/runs/52663171396). When checking whether to switch back to upstream, look at `runs.using` in its release. The Node version set by `actions/setup-node` applies to shell steps.

# Check whether the package index has the module's exact version

- TYPE: finding
- CREATED: 2026-12-11T00:00:00.000Z
- SOURCE: r3nw8v2bk5ft
- FILES: src/envbuild.zig
- TAGS: uv, modules, EasyBuild
- VERIFIED: 2026-10-30

On JURECA, the PyTorch module reported `2.9.1+cu128`. The package index did not offer that exact version, so pinning it failed.

Before relying on a version constraint, check whether the resolver can find that build. The source task describes the local wheel workaround and its tests.

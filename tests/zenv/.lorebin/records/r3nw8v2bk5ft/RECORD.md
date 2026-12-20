# uv reinstalls module-provided packages pulled in as transitive dependencies

- TYPE: task
- CREATED: 2026-10-30T00:00:00.000Z
- STATUS: CLOSED
- FILES: src/envbuild.zig
- TAGS: uv, modules, torch
- VERIFIED: 2026-10-30

## Attempts

Pin the torch version supplied by EasyBuild.

## Findings (checked 2026-10-30)

Pinning failed on JURECA because the index lacked torch 2.9.1+cu128.

## Resolution (2026-10-30)

The resolver used local metadata-only wheels for module packages.

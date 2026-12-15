# Document the four agreed design choices

- TYPE: task
- CREATED: 2026-12-12T02:55:01.585Z
- STATUS: CLOSED
- FILES: DESIGN.md
- SOURCE: 33fb25fe1fb9

## Findings

The design draft still listed four open questions after the review. The repository ignores `DESIGN.md`, so the document changes are local to this checkout.

## Resolution

The design keeps fixes in searchable tasks and links reusable notes with `SOURCE`. It requires a title and type on every record and a status on tasks. The handoff guidance explains which optional headings `resume` reads and how to retire completed next steps.

Agents can document work and propose changes. Maintainers approve decisions through Git review before a replacement uses `SUPERSEDES`. Each search covers one project, and `--root` selects another project for that command.

## Verification

I ran the shell examples from `DESIGN.md` with `zig-out/bin` on `PATH`. The first search result and the example note matched the sample project exactly. In `tests/zenv`, `context constraint` returned the note followed by its source task. From the repository root, `context --file src/envbuild.zig` returned no matches and adding `--root tests/zenv` returned both sample records.

I ran the task example in an empty temporary directory with a sample `verification.txt`. After `close`, `resume --json` returned the verification text, a closed status and no next step. All seven steps of `zig build test --summary all` succeeded.

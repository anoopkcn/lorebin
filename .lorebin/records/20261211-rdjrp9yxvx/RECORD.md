# Keep project-wide TODO conversion out of Git-ignored files

- TYPE: task
- STATUS: OPEN
- TAGS: bug, todo
- FILES: src/source.zig, tests/cli.sh
- SOURCE: 20261211-hfefd6zw2x

## Findings

In a temporary Git repository, I added `scratch/` to `.gitignore` and wrote `// TODO: Local scratch example` to `scratch/demo.zig`. Git confirmed the exclusion with `git check-ignore scratch/demo.zig`. The unfiltered `lorebin todo` preview listed the file, and `lorebin todo --apply` created a task and rewrote its comment.

The directory walk in `src/source.zig` skips a fixed list of names. A project's own ignored directories can contain private notes, generated code or dependencies.

## Next step

Reproduce this with one ignored file and one visible file in a temporary repository. Check that preview and apply agree, the visible TODO converts, and the ignored file stays byte-for-byte unchanged. Keep ordinary directories usable without Git.

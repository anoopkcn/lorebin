# Keep project-wide TODO conversion out of Git-ignored files

- TYPE: task
- STATUS: CLOSED
- TAGS: bug, todo
- FILES: src/source.zig, tests/cli.sh
- SOURCE: 20261211-hfefd6zw2x

## Findings

In a temporary Git repository, I added `scratch/` to `.gitignore` and wrote `// TODO: Local scratch example` to `scratch/demo.zig`. Git confirmed the exclusion with `git check-ignore scratch/demo.zig`. The unfiltered `lorebin todo` preview listed the file, and `lorebin todo --apply` created a task and rewrote its comment.

The directory walk in `src/source.zig` skips a fixed list of names. A project's own ignored directories can contain private notes, generated code or dependencies.

## Next step

Reproduce this with one ignored file and one visible file in a temporary repository. Check that preview and apply agree, the visible TODO converts, and the ignored file stays byte-for-byte unchanged. Keep ordinary directories usable without Git.

## Resolution (2026-12-12)

`scan` in `src/source.zig` now asks Git which files to consider. When `.git` exists at or above the project root, it runs `git ls-files -z --cached --others --exclude-standard` in the root. The walk then enters only directories that contain a listed file and opens only listed files. Tracked files count as visible even if an ignore pattern matches them, as in Git. Without `.git`, the walk is unchanged. When `.git` exists but Git fails or is missing, the command prints Git's error and exits 1 rather than scanning ignored files. The fixed list of skipped directories still applies.

A file named with `todo --file` is scanned even when Git ignores it, because the user chose it. The contents of submodules and untracked nested repositories are no longer scanned, because `ls-files` lists them as one entry. A Lorebin project that sits inside a directory its parent repository ignores would find no TODOs; this case was not tested.

Asking Git was preferred to parsing `.gitignore`. Matching Git exactly would mean handling nested ignore files, negation, `info/exclude` and `core.excludesFile`.

## Verification (2026-12-12)

In a temporary repository with `scratch/` ignored, the preview and `--apply` listed only `src/visible.zig`. `--apply` converted it and left `scratch/demo.zig` byte-for-byte unchanged. `todo --file scratch/demo.zig` still listed the ignored file. After removing `.git`, `todo` listed both files as before. With an empty `.git` directory, it printed Git's "not a git repository" error and exited 1.

`tests/cli.sh` covers a project at the repository root and a project in a subdirectory, each with an ignored and a visible TODO. It fails with the previous binary and passes with this change. `zig build test` passes all 7 steps. `todo` at this repository's root and `todo` and `ref r3nw8` in `tests/zenv` give the same output as the previous binary.

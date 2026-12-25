# 0.9 - Identify changed lines in staged and unstaged Git diffs

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:03:36.733Z
- UPDATED: 2026-12-16T00:22:41.674Z
- SLUG: diff-input
- TAGS: roadmap, v0.9
- FILES: src/source.zig, src/verification.zig, tests/cli.sh
- SOURCE: s9mgd93vz9et, jb35acnp3rsa
- FILES: src/diff.zig
- FILES: tests/changes.sh
- VERIFIED: 2026-12-16
- ACTION: {"id":"d58kg6qc2vzr","action":"create","statement":"ac1042724914e3c637efcf2a11a755d3d1535e03994ca7a857be6dfbef6f5ae2","created":{"at":"2026-12-15T22:03:36.733Z"},"data":{}}
- ACTION: {"id":"import-d58kg6qc2vzr","action":"close","statement":"ac1042724914e3c637efcf2a11a755d3d1535e03994ca7a857be6dfbef6f5ae2","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Collect the paths and line ranges a developer wants to review. Keep the staged snapshot separate from later edits to the same file.

## Acceptance criteria

- Read staged changes against the last commit and unstaged changes against the index. Handle a first commit, a clean tree and a missing repository explicitly.
- Preserve both sides of renames and deletions so removed code can lead to evidence. Test spaces in names, multiple hunks, partially staged files, subdirectories and binary changes.
- Keep Git local and avoid external diff programs. Bound the amount of data read and report skipped changes without altering the index or working tree.

## Resolution

Use a single local Git diff with zero context and NUL-delimited paths. The index supplies the new lines for a staged review and the old lines for an unstaged review. Reading both sides from the same Git output keeps a later working edit out of the staged review. Each hunk retains the start and count for both sides.

Ignore the project's .lorebin directory. Disable optional index writes, external diffs, text conversion and lazy fetching. Report binary files, type changes, unmerged paths and limits on patch size, files, hunks and lines. Git represents a type change with two patch sections for one raw entry. Consuming both prevents later file locations from shifting.

## Verification

The change review tests passed with staged changes on lines 1 and 7 and an unstaged change on line 4 of the same file. The index and working file remained byte-identical. The suite also checked an unborn branch, a clean tree, a missing repository, a nested project, spaces in names, a rename, deletion, a binary file, a symlink change, an unresolved merge and disabled external diff programs. A separate local test reported a patch over 8 MiB as skipped.

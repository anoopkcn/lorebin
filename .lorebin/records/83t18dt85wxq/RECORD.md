# A shallow clone can attribute an old line to a rename

- TYPE: fact
- CREATED: 2026-12-15T22:51:39.065Z
- UPDATED: 2026-12-15T22:51:39.065Z
- FILES: src/history.zig, tests/history.sh
- SOURCE: q7xxtm3sgk18
- ACTION: {"id":"83t18dt85wxq","action":"create","statement":"2bc26c6baee56a83fd5f705ec0af94e884c46495db529687c6e74ce2618f26b1","created":{"at":"2026-12-15T22:51:39.065Z"},"data":{}}

A depth-one clone of a repository whose last commit only renamed a file credited that rename for an unchanged line. The commit subject contained a valid task ID. Using it would have linked the line to the wrong change.

Git marks a boundary in the line porcelain output both at a true root commit and at a shallow history cutoff. When that marker appears, check `git rev-parse --is-shallow-repository` before using the commit. If the repository is shallow, leave the attribution unresolved and keep the text results. This conservative check can also skip a real root if another branch has a shallow boundary.

The [local history test](../../../tests/history.sh) checks the original file, the renamed file in a complete checkout and the same line in a shallow clone.

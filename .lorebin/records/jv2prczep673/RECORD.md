# Why can miss dotted calls and quoted Git commands without a task prefix

- TYPE: finding
- CREATED: 2026-12-16T03:44:26.575Z
- UPDATED: 2026-12-16T03:44:26.575Z
- FILES: src/identifiers.zig, src/why.zig, tests/agents/cases.tsv
- SOURCE: mknpat8q699z

A search by symptom can find a record when `why PATH:LINE` returns no matches and reports `no_reference`. First check the subject with `git blame -L LINE,+1 --line-porcelain -- PATH`. The blame subject needs a full current task ID followed by a colon. An old date-prefixed ID cannot be mapped safely from its suffix alone.

The agent evaluation uses the source from `6825ff3`. Three locations have no subject prefix. The fourth, `src/source.zig:49`, has an old ID. Before this change the identifier parser ignored each part of `Io.File.stdout`, `project.read` and `ls-files` as a single word. Each complete name appears verbatim in a relevant record. The index was current and the passage budget omitted nothing.

If no compound identifier is available, a line lookup now tries whole dotted calls and quoted hyphenated names. Splitting them into independent words would admit unrelated passages. The control at `src/main.zig:213` still has no match even though several tasks name that file. Run the four reference checks in `tests/agents/check.sh` with the pinned search binary after building the candidate. Keep line and diff results separate because diff review still extracts compound identifiers from changed lines.

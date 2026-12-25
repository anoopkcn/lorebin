# Evaluate the four open design questions against the current CLI

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T02:51:24.056Z
- FILES: DESIGN.md
- ACTION: {"id":"33fb25fe1fb9","action":"create","statement":"e2213d92d78ab3bc7d08d7ebd602ff582c6b0c0c20e288bdeef7dee563938b6e","created":{"at":"2026-12-12T02:51:24.056Z"},"data":{}}
- ACTION: {"id":"import-33fb25fe1fb9","action":"close","statement":"e2213d92d78ab3bc7d08d7ebd602ff582c6b0c0c20e288bdeef7dee563938b6e","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Findings

The four defaults in `DESIGN.md` fit the current CLI with one important qualification. A proposal can displace an accepted decision in `context` as soon as someone adds `SUPERSEDES`. The following recommendations are for review.

### When to write a note

Keep the failed attempts, fix and tests in the task. Write a note when you can name another situation where the reader needs the lesson and the words they would use to find it. Link the note with `SOURCE` so the evidence stays in one place.

In a copy of `tests/zenv` containing only the closed task, `context "uv reinstalls torch" --file src/envbuild.zig` returned both the failed pin and the fix. Adding the note made a different question answerable. The query `context constraint` went from no results to the note followed by the task. Only the note mentions a constraint.

### How much Markdown to require

Keep the title and `TYPE` mandatory, plus `STATUS` for tasks. Recommend `Findings`, `Resolution`, `Verification` and `Next step` as needed for handoffs. Free text is searchable, but `resume` needs recognized headings to fill those fields. It combines findings and resolution into a single progress field, using the last recognized progress section with content.

All 18 project records at `2aa53f9` were closed tasks. All 18 returned progress and 17 returned verification text. None set the separate `VERIFIED` date.

Eight still returned a next step. In `pm2dwmw1jamg`, the next step asks for a test the same record says passed. At close, retire completed instructions and move outstanding work to a linked task. Requiring every section would still allow stale instructions.

### What agents can write

Let agents record observations, tests and proposals in assigned tasks. Use `SOURCE` to cite an existing decision. Wait for a maintainer to approve the choice through Git review before recording it as a decision or using `SUPERSEDES` to replace an existing decision. The CLI has no approval check.

In an empty project, create a decision titled "Keep ten snapshots" and a note titled "Proposal to keep only three backups". With `--source ID` pointing to the decision, `context snapshots` lists the decision first. Change only `SOURCE` to `SUPERSEDES` and the note comes first. Changing the note to a decision with `STATUS: PROPOSED` still puts it first. Both replacements pass `doctor`.

### Which project to search

Keep each search within one project. From the repository root, `context --file src/envbuild.zig` returned no matches. Adding `--root tests/zenv` returned the task and note. The option switches projects. It does not combine them.

This keeps common paths such as `src/main.zig` unambiguous. If people repeatedly need to run the same query in several projects, consider letting them name several roots explicitly and labeling each hit with its project. Today, result paths and record links are relative to one project.

## Resolution

I recommend keeping the four defaults. The main open question for maintainers is whether Git review is enough or whether Lorebin should recognize drafts and exclude them from replacement ranking.

## Verification

I built Lorebin with Zig 0.17.1 and ran `resume --json` for each tracked project record at `2aa53f9`. I compared a copy of the sample containing only the task with the full sample and tested both proposal links in temporary projects. In a separate task, adding a `Verification` heading to searchable prose changed the corresponding `resume` field from null to the original text. All seven steps of `zig build test --summary all` succeeded.

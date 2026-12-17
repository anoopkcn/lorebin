# Keep unapproved proposals from displacing decisions in search

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-14T00:15:49.215Z
- TAGS: retrieval, bug
- FILES: src/Catalog.zig, src/Record.zig, src/index.zig, src/retrieval.zig, tests/cli.sh, README.md, website/docs/index.html, DESIGN.md
- VERIFIED: 2026-12-14
- SOURCE: ngespj1ghmx4, 33fb25fe1fb9

## Objective

Prevent an unapproved proposal from gaining priority over the current decision through a `SUPERSEDES` link. Keep proposals searchable on their own merits.

## Findings

In a temporary project at `0aa05c3`, a decision titled "Keep ten snapshots" was the only direct match for `lorebin search --local snapshots`. A second decision titled "Proposal to keep only three backups" had `STATUS: PROPOSED` and a `SUPERSEDES` link to the first. Search returned the proposal first and credited the link. On the same records, `lorebin doctor` reported `unapproved record cannot supersede`.

## Acceptance criteria

- The snapshots query returns the current decision first. A search for `backups` still finds the proposal.
- Search uses the same unapproved status rules as `doctor`. An unapproved link neither promotes its source nor demotes its target, including in a chain of replacements.
- Valid replacements retain their existing priority. The CLI tests cover both cases, and the design guide explains which links affect ranking.

## Resolution

Search and `doctor` share the type and status checks for `SUPERSEDES`. Only a note can replace a note, and only a decision can replace a decision. A known unapproved status prevents the replacement from inheriting priority or demoting its target. A missing status or an unrecognized label leaves it eligible.

A link that fails either check still supplies related evidence for a direct match, just like `SOURCE`. It cannot pass priority along a replacement chain. A proposal that matches a query directly keeps its own score.

## Verification

The new CLI regression test reproduced the incorrect order before the fix. The Debug and ReleaseSafe suites, smoke test and formatting checks passed after the fix. The fixed ranking benchmark retained 18 of 20 targets in the first three results, a mean reciprocal rank of 0.9250 and both expected empty results.

In a temporary three-decision chain, all ten unapproved labels stopped priority at the middle decision. The same checks passed for cached file searches. The latest decision ranked first with `APPROVED`, a custom status or no status on the middle decision. I also checked the file-only fallback without a writable index.

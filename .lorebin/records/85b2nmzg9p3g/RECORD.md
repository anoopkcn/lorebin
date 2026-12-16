# 0.12 - Test upgrades and document compatibility

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-15T22:04:53.578Z
- UPDATED: 2026-12-16T02:09:40.776Z
- SLUG: stable-formats
- TAGS: roadmap
- FILES: DESIGN.md, src/Record.zig, src/index.zig, src/main.zig, tests/cli.sh
- DEPENDS-ON: r52xeppwtnv4
- SOURCE: w0tp5m2hnc4a, bcnkcfdnqtwd, cvssjqnyn8v9
- TAGS: v0.12
- DEPENDS-ON: qrb0hy9qacp7

## Objective

Test which Markdown records, IDs, links, CLI behavior and JSON output survive an upgrade to `v0.12`. Document what changed, what needs migration and which parts of the index Lorebin can rebuild.

## Acceptance criteria

- Inventory the public formats and specify how readers handle missing fields, new fields, unknown versions and changes that need migration. Include the persistent project registry and pending suggestions in the upgrade plan.
- Use copies of older projects, including `v0.7.5`, to test reading, editing, search, replacement links, attachments and an index rebuild. Verify that unrelated Markdown survives and record IDs remain stable.
- Exercise a failed upgrade in a disposable copy. Document recovery and test that the previous records remain readable. Record any unresolved compatibility decision for maintainer review.

## Next step

Capture a small `v0.7.5` project and representative CLI and JSON results. Compare them with the current output to identify compatibility checks to automate.

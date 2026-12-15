# Separate the agent guide from the installed skill and upgrade older copies

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-14T00:47:34.979Z
- TAGS: agents
- FILES: src/skill.zig, src/help.zig, build.zig, .gitattributes, skills/lorebin/SKILL.md, skills/stubs/v0.md, tests/skill.sh, tests/release.sh, README.md, website/docs/index.html
- VERIFIED: 2026-12-14
- SOURCE: c52v4ctw6b79

## Objective

Print the Markdown guide without the discovery header. Lead with common requests and show how to verify each result. Give the installed skill a version and a fallback when the guide command fails.

## Findings

The original installer compared the whole file with the current template. Any change to that template would make existing installations look edited. A version marker alone cannot distinguish an unchanged installation from a user's edits.

## Resolution

The CLI splits the embedded skill at the end of the YAML header. Both forms of `skill show` print the Markdown body. The installed file uses the original discovery fields and adds `lorebin-stub: "1"` and fallback instructions.

The unversioned installer at `47cbf49` produced the 308 bytes in `skills/stubs/v0.md`. Keep that file unchanged, including its LF line endings. When changing the installed file again, preserve the previous output and check the whole file before offering an upgrade. Scripts that relied on `managed` now need to handle `current` and `outdated`.

## Verification

On macOS with Zig 0.17.1, the Debug and ReleaseSafe suites passed, including upgrade, removal, local edits, unknown versions and conflicts across agents. All five release archives built and passed checksum checks. The installer and smoke tests ran on macOS.

The skill validator accepted the source and a temporary installation upgraded from the original build. All nine shell examples ran in temporary projects with an isolated registry. A dry run recognized the three personal installations as outdated. Personal profiles were left unchanged.

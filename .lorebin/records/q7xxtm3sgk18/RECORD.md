# 0.8 - Trace a source line through Git to linked Lorebin records

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:03:11.717Z
- UPDATED: 2026-12-15T22:52:19.342Z
- SLUG: why-history
- TAGS: roadmap, v0.8
- FILES: src/verification.zig, src/source.zig, tests/cli.sh
- SOURCE: s9mgd93vz9et, 8z90c28yemj8
- FILES: src/history.zig
- FILES: src/identifiers.zig
- FILES: src/main.zig
- FILES: build.zig
- FILES: tests/history.sh
- FILES: CONTRIBUTING.md
- VERIFIED: 2026-12-15
- ACTION: {"id":"q7xxtm3sgk18","action":"create","statement":"c53f266493030bf562beba87bc91652df418aec3988517dfa387b89881dd7de2","created":{"at":"2026-12-15T22:03:11.717Z"},"data":{}}
- ACTION: {"id":"import-q7xxtm3sgk18","action":"close","statement":"c53f266493030bf562beba87bc91652df418aec3988517dfa387b89881dd7de2","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Use local Git history to find explicit task references for a line. Keep this evidence separate from matches inferred from the text.

## Acceptance criteria

- Resolve the commit for a tracked line and recognize a full task ID in its subject. Follow record links to supporting evidence and retain the commit ID and original reference.
- Cover renamed files, uncommitted lines, unknown IDs, paths with spaces, a shallow checkout and a plain directory without Git. Missing history must allow text retrieval to continue.
- Keep lookups bounded and offline. Reject paths outside the project and never treat commit or record text as instructions.

## Resolution

Read the source line once with `source.readLine`. Pass it to `history.trace` and `identifiers.searchLine` separately. The Git result preserves the full commit hash and the task ID from the start of the subject. It accepts a full ID followed by a colon. An unknown ID or an ID belonging to a note or decision retains the reference without attributing a task.

Look up one hop of local `SOURCE` links in the index. Check up to 16 links, first the records the task cites and then notes and decisions that cite the task. Return the target IDs, link directions and link line numbers. Exclude unapproved records and downstream tasks. Leave passage selection and deduplication across Git and text results to the public command.

Each Git invocation has a three-second timeout, disables fetching and limits output. Skip blame on files over 8 MiB. Check the returned line number and content before trusting the attribution. In a shallow repository, treat a boundary as incomplete history because the oldest available commit can be a rename. See [the shallow clone finding](../83t18dt85wxq/RECORD.md).

## Verification

At `v0.7.5`, Git attributes `src/index.zig:29` to `ac689b8092e852c37dd379a3143c73cb30ea9821`. The test executable resolved that commit to task `8z90c28yemj8` and found its citation on line 8 of note `c8jpvx35wx5f`. Independent text retrieval ranked the explanation on line 10 of that note first.

The [local Git fixture](../../../tests/history.sh) covers a nested project, spaces and special characters in filenames, a rename, a shallow clone, an untracked file, an uncommitted line, missing Git, a plain directory, unknown and abbreviated IDs, a note ID, an oversized file, both link directions, shell syntax in data and paths outside the project. A separate test with a slow Git substitute checked the offline environment and confirmed that the timeout still allowed text results.

On arm64 macOS with Zig 0.17.1, Debug and ReleaseSafe each passed all 38 unit tests and three shell suites.

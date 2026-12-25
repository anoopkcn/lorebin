# 0.9 - Rank past failures and decisions for the changed lines

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:03:36.766Z
- UPDATED: 2026-12-16T00:38:48.871Z
- SLUG: diff-evidence
- TAGS: roadmap, v0.9
- FILES: src/retrieval.zig, src/ContextQuery.zig
- REQUIRES: d58kg6qc2vzr, xg71yhdmd2t6
- SOURCE: 8cmhyh4gzs2d
- FILES: src/identifiers.zig
- FILES: src/why.zig
- FILES: tests/changes.sh
- VERIFIED: 2026-12-16
- ACTION: {"id":"07q2aea6359z","action":"create","statement":"74815584d33740613b0b877814f53ddd5394fed76889b5906f9180add65eaae6","created":{"at":"2026-12-15T22:03:36.766Z"},"data":{}}
- ACTION: {"id":"import-07q2aea6359z","action":"close","statement":"74815584d33740613b0b877814f53ddd5394fed76889b5906f9180add65eaae6","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Use the evidence behind the old and new lines to help a reviewer spot a possible regression. A deleted safeguard can be the best clue to the original failure.

## Acceptance criteria

- When a change removes the worker limit, surface the investigation that explains it.
- Group repeated matches across hunks by record and retain links to the relevant files and lines. Prefer current decisions while preserving the original evidence.
- Use a shared output budget and deterministic ordering. Test an unrelated edit in the same file, a rename, a deletion and a large diff. Report runtime and omissions.

## Resolution

Search compound identifiers on removed and added lines. Keep one result per current record with references to its matching lines across files and hunks. Prefer evidence from the changed file and names matched by fewer records. Broad matches such as IDs and macOS otherwise crowded out names in the changed code. Ignore changes to leading or trailing whitespace when both sides of the hunk have the same text.

Share the passage budget across records. When room remains, include a related Findings paragraph selected by overlap with the task title. These are historical observations. They cannot establish how the proposed code will perform.

## Verification

A review originally missed the seventh identifier on one edited line because it used the six-name limit for a single source lookup. The change review now uses the 64-name limit across the patch. The regression test retrieves the policy named by the seventh call. The single-line command retains its six-name limit.

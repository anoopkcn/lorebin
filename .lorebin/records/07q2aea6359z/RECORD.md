# 0.9 - Rank past failures and decisions for the changed lines

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-15T22:03:36.766Z
- UPDATED: 2026-12-16T00:38:48.871Z
- SLUG: diff-evidence
- TAGS: roadmap, v0.9
- FILES: src/retrieval.zig, src/ContextQuery.zig, tests/ranking.sh
- DEPENDS-ON: d58kg6qc2vzr, xg71yhdmd2t6
- SOURCE: xq3ywxafmprm, 8cmhyh4gzs2d
- FILES: src/identifiers.zig
- FILES: src/why.zig
- FILES: tests/changes.sh
- VERIFIED: 2026-12-16

## Objective

Use the evidence behind the old and new lines to help a reviewer spot a possible regression. A deleted safeguard can be the best clue to the original failure.

## Acceptance criteria

- For a change that removes the worker limit, surface the investigation on JUPITER and JURECA and cite the measured workload. Label it as historical evidence without predicting the outcome of the new code.
- Group repeated matches across hunks by record and retain links to the relevant files and lines. Prefer current decisions while preserving the original evidence.
- Use a shared output budget and deterministic ordering. Test an unrelated edit in the same file, a rename, a deletion and a large diff. Report runtime and omissions.

## Resolution

Search compound identifiers on removed and added lines. Keep one result per current record with references to its matching lines across files and hunks. Prefer evidence from the changed file and names matched by fewer records. Broad matches such as IDs and macOS otherwise crowded out names in the changed code. Ignore changes to leading or trailing whitespace when both sides of the hunk have the same text.

Share the passage budget across records. When room remains, include a related Findings paragraph selected by overlap with the task title. These are historical observations. They cannot establish how the proposed code will perform.

## Verification

The Debug build ran against the 39 fixed records and the Catalog.zig excerpt in a temporary Git repository on arm64 macOS. Times include process startup, Git and JSON output. Each median covers 11 runs after a warmup.

Removing the worker limit took 15.97 ms and returned the explanation in xq3ywxafmprm at line 24 and the 10,000-record JUPITER and JURECA measurements at line 20. Reindenting the limit took 13.47 ms and returned nothing. Neither review skipped changes or omitted results. Replacing the excerpt with 2,200 generated declarations took 32.57 ms. The command reported 159 skipped lines, a limit on distinct identifiers and 14 omitted matches. Two runs on the large fixture produced identical JSON. These timings describe the small local fixture only.

A review originally missed the seventh identifier on one edited line because it used the six-name limit for a single source lookup. The change review now uses the 64-name limit across the patch. The regression test retrieves the policy named by the seventh call. The single-line command retains its six-name limit.

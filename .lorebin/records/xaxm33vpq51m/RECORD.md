# investigate ways to connect multiple lorebin projects

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T13:25:39.434Z
- VERIFIED: 2026-12-13
- ACTION: {"id":"xaxm33vpq51m","action":"create","statement":"1cd6237c194b7c8d38910fa84da347cb5e05fa41a4fc85de786c1ab4b92fc507","created":{"at":"2026-12-12T13:25:39.434Z"},"data":{}}
- ACTION: {"id":"import-xaxm33vpq51m","action":"close","statement":"1cd6237c194b7c8d38910fa84da347cb5e05fa41a4fc85de786c1ab4b92fc507","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Constraints

Do not add Xapian as a dependency for cross-project search or knowledge sharing.

Each project keeps the same ID across moves, renames and clones. Project IDs use the prefix `p-` followed by 16 random characters, for example `p-7mx4p9q2v8dk3nfw`. Record IDs remain unprefixed.

## Objective

Explore independent queries against each project's SQLite index and merge the results in lorebin. Measure and reduce the cost of searching many small projects.

- A developer can find a previous solution without remembering which project contains it.
- An agent can use relevant findings from connected projects and contribute knowledge back to them.
- When a change in one project suggests an improvement elsewhere, the next agent in the receiving project can discover the suggestion without knowing what to search for.

Account for projects that move or are absent on another machine. A shared suggestion should contain enough context to evaluate it even when the source project is unavailable.

## Progress

[Phase 1](../cv3fnmcnt1g0/RECORD.md) reduced repeated work when searching unchanged projects.

The [structured SQLite index](../ewvefgds3wtg/RECORD.md) lets both retrieval commands reuse unchanged records without parsing Markdown.

[Parallel scoring](../skrdc3keq39d/RECORD.md) uses multiple workers. A multi-project implementation should account for the workers already used within each project.

[Phase 2](../5ywm12hwfgj2/RECORD.md) added persistent project IDs and a local registry. The [checkout decision](../e2z4c29cg2bb/RECORD.md) selects one checkout per project. Use `project info ID` to inspect the choice.

[Phase 3](../68fpr0d77qv2/RECORD.md) added global and named project searches.

[Phase 4](../kcd7wfje4mt6/RECORD.md) added directional connections. Use `project connect ID` to enable a target locally and `project scope connected` to include direct connections in ordinary searches. A single query can follow more hops with `search --connected --depth N`.

[Phase 5](../xxjjxdf98mmt/RECORD.md) added qualified sources and references. Use `--source PROJECT/ID` to cite a record in another project and `--origin PROJECT/ID` to preserve a contribution's source even if the sender is offline. `doctor` distinguishes unavailable projects from missing records.

[Phase 6](../gjw8p9vkbqhm/RECORD.md) added suggestions, review actions and recovery after an interrupted acceptance. Run `inbox` to see actionable items and `project acceptance` to check the receiving checkout's policy.

## Resolution

[Phase 7](../z2edzxty7rtw/RECORD.md) completed the agent guide. Agents can search independent project indices, cite evidence across enabled connections and propose follow-ups that recipients can review offline.

## Verification

The Debug and ReleaseSafe suites passed. In two connected projects, the guide's example found both projects' records, restricted a query to one checkout with `--local` and produced a suggestion that the recipient could accept while the sender was offline.

## Inbox and outbox

Store each suggestion once in a persistent SQLite table named `suggestions` in the user's local data directory outside all repositories. Query the `inbox` view by recipient project ID and the `outbox` view by sender project ID. Both views read the same row, so the sender sees when the recipient accepts or dismisses a suggestion.

Sending, viewing or dismissing a suggestion leaves both working trees untouched. Pending suggestions stay out of the ready queue. Accepting a suggestion creates a Markdown task or note in the receiving checkout that can be shared through Git.

Suggestions stay on the machine where they were created and survive checkout moves and search index rebuilds.

Run `lorebin project acceptance` to check the receiving checkout's policy. The [default policy](../5xpd9pvgp7gm/RECORD.md) is `agent`. The [recovery decision](../0fht20a6nxm8/RECORD.md) explains how to retry acceptance without creating a duplicate record.

## Implementation order

1. [Optimize retrieval in one project](../cv3fnmcnt1g0/RECORD.md).
2. [Introduce project IDs, registration and location resolution](../5ywm12hwfgj2/RECORD.md).
3. [Query multiple indices independently and apply a shared context budget](../68fpr0d77qv2/RECORD.md).
4. [Add connections and automatic discovery of relevant knowledge](../kcd7wfje4mt6/RECORD.md).
5. [Support cross-project sources and provenance](../xxjjxdf98mmt/RECORD.md).
6. [Implement suggestions, inbox, outbox and acceptance](../gjw8p9vkbqhm/RECORD.md).
7. [Update the agent skill to use the new workflow](../z2edzxty7rtw/RECORD.md).

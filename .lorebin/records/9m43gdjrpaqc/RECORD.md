# Set the review rules for cross-project suggestions

- TYPE: decision
- CREATED: 2026-12-13T00:09:07.032Z
- SOURCE: gjw8p9vkbqhm, wyggq9cprb27, 0fht20a6nxm8

## Acceptance

Store the acceptance policy locally for each receiving checkout alongside its connection permissions. Default to `manual` so users can review a suggestion before an agent writes a record.

| Policy | Who can accept |
|---|---|
| `manual` | Agents must present the suggestion to the user and obtain explicit approval before accepting it. |
| `agent` | Agents may accept relevant suggestions independently. |
| `disabled` | The CLI blocks acceptance. |

The CLI cannot reliably distinguish a human from an agent running the same command. The Lorebin skill must therefore guide agents through the approval check for `manual` and `agent`.

Follow the [acceptance recovery decision](../0fht20a6nxm8/RECORD.md). If a retry would create the missing Markdown record, check the current policy in the reserved checkout first. If the matching record already exists, finish the SQLite update without another approval or file write.

## Submission and review

- Sending requires an enabled connection. Disconnecting blocks new submissions and leaves existing suggestions available for review.
- Keep submitted content immutable so a recipient can rely on what they reviewed. To correct a pending suggestion, withdraw it and submit a replacement.
- Only the sender project can use `withdraw ID`, and only while the suggestion is `pending`. Once acceptance starts, the sender cannot withdraw it.
- The recipient can dismiss a pending suggestion with `dismiss ID`. An optional `--reason` is visible in both views. The skill should encourage a reason when the advice is incorrect or the issue is already resolved. Defer predefined categories.

## Duplicate submissions

Detect exact duplicates with a fingerprint of the sender and recipient project IDs, source record ID, proposed record type, title and body. Different content can describe a new proposal about the same source. Defer similarity matching to avoid suppressing distinct suggestions.

| State of the matching suggestion | Response to an identical submission |
|---|---|
| `pending` | Return the existing suggestion ID. |
| `accepting` | Return the existing suggestion ID and status. |
| `accepted` | Report the accepted record ID. |
| `dismissed` | Report the dismissal and any reason. Allow a new submission with `--resubmit`. |
| `withdrawn` | Allow a new submission. |

## History

Keep all suggestions in the same machine-local SQLite table indefinitely by default. Never expire pending suggestions automatically. Show actionable items in the inbox by default and offer `--all` and status filters for reviewing history. Keeping previous outcomes supports duplicate detection and explains earlier decisions. Defer a pruning command until there is a demonstrated need.

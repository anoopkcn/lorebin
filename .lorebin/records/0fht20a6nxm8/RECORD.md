# Reserve the record ID before accepting a suggestion

- TYPE: rule
- CREATED: 2026-12-13T00:06:19.121Z
- SOURCE: gjw8p9vkbqhm, e2z4c29cg2bb
- ACTION: {"id":"0fht20a6nxm8","action":"create","statement":"3c01a3abcb129bb62c08a05849d6946b72e5ef89c5cfadcc2c8860001a133348","created":{"at":"2026-12-13T00:06:19.121Z"},"data":{}}

## Decision

Every attempt to accept the same suggestion must use the same record ID and receiving checkout. A retry can then finish an interrupted acceptance without creating a duplicate.

1. After checking authorization, conditionally update the suggestion from `pending` to `accepting` in SQLite. Commit the reserved record ID and checkout identity in the same transaction. If another attempt won the update, reread the row and use its state.
2. In the reserved checkout, create the Markdown record atomically at the reserved ID without replacing an existing file. Store the suggestion ID in the record alongside `ORIGIN`.
3. Mark the suggestion `accepted` in a second SQLite transaction and return the reserved record ID.

## Recovery

Treat `accepting` as an internal state. The inbox can offer a retry when acceptance was interrupted. If the reserved checkout is unavailable, report the problem and leave the reservation intact.

| State | Record at the reserved ID | Action |
|---|---|---|
| `accepting` | Missing | Retry creation with the reserved ID. |
| `accepting` | Matching suggestion ID | Finish the SQLite update without rewriting the file. |
| `accepted` | Matching suggestion ID | Return the existing record ID. |
| `accepted` | Missing | Report the missing record. The user may have deleted it deliberately. |
| Either | Missing or different suggestion ID in an existing record | Report a conflict and leave the file untouched. |

## Rationale

A SQLite rollback cannot undo a Markdown write. Generating a fresh record ID on retry could therefore create a second record. Looking up the record by `ORIGIN` alone is ambiguous because several suggestions can cite the same source. The reservation adds an intermediate state but lets the next attempt recover without a background process.

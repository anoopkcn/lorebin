# Phase 6 - Review contributions through the inbox and outbox

- TYPE: task
- STATUS: OPEN
- DEPENDS-ON: 20261212-rcqwgj1dc2, 20261212-rcqwpdh60z
- SOURCE: 20261212-hwx56xdvtx, 20261212-r93z3bcsam

## Objective

Give recipients a way to review suggestions from authorized projects without changing either working tree until acceptance.

## Acceptance criteria

- One persistent machine-local SQLite `suggestions` table backs the `inbox` and `outbox` views. Sender and recipient project IDs identify the two sides. Review outcomes appear in both views and survive index rebuilds.
- Pending suggestions stay out of `ready`. Sending, reading and dismissing suggestions leave both working trees clean.
- The receiving project's policy controls acceptance. Acceptance creates a self-contained Markdown task or note with `ORIGIN`. The record remains useful without access to the sender.
- Implement and document the [review policies](../20261213-06fe3ryxsd/RECORD.md) for acceptance, withdrawal, duplicate detection, dismissal reasons, retention, disconnection and corrections.

## Progress

The [review policies](../20261213-06fe3ryxsd/RECORD.md) and [acceptance recovery decision](../20261213-04fsnaav81/RECORD.md) are approved. Acceptance defaults to `manual` per receiving checkout. A retry must check the current policy before creating a missing record. It can finish the SQLite update without further approval if the matching record already exists. Implementation is pending.

## Verification

Run `zig build test`. Exercise authorized and unauthorized actions with isolated projects and user data. Send two suggestions, rebuild the indices, accept one and dismiss the other. Check both views, `ready`, provenance and the Git diff in each project.

Interrupt acceptance before and after the Markdown write. Retry each time and check that exactly one record exists. Repeat with concurrent attempts, a conflicting file and a different checkout.

## Next step

Add the persistent `suggestions` table to the local registry and test that upgrading an existing registry preserves checkout preferences and connections.

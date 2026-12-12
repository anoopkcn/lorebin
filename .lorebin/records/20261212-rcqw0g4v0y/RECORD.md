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
- Document the decisions on withdrawal, duplicate detection, dismissal reasons and retention. These policies remain open.

## Verification

Run `zig build test`. Exercise authorized and unauthorized actions with isolated projects and user data. Send two suggestions, rebuild the indices, accept one and dismiss the other. Check both views, `ready`, provenance and the Git diff in each project.

## Next step

Sketch the pending, accepted and dismissed states and the failure cases when writing an accepted record. Identify how a retry can avoid creating a second record if the SQLite update failed.

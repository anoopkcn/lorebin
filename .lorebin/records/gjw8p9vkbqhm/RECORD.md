# Phase 6 - Review contributions through the inbox and outbox

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T18:17:55.511Z
- REQUIRES: kcd7wfje4mt6, xxjjxdf98mmt
- SOURCE: xaxm33vpq51m
- FILES: src/Suggestion.zig, src/Registry.zig, src/Project.zig, src/Record.zig, src/main.zig, src/help.zig, src/sqlite.zig, src/metadata.zig, tests/cli.sh, skills/lorebin/SKILL.md, README.md
- VERIFIED: 2026-12-13
- IMPLEMENTS: 0fht20a6nxm8
- UPDATED: 2026-12-22T00:46:02.428Z
- ACTION: {"id":"gjw8p9vkbqhm","action":"create","statement":"7dafb43fd1bd2cc7ea7c3a47936f99161a488f3294dd623a12283e6a50ca7e39","created":{"at":"2026-12-12T18:17:55.511Z"},"data":{}}
- ACTION: {"id":"vqx6x8b7yyb9","action":"edit","statement":"6217f87d7e2fcc3f5352d65979c6298af3486de538468fc21c666858d1adb8ce","created":{"at":"2026-12-22T00:46:02.428Z","actor":"akc"},"data":{}}
- ACTION: {"id":"import-gjw8p9vkbqhm","action":"close","statement":"6217f87d7e2fcc3f5352d65979c6298af3486de538468fc21c666858d1adb8ce","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Give recipients a way to review suggestions from authorized projects without changing either working tree until acceptance.

## Acceptance criteria

- One persistent machine-local SQLite `suggestions` table backs the `inbox` and `outbox` views. Sender and recipient project IDs identify the two sides. Review outcomes appear in both views and survive index rebuilds.
- Pending suggestions stay out of `ready`. Sending, reading and dismissing suggestions leave both working trees clean.
- The receiving project's policy controls acceptance. Acceptance creates a self-contained Markdown task or note with `ORIGIN`. The record remains useful without access to the sender.
- Implement and document the rules for acceptance, withdrawal, duplicate detection, dismissal reasons, retention, disconnection and corrections.

## Resolution

Registry version 2 stores each suggestion once. Run `suggest TITLE --to PROJECT --source ID --stdin` to send a self-contained proposal over a direct connection. Both `inbox` and `outbox` read the same row. The sender can withdraw a pending suggestion. The recipient can dismiss it or accept it in the current checkout.

The original default for `project acceptance` was `manual`. A [later change](../5xpd9pvgp7gm/RECORD.md) made `agent` the default. The bundled guide tells agents when to ask for approval. The CLI enforces `disabled`. The [recovery decision](../0fht20a6nxm8/RECORD.md) lets a retry finish the registry update if the matching Markdown already exists. The record carries both `ORIGIN` and `SUGGESTION` so several contributions can cite the same source.

An unresolved merge marker in a proposed body could prevent publication after reservation. The sender now checks that the proposed Markdown parses before saving the suggestion.

## Verification

On macOS with Zig 0.17.1, the Debug and ReleaseSafe suites and `sh tests/smoke.sh zig-out/bin/lorebin` passed. The CLI tests checked both views after rebuilding the indices, authorization, duplicate submissions, withdrawal, dismissal, resubmission, offline acceptance and Git status. Only the accepted record appeared in the receiving checkout. The registry test interrupted acceptance before and after the write and checked conflicts, policy changes and preservation of edits.

I upgraded a registry created by the Phase 5 binary. Checkout, preference, connection and search scope rows matched the original. In a separate test, 12 concurrent sends returned one suggestion ID. After a SQLite trigger rejected the final update, I moved the checkout and retried acceptance from 12 processes. All returned the same record ID and exactly one Markdown record existed.

The Linux and Windows x86_64 builds cross-compiled. I did not run them on those platforms.

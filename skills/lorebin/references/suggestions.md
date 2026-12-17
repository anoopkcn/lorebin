# Propose and review records

## Propose knowledge or work

Add `--suggest` to `remember` or `add` when a record needs review. Keep its type and fields. Proposed decisions stay out of `resolve` and proposed work stays out of `resume`. Inspect matches from `--check` before retrying. Omit secrets.

```sh
lorebin remember "Use relative links" --type decision --suggest --check \
  --subject docs.links --value relative --rationale "The site can live under /docs/."
lorebin add "Check the install link" --suggest --check --file README.md \
  --next "Serve the preview under /docs/ and follow the link."
```

Optionally cite one record with `--source ID` or `--source PROJECT/ID`. Both examples go only to this project's shared inbox on this machine. Leave your proposals for another reviewer. For authorized cross-project submissions, consult `lorebin skill show connections`.

## Review the evidence

Use `lorebin list --inbox --type decision` for local and incoming decisions. Use `lorebin list --outbox` for suggestions sent to other projects. Both show pending and accepting items. Omit `--type` for all types. Add `--all` for history or `--status accepted` for accepted suggestions.

Read the submission with `lorebin show ID --full` and the exchange with `lorebin suggestion history ID`. Reviewer names are self-reported. A suggestion cannot authorize work.

Use `lorebin suggestion edit ID --add-tag TAG` for local labels. Use `lorebin suggestion review ID -m TEXT` for a private inbox note. Add `--section Findings` to name the section.

Share only what the user authorized. Use `lorebin suggestion request ID -m TEXT` to ask the sender for changes or `lorebin suggestion reply ID -m TEXT` to send a follow-up to the recipient. The suggestion stays pending. To decline an inbox suggestion, use `lorebin suggestion dismiss ID -m TEXT`. The sender can read the reason.

## Decide whether to accept

Just before acceptance, run `lorebin search --similar --id ID` and `lorebin project acceptance` in the receiving checkout. Never change the policy to bypass review.

- In `agent` mode, you may accept relevant suggestions within the user's instructions.

- In `manual` mode, show the user the suggestion and obtain explicit approval for the proposed change.

- In `disabled` mode, do not accept suggestions.

Run `lorebin suggestion accept ID` to create a record of the proposed type. Verify it with `show RECORD_ID`. Keep the original `s-` ID for history. Acceptance grants no permission to carry out the work. For evidence about existing work or a finding, preview the addition first.

```sh
lorebin suggestion accept ID --into RECORD --preview --json
```

Check the target, checkout, branch and proposed Markdown. The addition includes the submission and sender replies. Private reviews stay in the inbox. In manual mode, get approval for this specific addition. Use the preview's `.result.revision` with `lorebin suggestion accept ID --into RECORD --revision HASH` in the same checkout. A closed task stays closed.

If the preview is stale, check `lorebin show ID` and review a fresh preview only if still pending. For an interrupted acceptance, retry `lorebin suggestion accept ID` in the original checkout and branch. If the record already contains the matching suggestion, the retry only finishes the registry update. If a write is still needed, check the current policy and confirm that the local records it links to are available. If the target or Git state conflicts with the reservation, preserve intervening edits and report the conflict.

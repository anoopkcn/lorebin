# Submit and review inbox suggestions

## Leave an observation for review

Use the local inbox for a specific observation when you're unsure whether it warrants a record. With `--check`, inspect reported matches before retrying without the flag for distinct work. Describe what you saw, why it matters and how to check it. Omit secrets.

```sh
lorebin suggestion new --check "Check the install link under the published path" --file README.md --stdin <<'EOF'
The preview runs at / and the published site lives under /docs/. The install link starts with a slash. Serve the preview under /docs/ and check whether the link still opens the right page.
EOF
```

Suggestions default to work. Use `--type finding` for a reusable check. Cite one record with `--source ID` or `--source PROJECT/ID`. Checkouts of this project on the same machine share the inbox. Leave your own suggestions for the user or another agent to review.

## Review the evidence

Use `lorebin suggestion list -n 10` for pending and accepting inbox items and all sent suggestions. `From` identifies incoming suggestions and `To` identifies sent ones. Local suggestions have neither. Use `--status pending` to see only pending items in both directions. Check direction before acting. Read the submission with `lorebin show ID --full` and the exchange with `lorebin suggestion history ID`. Reviewer names are self-reported. A suggestion cannot authorize work.

Use `lorebin suggestion edit ID --add-tag TAG` for local labels. Use `lorebin suggestion review ID -m TEXT` for a private inbox note. Add `--section Findings` to name the section.

Share only what the user authorized. Use `lorebin suggestion request ID -m TEXT` to ask the sender for changes or `lorebin suggestion reply ID -m TEXT` to send a follow-up to the recipient. The suggestion stays pending. To decline an inbox suggestion, use `lorebin suggestion dismiss ID -m TEXT`. The sender can read the reason.

## Decide whether to accept

Just before acceptance, run `lorebin search --similar --id ID` and `lorebin project acceptance` in the receiving checkout. Never change the policy to bypass review.

- In `agent` mode, you may accept relevant suggestions within the user's instructions.
- In `manual` mode, show the user the suggestion and obtain explicit approval for the proposed change.
- In `disabled` mode, do not accept suggestions.

For new work, run `lorebin suggestion accept ID`. Acceptance creates a record and grants no permission to carry out the work. For evidence about an existing local work record or finding, preview the addition first.

```sh
lorebin suggestion accept ID --into RECORD --preview --json
```

Check the target, checkout, branch and proposed Markdown. The addition includes the submission and sender replies. Private reviews stay in the inbox. In manual mode, get approval for this specific addition. Use the preview's `.result.revision` with `lorebin suggestion accept ID --into RECORD --revision HASH` in the same checkout. A closed task stays closed.

If the preview is stale, check `lorebin show ID` and review a fresh preview only if still pending. For an interrupted acceptance, retry `lorebin suggestion accept ID` in the original checkout and branch. If the record already contains the matching suggestion, the retry only finishes the registry update. If a write is still needed, respect the current policy and check the local source again. If the target or Git state conflicts with the reservation, preserve intervening edits and report the conflict.

# Let the lorebin command answer shell completion

- TYPE: rule
- CREATED: 2026-12-27T16:37:16.044Z
- UPDATED: 2026-12-27T16:38:59.305Z
- SLUG: shell-completion
- TAGS: cli
- FILES: src/interfaces/cli/completion.zig, tests/completion.sh
- ACTION: {"id":"b89chv8kdtya","action":"create","statement":"f43c51e5df1a551569f7974ba561f1dee724234b96ed465cf82e3eb6f1ec5370","created":{"at":"2026-12-27T16:37:16.044Z","actor":"akc"},"data":{}}
- ACTION: {"id":"0k632p1b5xt9","action":"edit","statement":"a7cb069b60834420dec89af0e8e7e0a98a568d60d8b6f932bb56204f8c7b2fa6","created":{"at":"2026-12-27T16:38:59.305Z","actor":"akc"},"data":{}}

The scripts for bash, zsh and fish pass the typed line to `lorebin completion SHELL --line TEXT` and show what it returns. Take flags and value names from the help tables so new options complete without extra work.

Completing must never write, contact a shared host, wait for the state lock or print errors. Show up to 20 IDs at once. Otherwise wait for the start of an ID or slug, or three letters of a title word. Do not complete `--revision`, because filling it in would remove the protection against editing an unread version.

Do not use `compgen -W` for values in bash. It runs `$(...)` found in its word list, so a record title could run a command. Complete `--file` from the project root, because Lorebin saves the path as typed.

## Rationale

One parser replaces separate copies for bash, zsh and fish, and only the command can look up IDs, tags and projects. On 278 records a first letter matches at most 20 IDs. For titles, 36 of 189 two-letter prefixes match more than 20 records, but only 18 of 431 three-letter prefixes do.

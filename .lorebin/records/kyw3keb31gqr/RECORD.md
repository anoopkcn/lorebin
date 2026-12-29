# Show at least four characters of a short ID and highlight the part that is unique

- TYPE: rule
- CREATED: 2026-12-27T09:58:26.430Z
- UPDATED: 2026-12-29T04:17:54.942Z
- TAGS: cli
- FILES: src/storage/Registry.zig, src/interfaces/cli/Output.zig, src/Overview.zig
- SOURCE: 8hpyejj22aek
- ACTION: {"id":"kyw3keb31gqr","action":"create","statement":"6d3698b3fd9e5286a3a66a93a38a2bd703a8d03ec0d02ee7489a21ee67b3b1b1","created":{"at":"2026-12-27T09:58:26.430Z","actor":"akc"},"data":{}}
- ACTION: {"id":"442tgzv7gqfy","action":"edit","statement":"636a927d9155a8fdfdbdf9029bd7cfbafd635eabd9557829bb50ba6dcc617cba","created":{"at":"2026-12-29T04:17:54.942Z","actor":"akc"},"data":{}}

In a terminal, lists and search results show four characters of an ID, or more when needed to tell it apart. Pages and messages after a write show the full ID. The shortest part that finds the item is cyan and the rest is dim. A highlighted part must resolve when typed on its own. A lone `s` is never highlighted when the project has suggestions, because it also matches their `s-` IDs.

Piped text uses the same layout with full IDs. Quiet and JSON output keep their format. A checkout joined to a shared host shows the whole short ID in cyan. Sending the highlight length to it would add a response field, and clients of the same API version reject unknown fields.

## Rationale

On 2026-12-27 this project had 268 records. 66 of them shared their first two characters with another record, 4 shared three and none shared four. With 32 possible characters, about 62% of 1,000 records would share two characters. A two-character ID that someone noted down would also stop working as records are added. The highlight shows how little to type without making the displayed ID short-lived.

## Recheck

Reconsider the minimum of four if a project grows past about 5,000 records, where about 24 records would share four characters.

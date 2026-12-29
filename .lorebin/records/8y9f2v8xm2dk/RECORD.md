# Show each item the same way in every command and keep colors subtle

- TYPE: rule
- CREATED: 2026-12-29T04:17:10.135Z
- UPDATED: 2026-12-29T04:17:10.135Z
- SLUG: output-style
- TAGS: cli
- FILES: src/interfaces/cli/Output.zig
- EXTENDS: kyw3keb31gqr
- ACTION: {"id":"8y9f2v8xm2dk","action":"create","statement":"8d6566448335c5f41a1cfd0dd136672ab729833a84b5f45b70838a35268c8946","created":{"at":"2026-12-29T04:17:10.135Z","actor":"akc"},"data":{}}

Show what the reader asked for, then what needs attention, then stop. Every text output uses one of four shapes:

- Row: ID, type and title with one space between them. A slug goes at the end after a middle dot. Long titles wrap and are never cut.
- Entry: a row followed by labelled lines. Everything below the title has a label, such as Slug, Updated or Passage.
- Page: the same row with the full ID, then state and dates, then headed sections with their text indented by two spaces.
- Receipt: a past-tense word and the row with the full ID in a terminal. Piped, a write prints only the bare ID.

Use no bold. Cyan marks names you can type back, such as IDs and slugs. A dim magenta marks the type. A dim green marks what was just saved. A dim yellow marks only Review, Needs review and what a dry run would do. Red marks a failure. Labels and advice from Lorebin itself are gray. Record content and results use the normal text color.

Never rely on color alone. Without color, put brackets around the type. Piped text uses the same layout with full IDs. Quiet and JSON output keep their format.

Lists show no dates. Search results show when a record was last updated. Pages show created and updated. Timelines and history show each date with its time. Write dates as 22 Dec 2026 and never as an age.

Leave out what is normal, such as a successful outcome or an available checkout. Show counts instead of long lists and offer --all for the rest.

## Rationale

The same record looked different in show, recall and recall --broad, dates had three formats, and lorebin context cli-help printed 482 lines at 100 columns. On 2026-12-29 the user reviewed mockups of eight outputs and approved this style.

## Recheck

Reconsider wrapping long titles if lists become hard to scan. On 2026-12-29, 17 of 285 titles needed a second line at 100 columns.

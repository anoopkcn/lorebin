# Keep the UPDATED field out of full-text matches for update

- TYPE: fact
- CREATED: 2026-12-15T17:17:29.466Z
- UPDATED: 2026-12-15T17:17:29.466Z
- FILES: src/index.zig, src/ContextQuery.zig, src/preview.zig, src/metadata.zig, tests/cli.sh
- SOURCE: w73r9vy801x4
- ACTION: {"id":"9y4ehm7ay125","action":"create","statement":"f917842c357d37dc4323a6047086e4fcba9908405d7cfeff050acc148fcbefb5","created":{"at":"2026-12-15T17:17:29.466Z"},"data":{}}

An automatically added field can change search results even if the body stays the same. Adding `UPDATED` made `search update` match every newly written record through the Porter tokenizer. The removal test first exposed this when a query still matched after deleting the only relevant title.

Keep the original Markdown for revision hashes, SQL and passage offsets. In the search index, mask just the property name at the byte position recorded by the parser. Skip that same key when scoring a header. A separate preview span keeps subsequent token positions aligned with the original text.

Run `zig build test`. The activity fixture checks that the field alone never matches, that mixed queries give no credit for it and that a real occurrence in a paragraph still matches. The 300-record fixture exercises the preview path and checks a header field that follows the masked name.

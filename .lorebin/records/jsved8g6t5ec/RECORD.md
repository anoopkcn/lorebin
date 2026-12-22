# Saved file hashes let recall compare verified records without git

- TYPE: note
- CREATED: 2026-12-22T16:18:59.226Z
- UPDATED: 2026-12-22T16:18:59.226Z
- TAGS: performance
- FILES: src/verification.zig, src/evidence.zig, src/main.zig
- SOURCE: t8pve57j358b
- DATA: {"recall_with_check_before_ms":33.6,"recall_with_check_after_ms":5.7,"stale_before_ms":63.3,"stale_after_ms":4.7}
- CONTEXT: tool.zig=0.17.1
- ACTION: {"id":"create","action":"create","revision":"cffec760bb6deafe5b7e7d31cfb958c3a587831597fa126834b22ef12e916498","created":{"at":"2026-12-22T16:18:59.226Z","actor":"akc"},"data":{}}

A check saved with the current time now writes one 'Observed file: HASH PATH' line for each input, or for each of the record's files when no input is named. 'Observed file: missing PATH' marks a file that was absent, which otherwise sent every later comparison back to git. Hashes ignore CRLF differences in text files. Symlinks and files over 4 MB get no hash and use git. The --staged and --since comparisons still use git because they ask about git state. Older records and date-only checks keep the git path until someone checks them again. Do not re-verify records in bulk just to gain speed, since that would claim checks nobody ran. Timings are means over 24 title queries in a scratch copy where all 72 checked records were re-verified.

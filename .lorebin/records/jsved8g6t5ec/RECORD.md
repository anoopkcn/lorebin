# Saved file hashes let recall compare verified records without git

- TYPE: note
- CREATED: 2026-12-22T16:18:59.226Z
- UPDATED: 2026-12-22T18:20:29.886Z
- TAGS: performance
- FILES: src/verification.zig, src/evidence.zig, src/main.zig
- SOURCE: t8pve57j358b
- DATA: {"recall_with_check_before_ms":33.6,"recall_with_check_after_ms":5.7,"stale_before_ms":63.3,"stale_after_ms":4.7}
- CONTEXT: tool.zig=0.17.1
- ACTION: {"id":"jsved8g6t5ec","action":"create","statement":"8600a263e2f9bb8a831965394bdb67dd282ade872742fe8715cc8617117bc93c","created":{"at":"2026-12-22T16:18:59.226Z","actor":"akc"},"data":{}}
- ACTION: {"id":"6pdg0c3d5j65","action":"edit","statement":"4eaac102847386e11943fb8165c62bfe7f286cd48707356d86934eeea2275239","created":{"at":"2026-12-22T18:20:29.886Z","actor":"akc"},"data":{}}

A check saved with the current time stores a hash for each input, or for each of the record's files when no input is named. The hashes sit in the data of the check's ACTION line as "files", next to "checked_at", which names the check they belong to. A null hash marks a file that was absent, which otherwise sent every later comparison back to git. Each hash is the first 16 characters of a BLAKE3 hash. The first version wrote full hashes as lines in the check section, which cluttered the record. The client still sends them there and the writer moves them, so drafts and joined checkouts work without a new request field. The index blanks ACTION lines, so it keeps the hashes in the checked_files column. Hashes ignore CRLF differences in text files. Symlinks and files over 4 MB get no hash and use git. The --staged and --since comparisons still use git because they ask about git state. Older records and date-only checks keep the git path until someone checks them again. Do not re-verify records in bulk just to gain speed, since that would claim checks nobody ran. Timings are means over 24 title queries in a scratch copy where all 72 checked records were re-verified.

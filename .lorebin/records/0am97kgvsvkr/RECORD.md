# Rank the most useful evidence first in text recall

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-17T23:17:48.634Z
- UPDATED: 2026-12-17T23:30:01.206Z
- FILES: src/memory.zig, tests/memory.sh
- SOURCE: nrdx86zy1zsh

## Resolution

Text recall can now promote notes that share a distinctive word and cover different parts of a question. Equal matches can favor the passage with the closer query terms. The same ranking applies with a one-result limit. See 9qd73mwddarb for the comparison and remaining miss.

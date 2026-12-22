# Give each pair of memory types exactly one link verb

- TYPE: rule
- CREATED: 2026-12-21T23:27:19.227Z
- UPDATED: 2026-12-21T23:27:19.227Z
- FILES: src/Record.zig, src/graph.zig, src/coordination.zig
- ACTION: {"id":"create","action":"create","revision":"78a6822f139d169e4bfb7fe155073805829edb7dcdcfb18db9bd873c65d092fc","created":{"at":"2026-12-21T23:27:19.227Z","actor":"akc"},"data":{}}

The two memory types choose the verb and no pair has alternatives. Rule extends rule, task requires task, fact qualifies fact and note revisits note. A rule that extends a broader rule on the same subject under narrower conditions takes precedence when they match. Otherwise both rules apply. Only the owner of a shared project can add an extension that takes precedence over an existing rule. Contradicts is a general verb for any two memories that cannot both be true. The verbs overrides and corroborates are removed without aliases, so records that use them must be edited by hand.

## Rationale

Two memories of the same type can agree or conflict, so a default verb should claim neither. Adding stronger alternatives would give people more words to remember and the type checker more cases.

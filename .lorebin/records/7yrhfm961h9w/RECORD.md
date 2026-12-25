# Give each pair of memory types exactly one link verb

- TYPE: rule
- CREATED: 2026-12-21T23:27:19.227Z
- UPDATED: 2026-12-24T03:23:59.286Z
- FILES: src/Record.zig, src/graph.zig, src/coordination.zig
- ACTION: {"id":"7yrhfm961h9w","action":"create","statement":"cf9e30fece583cc72d673a1ef4c8420550c1d9b2df792907e4255f320708d33c","created":{"at":"2026-12-21T23:27:19.227Z","actor":"akc"},"data":{}}
- EXTENDS: b8j81jbhndbk
- ACTION: {"id":"9cdng81523fx","action":"edit","statement":"39394aa2250e759330e0287c6de2c0b11bd28fb863784ad5cdf91f3a91cd25ed","created":{"at":"2026-12-22T00:46:02.387Z","actor":"akc"},"data":{}}
- EXTENDS: b9hbs47fz8t1
- ACTION: {"id":"gnjqfv3r2x1z","action":"edit","statement":"a0164093fd0e285c52ebe9328c0d289bf16a3f7dece9b688fbdc3815a69b8080","created":{"at":"2026-12-22T00:46:02.414Z","actor":"akc"},"data":{}}
- ACTION: {"id":"50gd69c3m9fv","action":"edit","statement":"178a433e32d9649ac88163b2cfb60dbb5a2185f6198855e64d8bb45633e123e3","created":{"at":"2026-12-24T03:23:59.286Z","actor":"akc"},"data":{}}

The two memory types choose the verb and no pair has alternatives. Rule extends rule, task requires task, fact qualifies fact and note revisits note. A rule that extends a broader rule on the same subject under narrower conditions takes precedence when they match. Otherwise both rules apply. Only the owner of a shared project can add an extension that takes precedence over an existing rule. Only two facts can contradict each other. Record the conflict as a property of qualifies. A fact, note or rule can replace a memory of the same type, subject and conditions. Mark the existing qualifies, revisits or extends link with supersedes. A rule can mark a fact it assumes as a constraint. Use a citation when the only claim is where information came from. The verbs overrides and corroborates are removed without aliases, so records that use them must be edited by hand.

## Rationale

Two memories of the same type can agree or conflict, so a default verb should claim neither. Adding stronger alternatives would give people more words to remember and the type checker more cases.

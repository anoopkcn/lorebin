# Give each pair of memory types exactly one link verb

- TYPE: rule
- CREATED: 2026-12-21T23:27:19.227Z
- UPDATED: 2026-12-24T03:23:59.286Z
- FILES: src/Record.zig, src/graph.zig, src/coordination.zig
- ACTION: {"id":"create","action":"create","revision":"78a6822f139d169e4bfb7fe155073805829edb7dcdcfb18db9bd873c65d092fc","created":{"at":"2026-12-21T23:27:19.227Z","actor":"akc"},"data":{}}
- EXTENDS: b8j81jbhndbk
- ACTION: {"id":"9cdng81523fx","action":"edit","revision":"7116e189e63784e28019b15024837fd50bf55ac04c33e27e91f5238548449a76","created":{"at":"2026-12-22T00:46:02.387Z","actor":"akc"},"data":{}}
- EXTENDS: b9hbs47fz8t1
- ACTION: {"id":"gnjqfv3r2x1z","action":"edit","revision":"ebc82d17cf6c94412fffd8dd3eb97a61450dd103ed39eec036fb161b4340d85f","created":{"at":"2026-12-22T00:46:02.414Z","actor":"akc"},"data":{}}
- ACTION: {"id":"50gd69c3m9fv","action":"edit","revision":"31ecd1972a24e3a954924f3946e409f044f7732afd95c0a74b86c18730084825","created":{"at":"2026-12-24T03:23:59.286Z","actor":"akc"},"data":{}}

The two memory types choose the verb and no pair has alternatives. Rule extends rule, task requires task, fact qualifies fact and note revisits note. A rule that extends a broader rule on the same subject under narrower conditions takes precedence when they match. Otherwise both rules apply. Only the owner of a shared project can add an extension that takes precedence over an existing rule. Only two facts can contradict each other. Record the conflict as a property of qualifies. A fact, note or rule can replace a memory of the same type, subject and conditions. Mark the existing qualifies, revisits or extends link with supersedes. A rule can mark a fact it assumes as a constraint. Use a citation when the only claim is where information came from. The verbs overrides and corroborates are removed without aliases, so records that use them must be edited by hand.

## Rationale

Two memories of the same type can agree or conflict, so a default verb should claim neither. Adding stronger alternatives would give people more words to remember and the type checker more cases.

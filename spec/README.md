# Temporal Memory Protocol

**Version 0.1, experimental draft**

The Temporal Memory Protocol (TMP) defines how tools interpret project memories as they change. Given the same accepted history, the same point in that history and the same conditions, two readers should agree on which statements are current, which evidence applies, which decisions are in force and which prerequisites have been met.

This draft specifies the memory model. A tool can store it in files, tables or an event log. Transport, storage layout, authentication, search ranking and the syntax of a public exchange format are outside this draft. The [executable examples](examples.json) use a small test notation. [Lorebin's implementation](../README.md#review-evidence-and-decisions) evaluates the current project view. Reconstructing arbitrary historical project views remains future work.

## 1. A history in five steps

A studio keeps source files for seven days. The policy assumes that every export finishes within a week.

| Step | What someone records | What a reader can conclude |
| --- | --- | --- |
| 1 | A note reports that one export took four days. A reviewer assesses it against the seven-day fact. | The observation is consistent with the claim. One run cannot establish the universal claim. |
| 2 | A corrected note replaces the first. The same export took nine days. | The original comparison is historical. The new note has no assessment yet. |
| 3 | The reviewer assesses the corrected note against the fact. | The new assessment is contrary. The seven-day policy remains in force. |
| 4 | The policy owner places the studio rule on hold. | Automatic selection for the studio needs an explicit fallback decision. The observation and both comparisons remain accessible. |
| 5 | The team cancels the task to authorize a cleanup change. | The task ended. Work requiring that authorization still lacks its prerequisite. |

A reader asking about step 1 must see the evidence as it stood then. Later corrections can explain why that evidence is no longer current.

## 2. Identity and time

A project is a namespace for memory and action identifiers. An identifier is opaque, unique within its namespace and never reused. A reference across projects includes the originating project. A memory has one stable identifier, one immutable type, a sequence of content revisions, outgoing links and one timeline.

A writer must preserve the distinctions below. One identifier can serve several roles when the corresponding items always begin together.

| Reference | What it identifies | When it changes |
| --- | --- | --- |
| Memory | The continuing item | A distinct item gets a new identity. |
| Statement | The exact content that someone asserted or approved | A substantive revision creates a new statement. |
| Action | A particular occurrence, such as a comparison or hold | Each new occurrence gets its own identity. |
| Generation | The accepted state a writer read before a change | Every accepted change advances it, including timeline activity. |

Content includes the text, subject, structured values, units, observed conditions and other information that determines meaning. An issuer can also provide labels, citations and provenance. Tags, display names and unrelated activity leave the statement unchanged. Changing a number, condition, criterion or substantive wording requires a new statement. If a reader cannot establish that an edit preserved meaning, it must withhold current use of the old comparison until review. Identical text published again after withdrawal receives a fresh identity.

A project supplies a stable order of accepted changes. Each change records an actor, a recording time, its affected item and enough information to identify the versions it concerns. Readers reconstruct a view by applying the prefix through the requested position, including only changes accepted by then. An observation can describe an earlier occurrence. Its occurrence time never moves a later correction into an earlier prefix. Equal wall-clock timestamps do not break ties. Use the accepted order.

For example, a log recorded on Friday can correct a reading taken on Monday. A query through Wednesday still returns the earlier reading. A query through Friday can show the correction and identify the original as historical.

Before applying a change, the authority must check permission, target identities, the expected generation of each affected item and any statement or approval references on which the operation depends. Acceptance is atomic. A stale or invalid request has no effect. A repeated request must never apply the same change twice. A reader missing part of the relevant history reports `unavailable`. A reader with incompatible accepted alternatives reports `conflict`. Neither condition permits guessing a winner from a timestamp.

## 3. Four memory types

| Type | Meaning | Example |
| --- | --- | --- |
| `task` | Work someone intends to carry out | Obtain approval to change cleanup. |
| `note` | A particular observation or event | Export 24 took nine days. |
| `fact` | A reusable claim that evidence can test | Studio exports finish within seven days. |
| `rule` | A choice approved for a specific purpose or scope | Keep studio sources for seven days. |

An item can be proposed before publication. Proposals and drafts have no effect on current decisions, evidence or replacements. Authorized publication makes the initial statement current and records its creation. For a rule, that publication is also its approval. A substantive rule revision requires fresh approval. A fact's type makes no guarantee of truth.

## 4. Relationships

The ordered pair of endpoint types determines the verb. Read from the source row to the target column. A link asserts its own direction only. A reverse lookup does not assert an inverse link.

| From / To | Task | Note | Fact | Rule |
| --- | --- | --- | --- | --- |
| Task | requires | produces | tests | implements |
| Note | prompts | revisits | supports | assesses |
| Fact | guides | explains | qualifies | informs |
| Rule | mandates | governs | assumes | extends |

For example, a task can test a fact and produce a note. The note can support the fact. The task's closure alone establishes neither the measurement nor its significance. A note that `assesses` a rule reports on compliance. The `assess` action in section 6 compares a measurement with a fact.

These properties refine an existing link. A writer must reject a property outside its permitted pair. Compatible properties can coexist. For example, a fact can both contradict and supersede another fact.

| Property | Permitted link | Meaning |
| --- | --- | --- |
| `supersedes` | `revisits`, `qualifies` or `extends` | The source takes the target's place in the same subject and conditions. |
| `contradicts` | `qualifies` | The author asserts that the two facts conflict. |
| `constraint` | `assumes` | The rule must respect the named fact as a limit. |
| `revision` | `supports` | The support concerns a specific statement of the target fact. |

Citations can identify sources, including exact versions, without asserting a typed relationship. No link automatically creates a judgment, closes work or authorizes a rule. Reject self-links and cycles of prerequisites, rule extensions or replacements.

### Revision, replacement and withdrawal

- A revision expresses a change within one memory. Keep the prior statement addressable.
- A replacement names a distinct successor of the same type. The subjects and condition maps must match. A new measurement can revisit an old one without replacing it.
- A withdrawal ends the issuer's endorsement of one identified statement, assessment or rule approval. It needs no successor. Record it on the target's timeline, or on its fact's timeline for an assessment. Preserve the target and the reason when given. Withdrawal is terminal for that identity.

A corrected measurement in a different environment cannot supersede the old note across scopes. Withdraw the mislabeled statement and identify the corrected note in the withdrawal. A `revisits` link can preserve the connection between runs.

Resolve accepted replacements before testing whether an item is usable. Follow the chain through its last approved successor. A paused, withdrawn or missing successor cannot revive a predecessor. A withdrawn item can later acquire a successor while retaining its withdrawal history. Competing successors require a decision. A cycle in imported history is a conflict. An inaccessible successor leaves the result unavailable.

## 5. The shared timeline

An action belongs to one memory and identifies the statement it concerns. Individual actions can be cited. The timeline preserves the accepted order of creation, starts, completions and later decisions. A compact implementation that stores a single action with several timestamps must preserve enough ordering information to reconstruct intermediate views.

| Phase at the requested position | Condition |
| --- | --- |
| Planned | Created, with no start or ending |
| In progress | Started, with no ending |
| Ended | Succeeded, failed or was cancelled |

A plan may carry a due time, a condition to watch or a prerequisite. A changed-value trigger requires a known value different from its baseline. A missing value leaves it waiting. A due date never bypasses an unmet trigger. A planned action can be cancelled before it starts. An instantaneous action starts and ends in one accepted change.

The outcome describes execution. A successful comparison can report an adverse result. A failed operation supplies no judgment. Recording a verification preserves the circumstances of a check. It cannot alone determine how the result bears on a claim. A plan or custom action named after a protected operation has no authority to perform that operation.

## 6. Evidence on a fact

A successful `assess` action must identify one exact fact statement, one exact note statement, the reviewer and one judgment. The comparison belongs to the fact. Keep one authoritative record of it. A reader can index it in either direction.

| Judgment | Meaning |
| --- | --- |
| `consistent` | The measured behavior meets the stated criterion. |
| `contrary` | The measured behavior misses it. |
| `inconclusive` | The attempt supplied no usable comparison. |

The absence of an assessment means no comparison was recorded. Preserve independent judgments, including disagreements. A reviewer can withdraw a specific judgment without withdrawing either endpoint or another reviewer's judgment. Correcting a judgment requires a fresh comparison with its own identifier.

### Currency and applicability

Report the original judgment and its standing separately. If the assessment itself was withdrawn, report `withdrawn`. Otherwise, a known replacement, withdrawal or substantive revision of either endpoint makes the comparison `historical`. If neither condition is established and a required reference is missing, report `unavailable`. If both original statements remain current, the comparison is `current`. No assessment transfers to a successor. Retain the reasons when more than one condition applies.

For a current comparison, evaluate applicability against a question. Conditions are maps of names to known, nonempty string values. Compare names and values exactly. The fact and the question together supply the required conditions. The note supplies the observed conditions.

1. If the fact and the question disagree on a key, or any known observation differs from a requirement, return `elsewhere`.
2. If there are no requirements or the note lacks any required value, return `unknown`.
3. Otherwise return `here`. Extra observations describe that run only.

For example, nine days exceeds seven even if the run's site is missing. The judgment is `contrary` and applicability is `unknown` for the studio. A missing reading instead warrants `inconclusive`. Replacing adverse evidence opens a question for review. It supplies no new favorable evidence. TMP assigns no confidence score and defines no automatic vote, truth change or policy revocation.

## 7. Authority on a rule

A rule approval identifies its exact statement and the act that authorized it. A rule resolver must distinguish these transitions.

| Current state | Authorized change | Result |
| --- | --- | --- |
| Active | Start a hold | Paused under that hold's ID |
| Paused | Release the exact open hold | Active under the original approval |
| Active or paused | Withdraw this approval | Withdrawn permanently |

Reject all other transitions on that approval. Starting a hold and releasing it delimit one interval. A release must cite the open hold, even if the same person placed an earlier one. This draft supports one open hold per approval. A proposed hold, a generic cancellation, a deadline or contrary evidence cannot release it.

### Selecting an approved value

Resolve one subject at a time. Compare each required condition with the question. A known mismatch excludes that scope. A missing condition that could change the choice gives `unknown`. An empty rule scope applies generally. First follow approved replacements, retaining any unresolved cases.

A narrower rule overrides a broader one only through an explicit `extends` link to the relevant base approval. A narrower scope contains all the base conditions and adds at least one. The exception must preserve the base value's field names and types. When the base approval changes, review the exception before relying on it again. A switch back to identical values cannot restore the old binding.

For a single applicable exception over a known active base, use these answers.

| Exception | Instruction on its hold or withdrawal | Result in its scope |
| --- | --- | --- |
| Active, with a matching base approval | None | Use the exception. |
| Paused or withdrawn | Use the exact active base approval | Use that base and identify the decision authorizing fallback. |
| Paused or withdrawn | Block automatic selection | Return `blocked`. |
| Paused or withdrawn | Omitted, or names an obsolete approval | Return `review`. |

Explicit blocking remains in force if the base changes. A release clears the hold's instructions. A withdrawal taking effect during a hold supplies its own instructions. A fresh scoped approval can subsequently replace the withdrawn decision. Outside the exception, evaluate the base normally.

A paused or withdrawn base supplies no value on its own. A dependent exception whose base cannot be confirmed requires review or an unavailable result if history is missing. If several applicable choices remain without defined precedence, report conflict for incompatible values or instructions. If all authorize the same value, identify all authorizing approvals. Return no value while a relevant choice is unresolved. A resolver that cannot handle a more complex hierarchy must report that limitation.

## 8. Work on a task

Tasks start open. A workflow can require submission, approval, independent review or changes before closure. Reviews must identify the submission they concern. A later substantive change to that submission requires fresh review. Cancelling an individual plan does not close its task.

A closure records both a successful operation and the result of the work. Reopening ends that closure's effect on future queries and preserves its history.

| Current task state | A trigger waiting for closure can run | A `requires` prerequisite is satisfied |
| --- | --- | --- |
| Open or reopened | No | No |
| Closed with work completed | Yes | Yes |
| Closed with work cancelled | Yes | No |
| Imported as closed with an unknown outcome | Yes | No |

When importing a closed task whose outcome is missing, record `unknown` and preserve any known closure time. If the time is missing too, identify the import time separately and leave the original closure time unknown. A coordinator can explicitly revise a dependency. Cancellation alone cannot waive one. Completing a task that tests a fact does not create an observation or assessment.

## 9. Implementation and conformance

A reader must preserve identities, types, link direction, history and the distinction between an action and its consequences. It must indicate when a requested interpretation is unsupported or unavailable. It must never silently discard an unknown decision and present the previous state as current.

A tool can implement evidence review, rule resolution or task coordination independently. It should state which behaviors it provides. For each supported behavior it must reproduce the relevant answers for the same history and conditions. Permissions are supplied by the project. This draft assumes a single authority ordering accepted changes. It leaves concurrent branch reconciliation, simultaneous independent holds and retroactive changes to future work.

### Reading the examples

The [examples](examples.json) give portable inputs and expected answers for selected cases. The [test reader](examples.test.cjs) demonstrates those cases using Node.js. Passing these examples checks a subset of the draft. It does not certify a complete implementation.

- In `histories`, each initial item is published and its first statement uses its item ID. The steps are authorized and ordered. Compare the listed items immediately after each step. An `id` identifies the result of that step, such as a new statement, successor, assessment or hold. A `revise` step changes meaning. A `tag` step changes only a label. A `supersede` step publishes a same-scope successor with the corresponding link property.
- In `applicability`, compare the three condition maps and return the expected scope for a current assessment.
- In `rules`, one active base and one local exception exist. Only the local owner can change the exception. Its generation starts at zero. Each request supplies an expected generation. Compare the four output fields in order, namely request disposition, exception state, new generation and local selection. The reserved instruction `block` requests manual review. Other fallback values name exact approvals. An omitted instruction gives no permission.
- In `tasks`, begin open, apply each result or reopening, then answer both the closure and prerequisite questions.

```sh
node --test spec/examples.test.cjs
```

### Checking Lorebin

Run the same histories, rule decisions and task cases against a local build. The [CLI checks](check-lorebin.cjs) use temporary projects and a local Unix socket for the permission test. They also compare Lorebin with the draft reader for all 729 combinations of two condition keys, each absent or set to one of two values on the fact, note and query.

```sh
zig build
node --test spec/check-lorebin.cjs
```

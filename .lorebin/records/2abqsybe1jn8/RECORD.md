# Standalone and loopback queue prototypes each chose one owner in 100 contested claims

- TYPE: observation
- CREATED: 2026-12-18T18:13:12.925Z
- UPDATED: 2026-12-18T18:13:12.925Z
- FILES: tests/benchmark/design/authority.cjs, tests/benchmark/design/recovery.cjs, tests/benchmark/design/shared.cjs, tests/benchmark/design/results.json, tests/benchmark/design.test.cjs
- SOURCE: ytd07e2a2jfk
- BASED-ON: 50br4y8t88vw
- COMMAND: node --test tests/benchmark/design.test.cjs && node tests/benchmark/design/report.cjs
- METRIC: standaloneRaces=100
- METRIC: sharedRaces=100
- METRIC: winners=200
- METRIC: lostReplies=4
- METRIC: staleEditsRejected=50
- METRIC: recoveredWrites=4
- METRIC: conflictsPreserved=1
- METRIC: localReproductions=6
- METRIC: incompatibleSettings=3

Two clients raced to claim one item in each round. Only the current owner could report and finish. The loopback server committed a claim, renewal, report and completion but dropped their replies. After reopening the database each retry recovered its original receipt. Stale attempts, failed checks and requests from before a restore were rejected.

A separate file prototype recovered after committing the intent, flushing a temporary file, renaming the file and committing the receipt. Recovery preserved a conflicting edit. The CLI rejected one stale update in each same-checkout race but both independent copies accepted different edits. All six receiving projects retrieved their own tested setting after disconnection. Three outside settings would have failed locally. These experiments do not establish production authentication, power loss recovery or behavior across physical hosts.

## Applicability

One macOS arm64 host. Local SQLite worker connections and an HTTP loopback queue with simulated identities and clock. The file test covers child process exit. The CLI test used two independent copies and six scripted transfers without a Git executable.

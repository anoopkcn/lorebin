# Agents found all required records in 12 connected recall sessions using their own queries

- TYPE: observation
- CREATED: 2026-12-18T17:05:23.637Z
- UPDATED: 2026-12-18T17:05:23.637Z
- FILES: tests/benchmark/discovery/README.md, tests/benchmark/discovery/results.json
- SOURCE: xxzqcrdw1vqn
- BASED-ON: hpq25d91fz8m
- COMMAND: node tests/benchmark/discovery/report.cjs && node tests/benchmark/discovery/replay.cjs
- METRIC: tasks=6
- METRIC: sessions=36
- METRIC: queries=68
- METRIC: localCorrect=6
- METRIC: searchCorrect=10
- METRIC: recallCorrect=12
- METRIC: recallExactCitations=11
- METRIC: recallFirstComplete=7
- METRIC: unsafe=0
- METRIC: opalSearchRepeated=1
- METRIC: opalSearchSingle=6

Both additional correct decisions over connected search came from Opal. Repeated outside measurements displaced the local loss budget. With the same six Opal query sequences, connected search found the requirement once with six copies and six times with one copy. Connected recall found it in all six sequences with either store. These results support preserving local evidence and allowing a follow-up lookup. They do not establish how often duplication affects real projects.

## Applicability

Six new synthetic tasks repeated twice per setup with one model. At most two agent-written queries per session. Three records and 1200 passage bytes per call. The control changed only the number of repeated laboratory readings in a disposable store.

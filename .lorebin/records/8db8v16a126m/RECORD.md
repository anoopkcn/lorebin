# A fixed reader answered 52 of 64 histories correctly with paired evidence

- TYPE: observation
- CREATED: 2026-12-17T22:00:43.700Z
- UPDATED: 2026-12-17T22:00:43.700Z
- FILES: benchmark/adapters/reader.cjs, benchmark/report.cjs
- SOURCE: 1vsjchk0spyc
- COMMAND: node benchmark run answer benchmark/adapters/reader.cjs --context RANKING --out RUN
- METRIC: histories=64
- METRIC: beforeCorrect=43
- METRIC: afterCorrect=52
- METRIC: beforeGrounded=34
- METRIC: afterGrounded=40
- METRIC: beforeTokens=11653
- METRIC: afterTokens=11630
- METRIC: beforeInvalid=1
- METRIC: afterInvalid=2
- METRIC: abstainedOnGaps=7
- METRIC: gaps=12

At most three notes and 2400 bytes reached the reader. It answered 12 of the 15 newly complete histories correctly and cited the exact supporting notes on six. Numeric strings counted as invalid. The same reader got 59 answers right and cited 52 exactly when given only the minimum evidence. These runs measure fixed inputs. They do not measure an agent searching on its own.

## Applicability

Standard pack, one gpt-5.4-nano-2026-03-17 answer per history and ranking with reasoning disabled and a 160-token output limit. The benchmark supplied the retrieved notes. No retries or tool calls.

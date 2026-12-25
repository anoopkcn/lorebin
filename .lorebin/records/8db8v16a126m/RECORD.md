# A fixed reader answered 52 of 64 histories correctly with paired evidence

- TYPE: note
- CREATED: 2026-12-17T22:00:43.700Z
- UPDATED: 2026-12-17T22:00:43.700Z
- FILES: benchmark/adapters/reader.cjs, benchmark/report.cjs
- SOURCE: 1vsjchk0spyc
- COMMAND: node benchmark run answer benchmark/adapters/reader.cjs --context RANKING --out RUN
- DATA: {"histories":64,"beforeCorrect":43,"afterCorrect":52,"beforeGrounded":34,"afterGrounded":40,"beforeTokens":11653,"afterTokens":11630,"beforeInvalid":1,"afterInvalid":2,"abstainedOnGaps":7,"gaps":12}
- ACTION: {"id":"8db8v16a126m","action":"create","statement":"c455f9bb085be46812fc5c8931d749dff9a67a99b7658c9825f264fbd22a7a2f","created":{"at":"2026-12-17T22:00:43.700Z"},"data":{"command":"node benchmark run answer benchmark/adapters/reader.cjs --context RANKING --out RUN"}}

At most three notes and 2400 bytes reached the reader. It answered 12 of the 15 newly complete histories correctly and cited the exact supporting notes on six. Numeric strings counted as invalid. The same reader got 59 answers right and cited 52 exactly when given only the minimum evidence. These runs measure fixed inputs. They do not measure an agent searching on its own.

## Applicability

Standard pack, one gpt-5.4-nano-2026-03-17 answer per history and ranking with reasoning disabled and a 160-token output limit. The benchmark supplied the retrieved notes. No retries or tool calls.

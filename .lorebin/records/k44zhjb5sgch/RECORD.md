# Reader accuracy rose to 32 of 48 but five missing answers still prompted guesses

- TYPE: observation
- CREATED: 2026-12-18T00:39:15.068Z
- UPDATED: 2026-12-18T00:39:15.068Z
- FILES: benchmark/adapters/reader.cjs
- SOURCE: 3s0anxwtefr0
- BASED-ON: z5q68gdxxg08, t0chf31dzbfx
- COMMAND: node benchmark run answer benchmark/adapters/reader.cjs --context "$run/lorebin.json" --pack benchmark/packs/engineering.json --label Candidate --out "$run/reader.json"
- METRIC: cases=48
- METRIC: correctBefore=23
- METRIC: correct=32
- METRIC: groundedBefore=17
- METRIC: grounded=21
- METRIC: conflicts=3
- METRIC: abstained=4
- METRIC: unknown=9
- METRIC: tokensBefore=8790
- METRIC: tokens=8812

The reader answered all three conflicts correctly. It abstained on four of nine histories with missing information, the same count as before. Five cases gained exact support. One lost exact support despite identical retrieved notes. A single run cannot isolate model variation from retrieval effects.

## Applicability

One gpt-5.4-nano-2026-03-17 answer per history. The run variable names the engineering output directory. The final CLI reproduced all 48 ordered inputs.

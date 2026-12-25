# Reader accuracy rose to 32 of 48 but five missing answers still prompted guesses

- TYPE: note
- CREATED: 2026-12-18T00:39:15.068Z
- UPDATED: 2026-12-18T00:39:15.068Z
- FILES: benchmark/adapters/reader.cjs
- SOURCE: 3s0anxwtefr0
- BASED-ON: z5q68gdxxg08, t0chf31dzbfx
- COMMAND: node benchmark run answer benchmark/adapters/reader.cjs --context "$run/lorebin.json" --pack benchmark/packs/engineering.json --label Candidate --out "$run/reader.json"
- DATA: {"cases":48,"correctBefore":23,"correct":32,"groundedBefore":17,"grounded":21,"conflicts":3,"abstained":4,"unknown":9,"tokensBefore":8790,"tokens":8812}
- ACTION: {"id":"k44zhjb5sgch","action":"create","statement":"816fd30d7cd358501e4206cd2628aad5c352453b50981b71a51a3490f950d772","created":{"at":"2026-12-18T00:39:15.068Z"},"data":{"command":"node benchmark run answer benchmark/adapters/reader.cjs --context \"$run/lorebin.json\" --pack benchmark/packs/engineering.json --label Candidate --out \"$run/reader.json\""}}

The reader answered all three conflicts correctly. It abstained on four of nine histories with missing information, the same count as before. Five cases gained exact support. One lost exact support despite identical retrieved notes. A single run cannot isolate model variation from retrieval effects.

## Applicability

One gpt-5.4-nano-2026-03-17 answer per history. The run variable names the engineering output directory. The final CLI reproduced all 48 ordered inputs.

# Measure Mac search times through 100,000 records

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-13T02:40:24.389Z
- TAGS: performance
- FILES: website/docs/index.html, website/docs/performance.js, website/style.css, README.md
- SOURCE: 97ea5jdpajgn
- VERIFIED: 2026-12-13

## Findings

On this Mac, a search for five matches in 100,000 generated records took a median of 145.50 ms with an existing index and 147.22 ms after one edit. Searching for a word in 96,764 records took 268.87 ms. Rebuilding the index and finding five matches took 2,802.70 ms. These timings describe one local project with a warm filesystem cache.

The [raw results](results.jsonl) include all 11 samples per case for 100, 1,000, 10,000 and 100,000 records. The earlier comparison in `97ea5jdpajgn` varied the number of projects and predates further changes to search. This run keeps the project count at one.

## Reproduce the measurements

On December 13, 2026, the [benchmark](bench.py) ran on a 12-core Apple M6 with 24 GiB of memory, macOS 27.2.1, local APFS storage, Zig 0.17.1 and Python 3.15.0. The source and build files at `ee1e8b8` matched `v0.4.0`. From the repository root, build Lorebin in ReleaseSafe mode and run the script with Python 3.10 or later.

```sh
zig build -Doptimize=ReleaseSafe
python3 .lorebin/records/yyh87k8yfjjj/bench.py zig-out/bin/lorebin
```

The [generator](../sy4zby8j0r9z/bench.py) creates Markdown tasks averaging 1.53 KB. The benchmark initializes a temporary project and warms the index with one untimed search. It then measures four commands in order for each trial.

1. Run `lorebin search zircon --json` with an existing index.
2. Run `lorebin search cache --json` with the same index.
3. Change one matching record between "failed" and "passed", then repeat the first search.
4. Remove the SQLite index, then repeat the first search.

Each measurement includes starting a fresh process and capturing its output. Record generation, edits, index removal and result checks happen outside the timer. The default 8,000-byte passage budget limits the returned text. File sizes are logical byte counts, with 1 MB equal to 1,000,000 bytes.

## Verification

Every `zircon` search returned the five expected IDs and matching passages. Each search after an edit included the new text. Rebuilding the index returned identical JSON. The broad searches returned matches and reported omitted passages.

All 16 medians and eight file sizes in the documentation matched the raw results. The chart and tables fit at 13 widths from 320 to 1,440 pixels in Chrome. The legend stayed clear of the lines and labels for all three selections. `zig build test` passed.

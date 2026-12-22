# Suggesting unlinked memories after short traces was mostly wrong, with 7 of 40 worth linking

- TYPE: note
- CREATED: 2026-12-22T05:10:55.447Z
- UPDATED: 2026-12-22T05:10:55.475Z
- FILES: src/graph.zig
- CONTEXT: lorebin=0.17.0
- DATA: {"heldBm25Recovered":72,"heldLinksRemoved":180,"heldRecovered":50,"judged":40,"openBm25Recovered":64,"openLinksRemoved":202,"openRecovered":65,"randomJudged":15,"randomWorthLinking":1,"sameTopicOnly":32,"worthLinking":7}
- COMMAND: node benchmark/offline/run.cjs --only trace
- ACTION: {"id":"create","action":"create","revision":"5d4cdb21ac89c75291346f8632e5139ffae4ca01d3c5fe8ab70e600fff1042c9","created":{"at":"2026-12-22T05:10:55.447Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only trace"}}
- REVISITS: 51kb7y7796hn
- ACTION: {"id":"48g0gwx6maew","action":"edit","revision":"b18dff0552a58433f07d8e5b65d762caddccf7df1f02a059435eade1166df85b","created":{"at":"2026-12-22T05:10:55.475Z","actor":"akc"},"data":{}}

The experiment ranked unlinked memories by shared text, mentioned IDs and creation time, and showed up to three when a trace reached at most three others. A model reader judged sampled suggestions without knowing their origin. On held-out links it recovered fewer than a BM25 search on the title showing three records, though it showed about half as many. Similar text finds the same topic, not a reason or an effect. We did not adopt it. The code and the link removal test are on the local branch missing-link-suggestions. The held-out links have now been scored, so a new attempt needs fresh ones.

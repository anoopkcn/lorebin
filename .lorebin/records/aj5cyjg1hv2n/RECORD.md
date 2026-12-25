# Suggesting unlinked memories after short traces was mostly wrong, with 7 of 40 worth linking

- TYPE: note
- CREATED: 2026-12-22T05:10:55.447Z
- UPDATED: 2026-12-22T05:10:55.475Z
- FILES: src/graph.zig
- CONTEXT: lorebin=0.17.0
- DATA: {"heldBm25Recovered":72,"heldLinksRemoved":180,"heldRecovered":50,"judged":40,"openBm25Recovered":64,"openLinksRemoved":202,"openRecovered":65,"randomJudged":15,"randomWorthLinking":1,"sameTopicOnly":32,"worthLinking":7}
- COMMAND: node benchmark/offline/run.cjs --only trace
- ACTION: {"id":"aj5cyjg1hv2n","action":"create","statement":"62d58864528139cbe704f84908ce4617ce12e8ee14ea4fcc2bb574dda2cc89ad","created":{"at":"2026-12-22T05:10:55.447Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only trace"}}
- REVISITS: 51kb7y7796hn
- ACTION: {"id":"48g0gwx6maew","action":"edit","statement":"db758e702863d560420f2946e4674d9b7a76b41a19de157d2991a06d9db104d7","created":{"at":"2026-12-22T05:10:55.475Z","actor":"akc"},"data":{}}

The experiment ranked unlinked memories by shared text, mentioned IDs and creation time, and showed up to three when a trace reached at most three others. A model reader judged sampled suggestions without knowing their origin. On held-out links it recovered fewer than a BM25 search on the title showing three records, though it showed about half as many. Similar text finds the same topic, not a reason or an effect. We did not adopt it. The code and the link removal test are on the local branch missing-link-suggestions. The held-out links have now been scored, so a new attempt needs fresh ones.

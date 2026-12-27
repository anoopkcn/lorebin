# Removal deletes attachments unless something else mentions the record

- TYPE: note
- CREATED: 2026-12-27T01:15:52.980Z
- UPDATED: 2026-12-27T01:15:52.980Z
- CLAIM: c-nk02p90g3qx9
- PRODUCER: akc
- RUN: c-nk02p90g3qx9
- EVENT: nxq1w8f20gbv
- CHECK: passed
- SOURCE: bsj511ejvs6h@a30595d962723d30affe426406eb057e87901c35adc781c17cc0a66ae5fd3f43
- ACTION: {"id":"nxq1w8f20gbv","action":"create","statement":"62b72bae127f463034e9e3714f9b909b48aa02237b9a8aafde4bd5cef75435f1","created":{"at":"2026-12-27T01:15:52.980Z","actor":"akc"},"data":{"producer":"akc","run":"c-nk02p90g3qx9","event":"nxq1w8f20gbv"}}

remove now deletes the whole record directory. The dry run and the JSON report list the attachments, and the text output names each one deleted. The reference scan also reads the attachments of other records, because a script there could use a deleted file. Lorebin finishes an interrupted removal the next time it opens the project state. Attachments are not kept in the project history. A joined checkout keeps files added beside its local copy. On macOS with Zig 0.17.1, 126 unit tests, 19 shell suites and 10 TMP checks passed.

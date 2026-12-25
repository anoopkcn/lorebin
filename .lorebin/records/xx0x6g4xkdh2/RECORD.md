# The checks added in 0.17.0 catch most record mistakes that earlier builds missed

- TYPE: note
- CREATED: 2026-12-22T03:29:21.734Z
- UPDATED: 2026-12-22T03:29:21.734Z
- ASSESSES: dgjskmsb1600
- FILES: benchmark/offline/check.cjs
- CONTEXT: lorebin=0.17.0
- DATA: {"contradictionsBefore":1,"contradictionsReported":16,"contradictionsTotal":16,"exceptionsBlocked":6,"exceptionsTotal":9,"fieldsCaught":42,"fieldsTotal":42,"oneEditNamesCaught":47,"oneEditNamesTotal":48,"twoEditNamesCaught":4,"twoEditNamesTotal":24}
- COMMAND: node benchmark/offline/run.cjs --baseline OLDER --only decide,notice,check
- ACTION: {"id":"xx0x6g4xkdh2","action":"create","statement":"d6a2e8704b76052b24ab2a8c82ccc384c18368777b225e4d79917405e2637686","created":{"at":"2026-12-22T03:29:21.734Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --baseline OLDER --only decide,notice,check"}}

The baseline was the commit before 2a04f6c. It missed every misspelled name, misspelled field and mismatched exception. Decide and Notice did not change between the builds. Still missed are nested or list item types in exceptions, text replaced by null, and most names with two mistakes. One valid new name, gpu.limit beside cpu.limit, drew a suggestion.

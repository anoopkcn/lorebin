# Store connections in the project and ignore them in Git

- TYPE: rule
- CREATED: 2026-12-27T14:20:11.683Z
- UPDATED: 2026-12-27T14:20:11.683Z
- TAGS: connections
- SUBJECT: connections.storage
- CLAIM: c-20mdsbpp13rq
- SOURCE: 8cb50j52gp9h@065da18e033075552ea05ca000cb900b17c98851532b28ad7ac450117b33173c
- ACTION: {"id":"tmawp644vfm9","action":"create","statement":"40c3b7bdbd3a622955ba0189477b6bbd0795e75db35b600e3ea71d3ca02a0e58","created":{"at":"2026-12-27T14:20:11.683Z","actor":"akc"},"data":{}}

Keep a checkout's connections and their descriptions in .lorebin/connections. Have Git ignore that file by default. Keep only checkout locations, preferences, search scope and suggestions in the machine registry. An entry counts as enabled only under a header that names this checkout, so a clone, copy or fork grants nothing until its user connects again.

## Rationale

The user decided this on 2026-12-27. Connections are local to one machine and checkout, so they should not be committed. The project that depends on another knows what it uses, so the description belongs with it.

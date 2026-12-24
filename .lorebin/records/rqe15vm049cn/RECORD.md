# The 16 typed relations carry conflict, replacement and constraint properties

- TYPE: note
- CREATED: 2026-12-24T02:40:18.891Z
- UPDATED: 2026-12-24T03:38:31.281Z
- FILES: src/Record.zig, src/graph.zig, src/measurements.zig, tests/relations.sh
- ASSESSES: 7yrhfm961h9w
- COMMAND: zig build test --summary all
- ACTION: {"id":"create","action":"create","revision":"92f17e21cea5432565fec6f4aa1a948fe770d2e55b44347c21c84dd7435e2524","created":{"at":"2026-12-24T02:40:18.891Z","actor":"akc"},"data":{"command":"zig build test --summary all"}}
- ACTION: {"id":"9zqe81x2e91b","action":"edit","revision":"5ad9a3df305ba96e10ccecf6ba99c9144ad689efa747deb2f2cb32c8b87e6de2","created":{"at":"2026-12-24T03:13:42.569Z","actor":"akc"},"data":{}}
- ACTION: {"id":"wq9msvftp6ny","action":"edit","revision":"9884581f166c619c583af83a5c63cb9e73afc01397ff92ceb306de1c051b97db","created":{"at":"2026-12-24T03:28:21.854Z","actor":"akc"},"data":{}}
- ACTION: {"id":"7h6mtew4aywb","action":"edit","revision":"abeed49a97a40ff99e6567fed34f092a4abc4dfcc50a54c3756e47c69d03c0bc","created":{"at":"2026-12-24T03:38:31.281Z","actor":"akc"},"data":{}}

All 88 Zig tests and 14 shell suites passed. A single qualifies link can record both contradiction and replacement. Only facts can contradict each other. The checker rejects the old standalone fields. A trace of b8j81jbhndbk showed the two old rule replacements as extends links with the supersedes property. The typed trace excludes general citations by default. In the 197 records inspected before this change, 84 source references ran between tasks. Converting these to requires would impose prerequisites without evidence.

## Findings

The unified show --trace command replaces --impact and --explain. It follows typed relations in both directions for two steps by default. Both terminal views show the first shortest path to each memory. The brief tree keeps IDs, types and distance. In the detailed tree an arrow points from source to target relative to the parent. JSON keeps the saved direction in via. On the 18 complete-link questions in the offline benchmark at depth five, the new traversal returned all needed records in 14 cases and exactly the needed records in six. Eight cases included all required records plus extra neighbors. All four incomplete cases needed a based-on citation. Use --relation based-on to follow these citations explicitly.

The owner approved breaking changes before 1.0. The checker now rejects standalone CONTRADICTS, SUPERSEDES and CONSTRAINED-BY fields. Use properties on typed links instead. The add command takes --constraint FACT. The eight rule replacements now use extends with supersedes. The recheck in ydpykmmmjkf6 cites k35zp617errb as a source because the original link joined a note to a task. The offline checks detected all 240 wrong verbs in commands, all 240 in files and all 43 incompatible single-property cases. All five valid property cases were accepted.

Indexed measurement recall previously skipped any note with an incoming replacement, even if the replacement had a different subject. A regression test in `tests/relations.sh` reproduced the missing measurement. Using `Replacements.readLinks` now returns the corrected sample and ignores the invalid replacement. The test passes with and without the index.

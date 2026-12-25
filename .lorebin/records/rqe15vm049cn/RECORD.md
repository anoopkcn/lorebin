# The 16 typed relations carry conflict, replacement and constraint properties

- TYPE: note
- CREATED: 2026-12-24T02:40:18.891Z
- UPDATED: 2026-12-24T03:38:31.281Z
- FILES: src/Record.zig, src/graph.zig, src/measurements.zig, tests/relations.sh
- ASSESSES: 7yrhfm961h9w
- COMMAND: zig build test --summary all
- ACTION: {"id":"rqe15vm049cn","action":"create","statement":"14a48e095a479ec7f409ec54044f5e39bd465a9861043b9110d5e0a6cf258452","created":{"at":"2026-12-24T02:40:18.891Z","actor":"akc"},"data":{"command":"zig build test --summary all"}}
- ACTION: {"id":"9zqe81x2e91b","action":"edit","statement":"0cb31ed149b75e59e701533964b54b5bc0d94941c151172f37c73f322a92c3ec","created":{"at":"2026-12-24T03:13:42.569Z","actor":"akc"},"data":{}}
- ACTION: {"id":"wq9msvftp6ny","action":"edit","statement":"3d9b0fba1b42c1b2402b1149ce66b8859e4d5470e69201f39e5501755ab0b28f","created":{"at":"2026-12-24T03:28:21.854Z","actor":"akc"},"data":{}}
- ACTION: {"id":"7h6mtew4aywb","action":"edit","statement":"46d7fd51d3c926d02dfd62ce32c6af9c243c605e843d66f8b21d8db2efdb57c3","created":{"at":"2026-12-24T03:38:31.281Z","actor":"akc"},"data":{}}

All 88 Zig tests and 14 shell suites passed. A single qualifies link can record both contradiction and replacement. Only facts can contradict each other. The checker rejects the old standalone fields. A trace of b8j81jbhndbk showed the two old rule replacements as extends links with the supersedes property. The typed trace excludes general citations by default. In the 197 records inspected before this change, 84 source references ran between tasks. Converting these to requires would impose prerequisites without evidence.

## Findings

The unified show --trace command replaces --impact and --explain. It follows typed relations in both directions for two steps by default. Both terminal views show the first shortest path to each memory. The brief tree keeps IDs, types and distance. In the detailed tree an arrow points from source to target relative to the parent. JSON keeps the saved direction in via. On the 18 complete-link questions in the offline benchmark at depth five, the new traversal returned all needed records in 14 cases and exactly the needed records in six. Eight cases included all required records plus extra neighbors. All four incomplete cases needed a based-on citation. Use --relation based-on to follow these citations explicitly.

The owner approved breaking changes before 1.0. The checker now rejects standalone CONTRADICTS, SUPERSEDES and CONSTRAINED-BY fields. Use properties on typed links instead. The add command takes --constraint FACT. The eight rule replacements now use extends with supersedes. The recheck in ydpykmmmjkf6 cites k35zp617errb as a source because the original link joined a note to a task. The offline checks detected all 240 wrong verbs in commands, all 240 in files and all 43 incompatible single-property cases. All five valid property cases were accepted.

Indexed measurement recall previously skipped any note with an incoming replacement, even if the replacement had a different subject. A regression test in `tests/relations.sh` reproduced the missing measurement. Using `Replacements.readLinks` now returns the corrected sample and ignores the invalid replacement. The test passes with and without the index.

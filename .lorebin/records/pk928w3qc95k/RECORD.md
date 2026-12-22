# Leave the TODO examples in tests/cli.sh intact

- TYPE: rule
- CREATED: 2026-12-22T01:18:34.601Z
- UPDATED: 2026-12-22T01:18:34.601Z
- FILES: tests/cli.sh
- BASED-ON: t7pj24e3kmbp
- SUBJECT: tests.todo_examples
- ACTION: {"id":"create","action":"create","revision":"6fa94f4a07a1af987012b5266d54b920c38f0898503a5542f203c3625b064f40","created":{"at":"2026-12-22T01:18:34.601Z","actor":"akc"},"data":{}}

Do not convert, resolve or remove the `TODO` examples in `tests/cli.sh`. They are test inputs.

## Rationale

The TODO conversion tests read these comments. Changing them changes what the tests check.

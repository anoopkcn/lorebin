# Leave the TODO examples in tests/cli.sh intact

- TYPE: rule
- CREATED: 2026-12-22T01:18:34.601Z
- UPDATED: 2026-12-22T01:18:34.601Z
- FILES: tests/cli.sh
- BASED-ON: t7pj24e3kmbp
- SUBJECT: tests.todo_examples
- ACTION: {"id":"pk928w3qc95k","action":"create","statement":"d433321e77afcdf1eb559c0347773941f4b0d6f60845a754e18dc157b1a0fa19","created":{"at":"2026-12-22T01:18:34.601Z","actor":"akc"},"data":{}}

Do not convert, resolve or remove the `TODO` examples in `tests/cli.sh`. They are test inputs.

## Rationale

The TODO conversion tests read these comments. Changing them changes what the tests check.

# Prevent TODO conversion from recording a truncated filename

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-16T10:59:40.285Z
- UPDATED: 2026-12-16T11:08:05.478Z
- FILES: src/source.zig, tests/cli.sh
- FILES: src/Record.zig
- FILES: src/main.zig
- FILES: src/help.zig
- FILES: tests/smoke.sh
- FILES: website/docs/index.html
- VERIFIED: 2026-12-16
- ACTION: {"id":"vwkpbh9d7tpn","action":"create","statement":"6da4dec888d9b7386f4f48683ddd0ad6f2bd62fe5e6e3df188d09c3a7b187273","created":{"at":"2026-12-16T10:59:40.285Z"},"data":{}}
- ACTION: {"id":"import-vwkpbh9d7tpn","action":"close","statement":"6da4dec888d9b7386f4f48683ddd0ad6f2bd62fe5e6e3df188d09c3a7b187273","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

A filename containing a newline cannot fit on a single Markdown property line. I confirmed this on the current checkout using a temporary Git repository on macOS. Put an existing TODO input from the CLI tests in a file named `two` followed by a newline and `lines.zig`. The project-wide JSON preview shows the full path. After `todo --apply`, the task has `- FILES: two` and the rest of the name is on a separate line. A lookup with `list --file two` finds that task.

Check the path before converting. If a filename cannot round-trip through the record format, report it and leave both the file and task list unchanged. Cover the preview, apply and file lookup in a disposable project.

## Cause

The scanner wrote each discovered path directly into a Markdown property. The parser stops at a newline or comment opener, splits at commas and trims spaces and tabs from each item. A path can turn into a different name or several entries. The old command also trimmed an explicit file argument before selecting a file.

## Resolution

Conversion checks that each matching path fits in one FILES entry before writing any tasks. It reports an escaped path and exits with code 2 if the path would change. JSON previews preserve the path and the text preview escapes control characters. An explicit file selection uses the exact name.

The check runs under the conversion lock. When Git lists only representable paths, the scan proceeds directly. Otherwise a preliminary walk reads only files with potentially lossy paths and uses the same visibility and marker rules. A file without a matching marker does not block conversion. An explicit file selection checks just that file. This protects against path errors. An unrelated write failure can still leave a task created before its source was updated.

## Verification

The regression failed on the previous executable. The rebuilt packages passed the mixed-file case on macOS and Linux ARM64 and under QEMU on Linux x86-64. The CLI tests cover Git and plain directories, file lookup, explicit selection, whitespace, commas, a comment opener and line breaks. The release checks are in [8pegt7ydrwwc](../8pegt7ydrwwc/RECORD.md).

## Verification conditions (2026-12-16T11:08:05.478Z)

- Observed platform: aarch64-macos
- Observed commit: 98d958591d83783a06db0124c2ba79300a48acb6
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied tool: git=2.56.0
- Supplied input: src/source.zig
- Supplied input: src/Record.zig
- Supplied input: src/main.zig
- Supplied input: src/help.zig
- Supplied input: tests/cli.sh
- Supplied input: tests/smoke.sh

# Append to redirected output instead of overwriting the file

- TYPE: task
- STATUS: CLOSED
- TAGS: bug
- FILES: src/main.zig

## Findings

Lorebin writes standard output at file offsets starting from 0 instead of at the end of the file. When the shell appends Lorebin's output to a file that already has content, the output overwrites the start of the file:

```sh
echo "first line written by the shell" >out.txt
lorebin version >>out.txt
od -c out.txt
```

The file then starts with `lorebin 0.1.0` followed by the rest of the shell's line, `tten by the shell`. The same happens in `{ echo a; lorebin todo; } >log`, where each Lorebin call overwrites earlier lines. Tools that capture a command's output in a file show garbled results for this reason.

`main` in `src/main.zig` opens standard output with `Io.File.stdout().writer(...)`. That writer uses positional writes when standard output is a regular file. `writerStreaming` writes at the current offset and respects `O_APPEND`.

A related problem appears when the reader of a pipe exits early. For example, `lorebin context ... | cat -A` on macOS, where `cat` rejects `-A`, makes the final flush fail with `error.WriteFailed` and print a stack trace.

## Next step

Switch standard output to a streaming writer. Add a CLI test that appends `lorebin version` to a file with an existing line and checks both lines. Decide how a closed pipe should end the command: a quiet exit is the usual behavior.

## Resolution (2026-12-12)

`main` in `src/main.zig` opens standard output with `writerStreaming`, which writes at the file's current offset and so respects `>>`. When the reader closes the pipe, the command exits with code 1 and prints nothing. Code 1 means an I/O failure in the README's exit code table. Other write failures still print `lorebin: <error>`. Output from a failed command is still discarded, except for `doctor`'s problem list, as before.

## Verification (2026-12-12)

`tests/cli.sh` appends `lorebin version` to a file holding one line and compares both lines. It also runs `lorebin version` into a pipe whose reader has already exited and checks that standard error is empty. The previous binary fails the append check, and on its own the pipe check catches its `error: WriteFailed` stack trace. With the change, `zig build test` passes all 7 steps.

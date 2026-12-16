# Lorebin

Lorebin is an offline command-line tool that helps developers and coding agents find past fixes and pick up unfinished work. Search by symptom or file to see what your team tried, what failed and how they verified the fix.

Lorebin stores tasks, notes and decisions as Markdown files in your project's `.lorebin/` directory. Commit them to Git to share the history with your team. You can also [connect projects](https://lorebin.io/docs/#connect-projects) on the same machine to search them together and [share suggestions](https://lorebin.io/docs/#suggestions) for review.

## Install

If you already use Lorebin, [check the upgrade steps](UPGRADING.md) before switching binaries. Pending suggestions and review history live outside Git.

On macOS and Linux, run the installer and make sure `~/.local/bin` is on your `PATH`.

```sh
curl -fsSL https://raw.githubusercontent.com/anoopkcn/lorebin/HEAD/install.sh | sh
```

On Windows x64, follow the [PowerShell instructions](https://lorebin.io/docs/#windows). Run `lorebin help` to check the installation and see the available commands. For focused help, try `lorebin help show --stale` or `lorebin help suggestion list`.

## Get started

Suppose a date test passes on its own but fails in the full suite. Open a POSIX shell or Git Bash in your project root. Create a task and give it the short name `date-test`.

```sh
lorebin init
lorebin new "Date test passes alone but fails in the suite" \
  --slug date-test --file tests/date.zig
```

Once you can reproduce the failure, record what you checked and what to try next.

```sh
lorebin edit date-test --append Verification \
  -m "The date test fails when the time zone test runs first."
lorebin edit date-test --append "Next step" \
  -m "Check whether the time zone test restores the original setting."
```

When you return, list open tasks with `lorebin ls` or `lorebin list`. Run `lorebin show date-test` to see where you left off. You can also hand the task to a coding agent.

> Run `lorebin show date-test`. Try the tests in both orders and add the results to the task.

After you verify the fix, save the result and close the task. You can still find it by symptom or file.

```sh
lorebin edit date-test --append Resolution \
  -m "Restoring the original time zone made the tests pass in both orders." \
  --clear "Next step" --status closed
lorebin search "passes alone"
lorebin search --file tests/date.zig
```

Lorebin updates its local SQLite index when you save a record. Run [`lorebin sync`](https://lorebin.io/docs/#records-and-index) after editing records by hand or getting changes through Git.

## Review suggestions

Run `lorebin suggestion new "Check the time zone test"` to leave a proposal for review. Use `lorebin suggestion list` to see active inbox items and sent suggestions together. Incoming suggestions show `From`, sent suggestions show `To` and local proposals appear once.

Read a suggestion with `lorebin show ID --full`. Check for related work with `lorebin similar --id ID`. Use `lorebin suggestion review ID -m TEXT` for a private review. Use `suggestion request` to ask the sender for changes or `suggestion reply` to send a follow-up to the recipient. Run `lorebin help suggestion` for all actions.

## Find the reason for a change

Run `lorebin why PATH:LINE` with a path relative to the project root. For example, in this repository you can look up the limit on how many rows Lorebin checks for a tag.

```sh
lorebin why src/index.zig:29 --limit 2
```

The first match quotes the measurement behind the limit. When every task had the tag, checking the tag first slowed a five-hit search from 2 ms to 12 ms. The task records the 2,048-row cutoff. The measurement explains why Lorebin limits the work but leaves open which cutoff is best.

[`lorebin why`](https://lorebin.io/docs/#cmd-why) shows which records the line's Git commit links to and which passages match identifiers on the line. It can still find text matches without Git.

If you have the commit ID, run `lorebin why ac689b8` to read the commit message, the linked task and evidence from the changed lines. You can also use `HEAD`.

Before committing, you can check what previous investigations say about the code you changed.

```sh
lorebin why --staged
lorebin why --diff
```

The first command reviews what you staged. The second reviews later edits and other unstaged changes to tracked files. Both check removed and added lines, so deleting a limit can still lead you to the measurement behind it. A text match is a lead to investigate. Use `--json` for the file ranges, matching locations and any skipped changes.

## Decide what to retest

After a check passes, record the inputs that matter. When a file or dependency changes, use [`lorebin show --stale`](https://lorebin.io/docs/#recheck) to find affected records. Add `--evidence` to `show ID` to see why.

```sh
lorebin edit date-test --verified now --input tests/date.zig --dependency sqlite=3.55
lorebin show --stale --dependency sqlite=3.56
lorebin show date-test --evidence --dependency sqlite=3.56
```

You supply the current versions. Lorebin compares tracked files against a clean recorded commit, including staged and unstaged edits. Without Git, a later file modification time gives an approximate warning. A warning is a reason to repeat the check. Only a new check should update the verification date.

## Review decision changes

Before recording an approved choice, run `lorebin list --type decision` and read related decisions. If the choice changes an earlier rule, link the two records with `--supersedes`.

```sh
policy=$(lorebin new "Keep backups for 14 days" --type decision)
lorebin new "Keep backups for 30 days" --type decision --supersedes "$policy"
```

If two branches replace the same decision, `lorebin doctor` flags both current choices. After review, [record the agreed rule](https://lorebin.io/docs/#decision-history) with `--supersedes` for each one. People and agents still need to compare the wording of decisions that have no shared history.

## Coding agents

Any agent that can run shell commands can use Lorebin. The optional [skill](https://lorebin.io/docs/#agents) tells agents when to search, what to save and how to hand off a task. Setup installs or updates the skill for the agents it detects.

```sh
lorebin skill setup
```

## Learn more

- The [quick tour](https://lorebin.io/#examples) shows how you and a coding agent can work on the same task.
- The [documentation](https://lorebin.io/docs/) includes [worked examples](https://lorebin.io/docs/#examples) and the [command reference](https://lorebin.io/docs/#command-reference).
- The [contributing guide](CONTRIBUTING.md) explains how to build and test Lorebin.

Lorebin is available under the [MIT License](LICENSE).

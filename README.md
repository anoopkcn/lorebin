# Lorebin

Lorebin is an offline command-line tool that helps developers and coding agents find past fixes and pick up unfinished work. Search by symptom or file to see what your team tried, what failed and how they verified the fix.

Lorebin stores tasks, notes and decisions as Markdown files in your project's `.lorebin/` directory. Commit them to Git to share the history with your team. You can also [connect projects](https://lorebin.io/docs/#connect-projects) on the same machine to search them together and [share suggestions](https://lorebin.io/docs/#suggestions) for review.

## Install

If you already use Lorebin, [check the upgrade steps](UPGRADING.md) before switching binaries. Pending suggestions and review history live outside Git.

On macOS and Linux, install Lorebin and add it to your current shell's `PATH`.

```sh
curl -fsSL https://raw.githubusercontent.com/anoopkcn/lorebin/HEAD/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
lorebin version
```

On Windows x64, follow the [PowerShell instructions](https://lorebin.io/docs/#powershell). Run `lorebin help` to see the available commands or `lorebin help search` for search examples. Once installed, Lorebin works offline.

## Get started

If your checkout already has a `.lorebin/` directory, [pick up a task](#pick-up-a-task). To try the whole example, open a POSIX shell or Git Bash in an empty directory.

Suppose a date test passes on its own but fails in the full suite. Give the task the short name `date-test`. The `--file` option records a path, so you can follow along without creating a test file.

```sh
lorebin init
lorebin new "Date test passes alone but fails in the suite" \
  --slug date-test --file tests/date.zig
```

Save the failed fix, the order that reproduces the failure and the next check. Leave the task open.

```sh
lorebin edit date-test --append Attempts \
  -m "Clearing the test cache did not help."
lorebin edit date-test --append Verification \
  -m "The date test fails when the time zone test runs first."
lorebin edit date-test --append "Next step" \
  -m "Check whether the time zone test restores the original setting."
```

To share the task through Git, [commit the record](https://lorebin.io/docs/#share-records) along with `.lorebin/id` and `.lorebin/.gitignore`. You can also try the handoff in the same directory.

## Pick up a task

After a clone, a pull or a manual edit, run `lorebin sync` from the project root to update the local index. Run `lorebin list` to browse open tasks or search by symptom. In your own project, replace `passes alone` with words from the problem and `date-test` with the ID beside a matching title.

```sh
lorebin search --brief "passes alone"
lorebin show date-test --brief
```

The summary tells you that clearing the cache did not help. The next check is whether the time zone test restores the original setting. To try the same lookup with a [coding agent](#coding-agents), start a fresh session in this checkout and use this prompt.

> The date test passes alone but fails in the suite. Run `lorebin search --brief` once and read one match with `lorebin show ID --brief`. What failed to fix it, what triggers the failure and what should I check next? Leave files, records and suggestions unchanged.

After you verify a fix, [close the task](https://lorebin.io/docs/#finish-task). You can still find it with `lorebin search --file tests/date.zig` or [trace a changed line to the record](#find-the-reason-for-a-change).

## Review suggestions

Run `lorebin suggestion new "Check the time zone test"` to leave a proposal for review. Use `lorebin suggestion list` to see active inbox items and sent suggestions together. Incoming suggestions show `From`, sent suggestions show `To` and local proposals appear once.

Read a suggestion with `lorebin show ID --full`. Check for related work with `lorebin similar --id ID`. Use `lorebin suggestion review ID -m TEXT` for a private review. Use `suggestion request` to ask the sender for changes or `suggestion reply` to send a follow-up to the recipient. Run `lorebin help suggestion` for all actions.

## Find the reason for a change

When you commit a fix, start the subject with the full task ID and a colon. Anyone can then run `lorebin why PATH:LINE` from the project root to find the task. For example, if line 3 restores the time zone, run `lorebin why tests/date.zig:3`. Use `lorebin show ID --full` to read earlier attempts after the summary shows the resolution.

For a working example, [build Lorebin from source](CONTRIBUTING.md#build-lorebin-from-source) and run this command in the Lorebin repository. It looks up the limit on how many rows Lorebin checks for a tag.

```sh
zig-out/bin/lorebin why src/index.zig:29 --limit 2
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
- The [agent benchmarks](https://lorebin.io/docs/#benchmarks) compare token use, time and answer quality with and without Lorebin.
- The [documentation](https://lorebin.io/docs/) includes [worked examples](https://lorebin.io/docs/#examples) and the [command reference](https://lorebin.io/docs/#command-reference).
- The [contributing guide](CONTRIBUTING.md) explains how to build and test Lorebin.

Lorebin is available under the [MIT License](LICENSE).

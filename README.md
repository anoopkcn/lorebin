# Lorebin

Lorebin keeps what a project learns next to its code. While you work, you save a finding, a measurement or the reason behind a decision. Later you, a teammate or a coding agent can find it, see what it was based on and tell whether it needs another check.

Records are Markdown files in a `.lorebin/` directory. Lorebin works offline and needs neither Git nor a server. The [documentation](https://lorebin.io/docs/) walks through every step.

## Does it help when the history is already in Git?

It helped with questions about past measurements. On Lorebin's own repository, two coding models answered 30 questions about the project. With the Git history they were right in 51 of 60 attempts. With the project's Lorebin records they were right in 60 of 60, both with the Git history and without it.

All nine misses were questions about a past measurement. One example is how many searches got worse when spelling correction was added. Git kept the code change, and the [saved measurement](.lorebin/records/8f7nw2bfyc40/RECORD.md) kept the count. Code reviews, investigations and questions with missing information were answered correctly in every setup.

The records also made those answers cheaper to find. On the measurement questions, sessions with the records alone used about a quarter of the input tokens of sessions with Git alone. On the other 24 questions the setups used about the same number of tokens.

<details>
<summary>See the chart and the method</summary>

Claude Sonnet 5.5 and GPT-6.1 Terra each tried the same 30 questions in three setups, which makes 180 sessions. Every session used Lorebin 0.14.0, started from the same source files and only read the project. The setups were the Git history alone, the 137 original records without the Git history, and both together. Each question ran once per model and setup, so a single answer can change from run to run.

![Tasks passed, median calls, median seconds and input tokens for each model and setup](website/assets/project.svg)

Every field of an answer had to be correct. The medians cover only tasks the model passed in all three setups. Compare bars within one model and metric. Input tokens are totals for all 30 questions.

You can [read the results by question](tests/benchmark/project/RESULTS.md), [inspect individual sessions](tests/benchmark/project/results.json) or [repeat the comparison](tests/benchmark/project/README.md). An [earlier 24-session comparison](tests/benchmark/history/RESULTS.md) also tested code changes.

</details>

## Install

On macOS and Linux, the installer downloads the latest release, verifies its checksum and puts `lorebin` in `~/.local/bin`.

```sh
curl -fsSL https://raw.githubusercontent.com/anoopkcn/lorebin/HEAD/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
lorebin --version
```

On Windows, follow the [PowerShell instructions](https://lorebin.io/docs/#powershell). You can also [build Lorebin from source](CONTRIBUTING.md#build-lorebin-from-source).

Before you replace an older version in a project that already has records, back up its `.lorebin/` directory.

## Quick start

Run this once in the root of your project. An empty folder works too if you only want to try the examples.

```sh
lorebin project --init
```

Suppose a date test fails when you run the full suite, and passes when you run it alone. Save that before you move on. Lorebin prints the ID of the new record.

```sh
lorebin add "The date test passes alone" --type finding --file tests/date.zig \
  --message "It fails only when the whole suite runs."
```

In a later session, ask about the problem in your own words.

```sh
lorebin recall "date test"
```

```text
86rvt6tmrj5c  [finding]
  Title:            The date test passes alone
  Passage:          It fails only when the whole suite runs.
  Verification:     Unverified
  Path:             .lorebin/records/86rvt6tmrj5c/RECORD.md:8
```

Use `lorebin edit ID` to open a record or pending local proposal in your editor. You can use the full ID, a unique prefix or a slug. For the finding above, run `lorebin edit 86rv`.

The inbox shows ongoing activity. Records hold project knowledge and completed work. Use `lorebin list` for the inbox or `lorebin list --records` for records. The combined view, `lorebin list --all`, also includes archived proposals and private drafts.

### Track a task

`lorebin add` creates work by default. Write down the next step and what you already tried so the next person can start where you stopped.

```sh
lorebin add "Fix the date test" --slug date-test \
  --next "Restore the time zone after the time zone test."
lorebin edit date-test --append Attempts --message "Clearing the test cache did not help."
```

Anyone who has the records can now read the handoff. They only need the name `date-test`.

```sh
lorebin show date-test --handoff
```

```text
aqx8vpy6ngfh  [open work]
  Title:            Fix the date test
  Slug:             date-test
  Attempts:         Clearing the test cache did not help.
  Next step:        Restore the time zone after the time zone test.
```

Use `lorebin list --ready` to see which tasks can start. Claim the task, make the change and run the test. Pass the claim ID printed by `claim` to `finish` when you have verified the fix.

```sh
lorebin claim date-test
lorebin finish CLAIM --message "The date test now restores the time zone."
```

If you want someone to approve an idea before work starts or knowledge takes effect, add `--propose`. If you want someone to review a task's result before it closes, add `--review`. These choices are independent.

```sh
lorebin add "Check other tests for time zone leaks" --propose
lorebin add "Audit the remaining date tests" --review human --require-check
lorebin list --needs-me
```

With `--require-check`, report a passing test with `lorebin report CLAIM --check passed` before finishing. With `--review human`, `finish` leaves the task in the inbox for a decision. Inspect it with `lorebin show ID --full`. Run `lorebin accept ID` to approve the result or `lorebin review ID --request --message "Explain the failure on Windows"` to ask for changes on the same task.

Use `--review independent` for a check by another worker or `--review both` for human approval followed by that check. Review is optional. [Track a task](https://lorebin.io/docs/#tasks) covers the review steps.

When the team settles on a fix, save the decision with its reason.

```sh
lorebin add "Run tests in UTC" --type decision \
  --rationale "A fixed zone keeps test order stable."
```

Commit the Markdown records and `.lorebin/id` with your code. After a pull, run `lorebin sync` to refresh the search index. Git does not share claims between worktrees. To coordinate multiple workers, use the same `--root DIR` for their queue commands or [join one host](https://lorebin.io/docs/#shared).

## Where to go next

The documentation continues the same example. Each of these sections takes a few minutes.

| If you want to | Read |
| --- | --- |
| Save measurements and choose the right kind of record | [Save what you learn](https://lorebin.io/docs/#save) |
| Search by question, phrase or file | [Find it again](https://lorebin.io/docs/#find) |
| Order tasks, claim them and close them | [Track a task](https://lorebin.io/docs/#tasks) |
| Link a decision to its evidence, or make an exception to it | [Record a decision](https://lorebin.io/docs/#decisions) |
| See what is known about a file, a line or a diff | [Check before you change code](https://lorebin.io/docs/#before-change) |
| Find results that need another check after an upgrade | [Know what to retest](https://lorebin.io/docs/#retest) |
| Give several machines one task queue | [Run a shared project](https://lorebin.io/docs/#shared) |
| Search another project, or send it a finding | [Connect projects](https://lorebin.io/docs/#connect) |
| Ask for review before a record takes effect | [Propose and review](https://lorebin.io/docs/#proposals) |

Every command also explains itself. Run `lorebin --help` for the command menu, or name a command to see its options and examples.

```sh
lorebin recall --help
```

## Coding agents

Any coding agent that can run shell commands can use Lorebin the way you do. The optional skill is a guide that tells the agent when to look things up, what is worth saving and when to ask you first. Setup detects Codex, Claude Code, OpenCode, Pi and Antigravity and installs the guide for each one it finds.

```sh
lorebin skill --setup
```

An agent can only follow the guide once it knows that the project uses Lorebin, and it may not look for the `.lorebin` directory. For Claude Code, Codex and Antigravity, setup therefore also registers a session hook. The hook runs `lorebin skill --hook`, which tells the agent at the start of a session that the project has records. Codex skips a new hook until you approve it with `/hooks`. Pi and OpenCode run code extensions instead of command hooks, so setup adds none for them. Pass `--no-hook` to skip the hook.

Run `lorebin skill` to read the [guide](skills/lorebin/SKILL.md) before you install it. Run setup again after you update Lorebin. The [coding agents](https://lorebin.io/docs/#agents) section of the documentation has more.

## Contributing

The [contributing guide](CONTRIBUTING.md) explains how to build Lorebin, run the tests and edit the website.

## License

Lorebin is available under the [MIT License](LICENSE).

# Contributing to `lorebin`

This guide explains how to build `lorebin` from source, run the tests and publish a release. To try Lorebin in your own project, start with the [README quick start](README.md#quick-start) or the [documentation](https://lorebin.io/docs/).

## Build `lorebin` from source

Use the Zig toolchain listed under `.minimum_zig_version` in [the build manifest](build.zig.zon). On the first build, Zig downloads the SQLite source pinned in that file and compiles it into `lorebin` with FTS5 full-text search enabled. You can build and run `lorebin` without installing SQLite.

On Linux and macOS, run these commands from the `lorebin` repository to build the executable and make it available in your current shell.

```sh
zig build
export PATH="$PWD/zig-out/bin:$PATH"
lorebin --version
```

On Windows x64, run these commands in PowerShell with Git and Zig on your `PATH`.

```powershell
git clone https://github.com/anoopkcn/lorebin.git
Set-Location lorebin
zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseSafe
$env:Path = "$PWD\zig-out\bin;$env:Path"
lorebin --version
```

For future sessions, copy `lorebin` or `lorebin.exe` from `zig-out/bin/` to a directory on your `PATH`. To prepare for an offline build, run `zig build --fetch` while connected and keep the downloaded sources in `zig-pkg/`.

The [CI workflow](https://github.com/anoopkcn/lorebin/actions/workflows/ci.yml) runs on pull requests and tag pushes. To try a tagged Windows build without Zig, sign in to GitHub, open the successful run for that tag and download `lorebin-x86_64-windows` under **Artifacts**. Extract the ZIP and run `lorebin.exe --version`. The release checksums apply only to the files on the corresponding release page.

## Use the Zig library

The package exports the `lorebin` module from [src/lorebin.zig](src/lorebin.zig). Once the package is in your `build.zig.zon`, add the module to the target that uses it.

```zig
const dep = b.dependency("lorebin", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("lorebin", dep.module("lorebin"));
```

[The library examples](tests/library.zig) show how to open a standalone queue and retry a claim across sessions. A principal defaults to the local owner. Set the role explicitly when acting for another user. Use `queue.query` for reads and `queue.submit` for changes. A joined checkout needs its host to authorize commands. Close the queue promptly to release its state lock. The project arena owns the reply data.

To read the Inbox, pass `.{ .overview = options }` to `queue.query` and use the same options with `reply.overview.?.inbox(arena, options)`. Set `descending` to `true` for newest first. The returned group combines open tasks and incoming suggestions before applying `limit` to `rows`. Its `total` includes hidden matches. Set `archived_inbox` to include archived incoming suggestions. Set `all` to include pending sent suggestions and saved records.

The overview value is a `lorebin.Overview.Result`. To include local drafts, call `Overview.addDrafts(&overview, state, init, options)` on a mutable copy. To read saved records alongside the Inbox, use `Overview.loadGroups(overview, project, registry, options)`. The latter reads the current index and can fail if the project is unavailable. Pass `null` for the registry when working with a standalone checkout.

Use `storage.Policy.load(state)` to read the current `Policy.Result`. For automatic acceptance, `Policy.loadDelegation(state)` reads the configured criteria. Pass those criteria, the project, the sender and the proposed record to `Policy.allows`. It returns false for ineligible records, likely duplicates and broken references. Read errors propagate to the caller.

Use `project.checkout()` to borrow the open directories for filesystem and index operations. The handle is valid until the project closes. To find out how a peer uses the project, call `registry.usedBy(peer_id, project.id)`. It returns the description saved for the peer checkout in `lorebin.sqlite`, or `null` if the peer is unavailable or has no description.

Use `project.read(id)` for a published record. If you already have the Markdown, use `Record.parseStored` and pass `null` for the revision to compute it from the bytes. A missing creation action or a task status that disagrees with the timeline returns `InvalidRecord`. Use `Record.parse` for input that may still be awaiting publication.

For several indexed queries on one project, create `var view: lorebin.search.sync.Read = .{ .project = project };` and use `defer view.close();`. The first query opens a snapshot. Later queries reuse it and any replacement history loaded during the read. In read-only mode a missing or pending index is rebuilt in memory. Close the view before writing or checking live claims.

Use `search.Index.resolve(&view, ref)` for a slug, ID prefix or full ID and `search.Index.listIn(&view, filter)` for matching summaries. A full ID checks the record directory directly. Resolution returns `MissingRecord` or `Ambiguous` when a valid reference matches zero or multiple records.

Use `search.context.collect` with a `search.graph.Context`, an optional pointer to a record and a list of project-relative paths. With a record, it traces prerequisites and effects and checks applicable file rules. With paths alone, it starts from the current records for those files. Supply known conditions in `conditions` and observed versions in `comparison`. Set `view` to `&view` on the graph context to share the same project snapshot with `search.context.question(init, context, text)`. Pass the optional search result to `result.status(search)` to classify the combined response. The caller selects the task and checks live claims separately.

The result borrows the starting record and uses the project arena for related records. Check `issues` before relying on a decision or resuming work. For example, `incomplete` means a trace reached its limit and `stale_index` means the indexed revision differs from the starting record. Run `lorebin sync` after external changes. Use `record.taskSummary()` for a checkpoint. It keeps attempts separate from progress.

Use `search.graph.TaskTree.read(project, options)` to list open goals and their prerequisites. Set `all` to include closed tasks. To start at one task, pass its full ID in `root`. An unknown ID or a non-task returns `error.ExpectedTask`. Set `effects` to follow the links back to dependent tasks.

The project arena owns the matches. They start at depth zero and proceed one level at a time up to `depth`. Each shared task expands once. Other occurrences have `repeated` set and still count toward `limit`. The result reports the number of rows beyond that limit in `omitted`.

Pass `.trace` to `search.graph.traverse` for typed links in both directions. Set `search.graph.Context.follow` to `.reasons` for evidence and prerequisites or `.effects` for memories that depend on the starting record. Both directions also follow `based-on` and `derived-from` citations. Each result keeps the original link direction in `via`. The `.direct` view ignores `follow`.

Use `search.graph.walk` to start from several record IDs in one traversal. It returns each record once with its depth, the link used to reach it and a count of omitted records for the whole traversal. The `.trace` view includes starting records at depth zero. The `.direct` view excludes all starting records.

Without a relation filter, `.reasons` and `.effects` append direct `source` citations where a branch has no more specific link in that direction. If an `.effects` branch ends at a rule, the trace also appends notes that assess the rule. These notes provide context and the trace stops there. The appended records come last, so use each result's `depth` to determine its distance. Pass `.SOURCE` as the relation to follow citation chains.

For unfiltered local text searches, `search.recall.Result.unmatched` lists query terms that matched no candidate, in query order. The check skips filler words and counts each word stem once. An empty slice can also mean the check did not run. JSON omits an empty list. Use `result.weak` to check for a warning. A useful answer can have unmatched terms.

The CLI sets `search.retrieval.RecallBudget.reuse_ranking` for text recall. Zig callers can leave this option at its default of `false` to keep all candidates, scores and match explanations. With reuse enabled, a cache hit returns only the requested matches and counts the rest in `omitted`. Lorebin reloads the records from the current index and reconstructs passages and text leads.

An unfiltered local query can save a ranking if it requests at most 16 matches and omits at least 1,024 candidates. Lorebin saves selected IDs, word positions in the query and ranking details in up to 64 files of 8 KiB each. Read-only projects can use existing entries. Searches with spelling corrections, linked results or separate evidence paths skip this shortcut.

Index updates change the generation token in the same transaction as the records. The cache key also includes the normalized question, result limit, byte budget and expansion setting. Change the key version in `src/search/ranking.zig` when ranking changes. An unreadable or damaged entry falls back to a full search.

Set `expand = true` in `search.retrieval.RecallBudget` to look for text leads. `Ranked.hasOverlap(limit)` checks whether the matches share enough words to expand. A warning about a missing name or phrase can still allow expansion. Saved links get priority and share a limit of three records with text leads. Each `search.recall.Lead` in `result.leads` identifies the original match in `seed` and lists the shared words in `terms`. Its `passage` can be absent when only the title matches, in brief output or when the byte budget runs out. JSON omits `leads` when there are none.

Use `storage.upgrade018(state, true)` to preview a standalone project upgrade. Open the state on an observing project for a read-only preview. After a backup, pass a writable state and `false` to archive the original Markdown, replace each converted file and refresh the index. The result counts records checked, upgrades and unknown task outcomes. Shared projects, active claims and pending writes block the upgrade. A validation failure leaves all records unchanged. If a write fails, rerun the upgrade to finish the remaining records.

Lorebin uses `StatementId` to identify what a record says. Compare `record.statement` with `action.statement` to check whether the action still concerns the current statement. Use `record.recordRevision()` for write guards. Even a tag edit changes this revision. `Timeline.fromRecord(record)` borrows the record's actions and no longer takes an allocator.

Read `record.workflow` for tasks. The result is `null` while open. A closed task with an unknown outcome has phase `unavailable` and result `unknown`. Only `completed` satisfies a prerequisite. A finish command accepts `completed` or `cancelled`.

Use `storage.Doctor.diagnose` for the same read-only report as `lorebin doctor --json`. Pass a pointer to `storage.Registry.References` with the process initialization data, local project and optional registry for external links. Use `.{}` for the default comparison options or supply tool versions, dependency versions and a Git revision in `since`. Pass `null` for all findings or a limit to bound the returned list. The project arena owns the report.

Check `counts.fix` even when you limit the results. Counts cover every matching finding. A malformed record sets `checks_deferred` and returns the parse problems first. An unknown revision returns `UnknownRevision`. If Git cannot compute the requested comparison, the call can return `GitDiffFailed`.

The v3 API uses `lorebin.protocol.Request` for transport. When upgrading from v2, replace `lorebin.Attempt` with `lorebin.Claim`. Read `reply.claim` for a single claim, `reply.claims` for a list and `report.claim` for the ID attached to a report. Handle `UnknownClaim` for an unrecognized ID and `StaleClaim` for a claim that has expired or ended.

The v4 API changes how you save work for a claim and check a removal. To save a record for claimed work, submit `create` with `claim` set to the claim ID. You can also require a task revision or record a check result. Only a note can carry a check result. This replaces the `report` command, and `available_actions` lists it as `add`. In `LOREBIN_ALLOW_WRITES`, replace `report` with `add.claim`, `draft.submit` with `add.submit`, `draft.discard` with `remove.draft`, and `link` and `unlink` with `edit`. A removal report lists the records that its target replaced in `replaces`. The removal is blocked until that list is empty. The files in `attachments` no longer block a removal. They are deleted with the record. An entry in `references` with a null `id` can be a source file or an attachment of another record.

Shared projects now use the `/v4/project` endpoint, and CLI JSON reports version 4. Upgrade a host together with its clients. A v4 client returns `HostVersion` if the host does not serve that endpoint.

All checkouts share `lorebin.sqlite` for persistent state and `index.sqlite` for search indexes and rankings. Set `XDG_DATA_HOME` to a temporary directory when testing. The project ID groups suggestions across checkouts. Each checkout has its own queue and drafts. Use `Project.fork` to give an initialized checkout a new identity.

The storage API no longer exposes `State.dir` or the contents of a checkout's connections file. Replace `Connections.save` with `Connections.set(project, target_id, description, enabled)`. Enabling a connection returns its saved description. Pass `null` to keep the current description. Disabling a connection removes its description and returns `null`. Writes to a read-only project fail with `ReadOnly`.

For low-level index access, pass `project.checkout()` before the path and mode to `search.sync.open` and `search.sync.begin`. Use `search.sync.cachePath(project)` for the path. Both calls start a transaction for the checkout. Only `.create` can add a missing checkout to the index. The caller must commit any changes and close the SQLite handle. Use `open` to check the `pending` flag before reading. If set, call `search.sync.refresh` after closing the handle to recover from an interrupted save.

Call `Registry.prune(primary, true)` to preview removed worktrees. It returns their project IDs, paths and draft counts. Passing `false` also transfers drafts and saved revisions to the primary checkout and deletes the retired worktree's queue, connections and index. Cleanup skips preferred checkouts, shared queues and pending writes.

Call `Registry.setSlug(id, name)` to name all local checkouts of a project. Pass `null` to restore the default. An invalid name returns `InvalidInput` and a name used by another project returns `Ambiguous`.

Pass a typed `lorebin.commands.Action` and an optional request ID to `queue.execute`. Repeating a write with the same actor, ID and payload returns the original receipt. Changing the payload returns `KeyReused`. Keep the original command, including its revision and any verification data, until you have the receipt.

The CLI lists supported operations in `lorebin help COMMAND --json` under `.result.retryable_operations`. For a keyed direct add, edit, removal or finish, it saves the prepared command in `lorebin.sqlite` for that checkout before dispatch. That data can include record text and file observations. Supply the same arguments and standard input in the same checkout as the same actor. A changed input under a saved key returns `KeyReused`. A host restore retires old receipt keys. If an offline error reports `.error.retryable` as false, inspect the current state before writing again.

## Check the design

[The import checks](tests/architecture.zig) keep model, decision and protocol types independent of storage and the command line. [The queue](src/Queue.zig) handles typed actions for both the CLI and the host. [The coordination tests](tests/coordination.sh) exercise the public commands. [The skill tests](tests/skill.sh) run the examples against an isolated project.

## Run the tests

On Linux and macOS, run the full suite from the `lorebin` repository. It uses Git, a POSIX shell, `realpath` and `jq`.

```sh
zig build test
```

To run one shell test from `tests/`, build Lorebin and pass its path to the script. For example, run `sh tests/rules.sh zig-out/bin/lorebin`.

The [benchmark](benchmark/README.md) compares Lorebin with other ways to search project notes. To run the offline checks and the SQLite prototype tests, use Node.js 24 or later in a checkout with the full Git history. These tests require no API key.

```sh
zig build prototype -Doptimize=ReleaseSafe
LOREBIN_BIN="$PWD/zig-out/prototype/lorebin" node --test benchmark/offline/*.test.cjs prototype/prototype.test.cjs
```

On Windows x64, run the CI smoke test from Git Bash. It checks record updates, search, concurrent writes, file paths and project skill installation in a temporary directory.

```sh
zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseSafe
bash tests/smoke.sh zig-out/bin/lorebin.exe
```

### Check the Temporal Memory Protocol

Lorebin's [timeline tests](tests/temporal.sh) and [relationship tests](tests/relations.sh) run as part of `zig build test`. The [Temporal Memory Protocol (TMP) project](https://github.com/anoopkcn/temporal-memory-protocol) maintains the specification, portable examples and [Lorebin integration checks](https://github.com/anoopkcn/temporal-memory-protocol/blob/f6207767f1bac95f89ac08abc801955f183d7e16/implementations/lorebin.md).

Use a clone of TMP at `../temporal-memory-protocol`. The commands below export [the pinned revision](https://github.com/anoopkcn/temporal-memory-protocol/tree/f6207767f1bac95f89ac08abc801955f183d7e16) to a temporary directory and [adapt the prerequisite check](.github/tmp-show.patch) to read `unresolved` from plain `show`. They leave the TMP checkout untouched. Run them from the Lorebin repository on Linux or macOS with Node.js installed.

```sh
zig build
tmp=$(mktemp -d)
git -C ../temporal-memory-protocol archive f6207767f1bac95f89ac08abc801955f183d7e16 | tar -xf - -C "$tmp"
git -C "$tmp" apply "$PWD/.github/tmp-show.patch"
LOREBIN_BIN="$PWD/zig-out/bin/lorebin" node --test "$tmp/implementations/check-lorebin.cjs"
```

These checks compare selected answers about the current project. They do not establish full conformance. Lorebin does not support TMP queries about the whole project at an earlier point. `lorebin remove` refuses a record that replaced another one, because TMP requires the older one to stay replaced. Running `edit NEW --unlink OLD` undoes the replacement and makes the older record current again.

The [TMP workflow](.github/workflows/tmp.yml) runs the same checks on pull requests, pushes to `main` and release candidates. When adopting a new TMP version, check whether the prerequisite patch is still needed, pin the full commit ID in the workflow and the commands above, and update the links in this guide, the [README](README.md) and the [website](website/docs/index.html).

## Package a release

Set the version in `build.zig.zon` and fetch the previous release tag. On Linux or macOS, run the following command with `tar`, `zip`, `unzip` and `shasum` on your `PATH`.

```sh
zig build check-release
```

This runs the tests and verifies the five archives in `zig-out/releases/`. The [installer test](tests/release.sh) uses local files, runs the host binary and checks the skill upgrade from the previous release. When upgrading from `v0.18.1`, it also converts a temporary copy of that tag's records, runs `doctor` and checks that a second preview finds no remaining work.

To check a candidate without publishing, run the [Release workflow](.github/workflows/release.yml) manually on its branch. The unit and CLI tests run in parallel with five package builds. Each build uses a separate runner and prints step timings. To reproduce one build locally, use the target name from the job, for example `zig build release-x86_64-linux --summary all`.

The verification job collects the five archives, generates `SHA256SUMS` and tests the Linux x86-64 installer. The other [hosted runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) test Linux ARM64, both macOS packages and Windows x64. Review the results for each platform before tagging.

Write a release note for every release, including patch releases, and commit it before you create the tag. The release workflow looks for a Markdown file named after the tag, such as [`releases/v0.19.0.md`](releases/v0.19.0.md). If the file is absent, GitHub only lists the changes and does not explain what users need to do.

Publishing requires a separate tag push. The tag must match the committed version prefixed with `v`. After the package and TMP checks pass, the tag workflow verifies the checksums again and publishes the five archives and `SHA256SUMS` on GitHub Releases.

## Edit the website

The website and documentation at [lorebin.io](https://lorebin.io) are the static files in `website/`. The [Pages workflow](.github/workflows/static.yml) publishes them on every push to `main`. The documentation in `website/docs/index.html` is written by hand for people who use Lorebin. It follows one example from start to finish. Detailed syntax belongs in `lorebin --help`.

Edit `skills/lorebin/guide.md` to change the instructions that `lorebin skill` prints. Rebuild the CLI to test them. The installed `skills/lorebin/SKILL.md` tells agents when and how to load that guide.

The site has a light and a dark theme. Colors in `website/style.css` are `light-dark()` pairs. The favicon follows the system theme instead of the switch on the page. If you change the logo, update both `website/assets/lorebin.svg` and `website/assets/lorebin-dark.svg`.

Before you edit, run `lorebin recall --type rule --file PATH` to see the project rules for a file.

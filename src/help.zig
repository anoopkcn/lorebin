const std = @import("std");
const mem = std.mem;
const terminal = @import("terminal.zig");
const skill = @import("skill.zig");
const Str = []const u8;

pub fn write(t: std.Io.Terminal, text: Str) !void {
    const w = t.writer;
    if (t.mode == .no_color) return w.writeAll(text);
    var lines = mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const row = mem.trimStart(u8, line, " ");
        if (row.len == line.len) {
            try terminal.write(t, if (mem.endsWith(u8, line, ":")) .bold else null, line);
        } else {
            const end = mem.find(u8, row, "  ") orelse if (mem.startsWith(u8, row, "-")) row.len else 0;
            try w.writeAll(line[0 .. line.len - row.len]);
            if (end != 0) try terminal.write(t, .cyan, row[0..end]);
            try w.writeAll(row[end..]);
        }
        if (lines.index != null) try w.writeByte('\n');
    }
}

pub const Command = enum { help, version, @"--version", skill, init, project, resolve, explain, list, search, why, similar, sync, query, ref, doctor, show, edit, remove, suggestion, recall, remember, add, @"resume", done, verify, review };
pub const SuggestionAction = enum { new, send, list, edit, history, review, request, reply, accept, dismiss, withdraw };
pub const ProjectAction = enum { upgrade, fork, list, discover, prefer, forget, connections, connect, disconnect, scope, acceptance };

const global_options =
    \\      --root DIR  Use this directory as the project root
    \\      --json      Print the result as JSON
    \\  -h, --help      Show help for this command
    \\      --          Treat the remaining arguments as literal values
    \\
;

const verification_options =
    \\Use --verified YYYY-MM-DD for a date alone. After running a check, use
    \\--verified now to save the UTC time and platform. If Git is available,
    \\Lorebin also records the commit and whether you have local edits.
    \\You can repeat these options with --verified now.
    \\  --tool NAME=VERSION          Record a tool version you supply
    \\  --dependency NAME=VERSION    Record a dependency version you supply
    \\  --input PATH                 Name a project-relative input file
;

const similar_scope =
    \\Choose one scope for related work:
    \\      --local         Check this checkout and the shared inbox
    \\      --worktrees     Check all registered checkouts of this project
    \\      --connected     Include worktrees and enabled direct connections
    \\      --project NAME  Check a project by slug or ID (repeatable)
    \\      --global        Check worktrees and all other registered projects
    \\
    \\The default is --connected. With 'project scope local' it is --worktrees.
    \\Each other project contributes one checkout. Only this project's inbox
    \\is included, and only when this project is in scope.
;

pub const overview =
    \\Lorebin keeps engineering memory in your project across agents and sessions.
    \\
    \\Usage:
    \\  lorebin <command> [arguments] [options]
    \\
    \\Memory:
    \\  recall          Find relevant evidence and see what has changed
    \\  remember        Save an observation, finding, decision, constraint or work
    \\  resolve         Choose the applicable decision for a subject
    \\  explain         Follow evidence and dependencies in either direction
    \\  show            Read the original record and its history
    \\  verify          Inspect a past check or record a new one
    \\  review          Compare Git changes with project memory
    \\
    \\Work:
    \\  add             Open a task or action item
    \\  resume          List unfinished work or pick up an investigation
    \\  done            Close work and optionally record its resolution
    \\
    \\Project:
    \\  init            Initialize a project
    \\  project         Manage projects, checkouts and connections
    \\  skill           Manage the Lorebin skill for coding agents
    \\
    \\Records:
    \\  list            List project records
    \\  edit            Update a record
    \\  remove          Delete an unreferenced local record
    \\  suggestion      Manage incoming and outgoing suggestions
    \\
    \\Discovery:
    \\  search          Search records by text or file
    \\  similar         Find related records and suggestions
    \\  why             Find evidence for a line, commit or local Git changes
    \\  ref             Find an ID in records and source files
    \\
    \\Maintenance:
    \\  sync            Update this checkout's SQLite index from Markdown
    \\  doctor          Check links, decision conflicts and task handoffs
    \\  query           Run read-only SQL on this checkout's index
    \\
    \\Help:
    \\  help            Show help for a command
    \\  version         Print the installed version
    \\
    \\Global options:
    \\
++ global_options ++
    \\      --version   Print the installed version
    \\
    \\Run 'lorebin help <command>' for options and examples.
    \\
;

test "the menu lists every command and alias once" {
    inline for (std.enums.values(Command)) |cmd| {
        try std.testing.expectEqual(1, mem.count(u8, overview, "  " ++ @tagName(cmd) ++ "  "));
    }
}

fn page(comptime summary: Str, comptime usage: Str, comptime details: Str) Str {
    return summary ++ "\n\nUsage:\n  lorebin " ++ usage ++ " [flags]\n\n" ++
        details ++ "\n\nGlobal options:\n" ++ global_options;
}

pub fn projectAction(action: ProjectAction) Str {
    return switch (action) {
        .upgrade => page("Assign a project ID if missing.", "project upgrade",
            \\Commit .lorebin/id so other checkouts share this identity.
            \\Projects with date-based record IDs need a separate migration first.
        ),
        .fork => page("Give this checkout a new project ID.", "project fork", "The previous ID is saved in .lorebin/forked-from."),
        .list => page("List registered checkouts, project IDs and local slugs.", "project list",
            \\If projects share a directory name, their slugs include the parent directory,
            \\as in develop-zenv. Use the full project ID if no slug is shown.
        ),
        .discover => page("Register checkouts below a directory.", "project discover DIR", "Use 'lorebin project list' to inspect the registry."),
        .prefer => page("Choose a checkout for external reads.", "project prefer DIR", "The current checkout still takes precedence for its own project."),
        .forget => page("Remove a checkout from the local registry.", "project forget DIR", "Files in the checkout are preserved."),
        .connections => page("List suggested and enabled projects.", "project connections", "Use 'lorebin project connect PROJECT' to enable a connection."),
        .connect => page("Enable a direct connection from this checkout.", "project connect PROJECT", "Use a slug or full project ID from 'lorebin project list'."),
        .disconnect => page("Disable a direct connection from this checkout.", "project disconnect PROJECT", "Use a slug or full project ID from 'lorebin project connections'."),
        .scope => page("Show or change the default search scope.", "project scope [local|connected]",
            \\The connected setting includes enabled direct connections.
            \\With local, search checks this checkout and similar checks this project's worktrees.
        ),
        .acceptance => page("Show or change the acceptance policy.", "project acceptance [agent|manual|disabled]", "This setting applies to the current checkout."),
    };
}

pub const ShowView = enum {
    brief,
    full,
    stale,

    pub const Option = enum {
        tool,
        dependency,
        since,
        limit,

        fn line(option: Option) Str {
            return switch (option) {
                .tool => "      --tool NAME=VERSION        Compare a tool version",
                .dependency => "      --dependency NAME=VERSION  Compare a dependency version",
                .since => "      --since REV                Require an input that differs from REV",
                .limit => "  -n, --limit N                  Return at most N records (default all)",
            };
        }
    };

    pub fn options(view: ShowView) []const Option {
        return switch (view) {
            .brief, .full => &.{},
            .stale => &.{ .tool, .dependency, .since, .limit },
        };
    }

    pub fn usage(view: ShowView) Str {
        return switch (view) {
            .stale => "show --stale",
            inline else => |v| "show ID --" ++ @tagName(v),
        };
    }

    fn details(comptime view: ShowView) Str {
        comptime var flags: Str = "";
        inline for (view.options()) |option| flags = flags ++ option.line() ++ "\n";
        const compare =
            \\Repeat --tool or --dependency for different names. Missing versions are
            \\unknown. Lorebin checks recorded inputs or FILES without running tools
            \\or updating the check. Date-only checks and file times are approximate.
        ;
        return switch (view) {
            .brief => "Include warnings and the next step when available.",
            .full => "Include the record revision or visible suggestion evidence.\nWith --json, .result.checks lists recorded conditions when present.",
            .stale => flags ++ "\n" ++ compare ++ "\n\n" ++
                \\Omit the record ID. Each record keeps its own baseline. The revision
                \\filter includes local edits and excludes version-only changes.
                \\Run 'lorebin sync' after editing Markdown outside Lorebin.
            ,
        };
    }

    pub fn help(view: ShowView) Str {
        return switch (view) {
            inline else => |v| page(switch (v) {
                .brief => "Show a short record summary.",
                .full => "Read a complete record or suggestion.",
                .stale => "List local records with changed verification conditions.",
            }, v.usage(), v.details()),
        };
    }
};

pub fn suggestionAction(action: SuggestionAction) Str {
    const submission =
        \\  -t, --type TYPE     Choose work (default) or finding
        \\      --source ID     Cite one source record
        \\      --resubmit      Submit a dismissed suggestion again
        \\  -m, --message TEXT  Supply a Markdown body
        \\      --stdin         Read the body from standard input
        \\  -e, --edit          Write the body in VISUAL or EDITOR
        \\
        \\Identical submissions return the pending ID or the existing outcome.
    ;
    const message =
        \\  -m, --message TEXT  Supply the text
        \\      --stdin         Read the text from standard input
        \\      --reviewer NAME  Identify the reviewer
        \\
        \\Choose one text input. The suggestion stays pending.
    ;
    const section = "      --section NAME  Name the section (default Evidence)\n";
    return switch (action) {
        .new => page("Propose work or a finding for review in this project.", "suggestion new TITLE",
            \\      --check         Check for duplicates before submitting
            \\  -f, --file PATH     Associate a project-relative file (repeatable)
            \\      --tag TAG       Add a label (repeatable)
            \\
        ++ "\n" ++ submission ++ "\nA body is optional. The source can also be PROJECT/ID."),
        .send => page("Send a suggestion to a directly connected project.", "suggestion send PROJECT TITLE", submission ++ "\nProvide one local source and one body. Use a project slug or ID."),
        .list => page("List incoming and outgoing suggestions together, newest first.", "suggestion list",
            \\  -a, --all            Include completed inbox items
            \\      --status STATE   Select pending, accepting, accepted, dismissed or withdrawn
            \\  -t, --type TYPE      Select work or finding
            \\      --tag TAG        Match a submitted or local tag
            \\  -f, --file PATH      Match an associated file
            \\  -n, --limit N        Limit the combined results
            \\  -r, --reverse        Show the oldest items first
            \\
            \\By default, show pending and accepting inbox items and all sent items.
            \\From marks incoming suggestions and To marks sent ones. Local suggestions
            \\appear once. Choose either --all or --status. Read one with 'show ID'.
        ),
        .edit => page("Update local labels without changing the submission.", "suggestion edit ID",
            \\  --slug NAME | --remove-slug       Assign, rename or remove a slug
            \\  --add-tag TAG | --remove-tag TAG  Change local tags (repeatable)
        ),
        .history => page("Read a suggestion's history, oldest first.", "suggestion history ID", "Times are UTC when known. Inbox reviews stay private to the receiving project."),
        .review => page("Save a private review of a pending inbox suggestion.", "suggestion review ID", section ++ message),
        .request => page("Ask the sender for changes to a pending inbox suggestion.", "suggestion request ID", message ++ "\nThe sender can read this request."),
        .reply => page("Send a follow-up to the recipient of a pending suggestion.", "suggestion reply ID", section ++ message ++ "\nThe connection must be enabled."),
        .accept => page("Accept an inbox suggestion and print the local record ID.", "suggestion accept ID [--into RECORD (--preview | --revision HASH)]",
            \\Check 'similar --id ID' and 'project acceptance' first. Agents need
            \\explicit approval in manual mode. Private reviews stay in the inbox.
            \\
            \\  --into RECORD --preview        Preview evidence for local work or a finding
            \\  --into RECORD --revision HASH  Append it once and keep the record's status
            \\
            \\Omit --into to create a record. Use the preview revision (.result.revision
            \\in JSON) in the same checkout. The branch, commit and record must match.
            \\On exit 5, check 'show ID'. Preview again only if the item is pending.
            \\Retry interrupted acceptance in the original checkout.
        ),
        .dismiss => page("Decline a pending inbox suggestion.", "suggestion dismiss ID", "Use -m TEXT or --message TEXT to explain the decision to the sender."),
        .withdraw => page("Retract a pending suggestion you sent.", "suggestion withdraw ID", "Use -m TEXT or --message TEXT to explain the withdrawal to the recipient."),
    };
}

pub fn command(cmd: Command) Str {
    return switch (cmd) {
        .help => page("Show the command menu or help for a specific command.", "help [command] [subcommand]",
            \\Examples:
            \\  lorebin help
            \\  lorebin help recall
            \\  lorebin help list
            \\  lorebin help show --stale
            \\  lorebin help suggestion list
            \\  lorebin skill setup --help
        ),
        .version, .@"--version" => page("Print the installed version.", "version", "Alias: lorebin --version"),
        .resolve => page("Resolve one subject using explicit conditions and overrides.", "resolve SUBJECT [--when KEY=VALUE ...]",
            \\Only an approved, applicable decision can supply a value. Conditions
            \\use exact text. Supply --when KEY=VALUE or use --KEY VALUE for
            \\a non-reserved key. Missing context can make the answer unknown.
            \\Conflicting choices return conflict. Neither state supplies a value.
            \\Use --tool NAME=VERSION or --dependency NAME=VERSION to compare checks.
            \\  lorebin resolve sender.batch_size --when driver=2 --when lane=priority
            \\  lorebin resolve sender.batch_size --driver 2 --lane priority
        ),
        .explain => page("Trace the local reasons behind a record.", "explain ID [--reverse] [--depth N] [--limit N]",
            \\Follow supporting records and earlier decisions. Use --reverse to
            \\find affected work and choices. Cycles are visited once. Default
            \\depth is 5, with at most 30 records. Supply --when KEY=VALUE for scope.
            \\Use --tool NAME=VERSION or --dependency NAME=VERSION to compare checks.
            \\  lorebin explain retry-policy --reverse
        ),
        .recall => page("Recall evidence and decisions from this checkout.", "recall [QUERY] [flags]\n  lorebin recall --subject PATH [--when KEY=VALUE ...]\n  lorebin recall --line PATH:LINE [flags]",
            \\      --subject PATH             Find a subject and its descendants
            \\      --when KEY=VALUE           Supply a subject condition (repeatable)
            \\  -f, --file PATH                Match a project-relative file
            \\      --line PATH:LINE           Trace a source line through Git and identifiers
            \\  -n, --limit N                  Limit records (3 for text, 10 for subjects)
            \\      --max-bytes N              Share N bytes across passages (default 2400)
            \\      --tool NAME=VERSION        Compare a tool version
            \\      --dependency NAME=VERSION  Compare a dependency version
            \\
            \\A matching dotted subject takes precedence over plain text. Use
            \\--subject to select a parent or to disable text fallback.
            \\Supply a query, a file or both. Text matches can include superseded
            \\passages for historical context. Follow the replacement before acting.
            \\Line lookups include matching locations. Inspect changes with 'review'.
            \\Use 'verify ID' for all conditions. Run 'sync' after external edits.
            \\
            \\Examples:
            \\  lorebin recall sender.batch_size --when driver=2
            \\  lorebin recall "third upload attempt"
            \\  lorebin recall --file src/index.zig
            \\  lorebin recall --line src/index.zig:29
        ),
        .remember => page("Save reusable project knowledge and print its ID.", "remember TITLE",
            \\  -t, --type TYPE       Choose finding (default), observation, decision,
            \\                        constraint or work
            \\      --subject PATH    Group records by dotted name such as sender.batch
            \\      --when KEY=VALUE  Restrict applicability (repeatable)
            \\      --value TEXT      Set a decision value or constraint rule
            \\      --command TEXT    Record an observation command without executing it
            \\      --metric KEY=NUM  Record a numeric observation (repeatable)
            \\      --based-on ID     Cite a reason for this record
            \\      --overrides ID    Override a broader decision on this subject
            \\      --constrained-by ID  Link a constraint
            \\      --contradicts ID  Link a competing claim
            \\      --derived-from ID Link the original record
            \\      --supports ID     Connect evidence to a claim
            \\      --informs ID      Connect a finding to a decision
            \\      --produces ID     Connect work to an outcome
            \\      --origin REF      Cite one qualified source project record
            \\  -m, --message TEXT    Supply a Markdown body
            \\      --stdin           Read the body from standard input
            \\  -e, --edit            Write the body in VISUAL or EDITOR
            \\  -f, --file PATH       Associate a project-relative file (repeatable)
            \\      --scope TEXT      Describe when this applies
            \\      --evidence TEXT   Give supporting evidence for a finding
            \\      --rationale TEXT  Explain a decision
            \\      --recheck TEXT    Explain when to repeat the check
            \\      --source ID       Link supporting evidence (repeatable)
            \\      --supersedes ID   Replace a record of the same kind (repeatable)
            \\      --next TEXT       Leave a next step for unfinished work
            \\      --depends-on ID   Name a prerequisite for work (repeatable)
            \\      --slug NAME       Choose a unique lowercase name
            \\      --tag TAG         Add a label (repeatable)
            \\      --check           Exit 4 without saving on a likely duplicate
            \\
        ++ "\n" ++ verification_options ++ "\n\n" ++
            \\Keep measurements in observations. Cite them with --based-on.
            \\Only record approved decisions. Use --supersedes to revise a choice.
            \\Use --overrides for a narrower exception that leaves the default intact.
            \\
            \\Examples:
            \\  lorebin remember "Third attempts recovered 89 uploads" --slug retries
            \\  lorebin remember "Keep three attempts" --type decision --source retries
            \\  lorebin remember "Investigate timeouts" --type work --next "Replay one failure."
        ),
        .add => page("Create open work and print its ID.", "add TITLE",
            \\  -m, --message TEXT    Describe the work
            \\      --stdin           Read the description from standard input
            \\  -e, --edit            Write the description in VISUAL or EDITOR
            \\      --slug NAME       Choose a short name
            \\      --next TEXT       Leave a concrete next step
            \\      --depends-on ID   Name a prerequisite (repeatable)
            \\  -f, --file PATH       Associate a project-relative file (repeatable)
            \\      --subject PATH    Group related records under a dotted subject
            \\      --based-on ID     Cite a reason for this task
            \\      --check           Exit 4 without saving on a likely duplicate
            \\
            \\Accepts the options of 'remember --type work'. Omit --type.
            \\
            \\  lorebin add "Fix the retry logic" --slug retry-fix
            \\  lorebin add "Update documentation" --depends-on retry-fix
        ),
        .done => page("Close open work by ID, short ID or slug.", "done ID",
            \\  -m, --message TEXT    Append a resolution
            \\      --stdin           Read the resolution from standard input
            \\  -e, --edit            Write the resolution in VISUAL or EDITOR
            \\      --revision HASH   Reject stale edits
            \\
            \\Removes Next step sections and their subsections, retains prior
            \\resolutions and prints the closed record's ID. Reopen with
            \\'lorebin edit ID --status open'.
            \\
        ++ "\n" ++ verification_options ++ "\n\n" ++
            \\  lorebin done retry-fix -m "Fixed exponential backoff calculation"
        ),
        .@"resume" => page("List open investigations by last update or read a handoff.", "resume [ID]",
            \\Use an ID or slug to see attempts, progress, verification, blockers and
            \\the next step. Use 'show ID' to inspect completed work.
        ),
        .verify => page("Inspect recorded conditions or save a check you just ran.", "verify ID [flags]\n  lorebin verify ID --now",
            \\  --tool NAME=VERSION        Compare or record a tool version
            \\  --dependency NAME=VERSION  Compare or record a dependency version
            \\  --now                      Record a check with the current platform and Git state
            \\  --input PATH               Record a project-relative input with --now
            \\  --revision HASH            Reject a concurrent edit with --now
            \\
            \\Inspection is read-only. Lorebin never runs a test for you. After a
            \\fresh check, supply all its inputs and versions again with --now.
            \\Use 'show --stale' to find changed conditions across this checkout.
        ),
        .review => page("Find evidence and checks affected by changes to tracked files.", "review [--diff | --staged]",
            \\  --diff                     Review unstaged changes (default)
            \\  --staged                   Review the index against recorded revisions
            \\  --limit N                  Return at most N records (default 3)
            \\  --max-bytes N              Share N bytes across passages (default 2400)
            \\  --tool NAME=VERSION        Compare a tool version
            \\  --dependency NAME=VERSION  Compare a dependency version
            \\
            \\Check both added and removed lines. Inspect skipped files and lines.
            \\Identifier matches are leads. Use 'why COMMIT' to inspect a commit.
        ),
        .suggestion => page("Manage suggestions for this project.", "suggestion <action> [arguments]",
            \\  new TITLE           Propose local work or a finding
            \\  send PROJECT TITLE  Send a suggestion to another project
            \\  list                List incoming and outgoing suggestions together
            \\  edit ID             Change local tags or the slug
            \\  history ID          Read the exchange in order
            \\  review ID           Save a private inbox note
            \\  request ID          Ask the sender for changes
            \\  reply ID            Send a follow-up to the recipient
            \\  accept ID           Create a record or add evidence to an existing one
            \\  dismiss ID          Decline an incoming suggestion
            \\  withdraw ID         Retract a suggestion you sent
            \\
            \\Read an item with 'lorebin show ID'. Run 'lorebin help suggestion <action>'
            \\for the options that apply to that action.
        ),
        .init => page("Create .lorebin/ with a project ID and preserve existing records.", "init", "Use 'lorebin project upgrade' to add an ID to an existing project."),
        .project => page("Manage project IDs, checkouts and connections.", "project [command]",
            \\Commands:
            \\  Run project alone for the current checkout or show PROJECT for another project.
            \\  upgrade       Assign an ID if this project has none
            \\  fork          Assign an independent ID and save the previous ID
            \\  list          List registered checkouts, project slugs and IDs
            \\  discover DIR  Register projects in or below DIR
            \\  prefer DIR    Choose the checkout for external reads
            \\  forget DIR    Remove DIR from the registry without deleting files
            \\
            \\Connections from this checkout:
            \\  connections         List suggested and enabled projects
            \\  connect PROJECT     Enable a connection to another project
            \\  disconnect PROJECT  Disable a connection to another project
            \\  scope               Show the default search scope
            \\  scope connected     Include enabled direct connections (default)
            \\  scope local         Limit ordinary searches to this checkout
            \\  acceptance [MODE]   Show or set agent (default), manual or disabled
            \\
            \\Use a slug or full project ID for PROJECT. A slug comes from the checkout
            \\directory, such as zenv. If several projects share that name, Lorebin adds
            \\the parent directory, as in develop-zenv. See 'lorebin project list'.
            \\To suggest connections in Git, list one full ID per line in .lorebin/connections.
            \\Commit .lorebin/id and, after a fork, .lorebin/forked-from.
        ),
        .list => page("List current records by default, newest first.", "list",
            \\  -a, --all            Show all records, including superseded ones
            \\      --ready          Show open work items with all dependencies closed
            \\  -t, --type TYPE      Select work, observation, finding, decision or constraint
            \\      --status STATE   Select open or closed work items
            \\      --tag TAG        Match a tag
            \\  -f, --file PATH      Match an associated file
            \\  -n, --limit N        Return at most N items after sorting
            \\      --updated        Sort records by their last update and show the time
            \\  -r, --reverse        Show the oldest items first
            \\
            \\Use --type finding or --type decision to browse current records of that type.
            \\Add --all to include superseded records. The default list in a terminal
            \\also counts open work items, current knowledge, and inbox items.
            \\Pipes and JSON omit these counts.
            \\
            \\Record lists use the local index. Run 'lorebin sync' after editing records
            \\outside Lorebin or switching branches.
            \\
            \\Records sort by creation time unless you pass --updated. Records without
            \\UPDATED use CREATED. The full ID breaks ties in either order. In a terminal,
            \\record IDs start at four characters and grow until unique.
            \\Pipes and JSON keep full IDs. Use 'suggestion list' for suggestions.
        ),
        .show => page("Summarize a record, suggestion or project.", "show ID [flags]\n  lorebin show --stale",
            \\  --brief      Show a short record summary with warnings and next steps
            \\  --full       Read a complete record or suggestion
            \\  --stale      List changed verification conditions across this checkout
            \\
            \\Choose a view. Run 'lorebin help show --stale' for report options
            \\or 'lorebin help verify' for one record.
            \\
            \\Use an ID, unique prefix or slug. Local records and suggestions take
            \\priority over projects. Use PROJECT/ID or PROJECT/SLUG for a registered
            \\project's records. A project ID alone shows the checkout.
            \\For a superseded record, .result.superseded_by lists replacements in
            \\JSON. An empty list means no replacements and null means the check failed.
            \\Use 'similar --id ID' for related work or 'suggestion history ID' for reviews.
        ),
        .similar => page("Find related records and inbox suggestions.", "similar TITLE [flags]\n  lorebin similar --id ID",
            \\      --id ID       Use an existing item's title and files, excluding itself
            \\  -t, --type TYPE   Filter by work, observation, finding, decision or constraint when supplying a title
            \\  -f, --file PATH   Add a file when supplying a title (repeatable)
            \\  -n, --limit N     Show at most N matches (default 10)
            \\
            \\Use -- before a literal title that starts with a dash. With --id PROJECT/ID
            \\the default scope is the selected external checkout.
            \\
        ++ "\n" ++ similar_scope ++ "\n\n" ++
            \\Matches include closed work items and omit superseded records.
            \\Each record counts once toward the limit.
            \\Run 'lorebin sync' in each checkout changed outside Lorebin.
            \\Compare revisions if checkouts disagree. If .incomplete is true in JSON,
            \\read .skipped to see which checkouts or projects were unavailable.
        ),
        .remove => page("Permanently delete a record from this checkout.", "remove ID",
            \\Use a full ID, a unique prefix or a slug. Use --root DIR to select a checkout.
            \\
            \\  --dry-run          Show what would be removed and any blockers
            \\  --revision HASH    Require the revision from the preview or show --json
            \\
            \\Removal stops if the directory contains attachments or if another local
            \\record or a source file scanned by 'ref' mentions the full record ID.
            \\This also blocks a dry run. Both exit with code 2 and list the blockers.
            \\Check other projects and checkouts separately. Removal preserves
            \\suggestion history and updates the index.
            \\
            \\Example:
            \\  lorebin remove old-check --dry-run --json
        ),
        .edit => page("Update a local record by ID, short ID or slug.", "edit ID",
            \\  --slug NAME | --remove-slug       Assign, rename or remove a slug
            \\  --add-tag TAG | --remove-tag TAG
            \\  --append SECTION                  Supply -m TEXT, --message TEXT or --stdin
            \\  --title TITLE                     Change the title
            \\  --status open|closed              Reopen or close work
            \\  --revision HASH                   Reject stale edits
            \\  --subject PATH | --remove-subject
            \\  --when KEY=VALUE | --remove-when KEY
            \\  --value TEXT | --remove-value
            \\  --command TEXT | --remove-command
            \\  --metric KEY=NUM | --remove-metric KEY
            \\  --add-based-on ID | --remove-based-on ID
            \\  --add-overrides ID | --remove-overrides ID
            \\  --add-file PATH | --remove-file PATH
            \\  --add-source ID | --remove-source ID
            \\  --add-dependency ID | --remove-dependency ID
            \\  --replace SECTION                 Supply -m TEXT, --message TEXT or --stdin
            \\  --clear SECTION                   Remove the section and its subsections
            \\
        ++ "\n" ++ verification_options ++ "\n\n" ++
            \\Use --add-RELATION ID or --remove-RELATION ID for the local links
            \\in 'help remember'. Conditions and metrics are updated by name.
            \\Close any open code fence or HTML comment before adding a new section.
            \\With no changes specified, edit opens a record in VISUAL or EDITOR.
            \\A changed record gets a new UPDATED timestamp and keeps its original CREATED.
            \\
            \\Examples:
            \\  lorebin edit ID --slug fix-cache
            \\  lorebin edit fix-cache --append Findings -m "The cache was stale."
            \\  lorebin edit fix-cache --verified now --tool zig=0.17.1 --input build.zig
            \\  lorebin edit fix-cache --clear "Next step" --status closed
        ),
        .sync => page("Update this checkout's SQLite index from Markdown.", "sync [ID ...]",
            \\Give full record IDs to check just those records, including deleted ones.
            \\Without IDs, check all records. Use this after a merge, branch switch
            \\or other external changes when you do not know every affected ID.
            \\
            \\Lorebin saves update the existing index automatically. Initial builds
            \\and recovery check the entire checkout, even when you supply IDs.
            \\Sync reports additions, updates and removals and leaves Markdown untouched.
            \\
            \\Examples:
            \\  lorebin sync k7mx4p9q2v8d r3nw8v2bk5ft
            \\  lorebin --root DIR sync --json
        ),
        .query => page("Run one read-only SQL statement on this checkout's index.", "query (SQL | --stdin)",
            \\Quote the SQL or use --stdin to read it from standard input.
            \\Run 'lorebin sync' first to build the index or pick up external edits.
            \\The query never refreshes the index or searches connected projects.
            \\
            \\Use subjects.path to discover values of records.subject.
            \\Join records to conditions, properties, metrics, tags, files, links,
            \\sections or content using doc.
            \\Use sqlite_schema or PRAGMA table_info(records) to inspect the schema.
            \\Text output has a header and tab-separated fields. With --json, read
            \\result.columns and result.rows in the same column order.
            \\
            \\Examples:
            \\  lorebin query "SELECT kind, count(*) FROM records GROUP BY kind"
            \\  lorebin query "SELECT name, sql FROM sqlite_schema WHERE type = 'table'"
        ),
        .search => page("Find ranked passages using a query, a file or both.", "search [QUERY]",
            \\Options:
            \\      --brief         Print only IDs and titles (default 5 records)
            \\      --local         Search only the current checkout
            \\      --connected     Include this checkout's enabled connections
            \\      --depth N       Follow up to N hops with --connected (default 1)
            \\      --project NAME  Search a project by slug or ID (repeatable)
            \\      --global        Search the current and all registered projects
            \\  -t, --type TYPE     Filter by work, observation, finding, decision or constraint
            \\      --status STATE  Filter by open or closed work items
            \\      --tag TAG       Match a tag
            \\  -n, --limit N       Return at most N matching records
            \\  -f, --file PATH     Match a project-relative path in a record's FILES
            \\      --max-bytes N   Share N bytes across headings and passages (default 8000)
            \\
            \\With --brief, external IDs include the project. Use --limit to change
            \\the record count. Omit --max-bytes because it applies to passages.
            \\A match on a superseded record leads to its current replacements.
            \\Use 'list --all' and 'show ID' to inspect earlier records.
            \\Search includes enabled direct connections by default. Choose one scope
            \\to override the setting shown by 'lorebin project scope' for this query.
            \\See 'lorebin project list' for project slugs and IDs.
            \\Search uses each checkout's index. Run 'lorebin sync' in each checkout
            \\where records changed outside Lorebin.
            \\
            \\Examples:
            \\  lorebin search -- --json
            \\  lorebin search --brief "broken links"
            \\  lorebin search --file README.md
            \\  lorebin search "broken links" --file README.md --max-bytes 2000
            \\  lorebin search "broken links" --connected --depth 2
            \\  lorebin search "broken links" --global
        ),
        .why => page("Find evidence for a line, commit or local Git changes.", "why PATH:LINE [flags]\n  lorebin why --file PATH --line LINE [flags]\n  lorebin why COMMIT [flags]\n  lorebin why --diff [flags]\n  lorebin why --staged",
            \\Choose one target:
            \\  PATH:LINE           Read a project-relative file at a line starting at 1
            \\  -f, --file PATH     Pass the path separately with --line LINE
            \\      --line LINE     Give the line number with --file
            \\  COMMIT              Use HEAD or a unique short or full local commit ID
            \\      --diff          Compare tracked working files with the Git index
            \\      --staged        Compare the Git index with HEAD or an empty tree
            \\
            \\Options:
            \\  -n, --limit N       Return at most N records (default 3)
            \\      --max-bytes N   Share N bytes across headings and passages (default 8000)
            \\
            \\A line lookup also works without Git. Use --file and --line when
            \\the path contains a colon. A commit lookup shows the message and
            \\compares the commit with its first parent. Lorebin follows the task
            \\ID at the start of the subject and direct SOURCE links.
            \\
            \\Git reviews search local records for identifiers on removed and added
            \\lines. Text matches are leads. Check the cited passages and any skips.
            \\Untracked files and the project's .lorebin directory are excluded.
            \\For --diff and --staged, recheck warnings apply only to returned records.
            \\Supply current versions with --tool NAME=VERSION or --dependency NAME=VERSION.
            \\
            \\Examples:
            \\  lorebin why src/index.zig:29
            \\  lorebin why --file src/index.zig --line 29 --json
            \\  lorebin why ac689b8
            \\  lorebin why --diff
            \\  lorebin why --staged --json
        ),
        .ref => page("Find references in the current checkout's records and source files.", "ref ID",
            \\Use a full ID, a unique ID prefix or a slug.
            \\Use PROJECT/ID or PROJECT/SLUG to find qualified mentions.
            \\PROJECT can be a slug or full project ID from 'lorebin project list'.
            \\Lorebin checks that the target exists in the selected checkout.
        ),
        .doctor => page("Check links, decision conflicts and task handoffs.", "doctor",
            \\Report duplicate slugs, missing targets, invalid dependencies, cycles and closed work items
            \\with a nonempty Next step section. Flag SUPERSEDES on work, between
            \\different record types or on replacements marked as unapproved.
            \\Flag current decisions that replace the same earlier decision, even
            \\through a chain of replacements. Review their text before resolving them.
            \\
            \\For qualified SOURCE and ORIGIN links, distinguish unavailable projects
            \\from missing records in the selected checkout. Exit with code 2 on problems.
        ),
        .skill => page("Manage the Lorebin skill for coding agents.", "skill [command]",
            \\Commands:
            \\  setup   Install or upgrade the skill for detected or selected agents
            \\  status  Check installed skill files
            \\  remove  Remove skill files installed by Lorebin
            \\  show    Print the short agent guide or one topic
            \\
            \\Run 'lorebin help skill [command]' for details.
        ),
    };
}

pub const skill_show = page("Print the short agent guide or one topic as Markdown.", "skill show [TOPIC]",
    \\Omit TOPIC for the essentials and a list of topics. You can read any
    \\guide without installing the skill or opening a project.
    \\
    \\Topics:
    \\  records      Create, update and close records
    \\  handoff      Resume work or leave it for someone else
    \\  suggestions  Manage incoming and outgoing suggestions
    \\  connections  Search other projects and share findings
    \\  query        Query the checkout's SQLite index
);

const agent_options =
    \\Options:
    \\      --agent NAME  Select an agent (repeatable)
    \\      --project     Use the project directory (required with --root)
;
const agents = "\n\nAgents: codex, claude, pi, antigravity, opencode";
const dry_run = "\n      --dry-run     Preview changes without writing files";

pub fn skillAction(action: skill.Action) Str {
    return switch (action) {
        .setup => page("Install or upgrade the skill for detected or selected agents.", "skill setup", agent_options ++ dry_run ++
            "\n      --force       Replace an edited or unrecognized file" ++ agents ++
            "\n\nSetup upgrades unchanged older installations without --force."),
        .status => page("Check installed skill files for all or selected agents.", "skill status", agent_options ++ agents ++
            "\n\nStates:\n" ++
            \\  current    Matches this version's installed skill
            \\  outdated   Matches an older installation that setup can upgrade
            \\  missing    No skill file exists
            \\  unmanaged  The file was edited or is unrecognized
            \\  unsafe     Lorebin cannot safely install or remove the file here
        ),
        .remove => page("Remove unchanged skill files installed by Lorebin.", "skill remove", agent_options ++ dry_run ++ agents),
    };
}

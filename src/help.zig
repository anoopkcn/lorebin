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

pub const Command = enum { help, version, @"--version", skill, init, project, resolve, explain, list, search, sync, query, ref, doctor, show, edit, remove, suggestion, recall, remember, add, @"resume", done, verify, review };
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

const creation_options =
    \\  -m, --message TEXT       Supply a Markdown body
    \\      --stdin              Read the body from standard input
    \\  -e, --edit               Write the body in VISUAL or EDITOR
    \\      --slug NAME          Choose a unique lowercase name
    \\      --tag TAG            Add a label (repeatable)
    \\  -f, --file PATH          Associate a project-relative file (repeatable)
    \\      --subject PATH       Group records by dotted name such as sender.batch
    \\      --when KEY=VALUE     Restrict applicability (repeatable)
    \\      --scope TEXT         Describe when this applies
    \\      --recheck TEXT       Say when to retest or reconsider a decision
    \\      --check              Exit 4 without saving on a likely duplicate
    \\      --suggest            Submit to this project's inbox for review
    \\      --resubmit           With --suggest, propose a dismissed item again
    \\
    \\With --suggest, cite at most one --source. Use 'suggestion edit' to
    \\name the proposal. Set --origin and verification only on saved records.
    \\
    \\Links (repeatable except --origin):
    \\      --source ID          Link supporting evidence
    \\      --based-on ID        Cite a reason for this record
    \\      --constrained-by ID  Link a constraint
    \\      --contradicts ID     Link a competing claim
    \\      --derived-from ID    Link the original record
    \\      --supports ID        Connect evidence to a claim
    \\      --informs ID         Connect a finding to a decision
    \\      --produces ID        Connect work to an outcome
    \\      --origin REF         Cite a record in another project
    \\
++ "\n" ++ verification_options;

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
    \\  recall          Find local evidence by text, file, line or subject
    \\  remember        Save an observation, finding, decision or constraint
    \\  resolve         Choose the applicable decision for a subject
    \\  explain         Trace a record's evidence or see what depends on it
    \\  show            Read a record, suggestion or project summary
    \\  verify          Inspect checks, find stale records or save a new check
    \\  review          Compare Git changes or a commit with project memory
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
    \\  list            Browse records, the inbox or the outbox
    \\  edit            Update a record
    \\  remove          Delete an unreferenced local record
    \\  suggestion      Manage incoming and outgoing suggestions
    \\
    \\Discovery:
    \\  search          Search across projects or find similar records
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
            \\With local, 'search' checks this checkout and 'search --similar' checks
            \\this project's worktrees.
        ),
        .acceptance => page("Show or change the acceptance policy.", "project acceptance [agent|manual|disabled]", "This setting applies to the current checkout."),
    };
}

pub const similar = page("Find related records and inbox suggestions.", "search --similar TITLE [flags]\n  lorebin search --similar --id ID",
    \\      --id ID       Use an existing item's title and files, excluding itself
    \\  -t, --type TYPE   Filter by record type when supplying a title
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
);

pub const ShowView = enum {
    brief,
    full,

    pub fn usage(view: ShowView) Str {
        return switch (view) {
            inline else => |v| "show ID --" ++ @tagName(v),
        };
    }

    pub fn help(view: ShowView) Str {
        return switch (view) {
            .brief => page("Show a short record or suggestion summary.", ShowView.brief.usage(), "Include warnings and the next step when available."),
            .full => page("Read a complete record or suggestion.", ShowView.full.usage(), "Include the record revision or visible suggestion evidence.\nWith --json, .result.checks lists recorded conditions when present."),
        };
    }
};

pub const stale = page("List local records with changed verification conditions.", "verify --stale",
    \\      --tool NAME=VERSION        Compare a tool version
    \\      --dependency NAME=VERSION  Compare a dependency version
    \\      --since REV                Require an input that differs from REV
    \\  -n, --limit N                  Return at most N records (default all)
    \\
    \\Each record keeps its own baseline. The revision filter includes local
    \\edits and excludes version-only changes. Omit the record ID.
    \\Missing versions are unknown. Dates and file times are approximate.
    \\Run 'lorebin sync' after editing Markdown outside Lorebin.
    \\
    \\  lorebin verify --stale --since HEAD
);

pub fn suggestionAction(action: SuggestionAction) Str {
    const submission =
        \\  -t, --type TYPE       Choose work, finding, observation, decision or constraint
        \\      --subject PATH    Group by subject
        \\      --when KEY=VAL    Set a condition (repeatable)
        \\      --value TEXT      Set a decision value or constraint rule
        \\      --rationale TEXT  Explain a decision
        \\      --metric KEY=N    Add an observation metric (repeatable)
        \\      --command TEXT    Record a command without running it
        \\      --evidence TEXT   Give evidence for a finding
        \\      --next TEXT       Give a next step for work
        \\      --scope TEXT      Describe when this applies
        \\      --recheck TEXT    Say when to reconsider
        \\      --source ID       Cite one source record
        \\      --resubmit        Submit a dismissed suggestion again
        \\  -m, --message TEXT    Supply a Markdown body
        \\      --stdin           Read the body from standard input
        \\  -e, --edit            Write the body in VISUAL or EDITOR
        \\
        \\The default is work. A metric or command implies observation.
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
        .new => page("Propose a record for review in this project.", "suggestion new TITLE",
            \\      --check           Check for duplicates before submitting
            \\  -f, --file PATH       Associate a project-relative file (repeatable)
            \\      --tag TAG         Add a label (repeatable)
            \\
        ++ "\n" ++ submission ++ "\nA body is optional. The source can also be PROJECT/ID."),
        .send => page("Send a suggestion to a directly connected project.", "suggestion send PROJECT TITLE", submission ++ "\nProvide one local source and one body. Use a project slug or ID."),
        .list => page("List incoming and outgoing suggestions together, newest first.", "suggestion list",
            \\  -a, --all            Include completed inbox items
            \\      --status STATE   Select pending, accepting, accepted, dismissed or withdrawn
            \\  -t, --type TYPE      Select work, finding, observation, decision or constraint
            \\      --tag TAG        Match a submitted or local tag
            \\  -f, --file PATH      Match an associated file
            \\  -n, --limit N        Limit the combined results
            \\  -r, --reverse        Show the oldest items first
            \\
            \\By default, show pending and accepting inbox items and all sent items.
            \\Use 'list --inbox' or 'list --outbox' for one direction.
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
        .accept => page("Accept an inbox suggestion and print the local record ID.", "suggestion accept ID [--type TYPE] [--into RECORD (--preview | --revision HASH)]",
            \\Check 'search --similar --id ID' and 'project acceptance' first. Agents need
            \\explicit approval in manual mode. Private reviews stay in the inbox.
            \\
            \\  -t, --type TYPE                Require the reviewed suggestion type
            \\  --into RECORD --preview        Preview evidence for local work or a finding
            \\  --into RECORD --revision HASH  Append it once and keep the record's status
            \\
            \\Use --type observation to accept a measurement. A type mismatch exits 4
            \\without accepting anything. Creating a decision requires --type decision
            \\and approval for that choice. Approval of evidence does not cover policy.
            \\
            \\Omit --into to create a record of the proposed type. Its local links
            \\must resolve in this checkout. With --into, use the preview revision
            \\(.result.revision in JSON) in the same checkout, branch and commit.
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
            \\  lorebin help verify --stale
            \\  lorebin help suggestion list
            \\  lorebin skill setup --help
        ),
        .version, .@"--version" => page("Print the installed version.", "version", "Alias: lorebin --version"),
        .resolve => page("Resolve one subject using explicit conditions and overrides.", "resolve SUBJECT [--when KEY=VALUE ...]",
            \\Only an approved, applicable decision can supply a value. Conditions
            \\use exact text. Supply --when KEY=VALUE or use --KEY VALUE for
            \\a non-reserved key. Missing context can make the answer unknown.
            \\Check Missing context (.result.missing in JSON) for condition names.
            \\Resolve each context separately. Conflicts and unknowns supply no value.
            \\Reconsideration criteria are reminders. They never change the value.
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
        .recall => page("Recall evidence and decisions from this checkout.", "recall [QUERY] [flags]\n  lorebin recall --subject PATH [--when KEY=VALUE ...]\n  lorebin recall --line PATH:LINE",
            \\      --subject PATH             Find a subject and its descendants
            \\      --when KEY=VALUE           Supply a subject condition (repeatable)
            \\  -f, --file PATH                Match a project-relative file
            \\      --line PATH:LINE           Trace a source line through Git and identifiers
            \\      --brief                    Keep one main passage and shorten numeric observations
            \\  -n, --limit N                  Limit records (10 for subjects, otherwise 3)
            \\      --max-bytes N              Share N bytes across passages (default 2400)
            \\      --tool NAME=VERSION        Compare a tool version
            \\      --dependency NAME=VERSION  Compare a dependency version
            \\
            \\A matching dotted subject takes precedence over plain text. Use
            \\--subject to select a parent or to disable text fallback.
            \\Decisions on the exact subject are resolved before the result limit.
            \\Use the heading (.result.resolution in JSON) to check the choice.
            \\Supply a query, a file or both. Text matches can include superseded
            \\passages for historical context. Follow the replacement before acting.
            \\Text recall favors passages matching more query terms. A second
            \\passage can add missing terms or show an earlier attempt alongside
            \\a resolution. Use --brief to skip it and keep scope and check warnings.
            \\Line lookups use Git history and identifiers. Use --file for broader
            \\matches. Line numbers start at 1. Git is optional.
            \\Use 'verify ID' for all conditions. Run 'sync' after external edits.
            \\
            \\Examples:
            \\  lorebin recall sender.batch_size --when driver=2
            \\  lorebin recall "third upload attempt"
            \\  lorebin recall --brief --file src/index.zig --dependency sqlite=3
            \\  lorebin recall --line src/index.zig:30
        ),
        .remember => page("Save reusable project knowledge and print its ID.", "remember TITLE",
            \\  -t, --type TYPE          Choose finding, observation, decision
            \\                           or constraint. Use 'add' for work.
            \\      --value TEXT         Set a decision value or constraint rule
            \\      --command TEXT       Record an observation command without running it
            \\      --metric KEY=NUM     Record a numeric observation (repeatable)
            \\      --evidence TEXT      Give supporting evidence for a finding
            \\      --rationale TEXT     Explain a decision
            \\      --overrides ID       Override a broader decision on this subject
            \\      --supersedes ID      Replace a record of the same kind (repeatable)
        ++ "\n" ++ creation_options ++ "\n\n" ++
            \\Without --type, --metric or --command saves an observation.
            \\Otherwise the default is a finding. Cite observations with --based-on.
            \\Propose decisions with --suggest. Use --supersedes to revise a choice.
            \\Use --overrides for a narrower exception that leaves the default intact.
            \\Use --value for today's choice and --rationale for its reason.
            \\Use --recheck to name what to reconsider and when. Only --when
            \\sets conditions that resolve evaluates.
            \\
            \\Examples:
            \\  lorebin remember "Keep retries" --type decision --suggest
            \\  lorebin remember "Third upload attempt" --metric recovered=89 --slug retries
            \\  lorebin remember "Keep retries" --type decision --based-on retries \
            \\    --subject upload.attempts --value 3 --recheck "Review fewer attempts after the next outage"
        ),
        .add => page("Create open work and print its ID.", "add TITLE",
            \\      --next TEXT          Leave a concrete next step
            \\      --depends-on ID      Name a prerequisite (repeatable)
        ++ "\n" ++ creation_options ++ "\n\n" ++
            \\Use 'remember' for findings, observations, constraints and decisions.
            \\
            \\Examples:
            \\  lorebin add "Check the retry limit" --suggest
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
            \\'lorebin edit ID --reopen'.
            \\
        ++ "\n" ++ verification_options ++ "\n\n" ++
            \\  lorebin done retry-fix -m "Fixed exponential backoff calculation"
        ),
        .@"resume" => page("List open investigations by last update or read a handoff.", "resume [ID]",
            \\Use an ID or slug to see attempts, progress, verification, blockers and
            \\the next step. Use 'show ID' to inspect completed work.
        ),
        .verify => page("Inspect recorded conditions or save a check you just ran.", "verify ID [flags]\n  lorebin verify ID --now [flags]\n  lorebin verify --stale",
            \\  --tool NAME=VERSION        Compare or record a tool version
            \\  --dependency NAME=VERSION  Compare or record a dependency version
            \\  --now                      Record a check with the current platform and Git state
            \\  --input PATH               Record a project-relative input with --now
            \\  --revision HASH            Reject a concurrent edit with --now
            \\
            \\Inspection is read-only. Lorebin never runs a test for you. After a
            \\fresh check, supply all its inputs and versions again with --now.
            \\Use 'verify --stale' to find changed conditions across this checkout.
            \\Run 'lorebin help verify --stale' for filters and examples.
        ),
        .review => page("Find evidence for Git changes or a commit.", "review [--diff | --staged | --commit COMMIT]",
            \\      --diff                     Review unstaged changes (default)
            \\      --staged                   Review the index against HEAD
            \\      --commit COMMIT            Inspect HEAD or a unique local commit ID
            \\  -n, --limit N                  Return at most N records (default 3)
            \\      --max-bytes N              Share N bytes across passages (default 2400)
            \\      --tool NAME=VERSION        Compare a tool version for local changes
            \\      --dependency NAME=VERSION  Compare a dependency for local changes
            \\
            \\A commit review shows its message, follows the task ID at the start
            \\of the subject and compares the commit with its first parent.
            \\Local reviews also check records tied to changed files. Untracked
            \\files and .lorebin are excluded. Check cited passages and skipped lines.
            \\
            \\  lorebin review
            \\  lorebin review --staged
            \\  lorebin review --commit HEAD
        ),
        .suggestion => page("Manage suggestions for this project.", "suggestion <action> [arguments]",
            \\  new TITLE           Propose a local record for review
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
            \\Use 'list --inbox' or 'list --outbox' for active suggestions.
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
            \\      --inbox          Show active local and incoming suggestions
            \\      --outbox         Show active suggestions sent to other projects
            \\  -a, --all            Include closed work, older records or past suggestions
            \\      --ready          Show open work items with all dependencies closed
            \\  -t, --type TYPE      Select work, observation, finding, decision or constraint
            \\      --status STATE   Select open or closed work, or a suggestion status
            \\      --tag TAG        Match a tag
            \\  -f, --file PATH      Match an associated file
            \\  -n, --limit N        Return at most N items after sorting
            \\      --updated        Sort records by their last update and show the time
            \\  -r, --reverse        Show the oldest items first
            \\
            \\Choose --inbox or --outbox to see pending and accepting suggestions.
            \\Decision proposals show their subject, conditions and proposed value.
            \\Check the active choice with 'resolve SUBJECT' for each context.
            \\Filter either view with --type, --file or --tag. Add --all for history
            \\or --status pending, accepting, accepted, dismissed or withdrawn.
            \\Use --ready for recorded work and --updated for recorded items.
            \\
            \\Use --type finding or --type decision to browse current records of that type.
            \\Add --all to include superseded records. The default list in a terminal
            \\also counts open work, current knowledge and active items in both boxes.
            \\Pipes and JSON omit these counts.
            \\
            \\Record lists use the local index. Run 'lorebin sync' after editing records
            \\outside Lorebin or switching branches.
            \\
            \\Records sort by creation time unless you pass --updated. Records without
            \\UPDATED use CREATED. The full ID breaks ties in either order. In a terminal,
            \\record IDs start at four characters and grow until unique.
            \\Pipes and JSON keep full IDs. Use 'suggestion list' for both directions.
        ),
        .show => page("Summarize a record, suggestion or project.", "show ID",
            \\  --brief      Show a short record or suggestion summary
            \\  --full       Read a complete record or suggestion
            \\
            \\Use an ID, unique prefix or slug. Local records and suggestions take
            \\priority over projects. Use PROJECT/ID or PROJECT/SLUG for a registered
            \\project's records. A project ID alone shows the checkout.
            \\For a superseded record, .result.superseded_by lists replacements in
            \\JSON. An empty list means no replacements and null means the check failed.
            \\Use 'search --similar --id ID' for related work. Read suggestion reviews
            \\with 'suggestion history ID'.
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
            \\  --reopen                          Reopen closed work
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
            \\  lorebin done fix-cache -m "The cache now refreshes."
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
        .search => page("Find passages or related records and suggestions.", "search [QUERY] [flags]\n  lorebin search --similar (TITLE | --id ID)",
            \\Options:
            \\      --similar       Find related records and suggestions by title or --id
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
            \\  lorebin search --similar --id retry-fix
            \\  lorebin help search --similar
            \\  lorebin search --file README.md
            \\  lorebin search "broken links" --file README.md --max-bytes 2000
            \\  lorebin search "broken links" --connected --depth 2
            \\  lorebin search "broken links" --global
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
            \\through a chain of replacements. Also flag different values for
            \\the same subject and conditions. Review the choices before resolving them.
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

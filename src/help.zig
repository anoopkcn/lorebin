const std = @import("std");
const mem = std.mem;
const terminal = @import("terminal.zig");
const skill = @import("skill.zig");
const Record = @import("Record.zig");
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

const commands = @import("commands.zig");
const Command = commands.Command;

const width_limit = 88;
const spaces: [width_limit]u8 = @splat(' ');
const Option = struct { Str, Str };
const Page = struct { full: Str, compact: Str };

fn optionList(comptime options: []const Option) Str {
    var width: usize = 0;
    for (options) |opt| {
        if (opt[1].len != 0) width = @max(width, opt[0].len);
    }
    var rows: Str = "";
    for (options) |opt| {
        const label = opt[0];
        rows = rows ++ "  " ++ label;
        if (opt[1].len != 0) rows = rows ++ spaces[0 .. width + 2 - label.len] ++ opt[1];
        rows = rows ++ "\n";
    }
    return rows;
}

const common_options = [_]Option{
    .{ "--root DIR", "Use this directory as the project root" },
    .{ "--json", "Print the result as JSON" },
    .{ "--help", "Show help for this command" },
    .{ "--", "Treat the remaining arguments as literal values" },
};
const global_options = optionList(&([_]Option{
    .{ "--quiet", "Print only IDs for lists, records and work" },
    .{ "--agent NAME", "Choose a local worker identity" },
    .{ "--request-id KEY", "Retry a coordinated write with the same key" },
} ++ common_options));
const menu_options = "\nGlobal options:\n" ++ global_options ++ "  --version         Print the installed version\n";

fn compact(comptime usage: Str, comptime options: []const Option) Str {
    var line: Str = "  " ++ usage;
    var text: Str = "";
    for (options) |option| {
        const syntax = "[" ++ option[0] ++ "]";
        if (line.len + 1 + syntax.len > width_limit) {
            text = text ++ line ++ "\n";
            line = "     ";
        }
        line = line ++ " " ++ syntax;
    }
    return text ++ line ++ "\n";
}

fn page(comptime summary: Str, comptime usage: Str, comptime options: []const Option, comptime details: Str) Page {
    return sharedPage(&.{}, summary, usage, options, details);
}

const Shared = enum {
    creation,
    verification,

    fn flags(set: Shared) []const Option {
        return switch (set) {
            .creation => &creation,
            .verification => &verification,
        };
    }
};

fn sharedPage(comptime sets: []const Shared, comptime summary: Str, comptime usage: Str, comptime options: []const Option, comptime details: Str) Page {
    return comptime blk: {
        @setEvalBranchQuota(50000);
        var full = options;
        var short = options;
        for (sets) |set| {
            full = full ++ set.flags();
            short = short ++ [_]Option{.{ @tagName(set) ++ " options", "" }};
        }
        const flags = if (full.len == 0) "" else optionList(full) ++ "\n";
        const globals = if (mem.eql(u8, usage, "skill")) optionList(&common_options) else global_options;
        break :blk .{
            .compact = compact(usage, short),
            .full = summary ++ "\n\nUsage:\n  lorebin " ++ usage ++ " [flags]\n\n" ++
                flags ++ (if (details.len == 0) "" else details ++ "\n\n") ++ "Global options:\n" ++ globals,
        };
    };
}

pub const overview =
    \\Lorebin keeps project knowledge and coordinates ongoing work.
    \\
    \\Usage:
    \\  lorebin <command> [arguments] [options]
    \\
    \\Everyday commands:
    \\  add         Create a task or save knowledge
    \\  list        Show open tasks and incoming suggestions
    \\  show        Read an item
    \\  edit        Update an item
    \\  link        Connect two memories in the order you give them
    \\  unlink      Remove a connection
    \\  remove      Remove an unreferenced record
    \\  search      Find items
    \\  recall      Retrieve relevant knowledge
    \\
    \\Review:
    \\  accept      Approve an item
    \\  dismiss     Decline or withdraw a suggestion
    \\  review      Review an item or check Git changes
    \\  draft       Manage private drafts
    \\  timeline    View past actions or plan a check
    \\
    \\Work:
    \\  claim       Take a task or manage a claim
    \\  report      Record progress or evidence
    \\  finish      Complete an attempt
    \\  reopen      Reopen a completed task
    \\
    \\Examples:
    \\  lorebin list
    \\  lorebin link batch-limit memory-use
    \\  lorebin list --records
    \\  lorebin list --ready
    \\  lorebin list --needs-me
    \\
    \\Run 'lorebin --help --all' for all commands and options.
    \\Run 'lorebin <command> --help' for examples.
    \\Run 'lorebin --version' to see the installed version.
    \\
;

const choices = commands.choices;

pub const all = blk: {
    @setEvalBranchQuota(500000);
    var text: Str = "Usage: lorebin <command> [arguments] [options]\n\n";
    for (commands.public_commands) |cmd| {
        text = text ++ command(cmd).compact;
        if (cmd == .search) text = text ++ similar.compact;
        if (cmd == .show) text = text ++ evidence.compact;
        if (cmd == .doctor) text = text ++ stale.compact;
    }
    text = text ++ "\nShared options:\n";
    for (std.enums.values(Shared)) |set| text = text ++ compact(@tagName(set) ++ ":", set.flags());
    break :blk text ++ "\nValues:\n  TYPE    " ++ choices(Record.Kind, " | ") ++ "\n" ++
        "  STATE   " ++ choices(Record.model.SuggestionState.Status, " | ") ++ "\n" ++
        "  AGENT   " ++ choices(skill.Agent, " | ") ++ "\n" ++ menu_options;
};

test "the menu highlights everyday commands and the reference covers every command" {
    @setEvalBranchQuota(500000);
    try std.testing.expectEqual(27, commands.public_commands.len);
    inline for (commands.public_commands) |cmd| {
        const name = comptime cmd.path();
        const featured = switch (cmd) {
            .add, .list, .show, .edit, .link, .unlink, .search, .recall, .suggestion, .review, .draft, .timeline, .task, .remove => true,
            else => false,
        };
        try std.testing.expectEqual(@as(usize, @intFromBool(featured)), mem.count(u8, overview, "\n  " ++ name ++ "  "));
        try std.testing.expectEqualDeep(cmd, commands.parse(name).?);
        const description = command(cmd);
        try std.testing.expectEqual(1, mem.count(u8, all, description.compact));
        try std.testing.expect(mem.find(u8, description.full, "  lorebin " ++ name ++ " ") != null);
    }
    var lines = mem.splitScalar(u8, all, '\n');
    while (lines.next()) |line| try std.testing.expect(line.len <= width_limit);
}

const versions = [_]Option{
    .{ "--tool NAME=VERSION ...", "Compare tool versions" },
    .{ "--dependency NAME=VERSION ...", "Compare dependency versions" },
};
const verification = [_]Option{
    .{ "--verified YYYY-MM-DD|now", "Record a date or the UTC time and platform" },
    .{ "--tool NAME=VERSION", "Record a tool version with --verified now" },
    .{ "--dependency NAME=VERSION", "Record a dependency with --verified now" },
    .{ "--input PATH", "Record an input file with --verified now" },
};
const verification_details =
    \\With --verified now, Lorebin also records the commit and whether you
    \\have local edits if Git is available. You can repeat --tool, --dependency
    \\and --input. Run the check yourself before saving the result.
;
const body_input = "--message TEXT | --stdin | --edit";
const body = [_]Option{.{ body_input, "Supply the Markdown body" }};
const applicability = [_]Option{
    .{ "--subject PATH", "Group records by a name such as sender.batch" },
    .{ "--context KEY=VALUE ...", "Restrict applicability" },
    .{ "--scope TEXT", "Describe when this applies" },
    .{ "--recheck TEXT", "Say when to retest or reconsider a rule" },
};
const knowledge = [_]Option{
    .{ "--data JSON", "Store a JSON object on any memory" },
    .{ "--command TEXT", "Record a command without running it" },
    .{ "--metric KEY=NUM ...", "Record measurements on a note" },
    .{ "--evidence TEXT", "Give supporting evidence" },
    .{ "--rationale TEXT", "Explain a rule" },
};
const local = [_]Option{
    .{ "--tag TAG", "Add a label (repeatable)" },
    .{ "--file PATH", "Associate a project-relative file (repeatable)" },
    .{ "--check", "Exit 4 without saving on a likely duplicate" },
};
const links = [_]Option{
    .{ "--link TARGET", "Infer a link from the two memory types (repeatable)" },
    .{ "--based-on ID[@HASH]", "Cite a reason for this record" },
    .{ "--derived-from ID[@HASH]", "Cite the original record" },
    .{ "--constrained-by ID", "Cite a fact that limits the choice" },
    .{ "--contradicts ID", "Dispute another memory across types" },
};
const rules = [_]Option{
    .{ "--overrides ID", "Override a broader rule on this subject" },
    .{ "--supersedes ID", "Replace a record of the same kind (repeatable)" },
};
const note = [_]Option{
    .{ "--unit NAME", "Measurement unit, such as utc_ms or utc_s" },
    .{ "--producer NAME --run ID [--event ID]", "Identify a note" },
};
const task = [_]Option{
    .{ "--review human|independent|both", "Require review before closing work" },
    .{ "--require-check", "Require a passing check on this attempt" },
    .{ "--requires ID", "Name a prerequisite task (repeatable)" },
    .{ "--next TEXT", "Leave a concrete next step" },
};
const creation = body ++ local ++ applicability ++ [_]Option{
    .{ "--draft", "Save privately until submission" },
    .{ "--slug NAME", "Choose a unique lowercase name" },
    .{ "--inbox", "Submit a suggestion for approval in this project" },
    .{ "--to PROJECT", "Send a suggestion to a directly connected project" },
    .{ "--resubmit", "Resubmit a dismissed suggestion" },
    .{ "--source ID[@HASH]", "Cite evidence at an optional exact revision" },
} ++ links ++ [_]Option{.{ "--origin REF", "Cite a record in another project" }};

const labels = [_]Option{
    .{ "--slug NAME | --remove-slug", "Assign, rename or remove a slug" },
    .{ "--add-tag TAG", "Add a tag (repeatable)" },
    .{ "--remove-tag TAG", "Remove a tag (repeatable)" },
};
const link_flags = [_]Option{
    .{ "--dry-run", "Preview the link without changing either memory" },
    .{ "--revision HASH", "Require this revision of the source" },
};

const project = page("Show this checkout or choose a project action.", "project", &.{
    .{ "--init", "Initialize a project here or in the directory given by --root" },
    .{ "--status", "Show the project mode, actor, open tasks and claims" },
    .{ "--list", "Show registered checkouts, IDs and slugs" },
    .{ "--discover DIR", "Register checkouts below a directory" },
    .{ "--prefer DIR", "Select the checkout for external reads" },
    .{ "--forget DIR", "Unregister a checkout and preserve its files" },
    .{ "--connections", "List suggested and enabled projects" },
    .{ "--connect PROJECT", "Connect by slug, ID or path such as ./lib" },
    .{ "--disconnect PROJECT", "Disable a direct connection" },
    .{ "--scope [local|connected]", "Show or change the search scope" },
    .{ "--join URL|unix:PATH", "Join a shared project" },
    .{ "--leave", "Detach from the host and keep private drafts" },
    .{ "--upgrade", "Assign an ID to a project without one" },
    .{ "--fork", "Assign a new ID and save the old one in .lorebin/forked-from" },
},
    \\Use --connect to look up knowledge in another project. Use --join
    \\to share one queue across multiple checkouts of the same project.
    \\Set LOREBIN_TOKEN before joining from an empty or matching checkout.
    \\Use HTTPS or an SSH tunnel to reach a remote host. On one machine,
    \\use a Unix socket or a loopback address.
    \\
    \\With local scope, 'search' checks this checkout and 'search --similar'
    \\checks this project's worktrees. With connected scope, both include
    \\enabled direct connections.
    \\
    \\After --upgrade, commit .lorebin/id so checkouts share this identity.
    \\Projects with date-based record IDs need a separate migration first.
    \\
    \\Examples:
    \\  lorebin project --init
    \\  lorebin project --join http://127.0.0.1:7474
    \\  lorebin project --join unix:/tmp/lorebin.sock
    \\  lorebin project --connect date-lib
);

pub const similar = page("Find related records and inbox suggestions.", "search --similar (TITLE [--file PATH ...] [--type TYPE] | --id ID)", &.{
    .{ "--limit N", "Show at most N matches (default 10)" },
    .{ "--local | --worktrees | --connected | --project NAME ... | --global", "" },
},
    \\Use --id ID to match an item's title and files, excluding itself.
    \\With a title, you can filter by --type and repeat --file. Use -- before
    \\a literal title that starts with a dash.
    \\
    \\Use --local for this checkout, --worktrees for all its checkouts or
    \\--connected to include enabled direct connections. Repeat --project
    \\with slugs or IDs, or use --global for all registered projects.
    \\The default is --connected. With 'project --scope local'
    \\it is --worktrees. With --id PROJECT/ID it is the external checkout.
    \\Each other project contributes one checkout. Only this project's inbox
    \\is included, and only when this project is in scope.
    \\
    \\Matches include closed tasks and omit superseded records.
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

    pub fn help(view: ShowView) Page {
        return switch (view) {
            .brief => page("Show a short record or suggestion summary.", ShowView.brief.usage(), &.{}, "Include warnings and the next step when available."),
            .full => page("Read a complete record or suggestion.", ShowView.full.usage(), &.{}, "Include the record revision or visible suggestion evidence.\nWith --json, .result.checks lists recorded conditions when present."),
        };
    }
};

pub const evidence = page("Compare a record's saved verification conditions.", "show ID --evidence", &versions,
    \\Read the saved check without changing the record. Missing versions
    \\are unknown. Use 'doctor --stale' to find changed conditions across
    \\this checkout. After rerunning a check, use 'timeline ID --verify'.
    \\
    \\  lorebin show parser --evidence --tool zig=0.18.0
);

pub const stale = page("List local records with changed verification conditions.", "doctor --stale", &(versions ++ [_]Option{
    .{ "--since REV", "Require an input that differs from REV" },
    .{ "--limit N", "Return at most N records (default all)" },
}),
    \\Each record keeps its own baseline. The revision filter includes local
    \\edits and excludes version-only changes. Omit the record ID.
    \\Missing versions are unknown. Dates and file times are approximate.
    \\Run 'lorebin sync' after editing Markdown outside Lorebin.
    \\
    \\  lorebin doctor --stale --since HEAD
);

fn suggestionAction(action: commands.Suggestion) Page {
    return switch (action) {
        .list, .history, .review, .request, .reply, .process, .withdraw => unreachable,
        .accept => page("Approve a suggestion or a submitted result.", "accept (ID | --automatic [--dry-run])", &.{
            .{ "--type TYPE", "Require this suggestion type" },
            .{ "--revision HASH", "Require this task revision or merge preview" },
            .{ "--into RECORD --preview", "Preview a standalone merge into a task or fact" },
            .{ "--into RECORD --revision HASH", "Apply the preview and keep the record's status" },
        },
            \\Use --automatic without an ID to apply the project's automatic
            \\acceptance rules to task suggestions and notes. Preview the
            \\batch with 'lorebin accept --automatic --dry-run'. Rules always
            \\require separate approval.
            \\
            \\For a task awaiting human review, check the change and its revision
            \\first. Approval closes the task or makes it available for independent
            \\review if the task requires both.
            \\
            \\For a suggestion, check 'search --similar --id ID' and 'policy' first.
            \\Use --type note to accept a measurement. A type mismatch exits 4.
            \\A rule requires --type rule and approval for that choice.
            \\
            \\Accepting a task suggestion returns its task ID. Use that ID to
            \\approve a later submission. The suggestion ID still works for claim,
            \\reopen and show --handoff. Its history links to the task.
            \\
            \\Omit --into to create an item of the suggested type. Its local links
            \\must resolve in this checkout. With --into, use the preview revision
            \\(.result.revision in JSON) in the same checkout, branch and commit.
            \\On exit 5, check 'show ID'. Preview again only if the item is pending.
            \\Retry interrupted acceptance in the original checkout.
        ),
        .dismiss => page("Decline or withdraw a pending suggestion.", "dismiss ID", &.{
            .{ "--withdraw", "Retract a suggestion you sent" },
            .{ "--message TEXT", "Explain your response to the other party" },
        }, "Omit --withdraw to decline a suggestion in your inbox."),
    };
}

fn taskAction(action: commands.Task) Page {
    return switch (action) {
        .list, .renew, .release => unreachable,
        .claim => page("Take a task or manage an active claim.", "claim [TASK | CLAIM]", &.{
            .{ "--review", "Poll for an independent review" },
            .{ "--tag TAG", "Require a matching tag" },
            .{ "--renew", "Extend the lease for CLAIM" },
            .{ "--lease SECONDS", "Set the initial or renewed duration (default 900)" },
            .{ "--release", "Return CLAIM to the queue" },
            .{ "--reason TEXT", "Explain why you released the claim" },
        },
            \\Omit TASK to take the next implementation task. With --review,
            \\poll for review work submitted by another worker. An empty poll
            \\succeeds. Use a fresh request ID for the next poll.
            \\
            \\Use the returned claim ID with --renew or --release and for report
            \\and finish. Report a failed review with 'report CLAIM --check failed'
            \\before releasing the claim to send the same task back for changes.
            \\
            \\  lorebin claim --tag import --json
            \\  lorebin claim --review --json
            \\  lorebin claim a-0123456789ab --renew --lease 600
            \\  lorebin claim a-0123456789ab --release --reason "Waiting for logs"
        ),
        .report => page("Save a note for this attempt.", "report CLAIM", &(body ++ [_]Option{
            .{ "--title TITLE", "Name the note" },
            .{ "--data JSON", "Store a JSON object on the note" },
            .{ "--metric NAME=NUMBER", "Record a measurement (repeatable)" },
            .{ "--unit NAME", "Set the unit for all supplied metrics" },
            .{ "--check passed|failed", "Report a check you ran for this attempt" },
        }), "Example:\n  lorebin report a-0123456789ab --metric rows=128 --check passed"),
        .finish => sharedPage(&.{.verification}, "Complete an attempt and apply the task's review policy.", "finish CLAIM", &(body ++ [_]Option{
            .{ "--commit HASH", "Identify the implementation commit" },
            .{ "--revision HASH", "Require this task revision" },
        }),
            \\Required checks must pass on this attempt before finishing.
            \\Without review, the task closes. Otherwise it stays open until
            \\it receives the required approvals. An independent reviewer must
            \\report a passing check on their own claim before finishing.
            \\
            \\  lorebin finish a-0123456789ab --message "The import tests passed."
        ),
        .reopen => page("Reopen a completed task.", "reopen TASK [--revision HASH]", &.{}, ""),
    };
}

pub fn command(cmd: Command) Page {
    return switch (cmd) {
        .task => |a| taskAction(a),
        .suggestion => |a| suggestionAction(a),
        .project => project,
        .draft => page("Submit or discard a private draft.", "draft", &.{
            .{ "--submit ID", "Publish a draft against its original revision" },
            .{ "--inbox", "Submit a new draft as a suggestion" },
            .{ "--discard ID", "Delete a private draft" },
        }, "Use 'list --drafts' to see drafts and 'edit ID' to update a title or body."),
        .policy => page("Show automation rules and access grants or change one setting.", "policy", &.{
            .{ "--acceptance manual|automatic|disabled", "Set how suggestions are accepted" },
            .{ "--from NAME", "Accept automatically only from this sender" },
            .{ "--type task|note", "Limit automatic acceptance to one type" },
            .{ "--require metric|command|subject", "Require evidence for automatic acceptance" },
            .{ "--checks optional|required", "Set the default for task checks" },
            .{ "--offline SECONDS", "Allow cached reads for this long" },
            .{ "--grant NAME --role ROLE", "Issue a credential for a shared project" },
            .{ "--revoke NAME", "Revoke a credential" },
        },
            \\Roles are reader, worker, editor and owner. Keep credentials private.
            \\A new grant replaces the previous token. With automatic acceptance,
            \\possible duplicates stay pending. Preview the batch with
            \\'lorebin accept --automatic --dry-run'.
            \\
            \\  lorebin policy --grant tester --role worker
            \\  lorebin policy --acceptance automatic --from tester --type note
        ),
        .list => page("Browse ongoing activity or saved results.", "list", &.{
            .{ "--inbox", "Show incoming suggestions" },
            .{ "--outbox", "Show sent suggestions" },
            .{ "--records", "Show knowledge and completed work" },
            .{ "--all", "Show everything or include archived items in a view" },
            .{ "--ready", "Show available tasks" },
            .{ "--mine", "Show tasks you currently hold" },
            .{ "--blocked", "Show tasks waiting for prerequisites" },
            .{ "--needs-me", "Show incoming suggestions, reviews and due or ready plans" },
            .{ "--context KEY=VALUE", "Check for changed conditions with --needs-me" },
            .{ "--tool NAME=VERSION", "Check for tool changes with --needs-me" },
            .{ "--dependency NAME=VERSION", "Check dependencies with --needs-me" },
            .{ "--drafts", "Show private drafts in this checkout" },
            .{ "--status STATE", "Filter suggestions by status" },
            .{ "--type TYPE", choices(Record.Kind, ", ") },
            .{ "--tag TAG", "Match a tag" },
            .{ "--file PATH", "Match a project-relative file" },
            .{ "--limit N", "Limit rows after filtering (default 15 in text output)" },
            .{ "--updated", "Sort by last update instead of creation" },
            .{ "--reverse", "Show the oldest items first" },
        },
            \\The overview shows open tasks and pending incoming suggestions.
            \\Use --all to include sent and archived suggestions, saved records
            \\and private drafts. Use --records for knowledge and closed tasks.
            \\Use --records --all to include superseded records.
            \\
            \\In a terminal, the header shows all four type counts before
            \\--limit, including zeros. The overview counts open tasks and
            \\incoming suggestions. With --records it counts saved knowledge
            \\and closed tasks.
            \\Filters, pipes, --quiet and --json omit the summary.
            \\
            \\Each row shows the ID, [type], title and optional slug. IDs start
            \\with s- for suggestions and d- for drafts. The terminal shows short
            \\IDs. Pipes and --quiet keep full IDs.
            \\Use 'show ID' for details. To see claim IDs, use --mine --json.
            \\For planned checks and their action IDs, use --needs-me --json.
            \\
            \\Text output shows the first 15 rows across all groups. Use --limit
            \\to change the number of rows. With --json or --quiet, you get all
            \\matches by default and --limit applies separately to each group.
            \\
            \\Use --type task to inspect the queue. With --json, match each
            \\top-level .attempts entry to a task by its ID in .result.
            \\Use 'show ID --handoff' to read the next step on an open task.
            \\
            \\Local suggestions appear in the inbox. In shared projects, your
            \\own suggestions appear in the outbox. Add --all to either view
            \\to include archived suggestions. Use --status to select pending,
            \\accepting, accepted, dismissed or withdrawn suggestions.
            \\
            \\  lorebin list --ready --tag import
            \\  lorebin list --records --type rule
            \\  lorebin list --inbox
            \\  lorebin list --outbox --all
        ),
        .timeline => page("Read a memory's timeline or manage a planned action.", "timeline ID [ACTION]", &.{
            .{ "--verify", "Record a check you just ran for this revision" },
            .{ "--input PATH", "Record an input file with --verify (repeatable)" },
            .{ "--plan NAME", "Plan an action, such as verify" },
            .{ "--changed KEY[=VALUE]", "Watch a context key or give its baseline" },
            .{ "--closed TASK", "Wait for a prerequisite task to close" },
            .{ "--due DATE", "Set YYYY-MM-DD or a UTC timestamp" },
            .{ "--start ACTION", "Start a ready plan as the current actor" },
            .{ "--context KEY=VALUE", "Supply current conditions for a start" },
            .{ "--tool NAME=VERSION", "Supply a tool version" },
            .{ "--dependency NAME=VERSION", "Supply a dependency version" },
            .{ "--complete ACTION", "Finish an action you started" },
            .{ "--outcome succeeded|failed", "Record the outcome (default succeeded)" },
            .{ "--note ID", "Cite a note at its current revision" },
            .{ "--cancel ACTION", "Cancel an unfinished plan" },
            .{ "--data JSON", "Add a JSON object when planning or completing" },
            .{ "--revision HASH", "Require this record revision" },
        },
            \\Use --verify after running a check yourself. Supply the inputs,
            \\tools and dependency versions again. Lorebin records the current
            \\platform and Git state. Use --revision to reject a concurrent edit.
            \\This leaves planned actions open. Use --complete to finish a plan.
            \\
            \\A changed value must differ from the saved baseline. A missing
            \\value leaves the action waiting. A due date never bypasses a trigger.
            \\Plans stay on their original content revision. Cancel an obsolete
            \\plan and create a new one after editing the memory.
            \\
            \\  lorebin timeline parser --verify --tool zig=0.17.1 --input build.zig
            \\  lorebin timeline parser --plan verify --changed tool.zig
            \\  lorebin list --needs-me --tool zig=0.18.0
            \\  lorebin timeline parser --start ACTION --tool zig=0.18.0
            \\  lorebin timeline parser --complete ACTION --note NOTE
        ),
        .serve => page("Share a project with other machines.", "serve [--listen IP:PORT|unix[:PATH]] [--restore]", &.{}, "Listens on loopback by default. Use --listen unix:PATH to listen on a Unix\nsocket that only your user can open. Plain unix selects\n.lorebin/state/serve.sock. Grant credentials with policy --grant before\nconnecting. Use --restore only when bringing a restored backup online to\ninvalidate prior leases.\n\nExamples:\n  lorebin serve --listen 127.0.0.1:7474\n  lorebin serve --listen unix"),
        .completion => page("Generate shell completion.", "completion bash|zsh|fish", &.{}, ""),
        .help, .version => unreachable,
        .resolve => page("Resolve one subject using explicit conditions and overrides.", "resolve SUBJECT [--context KEY=VALUE ...]", &versions,
            \\An applicable rule returns its entire data object. Conditions
            \\use exact text. Supply --context KEY=VALUE for each condition.
            \\Missing context can make the answer unknown.
            \\Check Missing context (.result.missing in JSON) for condition names.
            \\Resolve each context separately. Conflicts and unknowns supply no value.
            \\Matching rules must agree on the whole object. Key order is ignored.
            \\Use --tool NAME=VERSION or --dependency NAME=VERSION to compare checks.
            \\  lorebin resolve sender.batch_size --context driver=2 --context lane=priority
        ),
        .recall => page("Recall evidence and rules. Lookups are local by default.", "recall [QUERY]", &([_]Option{
            .{ "--producer NAME --run ID --metric NAME", "Look up a specific run with --subject" },
            .{ "--event ID | --from ID --to ID", "Read a measurement or elapsed seconds" },
            .{ "--connected", "Include leads from enabled direct connections (text only)" },
            .{ "--file PATH | --line PATH:LINE | --subject PATH", "" },
            .{ "--context KEY=VALUE ...", "Supply subject conditions" },
            .{ "--brief", "Keep one main passage and shorten numeric notes" },
            .{ "--limit N", "Limit records (10 for subjects, otherwise 3)" },
            .{ "--max-bytes N", "Share N bytes across passages (default 2400)" },
        } ++ versions),
            \\A matching dotted subject takes precedence over plain text. Use
            \\--subject to select a parent and its descendants without text fallback.
            \\Rules on the exact subject are resolved before the result limit.
            \\Use the heading (.result.resolution in JSON) to check the choice.
            \\With --connected, even a dotted query is text. The best local match
            \\gets first use of the shared budget. Check outside leads locally.
            \\Use 'show PROJECT/ID --full' to inspect a lead. In JSON, check
            \\.result.coverage for skipped projects and limits.
            \\Supply a query, a file or both. Text matches can include superseded
            \\passages for historical context. Follow the replacement before acting.
            \\Without --file, quote a multiline question as one argument.
            \\Names, file paths and distinctive phrases help rank the evidence.
            \\Longer questions need several matching words across records.
            \\Use 'search --local QUERY' to see weaker matches.
            \\Text recall favors passages matching more query terms. A second
            \\passage can add missing terms or show an earlier attempt alongside
            \\a resolution. Use --brief to skip it and keep scope and check warnings.
            \\A Spelling notice identifies a corrected word. In JSON, check
            \\.result.correction. File and subject lookups keep their exact inputs.
            \\A shared path uses each record ID and the line beside its passage.
            \\Line lookups use Git history and identifiers. Use --file for broader
            \\matches. Line numbers start at 1. Git is optional.
            \\Use 'show ID --evidence' for all conditions. Run 'sync' after external edits.
            \\
            \\Examples:
            \\  lorebin recall sender.batch_size --context driver=2
            \\  lorebin recall --connected "relay m6 parallel requests"
            \\  lorebin recall --brief "Why did sendPacket fail in src/net.zig:24?"
            \\  lorebin recall --brief --file src/index.zig --dependency sqlite=3
            \\  lorebin recall --line src/net.zig:24
        ),
        .add => sharedPage(&.{ .creation, .verification }, "Create a task or save knowledge. The default type is task.", "add TITLE", &([_]Option{
            .{ "--type TYPE", choices(Record.Kind, ", ") },
        } ++ task ++ note ++ knowledge ++ rules),
            \\By default, add opens a task. A metric, command or producer
            \\implies a note unless you specify --type.
            \\
            \\Use --inbox for approval before work can start or knowledge takes
            \\effect. Use --review for approval before a task can finish. With
            \\both reviews, human approval comes first. Checks are independent.
            \\
            \\Use --edit to write the body in VISUAL or EDITOR. Links repeat
            \\except --origin. A suggestion can cite one --source. To send a
            \\suggestion to another project, use --to PROJECT with one local
            \\source and a message. Choose either --inbox or --to.
            \\Include enough detail to review it after the sender disappears.
            \\Lorebin saves the sender name and reference without copying the
            \\source record or its attachments.
            \\Use --slug, --origin and verification options on direct entries.
            \\To name a pending local suggestion, use 'edit ID --slug NAME'.
            \\
            \\For rules, --data sets the choice and --rationale explains it.
            \\Use --context for conditions, --supersedes to revise a choice and
            \\--overrides for a narrower exception.
            \\Use --link TARGET to infer the verb from the two types. Only a
            \\task requiring another task blocks work. For a different meaning,
            \\use 'link SOURCE VERB TARGET'. See 'lorebin link --help'.
            \\
            \\Examples:
            \\  lorebin add "Fix the retry logic" --slug retry-fix --review both
            \\  lorebin add "Update documentation" --requires retry-fix
            \\  lorebin add "Investigate timeouts" --inbox
            \\  lorebin add "Retries cause delays" --type fact --evidence "Replay took 8s."
            \\  lorebin add "Limit retries" --type rule --subject upload --data '{"retries":3}'
            \\
        ++ "\n" ++ verification_details),
        .review => page("Review a suggestion, request changes, reply or check Git changes.", "review (ID | --diff | --staged | --commit COMMIT)", &.{
            .{ "--message TEXT | --stdin", "Supply the review, request or reply" },
            .{ "--request", "Ask for changes to a suggestion or a submitted task" },
            .{ "--reply", "Follow up on a pending suggestion you sent" },
            .{ "--revision HASH", "Require this task revision with --request" },
            .{ "--section NAME", "Name a suggestion section (default Evidence)" },
            .{ "--reviewer NAME", "Identify the reviewer in a standalone project" },
            .{ "--limit N", "Return at most N records (default 3)" },
            .{ "--max-bytes N", "Share N bytes across passages (default 2400)" },
            .{ "--tool NAME=VERSION", "Compare a tool version for local changes" },
            .{ "--dependency NAME=VERSION", "Compare a dependency for local changes" },
        },
            \\A message with an ID saves a private review of a pending suggestion.
            \\With --request the sender sees your request and the suggestion stays
            \\pending. On a submitted task, --request returns it for changes.
            \\Use --reply to respond to the recipient of your suggestion.
            \\
            \\Use --staged for the Git index or --diff for unstaged changes.
            \\Use --commit with HEAD or a unique local commit ID.
            \\A commit review shows its message, follows the task ID at the start
            \\of the subject and compares the commit with its first parent.
            \\Local reviews also check records tied to changed files. Untracked
            \\files and .lorebin are excluded. Check cited passages and skipped lines.
            \\Check change marks an exact name near an edit in a file associated
            \\with the record. Check the original assumption against the new code.
            \\
            \\  lorebin review s-0123456789ab --message "The reproduction matches."
            \\  lorebin review config --request --message "Check Windows too."
            \\  lorebin review s-0123456789ab --reply --message "Verified on Windows."
            \\  lorebin review --diff
            \\  lorebin review --staged
            \\  lorebin review --commit HEAD
        ),
        .show => page("Read an item, its history or its connections.", "show ID", &([_]Option{
            .{ "--brief | --full | --handoff", "Select a level of detail or a task handoff" },
            .{ "--revision HASH", "Read an exact record revision" },
            .{ "--format markdown", "Print the stored Markdown" },
            .{ "--history", "List revisions, work attempts or suggestion events" },
            .{ "--references", "Find mentions in records and source files" },
            .{ "--evidence", "Compare the conditions of the last recorded check" },
            .{ "--explain", "Trace evidence and dependencies" },
            .{ "--impact", "Trace memories that a change could affect" },
            .{ "--relation VERB", "List direct neighbors or filter a trace by verb" },
            .{ "--depth N", "Follow at most N levels in a trace (default 5)" },
            .{ "--limit N", "Show at most N related items (default 30)" },
            .{ "--context KEY=VALUE ...", "Set conditions for a trace" },
        } ++ versions),
            \\Read the title and summary first, followed by details for the item.
            \\Tasks show the next step and any blockers. Notes show metrics
            \\and the recorded command. Use --brief for a short summary, --full for
            \\the complete item or --json for scripts. For an open task, use
            \\--handoff for attempts, progress, blockers and next steps.
            \\
            \\Use an ID, unique prefix or slug. Local records and suggestions take
            \\priority over projects. Use PROJECT/ID or PROJECT/SLUG for a registered
            \\project's records. A project ID alone shows the checkout.
            \\For a superseded record, .result.superseded_by lists replacements in
            \\JSON. An empty list means no replacements and null means the check failed.
            \\Use 'search --similar --id ID' for related work.
            \\
            \\History lists record revisions newest first and suggestion events
            \\oldest first.
            \\Private reviews stay with the receiving project. For work, history
            \\includes the stage of each revision, claims and check reports.
            \\After removal use the full ID for history and saved revisions.
            \\
            \\With --references, use PROJECT/ID to find qualified mentions in
            \\this checkout. With --explain, follow supporting records and earlier
            \\rules. Use --tool and --dependency to compare versions.
            \\Use --impact to see what may need review. Via shows the original
            \\direction of each link. A trace skips pins to older revisions.
            \\Use --relation alone for direct links in either direction.
            \\
            \\  lorebin show config --history
            \\  lorebin show config --references
            \\  lorebin show retry-policy --explain
            \\  lorebin show memory-use --relation assumes
            \\  lorebin show memory-use --impact --depth 2
        ),
        .edit => sharedPage(&.{.verification}, "Edit a record, suggestion or draft.", "edit ID", &(labels ++ [_]Option{
            .{ "--draft", "Save changes privately" },
            .{ "--title TITLE", "Change the title" },
            .{ "--revision HASH", "Reject stale edits" },
            .{ "--append SECTION | --replace SECTION", "Choose a section to write" },
            .{ "--message TEXT | --stdin", "Supply text for a section or suggestion" },
            .{ "--clear SECTION", "Remove the section and its subsections" },
            .{ "--subject PATH | --remove-subject", "" },
            .{ "--context KEY=VALUE | --remove-context KEY", "" },
            .{ "--data JSON | --remove-data", "" },
            .{ "--command TEXT | --remove-command", "" },
            .{ "--add-file PATH", "" },
            .{ "--remove-file PATH", "" },
        }), verification_details ++ "\n\n" ++
            \\Use a full ID, unique prefix or slug. With no changes specified,
            \\Lorebin opens VISUAL or EDITOR for records and pending local suggestions.
            \\Keep the original CREATED value when editing a record.
            \\Use 'link SOURCE TARGET' or 'unlink SOURCE TARGET' for connections.
            \\
            \\Update context by key. Replace data as a whole. Close any code fence
            \\or HTML comment before adding a new section. A changed record gets a
            \\new UPDATED timestamp and keeps its original CREATED.
            \\
            \\For a draft or pending local suggestion, --title changes the title and
            \\--message replaces the body. In the suggestion editor, keep '# ' before
            \\the title on the first line. Edits preserve the suggestion ID and history.
            \\In standalone projects, you can also update local suggestion labels.
            \\
            \\Examples:
            \\  lorebin edit ID
            \\  lorebin edit ID --slug fix-cache
            \\  lorebin edit fix-cache --append Findings --message "The cache was stale."
            \\  lorebin edit fix-cache --verified now --tool zig=0.17.1 --input build.zig
        ),
        .remove => page("Remove an unreferenced record from the current view.", "remove ID", &.{
            .{ "--dry-run", "Show what would be removed and any blockers" },
            .{ "--revision HASH", "Require the revision from the preview or show --json" },
        },
            \\Use a full ID, a unique prefix or a slug. Use --root DIR to select a checkout.
            \\
            \\Removal stops if the directory contains attachments or if another local
            \\record or source file mentions the full record ID.
            \\Use 'show ID --references' to find those mentions. A blocked dry run
            \\or removal exits with code 2 and lists the blockers.
            \\Check other projects and checkouts separately. Removal preserves
            \\suggestion history. Saved revisions can remain in the project history.
            \\
            \\Example:
            \\  lorebin remove old-check --dry-run --json
        ),
        .link => page("Connect two memories. Only the source changes.", "link SOURCE [VERB] TARGET", &link_flags,
            \\Use IDs, unique prefixes or slugs. Read the source first. A rule
            \\linked to a fact assumes it. A fact linked to a rule informs it.
            \\Use --dry-run to check the verb before saving.
            \\
            \\From / To       rule         task        fact          note
            \\rule            overrides    mandates    assumes       governs
            \\task            implements   requires    tests         produces
            \\fact            informs      guides      contradicts   explains
            \\note            assesses     prompts     supports      corroborates
            \\
            \\When a task requires another task, the target must close first.
            \\An override needs a narrower rule on the same subject.
            \\Name the verb to cite a source, replace a memory or dispute a
            \\claim across types. Other verbs include source, based-on,
            \\derived-from, constrained-by and supersedes. A citation can
            \\pin a revision with TARGET@HASH. Use source for PROJECT/ID.
            \\
            \\  lorebin link batch-limit memory-use
            \\  lorebin link batch-limit memory-use --dry-run
            \\  lorebin link memory-use based-on run-42
            \\  lorebin show memory-use --impact
        ),
        .unlink => page("Remove one link and keep both memories.", "unlink SOURCE [VERB] TARGET", &link_flags,
            \\Use the same order as 'link'. If more than one link points
            \\to the target, specify the verb. Add @HASH to select one of
            \\several citations. Use 'show SOURCE --full' to see saved links.
            \\
            \\  lorebin unlink batch-limit memory-use
            \\  lorebin unlink memory-use based-on run-42 --dry-run
        ),
        .sync => page("Refresh a shared snapshot or rebuild the local search index.", "sync [ID ...]", &.{},
            \\On a joined checkout, run 'sync' without IDs to fetch the latest snapshot.
            \\In standalone mode, supply full IDs to check just those records.
            \\Without IDs, check all records. Use this after a merge, branch switch
            \\or other external changes when you do not know every affected ID.
            \\
            \\Lorebin saves update the existing index automatically. Initial builds
            \\and recovery check the entire checkout, even when you supply IDs.
            \\Standalone sync reports additions, updates and removals.
            \\
            \\Examples:
            \\  lorebin sync k7mx4p9q2v8d r3nw8v2bk5ft
            \\  lorebin --root DIR sync --json
        ),
        .query => page("Run one read-only SQL statement on this checkout's index.", "query (SQL | --stdin)", &.{},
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
        .search => page("Find passages or related records and suggestions.", "search [QUERY]", &.{
            .{ "--local | --connected [--depth N] | --project NAME ... | --global", "" },
            .{ "--brief", "Show only IDs and titles" },
            .{ "--full", "Show all passages, record paths and reasons for each match" },
            .{ "--max-bytes N", "Limit the total size of passages and headings" },
            .{ "--type TYPE", "Filter by task, note, fact or rule" },
            .{ "--status STATE", "Filter by open or closed task items" },
            .{ "--tag TAG", "Match a tag" },
            .{ "--limit N", "Return at most N matching records" },
            .{ "--file PATH", "Match a project-relative path in a record's FILES" },
        },
            \\Supply a query, a file or both. Use 'search --similar' to find related
            \\titles and suggestions by title or ID. See 'lorebin search --similar --help'.
            \\Search shows up to five records with one excerpt of up to three lines
            \\each. Use --limit to change the count, including with --brief.
            \\Use 'lorebin show PROJECT/ID' to read a match from another project.
            \\The default view and --json share 8000 bytes across passages. JSON
            \\has no default record limit. Use --full for unlimited passages or
            \\set --max-bytes explicitly. Omit --max-bytes with --brief.
            \\A Spelling notice identifies a corrected word. With --brief it goes
            \\to stderr. JSON includes .result.correction. Across projects, only
            \\single-word queries can use a spelling correction.
            \\A match on a superseded record leads to its current replacements.
            \\Use 'list --records --all' and 'show ID' to inspect earlier records.
            \\Use --local for this checkout, --connected for enabled connections
            \\up to --depth hops (default 1) or --global for all registered projects.
            \\Repeat --project to select projects by slug or ID. Without a scope,
            \\Lorebin uses 'project --scope' (default connected).
            \\See 'lorebin project --list' for project slugs and IDs.
            \\Search uses each checkout's index. Run 'lorebin sync' in each checkout
            \\where records changed outside Lorebin.
            \\
            \\Examples:
            \\  lorebin search -- --json
            \\  lorebin search --brief "broken links"
            \\  lorebin search "broken links" --full --limit 3
            \\  lorebin search --similar --id retry-fix
            \\  lorebin search --similar --help
            \\  lorebin search --file README.md
            \\  lorebin search "broken links" --file README.md --max-bytes 2000
            \\  lorebin search "broken links" --connected --depth 2
            \\  lorebin search "broken links" --global
        ),
        .doctor => page("Check links, rule conflicts and task handoffs.", "doctor", &.{
            .{ "--advice", "Include optional checks for evidence and review" },
            .{ "--stale", "List records with changed verification conditions" },
        },
            \\Report duplicate slugs, missing targets, invalid dependencies, cycles and closed task items
            \\with a nonempty Next step section. Flag SUPERSEDES on tasks, between
            \\different record types or on replacements marked as unapproved.
            \\Flag current rules that replace the same earlier rule, even
            \\through a chain of replacements. Also flag different values for
            \\the same subject and conditions. Review the choices before resolving them.
            \\
            \\For qualified SOURCE and ORIGIN links, distinguish unavailable projects
            \\from missing records in the selected checkout. Exit with code 2 on problems.
            \\With --advice, JSON separates issues from advice. Advice alone
            \\leaves the exit status at zero and never changes a memory.
            \\Use 'doctor --stale' separately to compare saved checks.
            \\Run 'lorebin doctor --stale --help' for filters and examples.
            \\
            \\  lorebin doctor --advice --json
        ),
        .skill => page("Read the bundled agent guide or manage its installation.", "skill", &.{
            .{ "--setup", "Install or upgrade the guide for detected or selected agents" },
            .{ "--status", "Check installed files and hooks" },
            .{ "--remove", "Remove unchanged guides and hooks installed by Lorebin" },
            .{ "--hook", "Print the session notice inside a Lorebin project" },
            .{ "--agent AGENT", "Select an agent (repeatable for installation)" },
            .{ "--project", "Use the project directory (required with --root)" },
            .{ "--no-hook", "Skip the session hook" },
            .{ "--dry-run", "Preview setup or removal without writing files" },
            .{ "--force", "Replace a modified or unrecognized file during setup" },
        }, "Agents: " ++ choices(skill.Agent, ", ") ++ "\n\n" ++
            \\With no flags, print the bundled guide without the YAML header.
            \\Run --setup after upgrading Lorebin to refresh unchanged copies.
            \\Setup registers 'lorebin skill --hook' for Claude Code, Codex and
            \\Antigravity. Codex requires approval in /hooks. Pi and OpenCode
            \\have no session hook. With --agent antigravity, the hook reads
            \\cwd from JSON on standard input and returns a JSON object.
            \\
            \\  lorebin skill --setup --dry-run
            \\  lorebin skill --status --agent codex
        ),
    };
}

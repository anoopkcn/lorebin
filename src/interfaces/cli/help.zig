const lorebin = @import("lorebin");
const std = @import("std");
const mem = std.mem;
const Output = @import("Output.zig");
const arguments = @import("arguments.zig");
const commands = arguments.commands;
const access = arguments.access;
const skill = @import("skill.zig");
const Record = lorebin.Record;
const Str = []const u8;
const Command = commands.Command;

const width_limit = 88;
const spaces: [width_limit]u8 = @splat(' ');
const Option = struct { Str, Str };
pub const Flag = struct { name: Str, value: ?Str, note: Str };

fn describeFlags(comptime options: []const Option) []const Flag {
    @setEvalBranchQuota(200000);
    var result: []const Flag = &.{};
    for (options) |option| {
        var words = mem.tokenizeAny(u8, option[0], " []");
        while (words.next()) |word| {
            const name = mem.trimEnd(u8, word, ")");
            if (!mem.startsWith(u8, name, "--")) continue;
            const value = if (words.peek()) |next| switch (next[0]) {
                '-', '|', '(' => null,
                else => mem.trimEnd(u8, next, ")"),
            } else null;
            result = result ++ [_]Flag{.{ .name = name, .value = value, .note = option[1] }};
        }
    }
    return result;
}

pub const Page = struct {
    flags: []const Flag,
    purpose: Str,
    full: Str,
    compact: Str,
    usage: Str,
    options: []const Option,
    globals: []const Option,
};

fn optionLabel(comptime syntax: Str) Str {
    for (commands.short_flags) |flag| {
        if (mem.eql(u8, syntax, flag[1]) or mem.startsWith(u8, syntax, flag[1] ++ " ")) return flag[0] ++ ", " ++ syntax;
    }
    return syntax;
}

fn optionList(comptime options: []const Option) Str {
    var width: usize = 0;
    for (options) |opt| {
        if (opt[1].len != 0) width = @max(width, optionLabel(opt[0]).len);
    }
    var rows: Str = "";
    for (options) |opt| {
        const label = optionLabel(opt[0]);
        rows = rows ++ "  " ++ label;
        if (opt[1].len != 0) rows = rows ++ spaces[0 .. width + 2 - label.len] ++ opt[1];
        rows = rows ++ "\n";
    }
    return rows;
}

const common_options = [_]Option{
    .{ "--read-only", "Reject writes and use temporary storage for missing indexes" },
    .{ "--root DIR", "Use this directory as the project root" },
    .{ "--json", "Print the result as JSON" },
    .{ "--help", "Show help for this command" },
    .{ "--", "Treat the remaining arguments as literal values" },
};
const global_options = [_]Option{
    .{ "--quiet", "Print only IDs for lists, memories and task actions" },
    .{ "--agent NAME", "Choose the local actor for this command" },
    .{ "--request-id KEY", "Retry a coordinated write with the same key" },
} ++ common_options;
pub const root_options = global_options ++ [_]Option{
    .{ "--version", "Print the installed version" },
};
pub const root_flags = describeFlags(&root_options);
const menu_options = root_options ++ [_]Option{.{ "--help --all", "Show all commands and options" }};

fn compact(comptime usage: Str, comptime options: []const Option) Str {
    var line: Str = "  " ++ usage;
    var text: Str = "";
    for (options) |option| {
        if (mem.find(u8, usage, option[0]) != null) continue;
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
        const globals: []const Option = if (mem.eql(u8, usage, "skill")) &common_options else &global_options;
        break :blk .{
            .purpose = summary,
            .usage = usage,
            .options = full,
            .globals = globals,
            .flags = describeFlags(globals ++ [_]Option{.{ usage, "" }} ++ full),
            .compact = compact(usage, short),
            .full = summary ++ "\n\nUsage:\n  lorebin " ++ usage ++ " [flags]\n\n" ++
                flags ++ (if (details.len == 0) "" else details ++ "\n\n") ++ "Global options:\n" ++ optionList(globals),
        };
    };
}

pub const overview =
    \\Lorebin keeps project memories and tracks actions on their timelines.
    \\
    \\Usage:
    \\  lorebin [command] [arguments] [options]
    \\
    \\With no command, Lorebin runs 'tree'.
    \\
    \\Everyday commands:
    \\  add         Create a task, note, fact or rule
    \\  edit        Update a memory, suggestion or draft, or change links
    \\  remove      Remove an unreferenced record or discard a draft
    \\
    \\  list        Show open tasks and incoming suggestions
    \\  show        Read a memory or find file mentions with --references
    \\  tree        Show task prerequisites or follow links from a memory
    \\  context     Resume work, check dependencies or search this checkout
    \\  recall      Find memories, evidence and related suggestions
    \\  timeline    View a memory's timeline or manage planned actions
    \\
    \\Review:
    \\  accept      Approve a suggestion or a submitted task
    \\  dismiss     Decline or withdraw a suggestion
    \\  review      Review a suggestion, a submitted task or Git changes
    \\  doctor      Check project memory for conflicts, broken links and stale evidence
    \\
    \\Work:
    \\  claim       Take a task or manage a claim
    \\  finish      Finish work on a claim
    \\  reopen      Reopen a completed task
    \\
    \\Share:
    \\  serve       Share a project with other machines
    \\
    \\Examples:
    \\  lorebin context
    \\  lorebin edit batch-limit --link memory-use
    \\  lorebin list --records
    \\  lorebin list --ready
    \\  lorebin list --needs-me
    \\
    \\Run 'lorebin --help --all' for all commands and options.
    \\Run 'lorebin <command> --help' for examples.
    \\Run 'lorebin help [COMMAND] --json' for structured help.
    \\Run 'lorebin --version' to see the installed version.
    \\
;

const choices = commands.choices;

pub const values = [_]Option{
    .{ "TYPE", choices(Record.Kind, " | ") },
    .{ "TASK_STATUS", choices(commands.TaskStatus, " | ") },
    .{ "SUGGESTION_STATUS", choices(Record.model.SuggestionState.Status, " | ") },
    .{ "ROLE", choices(lorebin.Role, " | ") },
    .{ "AGENT", choices(skill.Agent, " | ") },
    .{ "JUDGMENT", choices(Record.Timeline.Standing.Judgment, " | ") },
};

const link_verbs = blk: {
    @setEvalBranchQuota(50000);
    const kinds = [_]Record.Kind{ .rule, .task, .fact, .note };
    var table: Str = "  From / To     ";
    for (kinds) |target| table = table ++ std.fmt.comptimePrint("{s:<14}", .{@tagName(target)});
    for (kinds) |source| {
        table = mem.trimEnd(u8, table, " ") ++ "\n  " ++ std.fmt.comptimePrint("{s:<14}", .{@tagName(source)});
        for (kinds) |target| {
            const verb = Record.Relation.suggest(source, target).verb();
            table = table ++ std.fmt.comptimePrint("{s:<14}", .{verb});
        }
    }
    break :blk mem.trimEnd(u8, table, " ");
};

pub const Extra = struct { flag: Str, page: Page };

pub fn extras(cmd: Command) []const Extra {
    return switch (cmd) {
        .recall => &.{.{ .flag = "--similar", .page = similar }},
        .edit => &.{.{ .flag = "--link", .page = relations }},
        .show => &.{.{ .flag = "--evidence", .page = evidence }},
        else => &.{},
    };
}

const short_options = blk: {
    var options: [commands.short_flags.len]Option = undefined;
    for (&options, commands.short_flags) |*option, flag| option.* = .{ flag[0], flag[1] };
    break :blk options;
};

pub const all = blk: {
    @setEvalBranchQuota(500000);
    var text: Str = "Usage: lorebin [command] [arguments] [options]\n\nWith no command, Lorebin runs 'tree'.\n\n";
    for (commands.public_commands) |cmd| {
        text = text ++ command(cmd).compact;
        for (extras(cmd)) |other| text = text ++ other.page.compact;
    }
    text = text ++ "\nShared options:\n";
    for (std.enums.values(Shared)) |set| text = text ++ compact(@tagName(set) ++ ":", set.flags());
    break :blk text ++ "\nValues:\n" ++ optionList(&values) ++
        "\n  A record contains a memory and its timeline. TYPE is the memory type.\n" ++
        "  Use --plan NAME to plan an action. ACTION is the ID returned by --plan.\n" ++
        "\nLink verbs (VERB):\n" ++
        link_verbs ++ "\n\nShort flags:\n" ++ optionList(&short_options) ++ "\nGlobal options:\n" ++ optionList(&menu_options);
};

fn checkWidth(text: Str) !void {
    var lines = mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| try std.testing.expect(line.len <= width_limit);
}

test "the menu highlights everyday commands and the reference covers every command" {
    @setEvalBranchQuota(500000);
    try std.testing.expectEqual(25, commands.public_commands.len);
    var last: usize = 0;
    inline for (commands.public_commands) |cmd| {
        const name = comptime cmd.path();
        const featured = switch (cmd) {
            .add, .list, .show, .tree, .context, .edit, .recall, .suggestion, .review, .doctor, .timeline, .task, .remove, .serve => true,
            else => false,
        };
        try std.testing.expectEqual(@as(usize, @intFromBool(featured)), mem.count(u8, overview, "\n  " ++ name ++ "  "));
        if (featured) {
            const position = mem.find(u8, overview, "\n  " ++ name ++ "  ").?;
            try std.testing.expect(position > last);
            last = position;
        }
        try std.testing.expectEqualDeep(cmd, commands.parse(name).?);
        const description = command(cmd);
        try std.testing.expectEqual(1, mem.count(u8, all, description.compact));
        try std.testing.expect(mem.find(u8, description.full, "  lorebin " ++ name ++ " ") != null);
        try checkWidth(description.full);
        for (extras(cmd)) |other| {
            try std.testing.expectEqual(1, mem.count(u8, all, other.page.compact));
            try std.testing.expect(mem.find(u8, other.page.usage, other.flag) != null);
            try checkWidth(other.page.full);
        }
    }
    try checkWidth(overview);
    try checkWidth(all);
}

const versions = [_]Option{
    .{ "--tool NAME=VERSION ...", "Compare tool versions" },
    .{ "--dependency NAME=VERSION ...", "Compare dependency versions" },
};
const tree_options = [_]Option{
    .{ "--all", "Include closed tasks in the task hierarchy" },
    .{ "--type task", "Show only the task hierarchy below the given task" },
    .{ "--brief", "Show a tree of memory IDs and types" },
    .{ "--follow reasons|effects", "Trace links in just one direction" },
    .{ "--leads QUESTION", "With --follow, suggest related text separately" },
    .{ "--relation VERB", "Follow only links with this verb" },
    .{ "--depth N", "Follow at most N links from the starting memory" },
    .{ "--limit N", "Show at most N entries (default 30 for a trace)" },
    .{ "--context KEY=VALUE ...", "Set conditions for a trace" },
} ++ versions;
const verification = [_]Option{
    .{ "--verified YYYY-MM-DD|now", "Record a date or the UTC time and platform" },
    .{ "--tool NAME=VERSION", "Record a tool version with --verified now" },
    .{ "--dependency NAME=VERSION", "Record a dependency with --verified now" },
    .{ "--input PATH", "Record an input file with --verified now" },
};
const verification_details =
    \\With --verified now, Lorebin also records the commit and whether you
    \\have local edits if Git is available. It saves a content hash of each
    \\input, or of the record's files if you name none, so later comparisons
    \\detect edits. Line endings in text files are ignored. Symlinks and
    \\files over 4 MB have no hash and are compared through Git instead.
    \\You can repeat --tool, --dependency and --input. Run the check yourself
    \\before saving the result.
;
const body_input = "--message TEXT | --stdin | --edit";
const body = [_]Option{.{ body_input, "Supply the Markdown body" }};
const applicability = [_]Option{
    .{ "--subject SUBJECT", "Group memories by a name such as sender.batch" },
    .{ "--context KEY=VALUE ...", "Restrict applicability" },
    .{ "--scope TEXT", "Describe when this applies" },
    .{ "--recheck TEXT", "Say when to retest or reconsider a rule" },
};
const measurements = [_]Option{
    .{ "--data JSON", "Store a JSON object on any memory" },
    .{ "--command TEXT", "Record a command without running it" },
    .{ "--metric NAME=NUMBER ...", "Record measurements on a note" },
};
const knowledge = measurements ++ [_]Option{
    .{ "--evidence TEXT", "Give supporting evidence" },
    .{ "--rationale TEXT", "Explain a rule" },
};
const local = [_]Option{
    .{ "--tag TAG", "Add a label (repeatable)" },
    .{ "--file PATH", "Associate a project-relative file (repeatable)" },
    .{ "--unique", "Exit 4 without saving on a likely duplicate" },
};
const links = blk: {
    @setEvalBranchQuota(5000);
    var options: [commands.creation_links.len]Option = undefined;
    for (commands.creation_links, &options) |relation, *opt| {
        const flag = "--" ++ relation.name(.option);
        opt.* = switch (relation) {
            .SOURCE => .{ flag ++ " ID[@HASH]", "Cite evidence at an optional exact revision" },
            .@"BASED-ON" => .{ flag ++ " ID[@HASH]", "Cite a reason for this memory" },
            .@"DERIVED-FROM" => .{ flag ++ " ID[@HASH]", "Cite the original memory" },
            .EXTENDS => .{ flag ++ " RULE", "Add to a rule or make an exception to it" },
            .REQUIRES => .{ flag ++ " TASK", "Require another task to complete first" },
            else => unreachable,
        };
    }
    break :blk options ++ [_]Option{
        .{ "--constraint FACT", "Mark a fact as a constraint on this rule" },
        .{ "--contradicts FACT", "Mark a conflict with another fact" },
        .{ "--supersedes ID", "Replace a note, fact or rule of the same type" },
    };
};
const note = [_]Option{
    .{ "--unit NAME", "Measurement unit, such as utc_ms or utc_s" },
    .{ "--producer NAME --run ID [--event ID]", "Identify a note" },
};
const task = [_]Option{
    .{ "--review " ++ commands.choicesExcept(lorebin.Workflow.Review, "|", .none), "Require review before closing a task" },
    .{ "--require-check", "Require a passing check on this claim" },
    .{ "--next TEXT", "Leave a concrete next step" },
};
const work = [_]Option{
    .{ "--claim CLAIM", "Cite the task you hold and its current revision" },
    .{ "--check passed|failed", "With --claim, record a check you ran in a note" },
    .{ "--revision HASH", "With --claim, require this task revision" },
};
const creation = body ++ local ++ applicability ++ [_]Option{
    .{ "--draft", "Save privately until submission" },
    .{ "--publish", "Write directly in a linked worktree" },
    .{ "--slug NAME", "Choose a unique lowercase name" },
    .{ "--inbox", "Submit a suggestion for local approval" },
    .{ "--to PROJECT", "Send a suggestion to a connected project" },
    .{ "--resubmit", "Resubmit a dismissed suggestion" },
    .{ "--link TARGET", "Infer the link verb from both memory types" },
} ++ links ++ [_]Option{.{ "--origin REF", "Cite a record in another project" }};

const labels = [_]Option{
    .{ "--slug NAME | --remove-slug", "Assign, rename or remove a slug" },
    .{ "--add-tag TAG", "Add a tag (repeatable)" },
    .{ "--remove-tag TAG", "Remove a tag (repeatable)" },
};
const relations = page("Connect two memories or remove a link. Only the source changes.", "edit SOURCE --link TARGET", &([_]Option{
    .{ "--link TARGET", "Infer the link verb from both memory types" },
} ++ links ++ [_]Option{
    .{ "--unlink TARGET[@HASH]", "Remove a link and keep both memories" },
    .{ "--relation VERB", "With --unlink, choose one of several links" },
    .{ "--remove-constraint FACT", "Clear the constraint and keep the link" },
    .{ "--remove-contradicts FACT", "Clear the conflict and keep the link" },
    .{ "--remove-supersedes ID", "Clear the replacement and keep the link" },
    .{ "--dry-run", "Preview the change without saving it" },
    .{ "--revision HASH", "Require this revision of the source" },
}),
    \\Use IDs, unique prefixes or slugs. Read the source first. A rule
    \\linked to a fact assumes it. A fact linked to a rule informs it.
    \\Use --dry-run to check the verb before saving.
    \\Lorebin prints each link as a sentence with both titles on standard
    \\error, except with --json or --quiet.
    \\
++ "\n" ++ link_verbs ++ "\n\n" ++
    \\A prerequisite must be completed. Cancellation leaves it unmet.
    \\A rule that extends a broader rule on the same subject takes
    \\precedence when its conditions match. Otherwise both rules apply.
    \\Use --supersedes between two notes, facts or rules of the same
    \\type, subject and context. A fact can both contradict and replace
    \\another fact on the same qualifies link.
    \\Pin a supports link with --link FACT@STATEMENT. Pin a citation with
    \\ID@HASH. Use --source for PROJECT/ID.
    \\
    \\You can repeat link options. Removals apply before additions. Use
    \\'show SOURCE --full' to see saved links.
    \\
    \\  lorebin edit batch-limit --link memory-budget --dry-run
    \\  lorebin edit batch-limit --constraint memory-budget
    \\  lorebin edit batch-limit --remove-constraint memory-budget
    \\  lorebin edit memory-budget --unlink batch-test --relation based-on
);

const project = page("Show this checkout or choose a project action.", "project", &.{
    .{ "--init", "Initialize a project here or under --root DIR" },
    .{ "--status", "Show the project mode, actor, open tasks and claims" },
    .{ "--list", "Show registered checkouts, IDs and slugs" },
    .{ "--discover DIR", "Register checkouts below a directory" },
    .{ "--prefer DIR", "Select the checkout for external reads" },
    .{ "--slug NAME", "Give this project a local name across checkouts" },
    .{ "--remove-slug", "Use the folder name again" },
    .{ "--prune", "Clean up removed linked worktrees" },
    .{ "--dry-run", "Preview --prune without changing data" },
    .{ "--forget DIR", "Unregister a checkout and preserve its files" },
    .{ "--connections", "List projects connected to this checkout" },
    .{ "--connect PROJECT", "Connect by slug, ID or path such as ./lib" },
    .{ "-m, --message TEXT", "With --connect, say what this project uses from it" },
    .{ "--disconnect PROJECT", "Disable a direct connection" },
    .{ "--scope [" ++ choices(lorebin.storage.Registry.Scope, "|") ++ "]", "Show or change the default recall scope" },
    .{ "--join URL|unix:PATH", "Join a shared project" },
    .{ "--leave", "Detach from the host and keep private drafts" },
    .{ "--fork", "Save the old ID in .lorebin/forked-from and assign a new ID" },
},
    \\Use --connect to look up knowledge in another project. Use --join
    \\to share one queue across multiple checkouts of the same project.
    \\Set LOREBIN_TOKEN before joining from an empty or matching checkout.
    \\Use HTTPS or an SSH tunnel to reach a remote host. On one machine,
    \\use a Unix socket or a loopback address.
    \\
    \\With local scope (the default), 'recall' checks this checkout.
    \\'recall --similar' checks its worktrees. Connected scope adds
    \\enabled direct connections.
    \\
    \\Describe a dependency with --message. If the other project is also
    \\connected to this one, 'finish' reminds agents there to tell you
    \\when they change it. '--connections' shows what this project uses
    \\and what it provides.
    \\
    \\Commit .lorebin/id so checkouts share an identity and local inbox.
    \\Use --slug to choose a local name that survives folder moves.
    \\Lorebin saves checkout connections, drafts and project settings
    \\in lorebin.sqlite in your user data directory. Search data and
    \\rankings live in index.sqlite. Run 'lorebin sync' to rebuild them.
    \\
    \\Run --prune in the primary checkout to recover private drafts and
    \\discard the index of a removed Git worktree. Preview with --dry-run.
    \\Deleting a branch leaves any live checkout intact.
    \\
    \\Examples:
    \\  lorebin project --init
    \\  lorebin project --join http://127.0.0.1:7474
    \\  lorebin project --join unix:/tmp/lorebin.sock
    \\  lorebin project --connect date-lib
    \\  lorebin project --connect date-lib -m "Parses ISO dates"
);

const similar = page("Find related memories and inbox suggestions.", "recall --similar (TITLE [--file PATH ...] [--type TYPE] | --id ID)", &.{
    .{ "--limit N", "Show at most N matches (default 10)" },
    .{ "--local | --worktrees | --connected | --project PROJECT ... | --global", "" },
},
    \\Use --id ID to match an item's title and files, excluding itself.
    \\With a title, you can filter by --type and repeat --file. Use -- before
    \\a literal title that starts with a dash.
    \\
    \\Use --local for this checkout, --worktrees for all its checkouts or
    \\--connected to include enabled direct connections. Repeat --project
    \\with slugs or IDs, or use --global for all registered projects.
    \\The default is --worktrees. With 'project --scope connected'
    \\it is --connected. With --id PROJECT/ID it is the external checkout.
    \\Each other project contributes one checkout. Only this project's inbox
    \\is included, and only when this project is in scope.
    \\
    \\Matches include closed tasks and omit superseded records.
    \\Each record counts once toward the limit.
    \\Run 'lorebin sync' in each checkout changed outside Lorebin.
    \\Compare revisions if checkouts disagree. If .incomplete is true in JSON,
    \\read .skipped to see which checkouts or projects were unavailable.
    \\
    \\Examples:
    \\  lorebin recall --similar "Limit retries" --type rule
    \\  lorebin recall --similar --id retry-fix
);

pub const ShowView = arguments.ShowView;

pub fn showViewHelp(view: ShowView) Page {
    return switch (view) {
        .brief => page("Show a short record or suggestion summary.", ShowView.brief.usage(), &.{}, "Include warnings and the next step when available."),
        .full => page("Read a complete record or suggestion.", ShowView.full.usage(), &.{}, "Include the record revision or visible suggestion evidence.\nWith --json, .result.checks lists recorded conditions when present."),
    };
}

const trace_details =
    \\One step crosses one link. The starting memory is at depth 0.
    \\Direct neighbors are 1 step away. Memories reached through one
    \\other memory are 2 steps away. Each memory appears once.
    \\Read each branch from the parent down. For example, 'implemented by'
    \\under a rule leads to the task that implements it. A task directly
    \\under another task is a prerequisite. 'Required by' goes the other way.
    \\
    \\By default Lorebin follows typed links both ways for up to 2 steps.
    \\Use --follow reasons to find evidence and prerequisites or
    \\--follow effects to find what depends on the starting memory.
    \\For a rule, reasons include facts it assumes and effects include
    \\tasks that implement it. Both modes also follow based-on and
    \\derived-from citations. Contradictions count in both directions.
    \\
    \\When a branch has no more links of these kinds, --follow checks
    \\for source citations in the same direction. It shows the cited
    \\memory for reasons or the citing memory for effects and stops
    \\there. Check these citations before drawing conclusions.
    \\
    \\Without a relation filter, an effects branch that ends at a
    \\rule also shows notes that assess it. These notes provide
    \\context only. The trace stops at each note.
    \\
    \\Use --depth 1 for direct links. Use --relation VERB to filter
    \\every step. For example, --relation source follows a chain of
    \\citations. Traces skip links pinned to older revisions.
    \\Use --depth 0 for the starting memory alone. The limit includes it.
    \\
    \\Specific links take priority over source citations, even with
    \\--limit. Among equally specific paths, the first shortest one wins.
    \\Use --brief to hide titles, link details and warnings.
    \\Use --quiet for IDs only.
    \\
    \\With --follow, use --leads QUESTION to find up to 3 extra text
    \\matches within the limit. They share words with your question and
    \\a memory in the trace. Check their relevance and revision. They
    \\appear separately in JSON as leads. Omit --quiet with --leads.
    \\
    \\With --brief --json, each match keeps its record, depth, via,
    \\applicability and superseded_by fields.
    \\
    \\  lorebin tree memory-budget --follow reasons
    \\  lorebin tree batch-limit --follow effects
    \\  lorebin tree memory-budget --relation assumes --depth 1
    \\  lorebin tree batch-limit --relation extends --depth 3
;

const evidence = page("Compare a record's saved verification conditions.", "show ID --evidence", &versions,
    \\Read the saved check without changing the record. Files are compared
    \\with the content that was checked. Missing versions are unknown. Use
    \\'doctor' to find changed conditions across this checkout. After
    \\rerunning a check, use 'timeline ID --verify'.
    \\
    \\  lorebin show parser --evidence --tool zig=0.18.0
);

fn suggestionAction(action: commands.Suggestion) Page {
    return switch (action) {
        .list, .history, .review, .request, .reply, .process, .withdraw => unreachable,
        .accept => page("Approve a suggestion or a submitted result.", "accept (ID | --automatic [--dry-run])", &.{
            .{ "--type TYPE", "Require this memory type for the suggestion" },
            .{ "--revision HASH", "Require this task revision or merge preview" },
            .{ "--into ID --preview", "Preview a standalone merge into a task or fact" },
            .{ "--into ID --revision HASH", "Apply the preview and keep the record's status" },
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
            \\For a suggestion, check 'recall --similar --id ID' and 'policy' first.
            \\Use --type note to accept a measurement. A type mismatch exits 4.
            \\A rule requires --type rule and approval for that choice.
            \\
            \\Accepting a task suggestion returns its task ID. Use that ID to
            \\approve a later submission. The suggestion ID still works for claim,
            \\reopen and context. Its history links to the task.
            \\
            \\Omit --into to create a memory of the suggested type. Its local links
            \\must resolve in this checkout. With --into, use the preview revision
            \\(.result.revision in JSON) in the same checkout, branch and commit.
            \\On exit 5, check 'show ID'. Preview again if the suggestion is pending.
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
            .{ "--revision HASH", "Require this task revision when renewing" },
            .{ "--lease SECONDS", "Set the initial or renewed duration (default 900)" },
            .{ "--release", "Return CLAIM to the queue" },
            .{ "--reason TEXT", "Explain why you released the claim" },
        },
            \\Omit TASK to take the next implementation task. With --review,
            \\poll for review work submitted by another worker. An empty poll
            \\succeeds. Use a fresh request ID for the next poll.
            \\
            \\Use the returned claim ID with --renew, --release, 'add --claim'
            \\and finish. After a failed review, save the result with
            \\'add TITLE --claim CLAIM --check failed' before releasing the claim
            \\to send the same task back for changes.
            \\
            \\  lorebin claim import-tail --request-id work-1 --json
            \\  lorebin claim --tag import --json
            \\  lorebin claim --review --json
            \\  lorebin claim c-0123456789ab --renew --lease 600
            \\  lorebin claim c-0123456789ab --release --reason "Waiting for logs"
        ),
        .finish => sharedPage(&.{.verification}, "Finish a claim and record the result of the work.", "finish CLAIM", &(body ++ [_]Option{
            .{ "--result completed|cancelled", "Record completion (default) or cancellation" },
            .{ "--commit HASH", "Identify the implementation commit" },
            .{ "--revision HASH", "Require this task revision" },
        }),
            \\Required checks must pass on this claim before completion.
            \\Without review, the task closes. Otherwise it stays open until
            \\it receives the required approvals. An independent reviewer must
            \\save a passing check on their own claim before finishing.
            \\An editor or owner can cancel their implementation claim without
            \\checks. A cancelled task closes and leaves dependents blocked.
            \\
            \\Afterwards, 'finish' lists connected projects that have described
            \\what they use from this one. With --json, see .dependents.
            \\
            \\  lorebin finish c-0123456789ab --message "The import tests passed."
        ),
        .reopen => page("Reopen a closed task.", "reopen TASK [--revision HASH]", &.{.{ "--revision HASH", "Require this task revision" }}, ""),
    };
}

pub fn command(cmd: Command) Page {
    return switch (cmd) {
        .task => |a| taskAction(a),
        .suggestion => |a| suggestionAction(a),
        .project => project,
        .policy => page("Show automation rules and access grants or change one setting.", "policy", &.{
            .{ "--acceptance " ++ choices(lorebin.storage.State.Acceptance, "|"), "Set how suggestions are accepted" },
            .{ "--from NAME", "Accept automatically only from this sender" },
            .{ "--type task|note", "Limit automatic acceptance to one memory type" },
            .{ "--require " ++ choices(@FieldType(lorebin.storage.Policy.Delegation, "require"), "|"), "Choose evidence for automatic acceptance" },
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
            .{ "--inbox", "Show all open tasks and incoming suggestions" },
            .{ "--outbox", "Show sent suggestions" },
            .{ "--records", "Show notes, facts, rules and closed tasks" },
            .{ "--all", "Show all matches, including sent suggestions and drafts" },
            .{ "--ready", "Show available tasks" },
            .{ "--mine", "Show tasks you currently hold" },
            .{ "--blocked", "Show tasks waiting for prerequisites" },
            .{ "--needs-me", "Show suggestions, reviews and plans awaiting your action" },
            .{ "--context KEY=VALUE", "Check for changed conditions with --needs-me" },
            .{ "--tool NAME=VERSION", "Check for tool changes with --needs-me" },
            .{ "--dependency NAME=VERSION", "Check dependencies with --needs-me" },
            .{ "--drafts", "Show private drafts in this checkout" },
            .{ "--status SUGGESTION_STATUS", "Show only suggestions with this status (repeatable)" },
            .{ "--type TYPE", choices(Record.Kind, ", ") },
            .{ "--tag TAG", "Match a tag" },
            .{ "--file PATH", "Match a project-relative file" },
            .{ "--limit N", "Limit rows after filtering (text default 15, overview 10)" },
            .{ "--updated", "Sort by last update instead of creation" },
            .{ "--reverse", "Show the oldest items first" },
        },
            \\You can type 'ls' instead of 'list'.
            \\
            \\The overview has two groups. Inbox lists open tasks and pending
            \\incoming suggestions. Records lists closed tasks and current
            \\notes, facts and rules. Each group shows its 10 newest items and
            \\counts the rest. With --quiet or --json, you get only open tasks
            \\and suggestions.
            \\
            \\Use --all to include sent suggestions, saved records and private
            \\drafts. Use --records for knowledge and closed tasks. Use
            \\--records --all to include superseded records.
            \\
            \\Accepted, dismissed and withdrawn suggestions stay out of every
            \\list except --needs-me. An accepted one is already saved as a
            \\record. Use --status to show only suggestions with that status, and
            \\repeat it to combine statuses (pending, accepting, accepted,
            \\dismissed or withdrawn). Add --inbox or --outbox to choose a
            \\direction.
            \\
            \\Each overview heading includes type counts taken before --limit,
            \\including zeros. In a terminal, --records starts with counts of
            \\saved knowledge and closed tasks. Filters, --quiet and --json
            \\omit the counts.
            \\
            \\Each row shows the ID, [type], title and optional slug. IDs start
            \\with s- for suggestions and d- for drafts. The terminal shows short
            \\IDs. Pipes and --quiet keep full IDs.
            \\Use 'show ID' for details. Use --mine --json for claim IDs (c-).
            \\For planned checks and their action IDs, use --needs-me --json.
            \\A sent suggestion needs you when its recipient asks for changes,
            \\dismisses it or finishes the task it became. Use 'show ID' to read
            \\the request, reason or outcome. Reading a reason or an outcome
            \\clears it from this list. Use 'review ID --reply' to answer a
            \\request.
            \\
            \\With --inbox, --all, --json or --quiet, you get every match
            \\unless you set --limit. Other text lists default to 15 rows.
            \\In the overview and with --json or --quiet, --limit applies
            \\separately to each group.
            \\
            \\Use --type task to inspect the queue. With --json, match each
            \\top-level .claims entry to a task by its ID in .result.
            \\Use 'context ID' to check the next step and its prerequisites.
            \\
            \\Local suggestions appear in the inbox. In shared projects, your
            \\own suggestions appear in the outbox.
            \\
            \\  lorebin list --ready --tag import
            \\  lorebin list --records --type rule
            \\  lorebin list --inbox
            \\  lorebin list --inbox --status pending
            \\  lorebin list --status accepted --status dismissed
        ),
        .timeline => page("Read a timeline, record a decision or manage a plan.", "timeline ID", &.{
            .{ "--assess JUDGMENT", "Record consistent, contrary or inconclusive" },
            .{ "--note NOTE", "Cite a note with --assess or --complete" },
            .{ "--withdraw", "Withdraw a note, fact, rule or assessment" },
            .{ "--assessment ACTION", "Withdraw only this assessment on the fact" },
            .{ "--hold", "Pause an active rule" },
            .{ "--fallback block|BASE", "Block selection or allow a base approval" },
            .{ "--release HOLD", "Release the rule's exact open hold" },
            .{ "--reason TEXT", "Explain the decision" },
            .{ "--verify", "Record a check you just ran for this revision" },
            .{ "--input PATH", "Record an input file with --verify (repeatable)" },
            .{ "--plan NAME", "Plan an action, such as verify" },
            .{ "--changed KEY[=VALUE]", "Watch a context key or give its baseline" },
            .{ "--closed TASK", "Wait for closure, including cancellation" },
            .{ "--due DATE", "Set YYYY-MM-DD or a UTC timestamp" },
            .{ "--start ACTION", "Start a planned action by its ID" },
            .{ "--context KEY=VALUE", "Set conditions for a query or start" },
            .{ "--tool NAME=VERSION", "Supply a tool version" },
            .{ "--dependency NAME=VERSION", "Supply a dependency version" },
            .{ "--complete ACTION", "Finish an action you started" },
            .{ "--outcome " ++ commands.choicesExcept(Record.Timeline.Outcome, "|", .cancelled), "Set the outcome with --complete (default succeeded)" },
            .{ "--cancel ACTION", "Cancel an unfinished action" },
            .{ "--data JSON", "Add a JSON object when planning or completing" },
            .{ "--revision HASH", "Require this record revision" },
        },
            \\The timeline shows past, present and future actions. Use --plan
            \\with an action name. Use the returned action ID with --start,
            \\--complete or --cancel. Cancellation sets the outcome to cancelled.
            \\
            \\An assessment identifies both statements. With --assess, use
            \\--note NOTE@HASH to require the note's record revision.
            \\Use --withdraw --assessment ACTION to retract one judgment.
            \\Only an owner can hold, release or withdraw a rule. On a held
            \\or withdrawn exception, omitting --fallback requires review.
            \\
            \\  lorebin timeline FACT --assess contrary --note NOTE
            \\  lorebin timeline FACT --context site=studio
            \\  lorebin timeline RULE --hold --fallback block
            \\  lorebin timeline RULE --release HOLD
            \\
            \\Use --verify after running a check yourself. Supply the inputs,
            \\tools and dependency versions again. Lorebin records the current
            \\platform and Git state. Use --revision to reject a concurrent edit.
            \\This leaves planned actions open. Use --complete to finish a plan.
            \\
            \\A changed value must differ from the saved baseline. A missing
            \\value leaves the action waiting. A due date never bypasses a trigger.
            \\Plans stay on their original statement. Cancel an obsolete
            \\plan and create a new one after editing the memory.
            \\
            \\  lorebin timeline parser --verify --tool zig=0.17.1 --input build.zig
            \\  lorebin timeline parser --plan verify --changed tool.zig
            \\  lorebin list --needs-me --tool zig=0.18.0
            \\  lorebin timeline parser --start ACTION --tool zig=0.18.0
            \\  lorebin timeline parser --complete ACTION --note NOTE
        ),
        .serve => page("Share a project with other machines.", "serve [--listen IP:PORT|unix[:PATH]] [--restore]", &.{}, "Listens on loopback by default. Use --listen unix:PATH to listen on a Unix\nsocket that only your user can open. Plain unix selects\nPROJECT_ID.sock in your Lorebin data directory. Grant credentials with\npolicy --grant before connecting. Use --restore only when bringing a\nrestored backup online to invalidate prior leases.\n\nExamples:\n  lorebin serve --listen 127.0.0.1:7474\n  lorebin serve --listen unix"),
        .completion => page("Generate a shell completion script.", "completion " ++ choices(commands.Shell, "|"), &.{
            .{ "--line TEXT", "Print suggestions for a partly typed command" },
        },
            \\Load the script for your shell. In Zsh, run compinit first.
            \\
            \\Press Tab to complete commands, options, IDs, slugs, tags, projects
            \\and project files. A long list of IDs appears once you type the start
            \\of an ID or slug, or three letters of a word in the title. Completing
            \\never changes a project or contacts a shared host.
            \\
            \\The scripts call --line with the text before the cursor, including
            \\'lorebin'. Its plain output is for these scripts. With --json, each
            \\entry in .result.items has a value and a note. When .result.mode is
            \\menu, a value replaces the typed word. Otherwise keep the values that
            \\start with it. The mode dirs asks you to list directories. If nothing
            \\fits or the project is unavailable, items is empty and the exit
            \\status is 0.
            \\
            \\  source <(lorebin completion bash)
            \\  source <(lorebin completion zsh)
            \\  lorebin completion fish | source
            \\  lorebin completion zsh --line "lorebin show pars" --json
        ),
        .draft, .version => unreachable,
        .help => page("Discover commands or inspect one command.", "help [COMMAND]", &.{},
            \\Use --json for command effects, options and examples.
            \\Set LOREBIN_READ_ONLY=1 to reject writes for the whole session.
            \\LOREBIN_ALLOW_WRITES accepts comma-separated operation names.
            \\When set, only listed writes are allowed. Read-only mode takes precedence.
            \\
            \\  lorebin help --json
            \\  lorebin help claim --json
        ),
        .resolve => page("Resolve one subject using explicit conditions and overrides.", "resolve SUBJECT [--context KEY=VALUE ...]", &versions,
            \\An applicable rule returns its entire data object. Conditions
            \\use exact text. Supply --context KEY=VALUE for each condition.
            \\Missing context can make the answer unknown.
            \\Check Missing context (.result.missing in JSON) for condition names.
            \\Resolve each context separately. Conflicts and unknowns supply no value.
            \\Paused or withdrawn exceptions need explicit fallback permission.
            \\A changed base approval requires review. Only resolved returns data.
            \\Matching rules must agree on the whole object. Key order is ignored.
            \\Use --tool NAME=VERSION or --dependency NAME=VERSION to compare checks.
            \\  lorebin resolve sender.batch_size --context driver=2 --context lane=priority
        ),
        .context => page("Resume work, check dependencies or search this checkout.", "context [ID|QUESTION]", &.{
            .{ "--file PATH ...", "Include memories for the given project files" },
            .{ "--context KEY=VALUE ...", "Supply conditions or versions" },
            .{ "--all", "List every record and reason instead of counts" },
        },
            \\With no arguments, resume the only open task or list the choices.
            \\An ID or slug shows the checkpoint, reasons, effects and issues.
            \\Use an accepted suggestion ID to get its task, or PROJECT/ID
            \\to read another registered checkout without preparing writes.
            \\A question uses the local recall ranking and passage budget.
            \\Use --file to inspect affected work and decisions for a path.
            \\A condition such as driver=2 also checks a dependency named driver.
            \\Use --context tool.zig=VERSION or --context dependency.driver=VERSION.
            \\File comparisons use the last saved verification.
            \\An incomplete issue flags omitted links. Use tree ID with
            \\a larger --limit and --depth to inspect more of the graph.
            \\For a task, check issues and assessments before taking the next step.
            \\For local tasks, --json prepares eligible claim, add and finish
            \\commands in .result.commands. Replace TITLE and passed|failed.
            \\Save the arguments before running a command. Reuse them on retry.
            \\A new context request generates new request IDs.
            \\One JSON argument can combine task, question, files and conditions.
            \\
            \\  lorebin context --json
            \\  lorebin context import-tail --context driver=2
            \\  lorebin context --file src/import.zig
            \\  lorebin context "Why did the import fail?"
            \\  lorebin context '{"task":"import-tail","conditions":["driver=2"]}' --json
        ),
        .recall => page("Find memories, evidence and related suggestions.", "recall [QUERY]", &([_]Option{
            .{ "--expand", "Search again using the top local matches" },
            .{ "--broad", "Preview records including weaker matches" },
            .{ "--similar", "Find related memories and suggestions" },
            .{ "--file PATH | --line PATH:LINE | --subject SUBJECT", "" },
            .{ "--type TYPE", choices(Record.Kind, ", ") },
            .{ "--status TASK_STATUS", "Filter tasks by open or closed status" },
            .{ "--tag TAG", "Match a tag" },
            .{ "--local | --connected [--depth N] | --project PROJECT ... | --global", "" },
            .{ "--brief", "Keep one main passage per record" },
            .{ "--titles", "Show only IDs and titles" },
            .{ "--full", "Show broad matches and why they matched" },
            .{ "--limit N", "Limit the number of records" },
            .{ "--max-bytes N", "Share N bytes across passages and headings" },
            .{ "--context KEY=VALUE ...", "Supply subject conditions" },
            .{ "--producer NAME --run ID --metric NAME", "Look up a specific run with --subject" },
            .{ "--event ID | --from ID --to ID", "Read a measurement or elapsed seconds" },
        } ++ versions),
            \\Supply a question, a project-relative file path with --file or both.
            \\Quote a multiline question as one argument. Use -- before literal flags.
            \\Longer questions need several matching words. Use --broad for weaker
            \\matches or --similar for related titles, files and inbox suggestions.
            \\See 'lorebin recall --similar --help' for examples.
            \\
            \\By default, recall shows up to three records and 2400 bytes of passages.
            \\A second passage can add missing terms or show an earlier attempt.
            \\Use --brief to skip it. Follow replacements before acting on older
            \\evidence. Use 'show ID --evidence' to inspect verification conditions.
            \\A Spelling notice identifies a correction (.result.correction in JSON).
            \\Up to three memories linked to the matches follow them. Via shows
            \\the link (.result.linked in JSON). Source links do not count. Filters,
            \\file lookups and searches across projects leave this list out.
            \\'Unmatched words' lists terms missing from the local search
            \\(.result.unmatched in JSON). A record may use different words.
            \\'Weak matches' (.result.weak in JSON) warns when the results may
            \\cover only the topic or miss a name in your question.
            \\Lorebin checks questions of four or more words in projects with at
            \\least 32 records. Filters and --broad skip this check.
            \\
            \\With --expand, Lorebin searches again using words from the first
            \\three matches. Text leads fill any of the three slots left after
            \\linked memories. Check the shared words and read each lead before
            \\relying on it. A text match alone does not establish a link.
            \\Use --expand for unfiltered local text searches. Lorebin skips
            \\the second search if too few words match. A missing name alone
            \\can trigger a warning and still allow leads in .result.leads.
            \\
            \\With --broad, matches lead to current replacements. The preview shows
            \\up to five records. JSON has no default record limit. Both share 8000
            \\bytes of passages. Use --full for all broad matches and passages, or
            \\set --limit and --max-bytes. Choose one of --brief, --titles or --full.
            \\With --titles, omit --max-bytes. The default limit is three titles
            \\or five with --broad. JSON lists id, title and project for each match.
            \\
            \\Text and file lookups use 'project --scope' (default local). Use
            \\--connected for enabled connections up to --depth hops (default 1).
            \\Repeat --project for selected slugs or IDs, or use --global for all
            \\registered projects. Evidence from this checkout gets the first slot.
            \\Check .result.coverage for skipped projects and limits in evidence JSON.
            \\Read an outside lead with 'show PROJECT/ID --full' and check it locally.
            \\
            \\A matching dotted subject takes precedence over unfiltered local text.
            \\Use --subject to select a parent and its descendants without fallback.
            \\Rules on the exact subject are resolved before the limit (default 10).
            \\Check the heading or .result.resolution for the choice. Subject, line
            \\and run lookups are local. Line numbers start at 1. Git is optional.
            \\Run 'sync' in each checkout after external edits.
            \\
            \\Examples:
            \\  lorebin recall --brief "Why did sendPacket fail in src/net.zig:24?"
            \\  lorebin recall "broken links" --type task --status open --tag docs
            \\  lorebin recall --broad "broken links" --titles
            \\  lorebin recall --local --expand "Why did sendPacket time out?"
            \\  lorebin recall --similar --id retry-fix
            \\  lorebin recall --connected "relay m6 parallel requests"
            \\  lorebin recall --file src/index.zig --dependency sqlite=3
            \\  lorebin recall --line src/net.zig:24
            \\  lorebin recall sender.batch_size --context driver=2
        ),
        .add => sharedPage(&.{ .creation, .verification }, "Create a memory. The default type is task.", "add TITLE | DRAFT", &([_]Option{
            .{ "--type TYPE", choices(Record.Kind, ", ") },
        } ++ work ++ task ++ note ++ knowledge),
            \\By default, add opens a task. A claim, metric, command or producer
            \\implies a note unless you specify --type.
            \\
            \\While working on a task, pass your claim ID with --claim for each
            \\memory you save, and use --link for others it relates to. Lorebin
            \\cites the task as a source. Only a note can record a --check.
            \\
            \\Use --draft to save privately and 'list --drafts' to find the ID.
            \\'add DRAFT' publishes it. Use 'add DRAFT --inbox' for review.
            \\In a linked Git worktree, add and edit default to private drafts.
            \\There, 'add DRAFT' sends it to the shared project inbox. Accept
            \\it in the primary checkout. A changed target blocks an edit.
            \\Use --publish to write directly. Claim reports are always direct.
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
            \\--extends for a narrower exception. An exception needs the same
            \\data fields and types as the rule it extends.
            \\Use --link TARGET to infer the verb from the two types. Only a
            \\task requiring another task blocks work. See the verbs with
            \\'lorebin edit --link --help'.
            \\
            \\Examples:
            \\  lorebin add "Fix the retry logic" --slug retry-fix --review both
            \\  lorebin add "Update documentation" --requires retry-fix
            \\  lorebin add "Investigate timeouts" --inbox
            \\  lorebin add d-0123456789ab --inbox
            \\  lorebin add "Import tests pass" --claim c-0123456789ab --check passed
            \\  lorebin add "Imports drop row 1,001" --type fact --claim c-0123456789ab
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
        .tree => page("Show task prerequisites or follow links from a memory.", "tree [ID]", &tree_options,
            \\With no ID, show each open goal with its prerequisites below it.
            \\Running 'lorebin' without a command shows the same tree.
            \\Use 'tree ID --type task' to start at one task. Both views follow
            \\requires links to any depth. Only a completed task satisfies a prerequisite.
            \\
            \\A shared task expands once. On other branches, Lorebin keeps the ID
            \\highlighted and dims the rest of the row. Without color, the label is
            \\[shared task]. This also applies to --brief.
            \\
            \\Use --depth 0 for goals alone. In the task hierarchy, --json lists
            \\matches by depth and marks shared rows with repeated: true.
            \\Each row counts toward --limit. Use --quiet for each ID once.
            \\
            \\  lorebin tree
            \\  lorebin tree --all
            \\  lorebin tree ship-importer --type task
            \\
            \\With an ID or slug, trace links from any task, note, fact or rule.
            \\This view includes closed tasks and shows up to 30 memories by default.
            \\
        ++ "\n" ++ trace_details),
        .show => page("Read a memory or suggestion. Find source mentions with --references.", "show ID", &.{
            .{ "--brief | --full", "Select a level of detail" },
            .{ "--revision HASH", "Read an exact record revision" },
            .{ "--format markdown", "Print the stored Markdown" },
            .{ "--history", "List revisions, claims or suggestion events" },
            .{ "--references", "Find mentions in records, attachments and files" },
            .{ "--evidence", "Compare the conditions of the last recorded check" },
        },
            \\Read the title and summary first. Use 'timeline ID' to see actions.
            \\Tasks show the next step and any blockers. Notes show metrics
            \\and the recorded command. Use --brief for a short summary, --full for
            \\the full record or --json for scripts. Use 'context ID' to
            \\resume a task with its dependencies and current checks.
            \\
            \\Use an ID, unique prefix or slug. Local records and suggestions take
            \\priority over projects. Use PROJECT/ID or PROJECT/SLUG for a registered
            \\project's records. A project ID alone shows the checkout.
            \\For a superseded record, .result.superseded_by lists replacements in
            \\JSON. An empty list means no replacements. A null value means the
            \\check failed or you requested an exact revision.
            \\Use 'recall --similar --id ID' for related work.
            \\
            \\History lists record revisions newest first and suggestion events
            \\oldest first.
            \\Private reviews stay with the receiving project. For work, history
            \\includes the stage of each revision, claims and check reports.
            \\After removal use the full ID for history and saved revisions.
            \\Use --revision to read one saved record. Pass its hash or enough of
            \\its first characters to be unique. It preserves the recorded
            \\links and actions. Omit --revision to check current assessments,
            \\replacements, file changes and unmet prerequisites.
            \\
            \\With --references, use PROJECT/ID to find qualified mentions in
            \\this checkout. Use 'show ID --evidence' to compare versions.
            \\Use 'tree ID' to follow links from a memory.
            \\
            \\  lorebin show config --history
            \\  lorebin show config --references
        ),
        .edit => sharedPage(&.{.verification}, "Edit a memory, suggestion or draft.", "edit ID", &(labels ++ [_]Option{
            .{ "--link TARGET | --unlink TARGET", "Add or remove a link (repeatable)" },
            .{ "--draft", "Save changes privately" },
            .{ "--publish", "Apply edits directly in a linked worktree" },
            .{ "--dry-run", "Preview the changes without saving them" },
            .{ "--title TITLE", "Change the title" },
            .{ "--revision HASH", "Reject stale edits" },
            .{ "--append SECTION | --replace SECTION", "Choose a section to write" },
            .{ "--message TEXT | --stdin", "Supply text for a section or suggestion" },
            .{ "--clear SECTION", "Remove the section and its subsections" },
            .{ "--subject SUBJECT | --remove-subject", "" },
            .{ "--context KEY=VALUE | --remove-context KEY", "" },
            .{ "--data JSON | --remove-data", "" },
            .{ "--command TEXT | --remove-command", "" },
            .{ "--add-file PATH", "" },
            .{ "--remove-file PATH", "" },
        }), verification_details ++ "\n\n" ++
            \\Use a full ID, unique prefix or slug. With no changes specified,
            \\Lorebin opens VISUAL or EDITOR for records and pending local suggestions.
            \\Keep the original CREATED value when editing a record.
            \\In a linked Git worktree, edits to records default to drafts.
            \\Send one for review with 'add DRAFT' or edit directly with --publish.
            \\
            \\Use --link and --unlink alone or with other changes to a saved record.
            \\See 'edit --link --help' for verbs, citations and link properties.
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
            \\  lorebin edit batch-limit --link memory-budget --dry-run
            \\  lorebin edit fix-cache --append Findings --message "The cache was stale."
            \\  lorebin edit fix-cache --verified now --tool zig=0.17.1 --input build.zig
        ),
        .remove => page("Remove an unreferenced record or discard a private draft.", "remove ID", &.{
            .{ "--dry-run", "Show what would be removed and any blockers" },
            .{ "--revision HASH", "Require the revision from the preview or show --json" },
        },
            \\Use a full ID, a unique prefix or a slug. Use --root DIR to select a checkout.
            \\To discard a draft, use its full ID with no other options.
            \\
            \\Removal stops if another local record, its attachments or a source file
            \\mentions the full record ID. Use 'show ID --references' to find those
            \\mentions.
            \\
            \\Removal also stops if the record replaced another one, because the
            \\older one could become current again. Use 'timeline ID --withdraw' to
            \\retire the replacement, or 'edit ID --unlink OLD' to undo it.
            \\
            \\Otherwise removal deletes the record's directory and any attachments in
            \\it. The project history does not keep attachments, so check the list
            \\from --dry-run first. In a joined checkout this deletes the host's
            \\files. Files you added beside a local copy stay there.
            \\
            \\A blocked dry run or removal exits with code 2 and lists the blockers.
            \\Check other projects and checkouts separately. Removal preserves
            \\suggestion history. Saved revisions can remain in the project history.
            \\
            \\Example:
            \\  lorebin remove old-check --dry-run --json
        ),
        .sync => page("Refresh a shared snapshot or rebuild the local search index.", "sync [ID ... | --upgrade [--dry-run]]", &.{
            .{ "--upgrade", "Convert standalone 0.18 records and rebuild the index" },
            .{ "--dry-run", "Preview --upgrade without writing files" },
        },
            \\On a joined checkout, run 'sync' without IDs to fetch the latest snapshot.
            \\In standalone mode, supply full IDs to check just those records.
            \\Without IDs, check all records. Use this after a merge, branch switch
            \\or other external changes when you do not know every affected ID.
            \\
            \\Lorebin saves update the existing index automatically. Initial builds
            \\and recovery check the entire checkout, even when you supply IDs.
            \\Standalone sync reports additions, updates and removals.
            \\
            \\Before --upgrade, stop writers and back up the entire .lorebin/ directory.
            \\Preview with 'lorebin sync --upgrade --dry-run'. The upgrade checks all
            \\records first, archives the original Markdown and replaces each old record
            \\atomically. Rerun after interruption. Unknown outcomes stay unknown.
            \\Run 'lorebin doctor' afterwards to review links and evidence.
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
        .doctor => page("Find problems, investigations and ways to improve project memory.", "doctor", &(versions ++ [_]Option{
            .{ "--all", "Expand every finding with evidence and next steps" },
            .{ "--since REV", "Include changes since REV and local edits" },
            .{ "--limit N", "Limit findings and keep the full counts" },
        }),
            \\Fix covers broken links, cycles, invalid fields and competing approvals.
            \\Review covers contradictions, changes to verification inputs, possible
            \\duplicates and overlapping rules. Improve covers gaps in the evidence,
            \\rationale or results. Only Fix findings cause exit code 2.
            \\
            \\Inspect open tasks before starting another investigation. Doctor never
            \\changes memories or creates tasks. With a two-parent Git merge, check
            \\the effect of combining changes when the inputs are available.
            \\Missing versions are unknown. With --since, a verification warning
            \\requires a changed input file. Dates and file times are approximate.
            \\Use --json for all findings, their records and suggested actions.
            \\
            \\  lorebin doctor --all
            \\  lorebin doctor --tool zig=0.18.0 --json
            \\  lorebin doctor --since HEAD
        ),
        .skill => page("Read the bundled guide or manage the agent skill.", "skill", &.{
            .{ "--setup", "Install or overwrite the skill for detected or selected agents" },
            .{ "--status", "Check installed files and hooks" },
            .{ "--remove", "Remove the skills and hooks installed by Lorebin" },
            .{ "--hook", "Print the session notice inside a Lorebin project" },
            .{ "--agent AGENT", "Select an agent (repeatable for installation)" },
            .{ "--project", "Use the project directory (required with --root)" },
            .{ "--no-hook", "Skip the session hook" },
            .{ "--dry-run", "Preview setup or removal without writing files" },
        }, "Agents: " ++ choices(skill.Agent, ", ") ++ "\n\n" ++
            \\With no flags, print the guide bundled with this version of Lorebin.
            \\The installed skill tells agents to run 'lorebin skill' when they
            \\load it. Guide updates take effect without running --setup again.
            \\
            \\Setup registers 'lorebin skill --hook' for Claude Code, Codex and
            \\Antigravity. Codex requires approval in /hooks. Pi and OpenCode
            \\have no session hook. With --agent antigravity, the hook reads
            \\cwd from JSON on standard input and returns a JSON object. In a
            \\standalone project, the notice also counts suggestions that are
            \\waiting for a review or a reply and sent suggestions with an
            \\answer you have not read.
            \\
            \\  lorebin skill --setup --dry-run
            \\  lorebin skill --status --agent codex
        ),
    };
}

pub const discovery = struct {
    const Entry = struct {
        command: Str,
        purpose: Str,
        effect: enum { read, write, mixed },
    };

    fn entry(cmd: Command) Entry {
        return .{ .command = cmd.path(), .purpose = command(cmd).purpose, .effect = switch (cmd) {
            .version, .help, .list, .show, .tree, .context, .recall, .resolve, .doctor, .query, .completion => .read,
            .review, .timeline, .skill, .policy, .project => .mixed,
            .task, .add, .edit, .remove, .draft, .suggestion, .sync, .serve => .write,
        } };
    }

    fn primaryMutation(cmd: Command) ?std.meta.Tag(lorebin.Command) {
        return switch (cmd) {
            .add => .create,
            .edit => .update,
            .remove => .remove,
            .task => |op| switch (op) {
                .list => null,
                inline else => |v| @field(std.meta.Tag(lorebin.Command), @tagName(v)),
            },
            .suggestion => |op| switch (op) {
                .accept => .accept,
                .dismiss => .dismiss,
                else => null,
            },
            else => null,
        };
    }

    fn related(cmd: Command) []const Str {
        return switch (cmd) {
            .task => |op| switch (op) {
                .claim => &.{ "context", "list", "timeline", "add", "finish" },
                .finish => &.{ "context", "add", "timeline", "accept" },
                else => &.{ "claim", "timeline", "finish" },
            },
            .timeline => &.{ "show", "claim", "add" },
            .review, .suggestion => &.{ "list", "show", "add" },
            .project => &.{ "policy", "doctor" },
            .policy, .serve, .sync => &.{ "project", "doctor" },
            .help, .version, .completion, .skill => &.{ "context", "list", "recall" },
            .context => &.{ "show", "recall", "resolve", "claim" },
            .recall => &.{ "show", "list", "resolve" },
            .show => &.{ "tree", "context", "recall", "timeline" },
            .tree => &.{ "list", "show", "context" },
            else => &.{ "recall", "show", "timeline" },
        };
    }

    const Opt = struct { syntax: Str, purpose: Str };
    const View = struct { flag: Str, usage: Str, options: []const Opt };

    fn describe(arena: mem.Allocator, options: *std.ArrayList(Opt), entries: anytype) !void {
        for (entries) |o| try options.append(arena, .{ .syntax = o[0], .purpose = o[1] });
    }

    pub fn write(out: Output, arena: mem.Allocator, target: ?Command) !void {
        const cmd = target orelse {
            var entries: [commands.public_commands.len]Entry = undefined;
            for (commands.public_commands, &entries) |c, *e| e.* = entry(c);
            return out.result(.{ .commands = &entries, .detail = "lorebin help COMMAND --json" });
        };
        const e = entry(cmd);
        const p = command(cmd);
        var examples: std.ArrayList(Str) = .empty;
        var lines = mem.splitScalar(u8, p.full, '\n');
        while (lines.next()) |line| {
            if (mem.startsWith(u8, line, "  lorebin ") and !mem.endsWith(u8, line, "[flags]"))
                try examples.append(arena, line[2..]);
        }
        var options: std.ArrayList(Opt) = .empty;
        try describe(arena, &options, p.options);
        try describe(arena, &options, p.globals);
        const extra_pages = extras(cmd);
        const views = try arena.alloc(View, extra_pages.len);
        for (extra_pages, views) |extra, *view| {
            var flags: std.ArrayList(Opt) = .empty;
            try describe(arena, &flags, extra.page.options);
            view.* = .{ .flag = extra.flag, .usage = extra.page.usage, .options = flags.items };
        }
        const mutation = primaryMutation(cmd);
        const modes = try access.modes(arena, e.command);
        const base = std.meta.stringToEnum(access.Write, e.command);
        const coordinated = if (base) |op| op.requestId() else false;
        var supported: std.ArrayList(access.Write) = .empty;
        for (modes) |op| if (op.retryable()) {
            try supported.append(arena, op);
        };
        const retryable = if (base) |op| op.retryable() else false;
        return out.result(.{
            .command = e.command,
            .purpose = e.purpose,
            .effect = e.effect,
            .usage = p.usage,
            .requires = .{
                .role = if (mutation) |tag| lorebin.commands.Action.mutationRole(tag) else null,
                .restricted_revision = if (base) |op| op.revision() else cmd == .timeline,
                .restricted_request_id = coordinated,
            },
            .write_operations = modes,
            .retryable = retryable,
            .retryable_operations = supported.items,
            .retry = if (retryable) @as(?Str, "Repeat the same arguments and input in the same checkout with the same actor and --request-id. Only listed operations support retries. Exclude editors, link edits, drafts and suggestions.") else null,
            .examples = examples.items,
            .related = related(cmd),
            .options = options.items,
            .views = views,
        });
    }
};

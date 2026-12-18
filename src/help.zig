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

pub const Command = enum { help, version, @"--version", skill, init, project, resolve, explain, list, search, sync, query, ref, doctor, show, edit, remove, suggestion, recall, remember, add, @"resume", done, verify, review };
pub const SuggestionAction = enum { new, send, list, edit, history, review, request, reply, accept, dismiss, withdraw };
pub const ProjectAction = enum { upgrade, fork, list, discover, prefer, forget, connections, connect, disconnect, scope, acceptance };

const aliases = [_]struct { Str, Str }{
    .{ "-a", "--all" },     .{ "-e", "--edit" },  .{ "-f", "--file" },    .{ "-h", "--help" },
    .{ "-m", "--message" }, .{ "-n", "--limit" }, .{ "-r", "--reverse" }, .{ "-t", "--type" },
};

pub fn expandAlias(arg: Str) Str {
    if (arg.len == 2 and arg[0] == '-') {
        for (aliases) |alias| if (mem.eql(u8, arg, alias[0])) return alias[1];
    }
    return arg;
}

const width_limit = 88;
const spaces: [width_limit]u8 = @splat(' ');
const Option = struct { Str, Str };
const Page = struct { full: Str, compact: Str };

fn optionLabel(comptime syntax: Str) Str {
    const name = syntax[0 .. mem.findScalar(u8, syntax, ' ') orelse syntax.len];
    for (aliases) |alias| if (mem.eql(u8, name, alias[1])) return alias[0] ++ ", " ++ syntax;
    return "    " ++ syntax;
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

const global_options = optionList(&.{
    .{ "--root DIR", "Use this directory as the project root" },
    .{ "--json", "Print the result as JSON" },
    .{ "--help", "Show help for this command" },
    .{ "--", "Treat the remaining arguments as literal values" },
});
const menu_options = "\nGlobal options:\n" ++ global_options ++ "      --version   Print the installed version\n";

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
    proposal,

    fn flags(set: Shared) []const Option {
        return switch (set) {
            .creation => &creation,
            .verification => &verification,
            .proposal => &submission,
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
        break :blk .{
            .compact = compact(usage, short),
            .full = summary ++ "\n\nUsage:\n  lorebin " ++ usage ++ " [flags]\n\n" ++
                flags ++ (if (details.len == 0) "" else details ++ "\n\n") ++ "Global options:\n" ++ global_options,
        };
    };
}

const Entry = struct { Command, Str };
const groups = [_]struct { Str, []const Entry }{
    .{ "Memory", &.{
        .{ .recall, "Find local evidence by text, file, line or subject" },
        .{ .remember, "Save an observation, finding, decision or constraint" },
        .{ .resolve, "Choose the applicable decision for a subject" },
        .{ .explain, "Trace a record's evidence or see what depends on it" },
        .{ .show, "Read a record, suggestion or project summary" },
        .{ .verify, "Inspect checks, find stale records or save a new check" },
        .{ .review, "Compare Git changes or a commit with project memory" },
    } },
    .{ "Work", &.{
        .{ .add, "Open a task or action item" },
        .{ .@"resume", "List unfinished work or pick up an investigation" },
        .{ .done, "Close work and optionally record its resolution" },
    } },
    .{ "Project", &.{
        .{ .init, "Initialize a project" },
        .{ .project, "Manage projects, checkouts and connections" },
        .{ .skill, "Manage the Lorebin skill for coding agents" },
    } },
    .{ "Records", &.{
        .{ .list, "Browse records, the inbox or the outbox" },
        .{ .edit, "Update a record" },
        .{ .remove, "Delete an unreferenced local record" },
        .{ .suggestion, "Manage incoming and outgoing suggestions" },
    } },
    .{ "Discovery", &.{
        .{ .search, "Search across projects or find similar records" },
        .{ .ref, "Find an ID in records and source files" },
    } },
    .{ "Maintenance", &.{
        .{ .sync, "Update this checkout's SQLite index from Markdown" },
        .{ .doctor, "Check links, decision conflicts and task handoffs" },
        .{ .query, "Run read-only SQL on this checkout's index" },
    } },
    .{ "Help", &.{
        .{ .help, "Show help for a command" },
        .{ .version, "Print the installed version" },
    } },
};

pub const overview = blk: {
    var text: Str =
        \\Lorebin keeps engineering memory in your project across agents and sessions.
        \\
        \\Usage:
        \\  lorebin <command> [arguments] [options]
        \\
    ;
    for (groups) |group| {
        text = text ++ "\n" ++ group[0] ++ ":\n";
        for (group[1]) |entry| {
            const name = @tagName(entry[0]);
            text = text ++ "  " ++ name ++ spaces[0 .. 16 - name.len] ++ entry[1] ++ "\n";
        }
    }
    break :blk text ++ menu_options ++
        \\
        \\Run 'lorebin help --all' for all options or 'lorebin help <command>' for examples.
        \\
    ;
};

fn actions(comptime T: type, comptime describe: fn (T) Page) Str {
    var text: Str = "";
    for (std.enums.values(T)) |action| text = text ++ describe(action).compact;
    return text;
}

fn choices(comptime T: type, comptime separator: Str) Str {
    var text: Str = "";
    for (std.enums.values(T), 0..) |value, i| text = text ++ (if (i == 0) "" else separator) ++ @tagName(value);
    return text;
}

pub const all = blk: {
    @setEvalBranchQuota(500000);
    var text: Str = "Usage: lorebin <command> [arguments] [options]\n";
    for (groups) |group| {
        text = text ++ "\n" ++ group[0] ++ ":\n";
        for (group[1]) |entry| {
            const cmd = entry[0];
            text = text ++ switch (cmd) {
                .project => "  project\n" ++ actions(ProjectAction, projectAction),
                .skill => actions(skill.Action, skillAction) ++ skill_show.compact,
                .suggestion => actions(SuggestionAction, suggestionAction),
                .search => command(cmd).compact ++ similar.compact,
                .verify => command(cmd).compact ++ stale.compact,
                else => command(cmd).compact,
            };
        }
    }
    text = text ++ "\nShared options:\n";
    for (std.enums.values(Shared)) |set| text = text ++ compact(@tagName(set) ++ ":", set.flags());
    text = text ++ "\nValues:\n  TYPE    " ++ choices(Record.Kind, " | ") ++ " (use add for work)\n" ++
        "  STATE   open | closed (work) or " ++ choices(Record.model.SuggestionState.Status, " | ") ++ "\n" ++
        "  AGENT   " ++ choices(skill.Agent, " | ") ++ "\n" ++ menu_options ++ "\nShort options:\n";
    for (aliases, 0..) |alias, i| {
        const label = alias[0] ++ " " ++ alias[1];
        text = text ++ (if (i % 4 == 0) "  " else "") ++ label ++
            (if (i % 4 == 3 or i + 1 == aliases.len) "\n" else spaces[0 .. 17 - label.len]);
    }
    break :blk text;
};

test "the menu lists every command and alias once" {
    inline for (std.enums.values(Command)) |cmd| {
        try std.testing.expectEqual(1, mem.count(u8, overview, "  " ++ @tagName(cmd) ++ "  "));
        try std.testing.expect(mem.find(u8, all, "  " ++ @tagName(cmd)) != null);
    }
}

test "the compact reference covers every action and wraps at option boundaries" {
    inline for (.{ .{ "project", ProjectAction }, .{ "suggestion", SuggestionAction }, .{ "skill", skill.Action } }) |group| {
        inline for (std.enums.values(group[1])) |action| {
            const prefix = "\n  " ++ group[0] ++ " " ++ @tagName(action);
            const count = mem.count(u8, all, prefix ++ " ") + mem.count(u8, all, prefix ++ "\n");
            try std.testing.expectEqual(1, count);
        }
    }
    var lines = mem.splitScalar(u8, all, '\n');
    while (lines.next()) |line| try std.testing.expect(line.len <= width_limit);
}

const versions = [_]Option{
    .{ "--tool NAME=VERSION ...", "Compare tool versions" },
    .{ "--dependency NAME=VERSION ...", "Compare dependency versions" },
};
const verification = [_]Option{
    .{ "--verified YYYY-MM-DD|now", "Record a date or the current UTC time and platform" },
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
    .{ "--subject PATH", "Group records by dotted name such as sender.batch" },
    .{ "--when KEY=VALUE ...", "Restrict applicability" },
    .{ "--scope TEXT", "Describe when this applies" },
    .{ "--recheck TEXT", "Say when to retest or reconsider a decision" },
};
const knowledge = [_]Option{
    .{ "--value TEXT", "Set a decision value or constraint rule" },
    .{ "--command TEXT", "Record a command without running it" },
    .{ "--metric KEY=NUM ...", "Record numeric measurements" },
    .{ "--evidence TEXT", "Give supporting evidence for a finding" },
    .{ "--rationale TEXT", "Explain a decision" },
};
const local = [_]Option{
    .{ "--tag TAG", "Add a label (repeatable)" },
    .{ "--file PATH", "Associate a project-relative file (repeatable)" },
    .{ "--check", "Exit 4 without saving on a likely duplicate" },
};
const links = [_]Option{
    .{ "--based-on ID", "Cite a reason for this record" },
    .{ "--constrained-by ID", "Link a constraint" },
    .{ "--contradicts ID", "Link a competing claim" },
    .{ "--derived-from ID", "Link the original record" },
    .{ "--supports ID", "Connect evidence to a claim" },
    .{ "--informs ID", "Connect a finding to a decision" },
    .{ "--produces ID", "Connect work to an outcome" },
};
const decisions = [_]Option{
    .{ "--overrides ID", "Override a broader decision on this subject" },
    .{ "--supersedes ID", "Replace a record of the same kind (repeatable)" },
};
const work = [_]Option{
    .{ "--next TEXT", "Leave a concrete next step" },
    .{ "--depends-on ID", "Name a prerequisite (repeatable)" },
};
const creation = body ++ local ++ applicability ++ [_]Option{
    .{ "--slug NAME", "Choose a unique lowercase name" },
    .{ "--suggest [--resubmit]", "Submit to this project's inbox for review" },
    .{ "--source ID", "Link supporting evidence" },
} ++ links ++ [_]Option{.{ "--origin REF", "Cite a record in another project" }};

const creation_details =
    \\Use -e or --edit to write the body in VISUAL or EDITOR. Links are
    \\repeatable except --origin. With --suggest, cite at most one --source.
    \\Use 'suggestion edit' to name the proposal or --resubmit to propose
    \\a dismissed item again. Only saved records take --origin or verification.
    \\
++ "\n" ++ verification_details;

const labels = [_]Option{
    .{ "--slug NAME | --remove-slug", "Assign, rename or remove a slug" },
    .{ "--add-tag TAG", "Add a tag (repeatable)" },
    .{ "--remove-tag TAG", "Remove a tag (repeatable)" },
};
const edit_links = blk: {
    var options: []const Option = &.{};
    for (std.enums.values(Record.Relation)) |relation| {
        if (relation == .ORIGIN) continue;
        const name = relation.name(.edit);
        options = options ++ [_]Option{ .{ "--add-" ++ name ++ " ID", "" }, .{ "--remove-" ++ name ++ " ID", "" } };
    }
    break :blk options[0..options.len].*;
};

pub fn projectAction(action: ProjectAction) Page {
    return switch (action) {
        .upgrade => page("Assign a project ID if missing.", "project upgrade", &.{},
            \\Commit .lorebin/id so other checkouts share this identity.
            \\Projects with date-based record IDs need a separate migration first.
        ),
        .fork => page("Give this checkout a new project ID.", "project fork", &.{}, "The previous ID is saved in .lorebin/forked-from."),
        .list => page("List registered checkouts, project IDs and local slugs.", "project list", &.{},
            \\If projects share a directory name, their slugs include the parent directory,
            \\as in develop-zenv. Use the full project ID if no slug is shown.
        ),
        .discover => page("Register checkouts below a directory.", "project discover DIR", &.{}, "Use 'lorebin project list' to inspect the registry."),
        .prefer => page("Choose a checkout for external reads.", "project prefer DIR", &.{}, "The current checkout still takes precedence for its own project."),
        .forget => page("Remove a checkout from the local registry.", "project forget DIR", &.{}, "Files in the checkout are preserved."),
        .connections => page("List suggested and enabled projects.", "project connections", &.{}, "Use 'lorebin project connect PROJECT' to enable a connection."),
        .connect => page("Enable a direct connection from this checkout.", "project connect PROJECT", &.{}, "Use a slug or full project ID from 'lorebin project list'."),
        .disconnect => page("Disable a direct connection from this checkout.", "project disconnect PROJECT", &.{}, "Use a slug or full project ID from 'lorebin project connections'."),
        .scope => page("Show or change the default search scope.", "project scope [local|connected]", &.{},
            \\The connected setting includes enabled direct connections.
            \\With local, 'search' checks this checkout and 'search --similar' checks
            \\this project's worktrees.
        ),
        .acceptance => page("Show or change the acceptance policy.", "project acceptance [agent|manual|disabled]", &.{}, "This setting applies to the current checkout."),
    };
}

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
    \\The default is --connected. With 'project scope local'
    \\it is --worktrees. With --id PROJECT/ID it is the external checkout.
    \\Each other project contributes one checkout. Only this project's inbox
    \\is included, and only when this project is in scope.
    \\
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

    pub fn help(view: ShowView) Page {
        return switch (view) {
            .brief => page("Show a short record or suggestion summary.", ShowView.brief.usage(), &.{}, "Include warnings and the next step when available."),
            .full => page("Read a complete record or suggestion.", ShowView.full.usage(), &.{}, "Include the record revision or visible suggestion evidence.\nWith --json, .result.checks lists recorded conditions when present."),
        };
    }
};

pub const stale = page("List local records with changed verification conditions.", "verify --stale", &(versions ++ [_]Option{
    .{ "--since REV", "Require an input that differs from REV" },
    .{ "--limit N", "Return at most N records (default all)" },
}),
    \\Each record keeps its own baseline. The revision filter includes local
    \\edits and excludes version-only changes. Omit the record ID.
    \\Missing versions are unknown. Dates and file times are approximate.
    \\Run 'lorebin sync' after editing Markdown outside Lorebin.
    \\
    \\  lorebin verify --stale --since HEAD
);

const submission = [_]Option{
    .{ "--type TYPE", "Choose work, finding, observation, decision or constraint" },
    .{ "--next TEXT", "Give a next step for work" },
    .{ "--resubmit", "Submit a dismissed suggestion again" },
} ++ knowledge ++ applicability;

pub fn suggestionAction(action: SuggestionAction) Page {
    const defaults =
        \\The default is work. A metric or command implies observation.
        \\Identical submissions return the pending ID or the existing outcome.
    ;
    const reviewer = Option{ "--reviewer NAME", "Identify the reviewer" };
    const message = [_]Option{ reviewer, .{ "--section NAME", "Name the section (default Evidence)" } };
    return switch (action) {
        .new => sharedPage(&.{.proposal}, "Propose a record for review in this project.", "suggestion new TITLE", &(body ++ local ++
            [_]Option{ .{ "--source ID", "Cite one source record" }, .{ "--depends-on ID", "Name a work prerequisite" } } ++ links ++ decisions), defaults ++ "\nA body is optional. The source can also be PROJECT/ID."),
        .send => sharedPage(&.{.proposal}, "Send a suggestion to a directly connected project.", "suggestion send PROJECT TITLE --source ID (" ++ body_input ++ ")", &.{}, defaults ++ "\nProvide one local source and one body. Use a project slug or ID."),
        .list => page("List incoming and outgoing suggestions together, newest first.", "suggestion list", &.{
            .{ "--all | --status STATE", "Include completed items or select a status" },
            .{ "--type TYPE", "Select work, finding, observation, decision or constraint" },
            .{ "--tag TAG", "Match a submitted or local tag" },
            .{ "--file PATH", "Match an associated file" },
            .{ "--limit N", "Limit the combined results" },
            .{ "--reverse", "Show the oldest items first" },
        },
            \\By default, show pending and accepting inbox items and all sent items.
            \\Use 'list --inbox' or 'list --outbox' for one direction.
            \\From marks incoming suggestions and To marks sent ones. Local suggestions
            \\appear once. Read one with 'show ID'. The available statuses are
            \\pending, accepting, accepted, dismissed and withdrawn.
        ),
        .edit => page("Update local labels without changing the submission.", "suggestion edit ID", &labels, ""),
        .history => page("Read a suggestion's history, oldest first.", "suggestion history ID", &.{}, "Times are UTC when known. Inbox reviews stay private to the receiving project."),
        .review => page("Save a private review of a pending inbox suggestion.", "suggestion review ID (--message TEXT | --stdin)", &message, "The suggestion stays pending."),
        .request => page("Ask the sender for changes to a pending inbox suggestion.", "suggestion request ID (--message TEXT | --stdin)", &.{reviewer}, "The sender can read this request. The suggestion stays pending."),
        .reply => page("Send a follow-up to the recipient of a pending suggestion.", "suggestion reply ID (--message TEXT | --stdin)", &message, "The connection must be enabled. The suggestion stays pending."),
        .accept => page("Accept an inbox suggestion and print the local record ID.", "suggestion accept ID [--type TYPE] [--into RECORD (--preview | --revision HASH)]", &.{},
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
        .dismiss => page("Decline a pending inbox suggestion.", "suggestion dismiss ID", &.{.{ "--message TEXT", "Explain the decision to the sender" }}, ""),
        .withdraw => page("Retract a pending suggestion you sent.", "suggestion withdraw ID", &.{.{ "--message TEXT", "Explain the withdrawal to the recipient" }}, ""),
    };
}

pub fn command(cmd: Command) Page {
    return switch (cmd) {
        .help => page("Show the command menu or help for a specific command.", "help [--all | COMMAND [SUBCOMMAND]]", &.{},
            \\Examples:
            \\  lorebin help
            \\  lorebin help --all
            \\  lorebin help recall
            \\  lorebin help list
            \\  lorebin help verify --stale
            \\  lorebin help suggestion list
            \\  lorebin skill setup --help
        ),
        .version, .@"--version" => page("Print the installed version.", "version", &.{}, "Alias: lorebin --version"),
        .resolve => page("Resolve one subject using explicit conditions and overrides.", "resolve SUBJECT [--when KEY=VALUE ... | --KEY VALUE]", &versions,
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
        .explain => page("Trace the local reasons behind a record.", "explain ID [--reverse] [--depth N] [--limit N] [--when KEY=VALUE ...]", &versions,
            \\Follow supporting records and earlier decisions. Use --reverse to
            \\find affected work and choices. Cycles are visited once. Default
            \\depth is 5, with at most 30 records. Supply --when KEY=VALUE for scope.
            \\Use --tool NAME=VERSION or --dependency NAME=VERSION to compare checks.
            \\  lorebin explain retry-policy --reverse
        ),
        .recall => page("Recall evidence and decisions. Lookups are local by default.", "recall [QUERY]", &([_]Option{
            .{ "--connected", "Include leads from enabled direct connections (text only)" },
            .{ "--file PATH | --line PATH:LINE | --subject PATH", "" },
            .{ "--when KEY=VALUE ...", "Supply subject conditions" },
            .{ "--brief", "Keep one main passage and shorten numeric observations" },
            .{ "--limit N", "Limit records (10 for subjects, otherwise 3)" },
            .{ "--max-bytes N", "Share N bytes across passages (default 2400)" },
        } ++ versions),
            \\A matching dotted subject takes precedence over plain text. Use
            \\--subject to select a parent and its descendants without text fallback.
            \\Decisions on the exact subject are resolved before the result limit.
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
            \\Use 'verify ID' for all conditions. Run 'sync' after external edits.
            \\
            \\Examples:
            \\  lorebin recall sender.batch_size --when driver=2
            \\  lorebin recall --brief "Why did sendPacket fail in src/net.zig:24?"
            \\  lorebin recall --brief --file src/index.zig --dependency sqlite=3
            \\  lorebin recall --line src/net.zig:24
        ),
        .remember => sharedPage(&.{ .creation, .verification }, "Save reusable project knowledge and print its ID.", "remember TITLE", &([_]Option{
            .{ "--type TYPE", "Choose finding, observation, decision or constraint" },
        } ++ knowledge ++ decisions), creation_details ++ "\n\n" ++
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
        .add => sharedPage(&.{ .creation, .verification }, "Create open work and print its ID.", "add TITLE", &work, creation_details ++ "\n\n" ++
            \\Use 'remember' for findings, observations, constraints and decisions.
            \\
            \\Examples:
            \\  lorebin add "Check the retry limit" --suggest
            \\  lorebin add "Fix the retry logic" --slug retry-fix
            \\  lorebin add "Update documentation" --depends-on retry-fix
        ),
        .done => sharedPage(&.{.verification}, "Close open work by ID, short ID or slug.", "done ID", &.{
            .{ body_input, "Append a resolution" },
            .{ "--revision HASH", "Reject stale edits" },
        },
            \\Use -e or --edit to write the resolution in VISUAL or EDITOR.
            \\Removes Next step sections and their subsections, retains prior
            \\resolutions and prints the closed record's ID. Reopen with
            \\'lorebin edit ID --reopen'.
            \\
        ++ "\n" ++ verification_details ++ "\n\n" ++
            \\  lorebin done retry-fix -m "Fixed exponential backoff calculation"
        ),
        .@"resume" => page("List open investigations by last update or read a handoff.", "resume [ID]", &.{},
            \\Use an ID or slug to see attempts, progress, verification, blockers and
            \\the next step. Use 'show ID' to inspect completed work.
        ),
        .verify => page("Inspect recorded conditions or save a check you just ran.", "verify ID [--now [--input PATH ...] [--revision HASH]]", &.{
            .{ "--tool NAME=VERSION", "Compare or record a tool version" },
            .{ "--dependency NAME=VERSION", "Compare or record a dependency version" },
        },
            \\Inspection is read-only. Lorebin never runs a test for you. Use --now
            \\after a fresh check to record the current platform and Git state.
            \\Supply all project-relative inputs and versions again. Use --revision
            \\to reject a concurrent edit.
            \\Use 'verify --stale' to find changed conditions across this checkout.
            \\Run 'lorebin help verify --stale' for filters and examples.
        ),
        .review => page("Find evidence for Git changes or a commit.", "review [--diff | --staged | --commit COMMIT]", &.{
            .{ "--limit N", "Return at most N records (default 3)" },
            .{ "--max-bytes N", "Share N bytes across passages (default 2400)" },
            .{ "--tool NAME=VERSION", "Compare a tool version for local changes" },
            .{ "--dependency NAME=VERSION", "Compare a dependency for local changes" },
        },
            \\Review unstaged changes by default or use --staged for the index.
            \\Use --commit with HEAD or a unique local commit ID.
            \\A commit review shows its message, follows the task ID at the start
            \\of the subject and compares the commit with its first parent.
            \\Local reviews also check records tied to changed files. Untracked
            \\files and .lorebin are excluded. Check cited passages and skipped lines.
            \\Check change marks an exact name near an edit in a file associated
            \\with the record. Check the original assumption against the new code.
            \\
            \\  lorebin review
            \\  lorebin review --staged
            \\  lorebin review --commit HEAD
        ),
        .suggestion => page("Manage suggestions for this project.", "suggestion <action> [arguments]", &.{},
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
        .init => page("Create .lorebin/ with a project ID and preserve existing records.", "init", &.{}, "Use 'lorebin project upgrade' to add an ID to an existing project."),
        .project => page("Manage project IDs, checkouts and connections.", "project [command]", &.{},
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
        .list => page("List current records by default, newest first.", "list", &.{
            .{ "--inbox | --outbox", "Show received or sent suggestions" },
            .{ "--all | --status STATE | --ready", "Include history, filter status or show ready work" },
            .{ "--type TYPE", "Select work, observation, finding, decision or constraint" },
            .{ "--tag TAG", "Match a tag" },
            .{ "--file PATH", "Match an associated file" },
            .{ "--limit N", "Return at most N items after sorting" },
            .{ "--updated", "Sort records by their last update and show the time" },
            .{ "--reverse", "Show the oldest items first" },
        },
            \\Choose --inbox or --outbox to see pending and accepting suggestions.
            \\Decision proposals show their subject, conditions and proposed value.
            \\Check the active choice with 'resolve SUBJECT' for each context.
            \\Filter either view with --type, --file or --tag. Add --all for history
            \\or --status pending, accepting, accepted, dismissed or withdrawn.
            \\Use --status open or closed for work. Use --ready for open work with
            \\all dependencies closed. Use --updated for recorded items.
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
        .show => page("Summarize a record, suggestion or project.", "show ID [--brief | --full]", &.{},
            \\Use --brief for a short summary or --full for the complete item.
            \\Use an ID, unique prefix or slug. Local records and suggestions take
            \\priority over projects. Use PROJECT/ID or PROJECT/SLUG for a registered
            \\project's records. A project ID alone shows the checkout.
            \\For a superseded record, .result.superseded_by lists replacements in
            \\JSON. An empty list means no replacements and null means the check failed.
            \\Use 'search --similar --id ID' for related work. Read suggestion reviews
            \\with 'suggestion history ID'.
        ),
        .remove => page("Permanently delete a record from this checkout.", "remove ID", &.{
            .{ "--dry-run", "Show what would be removed and any blockers" },
            .{ "--revision HASH", "Require the revision from the preview or show --json" },
        },
            \\Use a full ID, a unique prefix or a slug. Use --root DIR to select a checkout.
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
        .edit => sharedPage(&.{.verification}, "Update a local record by ID, short ID or slug.", "edit ID", &(labels ++ [_]Option{
            .{ "--title TITLE", "Change the title" },
            .{ "--reopen", "Reopen closed work" },
            .{ "--revision HASH", "Reject stale edits" },
            .{ "--append SECTION | --replace SECTION", "Choose a section to write" },
            .{ "--message TEXT | --stdin", "Supply text for --append or --replace" },
            .{ "--clear SECTION", "Remove the section and its subsections" },
            .{ "--subject PATH | --remove-subject", "" },
            .{ "--when KEY=VALUE | --remove-when KEY", "" },
            .{ "--value TEXT | --remove-value", "" },
            .{ "--command TEXT | --remove-command", "" },
            .{ "--metric KEY=NUM | --remove-metric KEY", "" },
            .{ "--add-file PATH", "" },
            .{ "--remove-file PATH", "" },
        } ++ edit_links), verification_details ++ "\n\n" ++
            \\Conditions and metrics are updated by name.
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
        .sync => page("Update this checkout's SQLite index from Markdown.", "sync [ID ...]", &.{},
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
            .{ "--brief | --max-bytes N", "Print titles or set the passage budget (default 8000)" },
            .{ "--type TYPE", "Filter by work, observation, finding, decision or constraint" },
            .{ "--status STATE", "Filter by open or closed work items" },
            .{ "--tag TAG", "Match a tag" },
            .{ "--limit N", "Return at most N matching records" },
            .{ "--file PATH", "Match a project-relative path in a record's FILES" },
        },
            \\Supply a query, a file or both. Use 'search --similar' to find related
            \\titles and suggestions by title or ID. See 'lorebin help search --similar'.
            \\With --brief, external IDs include the project. Use --limit to change
            \\the record count (default 5 with --brief).
            \\A Spelling notice identifies a corrected word. With --brief it goes
            \\to stderr. JSON includes .result.correction. Across projects, only
            \\single-word queries can use a spelling correction.
            \\A match on a superseded record leads to its current replacements.
            \\Use 'list --all' and 'show ID' to inspect earlier records.
            \\Use --local for this checkout, --connected for enabled connections
            \\up to --depth hops (default 1) or --global for all registered projects.
            \\Repeat --project to select projects by slug or ID. Without a scope,
            \\Lorebin uses 'project scope' (default connected).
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
        .ref => page("Find references in the current checkout's records and source files.", "ref ID", &.{},
            \\Use a full ID, a unique ID prefix or a slug.
            \\Use PROJECT/ID or PROJECT/SLUG to find qualified mentions.
            \\PROJECT can be a slug or full project ID from 'lorebin project list'.
            \\Lorebin checks that the target exists in the selected checkout.
        ),
        .doctor => page("Check links, decision conflicts and task handoffs.", "doctor", &.{},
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
        .skill => page("Manage the Lorebin skill for coding agents.", "skill [command]", &.{},
            \\Commands:
            \\  setup   Install or upgrade the skill for detected or selected agents
            \\  status  Check installed skill files
            \\  remove  Remove skill files installed by Lorebin
            \\  show    Print the complete agent guide
            \\
            \\Run 'lorebin help skill [command]' for details.
        ),
    };
}

pub const skill_show = page("Print the complete agent guide as Markdown.", "skill show", &.{},
    \\Read the guide bundled with this executable without installing the skill
    \\or opening a project. The output omits the YAML header.
);

const agent_options = [_]Option{
    .{ "--agent AGENT", "Select an agent (repeatable)" },
    .{ "--project", "Use the project directory (required with --root)" },
};
const agents = "Agents: " ++ choices(skill.Agent, ", ");
const dry_run = Option{ "--dry-run", "Preview changes without writing files" };

pub fn skillAction(action: skill.Action) Page {
    return switch (action) {
        .setup => page("Install or upgrade the skill for detected or selected agents.", "skill setup", &(agent_options ++ .{
            dry_run, Option{ "--force", "Replace an edited or unrecognized file" },
        }), agents ++ "\n\nSetup writes the complete guide to SKILL.md. Run setup again after\nupdating Lorebin to refresh unchanged installations."),
        .status => page("Check installed skill files for all or selected agents.", "skill status", &agent_options, agents ++
            "\n\nStates:\n" ++
            \\  current    Matches this version's installed skill
            \\  outdated   Matches an older installation that setup can upgrade
            \\  missing    No skill file exists
            \\  unmanaged  The file was edited or is unrecognized
            \\  unsafe     Lorebin cannot safely install or remove the file here
        ),
        .remove => page("Remove unchanged skill files installed by Lorebin.", "skill remove", &(agent_options ++ .{dry_run}), agents),
    };
}

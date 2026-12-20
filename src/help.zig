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
const Page = struct { summary: Str, full: Str, compact: Str };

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
    .{ "--quiet", "Print only IDs for lists, records and work" },
    .{ "--agent NAME", "Choose a local worker identity" },
    .{ "--request-id KEY", "Retry a coordinated write with the same key" },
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
            .summary = summary,
            .compact = compact(usage, short),
            .full = summary ++ "\n\nUsage:\n  lorebin " ++ usage ++ " [flags]\n\n" ++
                flags ++ (if (details.len == 0) "" else details ++ "\n\n") ++ "Global options:\n" ++ global_options,
        };
    };
}

pub const overview =
    \\Lorebin keeps project knowledge and coordinates work across agents.
    \\
    \\Usage:
    \\  lorebin <command> [arguments] [options]
    \\
    \\Everyday commands:
    \\  add             Propose work or another record for review
    \\  remember        Save an observation, finding, constraint or decision
    \\  recall          Find relevant evidence and decisions
    \\  search          Search across projects or find similar records
    \\  list            Browse work, proposals, drafts and records
    \\  show            Read a record, proposal, claim or draft
    \\  edit            Open a record or pending local proposal in your editor
    \\  resolve         Choose the applicable decision for a subject
    \\  explain         Trace evidence and dependencies
    \\  status          See open work and active claims
    \\
    \\Work and records:
    \\  work            Add, list, claim, report and finish tasks
    \\  proposal        Review the inbox or track sent proposals
    \\  draft           Manage private changes before submitting them
    \\  record          List, edit, verify and remove records or read history
    \\
    \\Projects:
    \\  init            Initialize a local project
    \\  project         Manage checkouts, connections and sharing
    \\  policy          Manage permissions, checks and acceptance
    \\  serve           Share this project through an optional service
    \\  sync            Refresh shared records and the search index
    \\
    \\Tools:
    \\  doctor          Check links and report conflicts
    \\  review          Compare Git changes against project memory
    \\  ref             Find references in records and source files
    \\  query           Run read-only SQL on the local index
    \\  skill           Manage agent instructions
    \\  completion      Generate bash, zsh or fish completion
    \\  help            Show command help
    \\  version         Print the installed version
    \\
    \\Examples:
    \\  lorebin add "Check the import time"
    \\  lorebin work add "Investigate slow imports"
    \\  lorebin work list --ready
    \\  lorebin recall "import benchmarks"
    \\
++ menu_options ++ "\nRun 'lorebin help --all' for all options or 'lorebin <command> --help' for examples.\n";

const choices = commands.choices;

pub fn menu(comptime name: Str, comptime Actions: type) Str {
    return comptime blk: {
        @setEvalBranchQuota(150000);
        var text: Str = "Usage:\n  lorebin " ++ name ++ " <command> [flags]\n\nCommands:\n";
        for (std.enums.values(Actions)) |action| {
            const cmd = @unionInit(Command, name, action);
            const label = @tagName(action);
            text = text ++ "  " ++ label ++ spaces[0 .. 13 - label.len] ++ command(cmd).summary ++ "\n";
        }
        break :blk text ++ "\nRun 'lorebin " ++ name ++ " <command> --help' for details.\n";
    };
}

pub const all = blk: {
    @setEvalBranchQuota(500000);
    var text: Str = "Usage: lorebin <command> [arguments] [options]\n";
    for (std.enums.values(commands.Name)) |tag| {
        const name = @tagName(tag);
        const Action = @FieldType(Command, name);
        if (Action != void) {
            text = text ++ if (tag == .work) "\nWork and records:\n" else "\n";
            for (std.enums.values(Action)) |action| {
                const cmd = @unionInit(Command, name, action);
                text = text ++ command(cmd).compact;
                if (cmd == .record and cmd.record == .verify) text = text ++ stale.compact;
            }
        } else {
            const cmd = @unionInit(Command, name, {});
            text = text ++ switch (cmd) {
                .add => "\nEveryday commands:\n",
                .init => "\nProjects:\n",
                .doctor => "\nTools:\n",
                else => "",
            };
            if (cmd == .skill) {
                for (std.enums.values(skill.Action)) |a| text = text ++ skillAction(a).compact;
                text = text ++ skill_show.compact ++ skill_hook.compact;
            } else {
                text = text ++ command(cmd).compact;
                if (cmd == .search) text = text ++ similar.compact;
            }
        }
    }
    text = text ++ "\nShared options:\n";
    for (std.enums.values(Shared)) |set| text = text ++ compact(@tagName(set) ++ ":", set.flags());
    text = text ++ "\nValues:\n  TYPE    " ++ choices(Record.Kind, " | ") ++ "\n" ++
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
    inline for (std.enums.values(commands.Name)) |name_| {
        const name = @tagName(name_);
        try std.testing.expectEqual(1, mem.count(u8, overview, "  " ++ name ++ "  "));
        try std.testing.expect(mem.find(u8, all, "  " ++ name) != null);
    }
}

test "the compact reference covers every action and wraps at option boundaries" {
    inline for (std.enums.values(commands.Name)) |tag| {
        const name = @tagName(tag);
        const Action = @FieldType(Command, name);
        if (Action == void) continue;
        inline for (std.enums.values(Action)) |action| {
            const cmd = @unionInit(Command, name, action);
            const description = command(cmd);
            try std.testing.expectEqual(1, mem.count(u8, all, description.compact));
            try std.testing.expect(mem.find(u8, description.full, "  lorebin " ++ name ++ " " ++ @tagName(action)) != null);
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
const observation = [_]Option{
    .{ "--unit NAME", "Measurement unit, such as utc_ms or utc_s" },
    .{ "--producer NAME --run ID [--event ID]", "Identify an observation" },
};
const work_requirements = [_]Option{
    .{ "--require-check", "Require a passing report from the current attempt" },
    .{ "--depends-on ID", "Name a prerequisite (repeatable)" },
};
const work = work_requirements ++ [_]Option{.{ "--next TEXT", "Leave a concrete next step" }};
const creation = body ++ local ++ applicability ++ [_]Option{
    .{ "--draft", "Save privately until submission" },
    .{ "--slug NAME", "Choose a unique lowercase name" },
    .{ "--propose [--resubmit]", "Submit to this project's inbox for review" },
    .{ "--source ID[@HASH]", "Cite evidence at an optional exact revision" },
    .{ "--source-revision HASH", "Pin the first source to its current revision" },
} ++ links ++ [_]Option{.{ "--origin REF", "Cite a record in another project" }};

const creation_details =
    \\Use -e or --edit to write the body in VISUAL or EDITOR. Links are
    \\repeatable except --origin. With --propose, cite at most one --source.
    \\Use 'proposal edit' to name the proposal or --resubmit to propose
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

fn projectAction(action: commands.Project) Page {
    return switch (action) {
        .show => page("Describe this checkout.", "project show", &.{}, ""),
        .join => page("Join a shared project from an empty or matching checkout.", "project join URL|unix:PATH", &.{}, "Set LOREBIN_TOKEN before joining. Use HTTPS or an SSH tunnel to reach a remote host.\nUse unix:PATH to join through a Unix socket on this machine.\n\nExamples:\n  lorebin project join http://127.0.0.1:7474\n  lorebin project join unix:/tmp/lorebin.sock"),
        .leave => page("Detach from the service and keep private drafts.", "project leave", &.{}, ""),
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
    };
}

pub const similar = page("Find related records and inbox proposals.", "search --similar (TITLE [--file PATH ...] [--type TYPE] | --id ID)", &.{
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
            .brief => page("Show a short record or proposal summary.", ShowView.brief.usage(), &.{}, "Include warnings and the next step when available."),
            .full => page("Read a complete record or proposal.", ShowView.full.usage(), &.{}, "Include the record revision or visible proposal evidence.\nWith --json, .result.checks lists recorded conditions when present."),
        };
    }
};

pub const stale = page("List local records with changed verification conditions.", "record verify --stale", &(versions ++ [_]Option{
    .{ "--since REV", "Require an input that differs from REV" },
    .{ "--limit N", "Return at most N records (default all)" },
}),
    \\Each record keeps its own baseline. The revision filter includes local
    \\edits and excludes version-only changes. Omit the record ID.
    \\Missing versions are unknown. Dates and file times are approximate.
    \\Run 'lorebin sync' after editing Markdown outside Lorebin.
    \\
    \\  lorebin record verify --stale --since HEAD
);

const submission = [_]Option{
    .{ "--type TYPE", "Choose work, finding, observation, decision or constraint" },
    .{ "--next TEXT", "Give a next step for work" },
    .{ "--resubmit", "Submit a dismissed proposal again" },
} ++ knowledge ++ applicability;

fn proposalAction(action: commands.Proposal) Page {
    const defaults =
        \\The default is work. A metric or command implies observation.
        \\Identical submissions return the pending ID or the existing outcome.
    ;
    const reviewer = Option{ "--reviewer NAME", "Identify the reviewer" };
    const message = [_]Option{ reviewer, .{ "--section NAME", "Name the section (default Evidence)" } };
    return switch (action) {
        .process => page("Apply delegated acceptance rules.", "proposal process [--dry-run]", &.{}, "Automatic acceptance covers work and observations. Decisions require separate approval.\n\nExample:\n  lorebin proposal process --dry-run"),
        .send => sharedPage(&.{.proposal}, "Send a proposal to a directly connected project.", "proposal send PROJECT TITLE --source ID (" ++ body_input ++ ")", &.{}, defaults ++ "\nProvide one local source and one body. Use a project slug or ID."),
        .list => page("List incoming proposals, newest first.", "proposal list", &.{
            .{ "--sent | --both", "Show sent proposals or both directions" },
            .{ "--all | --status STATE", "Include completed items or select a status" },
            .{ "--type TYPE", "Select work, finding, observation, decision or constraint" },
            .{ "--tag TAG", "Match a submitted or local tag" },
            .{ "--file PATH", "Match an associated file" },
            .{ "--limit N", "Limit the combined results" },
            .{ "--reverse", "Show the oldest items first" },
        },
            \\From marks incoming proposals and To marks sent ones. Local proposals
            \\appear once. Read one with 'show ID'. The available statuses are
            \\pending, accepting, accepted, dismissed and withdrawn.
        ),
        .edit => page("Edit a pending local proposal or update its labels.", "proposal edit ID", &([_]Option{
            .{ "--title TITLE", "Change the title" },
            .{ "--message TEXT | --stdin", "Replace the entire Markdown body" },
        } ++ labels),
            \\In a standalone project, use 'lorebin edit ID' to open the title and
            \\body of a pending local proposal in your editor. 'proposal edit ID'
            \\without flags does the same.
            \\Changes keep the same ID and appear in 'proposal history ID'.
            \\
            \\You can also change local labels on completed proposals and
            \\proposals sent between projects.
            \\
            \\Examples:
            \\  lorebin edit ID
            \\  lorebin proposal edit ID --title "Check the retry limit"
        ),
        .history => page("Read a proposal's history, oldest first.", "proposal history ID", &.{}, "Times are UTC when known. Inbox reviews stay private to the receiving project."),
        .review => page("Save a private review of a pending inbox proposal.", "proposal review ID (--message TEXT | --stdin)", &message, "The proposal stays pending."),
        .request => page("Ask the sender for changes to a pending inbox proposal.", "proposal request ID (--message TEXT | --stdin)", &.{reviewer}, "The sender can read this request. The proposal stays pending."),
        .reply => page("Send a follow-up to the recipient of a pending proposal.", "proposal reply ID (--message TEXT | --stdin)", &message, "The connection must be enabled. The proposal stays pending."),
        .accept => page("Accept an inbox proposal and print the local record ID.", "proposal accept ID [--type TYPE] [--into RECORD (--preview | --revision HASH)]", &.{},
            \\Check 'search --similar --id ID' and 'policy show' first. Agents need
            \\explicit approval in manual mode. Private reviews stay in the inbox.
            \\
            \\  -t, --type TYPE                Require the reviewed proposal type
            \\  --into RECORD --preview        Preview a standalone merge into work or a finding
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
        .dismiss => page("Decline a pending inbox proposal.", "proposal dismiss ID", &.{.{ "--message TEXT", "Explain the decision to the sender" }}, ""),
        .withdraw => page("Retract a pending proposal you sent.", "proposal withdraw ID", &.{.{ "--message TEXT", "Explain the withdrawal to the recipient" }}, ""),
    };
}

fn workAction(action: commands.Work) Page {
    return switch (action) {
        .add => sharedPage(&.{ .creation, .verification }, "Create open work and print its ID.", "work add TITLE", &work, creation_details ++ "\n\n" ++
            \\Use 'lorebin add TITLE' to propose a task for review.
            \\Use 'remember' for findings, observations, constraints and decisions.
            \\
            \\Examples:
            \\  lorebin work add "Check the retry limit" --propose
            \\  lorebin work add "Fix the retry logic" --slug retry-fix
            \\  lorebin work add "Update documentation" --depends-on retry-fix
        ),
        .inspect => page("Read an open task and its handoff.", "work inspect ID", &.{},
            \\Use an ID or slug to see attempts, progress, verification, blockers and
            \\the next step. Use 'show ID' to inspect completed work.
        ),
        .list => page("List open tasks and active claims.", "work list [--ready | --mine | --all]", &.{
            .{ "--tag TAG", "Match a tag" },
            .{ "--file PATH", "Match an associated file" },
            .{ "--updated", "Sort by last update instead of creation" },
            .{ "--reverse", "Reverse the order" },
            .{ "--limit N", "Limit results after filtering" },
        }, "Use --ready for unclaimed tasks with no open prerequisites. Use --mine\nfor your active claims or --all to include closed work. In JSON, .attempts\ncontains active claims in the same order as the tasks in .result.\n\nExample:\n  lorebin work list --ready"),
        .claim => page("Take the next available task or claim one by ID.", "work claim [TASK] [--lease SECONDS] [--tag TAG]", &.{}, "Save the claim ID for report, renew, release and finish. The default lease is\n900 seconds. An empty poll succeeds. Use a fresh request ID for the next poll.\n\nExample:\n  lorebin work claim --lease 900 --json"),
        .renew => page("Extend an active claim.", "work renew CLAIM [--lease SECONDS]", &.{}, "Example:\n  lorebin work renew a-0123456789ab --lease 600"),
        .report => page("Save an observation for this attempt.", "work report CLAIM", &(body ++ [_]Option{
            .{ "--title TITLE", "Name the observation" },
            .{ "--metric NAME=NUMBER", "Record a measurement (repeatable)" },
            .{ "--check passed|failed", "Report a check you ran for this attempt" },
        }), "Example:\n  lorebin work report a-0123456789ab --metric rows=128 --check passed"),
        .release => page("Return a task to the queue.", "work release CLAIM [--reason TEXT]", &.{}, ""),
        .finish => sharedPage(&.{.verification}, "Complete a task with its current claim.", "work finish CLAIM", &(body ++ [_]Option{
            .{ "--revision HASH", "Require the reviewed task revision" },
        }), "Required checks must pass on this attempt before finishing.\n\nExample:\n  lorebin work finish a-0123456789ab -m \"All tests passed.\""),
        .reopen => page("Reopen a completed task.", "work reopen TASK [--revision HASH]", &.{}, ""),
    };
}

fn recordAction(action: commands.Record) Page {
    return switch (action) {
        .list => page("List current records by default, newest first.", "record list", &.{
            .{ "--all | --status STATE", "Include history or filter by work status" },
            .{ "--type TYPE", "Select work, observation, finding, decision or constraint" },
            .{ "--tag TAG", "Match a tag" },
            .{ "--file PATH", "Match an associated file" },
            .{ "--limit N", "Return at most N items after sorting" },
            .{ "--updated", "Sort records by their last update and show the time" },
            .{ "--reverse", "Show the oldest items first" },
        },
            \\Use --status open or closed for work. Use 'work list --ready' to see
            \\unclaimed tasks with no open prerequisites.
            \\
            \\Use --type finding or --type decision to browse current records of that type.
            \\Add --all to include superseded records. Use 'lorebin list' for project totals.
            \\
            \\Record lists use the local index. Run 'lorebin sync' after editing records
            \\outside Lorebin or switching branches.
            \\
            \\Records sort by creation time unless you pass --updated. Records without
            \\UPDATED use CREATED. The full ID breaks ties in either order. In a terminal,
            \\record IDs start at four characters and grow until unique.
            \\Pipes and JSON keep full IDs.
        ),
        .edit => sharedPage(&.{.verification}, "Update a local record by ID, short ID or slug.", "record edit ID", &(labels ++ [_]Option{
            .{ "--draft", "Save changes privately" },
            .{ "--title TITLE", "Change the title" },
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
            \\Use 'lorebin edit ID' to open the record in your editor.
            \\'record edit ID' does the same when you specify no changes.
            \\A changed record gets a new UPDATED timestamp and keeps its original CREATED.
            \\
            \\Examples:
            \\  lorebin record edit ID --slug fix-cache
            \\  lorebin record edit fix-cache --append Findings -m "The cache was stale."
            \\  lorebin record edit fix-cache --verified now --tool zig=0.17.1 --input build.zig
            \\  lorebin work finish CLAIM -m "The cache now refreshes."
        ),
        .history => page("Show saved revisions, newest first.", "record history ID", &.{}, "Read a saved revision with 'show ID --revision HASH --format markdown'.\nAfter removal, use the full record ID for both commands.\n\nExample:\n  lorebin record history slow-imports"),
        .verify => page("Inspect recorded conditions or save a check you just ran.", "record verify ID [--now [--input PATH ...] [--revision HASH]]", &.{
            .{ "--tool NAME=VERSION", "Compare or record a tool version" },
            .{ "--dependency NAME=VERSION", "Compare or record a dependency version" },
        },
            \\Inspection is read-only. Lorebin never runs a test for you. Use --now
            \\after a fresh check to record the current platform and Git state.
            \\Supply all project-relative inputs and versions again. Use --revision
            \\to reject a concurrent edit.
            \\Use 'record verify --stale' to find changed conditions across this checkout.
            \\Run 'lorebin help record verify --stale' for filters and examples.
        ),
        .remove => page("Remove an unreferenced record from the current view.", "record remove ID", &.{
            .{ "--dry-run", "Show what would be removed and any blockers" },
            .{ "--revision HASH", "Require the revision from the preview or show --json" },
        },
            \\Use a full ID, a unique prefix or a slug. Use --root DIR to select a checkout.
            \\
            \\Removal stops if the directory contains attachments or if another local
            \\record or a source file scanned by 'ref' mentions the full record ID.
            \\This also blocks a dry run. Both exit with code 2 and list the blockers.
            \\Check other projects and checkouts separately. Removal preserves
            \\proposal history. Saved revisions can remain in the project history.
            \\
            \\Example:
            \\  lorebin record remove old-check --dry-run --json
        ),
    };
}

pub fn command(cmd: Command) Page {
    return switch (cmd) {
        .work => |a| workAction(a),
        .record => |a| recordAction(a),
        .proposal => |a| proposalAction(a),
        .project => |a| projectAction(a),
        .draft => |a| switch (a) {
            .list => page("List private drafts.", "draft list", &.{}, ""),
            .edit => page("Edit a draft without publishing it.", "draft edit ID [--title TITLE] [-m TEXT]", &.{}, ""),
            .submit => page("Submit a draft against its original revision.", "draft submit ID [--propose]", &.{}, ""),
            .discard => page("Discard a private draft.", "draft discard ID", &.{}, ""),
        },
        .policy => |a| switch (a) {
            .show => page("Show automation rules and access grants.", "policy show", &.{}, ""),
            .set => page("Change an automation rule.", "policy set SETTING VALUE", &.{
                .{ "--from NAME", "Accept only from this sender" },
                .{ "--type TYPE", "Accept only work or observation" },
                .{ "--require CHECK", "Require a metric, command or subject" },
            }, "Use acceptance manual|automatic|disabled, checks optional|required or\noffline SECONDS. Limit automatic acceptance to work or observations.\n\nPossible duplicates stay pending.\n\nExample:\n  lorebin policy set acceptance automatic --from tester --type observation --require metric"),
            .grant => page("Issue a credential for a shared project.", "policy grant AGENT --role reader|worker|editor|owner", &.{}, "Store the returned token securely. Granting access again replaces the previous token.\n\nExample:\n  lorebin policy grant tester --role worker"),
            .revoke => page("Revoke an agent's credential.", "policy revoke AGENT", &.{}, ""),
        },
        .list => page("Browse work, proposals, drafts and records in this project.", "list", &.{
            .{ "--all", "Include closed work, resolved proposals and superseded records" },
            .{ "--limit N", "Show at most N items per section" },
            .{ "--updated", "Sort by last update instead of creation" },
            .{ "--type TYPE", "Filter every section by work, finding, observation, decision or constraint" },
        },
            \\In a terminal, the list starts with project totals before any limit.
            \\Use --type or --all to omit the summary. Pipes and JSON omit it too.
            \\
            \\Each section shows the newest items first. Work includes active claims.
            \\Proposals include incoming and sent items. Drafts are private to this
            \\checkout. Records exclude work. Use 'show ID' to inspect an item
            \\or 'edit ID' to open a record or pending local proposal.
            \\
            \\Without --limit, --type or --all, Records shows only the 5 newest. This
            \\applies to pipes, --quiet and JSON too. Use 'record list' for all records.
            \\
            \\Examples:
            \\  lorebin list
            \\  lorebin list --updated --limit 5
            \\  lorebin list --all --type decision
        ),
        .status => page("Show project and work state.", "status", &.{}, ""),
        .serve => page("Share a project with other machines.", "serve [--listen IP:PORT|unix[:PATH]] [--restore]", &.{}, "Listens on loopback by default. Use --listen unix:PATH to listen on a Unix\nsocket that only your user can open. Plain unix selects\n.lorebin/state/serve.sock. Grant credentials with policy grant before\nconnecting. Use --restore only when bringing a restored backup online to\ninvalidate prior leases.\n\nExamples:\n  lorebin serve --listen 127.0.0.1:7474\n  lorebin serve --listen unix"),
        .completion => page("Generate shell completion.", "completion bash|zsh|fish", &.{}, ""),
        .help => page("Show the command menu or help for a specific command.", "help [--all | COMMAND [SUBCOMMAND]]", &.{},
            \\Examples:
            \\  lorebin help
            \\  lorebin help --all
            \\  lorebin help recall
            \\  lorebin help record list
            \\  lorebin help record verify --stale
            \\  lorebin help proposal list
            \\  lorebin skill setup --help
        ),
        .version => page("Print the installed version.", "version", &.{}, "Alias: lorebin --version"),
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
            .{ "--producer NAME --run ID --metric NAME", "Look up a specific run with --subject" },
            .{ "--event ID | --from ID --to ID", "Read a measurement or elapsed seconds" },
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
            \\Use 'record verify ID' for all conditions. Run 'sync' after external edits.
            \\
            \\Examples:
            \\  lorebin recall sender.batch_size --when driver=2
            \\  lorebin recall --connected "relay m6 parallel requests"
            \\  lorebin recall --brief "Why did sendPacket fail in src/net.zig:24?"
            \\  lorebin recall --brief --file src/index.zig --dependency sqlite=3
            \\  lorebin recall --line src/net.zig:24
        ),
        .add => sharedPage(&.{.proposal}, "Submit a proposal to this project's inbox. The default type is work.", "add TITLE", &(body ++ local ++ work_requirements ++ [_]Option{
            .{ "--source ID", "Cite one source record" },
        } ++ observation ++ links ++ decisions),
            \\A task joins the work queue when the proposal is accepted. Use --type
            \\to propose another kind of record. Without --type, a metric, command
            \\or producer implies an observation.
            \\
            \\Use -e or --edit to write the body in VISUAL or EDITOR. Use the
            \\proposal ID with 'show ID' or 'edit ID'. Pipes and --quiet print
            \\the full ID. To save directly, use 'work add' or 'remember'.
            \\
            \\Examples:
            \\  lorebin add "Check the retry limit"
            \\  lorebin add "Investigate timeouts" -e
            \\  lorebin add "Retries cause delays" -t finding --evidence "Replay took 8s."
            \\  lorebin add "Limit retries" -t decision --subject upload.retries --value 3
        ),
        .remember => sharedPage(&.{ .creation, .verification }, "Save reusable project knowledge and print its ID.", "remember TITLE", &(observation ++ [_]Option{
            .{ "--type TYPE", "Choose finding, observation, decision or constraint" },
        } ++ knowledge ++ decisions), creation_details ++ "\n\n" ++
            \\Without --type, --metric or --command saves an observation.
            \\Otherwise the default is a finding. Cite observations with --based-on.
            \\Propose decisions with --propose. Use --supersedes to revise a choice.
            \\Use --overrides for a narrower exception that leaves the default intact.
            \\Use --value for today's choice and --rationale for its reason.
            \\Use --recheck to name what to reconsider and when. Only --when
            \\sets conditions that resolve evaluates.
            \\
            \\Examples:
            \\  lorebin remember "Keep retries" --type decision --propose
            \\  lorebin remember "Third upload attempt" --metric recovered=89 --slug retries
            \\  lorebin remember "Keep retries" --type decision --based-on retries \
            \\    --subject upload.attempts --value 3 --recheck "Review fewer attempts after the next outage"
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
        .init => page("Initialize a project in this directory.", "init", &.{}, "Use --root DIR to initialize a different directory."),
        .show => page("Show a record, proposal, draft, claim or project.", "show ID [--brief | --full]", &.{ .{ "--revision HASH", "Read an exact record revision" }, .{ "--format markdown", "Print the stored Markdown" } },
            \\Read the title and summary first, followed by details for the item.
            \\Tasks show the next step and any blockers. Observations show metrics
            \\and the recorded command. Use --brief for a short summary, --full for
            \\the complete item or --json for scripts.
            \\
            \\Use an ID, unique prefix or slug. Local records and proposals take
            \\priority over projects. Use PROJECT/ID or PROJECT/SLUG for a registered
            \\project's records. A project ID alone shows the checkout.
            \\For a superseded record, .result.superseded_by lists replacements in
            \\JSON. An empty list means no replacements and null means the check failed.
            \\Use 'search --similar --id ID' for related work. Read proposal reviews
            \\with 'proposal history ID'. Use 'edit ID' to open a record or pending
            \\local proposal in your editor.
        ),
        .edit => page("Open a record or pending local proposal in your editor.", "edit ID", &.{},
            \\Use a full ID, unique prefix or slug from 'lorebin list'. Lorebin
            \\opens VISUAL or EDITOR. Save and close the editor to apply changes.
            \\
            \\For a record, edit the Markdown and keep the original CREATED value.
            \\For a pending local proposal in a standalone project,
            \\edit the title after '# ' on the first line and the body below it.
            \\The proposal stays pending and keeps its ID and history.
            \\
            \\For command-line changes, see 'lorebin help record edit' and
            \\'lorebin help proposal edit'.
            \\
            \\Examples:
            \\  lorebin edit date-test
            \\  lorebin edit s-7mx4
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
        .search => page("Find passages or related records and proposals.", "search [QUERY]", &.{
            .{ "--local | --connected [--depth N] | --project NAME ... | --global", "" },
            .{ "--brief", "Show only IDs and titles" },
            .{ "--full", "Show all passages, record paths and reasons for each match" },
            .{ "--max-bytes N", "Limit the total size of passages and headings" },
            .{ "--type TYPE", "Filter by work, observation, finding, decision or constraint" },
            .{ "--status STATE", "Filter by open or closed work items" },
            .{ "--tag TAG", "Match a tag" },
            .{ "--limit N", "Return at most N matching records" },
            .{ "--file PATH", "Match a project-relative path in a record's FILES" },
        },
            \\Supply a query, a file or both. Use 'search --similar' to find related
            \\titles and proposals by title or ID. See 'lorebin help search --similar'.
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
            \\Use 'record list --all' and 'show ID' to inspect earlier records.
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
            \\  lorebin search "broken links" --full --limit 3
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
            \\  status  Check installed skill files and the session hook
            \\  remove  Remove skill files and the session hook installed by Lorebin
            \\  show    Print the complete agent guide
            \\  hook    Print the notice an agent reads when a session starts
            \\
            \\Run 'lorebin help skill [command]' for details.
        ),
    };
}

pub const skill_show = page("Print the complete agent guide as Markdown.", "skill show", &.{},
    \\Read the guide bundled with this executable without installing the skill
    \\or opening a project. The output omits the YAML header.
);

pub const skill_hook = page("Print a notice when the current directory is in a Lorebin project.", "skill hook", &.{
    .{ "--agent AGENT", "Print the form this agent reads" },
}, agents ++ "\n\n" ++
    \\The notice tells a coding agent that the project has Lorebin records and
    \\asks it to use the skill. Setup registers this command with Claude Code,
    \\Codex and Antigravity so that it runs when a session starts. Outside a
    \\Lorebin project the command prints nothing.
    \\
    \\Antigravity runs hooks in the directory that holds hooks.json and reads
    \\their output as JSON. With '--agent antigravity' the command therefore
    \\takes the session's directory from the 'cwd' field of the JSON object on
    \\standard input and prints the notice as JSON. It uses the current
    \\directory when standard input is a terminal or holds no such object, and
    \\prints an empty JSON object outside a Lorebin project.
);

const agent_options = [_]Option{
    .{ "--agent AGENT", "Select an agent (repeatable)" },
    .{ "--project", "Use the project directory (required with --root)" },
    .{ "--no-hook", "Skip the session hook" },
};
const session_hook =
    \\
    \\
    \\An agent may not notice that a project has a .lorebin directory, so setup
    \\also registers a session hook for Claude Code, Codex and Antigravity. The
    \\hook runs 'lorebin skill hook' when a session starts. Setup adds it to
    \\Claude Code's settings.json or to the agent's hooks.json and keeps the
    \\other entries as they are. It reports a conflict when that file is a link
    \\or does not hold a JSON object. Codex skips a new or changed hook until you
    \\approve it with /hooks. Setup adds no hook for Pi or OpenCode.
;
const agents = "Agents: " ++ choices(skill.Agent, ", ");
const dry_run = Option{ "--dry-run", "Preview changes without writing files" };

pub fn skillAction(action: skill.Action) Page {
    return switch (action) {
        .setup => page("Install or upgrade the skill for detected or selected agents.", "skill setup", &(agent_options ++ .{
            dry_run, Option{ "--force", "Replace an edited or unrecognized file" },
        }), agents ++ "\n\nSetup writes the complete guide to SKILL.md. Run setup again after\nupdating Lorebin to refresh unchanged installations." ++ session_hook),
        .status => page("Check installed skill files for all or selected agents.", "skill status", &agent_options, agents ++
            "\n\nStates:\n" ++
            \\  current    Matches this version's installed skill
            \\  outdated   Matches an older installation that setup can upgrade
            \\  missing    No skill file exists
            \\  unmanaged  The file was edited or is unrecognized
            \\  unsafe     Lorebin cannot safely install or remove the file here
            \\
            \\Rows marked 'hook' report the session hook as current, outdated, missing
            \\or unsafe.
        ),
        .remove => page("Remove unchanged skill files installed by Lorebin.", "skill remove", &(agent_options ++ .{dry_run}), agents ++
            "\n\nRemove also deletes the session hooks that setup added."),
    };
}

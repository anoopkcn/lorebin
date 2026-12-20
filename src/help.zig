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
    \\Lorebin keeps project knowledge and coordinates work across agents.
    \\
    \\Usage:
    \\  lorebin <command> [arguments] [options]
    \\
    \\Everyday commands:
    \\  add             Create work or save knowledge
    \\  list            Browse ongoing activity or use --records for saved results
    \\  show            Read a record, proposal, claim or draft
    \\  edit            Edit a record, proposal or draft
    \\  remove          Remove an unreferenced record
    \\  search          Search across projects or find similar records
    \\  history         Read saved revisions or proposal activity
    \\
    \\Review:
    \\  accept          Approve a proposal or a submitted result
    \\  dismiss         Decline a proposal
    \\  request         Ask for changes
    \\  review          Assess a proposal privately or check Git changes
    \\  reply           Follow up on a proposal you sent
    \\  withdraw        Retract a proposal
    \\  process         Apply automatic acceptance rules
    \\  draft           Submit or discard a private draft
    \\
    \\Work:
    \\  claim           Take a task or an independent review
    \\  renew           Extend a claim
    \\  release         Return a task to the queue
    \\  report          Record progress or evidence
    \\  finish          Complete an attempt and apply the task's review policy
    \\  reopen          Return completed work to the inbox
    \\
    \\Knowledge:
    \\  recall          Find relevant evidence and decisions
    \\  resolve         Choose the applicable decision for a subject
    \\  explain         Trace evidence and dependencies
    \\  verify          Inspect recorded conditions or save a fresh check
    \\
    \\Projects:
    \\  init            Initialize a local project
    \\  project         Manage checkouts, connections and sharing
    \\  policy          Manage permissions, checks and acceptance
    \\  serve           Share this project through an optional service
    \\  sync            Refresh shared records and the search index
    \\  status          See open work and active claims
    \\
    \\Tools:
    \\  doctor          Check links and report conflicts
    \\  ref             Find references in records and source files
    \\  query           Run read-only SQL on the local index
    \\  skill           Read or install agent instructions
    \\  completion      Generate bash, zsh or fish completion
    \\
    \\Examples:
    \\  lorebin add "Investigate slow imports"
    \\  lorebin list --ready
    \\  lorebin add "Import slows down on large files" --type finding
    \\  lorebin list --records
    \\  lorebin recall "import benchmarks"
    \\
++ menu_options ++ "\nRun 'lorebin --help --all' for all options or 'lorebin <command> --help' for examples.\n";

const choices = commands.choices;

pub const all = blk: {
    @setEvalBranchQuota(500000);
    var text: Str = "Usage: lorebin <command> [arguments] [options]\n\n";
    for (commands.public_commands) |cmd| {
        text = text ++ command(cmd).compact;
        if (cmd == .search) text = text ++ similar.compact;
        if (cmd == .record and cmd.record == .verify) text = text ++ stale.compact;
    }
    text = text ++ "\nShared options:\n";
    for (std.enums.values(Shared)) |set| text = text ++ compact(@tagName(set) ++ ":", set.flags());
    break :blk text ++ "\nValues:\n  TYPE    " ++ choices(Record.Kind, " | ") ++ "\n" ++
        "  STATE   " ++ choices(Record.model.SuggestionState.Status, " | ") ++ "\n" ++
        "  AGENT   " ++ choices(skill.Agent, " | ") ++ "\n" ++ menu_options;
};

test "every public command appears once in the menu and compact reference" {
    @setEvalBranchQuota(500000);
    inline for (commands.public_commands) |cmd| {
        const name = comptime cmd.path();
        try std.testing.expectEqual(1, mem.count(u8, overview, "\n  " ++ name ++ "  "));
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
    .{ "--review human|independent|both", "Require review before closing work" },
    .{ "--require-check", "Require a passing check on this attempt" },
    .{ "--depends-on ID", "Name a prerequisite (repeatable)" },
};
const work = work_requirements ++ [_]Option{.{ "--next TEXT", "Leave a concrete next step" }};
const creation = body ++ local ++ applicability ++ [_]Option{
    .{ "--draft", "Save privately until submission" },
    .{ "--slug NAME", "Choose a unique lowercase name" },
    .{ "--propose", "Queue a proposal for approval" },
    .{ "--to PROJECT", "Send a proposal to a directly connected project" },
    .{ "--resubmit", "Propose a dismissed item again" },
    .{ "--source ID[@HASH]", "Cite evidence at an optional exact revision" },
} ++ links ++ [_]Option{.{ "--origin REF", "Cite a record in another project" }};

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

const project = page("Show this checkout or choose a project action.", "project", &.{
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
    \\  lorebin project --join http://127.0.0.1:7474
    \\  lorebin project --join unix:/tmp/lorebin.sock
    \\  lorebin project --connect date-lib
);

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
    \\The default is --connected. With 'project --scope local'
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

fn proposalAction(action: commands.Proposal) Page {
    const reviewer = Option{ "--reviewer NAME", "Identify the reviewer in a standalone project" };
    return switch (action) {
        .list, .history, .review => unreachable,
        .process => page("Apply delegated acceptance rules.", "process [--dry-run]", &.{},
            \\Automatic acceptance covers work proposals and observations.
            \\Decisions require separate approval. Inspect the batch first.
            \\
            \\  lorebin process --dry-run
        ),
        .request => page("Ask for changes to a proposal or a submitted result.", "request ID (--message TEXT | --stdin)", &.{
            reviewer,
            .{ "--revision HASH", "Require this task revision" },
        },
            \\For a proposal, the sender can read your request and the proposal
            \\stays pending. For a task awaiting approval, return the same task
            \\to implementation with the reason for the change.
        ),
        .reply => page("Follow up on a pending proposal you sent.", "reply ID (--message TEXT | --stdin)", &.{
            reviewer,
            .{ "--section NAME", "Name the section (default Evidence)" },
        }, "The connection must be enabled. The proposal stays pending."),
        .accept => page("Approve a proposal or a submitted result.", "accept ID", &.{
            .{ "--type TYPE", "Require this proposal type" },
            .{ "--revision HASH", "Require this task revision or merge preview" },
            .{ "--into RECORD --preview", "Preview a standalone merge into work or a finding" },
            .{ "--into RECORD --revision HASH", "Apply the preview and keep the record's status" },
        },
            \\For a task awaiting human review, check the change and its revision
            \\first. Approval closes the task or makes it available for independent
            \\review if the task requires both.
            \\
            \\For a proposal, check 'search --similar --id ID' and 'policy' first.
            \\Use --type observation to accept a measurement. A type mismatch exits 4.
            \\A decision requires --type decision and approval for that choice.
            \\
            \\Accepting a work proposal returns its task ID. Use that ID to
            \\approve a later submission. The proposal ID still works for claim,
            \\reopen and show --handoff. Its history links to the task.
            \\
            \\Omit --into to create an item of the proposed type. Its local links
            \\must resolve in this checkout. With --into, use the preview revision
            \\(.result.revision in JSON) in the same checkout, branch and commit.
            \\On exit 5, check 'show ID'. Preview again only if the item is pending.
            \\Retry interrupted acceptance in the original checkout.
        ),
        .dismiss => page("Decline a pending inbox proposal.", "dismiss ID", &.{.{ "--message TEXT", "Explain the decision to the sender" }}, ""),
        .withdraw => page("Retract a pending proposal you sent.", "withdraw ID", &.{.{ "--message TEXT", "Explain the withdrawal to the recipient" }}, ""),
    };
}

fn workAction(action: commands.Work) Page {
    return switch (action) {
        .list => unreachable,
        .claim => page("Take the next available task or claim one by ID.", "claim [TASK]", &.{
            .{ "--review", "Poll for an independent review" },
            .{ "--lease SECONDS", "Set the claim duration (default 900)" },
            .{ "--tag TAG", "Require a matching tag" },
        },
            \\Omit TASK to take the next implementation task. With --review,
            \\poll for review work submitted by another worker. Use the claim ID
            \\for report, renew, release and finish. An empty poll succeeds.
            \\Use a fresh request ID for the next poll.
            \\
            \\  lorebin claim --tag import --json
            \\  lorebin claim --review --json
        ),
        .renew => page("Extend an active claim.", "renew CLAIM [--lease SECONDS]", &.{}, "Example:\n  lorebin renew a-0123456789ab --lease 600"),
        .report => page("Save an observation for this attempt.", "report CLAIM", &(body ++ [_]Option{
            .{ "--title TITLE", "Name the observation" },
            .{ "--metric NAME=NUMBER", "Record a measurement (repeatable)" },
            .{ "--check passed|failed", "Report a check you ran for this attempt" },
        }), "Example:\n  lorebin report a-0123456789ab --metric rows=128 --check passed"),
        .release => page("Return a task to the queue.", "release CLAIM [--reason TEXT]", &.{},
            \\Record a failed review with 'report CLAIM --check failed' before
            \\release to send the same task back for changes.
        ),
        .finish => sharedPage(&.{.verification}, "Complete an attempt and apply the task's review policy.", "finish CLAIM", &(body ++ [_]Option{
            .{ "--commit HASH", "Identify the implementation commit" },
            .{ "--revision HASH", "Require this task revision" },
        }),
            \\Required checks must pass on this attempt before finishing.
            \\Without review, the task closes. Otherwise it remains in the inbox
            \\until the required approvals are in. An independent reviewer must
            \\report a passing check on their own claim before finishing.
            \\
            \\  lorebin finish a-0123456789ab --message "The import tests passed."
        ),
        .reopen => page("Reopen a completed task.", "reopen TASK [--revision HASH]", &.{}, ""),
    };
}

fn recordAction(action: commands.Record) Page {
    return switch (action) {
        .list => unreachable,
        .edit => sharedPage(&.{.verification}, "Edit a record, proposal or draft.", "edit ID", &(labels ++ [_]Option{
            .{ "--draft", "Save changes privately" },
            .{ "--title TITLE", "Change the title" },
            .{ "--revision HASH", "Reject stale edits" },
            .{ "--append SECTION | --replace SECTION", "Choose a section to write" },
            .{ "--message TEXT | --stdin", "Supply text for a section or proposal" },
            .{ "--clear SECTION", "Remove the section and its subsections" },
            .{ "--subject PATH | --remove-subject", "" },
            .{ "--when KEY=VALUE | --remove-when KEY", "" },
            .{ "--value TEXT | --remove-value", "" },
            .{ "--command TEXT | --remove-command", "" },
            .{ "--metric KEY=NUM | --remove-metric KEY", "" },
            .{ "--add-file PATH", "" },
            .{ "--remove-file PATH", "" },
        } ++ edit_links), verification_details ++ "\n\n" ++
            \\Use a full ID, unique prefix or slug. With no changes specified,
            \\Lorebin opens VISUAL or EDITOR for records and pending local proposals.
            \\Keep the original CREATED value when editing a record.
            \\
            \\Conditions and metrics are updated by name. Close any open code fence
            \\or HTML comment before adding a new section. A changed record gets a
            \\new UPDATED timestamp and keeps its original CREATED.
            \\
            \\For a draft or pending local proposal, --title changes the title and
            \\--message replaces the body. In the proposal editor, keep '# ' before
            \\the title on the first line. Edits preserve the proposal ID and history.
            \\In standalone projects, you can also update local proposal labels.
            \\
            \\Examples:
            \\  lorebin edit ID
            \\  lorebin edit ID --slug fix-cache
            \\  lorebin edit fix-cache --append Findings --message "The cache was stale."
            \\  lorebin edit fix-cache --verified now --tool zig=0.17.1 --input build.zig
        ),
        .history => page("Show saved revisions or proposal activity.", "history ID", &.{},
            \\Record revisions appear newest first. Use 'show ID --revision HASH'
            \\to read one. After removal, use the full ID for both commands.
            \\For work, history also shows the stage of each revision, claims and
            \\reports. Use the report ID and revision to read the original evidence.
            \\Proposal events appear oldest first. Private reviews stay with
            \\the receiving project.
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
            \\Run 'lorebin verify --stale --help' for filters and examples.
        ),
        .remove => page("Remove an unreferenced record from the current view.", "remove ID", &.{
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
            \\  lorebin remove old-check --dry-run --json
        ),
    };
}

pub fn command(cmd: Command) Page {
    return switch (cmd) {
        .work => |a| workAction(a),
        .record => |a| recordAction(a),
        .proposal => |a| proposalAction(a),
        .project => project,
        .draft => page("Submit or discard a private draft.", "draft", &.{
            .{ "--submit ID", "Publish a draft against its original revision" },
            .{ "--propose", "Request review when submitting a new item" },
            .{ "--discard ID", "Delete a private draft" },
        }, "Use 'list --drafts' to see drafts and 'edit ID' to update a title or body."),
        .policy => page("Show automation rules and access grants or change one setting.", "policy", &.{
            .{ "--acceptance manual|automatic|disabled", "Set the proposal approval policy" },
            .{ "--from NAME", "Accept automatically only from this sender" },
            .{ "--type work|observation", "Limit automatic acceptance to one type" },
            .{ "--require metric|command|subject", "Require evidence for automatic acceptance" },
            .{ "--checks optional|required", "Set the default for task checks" },
            .{ "--offline SECONDS", "Allow cached reads for this long" },
            .{ "--grant NAME --role ROLE", "Issue a credential for a shared project" },
            .{ "--revoke NAME", "Revoke a credential" },
        },
            \\Roles are reader, worker, editor and owner. Keep credentials private.
            \\A new grant replaces the previous token. With automatic acceptance,
            \\possible duplicates stay pending. Run 'process --dry-run' to preview.
            \\
            \\  lorebin policy --grant tester --role worker
            \\  lorebin policy --acceptance automatic --from tester --type observation
        ),
        .list => page("Browse ongoing activity or saved results.", "list", &.{
            .{ "--records", "Show knowledge and completed work" },
            .{ "--all", "Include ongoing and completed activity" },
            .{ "--ready", "Show available tasks" },
            .{ "--mine", "Show tasks you currently hold" },
            .{ "--blocked", "Show tasks waiting for prerequisites" },
            .{ "--needs-me", "Show proposals and work awaiting your decision" },
            .{ "--drafts", "Show private drafts in this checkout" },
            .{ "--proposals [--sent | --both]", "Show proposals by direction" },
            .{ "--status STATE", "Filter proposals by status" },
            .{ "--type TYPE", choices(Record.Kind, ", ") },
            .{ "--tag TAG", "Match a tag" },
            .{ "--file PATH", "Match a project-relative file" },
            .{ "--limit N", "Limit results after filtering" },
            .{ "--updated", "Sort by last update instead of creation" },
            .{ "--reverse", "Show the oldest items first" },
        },
            \\The inbox shows open tasks and pending incoming proposals. Use
            \\--records for saved knowledge and closed tasks. The combined view,
            \\--all, also includes archived proposals and private drafts.
            \\Use --records --all to include superseded records.
            \\
            \\Use --type work to inspect the queue. With --json, match each
            \\top-level .attempts entry to a task by its ID in .result.
            \\Use 'show ID --handoff' to read the next step on open work.
            \\
            \\Use --proposals --all for completed proposals. Proposal statuses are
            \\pending, accepting, accepted, dismissed and withdrawn.
            \\
            \\  lorebin list --ready --tag import
            \\  lorebin list --records --type decision
            \\  lorebin list --proposals --sent
        ),
        .status => page("Show project and work state.", "status", &.{}, ""),
        .serve => page("Share a project with other machines.", "serve [--listen IP:PORT|unix[:PATH]] [--restore]", &.{}, "Listens on loopback by default. Use --listen unix:PATH to listen on a Unix\nsocket that only your user can open. Plain unix selects\n.lorebin/state/serve.sock. Grant credentials with policy --grant before\nconnecting. Use --restore only when bringing a restored backup online to\ninvalidate prior leases.\n\nExamples:\n  lorebin serve --listen 127.0.0.1:7474\n  lorebin serve --listen unix"),
        .completion => page("Generate shell completion.", "completion bash|zsh|fish", &.{}, ""),
        .help, .version => unreachable,
        .resolve => page("Resolve one subject using explicit conditions and overrides.", "resolve SUBJECT [--when KEY=VALUE ...]", &versions,
            \\Only an approved, applicable decision can supply a value. Conditions
            \\use exact text. Supply --when KEY=VALUE for each condition.
            \\Missing context can make the answer unknown.
            \\Check Missing context (.result.missing in JSON) for condition names.
            \\Resolve each context separately. Conflicts and unknowns supply no value.
            \\Reconsideration criteria are reminders. They never change the value.
            \\Use --tool NAME=VERSION or --dependency NAME=VERSION to compare checks.
            \\  lorebin resolve sender.batch_size --when driver=2 --when lane=priority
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
            \\Use 'verify ID' for all conditions. Run 'sync' after external edits.
            \\
            \\Examples:
            \\  lorebin recall sender.batch_size --when driver=2
            \\  lorebin recall --connected "relay m6 parallel requests"
            \\  lorebin recall --brief "Why did sendPacket fail in src/net.zig:24?"
            \\  lorebin recall --brief --file src/index.zig --dependency sqlite=3
            \\  lorebin recall --line src/net.zig:24
        ),
        .add => sharedPage(&.{ .creation, .verification }, "Create work or save knowledge. The default type is work.", "add TITLE", &([_]Option{
            .{ "--type TYPE", choices(Record.Kind, ", ") },
        } ++ work ++ observation ++ knowledge ++ decisions),
            \\Work goes to the inbox. Knowledge goes to records. Without --type,
            \\a metric, command or producer implies an observation.
            \\
            \\Use --propose for approval before work can start or knowledge takes
            \\effect. Use --review for approval before a task can finish. With
            \\both reviews, human approval comes first. Checks are independent.
            \\
            \\Use --edit to write the body in VISUAL or EDITOR. Links repeat
            \\except --origin. Proposals accept one --source. To send a proposal
            \\to another project with --to, supply one local source and a body.
            \\Use --slug, --origin and verification options on direct entries.
            \\To name a pending local proposal, use 'edit ID --slug NAME'.
            \\
            \\For decisions, --value sets the choice and --rationale explains it.
            \\Use --when for conditions, --supersedes to revise a choice and
            \\--overrides for a narrower exception.
            \\
            \\Examples:
            \\  lorebin add "Fix the retry logic" --slug retry-fix --review both
            \\  lorebin add "Update documentation" --depends-on retry-fix
            \\  lorebin add "Investigate timeouts" --propose
            \\  lorebin add "Retries cause delays" --type finding --evidence "Replay took 8s."
            \\  lorebin add "Limit retries" --type decision --subject upload.retries --value 3
            \\
        ++ "\n" ++ verification_details),
        .review => page("Assess a proposal privately or check Git changes.", "review (ID | --diff | --staged | --commit COMMIT)", &.{
            .{ "--message TEXT | --stdin", "Record a private review of a proposal" },
            .{ "--section NAME", "Name a proposal section (default Evidence)" },
            .{ "--reviewer NAME", "Identify the reviewer in a standalone project" },
            .{ "--limit N", "Return at most N records (default 3)" },
            .{ "--max-bytes N", "Share N bytes across passages (default 2400)" },
            .{ "--tool NAME=VERSION", "Compare a tool version for local changes" },
            .{ "--dependency NAME=VERSION", "Compare a dependency for local changes" },
        },
            \\Supply an ID and a message to save a private review of a pending
            \\proposal. The sender cannot read the review. Use --staged for the index
            \\or --diff for unstaged changes.
            \\Use --commit with HEAD or a unique local commit ID.
            \\A commit review shows its message, follows the task ID at the start
            \\of the subject and compares the commit with its first parent.
            \\Local reviews also check records tied to changed files. Untracked
            \\files and .lorebin are excluded. Check cited passages and skipped lines.
            \\Check change marks an exact name near an edit in a file associated
            \\with the record. Check the original assumption against the new code.
            \\
            \\  lorebin review s-0123456789ab --message "The reproduction matches."
            \\  lorebin review --diff
            \\  lorebin review --staged
            \\  lorebin review --commit HEAD
        ),
        .init => page("Initialize a project in this directory.", "init", &.{}, "Use --root DIR to initialize a different directory."),
        .show => page("Show a record, proposal, draft, claim or project.", "show ID [--brief | --full | --handoff]", &.{ .{ "--revision HASH", "Read an exact record revision" }, .{ "--format markdown", "Print the stored Markdown" } },
            \\Read the title and summary first, followed by details for the item.
            \\Tasks show the next step and any blockers. Observations show metrics
            \\and the recorded command. Use --brief for a short summary, --full for
            \\the complete item or --json for scripts. For an open task, use
            \\--handoff for attempts, progress, blockers and next steps.
            \\
            \\Use an ID, unique prefix or slug. Local records and proposals take
            \\priority over projects. Use PROJECT/ID or PROJECT/SLUG for a registered
            \\project's records. A project ID alone shows the checkout.
            \\For a superseded record, .result.superseded_by lists replacements in
            \\JSON. An empty list means no replacements and null means the check failed.
            \\Use 'search --similar --id ID' for related work. Read proposal reviews
            \\with 'history ID'. Use 'edit ID' to open a record or pending
            \\local proposal in your editor.
        ),
        .edit => recordAction(.edit),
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
            \\titles and proposals by title or ID. See 'lorebin search --similar --help'.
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
        .ref => page("Find references in the current checkout's records and source files.", "ref ID", &.{},
            \\Use a full ID, a unique ID prefix or a slug.
            \\Use PROJECT/ID or PROJECT/SLUG to find qualified mentions.
            \\PROJECT can be a slug or full project ID from 'lorebin project --list'.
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

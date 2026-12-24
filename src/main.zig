const share = @import("share.zig");
const Session = @import("Session.zig");
const api = @import("coordination.zig");
const commands = @import("commands.zig");
const std = @import("std");
const version = @import("options").version;
const mem = std.mem;
const Io = std.Io;
const terminal = @import("terminal.zig");
const diagnostic = terminal.diagnostic;
const Project = @import("Project.zig");
const review = @import("review.zig");
const Trace = @import("history.zig").Trace;
const diff = @import("diff.zig");
const Registry = @import("Registry.zig");
const Record = @import("Record.zig");
const List = @import("List.zig");
const Show = @import("Show.zig");
const Search = @import("Search.zig");
const Output = @import("Output.zig");
const Suggestion = @import("Suggestion.zig");
const Catalog = @import("Catalog.zig");
const index = @import("index.zig");
const sqlite = @import("sqlite.zig");
const sql_query = @import("query.zig");
const sync = @import("sync.zig");
const retrieval = @import("retrieval.zig");
const similarity = @import("similar.zig");
const source = @import("source.zig");
const verification_history = @import("verification.zig");
const evidence = @import("evidence.zig");
const graph = @import("graph.zig");
const spelling = @import("spelling.zig");
const model = Record.model;
const memory = @import("memory.zig");
const connected = @import("connected_recall.zig");
const skill = @import("skill.zig");
const help = @import("help.zig");
const Command = commands.Command;
const Str = []const u8;

fn invalid(comptime fmt: Str, values: anytype) error{UsageError} {
    diagnostic(.red, fmt, values);
    return error.UsageError;
}

const Args = struct {
    values: std.ArrayList(Str),
    flag_end: usize,
    agent: ?Str = null,
    key: ?Str = null,
    topic: Command = .help,
    verb: Str = "",

    fn init(arena: mem.Allocator, argv: []const [:0]const u8) !Args {
        var values: std.ArrayList(Str) = .empty;
        try values.ensureTotalCapacity(arena, argv.len - 1);
        var flag_end: ?usize = null;
        for (argv[1..]) |arg| {
            if (flag_end == null and mem.eql(u8, arg, "--")) {
                flag_end = values.items.len;
                continue;
            }
            values.appendAssumeCapacity(if (flag_end == null) commands.longFlag(arg) else arg);
        }
        return .{ .values = values, .flag_end = flag_end orelse values.items.len };
    }

    fn session(args: Args, start: std.process.Init, p: Project) !Session {
        return Session.open(start, p, args.agent, args.key);
    }

    fn take(args: *Args) Str {
        if (args.flag_end > 0) args.flag_end -= 1;
        return args.values.orderedRemove(0);
    }

    fn flagIndex(args: Args, name: Str) ?usize {
        for (args.values.items[0..args.flag_end], 0..) |arg, i| {
            if (mem.eql(u8, arg, name)) return i;
        }
        return null;
    }

    fn remove(args: *Args, name: Str) ?usize {
        const i = args.flagIndex(name) orelse return null;
        _ = args.values.orderedRemove(i);
        args.flag_end -= 1;
        return i;
    }

    fn optionValue(args: *Args, name: Str) !?Str {
        const i = args.remove(name) orelse return null;
        if (i >= args.flag_end or mem.startsWith(u8, args.values.items[i], "--")) {
            return invalid("Expected a value after {s}.", .{name});
        }
        args.flag_end -= 1;
        return args.values.orderedRemove(i);
    }

    fn option(args: *Args, name: Str) !?Str {
        const v = try args.optionValue(name) orelse return null;
        return try singleLine(v);
    }

    fn once(args: *Args, name: Str) !?Str {
        const value = try args.option(name) orelse return null;
        if (args.flagIndex(name) != null) return invalid("Supply {s} only once.", .{name});
        return value;
    }

    fn count(args: *Args, name: Str, minimum: usize) !?usize {
        const value = try args.once(name) orelse return null;
        const n = std.fmt.parseUnsigned(usize, value, 10) catch return invalid("Use an integer of at least {d} for {s}.", .{ minimum, name });
        if (n < minimum or n > std.math.maxInt(i64)) return invalid("Use an integer from {d} to {d} for {s}.", .{ minimum, std.math.maxInt(i64), name });
        return n;
    }

    fn limit(args: *Args) !?usize {
        return args.count("--limit", 1);
    }

    fn listLimit(args: *Args, out: Output) !?usize {
        if (try args.limit()) |n| return n;
        return if (out.json or out.quiet) null else 15;
    }

    fn showView(args: *Args) !?help.ShowView {
        var view: ?help.ShowView = null;
        inline for (std.enums.values(help.ShowView)) |mode| {
            const flag = "--" ++ @tagName(mode);
            if (args.remove(flag) != null) {
                if (view != null or args.flagIndex(flag) != null) return invalid("Choose one view for 'show'.", .{});
                view = mode;
            }
        }
        return view;
    }

    fn statusFilter(args: *Args, kind: ?Record.Kind) !?Str {
        const state = try args.once("--status") orelse return null;
        if (kind != null and kind != .task) return invalid("Only a task can be open or closed. Remove --status or use --type task.", .{});
        inline for (std.enums.values(commands.TaskStatus)) |status| {
            if (std.ascii.eqlIgnoreCase(state, @tagName(status))) return switch (status) {
                .open => "OPEN",
                .closed => "CLOSED",
            };
        }
        return invalid("Use " ++ commands.choices(commands.TaskStatus, " or ") ++ " for task status.", .{});
    }

    fn recordType(args: *Args) !?Record.Kind {
        const name = try args.once("--type") orelse return null;
        return std.meta.stringToEnum(Record.Kind, name) orelse {
            return invalid("Unknown memory type '{s}'. Run 'lorebin {s} --help' to see allowed types.", .{ name, args.verb });
        };
    }

    fn hasValue(args: Args, flag: Str, value: Str) bool {
        const i = args.flagIndex(flag) orelse return false;
        return i + 1 < args.flag_end and eq(args.values.items[i + 1], value);
    }

    fn listCommand(args: *Args) Command {
        if (args.remove("--drafts") != null) return .{ .draft = .list };
        if (args.flagIndex("--inbox") != null or args.flagIndex("--outbox") != null) return .{ .suggestion = .list };
        if (args.remove("--records") != null) return .{ .list = .records };
        if (args.flagIndex("--ready") != null or args.flagIndex("--mine") != null or args.flagIndex("--blocked") != null or
            (args.flagIndex("--needs-me") == null and args.hasValue("--type", "task"))) return .{ .task = .list };
        return .{ .list = .overview };
    }

    fn action(args: *Args, comptime T: type, comptime fallback: ?T) !T {
        var selected: ?T = null;
        inline for (std.enums.values(T)) |item| {
            if (comptime fallback == null or item != fallback.?) {
                const flag = "--" ++ @tagName(item);
                if (args.remove(flag) != null) {
                    if (selected != null or args.flagIndex(flag) != null) {
                        if (T == Search.View) return invalid("Choose one of --brief, --titles or --full.", .{});
                        return invalid("Choose one action for '{s}'.", .{args.verb});
                    }
                    selected = item;
                }
            }
        }
        return selected orelse fallback orelse return error.InvalidInput;
    }

    fn selection(args: *Args, arena: mem.Allocator) !Registry.Selection {
        var result: Registry.Selection = .{};
        while (try args.option("--project")) |id| {
            if (!Project.isProjectRef(id)) return error.InvalidInput;
            result.mode = .projects;
            try result.projects.put(arena, id, 0);
        }
        inline for (.{ .local, .worktrees, .connected, .global }) |scope| {
            if (args.remove("--" ++ @tagName(scope)) != null) {
                if (result.mode != null) return invalid("Choose one scope. Repeat --project for multiple projects.", .{});
                result.mode = scope;
            }
        }
        return result;
    }

    fn raw(args: Args) !Str {
        if (args.values.items.len != 1 or (args.flag_end > 0 and mem.startsWith(u8, args.values.items[0], "-")))
            return error.InvalidInput;
        return args.values.items[0];
    }

    fn one(args: Args) !Str {
        return singleLine(try args.raw());
    }

    fn done(args: Args) !void {
        if (args.values.items.len != 0) return error.InvalidInput;
    }
};

fn recordPath(arena: mem.Allocator, path: Str) !Str {
    if (Io.Dir.path.sep == '/') return path;
    return mem.replaceOwned(u8, arena, path, Io.Dir.path.sep_str, "/");
}

fn singleLine(s: Str) !Str {
    const trimmed = mem.trim(u8, s, " \t");
    if (trimmed.len == 0 or mem.findAny(u8, s, "\r\n") != null) return error.InvalidInput;
    return trimmed;
}

fn fail(code: u8, message: Str) u8 {
    diagnostic(.red, "{s}", .{message});
    return code;
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    share.install(init.environ_map);
    const argv = try init.minimal.args.toSlice(arena);
    var args = try Args.init(arena, argv);
    var buffer: [4096]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(init.io, &buffer);
    const code: u8 = if (run(init, &args, &stdout.interface)) 0 else |err| switch (err) {
        error.InvalidInput => {
            if (args.verb.len == 0) {
                diagnostic(.red, "Invalid arguments. Run 'lorebin --help' for usage.", .{});
            } else diagnostic(.red, "Invalid arguments. Run 'lorebin {s} --help' for usage.", .{args.verb});
            return 2;
        },
        error.RestrictedEvidence => return fail(4, "A required input is missing, circular or outside the shared project. Check the cited revisions."),
        error.NonemptyProject => return fail(4, "Use an empty checkout or a copy of the same project. Existing records were left intact."),
        error.Offline => return fail(1, "Service unavailable. Save private changes with --draft. Retry uncertain writes with the same --request-id."),
        error.InvalidResponse => return fail(1, "The service returned an invalid response."),
        error.AddressInUse => return fail(1, "The address is in use. Another server may be running, or the socket path names an existing file."),
        error.SocketPathTooLong => return fail(2, "The socket path is too long for this system. Choose a shorter one with unix:PATH."),
        error.UnknownAttempt => return fail(3, "Claim not found. Run 'lorebin list --mine'."),
        error.PlanWaiting => return fail(4, "This action is waiting. Check the trigger, current conditions and start time."),
        error.ActionEnded => return fail(4, "This action has ended. Plan a new action to repeat it."),
        error.NotReady, error.AlreadyClaimed => return fail(4, "Work is unavailable. Check 'lorebin list --ready'."),
        error.CheckRequired => return fail(4, "This attempt needs a passing check. Use 'lorebin report CLAIM --check passed' after checking."),
        error.AccessDenied => return fail(1, "Access denied. Check the credential and claim owner."),
        error.StaleAttempt => return fail(5, "This claim has expired or ended. Claim the work again."),
        error.GenerationChanged => return fail(5, "The project history changed. Sync and check the current revision."),
        error.KeyReused => return fail(5, "Request ID already used for a different operation."),
        error.PendingConflict => return fail(5, "A pending write conflicts with the file on disk. Preserve both revisions for review."),
        error.NoGitWorkTree => return fail(1, "This operation requires Git and a local working tree. Use 'recall --line PATH:LINE' without Git."),
        error.UnknownCommit => return fail(3, "Commit not found or ambiguous. Use a unique local commit ID or HEAD."),
        error.UnknownRevision => return fail(3, "Cannot resolve --since to a local Git commit. Check the revision and checkout."),
        error.GitDiffFailed, error.InvalidPatch => return fail(1, "Could not read the selected Git changes. Check the local checkout and its history."),
        error.GitOutputTooLong => return fail(1, "Git output exceeded the size limit."),
        error.InvalidLocation => return fail(2, "Invalid source location. Use a project-relative text file and an existing line, starting at 1."),
        error.UsageError, error.InvalidRecord, error.InvalidQuery => return 2,
        error.NoEditor => return fail(2, "Set VISUAL or EDITOR, or supply edit options on the command line."),
        error.EditorFailed => return fail(1, "The editor failed. No changes were saved."),
        error.NoQueryIndex => return fail(1, "No usable index. Run 'lorebin sync' before 'lorebin query'."),
        error.NotConnected => return fail(2, "Enable a direct connection with 'lorebin project --connect PROJECT' before sending."),
        error.NoSuggestion => return fail(3, "Suggestion not found in this project and view."),
        error.MissingItem => return fail(3, "No matching record or suggestion in this project."),
        error.ExternalSuggestion => return fail(2, "Only local suggestion text can be edited. Use 'review ID --request' to ask for changes or 'review ID --reply' to follow up."),
        error.StaleSuggestion => return fail(5, "The suggestion changed. Read it again before retrying."),
        error.SuggestionHistory => return fail(2, "Use 'show ID --history' with an inbox or outbox suggestion ID."),
        error.ExternalEdit => return fail(2, "To edit another project's records, select its checkout with --root DIR."),
        error.ProjectEdit => return fail(2, "A project ID selects a checkout. Give 'edit' a record or suggestion ID."),
        error.InvalidSlug => return fail(2, "Use lowercase letters, digits and internal hyphens for a slug. Full IDs are reserved."),
        error.NotPending => return fail(4, "This action requires a pending suggestion."),
        error.AcceptanceDisabled => return fail(2, "Acceptance is disabled in this checkout. See 'lorebin policy'."),
        error.RuleOwner => return fail(1, "Only the project owner can edit, replace or override a rule. Add a separate rule or suggest the change with --inbox."),
        error.RuleApproval => return fail(2, "This would approve a rule. Leave it pending unless the choice is authorized. Use --type rule only for an approved choice."),
        error.RuleTarget => return fail(2, "Choose a local task or fact for --into. Rules require separate review."),
        error.StaleMerge => return fail(5, "The checkout, Git state, record or evidence changed. Run 'accept ID --into RECORD --preview' again."),
        error.StaleReservation => return 5,
        error.WrongCheckout => return fail(4, "Retry in the checkout where acceptance started."),
        error.SuggestionConflict => return fail(4, "The record conflicts with this suggestion's acceptance. Check the target and suggestion ID."),
        error.LegacyProject => return fail(2, "This project has no ID. Run 'lorebin project --upgrade'."),
        error.UnsupportedRegistryVersion => return fail(1, "Unsupported project registry version. Keep registry.sqlite and use a compatible Lorebin version."),
        error.DoctorProblems, error.RemovalBlocked => 2,
        error.RecordOnly => return fail(2, "Use 'remove' with a local record ID or slug. Select the checkout with --root DIR."),
        error.NoProject => return fail(3, "No Lorebin project found. Run 'lorebin project --init'."),
        error.ProjectUnavailable => return fail(3, "Project unavailable. Check 'lorebin project --list' or choose a checkout with 'lorebin project --prefer DIR'."),
        error.MissingRecord, error.FileNotFound => return fail(3, "Record or path not found."),
        error.Ambiguous => return 4,
        error.SkillConflict, error.PossibleDuplicate, error.SuggestionType => 4,
        error.GitFailed => return fail(1, "Git could not list the project's files, so Lorebin cannot tell which ones Git ignores."),
        error.StaleRevision => return fail(5, "Revision changed. Read the record again before updating it."),
        else => {
            if (err != error.WriteFailed or (stdout.err orelse err) != error.BrokenPipe)
                diagnostic(.red, "lorebin: {t}", .{err});
            return 1;
        },
    };
    stdout.interface.flush() catch |err| {
        if ((stdout.err orelse err) != error.BrokenPipe) return err;
        if (code == 0) return 1;
    };
    if (code == 4 and args.topic == .skill) diagnostic(.red, "Skill conflict. Review the reported paths before trying again.", .{});
    return code;
}

fn runSkill(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const action = try args.action(enum { show, setup, remove, status, hook }, .show);
    if (action == .hook or action == .show) {
        const agent = if (action == .hook) try args.once("--agent") else null;
        const reader = if (agent) |name| std.meta.stringToEnum(skill.Agent, name) orelse return error.InvalidInput else null;
        try args.done();
        const text = if (action == .hook) try skill.notice(init.arena.allocator(), init.io, reader) else skill.guide;
        return if (out.json) out.result(text) else out.term.writer.writeAll(text);
    }
    var options: skill.Options = .{ .root = root };
    options.project = args.remove("--project") != null;
    options.dry_run = args.remove("--dry-run") != null;
    options.force = args.remove("--force") != null;
    options.hook = args.remove("--no-hook") == null;
    while (try args.option("--agent")) |name| {
        options.agents.insert(std.meta.stringToEnum(skill.Agent, name) orelse return error.InvalidInput);
    }
    try args.done();
    if ((root != null and !options.project) or (options.force and action != .setup) or
        (options.dry_run and action == .status)) return error.InvalidInput;

    const report = try skill.manage(init, std.meta.stringToEnum(skill.Action, @tagName(action)).?, options);
    try out.render(init.arena.allocator(), report);
    if (report.conflict) return error.SkillConflict;
}

fn runProject(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const action = args.topic.project;
    const arena = init.arena.allocator();
    if (action == .show or action == .init or action == .upgrade or action == .fork) {
        try args.done();
        var project = try Project.open(arena, init.io, root, action == .init);
        defer project.close();
        if (action == .upgrade or action == .fork) {
            const client = try args.session(init, project);
            defer client.close();
            if (try client.shared()) return error.AccessDenied;
            try project.assignId(action == .fork);
            if (action == .fork) try client.state.exec("BEGIN IMMEDIATE; DELETE FROM settings; DELETE FROM releases; DELETE FROM retired; DELETE FROM grants; DELETE FROM attempts; DELETE FROM receipts; DELETE FROM reports; DELETE FROM proposals; DELETE FROM events; DELETE FROM versions; DELETE FROM intent; COMMIT");
        }
        const registry = Registry.openLocal(init, project);
        defer if (registry) |r| r.close();
        if (action == .init) {
            if (out.json) return out.result(.{ .path = ".lorebin/records" });
            try out.term.writer.writeAll("Initialized ");
            return terminal.line(out.term, .bold, ".lorebin/records/", .{});
        }
        return out.projectInfo(project, registry);
    }

    if (action == .connections or action == .connect or action == .disconnect or action == .scope) {
        const project = try Project.open(arena, init.io, root, false);
        defer project.close();
        const id = project.id orelse return error.LegacyProject;
        if (action == .scope) {
            const update = if (args.values.items.len == 0) null else std.meta.stringToEnum(Registry.Scope, args.take()) orelse return error.InvalidInput;
            try args.done();
            const registry = try Registry.open(init, project, update != null);
            defer registry.close();
            const scope = try registry.searchScope(project, update);
            if (out.json) return out.result(.{ .scope = scope });
            return terminal.line(out.term, .bold, "{t}", .{scope});
        }
        if (action == .connections) {
            try args.done();
            const registry = try Registry.open(init, project, false);
            defer registry.close();
            const suggested = try project.suggestedConnections();
            const enabled = try registry.projectIds(project);
            if (out.json) return out.result(.{ .suggested = suggested, .enabled = enabled });
            var list = out.list();
            const names = try registry.slugs();
            for ([_][]const Str{ suggested, enabled }, 0..) |targets, i| {
                for (targets) |target| {
                    const path = try registry.location(target);
                    try list.item(target, if (i == 0) "suggested" else "enabled", if (i == 0) .yellow else .green, path);
                    if (names.forCheckout(target, path)) |slug| try list.idField("Slug", slug);
                }
            }
            return;
        }
        const name = try args.one();
        const registry = try Registry.open(init, project, true);
        defer registry.close();
        const target = if (Project.isProjectRef(name)) try registry.projectId(name) else blk: {
            if (mem.findAny(u8, name, "/\\") == null) return error.InvalidInput;
            const peer = try Project.open(arena, init.io, name, false);
            defer peer.close();
            const peer_id = peer.id orelse return error.LegacyProject;
            const registered = try Registry.open(init, peer, true);
            registered.close();
            break :blk peer_id;
        };
        if (mem.eql(u8, id, target)) return error.InvalidInput;
        const enabled = action == .connect;
        try registry.setConnection(project, target, enabled);
        if (out.json) return out.result(.{ .target = target, .enabled = enabled });
        var list = out.list();
        return list.item(target, if (enabled) "enabled" else "disabled", if (enabled) .green else .dim, null);
    }

    if (root != null) return error.InvalidInput;
    switch (action) {
        .prefer => {
            const project = try Project.open(arena, init.io, try args.one(), false);
            defer project.close();
            if (project.id == null) return error.LegacyProject;
            const registry = try Registry.open(init, project, true);
            defer registry.close();
            try registry.prefer(project);
            return out.projectInfo(project, registry);
        },
        .forget => {
            const dir = try args.one();
            const registry = try Registry.open(init, null, true);
            defer registry.close();
            const path = try registry.forget(dir);
            if (out.json) return out.result(.{ .path = path });
            try out.term.writer.writeAll("Forgot ");
            return terminal.line(out.term, .bold, "{s}", .{path});
        },
        .list, .discover => {
            const dir = if (action == .discover) try args.one() else blk: {
                try args.done();
                break :blk null;
            };
            const registry = try Registry.open(init, null, action == .discover);
            defer registry.close();
            const entries = if (dir) |path| try registry.discover(path) else try registry.list();
            const names = try registry.slugs();
            for (entries) |*e| e.slug = names.forCheckout(e.id, e.path);
            if (out.json) return out.result(entries);
            var list = out.list();
            for (entries) |e| {
                const preferred = e.preferred orelse false;
                const label: Str = if (!e.available) "unavailable" else if (preferred) "preferred" else "available";
                try list.item(e.id, label, if (e.available) .green else .yellow, e.path);
                if (e.slug) |slug| try list.idField("Slug", slug);
                if (!e.available and preferred) try list.field("Preferred", "yes");
            }
        },
        else => unreachable,
    }
}

fn comparisonOptions(arena: mem.Allocator, args: *Args) !evidence.Options {
    var options: evidence.Options = .{};
    inline for (.{ "tool", "dependency" }) |kind| {
        const values = if (comptime mem.eql(u8, kind, "tool")) &options.tools else &options.dependencies;
        while (try args.option("--" ++ kind)) |pair| {
            const name, const value = evidence.version(pair) catch return invalid("Use --{s} NAME=VERSION.", .{kind});
            if (try values.fetchPut(arena, name, value) != null) return invalid("Supply only one --{s} version for {s}.", .{ kind, name });
        }
    }
    return options;
}

fn showStale(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    var options = try comparisonOptions(project.arena, args);
    options.since = try args.once("--since");
    const limit = try args.limit();
    if (args.values.items.len != 0) return invalid("Remove {s} from 'doctor --stale'. Use 'show ID --evidence' for a single record.", .{args.values.items[0]});
    const reports = try evidence.stale(project, init.environ_map, options);
    const shown = reports[0..@min(limit orelse reports.len, reports.len)];
    if (out.json) return out.result(shown);
    if (shown.len == 0) return out.term.writer.writeAll("No changed verification conditions found.\n");
    var list = out.list();
    for (shown) |report| {
        try list.header(report.id, "stale", .yellow, report.title, null);
        try list.field("Last check", report.at orelse report.verified orelse "Not recorded");
        try list.warningField("Recheck", try report.warning(project.arena), null);
    }
    try list.omitted(reports.len - shown.len, .record, false);
}

fn showEvidence(init: std.process.Init, project: Project, record: Record, options: evidence.Options, out: Output) !void {
    const arena = project.arena;
    const report = try evidence.inspect(project, init.environ_map, try .fromRecord(arena, record), options);
    if (out.json) return out.result(report);
    var list = out.list();
    try list.record(record.summary);
    try list.field("Last check", report.at orelse report.verified orelse "Not recorded");
    if (report.at != null) {
        try list.field("Commit", report.commit orelse "Unavailable");
        try list.field("Local edits", if (report.local_edits) |dirty| if (dirty) "Yes" else "No" else "Unknown");
    }
    for (report.changed) |condition| try list.warningField("Changed", try condition.describe(arena), null);
    for (report.unknown) |condition| try list.field("Unknown", try condition.describe(arena));
    for (report.unchanged) |condition| try list.field("Unchanged", try condition.describe(arena));
    try list.field("Path", report.path);
}

fn readContext(init: std.process.Init, project: Project, args: *Args) !graph.Context {
    const arena = project.arena;
    const comparison = try comparisonOptions(arena, args);
    var context: std.ArrayList(model.Condition) = .empty;
    while (try args.option("--context")) |value| try model.Condition.add(&context, arena, value);
    return .{ .project = project, .env = init.environ_map, .conditions = context.items, .comparison = comparison };
}

fn versionContext(context: graph.Context) !graph.Context {
    const arena = context.project.arena;
    var conditions: std.ArrayList(model.Condition) = .empty;
    try conditions.appendSlice(arena, context.conditions);
    inline for (.{ "tools", "dependencies" }, .{ "tool.", "dependency." }) |field, prefix| {
        var it = @field(context.comparison, field).iterator();
        while (it.next()) |pair| {
            const name = try mem.concat(arena, u8, &.{ prefix, pair.key_ptr.* });
            if (!model.validName(name)) continue;
            for (conditions.items) |c| if (eq(c.name, name)) return error.InvalidInput;
            try conditions.append(arena, .{ .name = name, .value = pair.value_ptr.* });
        }
    }
    var result = context;
    result.conditions = conditions.items;
    return result;
}

fn parseLinkField(name: Str) !Record.LinkField {
    return Record.LinkField.parseVerb(name) orelse invalid("Unknown link verb '{s}'. Run 'lorebin link --help' to see the verbs.", .{name});
}

fn inferLink(project: Project, from: Record.Kind, to: Str) !Record.Link {
    const ref = try Record.Link.fromReference(.SOURCE, to, 0);
    const target = try project.read(try project.resolve(ref.target));
    const relation = Record.Relation.suggest(from, target.summary.type);
    if (ref.properties.revision) |pin| {
        if (relation != .SUPPORTS) return invalid("For a pinned citation, use 'link SOURCE based-on TARGET@HASH'.", .{});
        if (!eq(target.summary.revision, pin)) return error.StaleRevision;
    }
    return .{ .kind = relation.field(), .target = target.summary.id, .line = 0, .properties = ref.properties };
}

fn newLink(refs: *Registry.References, from: Record.Kind, field: ?Record.LinkField, to: Str, flags: Record.LinkProperties) !Record.Link {
    var link = if (field) |key| try resolveLink(refs, key, to) else try inferLink(refs.local, from, to);
    if (!flags.hasFlags()) return link;
    const relation = link.kind.typed() orelse return invalid("Use relation properties with a typed link.", .{});
    link.properties.setFlags(flags, true);
    if (relation.propertyIssue(link.properties)) |reason| return invalid("{s}.", .{reason});
    return link;
}

fn resolveLink(refs: *Registry.References, kind: Record.LinkField, value: Str) !Record.Link {
    const project = refs.local;
    var link = try Record.Link.fromReference(kind, value, 0);
    link.target = if (kind == .SOURCE) try refs.resolveTarget(link.target) else try project.resolve(link.target);
    if (link.properties.revision) |rev| {
        const qualified = Project.qualified(link.target);
        const foreign = qualified != null and !eq(qualified.?.project, project.id orelse "");
        const other = if (foreign) try refs.external(qualified.?.project) else project;
        defer if (foreign) other.close();
        const rec = try other.read(if (qualified) |t| t.id else link.target);
        if (!eq(rec.summary.revision, rev)) return error.StaleRevision;
    }
    return link;
}

fn existingLink(refs: *Registry.References, original: Record, kind: ?Record.LinkField, to: Str, flags: Record.LinkProperties) !Record.Link {
    const ref = try Record.Link.fromReference(kind orelse .SOURCE, to, 0);
    const target = if (Project.isId(ref.target) or Project.qualified(ref.target) != null) ref.target else try refs.resolveTarget(ref.target);
    var found: ?Record.Link = null;
    for (original.links) |link| {
        if (link.kind == .ORIGIN or !eq(link.target, target) or !link.properties.includesFlags(flags)) continue;
        if (kind) |only| if (link.kind != only) continue;
        if (ref.properties.revision) |rev| if (!eq(link.properties.revision orelse "", rev)) continue;
        if (found) |other| {
            if (other.kind != link.kind)
                return invalid("Both '{s}' and '{s}' link these memories. Use 'unlink SOURCE VERB TARGET'.", .{ other.kind.verb(), link.kind.verb() });
            if (!eq(link.properties.revision orelse "", other.properties.revision orelse ""))
                return invalid("Several revisions are linked. Use 'unlink SOURCE {s} TARGET@HASH'.", .{link.kind.verb()});
        }
        found = link;
    }
    return found orelse invalid("No matching link from {s} to {s}. Check the direction with 'show {s} --full'.", .{ original.summary.id, to, original.summary.id });
}

fn runLink(args: *Args, refs: *Registry.References, out: Output) !void {
    const project = refs.local;
    const remove = args.topic == .unlink;
    const preview = args.remove("--dry-run") != null;
    var flags: Record.LinkProperties = .{};
    inline for (Record.LinkProperties.flag_names) |key| @field(flags, key) = args.remove("--" ++ key) != null;
    const revision = try args.once("--revision");
    const values = args.values.items;
    if (values.len != 2 and values.len != 3) return invalid("Use 'lorebin {s} SOURCE [VERB] TARGET'.", .{args.verb});
    for (values[0..args.flag_end]) |arg| if (mem.startsWith(u8, arg, "-")) return error.InvalidInput;
    const verb = if (values.len == 3) try parseLinkField(try singleLine(values[1])) else null;
    if (verb == .ORIGIN) return invalid("Origin is recorded when the memory is created.", .{});
    const from = switch (try editTarget(refs, try singleLine(values[0]))) {
        .record => |id| id,
        .suggestion => return invalid("Link a saved memory after accepting the suggestion.", .{}),
    };
    const original = try project.read(from);
    if (revision) |rev| if (!eq(rev, original.summary.revision)) return error.StaleRevision;
    const to = try singleLine(values[values.len - 1]);
    var link = if (remove) try existingLink(refs, original, verb, to, flags) else try newLink(refs, original.summary.type, verb, to, flags);
    if (!remove and eq(from, link.target)) return invalid("Choose two different memories.", .{});
    var edits: std.ArrayList(Record.Edit) = .empty;
    if (remove) {
        try edits.append(project.arena, try link.edit(project.arena, .remove));
        link.properties.setFlags(flags, false);
    } else {
        for (original.links) |old| {
            if (link.sameEdge(old)) link.properties.setFlags(old.properties, true);
        }
        for (original.links) |old| {
            if (link.sameEdge(old) and !old.properties.includesFlags(link.properties))
                try edits.append(project.arena, try old.edit(project.arena, .remove));
        }
    }
    if (!remove or flags.hasFlags()) try edits.append(project.arena, try link.edit(project.arena, .add));
    const target = try link.display(project.arena);
    const updated = try project.prepareUpdate(original, edits.items);
    const changed = !eq(updated.summary.revision, original.summary.revision);
    var result = original.summary;
    if (preview) {
        if (changed) try Catalog.validateEdit(project, original, updated);
        try project.validateLinks(updated);
        try @import("Workflow.zig").validateWrite(original, updated);
    } else if (changed) {
        const client = try args.session(refs.init, project);
        defer client.close();
        if (try client.shared()) try Catalog.validateEdit(project, original, updated);
        const reply = try client.send(.{ .op = .update, .id = from, .revision = original.summary.revision, .text = updated.text });
        result = reply.record orelse return error.InvalidResponse;
    }
    if (out.json) return out.result(.{
        .source = from,
        .relation = link.kind.verb(),
        .target = link.target,
        .target_revision = link.properties.revision,
        .properties = link.properties,
        .revision = result.revision,
        .operation = args.verb,
        .dry_run = preview,
        .already_linked = !remove and !changed,
        .changed = changed and !preview,
    });
    if (out.quiet) return out.printId(from);
    const suffix: Str = if (!changed) " (already linked)" else if (remove and flags.hasFlags())
        if (preview) " (would update)" else " (updated)"
    else if (preview)
        if (remove) " (would remove)" else " (would add)"
    else if (remove) " (removed)" else "";
    try out.term.writer.print("{s} {s} {s}{s}\n", .{ from, link.kind.verb(), target, suffix });
}

fn runGraph(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    const arena = project.arena;
    const context = try versionContext(try readContext(init, project, args));
    if (args.topic == .resolve) {
        const result = try graph.resolve(try args.one(), context);
        return out.render(arena, result);
    }
    const relation = if (try args.once("--relation")) |name| try parseLinkField(name) else null;
    const view: graph.View = if (args.topic.show == .trace) .trace else .direct;
    const brief = view == .trace and args.remove("--brief") != null;
    const depth = if (view == .direct) 1 else try args.count("--depth", 0) orelse 2;
    const limit = try args.limit() orelse 30;
    const id = try project.resolve(try args.one());
    const result = try graph.traverse(id, context, view, relation, depth, limit);
    if (brief and out.json) return out.result(.{ .matches = try result.briefMatches(arena), .omitted = result.omitted });
    if (view == .trace and !out.json) {
        if (out.quiet) {
            for (result.matches) |node| try out.printId(node.record.id);
            return;
        }
        var rows = out.list();
        return result.printTrace(arena, &rows, brief);
    }
    return out.render(arena, result);
}

fn lookupOptions(comparison: evidence.Options, limit: ?usize, bytes: ?usize) memory.Options {
    var options: memory.Options = .{ .comparison = comparison };
    if (limit) |n| options.limit = n;
    if (bytes) |n| options.max_bytes = n;
    return options;
}

fn runSimilar(init: std.process.Init, args: *Args, root: ?Str, out: Output, selection: Registry.Selection, limit: ?usize) !void {
    const arena = init.arena.allocator();
    if (try args.once("--id")) |ref| {
        if (args.values.items.len != 0) return invalid("Use either --id ID or a title with optional --file and --type filters.", .{});
        return runItem(init, root, out, ref, .{ .similar = .{ .selection = selection, .limit = limit } }, .{});
    }
    var files: std.ArrayList(Str) = .empty;
    while (try args.option("--file")) |path| try files.append(arena, try recordPath(arena, path));
    const query: index.SimilarQuery = .{ .kind = try args.recordType(), .files = files.items, .title = try args.one() };
    const current = try openCheckout(init, root, selection.allowsNoProject());
    defer if (current) |p| p.close();
    const registry = if (selection.allowsNoProject()) try Registry.open(init, current, false) else Registry.openLocal(init, current.?);
    defer if (registry) |r| r.close();
    return printSimilar(init, current, registry, .{ .selection = selection, .query = query, .limit = limit }, out);
}

fn runExactRecall(init: std.process.Init, args: *Args, project: Project, out: Output, limit: ?usize) !void {
    const subject = try args.once("--subject");
    const context = try readContext(init, project, args);
    if (try args.once("--run")) |run_id| {
        if (limit != null) return error.InvalidInput;
        const q = @import("measurements.zig").Query{ .run = run_id, .producer = try args.once("--producer") orelse return error.InvalidInput, .subject = subject orelse return error.InvalidInput, .metric = try args.once("--metric") orelse return error.InvalidInput, .event = try args.once("--event"), .from = try args.once("--from"), .to = try args.once("--to"), .conditions = context.conditions };
        try args.done();
        const result = try @import("measurements.zig").read(project, q);
        if (out.json) return out.result(result);
        if (result.value) |value| try out.term.writer.print("{d}{s}{s}\n", .{ value, if (result.unit == null) "" else " ", result.unit orelse "" }) else try out.term.writer.print("{t}\n", .{result.status});
        for (result.sources) |item| try out.term.writer.print("{s}  {s}  {d} {s}\n", .{ item.id, item.event, item.value, item.unit orelse "" });
        return;
    }
    if (try args.once("--line")) |location| {
        if (subject != null or context.conditions.len != 0) return invalid("Use --line without --subject or --context.", .{});
        const options = lookupOptions(context.comparison, limit, try args.count("--max-bytes", 0));
        try args.done();
        const path, const digits = mem.cutScalarLast(u8, location, ':') orelse return error.InvalidLocation;
        return recallLine(init, project, out, path, digits, options);
    }
    const candidate = subject orelse try args.one();
    if (subject != null) try args.done();
    const catalog = try graph.select(project, candidate, true);
    return out.render(project.arena, try graph.recall(catalog, candidate, try versionContext(context), limit orelse 10));
}

fn runRecall(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const arena = init.arena.allocator();
    var selection = try args.selection(arena);
    const limit = try args.limit();
    if (args.remove("--similar") != null) return runSimilar(init, args, root, out, selection, limit);
    if (selection.mode == .worktrees) return invalid("Use --worktrees with recall --similar. Use --local for this checkout.", .{});
    const steps = try args.count("--depth", 1);
    if (steps != null and selection.mode != .connected) return invalid("Use --depth with --connected.", .{});
    const current = try openCheckout(init, root, selection.allowsNoProject());
    defer if (current) |p| p.close();
    if (args.flagIndex("--run") != null or args.flagIndex("--subject") != null or args.flagIndex("--context") != null or args.flagIndex("--line") != null) {
        if (selection.mode != null and selection.mode != .local) return invalid("Line, subject and run lookups are local.", .{});
        return runExactRecall(init, args, current.?, out, limit);
    }

    const view = try args.action(Search.View, .normal);
    const broad = args.remove("--broad") != null or view == .full;
    const bytes = try args.count("--max-bytes", 0);
    if (view == .titles and bytes != null) return invalid("Use --limit to cap titles and omit --max-bytes.", .{});
    const comparison = if (broad or view == .titles) evidence.Options{} else try comparisonOptions(arena, args);
    const kind = try args.recordType();
    var query: index.Query = .{
        .kind = kind,
        .status = try args.statusFilter(kind),
        .tag = try args.once("--tag"),
    };
    const filtered = query.kind != null or query.status != null or query.tag != null;
    const local_context = if (!broad and !filtered and view != .titles and (selection.mode == null or selection.mode == .local))
        try versionContext(.{ .project = current.?, .env = init.environ_map, .conditions = &.{}, .comparison = comparison })
    else
        null;
    if (try args.once("--file")) |value| {
        query.file = verification_history.relativePath(try recordPath(arena, value)) orelse return error.InvalidInput;
        if (args.values.items.len != 0) query.text = try args.one();
    } else {
        const text = mem.trim(u8, try args.raw(), " \t\r\n");
        if (text.len == 0) return error.InvalidInput;
        query.text = text;
        if (local_context != null and model.validName(text) and mem.findScalar(u8, text, '.') != null) {
            const catalog = try graph.select(local_context.?.project, text, true);
            if (catalog.records.count() != 0) {
                if (view == .brief or bytes != null) return invalid("Use --brief and --max-bytes with text or file lookups.", .{});
                return out.render(arena, try graph.recall(catalog, text, local_context.?, limit orelse 10));
            }
        }
    }

    if (selection.mode == .connected and current.?.id == null) return error.LegacyProject;
    const registry = if (selection.mode == null or selection.mode == .local)
        Registry.openLocal(init, current.?)
    else
        try Registry.open(init, current, false);
    defer if (registry) |r| r.close();
    if (selection.mode == null)
        selection.mode = if (registry != null and (registry.?.searchScope(current.?, null) catch .local) == .connected) .connected else .local;
    if (selection.mode == .projects) try selection.resolve(registry.?);

    const options = lookupOptions(comparison, limit, bytes);
    if (!broad) {
        query.budget = .{ .recall = .{ .limit = options.limit, .max_bytes = options.max_bytes, .connected = selection.mode != .local } };
    } else if (view == .titles) {
        query.budget = .{ .titles = limit orelse Search.default_limit };
    } else if (bytes) |n| {
        query.budget = .{ .passage_bytes = n };
    } else if (view == .full) {
        query.budget = .{ .passage_bytes = std.math.maxInt(usize) };
    }
    const projects = if (selection.mode != .local)
        try connected.collect(current, registry.?, selection, steps orelse 1, query)
    else
        null;
    if (broad) {
        const result = if (projects) |p| try retrieval.merge(arena, p.groups, query.budget) else try index.search(current.?, query);
        return Search.render(init, current, registry, result, view, limit, out);
    }
    const results = if (projects) |p| try p.evidence(arena) else try connected.local(current.?, query);
    if (view == .titles) {
        const titles = try retrieval.assemble(arena, results.ranked, .{ .titles = options.limit });
        var coverage = results.coverage;
        if (coverage) |*c| c.record_limit_reached = titles.matches.len < results.ranked.order.len + c.deferred;
        return Search.titles(arena, titles, coverage, results.ranked.weak(options.limit), out);
    }
    var result = try memory.recall(init, current, results, options, view == .brief);
    if (local_context) |context| {
        if (projects == null and options.max_bytes != 0)
            result.attention = try @import("attention.zig").notices(context.project, context.conditions, null, query.file, options.limit);
    }
    return out.render(arena, result);
}

fn recallLine(init: std.process.Init, project: Project, out: Output, path: Str, digits: Str, options: memory.Options) !void {
    if (path.len == 0 or mem.findNone(u8, digits, "0123456789") != null) return error.InvalidLocation;
    const n = std.fmt.parseUnsigned(usize, digits, 10) catch return error.InvalidLocation;
    const line = source.readLine(project, path, n) catch |err| switch (err) {
        error.InvalidInput, error.SymLinkLoop, error.NotDir, error.IsDir, error.StreamTooLong => return error.InvalidLocation,
        else => return err,
    };
    var result = try review.recallLine(project, init.environ_map, line, options);
    result.empty_store = result.matches.len == 0 and result.omitted == 0 and try memory.isEmpty(project);
    if (out.json) return out.result(result);
    try terminal.line(out.term, .bold, "{s}:{d}", .{ result.path, result.line });
    try writeTrace(out, result.history);
    if (result.empty_store) return out.term.writer.writeAll("No recorded engineering memory in this checkout.\n");
    try writeEvidenceMatches(project, out, result);
}

fn runReview(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    const commit_id = try args.once("--commit");
    const staged = args.remove("--staged") != null;
    const unstaged = args.remove("--diff") != null;
    if (@as(u8, @intFromBool(staged)) + @intFromBool(unstaged) + @intFromBool(commit_id != null) != 1)
        return invalid("Choose one of --diff, --staged or --commit COMMIT.", .{});
    const comparison = try comparisonOptions(project.arena, args);
    if (commit_id != null and (comparison.tools.count() != 0 or comparison.dependencies.count() != 0))
        return invalid("Use --tool and --dependency only with --diff or --staged.", .{});
    const options = lookupOptions(comparison, try args.limit(), try args.count("--max-bytes", 0));
    try args.done();
    const target: diff.Target = if (commit_id) |id| .{ .commit = id } else if (staged) .staged else .diff;
    var result = try review.changes(project, init.environ_map, target, options);
    result.empty_store = result.matches.len == 0 and result.omitted == 0 and try memory.isEmpty(project);
    if (out.json) return out.result(result);
    const w = out.term.writer;
    switch (result.mode) {
        .diff => try terminal.line(out.term, .bold, "Unstaged changes (index to working tree)", .{}),
        .staged => try terminal.line(out.term, .bold, "Staged changes (Git index for the next commit)", .{}),
        .commit => {
            const commit = result.commit.?;
            try terminal.line(out.term, .bold, "Commit {s}", .{commit.hash});
            try w.print("{s}\n", .{commit.subject});
            if (commit.body.len > 0) try w.print("\n{s}\n", .{commit.body});
            if (commit.truncated) try w.writeAll("Commit message truncated.\n");
            if (commit.parent) |parent| try w.print("Compared with first parent {s}.\n", .{parent});
            const trace = result.history.?;
            switch (trace.status) {
                .no_reference => try w.writeAll("No task ID in the commit subject.\n"),
                .unknown_task => try w.print("The subject names {s}, which is not a local task.\n", .{trace.reference.?}),
                .found => try w.print("Linked task {s}.\n", .{trace.reference.?}),
                else => unreachable,
            }
        },
    }
    const skipped = result.skipped;
    if (skipped.patch) |reason| {
        try w.writeAll(switch (reason) {
            .too_large => "Skipped the patch because Git output exceeded the size limit.\n",
            .shallow => "Skipped the patch at the shallow history boundary.\n",
            .unmerged => "Skipped the patch because the index contains unmerged paths.\n",
        });
    } else if (result.files.len == 0) {
        if (result.mode != .commit) return w.writeAll("No changes to tracked project files.\n");
        try w.writeAll("No changes to project files.\n");
    } else {
        var total = skipped.files;
        for (result.files) |file| total += @intFromBool(file.skipped == null);
        try w.print("{d} changed {s} in this project.\n", .{ total, if (total == 1) "file" else "files" });
        for (result.files) |file| {
            if (file.skipped) |reason| {
                try w.print("Skipped {s} ({t}).\n", .{ try displayPath(project.arena, file.new_path orelse file.old_path orelse "(invalid path)"), reason });
            } else if (file.old_path != null and file.new_path != null and !mem.eql(u8, file.old_path.?, file.new_path.?)) {
                try w.print("Renamed {s} to {s}.\n", .{ try displayPath(project.arena, file.old_path.?), try displayPath(project.arena, file.new_path.?) });
            }
        }
    }
    if (skipped.files != 0 or skipped.lines != 0)
        try w.print("Skipped files: {d}. Skipped lines: {d}.\n", .{ skipped.files, skipped.lines });
    if (skipped.identifiers) try w.print("Only the first {d} distinct identifiers were searched.\n", .{review.max_review_names});
    if (skipped.candidates) try w.writeAll("Some candidate records were skipped at the search limit.\n");
    if (skipped.patch != null and result.matches.len == 0 and result.omitted == 0) return;
    if (result.empty_store) return w.writeAll("No recorded engineering memory in this checkout.\n");
    try writeEvidenceMatches(project, out, result);
}

fn displayPath(arena: mem.Allocator, path: Str) !Str {
    for (path) |byte| if (byte < 32 or byte == 127) return arena.print("\"{f}\"", .{std.zig.fmtString(path)});
    return path;
}

fn writeTrace(out: Output, trace: Trace) !void {
    const w = out.term.writer;
    switch (trace.status) {
        .unavailable => try w.writeAll("Git history is unavailable for this line.\n"),
        .shallow => try w.writeAll("Git history is incomplete at the shallow clone boundary.\n"),
        .uncommitted => try w.writeAll("This line has uncommitted changes.\n"),
        .no_reference => try w.print("Commit {s} has no task ID prefix.\n", .{trace.commit.?}),
        .unknown_task => try w.print("Commit {s} names {s}, which is not a local task.\n", .{ trace.commit.?, trace.reference.? }),
        .found => try w.print("Commit {s} names task {s}.\n", .{ trace.commit.?, trace.reference.? }),
    }
}

fn writeEvidenceMatches(project: Project, out: Output, result: anytype) !void {
    var list = out.list();
    list.spaced = true;
    const arena = project.arena;
    const w = out.term.writer;
    const reviewing = @TypeOf(result) == review.Review;
    const trace = if (reviewing) result.history orelse Trace{} else result.history;
    if (result.matches.len == 0) {
        if (result.omitted > 0) return w.writeAll("No matching passage fits the byte budget.\n");
        return w.writeAll("No matching evidence in local records.\n");
    }
    try w.writeByte('\n');
    for (result.matches) |match| {
        try list.record(match.record);
        if (match.check) |check| try list.assessment(arena, check);
        if (match.file) |file| try list.field("Related file", file);
        if (match.locations) |locations| {
            const count = @min(4, locations.len);
            for (locations[0..count]) |location| {
                const text = try arena.print("{s}:{d} ({s})", .{ try displayPath(arena, location.path), location.line, location.name });
                try list.field(if (location.side == .old) "Removed" else "Added", text);
            }
            if (locations.len > count) try list.field("Other lines", try arena.print("{d} more in --json", .{locations.len - count}));
            if (match.omitted_locations != 0) try list.field("Omitted lines", try arena.print("{d}", .{match.omitted_locations}));
        }
        if (match.git) |link| {
            const reason = switch (link.relation) {
                .subject => "Named in the commit subject",
                .cites_task => try arena.print("{s}:{d} cites task {s}", .{ link.id, link.line.?, trace.reference.? }),
                .cited_by_task => try arena.print("Task {s}:{d} cites {s}", .{ trace.reference.?, link.line.?, link.id }),
            };
            try list.field("Git link", reason);
        }
        if (match.identifier) |identifier| {
            const terms = try mem.join(arena, ", ", identifier.terms);
            const reason = if (mem.eql(u8, identifier.name, terms)) terms else try arena.print("{s} matched {s}", .{ identifier.name, terms });
            try list.field(if (match.edited_identifier) "Check change" else if (match.git == null) "Text only" else "Text match", reason);
            if (identifier.via) |via| try list.field("Earlier record", try arena.print("{s}:{d}", .{ via.id, via.line }));
        }
        try list.field("Path", try arena.print("{s}:{d}", .{ match.record.path, match.passage.line }));
        try list.passages(match.record, match.context.passages, match.context.omitted);
        if (match.findings) |extra| {
            try list.field("Path", try arena.print("{s}:{d}", .{ match.record.path, extra.line }));
            try list.passage(extra.heading, extra.text);
        }
    }
    try list.omitted(result.omitted, .match, true);
}

fn openCheckout(init: std.process.Init, root: ?Str, allow_missing: bool) !?Project {
    return Project.open(init.arena.allocator(), init.io, root, false) catch |err|
        if (err == error.NoProject and root == null and allow_missing) null else return err;
}

fn openEditor(init: std.process.Init, p: Project, initial: Str) !Str {
    const arena = p.arena;
    const visual = init.environ_map.get("VISUAL") orelse "";
    const command = if (visual.len != 0) visual else init.environ_map.get("EDITOR") orelse return error.NoEditor;
    var parts = try std.process.Args.IteratorGeneral(.{ .single_quotes = true }).init(arena, command);
    defer parts.deinit();
    var argv: std.ArrayList(Str) = .empty;
    while (parts.next()) |arg| try argv.append(arena, arg);
    if (argv.items.len == 0) return error.NoEditor;
    const cache = try p.meta.createDirPathOpen(p.io, "cache", .{ .open_options = .{ .follow_symlinks = false } });
    defer cache.close(p.io);
    const name = try arena.print("edit-{s}.md", .{try Project.newId(arena, p.io)});
    const file = try cache.createFile(p.io, name, .{
        .exclusive = true,
        .permissions = if (@hasDecl(Io.File.Permissions, "fromMode")) .fromMode(0o600) else .default_file,
    });
    defer cache.deleteFile(p.io, name) catch {};
    {
        defer file.close(p.io);
        try file.writeStreamingAll(p.io, initial);
    }
    try argv.append(arena, try cache.realPathFileAlloc(p.io, name, arena));
    var child = std.process.spawn(p.io, .{ .argv = argv.items, .stdout = .{ .file = .stderr() } }) catch return error.EditorFailed;
    if (!(try child.wait(p.io)).success()) return error.EditorFailed;
    const edited = try cache.openFile(p.io, name, .{ .follow_symlinks = false });
    defer edited.close(p.io);
    var reader = edited.readerStreaming(p.io, &.{});
    return checkedBody(try reader.interface.allocRemaining(arena, .unlimited));
}

fn checkedBody(body: Str) !Str {
    if (mem.trim(u8, body, " \t\r\n").len == 0 or !std.unicode.utf8ValidateSlice(body)) return error.InvalidInput;
    return body;
}

const Input = union(enum) {
    message: Str,
    stdin,
    editor,

    fn withEditor(args: *Args) !?Input {
        return if (args.remove("--edit") != null) .editor else parse(args);
    }

    fn parse(args: *Args) !?Input {
        if (args.remove("--stdin") != null) return .stdin;
        const message = try args.optionValue("--message") orelse return null;
        return .{ .message = try checkedBody(message) };
    }

    fn read(input: Input, init: std.process.Init, project: Project) !Str {
        return switch (input) {
            .editor => openEditor(init, project, ""),
            .message => |m| m,
            .stdin => blk: {
                var stdin = Io.File.stdin().readerStreaming(project.io, &.{});
                break :blk checkedBody(try stdin.interface.allocRemaining(project.arena, .unlimited));
            },
        };
    }
};

fn checkedItem(value: Str) !Str {
    if (!Record.validListItem(value)) return error.InvalidInput;
    return value;
}

fn captureVerification(init: std.process.Init, args: *Args, project: Project) !verification_history.Capture {
    const when = try args.option("--verified") orelse return .{};
    if (verification_history.validDate(when)) return .{ .date = when };
    if (!mem.eql(u8, when, "now")) return error.InvalidInput;
    return captureNow(init, args, project);
}

fn captureNow(init: std.process.Init, args: *Args, project: Project) !verification_history.Capture {
    var supplied = Io.Writer.Allocating.init(project.arena);
    var inputs: std.ArrayList(Str) = .empty;
    inline for (.{ "tool", "dependency", "input" }) |kind| {
        while (try args.option("--" ++ kind)) |value| {
            var item = value;
            if (comptime mem.eql(u8, kind, "input")) {
                if (mem.find(u8, value, "<!--") != null) return error.InvalidInput;
                item = verification_history.relativePath(try recordPath(project.arena, value)) orelse return error.InvalidInput;
                try inputs.append(project.arena, item);
            } else {
                _ = try evidence.version(value);
            }
            try supplied.writer.print("\n- Supplied " ++ kind ++ ": {s}", .{item});
        }
    }
    return verification_history.Capture.now(project, init.environ_map, supplied.written(), inputs.items);
}

fn recordVerification(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    const revision = try args.once("--revision");
    const observed = try captureNow(init, args, project);
    const id = try project.resolve(try args.one());
    const old = try project.read(id);
    if (revision) |rev| if (!eq(rev, old.summary.revision)) return error.StaleRevision;
    const capture = try observed.withFiles(project, old.files);
    const updated = try project.revised(old, &.{
        .{ .field = .{ .key = "VERIFIED", .value = capture.date.? } },
        .{ .new_section = capture.conditions.? },
    });
    const client = try args.session(init, project);
    defer client.close();
    return client.publish(out, .{ .op = .update, .id = id, .revision = old.summary.revision, .text = updated.text, .verified = capture.date }, false);
}

const link_options = blk: {
    @setEvalBranchQuota(5000);
    var options: [commands.creation_links.len]struct { Str, Record.LinkField } = undefined;
    for (commands.creation_links, &options) |kind, *opt| opt.* = .{ "--" ++ kind.name(.option), kind };
    break :blk options;
};

fn checkDuplicates(project: Project, registry: ?Registry, title: Str, kind: Record.Kind, files: []const Str, out: Output) !void {
    const matches = try index.duplicates(project, registry, title, kind, files);
    if (matches.len == 0) return;
    if (out.json) {
        try out.result(.{ .duplicates = matches });
    } else {
        diagnostic(.yellow, "Possible duplicates. Nothing saved. Review with 'show ID' or omit --check for distinct work.", .{});
        for (matches) |hit| terminal.diagnosticCandidate(hit.id, hit.title);
    }
    return error.PossibleDuplicate;
}

const attributes = [_]struct { Str, Str }{
    .{ "subject", "SUBJECT" }, .{ "context", "CONTEXT" },
    .{ "data", "DATA" },       .{ "command", "COMMAND" },
};

fn writeAttributes(args: *Args, arena: mem.Allocator, writer: *Io.Writer, kind: Record.Kind) !void {
    const unit = try args.once("--unit");
    if (args.flagIndex("--metric") != null) {
        if (kind != .note) return invalid("--metric requires --type note. Use --data for other structured information.", .{});
        if (args.flagIndex("--data") != null) return invalid("Supply --data or --metric.", .{});
        var obj: std.json.ObjectMap = .empty;
        while (try args.option("--metric")) |pair| {
            const field = try model.Condition.parse(pair);
            const number = std.fmt.parseFloat(f64, field.value) catch return error.InvalidInput;
            if (!std.math.isFinite(number)) return invalid("Use --metric NAME=NUMBER with a finite number.", .{});
            const entry = try obj.getOrPut(arena, field.name);
            if (entry.found_existing) return invalid("Duplicate metric {s}.", .{field.name});
            const value: std.json.Value = if (std.fmt.parseInt(i64, field.value, 10)) |i| .{ .integer = i } else |_| .{ .float = number };
            entry.value_ptr.* = if (unit) |u| blk: {
                var quantity: std.json.ObjectMap = .empty;
                try quantity.put(arena, "value", value);
                try quantity.put(arena, "unit", .{ .string = try checkedItem(u) });
                break :blk .{ .object = quantity };
            } else value;
        }
        try writer.print("- DATA: {s}\n", .{try std.json.Stringify.valueAlloc(arena, std.json.Value{ .object = obj }, .{})});
    } else if (unit != null) return invalid("Supply --unit with --metric.", .{});
    inline for (attributes) |attribute| {
        const name, const key = attribute;
        while (try args.option("--" ++ name)) |value| {
            const text = if (comptime mem.eql(u8, key, "DATA")) (try model.Data.parse(arena, value)).bytes else try attributeValue(value);
            try writer.print("- " ++ key ++ ": {s}\n", .{text});
        }
    }
}

fn attributeValue(text: Str) !Str {
    if (mem.find(u8, text, "<!--") != null or mem.findAny(u8, text, "\r\n\x00") != null) return error.InvalidInput;
    return text;
}

fn appendLink(arena: mem.Allocator, links: *std.ArrayList(Record.Link), link: Record.Link) !void {
    for (links.items) |*old| {
        if (!old.sameEdge(link)) continue;
        old.properties.setFlags(link.properties, true);
        return;
    }
    try links.append(arena, link);
}

fn createEntry(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    const arena = project.arena;
    const target = try args.once("--to");
    const inbox = args.remove("--inbox") != null;
    if (inbox and target != null) return invalid("Choose --inbox for a local suggestion or --to PROJECT to send it elsewhere.", .{});
    const queued = inbox or target != null;
    const private = !queued and args.remove("--draft") != null;
    const producer = try args.once("--producer");
    const run_id = try args.once("--run");
    const event = try args.once("--event");
    if ((producer == null) != (run_id == null) or event != null and producer == null) return error.InvalidInput;
    const check = target == null and args.remove("--check") != null;
    var files: std.ArrayList(Str) = .empty;
    const measurement = producer != null or args.flagIndex("--metric") != null or args.flagIndex("--command") != null;
    const kind = try args.recordType() orelse if (measurement) Record.Kind.note else Record.Kind.task;
    const required = kind == .task and args.remove("--require-check") != null;
    const review_mode = if (kind == .task) try args.once("--review") else null;
    if (review_mode) |mode| {
        if ((std.meta.stringToEnum(api.Review, mode) orelse .none) == .none)
            return invalid("Use --review human, independent or both.", .{});
    }
    const input = try Input.withEditor(args);
    var refs: Registry.References = .{
        .init = init,
        .local = project,
        .registry = if (queued) null else Registry.openLocal(init, project),
    };
    defer if (refs.registry) |r| r.close();
    var properties = Io.Writer.Allocating.init(arena);
    if (required) try properties.writer.writeAll("- CHECK: required\n");
    if (review_mode) |mode| try properties.writer.print("- REVIEW: {s}\n", .{mode});
    if (producer) |author| {
        try properties.writer.print("- PRODUCER: {s}\n- RUN: {s}\n", .{ try checkedItem(author), try checkedItem(run_id.?) });
        if (event) |sample| try properties.writer.print("- EVENT: {s}\n", .{try checkedItem(sample)});
    }
    if (!queued) if (try args.option("--slug")) |slug| {
        try properties.writer.print("- SLUG: {s}\n", .{try checkedItem(slug)});
    };
    if (target == null) {
        var links: std.ArrayList(Record.Link) = .empty;
        while (try args.option("--link")) |to| {
            try appendLink(arena, &links, try newLink(&refs, kind, null, to, .{}));
        }
        for (link_options) |option| {
            const flag, const field = option;
            if (queued and field == .SOURCE) continue;
            if (field == .@"DEPENDS-ON" and kind != .task and args.flagIndex(flag) != null)
                return invalid("The {s} flag expects task -> task.", .{flag});
            while (try args.option(flag)) |value| {
                try appendLink(arena, &links, try newLink(&refs, kind, field, value, .{}));
            }
        }
        inline for (Record.LinkProperties.flag_names) |key| {
            var flags: Record.LinkProperties = .{};
            @field(flags, key) = true;
            while (try args.option("--" ++ key)) |value| {
                try appendLink(arena, &links, try newLink(&refs, kind, null, value, flags));
            }
        }
        inline for (.{ "--tag", "--file" }, .{ "TAGS", "FILES" }) |flag, key| {
            var first = true;
            while (try args.option(flag)) |value| {
                if (first) try properties.writer.writeAll("- " ++ key ++ ": ") else try properties.writer.writeAll(", ");
                var resolved = try checkedItem(value);
                if (comptime eq(flag, "--file")) {
                    resolved = verification_history.relativePath(try recordPath(arena, resolved)) orelse return error.InvalidInput;
                    if (check) try files.append(arena, resolved);
                }
                try properties.writer.writeAll(resolved);
                first = false;
            }
            if (!first) try properties.writer.writeByte('\n');
        }
        for (links.items) |link| try properties.writer.print("- {t}: {s}\n", .{ link.kind, try link.reference(arena) });
    }

    try writeAttributes(args, arena, &properties.writer, kind);
    if (!queued) if (try args.option("--origin")) |value| {
        const origin = if (Project.qualified(value) != null) value else try refs.resolveTarget(value);
        try properties.writer.print("- ORIGIN: {s}\n", .{origin});
    };
    const capture: verification_history.Capture = if (queued) .{} else try captureVerification(init, args, project);
    if (capture.date) |date| try properties.writer.print("- VERIFIED: {s}\n", .{date});
    const scope = try args.once("--scope");
    const recheck = try args.once("--recheck");
    const rationale = try args.once("--rationale");
    const support = try args.once("--evidence");
    const next = try args.once("--next");
    const source_ref = if (queued) try args.once("--source") else null;
    const resubmit = queued and args.remove("--resubmit") != null;
    if (target) |name| {
        if (!Project.isProjectRef(name) or source_ref == null or input == null)
            return invalid("Use 'add TITLE --to PROJECT' with one --source and a message.", .{});
    }
    const title = try args.one();
    const here = if (queued) project.id orelse return error.LegacyProject else "";
    const recipient = if (target) |name| blk: {
        if (Project.isProjectId(name)) break :blk name;
        refs.registry = try Registry.open(init, project, true);
        break :blk try refs.registry.?.projectId(name);
    } else here;
    if (target != null and mem.eql(u8, here, recipient)) return error.InvalidInput;
    const citation = if (source_ref) |value| blk: {
        if (target != null or (try Project.splitReference(value)).project == null) break :blk try project.resolve(value);
        refs.registry = try Registry.open(init, project, true);
        break :blk try refs.resolveTarget(value);
    } else null;
    if (check) {
        if (queued and refs.registry == null) refs.registry = try Registry.open(init, project, true);
        try checkDuplicates(project, refs.registry, title, kind, files.items, out);
    }
    const header = try Record.render(arena, init.io, title, kind, properties.written());
    var body = if (input) |src| try src.read(init, project) else "";
    var text = if (body.len == 0) header else try arena.print("{s}\n{s}\n", .{ header, mem.trimEnd(u8, body, "\r\n") });
    for ([_]struct { Str, ?Str }{
        .{ "Applicability", scope },
        .{ "Evidence", support },
        .{ "Rationale", rationale },
        .{ "Recheck", recheck },
        .{ "Next step", next },
    }) |entry| {
        const value = entry[1] orelse continue;
        const draft = try Record.parse(arena, "", text, "");
        text = try draft.edited(arena, .{ .new_section = .{ .section = entry[0], .text = value } });
        body = mem.trim(u8, text[header.len..], "\r\n");
    }
    if (capture.conditions != null) {
        const draft = try Record.parse(arena, "", text, "");
        const checked = try capture.withFiles(project, draft.files);
        text = try draft.edited(arena, .{ .new_section = checked.conditions.? });
    }
    if (target == null) spelling.checkNames(project, null, try Record.parse(arena, "", text, "")) catch {};
    const client = try args.session(init, project);
    defer client.close();
    if (!queued) return client.publish(out, .{ .op = .create, .text = text }, private);
    if (target == null and try client.shared()) {
        if (citation) |source_id| {
            const position = header.len;
            text = try arena.print("{s}- SOURCE: {s}\n{s}", .{ text[0..position], source_id, text[position..] });
        }
        const request: api.Request = .{ .op = .suggest, .text = text };
        const id = (try client.send(request)).id.?;
        if (out.json) return out.result(.{ .id = id, .status = "pending", .type = kind, .title = title });
        if (!out.tty or out.quiet) return out.printId(id);
        var list = out.list();
        list.layout = .compact;
        return list.header(id, try arena.print("pending {t}", .{kind}), .yellow, title, null);
    }

    if (refs.registry == null) refs.registry = try Registry.open(init, project, true);
    const result = try Suggestion.send(refs.registry.?, project, .{
        .id = try Project.newSuggestionId(arena, init.io),
        .state = .{ .sender = here, .recipient = recipient },
        .source = citation,
        .type = kind,
        .title = title,
        .properties = properties.written(),
        .body = body,
    }, resubmit);
    if (out.json) return out.result(result.view(here));
    if (target == null) {
        if (!out.tty or out.quiet) return out.printId(result.id);
        var list = out.list();
        list.layout = .compact;
        const items = [_]Suggestion.View{result.view(here)};
        list.abbreviate(project, refs.registry, &items);
        return list.suggestion(result, .inbox, .brief, try result.senderLabel(project));
    }
    if (result.state.status != .pending) {
        var list = out.list();
        return list.suggestionDetails(project, result, try result.asRecord(project), .full);
    }
    return out.printId(result.id);
}

fn runSuggestionEdit(init: std.process.Init, args: *Args, project: Project, out: Output, item: Suggestion, title: ?Str, input: ?Input, labels: []const Record.Edit) !void {
    const here = project.id orelse return error.LegacyProject;
    {
        const client = try args.session(init, project);
        defer client.close();
        if (try client.shared()) return invalid("Suggestion editing is available only in standalone projects.", .{});
    }
    const registry = try Registry.open(init, project, true);
    defer registry.close();
    var content: ?Suggestion.Content = null;
    if (title != null or input != null or labels.len == 0) {
        try item.checkEditable();
        if (title == null and input == null) {
            const initial = item.content();
            const text = try openEditor(init, project, try initial.markdown(project.arena));
            content = initial.fromEditor(text) catch return invalid("Start the suggestion with '# Title' on the first line.", .{});
        } else content = .{
            .title = title orelse item.title,
            .body = if (input) |body| try body.read(init, project) else item.body.?,
        };
    }
    const client = try args.session(init, project);
    defer client.close();
    if (try client.shared() or !eq(here, try project.readProjectId("id") orelse "")) return error.GenerationChanged;
    const result = try item.edit(registry, project, content, labels);
    return if (out.json) out.result(result.view(here)) else out.printId(result.id);
}

fn isSuggestion(init: std.process.Init, project: Project, ref: Str) !bool {
    if (Project.isId(ref)) return false;
    if (Project.isSuggestionId(ref)) return true;
    if (mem.findScalar(u8, ref, '/') != null) return error.InvalidInput;
    const registry = Registry.openLocal(init, project);
    defer if (registry) |r| r.close();
    const item = resolveItem(project, registry, .{ .ref = ref }) catch |err| {
        if (err == error.MissingItem) return mem.startsWith(u8, ref, "s-") and Project.isIdPrefix(ref[2..]);
        return err;
    };
    return item == .suggestion;
}

fn runHistory(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const ref = try args.one();
    if (!Project.isId(ref)) {
        const p = try Project.openUnchecked(init.arena.allocator(), init.io, root, false);
        defer p.close();
        if (try isSuggestion(init, p, ref)) return runSuggestions(init, args, p, out, .history);
    }
    return runSession(init, args, root, out);
}

fn runSuggestions(init: std.process.Init, args: *Args, project: Project, out: Output, cmd: commands.Suggestion) !void {
    const here = project.id orelse return error.LegacyProject;
    if (cmd == .list) return runList(init, args, project, out);
    const client = try args.session(init, project);
    defer client.close();
    const shared = try client.shared();
    const responding = cmd == .review or cmd == .request or cmd == .reply;
    const reviewer = if (responding and !shared) try args.once("--reviewer") else null;
    const section = if (cmd == .request) "Changes" else if (responding) try args.once("--section") orelse "Evidence" else null;
    const input = if (responding) try Input.parse(args) orelse return error.InvalidInput else null;
    const expected = if (cmd == .accept) try args.recordType() else null;
    const into = if (cmd == .accept and !shared) try args.once("--into") else null;
    const preview_only = into != null and args.remove("--preview") != null;
    const revision = if (cmd == .accept or cmd == .request) try args.once("--revision") else null;
    if (revision) |rev| if (!Record.validRevision(rev)) return error.InvalidInput;
    if (into != null and preview_only == (revision != null)) return error.InvalidInput;
    const reason = if (cmd == .dismiss or cmd == .withdraw) try args.once("--message") else null;
    const ref = try args.one();
    if ((cmd == .accept or cmd == .request) and into == null) {
        if (revision != null or !try isSuggestion(init, project, ref)) {
            if (reviewer != null or expected != null) return error.InvalidInput;
            const result = try client.send(.{
                .op = if (cmd == .accept) .accept_work else .request_changes,
                .id = ref,
                .revision = revision,
                .message = if (input) |body| try body.read(init, project) else null,
            });
            return out.saved(result.record.?);
        }
    }
    if (shared) {
        var r = api.Request{ .op = switch (cmd) {
            .accept => .accept,
            .dismiss => .dismiss,
            .withdraw => .withdraw,
            .review => .review,
            .request => .request,
            .reply => .reply,
            .history => .events,
            else => return error.InvalidInput,
        } };
        r.id = ref;
        r.kind = expected;
        r.section = section;
        r.message = if (input) |body| try body.read(init, project) else reason;
        const result = try client.send(r);
        if (cmd == .history) {
            if (out.json) return out.result(.{ .id = result.id, .history = result.history, .status = result.suggestions[0].status, .record_id = result.suggestions[0].record });
            for (result.history) |event| try out.term.writer.print("{s}  {s}  {s}\n", .{ event.event, event.actor, event.message orelse "" });
            return;
        }
        if (result.record) |rec| return out.saved(rec);
        if (out.json) return out.result(.{ .id = result.id });
        return out.printId(result.id.?);
    }
    switch (cmd) {
        .history => {
            const r = try Registry.open(init, project, false);
            defer r.close();
            try sqlite.exec(r.db, "BEGIN");
            const item = try Suggestion.get(r, here, null, ref);
            const entries = try item.history(r, here);
            try sqlite.exec(r.db, "COMMIT");
            if (out.json) return out.result(.{
                .id = item.id,
                .title = item.title,
                .type = item.type,
                .state = Record.State{ .suggested = item.state },
                .box = item.state.boxFor(here),
                .sender = item.state.sender,
                .sender_name = item.sender_name,
                .recipient = item.state.recipient,
                .source = item.source,
                .status = item.state.status,
                .record_id = item.state.record_id,
                .history = entries,
            });
            var list = out.list();
            try list.suggestionDetails(project, item, try item.asRecord(project), .history);
            return list.history(entries);
        },
        .review, .request, .reply => {
            const body = try input.?.read(init, project);
            const r = try Registry.open(init, project, true);
            defer r.close();
            const event: Suggestion.Event = switch (cmd) {
                .review => .review,
                .request => .changes_requested,
                .reply => .follow_up,
                else => unreachable,
            };
            const result = try Suggestion.respond(r, project, ref, event, .{
                .section = section.?,
                .reviewer = reviewer,
                .text = body,
            });
            return if (out.json) out.result(result.view(here)) else out.printId(result.id);
        },
        .accept, .dismiss, .withdraw => {},
        .list, .process => unreachable,
    }
    const r = try Registry.open(init, project, !preview_only);
    defer r.close();
    if (preview_only) {
        const item = try Suggestion.get(r, here, .inbox, ref);
        if (item.state.status != .pending) return error.NotPending;
        try item.checkType(expected);
        const record = try project.read(try project.resolve(into.?));
        const preview = try item.preview(r, project, record);
        if (out.json) return out.result(preview);
        var list = out.list();
        try list.record(preview.record);
        try list.field("Checkout", preview.root);
        if (preview.branch) |branch| try list.field("Branch", branch);
        if (preview.commit) |commit| try list.idField("Commit", commit);
        try list.idField("Revision", preview.revision);
        try out.term.writer.writeAll("\nSuggested addition to ");
        try terminal.line(out.term, .bold, "{s}", .{record.summary.path});
        return out.term.writer.writeAll(preview.text);
    }
    const box: Suggestion.Box = if (cmd == .withdraw) .outbox else .inbox;
    const id = if (Project.isSuggestionId(ref)) ref else (try Suggestion.get(r, here, box, ref)).id;
    const target: ?Suggestion.Target = if (into) |name| .{ .id = try project.resolve(name), .revision = revision.? } else null;
    if (target) |t| if (try client.state.active(t.id) != null) return error.AlreadyClaimed;
    const result = if (cmd == .accept)
        try Suggestion.accept(r, client.state, id, .{ .actor = client.actor, .expected = expected, .into = target })
    else
        try Suggestion.finish(r, project, id, box, reason);
    if (out.json) return out.result(result.view(here));
    try out.printId(if (cmd == .accept) result.state.record_id.? else result.id);
}

const Item = union(enum) { record: Str, suggestion: Suggestion };

fn resolveItem(project: Project, registry: ?Registry, target: Project.Reference) !Item {
    const ref = target.ref;
    if (target.project) |id| {
        if (!mem.eql(u8, project.id orelse "", id)) return error.ExternalEdit;
        return .{ .record = try project.resolve(ref) };
    }
    const id = project.resolve(ref) catch |err| if (err == error.MissingRecord) null else return err;
    const suggestion = if (!Project.isId(ref) and registry != null and project.id != null)
        Suggestion.get(registry.?, project.id.?, null, ref) catch |err| if (err == error.NoSuggestion) null else return err
    else
        null;
    if (suggestion) |item| {
        if (id == null) return .{ .suggestion = item };
        diagnostic(.red, "Multiple items match '{s}'. Use the full ID or PROJECT/ID for a record.", .{ref});
        return error.Ambiguous;
    }
    return .{ .record = id orelse return error.MissingItem };
}

fn runRemove(args: *Args, refs: *Registry.References, out: Output) !void {
    const dry_run = args.remove("--dry-run") != null;
    const revision = try args.option("--revision");
    const ref = try args.one();
    if (Project.isProjectId(ref) or Project.isSuggestionId(ref) or mem.findScalar(u8, ref, '/') != null) return error.RecordOnly;
    const item = try resolveItem(refs.local, refs.registry, .{ .ref = ref });
    if (item != .record) return error.RecordOnly;
    const client = try args.session(refs.init, refs.local);
    defer client.close();
    const result = try client.send(.{ .op = .remove, .ref = ref, .id = item.record, .revision = revision orelse (try refs.local.read(item.record)).summary.revision, .dry_run = dry_run });
    const report = result.removal.?;
    if (out.json) {
        try out.result(report);
    } else if (report.blocked()) {
        diagnostic(.red, "Cannot remove {s}. Resolve the following references or attachments first.", .{report.id});
        for (report.references) |hit| diagnostic(.yellow, "{s}:{d}", .{ hit.path, hit.line });
        for (report.attachments) |name| diagnostic(.yellow, "Attachment: {s}", .{name});
    } else if (dry_run) {
        var list = out.list();
        try list.header(report.id, "would remove", .yellow, report.title, null);
        try list.idField("Revision", report.revision);
    } else try out.printId(report.id);
    if (report.blocked()) return error.RemovalBlocked;
}

fn labelEdits(arena: mem.Allocator, args: *Args, edits: *std.ArrayList(Record.Edit)) !void {
    if (args.remove("--remove-slug") != null) {
        try edits.append(arena, .{ .field = .{ .key = "SLUG", .value = null } });
    } else if (try args.option("--slug")) |slug| {
        if (!Record.validSlug(slug)) return error.InvalidSlug;
        try edits.append(arena, .{ .field = .{ .key = "SLUG", .value = slug } });
    }
    inline for (.{ .add, .remove }) |action| {
        while (try args.option("--" ++ @tagName(action) ++ "-tag")) |raw| {
            const value = try checkedItem(raw);
            try edits.append(arena, .{ .field = .{ .key = "TAGS", .value = value, .action = action } });
        }
    }
}

fn editTarget(refs: *Registry.References, ref: Str) !Item {
    if (Project.isProjectId(ref)) return error.ProjectEdit;
    var target = try Project.splitReference(ref);
    if (target.project) |name| {
        if (!Project.isProjectId(name)) target.project = try (refs.registry orelse return error.ProjectUnavailable).projectId(name);
    }
    return resolveItem(refs.local, refs.registry, target);
}

fn runEdit(args: *Args, refs: *Registry.References, out: Output) !void {
    const p = refs.local;
    const arena = p.arena;
    var edits: std.ArrayList(Record.Edit) = .empty;
    try labelEdits(arena, args, &edits);
    const title = try args.once("--title");
    const input = try Input.parse(args);
    if (args.values.items.len == 1) {
        const ref = try args.one();
        const draft = mem.startsWith(u8, ref, "d-");
        if (draft or mem.startsWith(u8, ref, "s-")) {
            const partial = Project.isIdPrefix(ref[2..]);
            if (partial or Project.isId(ref[2..])) {
                const client = try args.session(refs.init, p);
                defer client.close();
                if (try sessionItemId(client, ref, partial)) |id| {
                    if (!draft) return invalid("Suggestion editing is available only in standalone projects.", .{});
                    if (edits.items.len != 0) return error.InvalidInput;
                    return client.drafts(out, .edit, id, title, if (input) |body| try body.read(refs.init, p) else null, false);
                }
            }
        }
        switch (try editTarget(refs, ref)) {
            .record => |id| {
                if (input != null) return error.InvalidInput;
                if (title) |name| try edits.append(arena, .{ .title = name });
                return editRecord(args, refs, out, id, .{ .edits = edits.items });
            },
            .suggestion => |suggestion| return runSuggestionEdit(refs.init, args, p, out, suggestion, title, input, edits.items),
        }
    }
    const revision = try args.option("--revision");
    if (title) |name| try edits.append(arena, .{ .title = name });
    if (args.flagIndex("--status") != null) return invalid("Use 'finish CLAIM' to close work or 'reopen ID' to reopen it.", .{});
    const private = args.remove("--draft") != null;
    const capture = try captureVerification(refs.init, args, p);
    inline for (.{ .add, .remove }) |action| {
        while (try args.option("--" ++ @tagName(action) ++ "-file")) |raw| {
            const path = try recordPath(arena, try checkedItem(raw));
            try edits.append(arena, .{ .field = .{ .key = "FILES", .value = path, .action = action } });
        }
    }
    inline for (attributes) |attribute| {
        const name, const key = attribute;
        const multiple = comptime mem.eql(u8, key, "CONTEXT");
        while (try args.option("--" ++ name)) |value| {
            const text = if (comptime mem.eql(u8, key, "DATA")) (try model.Data.parse(arena, value)).bytes else try attributeValue(value);
            try edits.append(arena, .{ .field = .{ .key = key, .value = text } });
        }
        if (multiple) {
            while (try args.option("--remove-" ++ name)) |value| {
                if (!model.validName(value)) return error.InvalidInput;
                try edits.append(arena, .{ .field = .{ .key = key, .value = value, .action = .remove } });
            }
        } else if (args.remove("--remove-" ++ name) != null) {
            try edits.append(arena, .{ .field = .{ .key = key, .value = null } });
        }
    }
    const append = try args.option("--append");
    const heading = append orelse try args.option("--replace");
    if ((heading != null) != (input != null)) return error.InvalidInput;
    while (try args.option("--clear")) |section| {
        if (std.ascii.eqlIgnoreCase(section, heading orelse "")) return error.InvalidInput;
        try edits.append(arena, .{ .replace = .{ .section = section, .text = null } });
    }
    const item = try editTarget(refs, try args.one());
    if (item == .suggestion) return invalid("Use 'lorebin edit --help' to see suggestion editing options.", .{});
    if (input) |body| {
        const text = try body.read(refs.init, p);
        try edits.append(arena, if (append) |section|
            .{ .append = .{ .section = section, .text = text } }
        else
            .{ .replace = .{ .section = heading.?, .text = text } });
    }
    const checked = if (capture.conditions == null) capture else blk: {
        const planned = try p.prepareUpdate(try p.read(item.record), edits.items);
        break :blk try capture.withFiles(p, planned.files);
    };
    try checked.appendEdits(arena, &edits);
    return editRecord(args, refs, out, item.record, .{ .revision = revision, .private = private, .edits = edits.items });
}

fn editRecord(args: *Args, refs: *Registry.References, out: Output, id: Str, options: struct {
    revision: ?Str = null,
    private: bool = false,
    edits: []const Record.Edit = &.{},
}) !void {
    const p = refs.local;
    var edits = options.edits;
    var expected = options.revision;
    var rewrite: [1]Record.Edit = undefined;
    if (edits.len == 0) {
        const initial = try p.read(id);
        if (expected) |base| if (!eq(base, initial.summary.revision)) return error.StaleRevision;
        expected = initial.summary.revision;
        rewrite[0] = .{ .rewrite = try openEditor(refs.init, p, initial.text) };
        edits = &rewrite;
    }
    const client = try args.session(refs.init, p);
    defer client.close();
    const record = try p.read(id);
    if (expected) |base| if (!eq(base, record.summary.revision)) return error.StaleRevision;
    const updated = try p.revised(record, edits);
    spelling.checkNames(p, record, updated) catch {};
    return client.publish(out, .{ .op = .update, .id = id, .revision = record.summary.revision, .text = updated.text }, options.private);
}

fn runList(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    const arena = project.arena;
    const kind = try args.recordType();
    const all = args.remove("--all") != null;
    const reverse = args.remove("--reverse") != null;
    const tag = try args.option("--tag");
    const path = if (try args.option("--file")) |v| try recordPath(arena, v) else null;
    const limit = try args.listLimit(out);
    if (args.topic == .suggestion) {
        const box = try args.action(Suggestion.Box, null);
        const status = try args.once("--status");
        if (all and status != null) return invalid("Choose either --all or --status.", .{});
        try args.done();
        const here = project.id orelse return error.LegacyProject;
        const filter: Suggestion.ListFilter = .{
            .box = box,
            .kind = kind,
            .all = all,
            .status = if (status) |v| std.meta.stringToEnum(Suggestion.Status, v) orelse return invalid("Use pending, accepting, accepted, dismissed or withdrawn for suggestion status.", .{}) else null,
        };
        const client = try args.session(init, project);
        defer client.close();
        if (try client.shared()) return displaySuggestions(out, .list, try client.sendForOutput(out, .{
            .op = .suggestions,
            .box = box,
            .kind = kind,
            .all = all,
            .status = status,
            .tag = tag,
            .file = path,
            .limit = limit,
            .descending = !reverse,
        }));
        const r = try Registry.open(init, project, false);
        defer r.close();
        const items = try Suggestion.list(r, here, filter);
        var filtered: std.ArrayList(Suggestion.View) = .empty;
        for (0..items.len) |i| {
            const item = &items[if (reverse) items.len - 1 - i else i];
            if (tag != null or path != null) {
                const header = try item.asRecord(project);
                if (tag) |v| if (!index.contains(header.tags, v) and !index.contains(item.local_tags, v)) continue;
                if (path) |v| if (!index.contains(header.files, v)) continue;
            }
            try filtered.append(arena, item.view(here));
            if (limit == filtered.items.len) break;
        }
        if (out.json) return out.result(filtered.items);
        var list = out.list();
        if (out.tty and !out.quiet and filtered.items.len > 0) list.abbreviate(project, r, filtered.items);
        for (filtered.items) |entry| {
            const item = entry.item;
            if (out.quiet) try out.printId(item.id) else try list.typedRow(item.id, item.type, item.title, item.slug);
        }
        return;
    }
    const updated = args.remove("--updated") != null;
    try args.done();
    const show_counts = out.tty and !out.quiet and kind == null and tag == null and path == null;
    var counts: Record.Counts = undefined;
    const records = try index.list(project, .{
        .kind = kind,
        .task_status = "CLOSED",
        .current_only = !all,
        .descending = !reverse,
        .sort_by = if (updated) .updated else .created,
        .tag = tag,
        .file = path,
        .limit = limit,
        .counts_by_kind = if (show_counts) &counts else null,
    });
    if (out.json) return out.result(records);
    if (show_counts) {
        try out.list().typeCounts(null, counts, std.enums.values(Record.Kind));
        if (records.len > 0) try out.term.writer.writeByte('\n');
    }
    try printRecordRows(init, project, out, records);
}

fn printRecordRows(init: std.process.Init, project: Project, out: Output, records: []const Record.Summary) !void {
    if (out.quiet) {
        for (records) |rec| try out.printId(rec.id);
        return;
    }
    var list = out.list();
    if (out.tty and records.len > 0) {
        const registry = Registry.openLocal(init, project);
        defer if (registry) |r| r.close();
        list.abbreviate(project, registry, records);
    }
    for (records) |item| try list.typedRow(item.id, item.type, item.title, item.slug);
}

fn printSimilar(init: std.process.Init, current: ?Project, registry: ?Registry, request: similarity.Request, out: Output) !void {
    var resolved = request;
    if (resolved.selection.mode == .projects) try resolved.selection.resolve(registry orelse return error.ProjectUnavailable);
    const result = try similarity.find(init, current, registry, resolved);
    if (out.json) return out.writeJson(.{
        .version = 1,
        .result = result.matches,
        .incomplete = result.skipped.len != 0,
        .skipped = result.skipped,
    });
    var list = out.list();
    list.spaced = true;
    for (result.matches) |match| list.measure(match.best.id);
    for (result.matches) |match| try match.print(init.arena.allocator(), &list);
}

const ItemView = union(enum) {
    summary,
    inspect,
    brief,
    full,
    similar: struct { selection: Registry.Selection, limit: ?usize },
};

fn runShow(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const arena = init.arena.allocator();
    switch (args.topic.show) {
        .item => if (args.flagIndex("--relation") == null) return showItem(init, args, root, out),
        .history => return runHistory(init, args, root, out),
        .handoff => return runItem(init, root, out, try args.one(), .inspect, .{}),
        else => {},
    }
    const project = try Project.open(arena, init.io, root, false);
    defer project.close();
    switch (args.topic.show) {
        .item, .trace => return runGraph(init, args, project, out),
        .evidence => {
            const options = try comparisonOptions(arena, args);
            const id = try project.resolve(try args.one());
            return showEvidence(init, project, try project.read(id), options, out);
        },
        .references => {
            var refs: Registry.References = .{ .init = init, .local = project, .registry = Registry.openLocal(init, project) };
            defer if (refs.registry) |r| r.close();
            const hits = try source.scan(project, .{ .id = try refs.resolveTarget(try args.one()) });
            if (out.json) return out.result(hits);
            for (hits) |hit| {
                if (hit.id) |id| {
                    try terminal.write(out.term, terminal.id_color, id);
                    try out.term.writer.writeAll("  ");
                }
                try out.location(try displayPath(arena, hit.path), hit.line, null, hit.text);
            }
        },
        .history, .handoff => unreachable,
    }
}

fn showItem(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const mode = try args.showView();
    const rev = try args.once("--revision");
    const format = try args.once("--format");
    if (format) |f| if (!eq(f, "markdown") or mode != null) return error.InvalidInput;
    if (args.values.items.len == 1) {
        const ref = args.values.items[0];
        const draft = mem.startsWith(u8, ref, "d-");
        const attempt = mem.startsWith(u8, ref, "a-");
        const suggestion = mem.startsWith(u8, ref, "s-");
        const partial = (draft or suggestion) and Project.isIdPrefix(ref[2..]);
        if (partial or ((draft or attempt or suggestion) and Project.isId(ref[2..]))) {
            const project = if (partial)
                try openCheckout(init, root, true)
            else
                try Project.openUnchecked(init.arena.allocator(), init.io, root, false);
            if (project) |p| {
                defer p.close();
                const c = try args.session(init, p);
                defer c.close();
                if (try showSessionItem(c, out, ref, partial, rev, format, mode)) return;
            }
        }
    }
    if (args.flagIndex("--stale") != null or args.flagIndex("--since") != null or args.flagIndex("--limit") != null)
        return invalid("Use 'doctor --stale' to list records with changed conditions.", .{});
    if (args.flagIndex("--tool") != null or args.flagIndex("--dependency") != null)
        return invalid("Use 'show ID --evidence' or 'doctor --stale' to compare versions.", .{});
    const view: ItemView = if (mode) |selected| switch (selected) {
        .brief => .brief,
        .full => .full,
    } else .summary;
    if (args.values.items.len != 1)
        return invalid("Use '{s}' with one ID or slug.", .{if (mode) |v| v.usage() else "show ID"});
    return runItem(init, root, out, try args.one(), view, .{ .revision = rev, .markdown = format != null });
}

fn sessionItemId(c: Session, ref: Str, partial: bool) !?Str {
    const draft = mem.startsWith(u8, ref, "d-");
    if (!draft and !try c.shared()) return null;
    if (!partial) return ref;
    const id = if (draft) try c.draftId(ref) orelse return null else ref;
    const p = c.state.project;
    const reg = Registry.openLocal(c.init, p);
    defer if (reg) |registry| registry.close();
    if (resolveItem(p, reg, .{ .ref = ref })) |_| {
        if (!draft) return null;
        diagnostic(.red, "Multiple items match '{s}'. Use the full ID.", .{ref});
        return error.Ambiguous;
    } else |err| if (err != error.MissingItem) return err;
    return id;
}

fn showSessionItem(c: Session, out: Output, ref: Str, partial: bool, rev: ?Str, format: ?Str, mode: ?help.ShowView) !bool {
    const arena = c.state.project.arena;
    const show = Show.init(arena, out, mode == .brief);
    if (mem.startsWith(u8, ref, "a-")) {
        if (rev != null or format != null) return error.InvalidInput;
        const result = try c.send(.{ .op = .inspect, .id = ref });
        if (out.json) {
            try out.result(result);
        } else if (out.quiet) {
            try out.printId(ref);
        } else if (mode == .full) {
            const a = result.attempt.?;
            try out.term.writer.print("{s}  {s}  {s}  {s}  #{d}\n", .{ a.id, a.task, a.actor, a.status, a.number });
        } else try show.claim(result.record.?.title, result.attempt.?);
        return true;
    }
    const id = try sessionItemId(c, ref, partial) orelse return false;
    if (rev != null) return error.InvalidInput;
    if (mem.startsWith(u8, ref, "d-")) {
        const data = try c.draftData(id);
        if (out.json) {
            try out.result(data.item);
        } else if (format != null or mode == .full) {
            try out.term.writer.writeAll(data.record.text);
        } else if (out.quiet) {
            try out.printId(id);
        } else try show.render(data.record, .{ .origin = "private draft", .target = data.item.target });
    } else {
        const result = try c.send(.{ .op = .suggestions, .id = ref, .limit = 2 });
        if (result.suggestions.len == 0) return if (partial) false else error.NoSuggestion;
        if (result.suggestions.len > 1) {
            diagnostic(.red, "Multiple suggestions match '{s}'. Use the full ID.", .{ref});
            return error.Ambiguous;
        }
        const suggestion = result.suggestions[0];
        if (out.json) {
            try out.result(suggestion);
        } else if (format != null or mode == .full) {
            try out.term.writer.writeAll(suggestion.body.?);
        } else if (out.quiet) {
            try out.printId(suggestion.id);
        } else {
            const rec = try Record.parse(arena, suggestion.id, suggestion.body.?, null);
            try show.render(rec, .{
                .origin = try arena.print("{s} suggestion", .{suggestion.status}),
                .submitted_by = suggestion.actor,
                .target = suggestion.record,
            });
        }
    }
    return true;
}

fn readRevision(init: std.process.Init, project: Project, id: Str, revision: Str) !Str {
    if (try project.readIfPresent(id)) |current| {
        if (eq(current.summary.revision, revision)) return current.text;
    }
    const client = try Session.open(init, project, null, null);
    defer client.close();
    const reply = try client.send(.{ .op = .history, .id = id, .revision = revision });
    const body = reply.body orelse return error.InvalidResponse;
    if (!eq(try Record.revision(project.arena, body), revision)) return error.StaleRevision;
    return body;
}

fn runItem(init: std.process.Init, root: ?Str, out: Output, value: Str, view: ItemView, options: struct { revision: ?Str = null, markdown: bool = false }) !void {
    const arena = init.arena.allocator();
    var selection: Registry.Selection = if (view == .similar) view.similar.selection else .{};
    var reference = try Project.splitReference(value);
    const info = Project.isProjectId(value);
    const bare_slug = view == .summary and Record.validSlug(value);
    const name = if (info) value else reference.project;
    const current = try openCheckout(init, root, name != null or bare_slug);
    defer if (current) |p| p.close();
    const registry = if (current != null and (name == null or mem.eql(u8, current.?.id orelse "", name.?)) and !selection.allowsNoProject())
        Registry.openLocal(init, current.?)
    else
        try Registry.open(init, current, false);
    defer if (registry) |r| r.close();
    var target = name;
    var item_here: ?Item = null;
    if (bare_slug) {
        if (current) |p| {
            item_here = resolveItem(p, registry, reference) catch |err| if (err == error.MissingItem) null else return err;
        }
        if (item_here == null) {
            if (registry) |r| target = try (try r.slugs()).lookup(value);
            if (target == null) return if (current == null) error.NoProject else error.MissingItem;
        }
    } else if (reference.project) |key| {
        if (!Project.isProjectId(key)) reference.project = try registry.?.projectId(key);
        target = reference.project;
    }
    const local = target == null or (current != null and mem.eql(u8, current.?.id orelse "", target.?));
    const project = if (local) current.? else try registry.?.resolve(target.?);
    defer if (!local) project.close();
    if (info or (bare_slug and target != null)) {
        if (view != .summary or options.revision != null or options.markdown) return error.InvalidInput;
        return out.projectInfo(project, registry);
    }
    const no_handoff = "Only an open task has a handoff. Use 'lorebin show ID' to read other items.";
    if (view == .inspect and mem.startsWith(u8, reference.ref, "s-") and
        (Project.isSuggestionId(reference.ref) or Project.isIdPrefix(reference.ref[2..])))
    {
        const client = try Session.open(init, project, null, null);
        defer client.close();
        const work = client.send(.{ .op = .list, .id = reference.ref }) catch |err| switch (err) {
            error.NotReady => return invalid(no_handoff, .{}),
            else => return err,
        };
        if (work.items.len == 0) return invalid(no_handoff, .{});
        reference.ref = work.items[0].id;
    }
    var target_item: Item = if (options.revision != null and Project.isId(reference.ref))
        .{ .record = reference.ref }
    else
        item_here orelse try resolveItem(project, registry, reference);
    var record = switch (target_item) {
        .record => |id| if (options.revision) |rev| blk: {
            const body = try readRevision(init, project, id, rev);
            if (options.markdown) return if (out.json) out.result(body) else out.term.writer.writeAll(body);
            break :blk try Record.parse(arena, id, body, rev);
        } else try project.read(id),
        .suggestion => |item| if (options.revision == null) try item.asRecord(project) else return error.InvalidInput,
    };
    if (view == .inspect and !record.taskHasStatus("OPEN")) return invalid(no_handoff, .{});
    if (options.markdown) return if (out.json) out.result(record.text) else out.term.writer.writeAll(record.text);
    if (out.quiet) return out.printId(record.summary.id);
    if (view != .similar and record.summary.state == .suggested) {
        const item = &target_item.suggestion;
        const here = project.id.?;
        if (view == .brief and out.json) record.content = record.content.preview(480);
        if (view == .full) try item.loadEvidence(registry.?, here) else item.body = null;
        if (out.json) {
            var result = item.view(here);
            result.record = &record;
            return out.result(result);
        }
        if (view == .full) {
            var list = out.list();
            list.term.mode = .no_color;
            return list.suggestionDetails(project, item.*, record, .full);
        }
        return Show.init(arena, out, view == .brief).render(record, .{
            .origin = try arena.print("{t} suggestion", .{item.state.status}),
            .suggestion = item.view(here),
            .sender_label = try item.senderLabel(project),
        });
    }
    if (view == .similar) {
        if (!local and selection.mode == null) {
            selection.mode = .projects;
            try selection.projects.put(arena, target.?, 0);
        }
        if (current == null and !selection.allowsNoProject()) return error.NoProject;
        var query: index.SimilarQuery = .{ .title = record.summary.title, .files = record.files };
        if (record.summary.state == .recorded) query.exclude = record.summary.id else query.exclude_suggestion = record.summary.id;
        return printSimilar(init, current, registry, .{
            .selection = selection,
            .limit = view.similar.limit,
            .external = if (local) null else project,
            .query = query,
        }, out);
    }
    const replacements: ?[]const Str = if (record.summary.type == .task) null else blk: {
        const history = index.replacementHistory(project) catch |err| {
            diagnostic(.yellow, "Could not check for replacements ({t}).", .{err});
            break :blk null;
        };
        record.summary = history.annotate(record.summary);
        break :blk history.forId(record.summary.id);
    };
    if (view == .full) {
        if (out.json) {
            return out.result(.{
                .record = record.summary,
                .memory = try record.memory(arena),
                .timeline = try Record.Timeline.fromRecord(arena, record),
                .subject = record.subject,
                .conditions = record.conditions,
                .content = record.content,
                .links = record.links,
                .text = record.text,
                .workflow = if (record.summary.type == .task) try api.workflow(record) else null,
                .superseded_by = replacements,
                .checks = try verification_history.checks(arena, record),
            });
        }
        for (replacements orelse &.{}) |id| diagnostic(.yellow, "Superseded by {s}.", .{id});
        if (record.summary.conflicts_with) |id| diagnostic(.yellow, "Conflicts with {s}. Run 'lorebin doctor'.", .{id});
        return out.term.writer.print("{s}  revision {s}\n{s}", .{ record.summary.id, record.summary.revision, record.text });
    }
    if (record.summary.type != .task) {
        if (!out.json) return Show.init(arena, out, view == .brief).render(record, .{ .replacements = replacements orelse &.{} });
        if (view == .brief) record.content = record.content.preview(480);
        var summary: Str = "";
        for (record.sections) |section| {
            if (try verification_history.Check.fromSection(arena, section) != null) continue;
            const heading = section.baseHeading();
            if (record.summary.type == .rule and (std.ascii.eqlIgnoreCase(heading, "Recheck") or std.ascii.eqlIgnoreCase(heading, "Rationale"))) continue;
            var paragraphs = section.paragraphs();
            const text = paragraphs.next() orelse continue;
            if (summary.len == 0) summary = text;
            if (std.ascii.eqlIgnoreCase(heading, "Rule") or std.ascii.eqlIgnoreCase(heading, "Findings")) summary = text;
        }
        if (view == .brief) {
            summary = try excerpt(arena, summary, 480, .start);
            return out.result(.{ .record = briefRecord(record.summary), .subject = record.subject, .conditions = record.conditions, .content = record.content, .summary = summary, .superseded_by = replacements });
        }
        return out.result(.{ .record = record.summary, .subject = record.subject, .conditions = record.conditions, .content = record.content, .summary = summary, .tags = record.tags, .files = record.files, .links = record.links, .superseded_by = replacements });
    }
    var unresolved: std.ArrayList(Str) = .empty;
    for (record.links) |link| {
        if (link.kind != .@"DEPENDS-ON") continue;
        if (project.read(link.target)) |dependency| {
            if (dependency.taskHasStatus("CLOSED")) continue;
        } else |err| switch (err) {
            error.FileNotFound, error.NotDir, error.SymLinkLoop, error.IsDir, error.MissingRecord => {},
            else => return err,
        }
        for (unresolved.items) |seen| {
            if (mem.eql(u8, seen, link.target)) break;
        } else try unresolved.append(arena, link.target);
    }
    const changed = try changedInputs(project, record, init.environ_map);
    if (!out.json and view != .inspect) {
        const owner = if (options.revision == null and record.taskHasStatus("OPEN"))
            Session.workOwner(init, project, record.summary.id) catch |err| blk: {
                diagnostic(.yellow, "Could not check the current claim ({t}).", .{err});
                break :blk null;
            }
        else
            null;
        return Show.init(arena, out, view == .brief).render(record, .{ .owner = owner, .unresolved = unresolved.items, .changed = changed });
    }
    try printWorkSummary(arena, record, unresolved.items, changed, view, out);
}

fn changedInputs(project: Project, record: Record, env: *const std.process.Environ.Map) ![]const verification_history.Change {
    if (record.verified == null) return &.{};
    const base = try evidence.Baseline.fromRecord(project.arena, record);
    if (base.check == null) return verification_history.changes(project, record, env);
    const report = try evidence.inspect(project, env, base, .{});
    var changed: std.ArrayList(verification_history.Change) = .empty;
    for (report.changed) |condition| {
        if (condition.kind != .input) continue;
        try changed.append(project.arena, .{
            .path = condition.name,
            .source = if (condition.approximate) .mtime else if (base.check.?.observed.fileAt(condition.name) != null) .content else .git,
            .approximate = condition.approximate,
            .commits = null,
            .latest = null,
        });
    }
    return changed.items;
}

fn eq(a: Str, b: Str) bool {
    return mem.eql(u8, a, b);
}

fn currentConditions(args: *Args, arena: mem.Allocator) ![]const model.Condition {
    var conditions: std.ArrayList(model.Condition) = .empty;
    inline for (.{ "context", "tool", "dependency" }, .{ "", "tool.", "dependency." }) |name, prefix| {
        while (try args.option("--" ++ name)) |v| try model.Condition.add(&conditions, arena, try mem.concat(arena, u8, &.{ prefix, v }));
    }
    return conditions.items;
}

fn runTimeline(client: Session, args: *Args, out: Output) !void {
    const arena = client.state.project.arena;
    const Timeline = Record.Timeline;
    var change: ?Timeline.Change = null;
    inline for (std.enums.values(@FieldType(Timeline.Change, "operation"))) |op| {
        if (try args.once("--" ++ @tagName(op))) |target| {
            if (change != null) return error.InvalidInput;
            change = .{ .operation = op, .target = target };
        }
    }
    var request = api.Request{ .op = .timeline };
    if (change) |*edit| {
        request.op = .change_action;
        request.revision = try args.once("--revision");
        edit.data = try args.once("--data");
        edit.note = try args.once("--note");
        edit.changed = try args.once("--changed");
        if (edit.operation == .plan) spelling.checkPlan(client.state.project, edit.target, edit.changed) catch {};
        edit.closed = try args.once("--closed");
        edit.due = try args.once("--due");
        if (try args.once("--outcome")) |name| edit.outcome = std.meta.stringToEnum(Timeline.Outcome, name) orelse return error.InvalidInput;
        if (edit.operation == .start) request.context = try currentConditions(args, arena);
        request.change = edit.*;
    }
    request.id = try args.one();
    const reply = try client.send(request);
    if (change != null) {
        if (out.json) return out.result(.{ .id = reply.id, .record = reply.record });
        return out.printId(reply.id.?);
    }
    const rec = try Record.parse(arena, reply.id.?, reply.body.?, null);
    var timeline = try Timeline.fromRecord(arena, rec);
    if (reply.attempt) |lease| timeline.claim = .{ .id = lease.id, .actor = lease.actor, .expires = lease.expires };
    if (out.json) return out.result(timeline);
    const w = out.term.writer;
    if (timeline.claim) |lease| {
        if (out.quiet) try out.printId(lease.id) else try w.print("{s}  [present]  claim · {s}\n", .{ lease.id, lease.actor });
    }
    for (timeline.actions) |a| {
        if (out.quiet) {
            try out.printId(a.id);
            continue;
        }
        const stamp = a.started orelse a.created;
        const actor = if (a.completed) |end| end.actor else stamp.actor;
        const at = if (a.completed) |end| end.at else stamp.at;
        try w.print("{s}  [{t}]  {s}", .{ a.id, a.period(), a.action });
        if (a.completed) |end| try w.print(" · {t}", .{end.outcome});
        if (actor) |who| try w.print(" · {s}", .{who});
        try w.print(" · {s}", .{at});
        if (a.trigger) |trigger| switch (trigger) {
            .changed => |c| try w.print(" · when {s} changes from {s}", .{ c.name, c.value }),
            .closed => |id| try w.print(" · after {s} closes", .{id}),
        };
        if (a.due) |due| try w.print(" · due {s}", .{due});
        if (a.completed == null and !eq(a.revision, timeline.revision)) try w.writeAll(" · content changed");
        try w.writeByte('\n');
    }
}

fn runSession(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const cmd = args.topic;
    const p = try Project.openUnchecked(init.arena.allocator(), init.io, root, cmd == .project and cmd.project == .join);
    defer p.close();
    if (cmd == .serve) {
        const listen = try args.once("--listen") orelse "127.0.0.1:7474";
        const restore = args.remove("--restore") != null;
        try args.done();
        return share.serve(init, p, listen, restore);
    }
    const c = try args.session(init, p);
    defer c.close();
    const s = c.state;
    const w = out.term.writer;
    if (cmd == .timeline) return runTimeline(c, args, out);
    if (cmd == .list) {
        const needs_me = args.remove("--needs-me") != null;
        const all = args.remove("--all") != null;
        const grouped = out.tty and !out.quiet and !needs_me and !all;
        const request: api.Request = .{
            .op = .overview,
            .kind = try args.recordType(),
            .needs_me = needs_me,
            .context = if (needs_me) try currentConditions(args, p.arena) else &.{},
            .descending = args.remove("--reverse") == null,
            .tag = try args.once("--tag"),
            .file = if (try args.once("--file")) |file| try recordPath(p.arena, file) else null,
            .all = all,
            .updated = args.remove("--updated") != null,
            .limit = if (grouped) try args.limit() orelse 10 else try args.listLimit(out),
        };
        try args.done();
        if (request.needs_me and request.all) return error.InvalidInput;
        var overview = (try c.send(request)).overview orelse return error.InvalidResponse;
        if (request.all) try overview.addDrafts(c, request);
        if (grouped) {
            const registry = Registry.openLocal(init, p);
            defer if (registry) |r| r.close();
            return overview.printGroups(out, p, registry, request);
        }
        return overview.print(out, request);
    }
    if (cmd == .project and cmd.project != .status) {
        if (cmd.project == .join) try share.join(s, init.environ_map, try args.one()) else {
            try args.done();
            try share.leave(s);
        }
        const id = try p.readProjectId("id");
        if (out.json) return out.result(.{ .project = id, .url = try s.setting("url") });
        return out.printId(id.?);
    }
    if (cmd == .policy) {
        const sub = cmd.policy;
        var rule: api.Delegation = .{};
        var setting: ?Str = null;
        var value: ?Str = null;
        switch (sub) {
            .show => {},
            .set => {
                inline for (.{ "acceptance", "checks", "offline" }) |key| {
                    if (try args.once("--" ++ key)) |v| {
                        if (setting != null) return invalid("Choose one policy setting.", .{});
                        setting = key;
                        value = v;
                    }
                }
                if (setting == null) return error.InvalidInput;
                if (eq(setting.?, "acceptance") and eq(value.?, "automatic")) {
                    rule.from = try args.once("--from");
                    rule.kind = try args.recordType();
                    if (rule.kind) |kind| if (kind != .note and kind != .task) return error.InvalidInput;
                    if (try args.once("--require")) |check| rule.require = std.meta.stringToEnum(@TypeOf(rule.require), check) orelse return error.InvalidInput;
                }
            },
            .grant => {
                setting = try args.once("--grant") orelse return error.InvalidInput;
                value = try args.once("--role") orelse return error.InvalidInput;
            },
            .revoke => setting = try args.once("--revoke") orelse return error.InvalidInput,
        }
        try args.done();
        return c.policy(out, sub, setting, value, rule);
    }
    if (cmd == .draft) {
        const sub = cmd.draft;
        if (sub == .list) {
            const limit = try args.listLimit(out);
            try args.done();
            return c.listDrafts(out, limit);
        }
        const inbox = sub == .submit and args.remove("--inbox") != null;
        return c.drafts(out, sub, try args.one(), null, null, inbox);
    }
    if (cmd == .suggestion) {
        const dry = args.remove("--dry-run") != null;
        try args.done();
        if (try c.shared()) return displaySuggestions(out, .process, try c.send(.{ .op = .process, .dry_run = dry }));
        if (try s.acceptance() != .automatic) return error.AcceptanceDisabled;
        const reg = try Registry.open(init, p, !dry);
        defer reg.close();
        var rows: std.ArrayList(api.Suggestion) = .empty;
        const here = p.id orelse return error.LegacyProject;
        const delegation = try api.Delegation.load(s);
        for (try Suggestion.list(reg, here, .{ .box = .inbox, .include_body = true })) |item| {
            if (item.state.status != .pending or delegation.from == null and !eq(item.state.sender, here)) continue;
            if (!try delegation.allows(p, item.state.sender, try item.asRecord(p))) continue;
            const accepted = if (dry) item else try Suggestion.accept(reg, s, item.id, .{ .actor = c.actor, .expected = item.type, .reviewed = item.content() });
            try rows.append(p.arena, .{ .id = item.id, .kind = item.type, .title = item.title, .actor = item.state.sender, .status = @tagName(accepted.state.status), .record = accepted.state.record_id });
        }
        return displaySuggestions(out, .process, .{ .suggestions = rows.items });
    }
    var r = api.Request{ .op = switch (cmd) {
        .task => |action| switch (action) {
            .claim => .claim,
            .renew => .renew,
            .report => .report,
            .release => .release,
            .finish => .finish,
            .list => .list,
            .reopen => .reopen,
        },
        .project => .status,
        .show => .history,
        else => unreachable,
    } };
    switch (r.op) {
        .claim, .renew => {
            if (try args.count("--lease", 1)) |seconds| r.lease = std.math.cast(u32, seconds) orelse return error.InvalidInput;
            if (r.op == .claim) {
                r.tag = try args.once("--tag");
                r.review = args.remove("--review") != null;
                if (args.values.items.len > 0) r.id = try args.one();
            } else r.id = try args.one();
        },
        .report => {
            const input = try Input.withEditor(args);
            const title = try args.once("--title") orelse "Work report";
            if (try args.once("--check")) |value| r.passed = if (eq(value, "passed")) true else if (eq(value, "failed")) false else return error.InvalidInput;
            var properties = Io.Writer.Allocating.init(p.arena);
            try writeAttributes(args, p.arena, &properties.writer, .note);
            if (r.passed == null and properties.written().len == 0 and input == null) return error.InvalidInput;
            r.id = try args.one();
            const header = try Record.render(p.arena, p.io, title, .note, properties.written());
            r.text = if (input) |body| try p.arena.print("{s}\n{s}\n", .{ header, try body.read(init, p) }) else header;
        },
        .finish => {
            r.commit = try args.once("--commit");
            r.revision = try args.once("--revision");
            const input = try Input.withEditor(args);
            const capture = try captureVerification(init, args, p);
            r.id = try args.one();
            const checked = if (capture.conditions == null) capture else blk: {
                const claim = try c.send(.{ .op = .inspect, .id = r.id });
                const task = try p.readIfPresent(claim.attempt.?.task);
                break :blk try capture.withFiles(p, if (task) |record| record.files else &.{});
            };
            r.verified = checked.date;
            r.conditions = checked.conditions;
            if (input) |body| r.message = try body.read(init, p);
        },
        .release => {
            r.message = try args.once("--reason");
            r.id = try args.one();
        },
        .list => {
            if (try args.recordType()) |kind| if (kind != .task) return error.InvalidInput;
            r.blocked = args.remove("--blocked") != null;
            r.ready = args.remove("--ready") != null;
            r.all = args.remove("--all") != null;
            r.mine = args.remove("--mine") != null;
            r.file = if (try args.once("--file")) |file| try recordPath(p.arena, file) else null;
            r.updated = args.remove("--updated") != null;
            r.descending = args.remove("--reverse") == null;
            if ((r.ready and (r.mine or r.all or r.blocked)) or (r.mine and (r.blocked or r.all)) or (r.blocked and r.all))
                return invalid("Choose one of --ready, --mine, --blocked or --all.", .{});
            r.tag = try args.once("--tag");
            r.limit = try args.listLimit(out);
            try args.done();
        },
        .reopen => {
            r.revision = try args.once("--revision");
            r.id = try args.one();
        },
        .history => {
            const ref = try args.one();
            r.id = if (Project.isId(ref)) ref else try p.resolve(ref);
        },
        .status => try args.done(),
        else => return error.InvalidInput,
    }
    const reply = try c.sendForOutput(out, r);
    switch (r.op) {
        .list, .history => {
            if (out.json) return out.writeJson(.{
                .version = 1,
                .result = reply.items,
                .attempts = reply.attempts,
                .workflows = reply.workflows,
                .reports = reply.reports,
                .archived = reply.archived,
            });
            if (r.op == .list) {
                const empty = if (reply.overview) |view| view.items.tasks.len == 0 else reply.items.len == 0;
                if (!out.quiet and empty and !r.ready and !r.mine and !r.all and r.tag == null and r.file == null) return w.writeAll("No unfinished work in this checkout.\n");
                if (reply.overview) |view| return view.printRows(out);
                return printRecordRows(init, p, out, reply.items);
            }
            if (out.quiet) if (reply.body) |revisions| try out.printId(revisions);
            for (reply.items, 0..) |rec, i| {
                if (out.quiet) {
                    try out.printId(rec.revision);
                } else {
                    try w.print("{s}  {s}  {s}", .{ rec.revision, rec.updated, rec.title });
                    if (i < reply.workflows.len) try w.print("  {t}", .{reply.workflows[i].workflow.phase});
                    try w.writeByte('\n');
                }
            }
            for (reply.archived) |rev| {
                if (out.quiet) try out.printId(rev) else try w.print("{s}  archived (use --revision with --format markdown)\n", .{rev});
            }
            if (!out.quiet) {
                for (reply.attempts) |attempt| {
                    try w.print("{s}  {s}  {s}  {s}\n", .{ attempt.id, attempt.actor, attempt.status, attempt.reason orelse "" });
                }
                for (reply.reports) |report| {
                    try w.print("{s}  {s}  {t}  {s}\n", .{ report.id, report.attempt, report.check, report.revision });
                }
            }
        },
        .status => {
            const url = try s.setting("url");
            const mode: Str = if (url != null) "joined" else if (reply.authority != null) "host" else "standalone";
            const open = if (reply.overview) |view| view.items.counts.tasks else reply.items.len;
            if (out.json) return out.result(.{ .mode = mode, .url = url, .project = reply.project, .generation = reply.generation, .actor = reply.actor, .open = open, .attempts = reply.attempts });
            try w.print("Mode      {s}\n", .{mode});
            if (url) |address| try w.print("Service   {s}\n", .{address});
            try w.print("Project   {s}\nAgent     {s}\nOpen      {d}\nClaimed   {d}\n", .{ reply.project orelse "local", reply.actor.?, open, reply.attempts.len });
            for (reply.attempts) |a| try w.print("{s}  {s}  {s}\n", .{ a.task, a.id, a.actor });
        },
        .finish, .report, .reopen => return out.saved(reply.record.?),
        else => {
            if (out.json) return out.result(.{ .project = reply.project, .generation = reply.generation, .authority = reply.authority, .id = reply.id, .empty = reply.empty, .attempt = reply.attempt, .record = reply.record, .body = reply.body, .request_id = reply.request_id, .workflow = if (reply.workflows.len != 0) reply.workflows[0].workflow else null });
            if (reply.empty) {
                if (out.tty and !out.quiet) try w.writeAll("No work is ready.\n");
                return;
            }
            if (out.tty and !out.quiet and reply.record != null) return w.print("Claimed {s}  {s}\nClaim   {s}\n", .{ reply.record.?.id, reply.record.?.title, reply.id.? });
            try out.printId(reply.id.?);
        },
    }
}

fn displaySuggestions(out: Output, action: enum { list, process }, reply: api.Reply) !void {
    if (out.json) return out.result(reply.suggestions);
    if (reply.overview) |view| return view.printRows(out);
    var list = out.list();
    for (reply.suggestions) |row| {
        if (out.quiet) {
            try out.printId(row.id);
        } else if (action == .list) {
            try list.typedRow(row.id, row.kind, row.title, null);
        } else try out.term.writer.print("{s}  {s}  {s}  {s}\n", .{ row.id, row.status, row.actor, row.title });
    }
}

fn run(init: std.process.Init, args: *Args, writer: *Io.Writer) !void {
    const arena = init.arena.allocator();
    const io = init.io;
    const json = args.flagIndex("--json") != null;
    var out = try Output.init(io, init.environ_map, writer, json);
    out.quiet = args.remove("--quiet") != null;
    if (out.quiet and json) return error.InvalidInput;
    args.key = try args.once("--request-id");
    const root = try args.once("--root");
    if (json) _ = args.remove("--json");
    const help_flag = args.remove("--help") != null;
    if (help_flag and args.values.items.len == 1 and args.remove("--all") != null)
        return out.helpPage(help.all);
    if (args.values.items.len == 0 or !eq(args.values.items[0], "skill")) args.agent = try args.once("--agent");
    if (args.values.items.len == 0) return out.helpPage(help.overview);
    const first = args.take();
    args.topic = if (eq(first, "--version")) .version else commands.parse(first) orelse
        return invalid("Unknown command '{s}'. Run 'lorebin --help' to see commands.", .{first});
    if (args.topic != .version) args.verb = first;
    if (help_flag) {
        if (args.topic == .version) return error.InvalidInput;
        for (help.extras(args.topic)) |other| {
            if (args.remove(other.flag) != null) return out.helpPage(other.page.full);
        }
        if (args.topic == .show) {
            if (try args.showView()) |view| return out.helpPage(view.help().full);
        }
        return out.helpPage(help.command(args.topic).full);
    }
    switch (args.topic) {
        .skill => return runSkill(init, args, root, out),
        .project => args.topic = .{ .project = try args.action(commands.Project, .show) },
        .policy => args.topic = .{ .policy = if (args.flagIndex("--grant") != null)
            .grant
        else if (args.flagIndex("--revoke") != null)
            .revoke
        else if (args.values.items.len == 0)
            .show
        else
            .set },
        .draft => args.topic = .{ .draft = switch (try args.action(enum { submit, discard }, null)) {
            .submit => .submit,
            .discard => .discard,
        } },
        .list => args.topic = args.listCommand(),
        .show => args.topic = .{ .show = try args.action(commands.Show, .item) },
        .task => |action| if (action == .claim) {
            args.topic = .{ .task = switch (try args.action(enum { claim, renew, release }, .claim)) {
                .claim => .claim,
                .renew => .renew,
                .release => .release,
            } };
        },
        .review => args.topic = switch (try args.action(enum { review, request, reply }, .review)) {
            .request => .{ .suggestion = .request },
            .reply => .{ .suggestion = .reply },
            .review => if (args.flagIndex("--message") != null or args.flagIndex("--stdin") != null) .{ .suggestion = .review } else .review,
        },
        .suggestion => |action| switch (action) {
            .accept => if (args.remove("--automatic") != null) {
                args.topic = .{ .suggestion = .process };
            },
            .dismiss => if (args.remove("--withdraw") != null) {
                args.topic = .{ .suggestion = .withdraw };
            },
            else => unreachable,
        },
        else => {},
    }
    const cmd = args.topic;
    switch (cmd) {
        .version => {
            try args.done();
            if (out.json) return out.result(version);
            try terminal.write(out.term, .cyan, "lorebin");
            return writer.writeAll(" " ++ version ++ "\n");
        },
        .completion => {
            const shell = std.meta.stringToEnum(commands.Shell, try args.one()) orelse return error.InvalidInput;
            const script = try @import("completion.zig").generate(arena, shell);
            return if (out.json) out.result(script) else writer.writeAll(script);
        },
        .recall => return runRecall(init, args, root, out),
        .show => return runShow(init, args, root, out),
        .project => |action| switch (action) {
            .join, .leave, .status => return runSession(init, args, root, out),
            else => return runProject(init, args, root, out),
        },
        .task => return runSession(init, args, root, out),
        .list => |view| if (view == .overview) return runSession(init, args, root, out),
        .suggestion => |action| if (action == .process) return runSession(init, args, root, out),
        .timeline => if (args.remove("--verify") == null) return runSession(init, args, root, out),
        .policy, .serve, .draft => return runSession(init, args, root, out),
        else => {},
    }
    const draft = (cmd == .add or cmd == .edit) and args.flagIndex("--draft") != null;
    const private_edit = cmd == .edit and args.values.items.len > 0 and mem.startsWith(u8, args.values.items[0], "d-") and Project.isId(args.values.items[0][2..]);
    const project = if (cmd == .sync or draft or private_edit) try Project.openUnchecked(arena, io, root, false) else try Project.open(arena, io, root, false);
    defer project.close();
    switch (cmd) {
        .query => {
            const statement = if (args.remove("--stdin") != null) blk: {
                try args.done();
                var reader = Io.File.stdin().readerStreaming(io, &.{});
                break :blk try reader.interface.allocRemaining(arena, .unlimited);
            } else try args.raw();
            const result = try sql_query.run(project, statement);
            return if (out.json) out.result(result) else result.print(writer);
        },
        .resolve => return runGraph(init, args, project, out),
        .timeline => return recordVerification(init, args, project, out),
        .doctor => if (args.remove("--stale") != null) return showStale(init, args, project, out),
        .review => return runReview(init, args, project, out),
        .add => return createEntry(init, args, project, out),
        .list => return runList(init, args, project, out),
        .suggestion => |a| return runSuggestions(init, args, project, out, a),
        else => {},
    }
    var refs: Registry.References = .{ .init = init, .local = project, .registry = Registry.openLocal(init, project) };
    defer if (refs.registry) |r| r.close();
    switch (cmd) {
        else => unreachable,
        .edit => return runEdit(args, &refs, out),
        .link, .unlink => return runLink(args, &refs, out),
        .remove => return runRemove(args, &refs, out),
        .sync => {
            const client = try args.session(init, project);
            defer client.close();
            if (try client.state.setting("url") != null) {
                try args.done();
                try share.refresh(client.state, init.environ_map, true);
                if (out.json) return out.result(.{ .project = project.id, .generation = try client.state.setting("generation"), .sequence = try client.state.setting("sequence") });
                return writer.writeAll("Shared snapshot refreshed.\n");
            }
            try api.recover(client.state, refs.registry);
            const counts = try sync.refresh(project, args.values.items);
            if (out.json) return out.result(counts);
            if (counts.added == 0 and counts.updated == 0 and counts.removed == 0)
                return terminal.line(out.term, .green, "Already up to date.", .{});
            try terminal.line(out.term, .green, "{d} added, {d} updated, {d} removed.", .{ counts.added, counts.updated, counts.removed });
        },
        .doctor => {
            const advice = args.remove("--advice") != null;
            try args.done();
            const report = try Catalog.diagnose(&refs, advice);
            if (out.json) {
                if (advice) try out.result(report) else try out.result(report.issues);
            } else {
                for (report.issues) |issue| {
                    const reason = if (issue.target) |target| try arena.print("{s} {s}", .{ issue.reason, target }) else issue.reason;
                    try out.location(try displayPath(arena, issue.path), issue.line, .red, reason);
                }
                for (report.advice) |item| {
                    const reason = if (item.target) |target| try arena.print("{s} {s}", .{ item.reason, target }) else item.reason;
                    try terminal.line(out.term, .yellow, "{s}  {s}", .{ item.id, reason });
                }
            }
            if (report.issues.len != 0) return error.DoctorProblems;
        },
    }
}

const BriefRecord = struct {
    id: Str,
    title: Str,
    type: Record.Kind,
    state: Record.State,
    status: ?Str,
    conflicts_with: ?Str,

    pub fn jsonStringify(s: BriefRecord, writer: *std.json.Stringify) !void {
        try Record.writeSummary(s, writer);
    }
};

fn briefRecord(s: Record.Summary) BriefRecord {
    return .{ .id = s.id, .title = s.title, .type = s.type, .state = s.state, .status = s.status, .conflicts_with = s.conflicts_with };
}

const excerpt = memory.excerpt;

test "brief excerpts prefer whole words and keep UTF-8 intact" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("First ...", try excerpt(a, "First middle last", 8, .start));
    try std.testing.expectEqualStrings("... last", try excerpt(a, "First middle last", 7, .end));
    try std.testing.expectEqualStrings("日本 ...", try excerpt(a, "日本語版", 7, .start));
    try std.testing.expectEqualStrings("... 語版", try excerpt(a, "日本語版", 8, .end));
}

fn printWorkSummary(arena: mem.Allocator, record: Record, unresolved: []const Str, changed: []const verification_history.Change, view: ItemView, out: Output) !void {
    const work = record.taskSummary();
    const flow = try api.workflow(record);
    if (view == .brief) {
        return out.result(.{
            .record = briefRecord(record.summary),
            .workflow = flow,
            .objective = if (work.objective) |text| try excerpt(arena, text, 240, .start) else null,
            .progress = if (work.progress) |text| try excerpt(arena, text, 480, .end) else null,
            .verification = if (work.verification) |text| try excerpt(arena, text, 320, .end) else null,
            .verified = record.verified,
            .changed_files = changed,
            .unresolved = unresolved,
            .next_step = work.next,
        });
    }
    const handoff = view == .inspect;
    var progress = work.progress;
    if (handoff and work.attempts != null and progress != null and mem.eql(u8, work.attempts.?, progress.?)) progress = null;
    if (out.json) {
        const format: enum { summary, changed, handoff } = if (handoff) .handoff else if (changed.len > 0) .changed else .summary;
        switch (format) {
            inline else => |mode| return out.result(.{
                .record = record.summary,
                .subject = record.subject,
                .conditions = record.conditions,
                .content = record.content,
                .files = record.files,
                .tags = if (mode == .handoff) {} else record.tags,
                .links = record.links,
                .workflow = flow,
                .objective = work.objective orelse record.summary.title,
                .attempts = if (mode == .handoff) work.attempts else {},
                .progress = progress,
                .verification = work.verification,
                .verified = record.verified,
                .changed_files = if (mode == .summary) {} else changed,
                .unresolved = unresolved,
                .next_step = work.next,
            }),
        }
    }
    var list = out.list();
    try list.details(arena, record.summary, record);
    if (flow.review != .none) {
        try list.field("Review", @tagName(flow.review));
        try list.field("Stage", @tagName(flow.phase));
        if (flow.implementation_check) |check| try list.field("Check", check);
    }
    if (flow.commit) |commit| try list.field("Commit", commit);
    if (record.files.len != 0) try list.field("Files", try mem.join(arena, ", ", record.files));
    if (work.objective) |text| {
        if (!mem.eql(u8, text, record.summary.title)) try list.field("Objective", text);
    }
    if (work.attempts) |text| try list.field("Attempts", text);
    if (progress) |text| try list.field("Progress", text);
    if (work.verification) |text| try list.field("Verification", text);
    if (record.verified) |date| try list.field("Verified", date);
    for (changed) |change| {
        try list.warningField("Since check", try change.describe(arena), null);
    }
    if (unresolved.len != 0) {
        try list.warningField("Unresolved", try mem.join(arena, ", ", unresolved), terminal.id_color);
    }
    if (work.next) |text| try list.field("Next step", text);
}

test {
    _ = api;
    _ = help;
    _ = Output;
    _ = review;
    _ = List;
    _ = Show;
    _ = Search;
    _ = Project;
    _ = Registry;
    _ = Record;
    _ = Catalog;
    _ = index;
    _ = retrieval;
    _ = source;
}

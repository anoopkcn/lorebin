const std = @import("std");
const version = @import("options").version;
const mem = std.mem;
const Io = std.Io;
const terminal = @import("terminal.zig");
const diagnostic = terminal.diagnostic;
const Project = @import("Project.zig");
const why = @import("why.zig");
const Trace = @import("history.zig").Trace;
const diff = @import("diff.zig");
const Registry = @import("Registry.zig");
const Record = @import("Record.zig");
const List = @import("List.zig");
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
const skill = @import("skill.zig");
const help = @import("help.zig");
const Command = help.Command;
const Str = []const u8;

fn invalid(comptime fmt: Str, values: anytype) error{UsageError} {
    diagnostic(.red, fmt, values);
    return error.UsageError;
}

const Args = struct {
    values: std.ArrayList(Str),
    flag_end: usize,
    topic: ?Command = null,
    action: ?help.SuggestionAction = null,

    fn init(arena: mem.Allocator, argv: []const [:0]const u8) !Args {
        var values: std.ArrayList(Str) = .empty;
        try values.ensureTotalCapacity(arena, argv.len - 1);
        var flag_end: ?usize = null;
        for (argv[1..]) |arg| {
            if (flag_end == null and mem.eql(u8, arg, "--")) {
                flag_end = values.items.len;
                continue;
            }
            const value: Str = if (flag_end == null and arg.len == 2 and arg[0] == '-') switch (arg[1]) {
                'a' => "--all",
                'e' => "--edit",
                'f' => "--file",
                'h' => "--help",
                'm' => "--message",
                'n' => "--limit",
                'r' => "--reverse",
                't' => "--type",
                else => arg,
            } else arg;
            values.appendAssumeCapacity(value);
        }
        return .{ .values = values, .flag_end = flag_end orelse values.items.len };
    }

    fn command(args: *Args, comptime T: type) !?T {
        if (args.values.items.len == 0) return null;
        if (args.flag_end > 0) args.flag_end -= 1;
        const name = args.values.orderedRemove(0);
        if (T == Command and mem.eql(u8, name, "ls")) return .list;
        return std.meta.stringToEnum(T, name) orelse error.InvalidInput;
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

    fn checkShowOptions(args: Args, view: ?help.ShowView) !void {
        const options = if (view) |mode| mode.options() else &.{};
        flags: for (args.values.items[0..args.flag_end]) |arg| {
            const name = mem.cutPrefix(u8, arg, "--") orelse continue;
            for (options) |allowed| {
                if (mem.eql(u8, name, @tagName(allowed))) continue :flags;
            }
            if (mem.eql(u8, name, "since") or mem.eql(u8, name, "limit"))
                return invalid("Use {s} with 'show --stale' to filter the project report.", .{arg});
            if (mem.eql(u8, name, "tool") or mem.eql(u8, name, "dependency"))
                return invalid("Use {s} with 'show ID --evidence' or 'show --stale'.", .{arg});
            return invalid("Remove {s} from '{s}'.", .{ arg, if (view) |mode| mode.usage() else "show ID" });
        }
    }

    fn statusFilter(args: *Args, kind: ?Record.Kind) !?Str {
        const state = try args.once("--status") orelse return null;
        if (kind != null and kind != .task) return invalid("Only tasks have a status. Remove --status or use --type task.", .{});
        return taskStatus(state);
    }

    fn taskStatus(value: ?Str) !?Str {
        const v = value orelse return null;
        if (std.ascii.eqlIgnoreCase(v, "open")) return "OPEN";
        if (std.ascii.eqlIgnoreCase(v, "closed")) return "CLOSED";
        return invalid("Use open or closed for a task status.", .{});
    }

    fn recordType(args: *Args) !?Record.Kind {
        const name = try args.once("--type") orelse return null;
        return std.meta.stringToEnum(Record.Kind, name) orelse error.InvalidInput;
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

const Output = struct {
    term: Io.Terminal,
    tty: bool,
    json: bool,

    fn writeJson(out: Output, value: anytype) !void {
        try std.json.Stringify.value(value, .{}, out.term.writer);
        try out.term.writer.writeByte('\n');
    }

    fn result(out: Output, value: anytype) !void {
        try out.writeJson(.{ .version = 1, .result = value });
    }

    fn helpPage(out: Output, value: Str) !void {
        if (out.json) return out.result(value);
        return help.write(out.term, value);
    }

    fn saved(out: Output, summary: anytype) !void {
        if (out.json) return out.result(summary);
        try out.term.writer.print("{s}\n", .{summary.id});
    }

    fn list(out: Output, io: Io) !List {
        return .{ .term = out.term, .columns = if (out.tty) try List.terminalWidth(io) else 0 };
    }

    fn briefMatch(out: Output, project: ?Str, id: Str, title: Str) !void {
        var buf: [Project.qualified_len]u8 = undefined;
        const key = if (project) |p| try std.fmt.bufPrint(&buf, "{s}/{s}", .{ p, id }) else id;
        try terminal.idAndTitle(out.term, key, title);
    }

    fn projectInfo(out: Output, project: Project, registry: ?Registry) !void {
        const parent = try project.readProjectId("forked-from");
        const slug = if (registry != null and project.id != null)
            (try registry.?.slugs()).forCheckout(project.id.?, project.path)
        else
            null;
        if (out.json) return out.result(.{ .id = project.id, .slug = slug, .path = project.path, .forked_from = parent });
        if (project.id) |id| {
            try terminal.idAndTitle(out.term, id, project.path);
        } else {
            try terminal.write(out.term, .yellow, "No project ID");
            try out.term.writer.writeAll("  ");
            try terminal.line(out.term, terminal.title_color, "{s}", .{project.path});
        }
        if (slug) |name| try terminal.idField(out.term, "Slug:", name);
        if (parent) |id| try terminal.idField(out.term, "Forked from", id);
    }
};

test "brief search styles full local and qualified IDs without wrapping the titles" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    const out: Output = .{ .term = .{ .writer = &w, .mode = .escape_codes }, .tty = true, .json = false };
    try out.briefMatch(null, "gtkhc87kpdgg", "Collect versions");
    const title = "Investigate how to connect several projects across multiple checkouts";
    try out.briefMatch("p-h905zp1km64f8d3w", "k7mx4p9q2v8d", title);
    try std.testing.expectEqualStrings(
        "\x1b[36mgtkhc87kpdgg\x1b[0m  \x1b[1mCollect versions\x1b[0m\n" ++
            "\x1b[36mp-h905zp1km64f8d3w/k7mx4p9q2v8d\x1b[0m  \x1b[1m" ++ title ++ "\x1b[0m\n",
        w.buffered(),
    );
}

fn fail(code: u8, message: Str) u8 {
    diagnostic(.red, "{s}", .{message});
    return code;
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(arena);
    var args = try Args.init(arena, argv);
    var buffer: [4096]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(init.io, &buffer);
    const code: u8 = if (run(init, &args, &stdout.interface)) 0 else |err| switch (err) {
        error.InvalidInput => {
            if (args.action) |action| {
                diagnostic(.red, "Invalid arguments. Run 'lorebin help suggestion {t}' for usage.", .{action});
            } else if (args.topic) |cmd| {
                diagnostic(.red, "Invalid arguments. Run 'lorebin help {t}' for usage.", .{cmd});
            } else diagnostic(.red, "Invalid arguments. Run 'lorebin help' for usage.", .{});
            return 2;
        },
        error.NoGitWorkTree => return fail(1, "This form of 'why' requires Git and a local working tree. Use PATH:LINE for text searches without Git."),
        error.UnknownCommit => return fail(3, "Commit not found or ambiguous. Use a unique local commit ID or HEAD."),
        error.UnknownRevision => return fail(3, "Cannot resolve --since to a local Git commit. Check the revision and checkout."),
        error.GitDiffFailed, error.InvalidPatch => return fail(1, "Could not read the selected Git changes. Check the local checkout and its history."),
        error.GitOutputTooLong => return fail(1, "Git output exceeded the size limit."),
        error.InvalidLocation => return fail(2, "Invalid source location. Use a project-relative text file and an existing line, starting at 1."),
        error.UsageError, error.InvalidRecord, error.InvalidQuery => return 2,
        error.NoEditor => return fail(2, "Set VISUAL or EDITOR, or supply edit options on the command line."),
        error.EditorFailed => return fail(1, "The editor failed. No changes were saved."),
        error.NoQueryIndex => return fail(1, "No usable index. Run 'lorebin sync' before 'lorebin query'."),
        error.NotConnected => return fail(2, "Enable a direct connection with 'lorebin project connect PROJECT' before sending."),
        error.NoSuggestion => return fail(3, "Suggestion not found in this project and view."),
        error.MissingItem => return fail(3, "No matching record or suggestion in this project."),
        error.SuggestionEdit => return fail(2, "Use 'suggestion edit' for labels, 'suggestion review' for a private note or 'suggestion reply' to send a follow-up."),
        error.SuggestionHistory => return fail(2, "Use 'suggestion history ID' with an inbox or outbox suggestion ID."),
        error.ExternalEdit => return fail(2, "To edit another project's records, select its checkout with --root DIR."),
        error.ProjectEdit => return fail(2, "A project ID selects a checkout. Give 'edit' a record ID."),
        error.InvalidSlug => return fail(2, "Use lowercase letters, digits and internal hyphens for a slug. Full IDs are reserved."),
        error.NotPending => return fail(4, "Only pending suggestions can be reviewed or withdrawn."),
        error.AcceptanceDisabled => return fail(2, "Acceptance is disabled in this checkout. See 'lorebin project acceptance'."),
        error.DecisionTarget => return fail(2, "Choose a local task or note for --into. Decisions require separate review."),
        error.StaleMerge => return fail(5, "The checkout, Git state, record or evidence changed. Run 'suggestion accept ID --into RECORD --preview' again."),
        error.StaleReservation => return 5,
        error.WrongCheckout => return fail(4, "Retry in the checkout where acceptance started."),
        error.SuggestionConflict => return fail(4, "The record conflicts with this suggestion's acceptance. Check the target and suggestion ID."),
        error.LegacyProject => return fail(2, "This project has no ID. Run 'lorebin project upgrade'."),
        error.LegacyRegistry => return fail(1, "The project registry still contains date-based IDs. Use the previous Lorebin version until the IDs are migrated."),
        error.UnsupportedRegistryVersion => return fail(1, "Unsupported project registry version. Keep registry.sqlite and use a compatible Lorebin version."),
        error.DoctorProblems, error.RemovalBlocked => 2,
        error.RecordOnly => return fail(2, "Use 'remove' with a local record ID or slug. Select the checkout with --root DIR."),
        error.NoProject => return fail(3, "No Lorebin project found. Run 'lorebin init'."),
        error.ProjectUnavailable => return fail(3, "Project unavailable. Check 'lorebin project list' or choose a checkout with 'lorebin project prefer DIR'."),
        error.MissingRecord, error.FileNotFound => return fail(3, "Record or path not found."),
        error.Ambiguous => return 4,
        error.SkillConflict, error.PossibleDuplicate => 4,
        error.InvalidSkillTopic => return fail(2, "Unknown skill topic. Run 'lorebin help skill show' to list the topics."),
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

fn runSkill(init: std.process.Init, args: *Args, root: ?Str, out: Output, show_help: bool) !void {
    const arg_count = args.values.items.len;
    if (arg_count > 0 and mem.eql(u8, args.values.items[0], "show")) {
        const guide = switch (arg_count) {
            1 => skill.guide,
            2 => skill.topic(args.values.items[1]) orelse return error.InvalidSkillTopic,
            else => return error.InvalidInput,
        };
        if (show_help) return out.helpPage(help.skill_show);
        return if (out.json) out.result(guide) else out.term.writer.writeAll(guide);
    }
    var options: skill.Options = .{ .root = root };
    options.project = args.remove("--project") != null;
    options.dry_run = args.remove("--dry-run") != null;
    options.force = args.remove("--force") != null;
    while (try args.option("--agent")) |name| {
        options.agents.insert(std.meta.stringToEnum(skill.Agent, name) orelse return error.InvalidInput);
    }
    if (args.values.items.len == 0 and (show_help or arg_count == 0)) return out.helpPage(help.command(.skill));
    const action = std.meta.stringToEnum(skill.Action, try args.one()) orelse return error.InvalidInput;
    if (show_help) return out.helpPage(help.skillAction(action));
    if ((root != null and !options.project) or (options.force and action != .setup) or
        (options.dry_run and action == .status)) return error.InvalidInput;

    const report = try skill.manage(init, action, options);
    if (out.json) try out.result(report) else try report.print(try out.list(init.io));
    if (report.conflict) return error.SkillConflict;
}

fn runProject(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const action = try args.command(help.ProjectAction);
    const arena = init.arena.allocator();
    if (action == null or action == .upgrade or action == .fork) {
        try args.done();
        var project = try Project.open(arena, init.io, root, false);
        defer project.close();
        if (action != null) try project.assignId(action == .fork);
        const registry = Registry.openLocal(init, project);
        defer if (registry) |r| r.close();
        return out.projectInfo(project, registry);
    }

    if (action == .connections or action == .connect or action == .disconnect or action == .scope or action == .acceptance) {
        const project = try Project.open(arena, init.io, root, false);
        defer project.close();
        const id = project.id orelse return error.LegacyProject;
        if (action == .acceptance) {
            const update = try args.command(Registry.Policy);
            try args.done();
            const registry = try Registry.open(init, project, update != null);
            defer registry.close();
            const policy = try registry.acceptance(project, update);
            if (out.json) return out.result(.{ .policy = policy });
            return terminal.line(out.term, if (policy == .disabled) .dim else .bold, "{t}", .{policy});
        }
        if (action == .scope) {
            const update = try args.command(Registry.Scope);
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
            var list = try out.list(init.io);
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
        if (!Project.isProjectRef(name)) return error.InvalidInput;
        const registry = try Registry.open(init, project, true);
        defer registry.close();
        const target = try registry.projectId(name);
        if (mem.eql(u8, id, target)) return error.InvalidInput;
        const enabled = action == .connect;
        try registry.setConnection(project, target, enabled);
        if (out.json) return out.result(.{ .target = target, .enabled = enabled });
        try terminal.write(out.term, terminal.id_color, target);
        try out.term.writer.writeAll("  ");
        return terminal.line(out.term, if (enabled) .green else .dim, "{s}", .{if (enabled) "enabled" else "disabled"});
    }

    if (root != null) return error.InvalidInput;
    switch (action.?) {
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
            var list = try out.list(init.io);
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

fn showStale(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    var options = try comparisonOptions(init.arena.allocator(), args);
    options.since = try args.once("--since");
    const limit = try args.limit();
    if (args.values.items.len != 0) return invalid("Use 'show --stale' without an ID. For one record use 'show ID --evidence'.", .{});
    const project = try Project.open(init.arena.allocator(), init.io, root, false);
    defer project.close();
    const reports = try evidence.stale(project, init.environ_map, options);
    const shown = reports[0..@min(limit orelse reports.len, reports.len)];
    if (out.json) return out.result(shown);
    const w = out.term.writer;
    if (shown.len == 0) return w.writeAll("No changed verification conditions found.\n");
    for (shown) |report| {
        try terminal.write(out.term, terminal.id_color, report.id);
        try w.print("  {s}  {s}\n", .{ report.verified orelse "unknown", try report.warning(project.arena) });
    }
    if (reports.len > shown.len) try w.print("{d} more records omitted.\n", .{reports.len - shown.len});
}

fn showEvidence(init: std.process.Init, project: Project, record: Record, options: evidence.Options, out: Output) !void {
    const arena = project.arena;
    const report = try evidence.inspect(project, init.environ_map, try .fromRecord(arena, record), options);
    if (out.json) return out.result(report);
    var list = try out.list(init.io);
    try list.showRecord(record.summary);
    try list.field("Last check", report.at orelse report.verified orelse "Not recorded");
    if (report.at != null) {
        try list.field("Commit", report.commit orelse "Unavailable");
        try list.field("Local edits", if (report.local_edits) |dirty| if (dirty) "Yes" else "No" else "Unknown");
    }
    for (report.changed) |condition| try list.warningField("Changed", try condition.describe(arena), null);
    for (report.unknown) |condition| try list.field("Unknown", try condition.describe(arena));
    for (report.unchanged) |condition| try list.field("Unchanged", try condition.describe(arena));
    try list.field("Source", report.path);
}

fn runWhy(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    var options: why.Options = .{};
    if (try args.limit()) |limit| options.limit = limit;
    if (try args.count("--max-bytes", 0)) |bytes| options.max_bytes = bytes;
    const file = try args.option("--file");
    const number = try args.once("--line");
    options.comparison = try comparisonOptions(project.arena, args);
    const has_versions = options.comparison.tools.count() != 0 or options.comparison.dependencies.count() != 0;
    const target: ?diff.Target = if (args.remove("--diff") != null)
        .diff
    else if (args.remove("--staged") != null)
        .staged
    else
        null;
    if (target) |selected| {
        if (file != null or number != null or args.values.items.len != 0) return invalid("Choose one target for why, such as --diff or --staged.", .{});
        return runReview(init, project, out, selected, options);
    }
    if (has_versions) return invalid("Use --tool and --dependency only with --diff or --staged.", .{});
    const path, const digits = if (file) |path| blk: {
        try args.done();
        break :blk .{ path, number orelse return invalid("Supply --line with --file.", .{}) };
    } else blk: {
        if (number != null) return invalid("Supply --file with --line.", .{});
        const value = try args.one();
        if (diff.isCommit(value)) return runReview(init, project, out, .{ .commit = value }, options);
        break :blk mem.cutScalarLast(u8, value, ':') orelse return error.InvalidLocation;
    };
    if (path.len == 0 or mem.findNone(u8, digits, "0123456789") != null) return error.InvalidLocation;
    const n = std.fmt.parseUnsigned(usize, digits, 10) catch return error.InvalidLocation;
    const line = source.readLine(project, path, n) catch |err| switch (err) {
        error.InvalidInput, error.SymLinkLoop, error.NotDir, error.IsDir, error.StreamTooLong => return error.InvalidLocation,
        else => return err,
    };
    const result = try why.explain(project, init.environ_map, line, options);
    if (out.json) return out.result(result);
    try terminal.line(out.term, .bold, "{s}:{d}", .{ result.path, result.line });
    try writeTrace(out, result.history);
    try writeWhyMatches(init, project, out, result);
}

fn runReview(init: std.process.Init, project: Project, out: Output, target: diff.Target, options: why.Options) !void {
    const result = try why.review(project, init.environ_map, target, options);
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
    if (skipped.identifiers) try w.print("Only the first {d} distinct identifiers were searched.\n", .{why.max_review_names});
    if (skipped.candidates) try w.writeAll("Some candidate records were skipped at the search limit.\n");
    for (result.warnings) |warning| try terminal.line(out.term, .yellow, "Recheck {s}  {s}", .{ warning.id, warning.reason });
    if (skipped.patch != null and result.matches.len == 0 and result.omitted == 0) return;
    try writeWhyMatches(init, project, out, result);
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

fn writeWhyMatches(init: std.process.Init, project: Project, out: Output, result: anytype) !void {
    var list = try out.list(init.io);
    list.spaced = true;
    const arena = project.arena;
    const w = out.term.writer;
    const reviewing = @TypeOf(result) == why.Review;
    const trace = if (reviewing) result.history orelse Trace{} else result.history;
    if (result.matches.len == 0) {
        if (result.omitted > 0) return w.writeAll("No matching passage fits the byte budget.\n");
        return w.writeAll("No matching evidence in local records.\n");
    }
    try w.writeByte('\n');
    for (result.matches) |match| {
        try list.record(match.record);
        if (reviewing) {
            const count = @min(4, match.locations.len);
            for (match.locations[0..count]) |location| {
                const text = try arena.print("{s}:{d} ({s})", .{ try displayPath(arena, location.path), location.line, location.name });
                try list.field(if (location.side == .old) "Removed" else "Added", text);
            }
            if (match.locations.len > count) try list.field("Other lines", try arena.print("{d} more in --json", .{match.locations.len - count}));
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
            try list.field(if (match.git == null) "Text only" else "Text match", reason);
            if (identifier.via) |via| try list.field("Earlier record", try arena.print("{s}:{d}", .{ via.id, via.line }));
        }
        try list.field("Source", try arena.print("{s}:{d}", .{ match.record.path, match.passage.line }));
        try list.passage(match.passage.heading, match.passage.text);
        if (reviewing) {
            if (match.findings) |extra| {
                try list.field("Source", try arena.print("{s}:{d}", .{ match.record.path, extra.line }));
                try list.passage(extra.heading, extra.text);
            }
        }
    }
    if (result.omitted > 0) try w.print("\n{d} more {s} omitted. Use --limit or --max-bytes to show more.\n", .{ result.omitted, if (result.omitted == 1) "match" else "matches" });
}

fn runSearch(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const arena = init.arena.allocator();
    var selection = try args.selection(arena);
    if (selection.mode == .worktrees) return invalid("Use --worktrees with similar. Use --local for this checkout.", .{});
    var scope = selection.mode;
    const steps = try args.count("--depth", 1);
    if (steps != null and scope != .connected) return invalid("Use --depth with --connected.", .{});
    const depth = steps orelse 1;
    const file = if (try args.option("--file")) |path| try recordPath(arena, path) else null;
    const limit = try args.limit();
    const brief = args.remove("--brief") != null;
    const kind = try args.recordType();
    var query: index.Query = .{
        .file = file,
        .kind = kind,
        .status = try args.statusFilter(kind),
        .tag = try args.option("--tag"),
    };
    if (brief) {
        if (args.flagIndex("--max-bytes") != null) return invalid("Remove --max-bytes for --brief. Use --limit to cap titles.", .{});
        query.budget = .{ .titles = limit orelse 5 };
    } else if (try args.count("--max-bytes", 0)) |bytes| {
        query.budget = .{ .passage_bytes = bytes };
    }
    query.text = if (args.values.items.len == 0 and file != null) null else try args.one();
    const current = Project.open(arena, init.io, root, false) catch |err|
        if (err == error.NoProject and selection.allowsNoProject() and root == null) null else return err;
    defer if (current) |p| p.close();
    if (scope == .connected and current.?.id == null) return error.LegacyProject;
    const opened = if (scope == null or scope == .local)
        Registry.openLocal(init, current.?)
    else
        try Registry.open(init, current, false);
    defer if (opened) |r| r.close();
    if (scope == null) {
        scope = if (opened != null and (opened.?.searchScope(current.?, null) catch .local) == .connected) .connected else .local;
    }
    var result = if (scope == .local) try index.search(current.?, query) else blk: {
        const registry = opened.?;
        if (scope == .projects) try selection.resolve(registry);
        var selected = selection.projects;
        var groups: std.ArrayList(retrieval.Group) = .empty;
        if (scope == .connected) {
            try selected.put(arena, current.?.id.?, depth);
        } else if (scope == .global) {
            if (current) |p| try selected.put(arena, p.id orelse "", 0);
            for (try registry.projectIds(null)) |id| try selected.put(arena, id, 0);
        }
        var failed: ?anyerror = null;
        var i: usize = 0;
        while (i < selected.count()) : (i += 1) {
            const id = selected.keys()[i];
            const here = current != null and mem.eql(u8, current.?.id orelse "", id);
            const project = if (here) current.? else registry.resolve(id) catch |err| {
                if (err != error.Ambiguous and err != error.ProjectUnavailable) return err;
                if (err == error.ProjectUnavailable) diagnostic(.yellow, "Skipping unavailable project {s}.", .{id});
                failed = err;
                continue;
            };
            defer if (!here) project.close();
            const remaining = selected.values()[i];
            if (remaining > 0) {
                for (try registry.projectIds(project)) |target| {
                    const entry = try selected.getOrPut(arena, target);
                    if (!entry.found_existing) entry.value_ptr.* = remaining - 1;
                }
            }
            const ranked = index.collect(project, query) catch |err| {
                if (here or err == error.OutOfMemory) return err;
                diagnostic(.yellow, "Skipping {s} ({s}): {t}", .{ id, project.path, err });
                failed = err;
                continue;
            };
            try groups.append(arena, .{
                .project = .{ .id = project.id, .root = project.path, .local = here },
                .ranked = ranked,
            });
        }
        if (groups.items.len == 0) if (failed) |err| return err;
        break :blk try retrieval.merge(arena, groups.items, query.budget);
    };
    if (brief) {
        const Entry = struct { id: Str, title: Str, project: ?Str };
        var matches: std.ArrayList(Entry) = .empty;
        for (result.matches) |match| {
            const project = if (match.project != null and !match.project.?.local) match.project.?.id else null;
            if (out.json) {
                try matches.append(arena, .{ .id = match.record.id, .title = match.record.title, .project = project });
            } else {
                try out.briefMatch(project, match.record.id, match.record.title);
            }
        }
        if (out.json) try out.result(.{ .matches = matches.items });
        return;
    }
    if (limit) |n| if (n < result.matches.len) {
        for (result.matches[n..]) |m| result.omitted += m.passages.len;
        result.matches = result.matches[0..n];
    };
    if (out.json) return out.result(result);
    var list = try out.list(init.io);
    list.spaced = true;
    if (out.tty and scope == .local and result.matches.len > 0) list.abbreviate(current.?, opened, result.matches);
    for (result.matches) |match| {
        try list.record(match.record);
        if (match.project) |p| {
            try list.idField("Project", p.id orelse "local");
            try list.field("Checkout", p.root);
        }
        try list.field("Matched", try mem.join(arena, ", ", match.reasons));
        try list.field("Path", match.record.path);
        for (match.passages) |passage| try list.passage(passage.heading, passage.text);
    }
    if (result.omitted != 0) {
        if (result.matches.len != 0) try out.term.writer.writeByte('\n');
        try terminal.line(out.term, .dim, "Omitted {d} passages.", .{result.omitted});
    }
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
    var supplied = Io.Writer.Allocating.init(project.arena);
    inline for (.{ "tool", "dependency", "input" }) |kind| {
        while (try args.option("--" ++ kind)) |value| {
            var item = value;
            if (comptime mem.eql(u8, kind, "input")) {
                if (mem.find(u8, value, "<!--") != null) return error.InvalidInput;
                item = verification_history.relativePath(try recordPath(project.arena, value)) orelse return error.InvalidInput;
            } else {
                _ = try evidence.version(value);
            }
            try supplied.writer.print("\n- Supplied " ++ kind ++ ": {s}", .{item});
        }
    }
    return verification_history.Capture.now(project, init.environ_map, supplied.written());
}

const Field = enum {
    TAGS,
    FILES,
    SOURCE,
    @"DEPENDS-ON",
    SUPERSEDES,

    fn resolve(field: Field, refs: *Registry.References, value: Str) !Str {
        return switch (field) {
            .TAGS => checkedItem(value),
            .FILES => recordPath(refs.local.arena, try checkedItem(value)),
            .SOURCE => refs.resolveTarget(value),
            .@"DEPENDS-ON", .SUPERSEDES => refs.local.resolve(value),
        };
    }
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

fn runNew(init: std.process.Init, args: *Args, project: Project, out: Output, destination: enum { record, inbox, send }) !void {
    const arena = project.arena;
    const queued = destination != .record;
    const check = destination != .send and args.remove("--check") != null;
    var files: std.ArrayList(Str) = .empty;
    const kind = try args.recordType() orelse .task;
    const input: ?Input = if (args.remove("--edit") != null) .editor else try Input.parse(args);
    var refs: Registry.References = .{
        .init = init,
        .local = project,
        .registry = if (queued) null else Registry.openLocal(init, project),
    };
    defer if (refs.registry) |r| r.close();
    var properties = Io.Writer.Allocating.init(arena);
    if (!queued) if (try args.option("--slug")) |slug| {
        try properties.writer.print("- SLUG: {s}\n", .{try checkedItem(slug)});
    };
    if (destination != .send) {
        for ([_]struct { Str, Field }{
            .{ "--tag", .TAGS },
            .{ "--file", .FILES },
            .{ "--depends-on", .@"DEPENDS-ON" },
            .{ "--source", .SOURCE },
            .{ "--supersedes", .SUPERSEDES },
        }) |option| {
            const flag, const field = option;
            if (queued and field != .TAGS and field != .FILES) continue;
            var first = true;
            while (try args.option(flag)) |value| {
                if (first) try properties.writer.print("- {t}: ", .{field}) else try properties.writer.writeAll(", ");
                const resolved = try field.resolve(&refs, value);
                if (field == .FILES and check) try files.append(arena, resolved);
                try properties.writer.writeAll(resolved);
                first = false;
            }
            if (!first) try properties.writer.writeByte('\n');
        }
    }

    if (queued) {
        const here = project.id orelse return error.LegacyProject;
        const source_ref = try args.option("--source");
        const resubmit = args.remove("--resubmit") != null;
        if (kind == .decision) return invalid("Suggestions must be tasks or notes.", .{});
        const target = if (destination == .send) blk: {
            if (args.values.items.len != 2 or source_ref == null or input == null) return invalid("Use 'suggestion send PROJECT TITLE' with one --source and a message.", .{});
            if (args.flag_end != 0) args.flag_end -= 1;
            const name = try singleLine(args.values.orderedRemove(0));
            if (!Project.isProjectRef(name)) return error.InvalidInput;
            break :blk name;
        } else null;
        const title = try args.one();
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
            if (refs.registry == null) refs.registry = try Registry.open(init, project, true);
            try checkDuplicates(project, refs.registry, title, kind, files.items, out);
        }
        const body = if (input) |source_input| try source_input.read(init, project) else "";
        if (refs.registry == null) refs.registry = try Registry.open(init, project, true);
        const result = try Suggestion.send(refs.registry.?, project, .{
            .id = try Project.newSuggestionId(arena, init.io),
            .sender = here,
            .recipient = recipient,
            .source = citation,
            .type = kind,
            .title = title,
            .properties = properties.written(),
            .body = body,
        }, resubmit);
        if (out.json) return out.result(result);
        if (result.status != .pending) {
            var list = try out.list(init.io);
            return list.suggestion(result, result.boxFor(here), .full);
        }
        return out.term.writer.print("{s}\n", .{result.id});
    }

    if (try args.option("--origin")) |value| {
        const origin = if (Project.qualified(value) != null) value else try refs.resolveTarget(value);
        try properties.writer.print("- ORIGIN: {s}\n", .{origin});
    }
    const capture = try captureVerification(init, args, project);
    if (capture.date) |date| try properties.writer.print("- VERIFIED: {s}\n", .{date});
    const title = try args.one();
    if (check) try checkDuplicates(project, refs.registry, title, kind, files.items, out);
    if (input) |body| try properties.writer.print("\n{s}\n", .{mem.trimEnd(u8, try body.read(init, project), "\r\n")});
    var text = try Record.render(arena, init.io, title, kind, properties.written());
    if (capture.conditions) |conditions| {
        const draft = try Record.parse(arena, "", text, "");
        text = try draft.edited(arena, .{ .new_section = conditions });
    }
    try out.saved(try project.publish(refs.registry, null, text));
}

fn runSuggestions(init: std.process.Init, args: *Args, project: Project, out: Output, cmd: help.SuggestionAction) !void {
    const here = project.id orelse return error.LegacyProject;
    switch (cmd) {
        .new => return runNew(init, args, project, out, .inbox),
        .send => return runNew(init, args, project, out, .send),
        .list => return runList(init, args, project, out, true),
        .edit => {
            var edits: std.ArrayList(Record.Edit) = .empty;
            try labelEdits(project.arena, args, &edits);
            if (edits.items.len == 0) return error.InvalidInput;
            const ref = try args.one();
            const r = try Registry.open(init, project, true);
            defer r.close();
            return out.saved(try Suggestion.edit(r, project, ref, edits.items));
        },
        .history => {
            const ref = try args.one();
            if (Project.isId(ref) or mem.findScalar(u8, ref, '/') != null) return error.SuggestionHistory;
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
                .sender = item.sender,
                .recipient = item.recipient,
                .source = item.source,
                .status = item.status,
                .record_id = item.record_id,
                .history = entries,
            });
            var list = try out.list(init.io);
            try list.suggestion(item, item.boxFor(here), .history);
            return list.history(entries);
        },
        .review, .request, .reply => {
            const reviewer = try args.once("--reviewer");
            const section = if (cmd == .request) "Changes" else try args.once("--section") orelse "Evidence";
            const input = try Input.parse(args) orelse return invalid("Provide a message with -m TEXT or --stdin.", .{});
            const ref = try args.one();
            const body = try input.read(init, project);
            const r = try Registry.open(init, project, true);
            defer r.close();
            const event: Suggestion.Event = switch (cmd) {
                .review => .review,
                .request => .changes_requested,
                .reply => .follow_up,
                else => unreachable,
            };
            return out.saved(try Suggestion.respond(r, project, ref, event, .{
                .section = section,
                .reviewer = reviewer,
                .text = body,
            }));
        },
        .accept, .dismiss, .withdraw => {},
    }
    const into = if (cmd == .accept) try args.option("--into") else null;
    const preview_only = into != null and args.remove("--preview") != null;
    const revision = if (into != null and !preview_only) try args.option("--revision") orelse return error.InvalidInput else null;
    const reason = if (cmd == .dismiss or cmd == .withdraw) try args.option("--message") else null;
    const ref = try args.one();
    const r = try Registry.open(init, project, !preview_only);
    defer r.close();
    if (preview_only) {
        const item = try Suggestion.get(r, here, .inbox, ref);
        if (item.status != .pending) return error.NotPending;
        const record = try project.read(try project.resolve(into.?));
        const preview = try item.preview(r, project, record);
        if (out.json) return out.result(preview);
        var list = try out.list(init.io);
        try list.record(preview.record);
        try list.field("Checkout", preview.root);
        if (preview.branch) |branch| try list.field("Branch", branch);
        if (preview.commit) |commit| try list.idField("Commit", commit);
        try list.idField("Revision", preview.revision);
        try out.term.writer.writeAll("\nProposed addition to ");
        try terminal.line(out.term, .bold, "{s}", .{record.summary.path});
        return out.term.writer.writeAll(preview.text);
    }
    const box: Suggestion.Box = if (cmd == .withdraw) .outbox else .inbox;
    const id = if (Project.isSuggestionId(ref)) ref else (try Suggestion.get(r, here, box, ref)).id;
    const target: ?Suggestion.Target = if (into) |name| .{ .id = try project.resolve(name), .revision = revision.? } else null;
    const result = if (cmd == .accept)
        try Suggestion.accept(r, project, id, target)
    else
        try Suggestion.finish(r, project, id, box, reason);
    if (out.json) return out.result(result);
    try out.term.writer.print("{s}\n", .{if (cmd == .accept) result.record_id.? else result.id});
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
    const report = try @import("remove.zig").run(refs.local, ref, item.record, revision, dry_run);
    if (out.json) {
        try out.result(report);
    } else if (report.blocked()) {
        diagnostic(.red, "Cannot remove {s}. Resolve the following references or attachments first.", .{report.id});
        for (report.references) |hit| diagnostic(.yellow, "{s}:{d}", .{ hit.path, hit.line });
        for (report.attachments) |name| diagnostic(.yellow, "Attachment: {s}", .{name});
    } else if (dry_run) {
        try terminal.write(out.term, .yellow, "Would remove");
        try out.term.writer.writeByte(' ');
        try terminal.idAndTitle(out.term, report.id, report.title);
        try terminal.idField(out.term, "Revision:", report.revision);
    } else try out.term.writer.print("{s}\n", .{report.id});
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

fn runEdit(init: std.process.Init, args: *Args, refs: *Registry.References, out: Output) !void {
    const p = refs.local;
    const arena = p.arena;
    const revision = try args.option("--revision");
    var edits: std.ArrayList(Record.Edit) = .empty;
    if (try args.option("--title")) |title| try edits.append(arena, .{ .title = title });
    try labelEdits(arena, args, &edits);
    if (try Args.taskStatus(try args.once("--status"))) |v| try edits.append(arena, .{ .field = .{ .key = "STATUS", .value = v } });
    const capture = try captureVerification(init, args, p);
    inline for ([_]struct { Str, Field }{
        .{ "file", .FILES },
        .{ "source", .SOURCE },
        .{ "dependency", .@"DEPENDS-ON" },
    }) |option| {
        const name, const field = option;
        inline for (.{ .add, .remove }) |action| {
            while (try args.option("--" ++ @tagName(action) ++ "-" ++ name)) |v| {
                const value = if (action == .remove and (Project.isId(v) or Project.qualified(v) != null)) v else try field.resolve(refs, v);
                try edits.append(arena, .{ .field = .{ .key = @tagName(field), .value = value, .action = action } });
            }
        }
    }
    const append = try args.option("--append");
    const heading = append orelse try args.option("--replace");
    const input = try Input.parse(args);
    if ((heading != null) != (input != null)) return error.InvalidInput;
    while (try args.option("--clear")) |section| {
        if (std.ascii.eqlIgnoreCase(section, heading orelse "")) return error.InvalidInput;
        try edits.append(arena, .{ .replace = .{ .section = section, .text = null } });
    }
    const ref = try args.one();
    if (Project.isProjectId(ref)) return error.ProjectEdit;
    var target = try Project.splitReference(ref);
    if (target.project) |name| {
        if (!Project.isProjectId(name)) target.project = try (refs.registry orelse return error.ProjectUnavailable).projectId(name);
    }
    const item = try resolveItem(p, refs.registry, target);
    if (item == .suggestion) return error.SuggestionEdit;
    if (input) |body| {
        const text = try body.read(init, p);
        try edits.append(arena, if (append) |section|
            .{ .append = .{ .section = section, .text = text } }
        else
            .{ .replace = .{ .section = heading.?, .text = text } });
    }
    const id = item.record;
    if (capture.date) |date| try edits.append(arena, .{ .field = .{ .key = "VERIFIED", .value = date } });
    if (capture.conditions) |conditions| try edits.append(arena, .{ .new_section = conditions });
    if (edits.items.len == 0) {
        const record = try p.read(id);
        if (revision) |expected| if (!mem.eql(u8, expected, record.summary.revision)) return error.StaleRevision;
        const text = try openEditor(init, p, record.text);
        return out.saved(try p.update(refs.registry, id, record.summary.revision, &.{.{ .rewrite = text }}));
    }
    try out.saved(try p.update(refs.registry, id, revision, edits.items));
}

fn runList(init: std.process.Init, args: *Args, project: Project, out: Output, suggestions: bool) !void {
    const arena = project.arena;
    const kind = try args.recordType();
    const all = args.remove("--all") != null;
    const reverse = args.remove("--reverse") != null;
    const tag = try args.option("--tag");
    const path = if (try args.option("--file")) |v| try recordPath(arena, v) else null;
    const limit = try args.limit();
    const status = if (suggestions) try args.once("--status") else try args.statusFilter(kind);
    if (all and status != null) return invalid("Choose either --all or --status.", .{});
    var list = try out.list(init.io);
    if (suggestions) {
        try args.done();
        if (kind == .decision) return invalid("Suggestions must be tasks or notes.", .{});
        const here = project.id orelse return error.LegacyProject;
        const filter: Suggestion.ListFilter = if (status) |v| .{
            .status = std.meta.stringToEnum(Suggestion.Status, v) orelse return invalid("Use pending, accepting, accepted, dismissed or withdrawn for suggestion status.", .{}),
        } else if (all) .all else .combined;
        const r = try Registry.open(init, project, false);
        defer r.close();
        const items = try Suggestion.list(r, here, filter);
        var filtered: std.ArrayList(Suggestion) = .empty;
        for (0..items.len) |i| {
            const item = items[if (reverse) items.len - 1 - i else i];
            if (kind) |k| if (k != item.type) continue;
            if (tag != null or path != null) {
                const header = try item.header(project);
                if (tag) |v| if (!index.contains(header.tags, v) and !index.contains(item.local_tags, v)) continue;
                if (path) |v| if (!index.contains(header.files, v)) continue;
            }
            if (!item.isLocal() or item.slug != null or item.reason != null or item.record_id != null or item.request != null) list.spaced = true;
            try filtered.append(arena, item);
            if (limit == filtered.items.len) break;
        }
        if (out.json) return out.result(filtered.items);
        if (out.tty and filtered.items.len > 0) list.abbreviate(project, r, filtered.items);
        for (filtered.items) |item| try list.suggestion(item, item.boxFor(here), .brief);
        return;
    }
    const current = args.remove("--current") != null;
    const ready = args.remove("--ready") != null;
    const updated = args.remove("--updated") != null;
    try args.done();
    if (current and (all or ready or status != null)) return invalid("Use --current without --all, --ready or --status.", .{});
    if (ready and kind != null and kind != .task) return invalid("Use --ready only with tasks.", .{});
    if (ready and (all or status != null)) return invalid("Use --ready without --all or --status.", .{});
    const selected: ?Record.Kind = if (all or current) kind else kind orelse .task;
    const overview = out.tty and !all and !current and !ready and kind == null and status == null and tag == null and path == null;
    var counts: Record.Counts = undefined;
    const records = try index.list(project, .{
        .kind = selected,
        .task_status = if (all) null else status orelse "OPEN",
        .current_only = !all and (selected != .task or overview),
        .counts = if (overview) &counts else null,
        .ready = ready,
        .descending = !reverse,
        .sort_by = if (updated) .updated else .created,
        .tag = tag,
        .file = path,
        .limit = limit,
    });
    if (out.json) return out.result(records);
    const registry = if (out.tty and (records.len > 0 or overview)) Registry.openLocal(init, project) else null;
    defer if (registry) |r| r.close();
    if (out.tty and records.len > 0) list.abbreviate(project, registry, records);
    for (records) |item| {
        try list.record(item);
        if (updated) try list.field(if (mem.eql(u8, item.created, item.updated)) "Created" else "Updated", item.updated);
    }
    if (overview) {
        const inbox_count = if (registry) |r| Suggestion.inboxCount(r, project.id.?) catch null else null;
        try list.overview(counts, inbox_count);
    }
}

fn runSimilar(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const arena = init.arena.allocator();
    const selection = try args.selection(arena);
    const limit = try args.limit();
    if (try args.once("--id")) |ref| {
        if (args.values.items.len != 0) return invalid("Use either --id ID or a title with optional --file and --type filters.", .{});
        return runItem(init, root, out, ref, .{ .similar = .{ .selection = selection, .limit = limit } });
    }
    var files: std.ArrayList(Str) = .empty;
    while (try args.option("--file")) |path| try files.append(arena, try recordPath(arena, path));
    const query: index.SimilarQuery = .{ .kind = try args.recordType(), .files = files.items, .title = try args.one() };
    const current = Project.open(arena, init.io, root, false) catch |err|
        if (err == error.NoProject and selection.allowsNoProject() and root == null) null else return err;
    defer if (current) |p| p.close();
    const registry = if (selection.allowsNoProject()) try Registry.open(init, current, false) else Registry.openLocal(init, current.?);
    defer if (registry) |r| r.close();
    return printSimilar(init, current, registry, .{ .selection = selection, .query = query, .limit = limit }, out);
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
    var list = try out.list(init.io);
    list.spaced = true;
    for (result.matches) |match| list.measure(match.best.id);
    for (result.matches) |match| try match.print(init.arena.allocator(), &list);
}

const ItemView = union(enum) {
    summary,
    brief,
    full,
    evidence: evidence.Options,
    similar: struct { selection: Registry.Selection, limit: ?usize },
};

fn runShow(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const mode = try args.showView();
    try args.checkShowOptions(mode);
    const view: ItemView = if (mode) |selected| switch (selected) {
        .stale => return showStale(init, args, root, out),
        .brief => .brief,
        .full => .full,
        .evidence => .{ .evidence = try comparisonOptions(init.arena.allocator(), args) },
    } else .summary;
    if (args.values.items.len != 1)
        return invalid("Use '{s}' with one ID or slug.", .{if (mode) |v| v.usage() else "show ID"});
    return runItem(init, root, out, try args.one(), view);
}

fn runItem(init: std.process.Init, root: ?Str, out: Output, value: Str, view: ItemView) !void {
    const arena = init.arena.allocator();
    var selection: Registry.Selection = if (view == .similar) view.similar.selection else .{};
    var reference = try Project.splitReference(value);
    const info = Project.isProjectId(value);
    const bare_slug = view == .summary and Record.validSlug(value);
    const name = if (info) value else reference.project;
    const current = Project.open(arena, init.io, root, false) catch |err|
        if (err == error.NoProject and root == null and (name != null or bare_slug)) null else return err;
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
        if (view != .summary) return error.InvalidInput;
        return out.projectInfo(project, registry);
    }
    const target_item = item_here orelse try resolveItem(project, registry, reference);
    if ((view == .brief or view == .evidence) and target_item != .record) return error.InvalidInput;
    if (view != .similar and target_item == .suggestion) {
        var item = target_item.suggestion;
        const box = item.boxFor(project.id.?);
        if (view == .full) try item.loadEvidence(registry.?, project.id.?) else item.body = null;
        if (out.json) return out.result(item);
        var list = try out.list(init.io);
        if (view == .full) list.term.mode = .no_color;
        return list.suggestion(item, box, if (view == .full) .full else .summary);
    }
    var record = if (target_item == .record) try project.read(target_item.record) else try target_item.suggestion.header(project);
    if (view == .evidence) return showEvidence(init, project, record, view.evidence, out);
    if (view == .similar) {
        if (!local and selection.mode == null) {
            selection.mode = .projects;
            try selection.projects.put(arena, target.?, 0);
        }
        if (current == null and !selection.allowsNoProject()) return error.NoProject;
        var query: index.SimilarQuery = .{ .title = record.summary.title, .files = record.files };
        if (target_item == .record) query.exclude = record.summary.id else query.exclude_suggestion = record.summary.id;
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
            const checks = try verification_history.checks(arena, record);
            if (record.summary.type == .task) {
                if (checks.len == 0) return out.result(.{ .record = record.summary, .text = record.text });
                return out.result(.{ .record = record.summary, .text = record.text, .checks = checks });
            }
            if (checks.len == 0) return out.result(.{ .record = record.summary, .text = record.text, .superseded_by = replacements });
            return out.result(.{ .record = record.summary, .text = record.text, .superseded_by = replacements, .checks = checks });
        }
        for (replacements orelse &.{}) |id| diagnostic(.yellow, "Superseded by {s}.", .{id});
        if (record.summary.conflicts_with) |id| diagnostic(.yellow, "Conflicts with {s}. Run 'lorebin doctor'.", .{id});
        return out.term.writer.print("{s}  revision {s}\n{s}", .{ record.summary.id, record.summary.revision, record.text });
    }
    var list = try out.list(init.io);
    if (!out.json) {
        try list.showRecord(record.summary);
        for (replacements orelse &.{}) |id| try list.idField("Superseded by", id);
        if (view != .brief) {
            try list.field("Created", record.summary.created);
            if (!mem.eql(u8, record.summary.created, record.summary.updated)) try list.field("Updated", record.summary.updated);
            if (record.tags.len != 0) try list.field("Tags", try mem.join(arena, ", ", record.tags));
            if (record.files.len != 0) try list.field("Files", try mem.join(arena, ", ", record.files));
            for (record.links) |link| switch (link.kind) {
                .SOURCE => try list.idField("Source", link.target),
                .ORIGIN => try list.idField("Origin", link.target),
                .SUPERSEDES => try list.idField("Supersedes", link.target),
                .@"DEPENDS-ON" => try list.idField("Depends on", link.target),
            };
        }
    }
    if (record.summary.type != .task) {
        var summary: Str = "";
        for (record.sections) |section| {
            if (try verification_history.Check.fromSection(arena, section) != null) continue;
            var paragraphs = section.paragraphs();
            const text = paragraphs.next() orelse continue;
            if (summary.len == 0) summary = text;
            if (std.ascii.eqlIgnoreCase(section.baseHeading(), "Decision") or std.ascii.eqlIgnoreCase(section.baseHeading(), "Findings")) summary = text;
        }
        if (view == .brief) {
            summary = try excerpt(arena, summary, 480, .start);
            if (out.json) return out.result(.{ .record = briefRecord(record.summary), .summary = summary, .superseded_by = replacements });
        }
        if (out.json) return out.result(.{ .record = record.summary, .summary = summary, .tags = record.tags, .files = record.files, .links = record.links, .superseded_by = replacements });
        if (summary.len != 0) try list.field("Summary", summary);
        return;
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
    try printTaskSummary(arena, record, unresolved.items, changed, view == .brief, out, list);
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
            .source = if (condition.approximate) .mtime else .git,
            .approximate = condition.approximate,
            .commits = null,
            .latest = null,
        });
    }
    return changed.items;
}

fn run(init: std.process.Init, args: *Args, writer: *Io.Writer) !void {
    const arena = init.arena.allocator();
    const io = init.io;
    const json = args.flagIndex("--json") != null;
    terminal.color_allowed = !json and !init.environ_map.contains("NO_COLOR") and
        !mem.eql(u8, init.environ_map.get("TERM") orelse "", "dumb");
    const root = try args.once("--root");
    if (json) _ = args.remove("--json");
    const stdout = Io.File.stdout();
    const tty = !json and try stdout.isTty(io);
    var color = tty and terminal.color_allowed;
    if (color and @import("builtin").os.tag == .windows) stdout.enableAnsiEscapeCodes(io) catch {
        color = false;
    };
    const out: Output = .{
        .term = .{ .writer = writer, .mode = if (color) .escape_codes else .no_color },
        .tty = tty,
        .json = json,
    };
    const help_flag = args.remove("--help") != null;
    const cmd = try args.command(Command) orelse return out.helpPage(help.overview);
    args.topic = cmd;
    if (help_flag or cmd == .help) {
        const topic = if (help_flag) cmd else try args.command(Command) orelse return out.helpPage(help.overview);
        args.topic = topic;
        if (topic == .skill) return runSkill(init, args, root, out, true);
        if (topic == .show) {
            const view = try args.showView();
            if (!help_flag) try args.done();
            return out.helpPage(if (view) |mode| mode.help() else help.command(.show));
        }
        if (topic == .suggestion and args.values.items.len > 0) {
            const action = (try args.command(help.SuggestionAction)).?;
            args.action = action;
            if (!help_flag) try args.done();
            return out.helpPage(help.suggestionAction(action));
        }
        if (topic == .project and args.values.items.len > 0) {
            const action = (try args.command(help.ProjectAction)).?;
            if (!help_flag) try args.done();
            return out.helpPage(help.projectAction(action));
        }
        if (!help_flag) try args.done();
        return out.helpPage(help.command(topic));
    }
    if (cmd == .version or cmd == .@"--version") {
        try args.done();
        if (out.json) return out.result(version);
        try terminal.write(out.term, .cyan, "lorebin");
        return writer.writeAll(" " ++ version ++ "\n");
    }
    if (cmd == .skill) return runSkill(init, args, root, out, false);
    if (cmd == .project) return runProject(init, args, root, out);
    if (cmd == .search) return runSearch(init, args, root, out);
    if (cmd == .similar) return runSimilar(init, args, root, out);
    if (cmd == .show) return runShow(init, args, root, out);
    if (cmd == .suggestion) {
        args.action = try args.command(help.SuggestionAction) orelse return out.helpPage(help.command(.suggestion));
    }
    if (cmd == .init) try args.done();
    const project = try Project.open(arena, io, root, cmd == .init);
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
        .why => return runWhy(init, args, project, out),
        .new => return runNew(init, args, project, out, .record),
        .list => return runList(init, args, project, out, false),
        .suggestion => return runSuggestions(init, args, project, out, args.action.?),
        else => {},
    }
    var refs: Registry.References = .{ .init = init, .local = project, .registry = Registry.openLocal(init, project) };
    defer if (refs.registry) |r| r.close();
    switch (cmd) {
        .help, .version, .@"--version", .skill, .project, .search, .why, .similar, .query, .new, .list, .show, .suggestion => unreachable,
        .init => {
            if (out.json) return out.result(.{ .path = ".lorebin/records" });
            try writer.writeAll("Initialized ");
            try terminal.line(out.term, .bold, ".lorebin/records/", .{});
        },
        .edit => return runEdit(init, args, &refs, out),
        .remove => return runRemove(args, &refs, out),
        .sync => {
            const counts = try sync.refresh(project, args.values.items);
            if (out.json) return out.result(counts);
            if (counts.added == 0 and counts.updated == 0 and counts.removed == 0)
                return terminal.line(out.term, .green, "Already up to date.", .{});
            try terminal.line(out.term, .green, "{d} added, {d} updated, {d} removed.", .{ counts.added, counts.updated, counts.removed });
        },
        .ref, .todo => {
            const request: source.Scan = if (cmd == .ref) .{
                .ref = .{ .id = try refs.resolveTarget(try args.one()) },
            } else blk: {
                const file = try args.optionValue("--file");
                if (file != null and file.?.len == 0) return error.InvalidInput;
                const line = if (try args.once("--line")) |n| std.fmt.parseInt(usize, n, 10) catch return error.InvalidInput else null;
                const revision = try args.option("--revision");
                const apply = args.remove("--apply") != null;
                try args.done();
                if (line == 0 or (file == null and (line != null or revision != null))) return error.InvalidInput;
                break :blk .{ .todo = .{ .file = file, .line = line, .revision = revision, .apply = apply } };
            };
            const hits = try source.scan(project, request);
            if (out.json) return out.result(hits);
            for (hits) |hit| {
                if (hit.id) |id| {
                    try terminal.write(out.term, terminal.id_color, id);
                    try writer.writeAll("  ");
                }
                try terminal.write(out.term, .bold, try displayPath(arena, hit.path));
                try writer.print(":{d}: {s}\n", .{ hit.line, hit.text });
            }
        },
        .doctor => {
            try args.done();
            const issues = try Catalog.problems(&refs);
            if (out.json) {
                try out.result(issues);
            } else for (issues) |issue| {
                try terminal.write(out.term, .bold, issue.path);
                try writer.print(":{d}: ", .{issue.line});
                try terminal.write(out.term, .red, issue.reason);
                if (issue.target) |target| {
                    try writer.writeByte(' ');
                    try terminal.write(out.term, .red, target);
                }
                try writer.writeByte('\n');
            }
            if (issues.len != 0) return error.DoctorProblems;
        },
    }
}

const BriefRecord = struct {
    id: Str,
    title: Str,
    type: Record.Kind,
    status: ?Str,
    conflicts_with: ?Str,

    pub fn jsonStringify(s: BriefRecord, writer: *std.json.Stringify) !void {
        try Record.writeSummary(s, writer);
    }
};

fn briefRecord(s: Record.Summary) BriefRecord {
    return .{ .id = s.id, .title = s.title, .type = s.type, .status = s.status, .conflicts_with = s.conflicts_with };
}

fn excerpt(arena: mem.Allocator, text: Str, bytes: usize, keep: enum { start, end }) !Str {
    if (text.len <= bytes) return text;
    const whitespace = " \t\r\n";
    if (keep == .start) {
        var end = bytes;
        while (end > bytes / 2 and !std.ascii.isWhitespace(text[end])) end -= 1;
        if (end == bytes / 2) end = bytes;
        while (end > 0 and text[end] & 0xc0 == 0x80) end -= 1;
        return arena.print("{s} ...", .{mem.trimEnd(u8, text[0..end], whitespace)});
    }
    var start = text.len - bytes;
    while (start < text.len - bytes / 2 and !std.ascii.isWhitespace(text[start - 1])) start += 1;
    if (start == text.len - bytes / 2) start = text.len - bytes;
    while (start < text.len and text[start] & 0xc0 == 0x80) start += 1;
    return arena.print("... {s}", .{mem.trimStart(u8, text[start..], whitespace)});
}

test "brief excerpts prefer whole words and keep UTF-8 intact" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("First ...", try excerpt(a, "First middle last", 8, .start));
    try std.testing.expectEqualStrings("... last", try excerpt(a, "First middle last", 7, .end));
    try std.testing.expectEqualStrings("日本 ...", try excerpt(a, "日本語版", 7, .start));
    try std.testing.expectEqualStrings("... 語版", try excerpt(a, "日本語版", 8, .end));
}

fn printTaskSummary(arena: mem.Allocator, record: Record, unresolved: []const Str, changed: []const verification_history.Change, brief: bool, out: Output, list: List) !void {
    var preamble = record.sections[0].paragraphs();
    var objective = preamble.next();
    var progress: ?Str = null;
    var verification: ?Str = null;
    var next: ?Str = null;
    for (record.sections, 0..) |section, i| {
        const heading = section.baseHeading();
        const slot: *?Str = if (std.ascii.eqlIgnoreCase(heading, "Objective"))
            &objective
        else if (std.ascii.eqlIgnoreCase(heading, "Next step"))
            &next
        else if (std.ascii.eqlIgnoreCase(heading, "Verification"))
            &verification
        else if (std.ascii.eqlIgnoreCase(heading, "Progress") or
            std.ascii.eqlIgnoreCase(heading, "Attempts") or
            std.ascii.eqlIgnoreCase(heading, "Findings") or
            std.ascii.eqlIgnoreCase(heading, "Resolution"))
            &progress
        else
            continue;
        const text = record.sectionBody(i);
        if (text.len != 0) slot.* = text;
    }
    if (brief) {
        if (objective) |text| objective = try excerpt(arena, text, 240, .start);
        if (progress) |text| progress = try excerpt(arena, text, 480, .end);
        if (verification) |text| verification = try excerpt(arena, text, 320, .end);
        if (out.json) return out.result(.{
            .record = briefRecord(record.summary),
            .objective = objective,
            .progress = progress,
            .verification = verification,
            .verified = record.verified,
            .changed_files = changed,
            .unresolved = unresolved,
            .next_step = next,
        });
    }
    if (out.json) {
        inline for (.{ false, true }) |include| {
            if (include == (changed.len != 0)) return out.result(.{
                .record = record.summary,
                .files = record.files,
                .tags = record.tags,
                .links = record.links,
                .objective = objective orelse record.summary.title,
                .progress = progress,
                .verification = verification,
                .verified = record.verified,
                .changed_files = if (include) changed else {},
                .unresolved = unresolved,
                .next_step = next,
            });
        }
    }
    if (!brief and objective == null) objective = record.summary.title;
    const missing = "Not recorded";
    for ([_]struct { Str, ?Str }{
        .{ "Objective", objective },
        .{ "Progress", progress },
        .{ "Verification", verification },
        .{ "Verified", record.verified },
    }) |row| {
        if (brief and row[1] == null) continue;
        try list.field(row[0], row[1] orelse missing);
    }
    for (changed) |change| {
        const text = if (change.latest == null)
            try arena.print("{s} ({s})", .{ change.path, if (change.approximate) "modified, approximate" else "changed since recorded commit" })
        else if (change.commits) |count|
            try arena.print("{s} ({d} commit{s}, latest {s})", .{ change.path, count, if (count == 1) "" else "s", change.latest.? })
        else
            try arena.print("{s} (modified {s}, approximate)", .{ change.path, change.latest.? });
        try list.warningField("Since check", text, null);
    }
    if (unresolved.len != 0) {
        try list.warningField("Unresolved", try mem.join(arena, ", ", unresolved), terminal.id_color);
    } else if (!brief) {
        try list.field("Unresolved", "None");
    }
    if (!brief or next != null) try list.field("Next step", next orelse missing);
}

test {
    _ = why;
    _ = List;
    _ = Project;
    _ = Registry;
    _ = Record;
    _ = Catalog;
    _ = index;
    _ = retrieval;
    _ = source;
}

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
const model = Record.model;
const memory = @import("memory.zig");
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
            values.appendAssumeCapacity(if (flag_end == null) help.expandAlias(arg) else arg);
        }
        return .{ .values = values, .flag_end = flag_end orelse values.items.len };
    }

    fn command(args: *Args, comptime T: type) !?T {
        if (args.values.items.len == 0) return null;
        if (args.flag_end > 0) args.flag_end -= 1;
        const name = args.values.orderedRemove(0);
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

    fn statusFilter(args: *Args, kind: ?Record.Kind) !?Str {
        const state = try args.once("--status") orelse return null;
        if (kind != null and kind != .work) return invalid("Only work has a status. Remove --status or use --type work.", .{});
        if (std.ascii.eqlIgnoreCase(state, "open")) return "OPEN";
        if (std.ascii.eqlIgnoreCase(state, "closed")) return "CLOSED";
        return invalid("Use open or closed for work status.", .{});
    }

    fn recordType(args: *Args) !?Record.Kind {
        const name = try args.once("--type") orelse return null;
        return std.meta.stringToEnum(Record.Kind, name) orelse {
            if (args.topic == .remember) return invalid("Use --type observation for measurements, or choose finding, decision or constraint.", .{});
            return error.InvalidInput;
        };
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
        error.DecisionApproval => return fail(2, "This would approve a decision. Leave it pending unless the choice is authorized. Use --type decision only for an approved choice."),
        error.DecisionTarget => return fail(2, "Choose local work or a finding for --into. Decisions require separate review."),
        error.StaleMerge => return fail(5, "The checkout, Git state, record or evidence changed. Run 'suggestion accept ID --into RECORD --preview' again."),
        error.StaleReservation => return 5,
        error.WrongCheckout => return fail(4, "Retry in the checkout where acceptance started."),
        error.SuggestionConflict => return fail(4, "The record conflicts with this suggestion's acceptance. Check the target and suggestion ID."),
        error.LegacyProject => return fail(2, "This project has no ID. Run 'lorebin project upgrade'."),
        error.UnsupportedRegistryVersion => return fail(1, "Unsupported project registry version. Keep registry.sqlite and use a compatible Lorebin version."),
        error.DoctorProblems, error.RemovalBlocked => 2,
        error.RecordOnly => return fail(2, "Use 'remove' with a local record ID or slug. Select the checkout with --root DIR."),
        error.NoProject => return fail(3, "No Lorebin project found. Run 'lorebin init'."),
        error.ProjectUnavailable => return fail(3, "Project unavailable. Check 'lorebin project list' or choose a checkout with 'lorebin project prefer DIR'."),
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

fn runSkill(init: std.process.Init, args: *Args, root: ?Str, out: Output, show_help: bool) !void {
    const arg_count = args.values.items.len;
    if (arg_count > 0 and mem.eql(u8, args.values.items[0], "show")) {
        if (arg_count != 1) return error.InvalidInput;
        if (show_help) return out.helpPage(help.skill_show.full);
        return if (out.json) out.result(skill.guide) else out.term.writer.writeAll(skill.guide);
    }
    var options: skill.Options = .{ .root = root };
    options.project = args.remove("--project") != null;
    options.dry_run = args.remove("--dry-run") != null;
    options.force = args.remove("--force") != null;
    while (try args.option("--agent")) |name| {
        options.agents.insert(std.meta.stringToEnum(skill.Agent, name) orelse return error.InvalidInput);
    }
    if (args.values.items.len == 0 and (show_help or arg_count == 0)) return out.helpPage(help.command(.skill).full);
    const action = std.meta.stringToEnum(skill.Action, try args.one()) orelse return error.InvalidInput;
    if (show_help) return out.helpPage(help.skillAction(action).full);
    if ((root != null and !options.project) or (options.force and action != .setup) or
        (options.dry_run and action == .status)) return error.InvalidInput;

    const report = try skill.manage(init, action, options);
    try out.render(init.arena.allocator(), report);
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
        if (!Project.isProjectRef(name)) return error.InvalidInput;
        const registry = try Registry.open(init, project, true);
        defer registry.close();
        const target = try registry.projectId(name);
        if (mem.eql(u8, id, target)) return error.InvalidInput;
        const enabled = action == .connect;
        try registry.setConnection(project, target, enabled);
        if (out.json) return out.result(.{ .target = target, .enabled = enabled });
        var list = out.list();
        return list.item(target, if (enabled) "enabled" else "disabled", if (enabled) .green else .dim, null);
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

fn verifyStale(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    var options = try comparisonOptions(project.arena, args);
    options.since = try args.once("--since");
    const limit = try args.limit();
    if (args.values.items.len != 0) return invalid("Remove {s} from 'verify --stale'. Use 'verify ID' for a single record.", .{args.values.items[0]});
    const reports = try evidence.stale(project, init.environ_map, options);
    const shown = reports[0..@min(limit orelse reports.len, reports.len)];
    if (out.json) return out.result(shown);
    if (shown.len == 0) return out.term.writer.writeAll("No changed verification conditions found.\n");
    var list = out.list();
    for (shown) |report| {
        try list.item(report.id, "stale", .yellow, report.title);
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
    while (try args.option("--when")) |value| try model.Condition.add(&context, arena, value);
    if (args.topic == .resolve) {
        var i: usize = 0;
        while (i < args.flag_end) {
            const flag = args.values.items[i];
            const key = mem.cutPrefix(u8, flag, "--") orelse {
                i += 1;
                continue;
            };
            if (!model.validName(key)) return error.InvalidInput;
            const value = (try args.once(flag)).?;
            try model.Condition.add(&context, arena, try arena.print("{s}={s}", .{ key, value }));
        }
    }
    return .{ .project = project, .env = init.environ_map, .conditions = context.items, .comparison = comparison };
}

fn runGraph(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    const arena = project.arena;
    const context = try readContext(init, project, args);
    if (args.topic == .resolve) {
        const result = try graph.resolve(try args.one(), context);
        return out.render(arena, result);
    }
    const reverse = args.remove("--reverse") != null;
    const depth = try args.count("--depth", 0) orelse 5;
    const limit = try args.limit() orelse 30;
    const id = try project.resolve(try args.one());
    const result = try graph.explain(id, context, reverse, depth, limit);
    return out.render(arena, result);
}

fn lookupOptions(args: *Args, comparison: evidence.Options, limit: ?usize) !memory.Options {
    var options: memory.Options = .{ .comparison = comparison };
    if (limit) |n| options.limit = n;
    if (try args.count("--max-bytes", 0)) |n| options.max_bytes = n;
    return options;
}

fn runRecall(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    const brief = args.remove("--brief") != null;
    const connected = args.remove("--connected") != null;
    const subject = try args.once("--subject");
    const context = try readContext(init, project, args);
    const requested_limit = try args.limit();
    if (connected and (subject != null or context.conditions.len != 0 or args.flagIndex("--line") != null or args.flagIndex("--file") != null))
        return invalid("Use --connected with a text query only. File, line and subject lookups are local.", .{});
    if (try args.once("--line")) |location| {
        if (brief) return invalid("Use --brief with a query or --file.", .{});
        if (subject != null or context.conditions.len != 0) return invalid("Use --line without --subject or --when.", .{});
        const options = try lookupOptions(args, context.comparison, requested_limit);
        try args.done();
        const path, const digits = mem.cutScalarLast(u8, location, ':') orelse return error.InvalidLocation;
        return recallLine(init, project, out, path, digits, options);
    }
    const explicit = subject != null or context.conditions.len != 0;
    const candidate = subject orelse if (args.values.items.len == 1) args.values.items[0] else "";
    if (!connected and (explicit or (model.validName(candidate) and mem.findScalar(u8, candidate, '.') != null))) {
        const catalog = try graph.select(project, candidate, true);
        if (explicit or catalog.records.count() != 0) {
            if (brief) return invalid("Use --brief with a text query or --file.", .{});
            if (subject != null) try args.done() else _ = try args.one();
            const result = try graph.recall(catalog, candidate, context, requested_limit orelse 10);
            return out.render(project.arena, result);
        }
    }
    const options = try lookupOptions(args, context.comparison, requested_limit);
    const file = if (try args.once("--file")) |value|
        verification_history.relativePath(try recordPath(project.arena, value)) orelse return error.InvalidInput
    else
        null;
    const text: ?Str = if (file != null)
        if (args.values.items.len == 0) null else try args.one()
    else blk: {
        const prompt = mem.trim(u8, try args.raw(), " \t\r\n");
        if (prompt.len == 0) return error.InvalidInput;
        break :blk prompt;
    };
    if (connected and project.id == null) return error.LegacyProject;
    const registry = if (connected) try Registry.open(init, project, false) else null;
    defer if (registry) |r| r.close();
    const result = try memory.recall(project, init.environ_map, text, file, options, brief, registry);
    return out.render(project.arena, result);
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
    if ((staged and unstaged) or (commit_id != null and (staged or unstaged)))
        return invalid("Choose one of --diff, --staged or --commit COMMIT.", .{});
    const comparison = try comparisonOptions(project.arena, args);
    if (commit_id != null and (comparison.tools.count() != 0 or comparison.dependencies.count() != 0))
        return invalid("Use --tool and --dependency only with --diff or --staged.", .{});
    const options = try lookupOptions(args, comparison, try args.limit());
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

fn runSearch(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const arena = init.arena.allocator();
    var selection = try args.selection(arena);
    const limit = try args.limit();
    if (args.remove("--similar") != null) {
        if (try args.once("--id")) |ref| {
            if (args.values.items.len != 0) return invalid("Use either --id ID or a title with optional --file and --type filters.", .{});
            return runItem(init, root, out, ref, .{ .similar = .{ .selection = selection, .limit = limit } });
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
    if (selection.mode == .worktrees) return invalid("Use --worktrees with search --similar. Use --local for this checkout.", .{});
    var scope = selection.mode;
    const steps = try args.count("--depth", 1);
    if (steps != null and scope != .connected) return invalid("Use --depth with --connected.", .{});
    const depth = steps orelse 1;
    const file = if (try args.option("--file")) |path| try recordPath(arena, path) else null;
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
    const current = try openCheckout(init, root, selection.allowsNoProject());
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
            query.multi_project = selected.count() > 1;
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
        if (!out.json) if (result.correction) |fix| diagnostic(.yellow, "Spelling: {s} -> {s}", .{ fix.from, fix.to });
        var matches: std.ArrayList(Entry) = .empty;
        for (result.matches) |match| {
            const project = if (match.project != null and !match.project.?.local) match.project.?.id else null;
            if (out.json) {
                try matches.append(arena, .{ .id = match.record.id, .title = match.record.title, .project = project });
            } else {
                try out.briefMatch(project, match.record.id, match.record.title);
            }
        }
        if (out.json) try out.result(.{ .matches = matches.items, .correction = result.correction });
        return;
    }
    if (limit) |n| if (n < result.matches.len) {
        for (result.matches[n..]) |m| result.omitted += m.passages.len;
        result.matches = result.matches[0..n];
    };
    if (out.json) return out.result(result);
    var list = out.list();
    if (result.correction) |fix| try list.correction(fix);
    list.spaced = true;
    if (out.tty and scope == .local and result.matches.len > 0) list.abbreviate(current.?, opened, result.matches);
    list.shared_paths = scope == .local and list.short_ids == null and result.matches.len > 1;
    for (result.matches) |match| {
        try list.record(match.record);
        if (match.project) |p| {
            try list.idField("Project", p.id orelse "local");
            try list.field("Checkout", p.root);
        }
        try list.field("Matched", try mem.join(arena, ", ", match.reasons));
        if (!list.shared_paths) try list.field("Path", match.record.path);
        try list.passages(match.record, match.passages, false);
    }
    if (list.shared_paths) try list.pathTemplate();
    try list.omitted(result.omitted, .passage, false);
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

fn runVerify(init: std.process.Init, args: *Args, refs: *Registry.References, out: Output) !void {
    const project = refs.local;
    if (args.remove("--stale") != null) return verifyStale(init, args, project, out);
    if (args.remove("--now") == null) {
        const options = try comparisonOptions(project.arena, args);
        const id = try project.resolve(try args.one());
        return showEvidence(init, project, try project.read(id), options, out);
    }
    const revision = try args.once("--revision");
    const capture = try captureNow(init, args, project);
    const id = try project.resolve(try args.one());
    try out.saved(try project.update(refs.registry, id, revision, &.{
        .{ .field = .{ .key = "VERIFIED", .value = capture.date.? } },
        .{ .new_section = capture.conditions.? },
    }));
}

const Field = union(enum) {
    tag,
    file,
    link: Record.Relation,

    fn key(field: Field) Str {
        return switch (field) {
            .tag => "TAGS",
            .file => "FILES",
            .link => |relation| @tagName(relation),
        };
    }

    fn resolve(field: Field, refs: *Registry.References, value: Str) !Str {
        return switch (field) {
            .tag => checkedItem(value),
            .file => recordPath(refs.local.arena, try checkedItem(value)),
            .link => |relation| if (relation == .SOURCE) refs.resolveTarget(value) else refs.local.resolve(value),
        };
    }
};

const fields = blk: {
    const Option = struct { Str, Field };
    var items: []const Option = &.{ .{ "--tag", .tag }, .{ "--file", .file } };
    for (std.enums.values(Record.Relation)) |relation| {
        if (relation == .ORIGIN) continue;
        items = items ++ [_]Option{.{ "--" ++ relation.name(.option), .{ .link = relation } }};
    }
    break :blk items;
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
    .{ "subject", "SUBJECT" }, .{ "value", "VALUE" },   .{ "command", "COMMAND" },
    .{ "when", "WHEN" },       .{ "metric", "METRIC" },
};

fn attributeValue(text: Str) !Str {
    if (mem.find(u8, text, "<!--") != null or mem.findScalar(u8, text, 0) != null) return error.InvalidInput;
    return text;
}

fn createEntry(init: std.process.Init, args: *Args, project: Project, out: Output, destination: enum { record, inbox, send }) !void {
    const arena = project.arena;
    const queued = destination != .record;
    const check = destination != .send and args.remove("--check") != null;
    var files: std.ArrayList(Str) = .empty;
    const measurement = args.flagIndex("--metric") != null or args.flagIndex("--command") != null;
    const default_kind: Record.Kind = if (measurement) .observation else if (args.topic == .suggestion) .work else .finding;
    const kind = if (args.topic == .add) .work else try args.recordType() orelse default_kind;
    if (args.topic == .remember and kind == .work) return invalid("Use 'lorebin add TITLE' to open work.", .{});
    const input = try Input.withEditor(args);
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
        for (fields) |option| {
            const flag, const field = option;
            if (field == .link and queued and field.link == .SOURCE) continue;
            if (field == .link and field.link == .@"DEPENDS-ON" and kind != .work) continue;
            var first = true;
            while (try args.option(flag)) |value| {
                if (first) try properties.writer.print("- {s}: ", .{field.key()}) else try properties.writer.writeAll(", ");
                var resolved = try field.resolve(&refs, value);
                if (field == .file) {
                    resolved = verification_history.relativePath(resolved) orelse return error.InvalidInput;
                    if (check) try files.append(arena, resolved);
                }
                try properties.writer.writeAll(resolved);
                first = false;
            }
            if (!first) try properties.writer.writeByte('\n');
        }
    }

    inline for (attributes) |attribute| {
        const name, const key = attribute;
        while (try args.option("--" ++ name)) |value| {
            try properties.writer.print("- " ++ key ++ ": {s}\n", .{try attributeValue(value)});
        }
    }
    if (!queued) if (try args.option("--origin")) |value| {
        const origin = if (Project.qualified(value) != null) value else try refs.resolveTarget(value);
        try properties.writer.print("- ORIGIN: {s}\n", .{origin});
    };
    const capture: verification_history.Capture = if (queued) .{} else try captureVerification(init, args, project);
    if (capture.date) |date| try properties.writer.print("- VERIFIED: {s}\n", .{date});
    const scope = try args.once("--scope");
    const recheck = try args.once("--recheck");
    const rationale = if (kind == .decision) try args.once("--rationale") else null;
    const support = if (kind == .finding) try args.once("--evidence") else null;
    const next = if (kind == .work) try args.once("--next") else null;
    const source_ref = if (queued) try args.once("--source") else null;
    const resubmit = queued and args.remove("--resubmit") != null;
    const target = if (destination == .send) blk: {
        if (args.values.items.len != 2 or source_ref == null or input == null) return invalid("Use 'suggestion send PROJECT TITLE' with one --source and a message.", .{});
        if (args.flag_end != 0) args.flag_end -= 1;
        const name = try singleLine(args.values.orderedRemove(0));
        if (!Project.isProjectRef(name)) return error.InvalidInput;
        break :blk name;
    } else null;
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
        .{ "Recheck when", recheck },
        .{ "Next step", next },
    }) |entry| {
        const value = entry[1] orelse continue;
        const draft = try Record.parse(arena, "", text, "");
        text = try draft.edited(arena, .{ .new_section = .{ .section = entry[0], .text = value } });
        body = mem.trim(u8, text[header.len..], "\r\n");
    }
    if (capture.conditions) |conditions| {
        const draft = try Record.parse(arena, "", text, "");
        text = try draft.edited(arena, .{ .new_section = conditions });
    }
    if (!queued) return out.saved(try project.publish(refs.registry, null, text));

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
    if (result.state.status != .pending) {
        var list = out.list();
        return list.suggestionDetails(project, result, try result.asRecord(project), .full);
    }
    return out.printId(result.id);
}

fn runSuggestions(init: std.process.Init, args: *Args, project: Project, out: Output, cmd: help.SuggestionAction) !void {
    const here = project.id orelse return error.LegacyProject;
    switch (cmd) {
        .new => return createEntry(init, args, project, out, .inbox),
        .send => return createEntry(init, args, project, out, .send),
        .list => return runList(init, args, project, out),
        .edit => {
            var edits: std.ArrayList(Record.Edit) = .empty;
            try labelEdits(project.arena, args, &edits);
            if (edits.items.len == 0) return error.InvalidInput;
            const ref = try args.one();
            const r = try Registry.open(init, project, true);
            defer r.close();
            const result = try Suggestion.edit(r, project, ref, edits.items);
            return if (out.json) out.result(result.view(here)) else out.printId(result.id);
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
                .state = Record.State{ .suggested = item.state },
                .box = item.state.boxFor(here),
                .sender = item.state.sender,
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
            const result = try Suggestion.respond(r, project, ref, event, .{
                .section = section,
                .reviewer = reviewer,
                .text = body,
            });
            return if (out.json) out.result(result.view(here)) else out.printId(result.id);
        },
        .accept, .dismiss, .withdraw => {},
    }
    const expected = if (cmd == .accept) try args.recordType() else null;
    const into = if (cmd == .accept) try args.option("--into") else null;
    const preview_only = into != null and args.remove("--preview") != null;
    const revision = if (into != null and !preview_only) try args.option("--revision") orelse return error.InvalidInput else null;
    const reason = if (cmd == .dismiss or cmd == .withdraw) try args.option("--message") else null;
    const ref = try args.one();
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
        try out.term.writer.writeAll("\nProposed addition to ");
        try terminal.line(out.term, .bold, "{s}", .{record.summary.path});
        return out.term.writer.writeAll(preview.text);
    }
    const box: Suggestion.Box = if (cmd == .withdraw) .outbox else .inbox;
    const id = if (Project.isSuggestionId(ref)) ref else (try Suggestion.get(r, here, box, ref)).id;
    const target: ?Suggestion.Target = if (into) |name| .{ .id = try project.resolve(name), .revision = revision.? } else null;
    const result = if (cmd == .accept)
        try Suggestion.accept(r, project, id, .{ .expected = expected, .into = target })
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
    const report = try @import("remove.zig").run(refs.local, ref, item.record, revision, dry_run);
    if (out.json) {
        try out.result(report);
    } else if (report.blocked()) {
        diagnostic(.red, "Cannot remove {s}. Resolve the following references or attachments first.", .{report.id});
        for (report.references) |hit| diagnostic(.yellow, "{s}:{d}", .{ hit.path, hit.line });
        for (report.attachments) |name| diagnostic(.yellow, "Attachment: {s}", .{name});
    } else if (dry_run) {
        var list = out.list();
        try list.item(report.id, "would remove", .yellow, report.title);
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

fn addVerification(arena: mem.Allocator, edits: *std.ArrayList(Record.Edit), capture: verification_history.Capture) !void {
    if (capture.date) |date| try edits.append(arena, .{ .field = .{ .key = "VERIFIED", .value = date } });
    if (capture.conditions) |conditions| try edits.append(arena, .{ .new_section = conditions });
}

fn runDone(init: std.process.Init, args: *Args, refs: *Registry.References, out: Output) !void {
    const project = refs.local;
    const arena = project.arena;
    const revision = try args.once("--revision");
    const input = try Input.withEditor(args);
    const capture = try captureVerification(init, args, project);
    const id = try project.resolve(try args.one());
    const record = try project.read(id);
    if (revision) |expected| if (!mem.eql(u8, expected, record.summary.revision)) return error.StaleRevision;
    if (record.content != .work) return invalid("Only work can be completed.", .{});
    if (record.content.work.closed) return invalid("Work {s} is already closed.", .{id});

    var edits: std.ArrayList(Record.Edit) = .empty;
    for (record.sections) |section| {
        if (std.ascii.eqlIgnoreCase(section.baseHeading(), "Next step"))
            try edits.append(arena, .{ .replace = .{ .section = section.heading, .text = null } });
    }
    if (input) |body| try edits.append(arena, .{ .append = .{ .section = "Resolution", .text = try body.read(init, project) } });
    try addVerification(arena, &edits, capture);
    try edits.append(arena, .{ .field = .{ .key = "STATUS", .value = "CLOSED" } });
    try out.saved(try project.update(refs.registry, id, record.summary.revision, edits.items));
}

fn runEdit(init: std.process.Init, args: *Args, refs: *Registry.References, out: Output) !void {
    const p = refs.local;
    const arena = p.arena;
    const revision = try args.option("--revision");
    var edits: std.ArrayList(Record.Edit) = .empty;
    if (try args.option("--title")) |title| try edits.append(arena, .{ .title = title });
    try labelEdits(arena, args, &edits);
    if (args.flagIndex("--status") != null) return invalid("Use 'done ID' to close work or 'edit ID --reopen' to reopen it.", .{});
    if (args.remove("--reopen") != null) try edits.append(arena, .{ .field = .{ .key = "STATUS", .value = "OPEN" } });
    const capture = try captureVerification(init, args, p);
    inline for (fields) |option| {
        const flag, const field = option;
        if (field == .tag) continue;
        const name = comptime if (field == .link) field.link.name(.edit) else flag[2..];
        inline for (.{ .add, .remove }) |action| {
            while (try args.option("--" ++ @tagName(action) ++ "-" ++ name)) |v| {
                const value = if (action == .remove and (Project.isId(v) or Project.qualified(v) != null)) v else try field.resolve(refs, v);
                try edits.append(arena, .{ .field = .{ .key = field.key(), .value = value, .action = action } });
            }
        }
    }
    inline for (attributes) |attribute| {
        const name, const key = attribute;
        const multiple = comptime mem.eql(u8, key, "WHEN") or mem.eql(u8, key, "METRIC");
        while (try args.option("--" ++ name)) |value| {
            try edits.append(arena, .{ .field = .{ .key = key, .value = try attributeValue(value) } });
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
    try addVerification(arena, &edits, capture);
    if (edits.items.len == 0) {
        const record = try p.read(id);
        if (revision) |expected| if (!mem.eql(u8, expected, record.summary.revision)) return error.StaleRevision;
        const text = try openEditor(init, p, record.text);
        return out.saved(try p.update(refs.registry, id, record.summary.revision, &.{.{ .rewrite = text }}));
    }
    try out.saved(try p.update(refs.registry, id, revision, edits.items));
}

fn runList(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    const arena = project.arena;
    const resuming = args.topic == .@"resume";
    const inbox = args.topic == .list and args.remove("--inbox") != null;
    const outbox = args.topic == .list and args.remove("--outbox") != null;
    if (inbox and outbox) return invalid("Choose either --inbox or --outbox.", .{});
    const box: ?Suggestion.Box = if (inbox) .inbox else if (outbox) .outbox else null;
    const suggestions = box != null or args.topic == .suggestion;
    const kind = if (resuming) Record.Kind.work else try args.recordType();
    const all = args.remove("--all") != null;
    const reverse = args.remove("--reverse") != null;
    const tag = try args.option("--tag");
    const path = if (try args.option("--file")) |v| try recordPath(arena, v) else null;
    const limit = try args.limit();
    const status = if (suggestions) try args.once("--status") else try args.statusFilter(kind);
    if (all and status != null) return invalid("Choose either --all or --status.", .{});
    var list = out.list();
    if (suggestions) {
        try args.done();
        const here = project.id orelse return error.LegacyProject;
        const filter: Suggestion.ListFilter = .{
            .box = box,
            .kind = kind,
            .all = all,
            .status = if (status) |v| std.meta.stringToEnum(Suggestion.Status, v) orelse return invalid("Use pending, accepting, accepted, dismissed or withdrawn for suggestion status.", .{}) else null,
        };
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
            if (item.type == .decision or !item.state.isLocal() or item.slug != null or item.reason != null or item.state.record_id != null or item.request != null) list.spaced = true;
            try filtered.append(arena, item.view(here));
            if (limit == filtered.items.len) break;
        }
        if (out.json) return out.result(filtered.items);
        if (out.tty and filtered.items.len > 0) {
            list.abbreviate(project, r, filtered.items);
            list.fitColumns(filtered.items);
        }
        for (filtered.items) |entry| {
            const item = entry.item;
            if (item.type == .decision) {
                try list.suggestionDetails(project, item.*, try item.asRecord(project), .brief);
            } else try list.suggestion(item.*, entry.box, .brief);
        }
        return;
    }
    const ready = args.remove("--ready") != null;
    const updated = args.remove("--updated") != null;
    try args.done();
    if (ready and kind != null and kind != .work) return invalid("Use --ready only with work.", .{});
    if (ready and (all or status != null)) return invalid("Use --ready without --all or --status.", .{});
    const selected: ?Record.Kind = if (ready or status != null) .work else kind;
    const overview = out.tty and !all and !ready and kind == null and status == null and tag == null and path == null;
    var counts: Record.Counts = undefined;
    const records = try index.list(project, .{
        .kind = selected,
        .work_status = if (all) null else status orelse "OPEN",
        .current_only = !all and (selected != .work or overview),
        .counts = if (overview) &counts else null,
        .ready = ready,
        .descending = !reverse,
        .sort_by = if (updated or resuming) .updated else .created,
        .tag = tag,
        .file = path,
        .limit = limit,
    });
    if (out.json) return out.result(records);
    if (resuming and records.len == 0) return out.term.writer.writeAll("No unfinished work in this checkout.\n");
    const registry = if (out.tty and (records.len > 0 or overview)) Registry.openLocal(init, project) else null;
    defer if (registry) |r| r.close();
    if (out.tty and records.len > 0) {
        list.abbreviate(project, registry, records);
        list.fitColumns(records);
    }
    for (records) |item| {
        try list.record(item);
        if (updated) try list.field(if (mem.eql(u8, item.created, item.updated)) "Created" else "Updated", item.updated);
    }
    if (overview) {
        const boxes = if (registry) |r| Suggestion.counts(r, project.id.?) catch null else null;
        try list.overview(counts, boxes);
    }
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
    @"resume",
    brief,
    full,
    similar: struct { selection: Registry.Selection, limit: ?usize },
};

fn runShow(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const mode = try args.showView();
    if (args.flagIndex("--stale") != null or args.flagIndex("--since") != null or args.flagIndex("--limit") != null)
        return invalid("Use 'verify --stale' to list records with changed conditions.", .{});
    if (args.flagIndex("--tool") != null or args.flagIndex("--dependency") != null)
        return invalid("Use 'verify ID' or 'verify --stale' to compare versions.", .{});
    const view: ItemView = if (mode) |selected| switch (selected) {
        .brief => .brief,
        .full => .full,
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
        if (view != .summary) return error.InvalidInput;
        return out.projectInfo(project, registry);
    }
    var target_item = item_here orelse try resolveItem(project, registry, reference);
    var record = if (target_item == .record) try project.read(target_item.record) else try target_item.suggestion.asRecord(project);
    if (view == .@"resume" and !record.workHasStatus("OPEN")) return invalid("Resume open work. Use 'lorebin show ID' to read other records.", .{});
    if (view != .similar and record.summary.state == .suggested) {
        const item = &target_item.suggestion;
        const here = project.id.?;
        if (view == .brief) record.content = record.content.preview(480);
        if (view == .full) try item.loadEvidence(registry.?, here) else item.body = null;
        if (out.json) {
            var result = item.view(here);
            result.record = &record;
            return out.result(result);
        }
        var list = out.list();
        if (view == .full) list.term.mode = .no_color;
        return list.suggestionDetails(project, item.*, record, if (view == .full) .full else if (view == .brief) .brief else .summary);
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
    const replacements: ?[]const Str = if (record.summary.type == .work) null else blk: {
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
                .subject = record.subject,
                .conditions = record.conditions,
                .content = record.content,
                .links = record.links,
                .text = record.text,
                .superseded_by = replacements,
                .checks = try verification_history.checks(arena, record),
            });
        }
        for (replacements orelse &.{}) |id| diagnostic(.yellow, "Superseded by {s}.", .{id});
        if (record.summary.conflicts_with) |id| diagnostic(.yellow, "Conflicts with {s}. Run 'lorebin doctor'.", .{id});
        return out.term.writer.print("{s}  revision {s}\n{s}", .{ record.summary.id, record.summary.revision, record.text });
    }
    if (view == .brief and record.content == .decision) record.content = record.content.preview(480);
    var list = out.list();
    if (!out.json) {
        try list.details(arena, record.summary, record);
        try list.replacements(replacements orelse &.{});
        if (view != .brief and record.files.len != 0) try list.field("Files", try mem.join(arena, ", ", record.files));
        if (view == .summary) {
            try list.field("Created", record.summary.created);
            if (!mem.eql(u8, record.summary.created, record.summary.updated)) try list.field("Updated", record.summary.updated);
            if (record.tags.len != 0) try list.field("Tags", try mem.join(arena, ", ", record.tags));
            try list.links(record.links);
        }
    }
    if (record.summary.type != .work) {
        var summary: Str = "";
        for (record.sections) |section| {
            if (try verification_history.Check.fromSection(arena, section) != null) continue;
            const heading = section.baseHeading();
            if (record.content == .decision and (std.ascii.eqlIgnoreCase(heading, "Recheck when") or std.ascii.eqlIgnoreCase(heading, "Rationale"))) continue;
            var paragraphs = section.paragraphs();
            const text = paragraphs.next() orelse continue;
            if (summary.len == 0) summary = text;
            if (std.ascii.eqlIgnoreCase(heading, "Decision") or std.ascii.eqlIgnoreCase(heading, "Findings")) summary = text;
        }
        if (view == .brief) {
            summary = try excerpt(arena, summary, 480, .start);
            if (out.json and record.content == .decision) return out.result(.{ .record = briefRecord(record.summary), .subject = record.subject, .conditions = record.conditions, .content = record.content, .summary = summary, .superseded_by = replacements });
            if (out.json) return out.result(.{ .record = briefRecord(record.summary), .summary = summary, .superseded_by = replacements });
        }
        if (out.json) return out.result(.{ .record = record.summary, .subject = record.subject, .conditions = record.conditions, .content = record.content, .summary = summary, .tags = record.tags, .files = record.files, .links = record.links, .superseded_by = replacements });
        if (summary.len != 0) try list.field("Summary", summary);
        return;
    }
    var unresolved: std.ArrayList(Str) = .empty;
    for (record.links) |link| {
        if (link.kind != .@"DEPENDS-ON") continue;
        if (project.read(link.target)) |dependency| {
            if (dependency.workHasStatus("CLOSED")) continue;
        } else |err| switch (err) {
            error.FileNotFound, error.NotDir, error.SymLinkLoop, error.IsDir, error.MissingRecord => {},
            else => return err,
        }
        for (unresolved.items) |seen| {
            if (mem.eql(u8, seen, link.target)) break;
        } else try unresolved.append(arena, link.target);
    }
    const changed = try changedInputs(project, record, init.environ_map);
    try printWorkSummary(arena, record, unresolved.items, changed, view, out, list);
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
    const out = try Output.init(io, init.environ_map, writer, json);
    const root = try args.once("--root");
    if (json) _ = args.remove("--json");
    const help_flag = args.remove("--help") != null;
    if (help_flag and args.values.items.len == 1 and args.flagIndex("--all") != null) return out.helpPage(help.all);
    const cmd = try args.command(Command) orelse return out.helpPage(help.overview);
    args.topic = cmd;
    if (help_flag or cmd == .help) {
        if (cmd == .help and args.remove("--all") != null) {
            try args.done();
            return out.helpPage(help.all);
        }
        const topic = if (help_flag) cmd else try args.command(Command) orelse return out.helpPage(help.overview);
        args.topic = topic;
        if (topic == .search and args.remove("--similar") != null) {
            if (!help_flag) try args.done();
            return out.helpPage(help.similar.full);
        }
        if (topic == .verify and args.remove("--stale") != null) {
            if (!help_flag) try args.done();
            return out.helpPage(help.stale.full);
        }
        if (topic == .skill) return runSkill(init, args, root, out, true);
        if (topic == .show) {
            const view = try args.showView();
            if (!help_flag) try args.done();
            return out.helpPage(if (view) |mode| mode.help().full else help.command(.show).full);
        }
        if (topic == .suggestion and args.values.items.len > 0) {
            const action = (try args.command(help.SuggestionAction)).?;
            args.action = action;
            if (!help_flag) try args.done();
            return out.helpPage(help.suggestionAction(action).full);
        }
        if (topic == .project and args.values.items.len > 0) {
            const action = (try args.command(help.ProjectAction)).?;
            if (!help_flag) try args.done();
            return out.helpPage(help.projectAction(action).full);
        }
        if (!help_flag) try args.done();
        return out.helpPage(help.command(topic).full);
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
    if (cmd == .show) return runShow(init, args, root, out);
    if (cmd == .@"resume" and args.values.items.len != 0) return runItem(init, root, out, try args.one(), .@"resume");
    if (cmd == .suggestion) {
        args.action = try args.command(help.SuggestionAction) orelse return out.helpPage(help.command(.suggestion).full);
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
        .resolve, .explain => return runGraph(init, args, project, out),
        .recall => return runRecall(init, args, project, out),
        .review => return runReview(init, args, project, out),
        .remember, .add => return createEntry(init, args, project, out, if (args.remove("--suggest") != null) .inbox else .record),
        .@"resume", .list => return runList(init, args, project, out),
        .suggestion => return runSuggestions(init, args, project, out, args.action.?),
        else => {},
    }
    var refs: Registry.References = .{ .init = init, .local = project, .registry = Registry.openLocal(init, project) };
    defer if (refs.registry) |r| r.close();
    switch (cmd) {
        .help, .version, .@"--version", .skill, .project, .search, .query, .resolve, .explain, .list, .show, .suggestion, .remember, .add, .recall, .review, .@"resume" => unreachable,
        .init => {
            if (out.json) return out.result(.{ .path = ".lorebin/records" });
            try writer.writeAll("Initialized ");
            try terminal.line(out.term, .bold, ".lorebin/records/", .{});
        },
        .edit => return runEdit(init, args, &refs, out),
        .done => return runDone(init, args, &refs, out),
        .verify => return runVerify(init, args, &refs, out),
        .remove => return runRemove(args, &refs, out),
        .sync => {
            const counts = try sync.refresh(project, args.values.items);
            if (out.json) return out.result(counts);
            if (counts.added == 0 and counts.updated == 0 and counts.removed == 0)
                return terminal.line(out.term, .green, "Already up to date.", .{});
            try terminal.line(out.term, .green, "{d} added, {d} updated, {d} removed.", .{ counts.added, counts.updated, counts.removed });
        },
        .ref => {
            const hits = try source.scan(project, .{ .id = try refs.resolveTarget(try args.one()) });
            if (out.json) return out.result(hits);
            for (hits) |hit| {
                if (hit.id) |id| {
                    try terminal.write(out.term, terminal.id_color, id);
                    try writer.writeAll("  ");
                }
                try out.location(try displayPath(arena, hit.path), hit.line, null, hit.text);
            }
        },
        .doctor => {
            try args.done();
            const issues = try Catalog.problems(&refs);
            if (out.json) {
                try out.result(issues);
            } else for (issues) |issue| {
                const reason = if (issue.target) |target| try arena.print("{s} {s}", .{ issue.reason, target }) else issue.reason;
                try out.location(try displayPath(arena, issue.path), issue.line, .red, reason);
            }
            if (issues.len != 0) return error.DoctorProblems;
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

fn printWorkSummary(arena: mem.Allocator, record: Record, unresolved: []const Str, changed: []const verification_history.Change, view: ItemView, out: Output, list: List) !void {
    const brief = view == .brief;
    var preamble = record.sections[0].paragraphs();
    var objective = preamble.next();
    var progress: ?Str = null;
    var verification: ?Str = null;
    var next: ?Str = null;
    var attempts: ?Str = null;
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
        if (text.len != 0 and std.ascii.eqlIgnoreCase(heading, "Attempts")) attempts = text;
    }
    const handoff = view == .@"resume";
    if (handoff and attempts != null and progress != null and mem.eql(u8, attempts.?, progress.?)) progress = null;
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
                .objective = objective orelse record.summary.title,
                .attempts = if (mode == .handoff) attempts else {},
                .progress = progress,
                .verification = verification,
                .verified = record.verified,
                .changed_files = if (mode == .summary) {} else changed,
                .unresolved = unresolved,
                .next_step = next,
            }),
        }
    }
    if (objective) |text| {
        if (!mem.eql(u8, text, record.summary.title)) try list.field("Objective", text);
    }
    if (handoff) {
        if (attempts) |text| try list.field("Attempts", text);
    }
    if (progress) |text| try list.field("Progress", text);
    if (verification) |text| try list.field("Verification", text);
    if (record.verified) |date| try list.field("Verified", date);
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
    }
    if (next) |text| try list.field("Next step", text);
}

test {
    _ = help;
    _ = Output;
    _ = review;
    _ = List;
    _ = Project;
    _ = Registry;
    _ = Record;
    _ = Catalog;
    _ = index;
    _ = retrieval;
    _ = source;
}

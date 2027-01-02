const lorebin = @import("lorebin");
const std = @import("std");
const mem = std.mem;
const Io = std.Io;
const Output = @import("Output.zig");
const diagnostic = Output.diagnostic;
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const Record = lorebin.Record;
const evidence = lorebin.storage.evidence;
const graph = lorebin.search.graph;
const model = Record.model;
const Str = []const u8;

pub const commands = struct {
    pub const Task = enum { list, claim, renew, release, finish, reopen };
    pub const Show = enum { item, history, references, evidence };
    pub const Suggestion = enum { list, history, review, request, reply, accept, dismiss, withdraw, process };
    pub const Draft = enum { list, edit, submit, discard };
    pub const Project = enum { show, init, status, list, join, leave, connections, connect, disconnect, scope, discover, prefer, forget, slug, @"remove-slug", prune, fork };
    pub const Policy = enum { show, set, grant, revoke };

    pub const Command = union(enum) {
        add,
        recall,
        context,
        list: enum { overview, records },
        show: Show,
        tree,
        edit,
        remove,
        resolve,
        timeline,
        task: Task,
        suggestion: Suggestion,
        draft: Draft,
        project: commands.Project,
        policy: Policy,
        serve,
        sync,
        doctor,
        review,
        query,
        skill,
        completion,
        help,
        version,

        pub fn path(cmd: commands.Command) Str {
            return switch (cmd) {
                .task => |action| @tagName(action),
                .suggestion => |action| @tagName(action),
                .version => "--version",
                else => @tagName(cmd),
            };
        }
    };

    pub const public_commands: []const commands.Command = &.{
        .add,
        .edit,
        .remove,
        .{ .list = .overview },
        .{ .show = .item },
        .tree,
        .context,
        .recall,
        .timeline,
        .{ .suggestion = .accept },
        .{ .suggestion = .dismiss },
        .review,
        .doctor,
        .{ .task = .claim },
        .{ .task = .finish },
        .{ .task = .reopen },
        .serve,
        .resolve,
        .{ .project = .show },
        .{ .policy = .show },
        .sync,
        .query,
        .skill,
        .completion,
        .help,
    };

    pub fn parse(name: Str) ?commands.Command {
        const path = if (mem.eql(u8, name, "ls")) "list" else name;
        for (public_commands) |cmd| if (mem.eql(u8, cmd.path(), path)) return cmd;
        return null;
    }

    pub fn choices(comptime E: type, comptime separator: Str) Str {
        return choicesExcept(E, separator, null);
    }

    pub fn choicesExcept(comptime E: type, comptime separator: Str, comptime excluded: ?E) Str {
        comptime var result: Str = "";
        inline for (std.enums.values(E)) |value| {
            if (value != excluded) result = result ++ (if (result.len == 0) "" else separator) ++ @tagName(value);
        }
        return result;
    }

    pub const short_flags = [_]struct { Str, Str }{
        .{ "-h", "--help" },
        .{ "-v", "--version" },
        .{ "-a", "--append" },
        .{ "-n", "--limit" },
        .{ "-m", "--message" },
        .{ "-r", "--reverse" },
        .{ "-b", "--brief" },
        .{ "-f", "--file" },
        .{ "-t", "--type" },
    };

    pub fn longFlag(arg: Str) Str {
        for (short_flags) |flag| if (mem.eql(u8, arg, flag[0])) return flag[1];
        return arg;
    }

    pub const Shell = enum { bash, zsh, fish };
    pub const TaskStatus = enum { open, closed };

    pub const creation_links = [_]Record.LinkField{
        .SOURCE, .@"BASED-ON", .@"DERIVED-FROM", .EXTENDS, .REQUIRES,
    };
};

pub const Command = commands.Command;
pub const SearchView = enum { normal, brief, titles, full };
pub const ShowView = enum {
    brief,
    full,

    pub fn usage(view: ShowView) Str {
        return switch (view) {
            inline else => |v| "show ID --" ++ @tagName(v),
        };
    }
};

pub const checkout = struct {
    pub fn open(init: std.process.Init, root: ?Str, create: bool) !Project {
        return Project.openWith(init.arena.allocator(), init.io, root, create, lorebin.http.access(init.environ_map));
    }

    pub fn openUnchecked(init: std.process.Init, root: ?Str, create: bool) !Project {
        var project = try Project.openUnchecked(init.arena.allocator(), init.io, root, create);
        project.access = lorebin.http.access(init.environ_map);
        return project;
    }

    pub fn select(here: ?Project, db: ?Registry, name: ?Str) !struct { Project, bool } {
        const key = name orelse return .{ here orelse return error.NoProject, true };
        const id = if (Project.isProjectId(key)) key else try db.?.projectId(key);
        if (here) |p| if (eq(p.id, id)) return .{ p, true };
        return .{ try db.?.resolve(id), false };
    }

    pub fn registry(init: std.process.Init, project: ?Project, writable: bool) !Registry {
        return Registry.open(init, project, writable, lorebin.http.access(init.environ_map));
    }
};

pub const access = struct {
    const Map = std.process.Environ.Map;

    pub const Write = enum {
        add,
        @"add.claim",
        @"add.draft",
        @"add.inbox",
        @"add.submit",
        @"add.to",
        edit,
        @"edit.draft",
        remove,
        @"remove.draft",
        claim,
        @"claim.renew",
        @"claim.release",
        finish,
        reopen,
        accept,
        @"accept.automatic",
        dismiss,
        @"dismiss.withdraw",
        review,
        @"review.request",
        @"review.reply",
        @"timeline.plan",
        @"timeline.start",
        @"timeline.complete",
        @"timeline.cancel",
        @"timeline.assess",
        @"timeline.hold",
        @"timeline.release",
        @"timeline.withdraw",
        @"timeline.verify",
        @"project.init",
        @"project.join",
        @"project.leave",
        @"project.connect",
        @"project.disconnect",
        @"project.scope",
        @"project.discover",
        @"project.prefer",
        @"project.forget",
        @"project.slug",
        @"project.remove-slug",
        @"project.prune",
        @"project.fork",
        @"policy.set",
        @"policy.grant",
        @"policy.revoke",
        @"skill.setup",
        @"skill.remove",
        serve,
        sync,
        @"sync.upgrade",

        pub fn revision(op: Write) bool {
            if (mem.startsWith(u8, @tagName(op), "timeline.")) return true;
            return switch (op) {
                .edit, .@"edit.draft", .remove, .reopen, .finish => true,
                else => false,
            };
        }

        pub fn preparesCommand(op: Write) bool {
            return switch (op) {
                .add, .@"add.claim", .edit, .remove, .finish => true,
                else => false,
            };
        }

        pub fn retryable(op: Write) bool {
            return op.requestId() or op.preparesCommand();
        }

        pub fn requestId(op: Write) bool {
            return switch (op) {
                .claim, .@"claim.renew", .@"claim.release", .@"add.claim", .finish, .reopen => true,
                else => false,
            };
        }
    };

    pub fn modes(arena: mem.Allocator, command: Str) ![]const Write {
        var names: std.ArrayList(Write) = .empty;
        for (std.enums.values(Write)) |op| {
            if (mem.eql(u8, mem.sliceTo(@tagName(op), '.'), command)) try names.append(arena, op);
        }
        return names.items;
    }

    pub fn authorize(env: *const Map, op: Write) !void {
        if (Project.readOnlyEnv(env)) return error.ReadOnly;
        const list = env.get("LOREBIN_ALLOW_WRITES") orelse return;
        var it = mem.splitScalar(u8, list, ',');
        while (it.next()) |item| if (mem.eql(u8, mem.trim(u8, item, " \t"), @tagName(op))) return;
        return error.UnauthorizedOperation;
    }

    fn operation(args: Args) ?Write {
        const dry = args.flagIndex("--dry-run") != null;
        return switch (args.topic) {
            .version, .help, .review, .completion, .recall, .context, .list, .show, .tree, .resolve, .doctor, .query => null,
            .skill => if (dry) null else if (args.flagIndex("--setup") != null) .@"skill.setup" else if (args.flagIndex("--remove") != null) .@"skill.remove" else null,
            .add => if (args.flagIndex("--to") != null) .@"add.to" else if (args.flagIndex("--inbox") != null) .@"add.inbox" else if (args.implicit_draft or args.flagIndex("--draft") != null) .@"add.draft" else if (args.flagIndex("--claim") != null) .@"add.claim" else .add,
            .edit => if (args.implicit_draft or args.flagIndex("--draft") != null) .@"edit.draft" else if (dry) null else .edit,
            .remove => if (dry) null else .remove,
            .project => |op| switch (op) {
                .show, .status, .list, .connections => null,
                .prune => if (dry) null else .@"project.prune",
                .scope => if (args.values.items.len == 0) null else .@"project.scope",
                inline else => |v| @field(Write, "project." ++ @tagName(v)),
            },
            .task => |op| switch (op) {
                .list => null,
                .renew => .@"claim.renew",
                .release => .@"claim.release",
                inline else => |v| @field(Write, @tagName(v)),
            },
            .suggestion => |op| switch (op) {
                .list, .history => null,
                .accept => if (args.flagIndex("--into") != null and args.flagIndex("--preview") != null) null else .accept,
                .process => if (dry) null else .@"accept.automatic",
                .request => .@"review.request",
                .reply => .@"review.reply",
                .withdraw => .@"dismiss.withdraw",
                inline else => |v| @field(Write, @tagName(v)),
            },
            .draft => |op| switch (op) {
                .list => null,
                .edit => unreachable,
                .submit => .@"add.submit",
                .discard => .@"remove.draft",
            },
            .policy => |op| switch (op) {
                .show => null,
                inline else => |v| @field(Write, "policy." ++ @tagName(v)),
            },
            .timeline => blk: {
                if (args.flagIndex("--verify") != null) break :blk .@"timeline.verify";
                inline for (std.enums.values(@FieldType(Record.Timeline.Change, "operation"))) |op| {
                    if (args.flagIndex("--" ++ @tagName(op)) != null) break :blk @field(Write, "timeline." ++ @tagName(op));
                }
                break :blk null;
            },
            .sync => if (args.flagIndex("--upgrade") == null) .sync else if (dry) null else .@"sync.upgrade",
            .serve => .serve,
        };
    }

    pub fn check(env: *Map, args: Args) !?Write {
        const restricted = env.get("LOREBIN_ALLOW_WRITES") != null;
        const name = operation(args) orelse {
            if (restricted) try env.put("LOREBIN_OBSERVE", "1");
            return null;
        };
        try authorize(env, name);
        if (!restricted) return name;
        if (name.requestId() and (args.key == null or args.key.?.len == 0)) return error.RequestIdRequired;
        if (name.revision() and args.flagIndex("--revision") == null) return error.RevisionRequired;
        return name;
    }

    pub fn actions(init: std.process.Init, original: lorebin.Eligibility.Actions) !lorebin.Eligibility.Actions {
        const env = init.environ_map;
        if (!Project.readOnlyEnv(env) and env.get("LOREBIN_ALLOW_WRITES") == null) return original;
        var result: lorebin.Eligibility.Actions = .{ .blocked_actions = original.blocked_actions };
        for (original.available_actions) |action| {
            const op: Write = switch (action) {
                .add => .@"add.claim",
                .renew => .@"claim.renew",
                .release => .@"claim.release",
                .request_changes => .@"review.request",
                inline else => |v| @field(Write, @tagName(v)),
            };
            try result.add(init.arena.allocator(), action, if (authorize(env, op)) null else |err| @errorName(err));
        }
        return result;
    }
};

pub fn invalid(comptime fmt: Str, values: anytype) error{UsageError} {
    diagnostic(.red, fmt, values);
    return error.UsageError;
}

pub fn isDraftRef(ref: Str) bool {
    return mem.startsWith(u8, ref, "d-") and (Project.isId(ref[2..]) or Project.isIdPrefix(ref[2..]));
}

pub const Args = struct {
    values: std.ArrayList(Str),
    flag_end: usize,
    implicit_draft: bool = false,
    agent: ?Str = null,
    key: ?Str = null,
    retry: union(enum) { none, receipt, prepared: Str } = .none,
    stdin_body: ?Str = null,
    topic: Command = .help,
    verb: Str = "",

    pub fn identify(args: *Args, init_process: std.process.Init, op: access.Write) !void {
        const key = args.key orelse return;
        if (!op.retryable() or args.flagIndex("--edit") != null) return;
        if (key.len == 0 or key.len > 255) return error.InvalidInput;
        if (!op.preparesCommand()) {
            args.retry = .receipt;
            return;
        }
        const arena = init_process.arena.allocator();
        if (args.flagIndex("--stdin") != null) args.stdin_body = try readStdin(arena, init_process.io);
        const payload = try std.json.Stringify.valueAlloc(arena, .{ args.topic.path(), args.values.items, args.flag_end, args.stdin_body }, .{});
        args.retry = .{ .prepared = try Record.revision(arena, payload) };
    }

    pub fn init(arena: mem.Allocator, argv: []const [:0]const u8) !Args {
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

    pub fn take(args: *Args) Str {
        if (args.flag_end > 0) args.flag_end -= 1;
        return args.values.orderedRemove(0);
    }

    pub fn flagIndex(args: Args, name: Str) ?usize {
        for (args.values.items[0..args.flag_end], 0..) |arg, i| {
            if (mem.eql(u8, arg, name)) return i;
        }
        return null;
    }

    pub fn remove(args: *Args, name: Str) ?usize {
        const i = args.flagIndex(name) orelse return null;
        _ = args.values.orderedRemove(i);
        args.flag_end -= 1;
        return i;
    }

    pub fn optionValue(args: *Args, name: Str) !?Str {
        const i = args.remove(name) orelse return null;
        if (i >= args.flag_end or mem.startsWith(u8, args.values.items[i], "--")) {
            return invalid("Expected a value after {s}.", .{name});
        }
        args.flag_end -= 1;
        return args.values.orderedRemove(i);
    }

    pub fn option(args: *Args, name: Str) !?Str {
        const v = try args.optionValue(name) orelse return null;
        return try singleLine(v);
    }

    pub fn once(args: *Args, name: Str) !?Str {
        const value = try args.option(name) orelse return null;
        if (args.flagIndex(name) != null) return invalid("Supply {s} only once.", .{name});
        return value;
    }

    pub fn count(args: *Args, name: Str, minimum: usize) !?usize {
        const value = try args.once(name) orelse return null;
        const n = std.fmt.parseUnsigned(usize, value, 10) catch return invalid("Use an integer of at least {d} for {s}.", .{ minimum, name });
        if (n < minimum or n > std.math.maxInt(i64)) return invalid("Use an integer from {d} to {d} for {s}.", .{ minimum, std.math.maxInt(i64), name });
        return n;
    }

    pub fn limit(args: *Args) !?usize {
        return args.count("--limit", 1);
    }

    pub fn listLimit(args: *Args, out: Output, unlimited: bool) !?usize {
        if (try args.limit()) |n| return n;
        return if (unlimited or out.json or out.quiet) null else 15;
    }

    pub fn showView(args: *Args) !?ShowView {
        var view: ?ShowView = null;
        inline for (std.enums.values(ShowView)) |mode| {
            const flag = "--" ++ @tagName(mode);
            if (args.remove(flag) != null) {
                if (view != null or args.flagIndex(flag) != null) return invalid("Choose one view for 'show'.", .{});
                view = mode;
            }
        }
        return view;
    }

    pub fn statusFilter(args: *Args, kind: ?Record.Kind) !?Str {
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

    pub fn recordType(args: *Args) !?Record.Kind {
        const name = try args.once("--type") orelse return null;
        return std.meta.stringToEnum(Record.Kind, name) orelse {
            return invalid("Unknown memory type '{s}'. Run 'lorebin {s} --help' to see allowed types.", .{ name, args.verb });
        };
    }

    pub fn hasValue(args: Args, flag: Str, value: Str) bool {
        const i = args.flagIndex(flag) orelse return false;
        return i + 1 < args.flag_end and eq(args.values.items[i + 1], value);
    }

    pub fn draftRef(args: Args, optional: ?Str) ?Str {
        var found: ?Str = null;
        for (args.values.items, 0..) |arg, i| {
            if (i >= args.flag_end) return null;
            if (optional) |flag| if (eq(arg, flag)) continue;
            if (found != null) return null;
            found = arg;
        }
        const ref = found orelse return null;
        return if (isDraftRef(ref)) ref else null;
    }

    pub fn listCommand(args: *Args) Command {
        if (args.remove("--drafts") != null) return .{ .draft = .list };
        if (args.flagIndex("--inbox") != null or args.flagIndex("--outbox") != null) return .{ .suggestion = .list };
        if (args.remove("--records") != null) return .{ .list = .records };
        if (args.flagIndex("--status") != null) return .{ .suggestion = .list };
        if (args.flagIndex("--ready") != null or args.flagIndex("--mine") != null or args.flagIndex("--blocked") != null or
            (args.flagIndex("--needs-me") == null and args.hasValue("--type", "task"))) return .{ .task = .list };
        return .{ .list = .overview };
    }

    pub fn action(args: *Args, comptime T: type, comptime fallback: ?T) !T {
        var selected: ?T = null;
        inline for (std.enums.values(T)) |item| {
            if (comptime fallback == null or item != fallback.?) {
                const flag = "--" ++ @tagName(item);
                if (args.remove(flag) != null) {
                    if (selected != null or args.flagIndex(flag) != null) {
                        if (T == SearchView) return invalid("Choose one of --brief, --titles or --full.", .{});
                        return invalid("Choose one action for '{s}'.", .{args.verb});
                    }
                    selected = item;
                }
            }
        }
        return selected orelse fallback orelse return error.InvalidInput;
    }

    pub fn selection(args: *Args, arena: mem.Allocator) !Registry.Selection {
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

    pub fn raw(args: Args) !Str {
        if (args.values.items.len != 1 or (args.flag_end > 0 and mem.startsWith(u8, args.values.items[0], "-")))
            return error.InvalidInput;
        return args.values.items[0];
    }

    pub fn one(args: Args) !Str {
        return singleLine(try args.raw());
    }

    pub fn done(args: Args) !void {
        if (args.values.items.len != 0) return error.InvalidInput;
    }
};

pub fn readStdin(arena: mem.Allocator, io: Io) !Str {
    var reader = Io.File.stdin().readerStreaming(io, &.{});
    return reader.interface.allocRemaining(arena, .unlimited);
}

pub fn recordPath(arena: mem.Allocator, path: Str) !Str {
    if (Io.Dir.path.sep == '/') return path;
    return mem.replaceOwned(u8, arena, path, Io.Dir.path.sep_str, "/");
}

pub fn singleLine(s: Str) !Str {
    const trimmed = mem.trim(u8, s, " \t");
    if (trimmed.len == 0 or mem.findAny(u8, s, "\r\n") != null) return error.InvalidInput;
    return trimmed;
}

pub fn parseLinkField(name: Str) !Record.LinkField {
    return Record.LinkField.parseVerb(name) orelse invalid("Unknown link verb '{s}'. Run 'lorebin edit --link --help' to see the verbs.", .{name});
}

pub fn displayPath(arena: mem.Allocator, path: Str) !Str {
    for (path) |byte| if (byte < 32 or byte == 127) return arena.print("\"{f}\"", .{std.zig.fmtString(path)});
    return path;
}

pub fn openCheckout(init: std.process.Init, root: ?Str, allow_missing: bool) !?Project {
    return checkout.open(init, root, false) catch |err|
        if (err == error.NoProject and root == null and allow_missing) null else return err;
}

pub fn eq(a: Str, b: Str) bool {
    return mem.eql(u8, a, b);
}

pub fn currentConditions(args: *Args, arena: mem.Allocator) ![]const model.Condition {
    var conditions: std.ArrayList(model.Condition) = .empty;
    inline for (.{ "context", "tool", "dependency" }, .{ "", "tool.", "dependency." }) |name, prefix| {
        while (try args.option("--" ++ name)) |v| try model.Condition.add(&conditions, arena, try mem.concat(arena, u8, &.{ prefix, v }));
    }
    return conditions.items;
}

const VersionKind = enum { tool, dependency };

pub fn addVersion(arena: mem.Allocator, options: *evidence.Options, kind: VersionKind, pair: Str) !void {
    const name, const value = evidence.version(pair) catch return invalid("Use NAME=VERSION for a {t}.", .{kind});
    const values = if (kind == .tool) &options.tools else &options.dependencies;
    if (try values.fetchPut(arena, name, value) != null) return invalid("Supply only one {t} version for {s}.", .{ kind, name });
}

pub fn comparisonOptions(arena: mem.Allocator, args: *Args) !evidence.Options {
    var options: evidence.Options = .{};
    inline for (std.enums.values(VersionKind)) |kind| {
        while (try args.option("--" ++ @tagName(kind))) |pair| try addVersion(arena, &options, kind, pair);
    }
    return options;
}

pub fn readContext(init: std.process.Init, project: Project, args: *Args) !graph.Context {
    const arena = project.arena;
    const comparison = try comparisonOptions(arena, args);
    var context: std.ArrayList(model.Condition) = .empty;
    while (try args.option("--context")) |value| try model.Condition.add(&context, arena, value);
    return .{ .project = project, .env = init.environ_map, .conditions = context.items, .comparison = comparison };
}

pub fn versionContext(context: graph.Context) !graph.Context {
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

pub const input = struct {
    pub fn openEditor(init: std.process.Init, p: Project, initial: Str) !Str {
        const arena = p.arena;
        const visual = init.environ_map.get("VISUAL") orelse "";
        const command = if (visual.len != 0) visual else init.environ_map.get("EDITOR") orelse return error.NoEditor;
        var parts = try std.process.Args.IteratorGeneral(.{ .single_quotes = true }).init(arena, command);
        defer parts.deinit();
        var argv: std.ArrayList(Str) = .empty;
        while (parts.next()) |arg| try argv.append(arena, arg);
        if (argv.items.len == 0) return error.NoEditor;
        const cache = try p.checkout().directory(true);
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

    pub const Input = union(enum) {
        message: Str,
        stdin,
        editor,

        pub fn withEditor(args: *Args) !?Input {
            return if (args.remove("--edit") != null) .editor else parse(args);
        }

        pub fn parse(args: *Args) !?Input {
            if (args.remove("--stdin") != null) return if (args.stdin_body) |body| .{ .message = try checkedBody(body) } else .stdin;
            const message = try args.optionValue("--message") orelse return null;
            return .{ .message = try checkedBody(message) };
        }

        pub fn read(src: Input, init: std.process.Init, project: Project) !Str {
            return switch (src) {
                .editor => openEditor(init, project, ""),
                .message => |m| m,
                .stdin => checkedBody(try readStdin(project.arena, project.io)),
            };
        }
    };

    pub fn checkedItem(value: Str) !Str {
        if (!Record.validListItem(value)) return error.InvalidInput;
        return value;
    }

    pub fn captureVerification(init: std.process.Init, args: *Args, project: Project) !evidence.Capture {
        const when = try args.option("--verified") orelse return .{};
        if (evidence.validDate(when)) return .{ .date = when };
        if (!eq(when, "now")) return error.InvalidInput;
        return captureNow(init, args, project);
    }

    pub fn captureNow(init: std.process.Init, args: *Args, project: Project) !evidence.Capture {
        var supplied = Io.Writer.Allocating.init(project.arena);
        var inputs: std.ArrayList(Str) = .empty;
        inline for (.{ "tool", "dependency", "input" }) |kind| {
            while (try args.option("--" ++ kind)) |value| {
                var item = value;
                if (comptime eq(kind, "input")) {
                    if (mem.find(u8, value, "<!--") != null) return error.InvalidInput;
                    item = evidence.relativePath(try recordPath(project.arena, value)) orelse return error.InvalidInput;
                    try inputs.append(project.arena, item);
                } else {
                    _ = try evidence.version(value);
                }
                try supplied.writer.print("\n- Supplied " ++ kind ++ ": {s}", .{item});
            }
        }
        return evidence.Capture.now(project, init.environ_map, supplied.written(), inputs.items);
    }

    pub const attributes = [_]struct { Str, Str }{
        .{ "subject", "SUBJECT" }, .{ "context", "CONTEXT" },
        .{ "data", "DATA" },       .{ "command", "COMMAND" },
    };

    pub fn writeAttributes(args: *Args, arena: mem.Allocator, writer: *Io.Writer, kind: Record.Kind) !void {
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
                const text = if (comptime eq(key, "DATA")) (try model.Data.parse(arena, value)).bytes else try attributeValue(value);
                try writer.print("- " ++ key ++ ": {s}\n", .{text});
            }
        }
    }

    pub fn attributeValue(text: Str) !Str {
        if (mem.find(u8, text, "<!--") != null or mem.findAny(u8, text, "\r\n\x00") != null) return error.InvalidInput;
        return text;
    }
};

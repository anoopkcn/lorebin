const checkout = @import("checkout.zig");
const lorebin = @import("lorebin");
const Session = @import("Session.zig");
const commands = @import("commands.zig");
const std = @import("std");
const mem = std.mem;
const Io = std.Io;
const terminal = @import("terminal.zig");
const diagnostic = terminal.diagnostic;
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const Record = lorebin.Record;
const Search = @import("Search.zig");
const Output = @import("Output.zig");
const model = Record.model;
const help = @import("help.zig");
const Command = commands.Command;
const Str = []const u8;

pub fn invalid(comptime fmt: Str, values: anytype) error{UsageError} {
    diagnostic(.red, fmt, values);
    return error.UsageError;
}

pub const Args = struct {
    values: std.ArrayList(Str),
    flag_end: usize,
    agent: ?Str = null,
    key: ?Str = null,
    topic: Command = .help,
    verb: Str = "",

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

    pub fn session(args: Args, start: std.process.Init, p: Project) !Session {
        return Session.open(start, p, args.agent, args.key);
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

    pub fn showView(args: *Args) !?help.ShowView {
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

    pub fn listCommand(args: *Args) Command {
        if (args.remove("--drafts") != null) return .{ .draft = .list };
        if (args.flagIndex("--inbox") != null or args.flagIndex("--outbox") != null) return .{ .suggestion = .list };
        if (args.remove("--records") != null) return .{ .list = .records };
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
                        if (T == Search.View) return invalid("Choose one of --brief, --titles or --full.", .{});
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
    return Record.LinkField.parseVerb(name) orelse invalid("Unknown link verb '{s}'. Run 'lorebin link --help' to see the verbs.", .{name});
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

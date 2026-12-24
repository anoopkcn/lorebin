const std = @import("std");
const lorebin = @import("lorebin");
const commands = @import("commands.zig");
const help = @import("help.zig");
const access = @import("access.zig");
const Output = @import("Output.zig");
const Str = []const u8;

const Entry = struct {
    command: Str,
    purpose: Str,
    effect: enum { read, write, mixed },
};

fn entry(cmd: commands.Command) Entry {
    return .{ .command = cmd.path(), .purpose = help.command(cmd).purpose, .effect = switch (cmd) {
        .version, .help, .list, .show, .recall, .resolve, .doctor, .query, .completion => .read,
        .review, .timeline, .skill, .policy, .project => .mixed,
        .task, .add, .edit, .remove, .link, .unlink, .draft, .suggestion, .sync, .serve => .write,
    } };
}

fn primaryMutation(cmd: commands.Command) ?std.meta.Tag(lorebin.Command) {
    return switch (cmd) {
        .add => .create,
        .link, .unlink, .edit => .update,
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

fn related(cmd: commands.Command) []const Str {
    return switch (cmd) {
        .task => |op| switch (op) {
            .claim => &.{ "list", "timeline", "report", "finish" },
            .finish => &.{ "report", "timeline", "accept" },
            else => &.{ "claim", "timeline", "finish" },
        },
        .timeline => &.{ "show", "claim", "report" },
        .review, .suggestion, .draft => &.{ "list", "show", "add" },
        .project => &.{ "policy", "doctor" },
        .policy, .serve, .sync => &.{ "project", "doctor" },
        .help, .version, .completion, .skill => &.{ "list", "recall" },
        .recall => &.{ "show", "list", "resolve" },
        .show => &.{ "recall", "timeline" },
        else => &.{ "recall", "show", "timeline" },
    };
}

const Option = struct { syntax: Str, purpose: Str };
const View = struct { flag: Str, usage: Str, options: []const Option };

fn describe(arena: std.mem.Allocator, options: *std.ArrayList(Option), entries: anytype) !void {
    for (entries) |o| try options.append(arena, .{ .syntax = o[0], .purpose = o[1] });
}

pub fn write(out: Output, arena: std.mem.Allocator, target: ?commands.Command) !void {
    const cmd = target orelse {
        var entries: [commands.public_commands.len]Entry = undefined;
        for (commands.public_commands, &entries) |c, *e| e.* = entry(c);
        return out.result(.{ .commands = &entries, .detail = "lorebin help COMMAND --json" });
    };
    const e = entry(cmd);
    const page = help.command(cmd);
    var examples: std.ArrayList(Str) = .empty;
    var lines = std.mem.splitScalar(u8, page.full, '\n');
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "  lorebin ") and !std.mem.endsWith(u8, line, "[flags]"))
            try examples.append(arena, line[2..]);
    }
    var options: std.ArrayList(Option) = .empty;
    try describe(arena, &options, page.options);
    try describe(arena, &options, page.globals);
    const extras = help.extras(cmd);
    const views = try arena.alloc(View, extras.len);
    for (extras, views) |extra, *view| {
        var flags: std.ArrayList(Option) = .empty;
        try describe(arena, &flags, extra.page.options);
        view.* = .{ .flag = extra.flag, .usage = extra.page.usage, .options = flags.items };
    }
    const mutation = primaryMutation(cmd);
    const modes = try access.modes(arena, e.command);
    const base = std.meta.stringToEnum(access.Write, e.command);
    const coordinated = if (base) |op| op.requestId() else false;
    const retryable = coordinated or cmd == .add;
    return out.result(.{
        .command = e.command,
        .purpose = e.purpose,
        .effect = e.effect,
        .usage = page.usage,
        .requires = .{
            .role = if (mutation) |tag| lorebin.commands.Action.mutationRole(tag) else null,
            .restricted_revision = if (base) |op| op.revision() else cmd == .timeline,
            .restricted_request_id = coordinated,
        },
        .write_operations = modes,
        .retryable = retryable,
        .retry = if (retryable) @as(?Str, "For coordinated writes, reuse --request-id, actor and identical arguments after an uncertain result.") else null,
        .examples = examples.items,
        .related = related(cmd),
        .options = options.items,
        .views = views,
    });
}

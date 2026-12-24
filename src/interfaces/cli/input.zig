const lorebin = @import("lorebin");
const std = @import("std");
const mem = std.mem;
const Io = std.Io;
const Project = lorebin.storage.Project;
const Record = lorebin.Record;
const verification_history = lorebin.storage.verification;
const evidence = lorebin.storage.evidence;
const model = Record.model;
const Str = []const u8;
const arguments = @import("arguments.zig");
const invalid = arguments.invalid;
const Args = arguments.Args;

pub fn openEditor(init: std.process.Init, p: Project, initial: Str) !Str {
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

pub const Input = union(enum) {
    message: Str,
    stdin,
    editor,

    pub fn withEditor(args: *Args) !?Input {
        return if (args.remove("--edit") != null) .editor else parse(args);
    }

    pub fn parse(args: *Args) !?Input {
        if (args.remove("--stdin") != null) return .stdin;
        const message = try args.optionValue("--message") orelse return null;
        return .{ .message = try checkedBody(message) };
    }

    pub fn read(input: Input, init: std.process.Init, project: Project) !Str {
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

pub fn checkedItem(value: Str) !Str {
    if (!Record.validListItem(value)) return error.InvalidInput;
    return value;
}

pub fn captureVerification(init: std.process.Init, args: *Args, project: Project) !verification_history.Capture {
    const when = try args.option("--verified") orelse return .{};
    if (verification_history.validDate(when)) return .{ .date = when };
    if (!mem.eql(u8, when, "now")) return error.InvalidInput;
    return captureNow(init, args, project);
}

pub fn captureNow(init: std.process.Init, args: *Args, project: Project) !verification_history.Capture {
    var supplied = Io.Writer.Allocating.init(project.arena);
    var inputs: std.ArrayList(Str) = .empty;
    inline for (.{ "tool", "dependency", "input" }) |kind| {
        while (try args.option("--" ++ kind)) |value| {
            var item = value;
            if (comptime mem.eql(u8, kind, "input")) {
                if (mem.find(u8, value, "<!--") != null) return error.InvalidInput;
                item = verification_history.relativePath(try arguments.recordPath(project.arena, value)) orelse return error.InvalidInput;
                try inputs.append(project.arena, item);
            } else {
                _ = try evidence.version(value);
            }
            try supplied.writer.print("\n- Supplied " ++ kind ++ ": {s}", .{item});
        }
    }
    return verification_history.Capture.now(project, init.environ_map, supplied.written(), inputs.items);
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
            const text = if (comptime mem.eql(u8, key, "DATA")) (try model.Data.parse(arena, value)).bytes else try attributeValue(value);
            try writer.print("- " ++ key ++ ": {s}\n", .{text});
        }
    }
}

pub fn attributeValue(text: Str) !Str {
    if (mem.find(u8, text, "<!--") != null or mem.findAny(u8, text, "\r\n\x00") != null) return error.InvalidInput;
    return text;
}

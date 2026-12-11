const std = @import("std");
const mem = std.mem;
const Io = std.Io;
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Str = []const u8;

const usage =
    \\Usage: lorebin [--root DIR] [--json] COMMAND
    \\  init
    \\  new TITLE [--type task|note|decision] [--tag TAG]
    \\  ls
    \\  show ID
    \\  append ID --section HEADING --stdin [--revision HASH]
    \\  close ID [--revision HASH]
    \\
;

const Command = enum { help, init, new, ls, show, append, close };

const Args = struct {
    items: []Str,

    fn take(args: *Args, index: usize) Str {
        const value = args.items[index];
        mem.copyForwards(Str, args.items[index .. args.items.len - 1], args.items[index + 1 ..]);
        args.items.len -= 1;
        return value;
    }

    fn flag(args: *Args, name: Str) bool {
        for (args.items, 0..) |arg, i| {
            if (mem.eql(u8, arg, name)) {
                _ = args.take(i);
                return true;
            }
        }
        return false;
    }

    fn option(args: *Args, name: Str) !?Str {
        for (args.items, 0..) |arg, i| {
            if (!mem.eql(u8, arg, name)) continue;
            if (i + 1 == args.items.len) return error.InvalidInput;
            _ = args.take(i);
            return try singleLine(args.take(i));
        }
        return null;
    }

    fn one(args: Args) !Str {
        if (args.items.len != 1 or mem.startsWith(u8, args.items[0], "--")) return error.InvalidInput;
        return singleLine(args.items[0]);
    }

    fn done(args: Args) !void {
        if (args.items.len != 0) return error.InvalidInput;
    }
};

fn singleLine(s: Str) !Str {
    const trimmed = mem.trim(u8, s, " \t");
    if (trimmed.len == 0 or mem.findAny(u8, s, "\r\n") != null) return error.InvalidInput;
    return trimmed;
}

const Output = struct {
    writer: *Io.Writer,
    json: bool,

    fn result(out: Output, value: anytype) !void {
        try std.json.Stringify.value(.{ .version = 1, .result = value }, .{}, out.writer);
        try out.writer.writeByte('\n');
    }

    fn saved(out: Output, summary: Record.Summary) !void {
        if (out.json) return out.result(summary);
        try out.writer.print("{s}\n", .{summary.id});
    }
};

/// Runs one noninteractive command and maps failures to stable exit codes.
pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(arena);
    var args: Args = .{ .items = try arena.alloc(Str, argv.len - 1) };
    for (argv[1..], args.items) |arg, *dest| dest.* = arg;
    var buffer: [4096]u8 = undefined;
    var stdout = Io.File.stdout().writer(init.io, &buffer);
    const out: Output = .{ .writer = &stdout.interface, .json = args.flag("--json") };
    run(arena, init.io, &args, out) catch |err| switch (err) {
        error.InvalidInput => {
            std.debug.print("Invalid arguments. Run 'lorebin help' for usage.\n", .{});
            return 2;
        },
        error.InvalidRecord => return 2,
        error.NoProject => {
            std.debug.print("No Lorebin project found. Run 'lorebin init'.\n", .{});
            return 3;
        },
        error.MissingRecord, error.FileNotFound => {
            std.debug.print("Record or path not found.\n", .{});
            return 3;
        },
        error.Ambiguous => return 4,
        error.StaleRevision => {
            std.debug.print("Revision changed. Read the record again before updating it.\n", .{});
            return 5;
        },
        else => {
            std.debug.print("lorebin: {t}\n", .{err});
            return 1;
        },
    };
    try out.writer.flush();
    return 0;
}

fn run(arena: mem.Allocator, io: Io, args: *Args, out: Output) !void {
    const root = try args.option("--root");
    const cmd = if (args.items.len == 0 or args.flag("--help") or args.flag("-h"))
        Command.help
    else
        std.meta.stringToEnum(Command, args.take(0)) orelse return error.InvalidInput;
    if (cmd == .help) {
        if (out.json) return out.result(usage);
        return out.writer.writeAll(usage);
    }
    if (cmd == .init) try args.done();
    const project = try Project.open(arena, io, root, cmd == .init);
    defer project.close();
    switch (cmd) {
        .help => unreachable,
        .init => {
            if (out.json) return out.result(.{ .path = ".lorebin/records" });
            try out.writer.writeAll("Initialized .lorebin/records/\n");
        },
        .new => {
            const kind = std.meta.stringToEnum(Record.Kind, try args.option("--type") orelse "task") orelse return error.InvalidInput;
            var text = Io.Writer.Allocating.init(arena);
            const tag = try args.option("--tag");
            try text.writer.print("# {s}\n\n- TYPE: {t}\n", .{ try args.one(), kind });
            if (kind == .task) try text.writer.writeAll("- STATUS: OPEN\n");
            if (tag) |t| try text.writer.print("- TAGS: {s}\n", .{t});
            try out.saved((try project.createRecord(text.written())).summary);
        },
        .append, .close => {
            const revision = try args.option("--revision");
            const edit: Record.Edit = if (cmd == .close) .close else blk: {
                const section = try args.option("--section") orelse return error.InvalidInput;
                if (!args.flag("--stdin")) return error.InvalidInput;
                var reader = Io.File.stdin().readerStreaming(io, &.{});
                break :blk .{ .append = .{
                    .section = section,
                    .text = try reader.interface.allocRemaining(arena, .unlimited),
                } };
            };
            const id = try project.resolve(try args.one());
            try out.saved(try project.update(id, revision, edit));
        },
        .show => {
            const record = try project.read(try project.resolve(try args.one()));
            if (out.json) return out.result(.{ .record = record.summary, .text = record.text });
            try out.writer.print("{s}  revision {s}\n{s}", .{ record.summary.id, record.summary.revision, record.text });
        },
        .ls => {
            try args.done();
            var list: std.ArrayList(Record.Summary) = .empty;
            for (try project.ids()) |id| {
                const s = (try project.read(id)).summary;
                if (s.type != .task or !mem.eql(u8, s.status.?, "OPEN")) continue;
                if (out.json) try list.append(arena, s) else try out.writer.print("{s}  {s}\n", .{ id, s.title });
            }
            if (out.json) try out.result(list.items);
        },
    }
}

test {
    _ = Project;
    _ = Record;
}

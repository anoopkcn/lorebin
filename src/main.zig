const std = @import("std");
const mem = std.mem;
const Io = std.Io;
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Catalog = @import("Catalog.zig");
const fts = @import("index.zig");
const retrieval = @import("retrieval.zig");
const source = @import("source.zig");
const Str = []const u8;

const usage =
    \\Usage: lorebin [--root DIR] [--json] COMMAND
    \\  init
    \\  new TITLE [--type task|note|decision] [--tag TAG] [--file PATH]
    \\            [--depends-on ID] [--source ID] [--supersedes ID]
    \\  ls | ready | doctor
    \\  show ID | resume ID
    \\  search QUERY
    \\  context [QUERY] [--file PATH] [--max-bytes N]
    \\  ref ID
    \\  todo [--file PATH [--line N] [--revision HASH]] [--apply]
    \\  append ID --section HEADING --stdin [--revision HASH]
    \\  close ID [--revision HASH]
    \\
;

const Command = enum { help, init, new, ls, ready, search, context, ref, todo, doctor, show, @"resume", append, close };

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
        error.BrokenLinks => {
            try out.writer.flush();
            return 2;
        },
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
            var properties = Io.Writer.Allocating.init(arena);
            const Field = struct { flag: Str, key: Str, link: bool = false };
            for ([_]Field{
                .{ .flag = "--tag", .key = "TAGS" },
                .{ .flag = "--file", .key = "FILES" },
                .{ .flag = "--depends-on", .key = "DEPENDS-ON", .link = true },
                .{ .flag = "--source", .key = "SOURCE", .link = true },
                .{ .flag = "--supersedes", .key = "SUPERSEDES", .link = true },
            }) |field| {
                var first = true;
                while (try args.option(field.flag)) |value| {
                    if (first) try properties.writer.print("- {s}: ", .{field.key}) else try properties.writer.writeAll(", ");
                    try properties.writer.writeAll(if (field.link) try project.resolve(value) else value);
                    first = false;
                }
                if (!first) try properties.writer.writeByte('\n');
            }
            try text.writer.print("# {s}\n\n- TYPE: {t}\n", .{ try args.one(), kind });
            if (kind == .task) try text.writer.writeAll("- STATUS: OPEN\n");
            try text.writer.writeAll(properties.written());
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
        .ls, .ready => {
            try args.done();
            const catalog = try Catalog.load(project);
            var list: std.ArrayList(Record.Summary) = .empty;
            for (catalog.records.values()) |record| {
                const s = record.summary;
                if (s.type != .task or !mem.eql(u8, s.status.?, "OPEN")) continue;
                if (cmd == .ready and (try catalog.unresolved(record)).len != 0) continue;
                if (out.json) try list.append(arena, s) else try out.writer.print("{s}  {s}\n", .{ s.id, s.title });
            }
            if (out.json) try out.result(list.items);
        },
        .search => {
            const query = try args.one();
            const catalog = try Catalog.load(project);
            const matches = try fts.search(project, catalog, query);
            if (out.json) return out.result(matches);
            for (matches) |match| {
                try out.writer.print("{s}  {s}\n", .{ match.record.id, match.record.title });
                for (match.lines) |line| try out.writer.print("  {d}: {s}\n", .{ line.number, line.text });
            }
        },
        .context => {
            const file = try args.option("--file");
            const limit = std.fmt.parseInt(usize, try args.option("--max-bytes") orelse "8000", 10) catch return error.InvalidInput;
            const query = if (args.items.len == 0 and file != null) null else try args.one();
            const result = try retrieval.retrieve(project, query, file, limit);
            if (out.json) return out.result(result);
            for (result.matches) |match| {
                const s = match.record;
                try out.writer.print("{s}  {s}  {s}\nMatched {s}\n{s}\n", .{
                    s.id, s.status orelse @tagName(s.type), s.title, try mem.join(arena, ", ", match.reasons), s.path,
                });
                for (match.passages) |passage| {
                    if (passage.heading.len != 0) try out.writer.print("{s}\n", .{passage.heading});
                    try out.writer.print("  {s}\n", .{passage.text});
                }
                try out.writer.writeByte('\n');
            }
            if (result.omitted != 0) try out.writer.print("Omitted {d} passages.\n", .{result.omitted});
        },
        .ref, .todo => {
            const request: source.Scan = if (cmd == .ref) .{
                .ref = try project.resolve(try args.one()),
            } else blk: {
                const file = try args.option("--file");
                const line = if (try args.option("--line")) |n| std.fmt.parseInt(usize, n, 10) catch return error.InvalidInput else null;
                const revision = try args.option("--revision");
                const apply = args.flag("--apply");
                try args.done();
                if (line == 0 or (file == null and (line != null or revision != null))) return error.InvalidInput;
                break :blk .{ .todo = .{ .file = file, .line = line, .revision = revision, .apply = apply } };
            };
            const hits = try source.scan(project, request);
            if (out.json) return out.result(hits);
            for (hits) |hit| {
                if (hit.id) |id| try out.writer.print("{s}  ", .{id});
                try out.writer.print("{s}:{d}: {s}\n", .{ hit.path, hit.line, hit.text });
            }
        },
        .doctor => {
            try args.done();
            const catalog = try Catalog.load(project);
            const issues = try catalog.problems();
            if (out.json) {
                try out.result(issues);
            } else for (issues) |issue| {
                try out.writer.print("{s}:{d}: {s} {s}\n", .{ issue.path, issue.line, issue.reason, issue.target });
            }
            if (issues.len != 0) return error.BrokenLinks;
        },
        .@"resume" => {
            const id = try project.resolve(try args.one());
            const catalog = try Catalog.load(project);
            const record = catalog.records.get(id) orelse return error.MissingRecord;
            try printResume(catalog, record, out);
        },
    }
}

fn printResume(catalog: Catalog, record: Record, out: Output) !void {
    const unresolved = try catalog.unresolved(record);
    var objective = record.summary.title;
    var progress: ?Str = null;
    var verification: ?Str = null;
    var next: ?Str = null;
    for (try record.sections(catalog.arena)) |section| {
        const text = mem.trim(u8, section.text, " \n\t\r");
        if (text.len == 0) continue;
        var parts = mem.splitSequence(u8, section.heading, " (");
        const heading = parts.first();
        if (std.ascii.eqlIgnoreCase(heading, "Objective")) {
            objective = text;
        } else if (std.ascii.eqlIgnoreCase(heading, "Next step")) {
            next = text;
        } else if (std.ascii.eqlIgnoreCase(heading, "Verification")) {
            verification = text;
        } else for ([_]Str{ "Progress", "Attempts", "Findings", "Resolution" }) |label| {
            if (std.ascii.eqlIgnoreCase(heading, label)) progress = text;
        }
    }
    const verified = record.property("VERIFIED");
    if (out.json) return out.result(.{
        .record = record.summary,
        .objective = objective,
        .progress = progress,
        .verification = verification,
        .verified = verified,
        .unresolved = unresolved,
        .next_step = next,
    });
    const missing = "Not recorded";
    try out.writer.print(
        \\{s}  {s}
        \\Objective: {s}
        \\Latest progress: {s}
        \\Verification: {s}
        \\Verified: {s}
        \\Unresolved dependencies: {s}
        \\Next step: {s}
        \\
    , .{
        record.summary.id,           record.summary.title,    objective,                                                                          progress orelse missing,
        verification orelse missing, verified orelse missing, if (unresolved.len == 0) "None" else try mem.join(catalog.arena, ", ", unresolved), next orelse missing,
    });
}

test {
    _ = Project;
    _ = Record;
}

const std = @import("std");
const version = @import("options").version;
const mem = std.mem;
const Io = std.Io;
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Catalog = @import("Catalog.zig");
const fts = @import("index.zig");
const retrieval = @import("retrieval.zig");
const source = @import("source.zig");
const skill = @import("skill.zig");
const Str = []const u8;

const usage =
    \\Usage: lorebin [--root DIR] [--json] COMMAND
    \\  version | --version
    \\  skill show
    \\  skill setup|status|remove [--agent NAME]... [--project]
    \\      Agents: codex, claude, pi, antigravity, hermes, opencode
    \\      Use --dry-run with setup or remove, and --force with setup.
    \\  init
    \\  new TITLE [--type task|note|decision] [--tag TAG] [--file PATH]
    \\            [--depends-on ID] [--source ID] [--supersedes ID]
    \\  ls [-a|--all | -c|--closed] [--type task|note|decision] [-r|--reverse]
    \\  ready | doctor
    \\  show ID | resume ID
    \\  search QUERY
    \\  context [QUERY] [--file PATH] [--max-bytes N]
    \\  ref ID
    \\  todo [--file PATH [--line N] [--revision HASH]] [--apply]
    \\  append ID --section HEADING --stdin [--revision HASH]
    \\  close ID [--revision HASH]
    \\
;

const Command = enum { help, version, @"--version", skill, init, new, ls, ready, search, context, ref, todo, doctor, show, @"resume", append, close };

const Args = struct {
    values: std.ArrayList(Str),
    flag_end: usize,

    fn init(arena: mem.Allocator, argv: []const [:0]const u8) !Args {
        var values: std.ArrayList(Str) = .empty;
        try values.ensureTotalCapacity(arena, argv.len - 1);
        var flag_end: ?usize = null;
        for (argv[1..]) |arg| {
            if (flag_end == null and mem.eql(u8, arg, "--")) {
                flag_end = values.items.len;
                continue;
            }
            values.appendAssumeCapacity(arg);
        }
        return .{ .values = values, .flag_end = flag_end orelse values.items.len };
    }

    fn remove(args: *Args, name: Str) ?usize {
        for (args.values.items[0..args.flag_end], 0..) |arg, i| {
            if (!mem.eql(u8, arg, name)) continue;
            _ = args.values.orderedRemove(i);
            args.flag_end -= 1;
            return i;
        }
        return null;
    }

    fn flag(args: *Args, short: Str, long: Str) bool {
        return args.remove(short) != null or args.remove(long) != null;
    }

    fn option(args: *Args, name: Str) !?Str {
        const i = args.remove(name) orelse return null;
        if (i >= args.flag_end) return error.InvalidInput;
        args.flag_end -= 1;
        return try singleLine(args.values.orderedRemove(i));
    }

    fn recordType(args: *Args) !?Record.Kind {
        const name = try args.option("--type") orelse return null;
        return std.meta.stringToEnum(Record.Kind, name) orelse error.InvalidInput;
    }

    fn one(args: Args) !Str {
        if (args.values.items.len != 1 or (args.flag_end > 0 and mem.startsWith(u8, args.values.items[0], "--")))
            return error.InvalidInput;
        return singleLine(args.values.items[0]);
    }

    fn done(args: Args) !void {
        if (args.values.items.len != 0) return error.InvalidInput;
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
    var args = try Args.init(arena, argv);
    var buffer: [4096]u8 = undefined;
    // Positional writes would start at offset 0 and overwrite a file opened with `>>`.
    var stdout = Io.File.stdout().writerStreaming(init.io, &buffer);
    run(init, &args, &stdout.interface) catch |err| switch (err) {
        error.InvalidInput => {
            std.debug.print("Invalid arguments. Run 'lorebin help' for usage.\n", .{});
            return 2;
        },
        error.InvalidRecord => return 2,
        error.BrokenLinks => {
            _ = try flush(&stdout);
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
        error.SkillConflict => {
            _ = try flush(&stdout);
            std.debug.print("Skill conflict. Review the reported paths before trying again.\n", .{});
            return 4;
        },
        error.GitFailed => {
            std.debug.print("Git could not list the project's files, so Lorebin cannot tell which ones Git ignores.\n", .{});
            return 1;
        },
        error.StaleRevision => {
            std.debug.print("Revision changed. Read the record again before updating it.\n", .{});
            return 5;
        },
        else => {
            if (err == error.WriteFailed) if (stdout.err) |e| if (e == error.BrokenPipe) return 1;
            std.debug.print("lorebin: {t}\n", .{err});
            return 1;
        },
    };
    return if (try flush(&stdout)) 0 else 1;
}

/// Flushes standard output. Returns false when the reader closed the pipe, as in `lorebin ls | head -1`.
fn flush(stdout: *Io.File.Writer) !bool {
    stdout.interface.flush() catch |err| {
        if (stdout.err) |e| if (e == error.BrokenPipe) return false;
        return err;
    };
    return true;
}

fn runSkill(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    if (args.values.items.len == 1 and mem.eql(u8, args.values.items[0], "show")) {
        if (out.json) return out.result(skill.guide);
        return out.writer.writeAll(skill.guide);
    }
    var options: skill.Options = .{ .root = root };
    options.project = args.remove("--project") != null;
    options.dry_run = args.remove("--dry-run") != null;
    options.force = args.remove("--force") != null;
    while (try args.option("--agent")) |name| {
        options.agents.insert(std.meta.stringToEnum(skill.Agent, name) orelse return error.InvalidInput);
    }
    const action = std.meta.stringToEnum(skill.Action, try args.one()) orelse return error.InvalidInput;
    if ((root != null and !options.project) or (options.force and action != .setup) or
        (options.dry_run and action == .status)) return error.InvalidInput;

    const report = try skill.manage(init, action, options);
    if (out.json) try out.result(report) else try report.print(out.writer);
    if (report.conflict) return error.SkillConflict;
}

fn run(init: std.process.Init, args: *Args, writer: *Io.Writer) !void {
    const arena = init.arena.allocator();
    const io = init.io;
    const root = try args.option("--root");
    const out: Output = .{ .writer = writer, .json = args.remove("--json") != null };
    const cmd = if (args.values.items.len == 0 or args.flag("-h", "--help"))
        Command.help
    else blk: {
        if (args.flag_end > 0) args.flag_end -= 1;
        break :blk std.meta.stringToEnum(Command, args.values.orderedRemove(0)) orelse return error.InvalidInput;
    };
    if (cmd == .help) {
        if (out.json) return out.result(usage);
        return out.writer.writeAll(usage);
    }
    if (cmd == .version or cmd == .@"--version") {
        try args.done();
        if (out.json) return out.result(version);
        return out.writer.writeAll("lorebin " ++ version ++ "\n");
    }
    if (cmd == .skill) return runSkill(init, args, root, out);
    if (cmd == .init) try args.done();
    const project = try Project.open(arena, io, root, cmd == .init);
    defer project.close();
    switch (cmd) {
        .help, .version, .@"--version", .skill => unreachable,
        .init => {
            if (out.json) return out.result(.{ .path = ".lorebin/records" });
            try out.writer.writeAll("Initialized .lorebin/records/\n");
        },
        .new => {
            const kind = try args.recordType() orelse .task;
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
            try out.saved(try project.createRecord(try args.one(), kind, properties.written()));
        },
        .append, .close => {
            const revision = try args.option("--revision");
            const section = if (cmd == .append) try args.option("--section") orelse return error.InvalidInput else null;
            if (cmd == .append and args.remove("--stdin") == null) return error.InvalidInput;
            const id = try project.resolve(try args.one());
            const edit: Record.Edit = if (cmd == .close) .close else blk: {
                var reader = Io.File.stdin().readerStreaming(io, &.{});
                break :blk .{ .append = .{
                    .section = section.?,
                    .text = try reader.interface.allocRemaining(arena, .unlimited),
                } };
            };
            try out.saved(try project.update(id, revision, edit));
        },
        .show => {
            const record = try project.read(try project.resolve(try args.one()));
            if (out.json) return out.result(.{ .record = record.summary, .text = record.text });
            try out.writer.print("{s}  revision {s}\n{s}", .{ record.summary.id, record.summary.revision, record.text });
        },
        .ls, .ready => {
            const kind = if (cmd == .ls) try args.recordType() else null;
            const all = cmd == .ls and args.flag("-a", "--all");
            const by_status = !all and (kind orelse .task) == .task;
            const closed = cmd == .ls and by_status and args.flag("-c", "--closed");
            const reverse = cmd == .ls and args.flag("-r", "--reverse");
            try args.done();
            const catalog = try Catalog.load(project);
            const values = catalog.records.values();
            var list: std.ArrayList(Record.Summary) = .empty;
            records: for (0..values.len) |i| {
                const record = values[if (reverse) values.len - 1 - i else i];
                const s = record.summary;
                if (by_status) {
                    if (!record.taskHasStatus(if (closed) "CLOSED" else "OPEN")) continue;
                } else if (kind != null and s.type != kind) continue;
                if (cmd == .ready) for (record.links) |link| {
                    if (link.kind != .@"DEPENDS-ON") continue;
                    const target = catalog.records.get(link.target) orelse continue :records;
                    if (!target.taskHasStatus("CLOSED")) continue :records;
                };
                if (out.json) {
                    try list.append(arena, s);
                } else if (all) {
                    const label = switch (s.type) {
                        .task => s.status.?,
                        .note => "NOTE",
                        .decision => "DECISION",
                    };
                    try out.writer.print("{s}  {s:<8}  {s}\n", .{ s.id, label, s.title });
                } else try out.writer.print("{s}  {s}\n", .{ s.id, s.title });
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
            const query = if (args.values.items.len == 0 and file != null) null else try args.one();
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
                const apply = args.remove("--apply") != null;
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
            const record = try project.read(id);
            var unresolved: std.ArrayList(Str) = .empty;
            for (record.links) |link| {
                if (link.kind != .@"DEPENDS-ON") continue;
                if (project.read(link.target)) |target| {
                    if (target.taskHasStatus("CLOSED")) continue;
                } else |err| switch (err) {
                    error.FileNotFound, error.NotDir, error.SymLinkLoop, error.IsDir, error.MissingRecord => {},
                    else => return err,
                }
                for (unresolved.items) |seen| {
                    if (mem.eql(u8, seen, link.target)) break;
                } else try unresolved.append(arena, link.target);
            }
            try printResume(arena, record, unresolved.items, out);
        },
    }
}

fn printResume(arena: mem.Allocator, record: Record, unresolved: []const Str, out: Output) !void {
    var objective: ?Str = null;
    var progress: ?Str = null;
    var verification: ?Str = null;
    var next: ?Str = null;
    for (record.sections, 0..) |section, i| {
        if (section.level == 0) continue;
        var parts = mem.splitSequence(u8, section.heading, " (");
        const heading = parts.first();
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
        var end = record.text.len;
        for (record.sections[i + 1 ..]) |later| {
            if (later.level <= section.level) {
                end = later.start;
                break;
            }
        }
        const body_start = @intFromPtr(section.text.ptr) - @intFromPtr(record.text.ptr);
        const text = mem.trim(u8, record.text[body_start..end], " \n\t\r");
        if (text.len != 0) slot.* = text;
    }
    const verified = record.verified;
    if (out.json) return out.result(.{
        .record = record.summary,
        .objective = objective orelse record.summary.title,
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
        record.summary.id,           record.summary.title,    objective orelse record.summary.title,                                      progress orelse missing,
        verification orelse missing, verified orelse missing, if (unresolved.len == 0) "None" else try mem.join(arena, ", ", unresolved), next orelse missing,
    });
}

test {
    _ = Project;
    _ = Record;
    _ = Catalog;
    _ = fts;
    _ = source;
}

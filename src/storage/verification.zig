const std = @import("std");
const builtin = @import("builtin");
const mem = std.mem;
const epoch = std.time.epoch;
const Project = @import("Project.zig");
const Record = @import("../model/Record.zig");
const Str = []const u8;

pub const Change = struct {
    path: Str,
    source: enum { git, mtime, content },
    approximate: bool,
    commits: ?usize,
    latest: ?Str,

    pub fn describe(change: Change, arena: mem.Allocator) !Str {
        return if (change.latest == null)
            try arena.print("{s} ({s})", .{ change.path, if (change.approximate) "modified, approximate" else if (change.source == .content) "changed since check" else "changed since recorded commit" })
        else if (change.commits) |count|
            try arena.print("{s} ({d} commit{s}, latest {s})", .{ change.path, count, if (count == 1) "" else "s", change.latest.? })
        else
            try arena.print("{s} (modified {s}, approximate)", .{ change.path, change.latest.? });
    }
};

pub const Files = checks_model.Files;

const checks_model = @import("../model/Check.zig");
pub const Check = checks_model.Check;
pub const CheckedFile = checks_model.CheckedFile;
pub const validDate = checks_model.validDate;
pub const heading_prefix = checks_model.heading_prefix;
pub const commitHash = checks_model.commitHash;
const Observed = checks_model.Observed;
const observed_file = checks_model.observed_file;
const missing_file = checks_model.missing_file;
const content_hash_bytes = checks_model.content_hash_bytes;

pub const current_platform = @tagName(builtin.cpu.arch) ++ "-" ++ @tagName(builtin.os.tag);

fn observe(project: Project, env: *const std.process.Environ.Map) !Observed {
    var result: Observed = .{ .platform = current_platform };
    const status = try runGit(project, env, &.{
        "git",          "-c",                       "core.fsmonitor=false", "status", "--porcelain=v2", "--branch",           "--no-ahead-behind",
        "--no-renames", "--untracked-files=normal", "-z",                   "--",     ".",              ":(exclude).lorebin",
    }, 1024 * 1024) orelse return result;
    var entries = mem.tokenizeScalar(u8, status, 0);
    while (entries.next()) |entry| {
        if (mem.cutPrefix(u8, entry, "# branch.oid ")) |oid| {
            result.commit = commitHash(oid);
            result.local_edits = false;
        } else if (entry[0] != '#') {
            result.local_edits = true;
            break;
        }
    }
    return result;
}

const max_hashed_bytes = 4 * 1024 * 1024;

pub const Content = checks_model.Content;

pub fn readContent(project: Project, path: Str) !Content {
    const io = project.io;
    var scratch = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer scratch.deinit();
    const dir, const name = openParent(project, path) catch |err| return contentError(err);
    defer if (dir.handle != project.root.handle) dir.close(io);
    const stat = dir.statFile(io, name, .{ .follow_symlinks = false }) catch |err| return contentError(err);
    if (stat.kind != .file or stat.size > max_hashed_bytes) return .unsupported;
    const file = dir.openFile(io, name, .{ .follow_symlinks = false }) catch |err| return contentError(err);
    defer file.close(io);
    var reader = file.readerStreaming(io, &.{});
    const bytes = reader.interface.allocRemaining(scratch.allocator(), .limited(max_hashed_bytes + 1)) catch |err| switch (err) {
        error.OutOfMemory => |e| return e,
        error.StreamTooLong => return .unsupported,
        else => return .unreadable,
    };
    return .{ .hash = try hashContent(project.arena, bytes) };
}

fn contentError(err: anyerror) Content {
    return switch (err) {
        error.FileNotFound => .missing,
        error.NotDir, error.SymLinkLoop, error.IsDir => .unsupported,
        else => .unreadable,
    };
}

fn hashContent(arena: mem.Allocator, bytes: Str) !Str {
    const binary_probe = 8000;
    const text = mem.findScalar(u8, bytes[0..@min(bytes.len, binary_probe)], 0) == null;
    var hasher = std.crypto.hash.Blake3.init(.{});
    var rest = bytes;
    if (text) while (mem.find(u8, rest, "\r\n")) |end| {
        hasher.update(rest[0..end]);
        rest = rest[end + 1 ..];
    };
    hasher.update(rest);
    var hash: [content_hash_bytes]u8 = undefined;
    hasher.final(&hash);
    return arena.dupe(u8, &std.fmt.bytesToHex(hash, .lower));
}

test "file hashes ignore line endings in text and keep them in binary files" {
    const testing = std.testing;
    var arena_state = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    try testing.expectEqualStrings(try hashContent(arena, "a\nb\n"), try hashContent(arena, "a\r\nb\r\n"));
    try testing.expectEqualStrings((try Record.revision(arena, "a\nb\n"))[0 .. 2 * content_hash_bytes], try hashContent(arena, "a\nb\n"));
    try testing.expect(!mem.eql(u8, try hashContent(arena, "a\nb"), try hashContent(arena, "a\rb")));
    try testing.expect(!mem.eql(u8, try hashContent(arena, "\x00\n"), try hashContent(arena, "\x00\r\n")));
}

pub const moveFiles = checks_model.moveFiles;
pub const withSavedFiles = checks_model.withSavedFiles;

pub const Capture = struct {
    date: ?Str = null,
    conditions: ?Record.SectionText = null,
    inputs: []const Str = &.{},

    pub fn withFiles(capture: Capture, project: Project, record_files: []const Str) !Capture {
        const conditions = capture.conditions orelse return capture;
        const arena = project.arena;
        var paths: std.StringArrayHashMapUnmanaged(void) = .empty;
        for (if (capture.inputs.len != 0) capture.inputs else record_files) |file|
            try paths.put(arena, relativePath(file) orelse continue, {});
        var text: std.ArrayList(u8) = .empty;
        try text.appendSlice(arena, conditions.text);
        for (paths.keys()) |path| {
            const content = switch (try readContent(project, path)) {
                .hash => |hash| hash,
                .missing => missing_file,
                .unsupported, .unreadable => continue,
            };
            try text.appendSlice(arena, try arena.print("\n- " ++ observed_file ++ "{s} {s}", .{ content, path }));
        }
        var result = capture;
        result.conditions.?.text = text.items;
        return result;
    }

    pub fn appendEdits(capture: Capture, arena: mem.Allocator, edits: *std.ArrayList(Record.Edit)) !void {
        if (capture.date) |date| try edits.append(arena, .{ .field = .{ .key = "VERIFIED", .value = date } });
        if (capture.conditions) |conditions| try edits.append(arena, .{ .new_section = conditions });
    }

    pub fn now(project: Project, env: *const std.process.Environ.Map, supplied: Str, inputs: []const Str) !Capture {
        const arena = project.arena;
        const observed = try observe(project, env);
        const at = try Record.timestamp(arena, project.io);
        const edits: Str = if (observed.local_edits) |dirty| if (dirty) "yes" else "no" else "unknown";
        return .{
            .date = at[0..10],
            .inputs = inputs,
            .conditions = .{
                .section = try arena.print(heading_prefix ++ "{s})", .{at}),
                .text = try arena.print("- Observed platform: {s}\n- Observed commit: {s}\n- Observed local edits: {s}{s}", .{
                    observed.platform.?, observed.commit orelse "unavailable", edits, supplied,
                }),
            },
        };
    }
};

pub const checks = checks_model.checks;
pub const nextMidnight = checks_model.nextMidnight;
pub const checkMillis = checks_model.checkMillis;
pub const timestampMillis = checks_model.timestampMillis;
pub const relativePath = checks_model.relativePath;

fn openParent(project: Project, path: Str) !struct { std.Io.Dir, Str } {
    var dir = project.root;
    errdefer if (dir.handle != project.root.handle) dir.close(project.io);
    var parts = mem.splitScalar(u8, path, '/');
    while (true) {
        const part = parts.next().?;
        if (parts.index == null) return .{ dir, part };
        const next = try dir.openDir(project.io, part, .{ .follow_symlinks = false });
        if (dir.handle != project.root.handle) dir.close(project.io);
        dir = next;
    }
}

pub fn modifiedMillis(project: Project, path: Str) ?u64 {
    const dir, const name = openParent(project, path) catch return null;
    defer if (dir.handle != project.root.handle) dir.close(project.io);
    const stat = dir.statFile(project.io, name, .{ .follow_symlinks = false }) catch return null;
    const millis = stat.mtime.toMilliseconds();
    if (stat.kind != .file or millis < 0) return null;
    return @intCast(millis);
}

pub fn runGit(project: Project, env: *const std.process.Environ.Map, argv: []const Str, limit: usize) !?Str {
    return boundedGit(project, env, argv, limit) catch |err| switch (err) {
        error.GitOutputTooLong => null,
        else => err,
    };
}

pub fn boundedGit(project: Project, env: *const std.process.Environ.Map, argv: []const Str, limit: usize) !?Str {
    const local = try gitEnvironment(project, env);
    const result = std.process.run(project.arena, project.io, .{
        .argv = argv,
        .cwd = .{ .dir = project.root },
        .environ_map = &local,
        .stdout_limit = .limited(limit),
        .stderr_limit = .limited(16 * 1024),
        .timeout = git_timeout,
    }) catch |err| switch (err) {
        error.StreamTooLong => return error.GitOutputTooLong,
        else => return null,
    };
    return if (result.term.success()) result.stdout else null;
}

const git_timeout: std.Io.Timeout = .{ .duration = .{ .clock = .awake, .raw = .fromSeconds(3) } };

pub fn gitEnvironment(project: Project, env: *const std.process.Environ.Map) !std.process.Environ.Map {
    var local = try env.clone(project.arena);
    for ([_]Str{ "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_DIFF_OPTS", "GIT_EXTERNAL_DIFF", "GIT_LITERAL_PATHSPECS", "GIT_GLOB_PATHSPECS", "GIT_NOGLOB_PATHSPECS" }) |key| {
        _ = local.swapRemove(key);
    }
    try local.put("GIT_OPTIONAL_LOCKS", "0");
    try local.put("LC_ALL", "C");
    try local.put("GIT_NO_LAZY_FETCH", "1");
    try local.put("GIT_ALLOW_PROTOCOL", "");
    try local.put("GIT_TERMINAL_PROMPT", "0");
    return local;
}

const HistoryReader = struct {
    files: *Files,
    since: u64,
    unsettled: usize,
    timestamp: u64 = 0,
    expects_timestamp: bool = false,

    fn init(files: *Files, since: u64) HistoryReader {
        return .{ .files = files, .since = since, .unsettled = files.count() };
    }

    fn field(reader: *HistoryReader, value: Str) !void {
        if (reader.expects_timestamp) {
            reader.timestamp = try std.fmt.parseInt(u64, value, 10);
            reader.expects_timestamp = false;
        } else if (value.len == 0) {
            reader.expects_timestamp = true;
        } else if (reader.timestamp >= reader.since) {
            const file = reader.files.getPtr(mem.trimStart(u8, value, "\n")) orelse return;
            if (file.settled_at) |cutoff| if (file.latest < cutoff and reader.timestamp >= cutoff) {
                reader.unsettled -= 1;
            };
            file.count += 1;
            file.latest = @max(file.latest, reader.timestamp);
        }
    }
};

pub fn gitHistory(project: Project, env: *const std.process.Environ.Map, files: *Files, since: u64) !bool {
    const arena = project.arena;
    var argv: std.ArrayList(Str) = .empty;
    try argv.appendSlice(arena, &.{ "git", "--literal-pathspecs", "log", "--no-show-signature", "--no-renames", "--relative", "--format=%x00%ct", "--name-only", "-z", try arena.print("--since=@{d}", .{since}), "--" });
    try argv.appendSlice(arena, files.keys());
    const local = try gitEnvironment(project, env);
    return readHistory(project, &local, argv.items, .init(files, since)) catch |err| switch (err) {
        error.OutOfMemory => err,
        else => false,
    };
}

fn readHistory(project: Project, env: *const std.process.Environ.Map, argv: []const Str, start: HistoryReader) !bool {
    const max_output = 8 * 1024 * 1024;
    const io = project.io;
    var history = start;
    var child = try std.process.spawn(io, .{
        .argv = argv,
        .cwd = .{ .dir = project.root },
        .environ_map = env,
        .stdin = .ignore,
        .stdout = .pipe,
        .stderr = .ignore,
    });
    defer child.kill(io);
    var buffer: std.Io.File.MultiReader.Buffer(1) = undefined;
    var output: std.Io.File.MultiReader = undefined;
    output.init(project.arena, io, buffer.toStreams(), &.{child.stdout.?});
    defer output.deinit();
    const bytes = output.reader(0);
    var total: usize = 0;
    while (output.fill(64, git_timeout)) |_| {
        while (mem.findScalar(u8, bytes.buffered(), 0)) |end| {
            try history.field(bytes.buffered()[0..end]);
            bytes.toss(end + 1);
            total += end + 1;
            if (history.unsettled == 0) return true;
        }
        if (total + bytes.bufferedLen() > max_output) return false;
    } else |err| if (err != error.EndOfStream) return err;
    try output.checkAnyError();
    if (bytes.bufferedLen() != 0) try history.field(bytes.buffered());
    return (try child.wait(io)).success();
}

test "history reading stops only after every file has a commit past its cutoff" {
    const testing = std.testing;
    var files: Files = .empty;
    defer files.deinit(testing.allocator);
    try files.put(testing.allocator, "a", .{ .settled_at = 20 });
    try files.put(testing.allocator, "b", .{ .settled_at = 10 });
    var history: HistoryReader = .init(&files, 5);
    for ([_]Str{ "", "15", "\na", "b", "", "12", "\nb", "other" }) |field| try history.field(field);
    try testing.expectEqual(1, history.unsettled);
    for ([_]Str{ "", "25", "\na" }) |field| try history.field(field);
    try testing.expectEqual(0, history.unsettled);
    try testing.expectEqual(25, files.get("a").?.latest);
    try testing.expectEqual(2, files.get("b").?.count);
}

pub fn changes(project: Project, record: Record, env: *const std.process.Environ.Map) ![]const Change {
    const since = nextMidnight(record.verified orelse return &.{}) orelse return &.{};
    const arena = project.arena;
    var files: Files = .empty;
    for (record.files) |file| try files.put(arena, relativePath(file) orelse continue, .{});
    if (files.count() == 0) return &.{};
    const git = try gitHistory(project, env, &files, since);
    var changed: std.ArrayList(Change) = .empty;
    for (files.keys(), files.values()) |path, history| {
        const latest = if (git) history.latest else (modifiedMillis(project, path) orelse continue) / std.time.ms_per_s;
        if (latest < since) continue;
        const year = (epoch.EpochSeconds{ .secs = latest }).getEpochDay().calculateYearDay();
        const day = year.calculateMonthDay();
        try changed.append(arena, .{
            .path = path,
            .source = if (git) .git else .mtime,
            .approximate = !git,
            .commits = if (git) history.count else null,
            .latest = try arena.print("{d:0>4}-{d:0>2}-{d:0>2}", .{ year.year, day.month.numeric(), day.day_index + 1 }),
        });
    }
    return changed.items;
}

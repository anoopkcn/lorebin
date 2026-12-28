const std = @import("std");
const builtin = @import("builtin");
const mem = std.mem;
const epoch = std.time.epoch;
const Project = @import("Project.zig");
const Record = @import("../model/Record.zig");
const checks_model = @import("../model/Check.zig");
const Evidence = @import("../engine/Evidence.zig");

const Str = []const u8;
const Env = *const std.process.Environ.Map;
const Paths = Evidence.Paths;
const Files = checks_model.Files;
const Content = checks_model.Content;
const Observed = checks_model.Observed;
const observed_file = checks_model.observed_file;
const missing_file = checks_model.missing_file;
const content_hash_bytes = checks_model.content_hash_bytes;
const nextMidnight = checks_model.nextMidnight;

pub const Options = Evidence.Options;
pub const Baseline = Evidence.Baseline;
pub const Report = Evidence.Report;
pub const Assessment = Evidence.Assessment;
const Condition = Evidence.Condition;
pub const version = Evidence.version;
pub const Check = checks_model.Check;
pub const validDate = checks_model.validDate;
pub const heading_prefix = checks_model.heading_prefix;
pub const commitHash = checks_model.commitHash;
pub const moveFiles = checks_model.moveFiles;
pub const checks = checks_model.checks;
pub const relativePath = checks_model.relativePath;

const current_platform = @tagName(builtin.cpu.arch) ++ "-" ++ @tagName(builtin.os.tag);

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

fn observe(project: Project, env: Env) !Observed {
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

    pub fn now(project: Project, env: Env, supplied: Str, inputs: []const Str) !Capture {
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

fn modifiedMillis(project: Project, path: Str) ?u64 {
    const dir, const name = openParent(project, path) catch return null;
    defer if (dir.handle != project.root.handle) dir.close(project.io);
    const stat = dir.statFile(project.io, name, .{ .follow_symlinks = false }) catch return null;
    const millis = stat.mtime.toMilliseconds();
    if (stat.kind != .file or millis < 0) return null;
    return @intCast(millis);
}

pub fn runGit(project: Project, env: Env, argv: []const Str, limit: usize) !?Str {
    return boundedGit(project, env, argv, limit) catch |err| switch (err) {
        error.GitOutputTooLong => null,
        else => err,
    };
}

pub fn boundedGit(project: Project, env: Env, argv: []const Str, limit: usize) !?Str {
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

pub fn gitEnvironment(project: Project, env: Env) !std.process.Environ.Map {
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

fn gitHistory(project: Project, env: Env, files: *Files, since: u64) !bool {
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

fn readHistory(project: Project, env: Env, argv: []const Str, start: HistoryReader) !bool {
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

pub fn changes(project: Project, record: Record, env: Env) ![]const Change {
    const since = nextMidnight(record.verified orelse return &.{}) orelse return &.{};
    const arena = project.arena;
    var files: Files = .empty;
    for (record.files) |file| try files.put(arena, relativePath(file) orelse continue, .{});
    if (files.count() == 0) return &.{};
    const git = try gitHistory(project, env, &files, since);
    var changed_files: std.ArrayList(Change) = .empty;
    for (files.keys(), files.values()) |path, history| {
        const latest = if (git) history.latest else (modifiedMillis(project, path) orelse continue) / std.time.ms_per_s;
        if (latest < since) continue;
        const year = (epoch.EpochSeconds{ .secs = latest }).getEpochDay().calculateYearDay();
        const day = year.calculateMonthDay();
        try changed_files.append(arena, .{
            .path = path,
            .source = if (git) .git else .mtime,
            .approximate = !git,
            .commits = if (git) history.count else null,
            .latest = try arena.print("{d:0>4}-{d:0>2}-{d:0>2}", .{ year.year, day.month.numeric(), day.day_index + 1 }),
        });
    }
    return changed_files.items;
}

const max_output = 8 * 1024 * 1024;

fn resolve(project: Project, env: Env, rev: Str) !Str {
    if (rev.len == 0 or rev[0] == '-') return error.InvalidInput;
    const commit = try project.arena.print("{s}^{{commit}}", .{rev});
    const output = try runGit(project, env, &.{ "git", "rev-parse", "--verify", "--end-of-options", commit }, 128) orelse return error.UnknownRevision;
    return commitHash(mem.trimEnd(u8, output, "\r\n")) orelse error.UnknownRevision;
}

const git_status = [_]Str{ "git", "-c", "core.fsmonitor=false", "status", "--porcelain=v1", "--no-renames", "--untracked-files=no", "-z", "--", "." };

fn markWorktree(project: Project, env: Env, paths: *Paths, status: ?Str) !bool {
    const output = status orelse return false;
    if (output.len == 0) return true;
    const root = try runGit(project, env, &.{ "git", "rev-parse", "--show-prefix" }, 8192) orelse return false;
    const prefix = mem.trimEnd(u8, root, "\r\n");
    var entries = mem.tokenizeScalar(u8, output, 0);
    while (entries.next()) |entry| {
        if (entry.len < 4 or entry[2] != ' ') return false;
        if (entry[1] == ' ') continue;
        const name = mem.cutPrefix(u8, entry[3..], prefix) orelse return false;
        const slot = paths.getPtr(name) orelse continue;
        slot.* = switch (entry[1]) {
            'D' => .removed,
            'M', 'T', 'A' => .changed,
            else => .unknown,
        };
    }
    return true;
}

fn readIndexDiff(project: Project, env: Env, paths: *Paths, hash: Str) !bool {
    const output = try runGit(project, env, &.{
        "git",           "-c", "core.fsmonitor=false", "-c",            "diff.autoRefreshIndex=false", "diff",     "--relative",
        "--name-status", "-z", "--no-renames",         "--no-ext-diff", "--no-textconv",               "--cached", hash,
        "--",            ".",
    }, max_output) orelse return false;
    var fields = mem.tokenizeScalar(u8, output, 0);
    while (fields.next()) |status| {
        const name = fields.next() orelse return false;
        const slot = paths.getPtr(name) orelse continue;
        slot.* = switch (status[0]) {
            'D' => .removed,
            'A', 'M', 'T' => .changed,
            else => .unknown,
        };
    }
    return true;
}

const TreeReader = struct {
    const max_workers = 4;

    project: Project,
    env: Env,
    hashes: []const Str,
    paths: []Paths,
    readable: []bool,
    next: std.atomic.Value(usize) = .init(0),

    fn readAll(reader: *TreeReader) !void {
        const io = reader.project.io;
        var tasks: [max_workers - 1]std.Io.Future(anyerror!void) = undefined;
        const started = @min(tasks.len, reader.hashes.len - 1);
        for (tasks[0..started]) |*task| task.* = io.async(work, .{reader});
        defer for (tasks[0..started]) |*task| task.cancel(io) catch {};
        try reader.work();
        for (tasks[0..started]) |*task| try task.await(io);
    }

    fn work(reader: *TreeReader) anyerror!void {
        var scratch = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        defer scratch.deinit();
        var project = reader.project;
        project.arena = scratch.allocator();
        while (true) {
            const i = reader.next.fetchAdd(1, .monotonic);
            if (i >= reader.hashes.len) return;
            _ = scratch.reset(.retain_capacity);
            reader.readable[i] = try readIndexDiff(project, reader.env, &reader.paths[i], reader.hashes[i]);
        }
    }
};

const Batch = struct {
    project: Project,
    facts: Evidence,
    since: ?Str = null,

    fn load(project: Project, env: Env, bases: []const Baseline, options: Options) !Batch {
        var batch = Batch{ .project = project, .facts = .{ .options = options, .platform = current_platform } };
        try batch.prepare(env, bases);
        return batch;
    }

    fn observeTime(batch: *Batch, path: Str) !void {
        if (batch.facts.options.staged or batch.facts.modified.contains(path)) return;
        const modified = modifiedMillis(batch.project, path) orelse return;
        try batch.facts.modified.put(batch.project.arena, path, modified);
    }

    fn track(batch: *Batch, hash: Str, name: Str) !void {
        const arena = batch.project.arena;
        const paths = (try batch.facts.trees.getOrPutValue(arena, hash, .empty)).value_ptr;
        try paths.put(arena, name, .same);
        try batch.facts.worktree.put(arena, name, .unknown);
    }

    fn prepare(batch: *Batch, env: Env, bases: []const Baseline) !void {
        const project = batch.project;
        if (batch.facts.options.since) |rev| batch.since = try resolve(project, env, rev);
        var earliest: u64 = std.math.maxInt(u64);
        for (bases) |base| {
            for (base.inputs) |path| {
                const source = base.source(path, batch.facts.options);
                if (source == .invalid_path) continue;
                if (batch.since) |hash| try batch.track(hash, path);
                switch (source) {
                    .content => {
                        const content = try batch.facts.contents.getOrPut(project.arena, path);
                        if (!content.found_existing) content.value_ptr.* = try readContent(project, path);
                    },
                    .revision => |hash| try batch.track(hash, path),
                    .day_end => |cutoff| {
                        earliest = @min(earliest, cutoff);
                        const file = try batch.facts.dates.getOrPutValue(project.arena, path, .{});
                        file.value_ptr.settled_at = @max(file.value_ptr.settled_at orelse 0, cutoff);
                    },
                    .timestamp => try batch.observeTime(path),
                    .invalid_path, .invalid_date, .unverified, .local_edits, .unknown_edits => {},
                }
            }
        }
        const io = project.io;
        var history = if (batch.facts.dates.count() > 0) io.async(gitHistory, .{ project, env, &batch.facts.dates, earliest }) else null;
        defer if (history) |*task| {
            _ = task.cancel(io) catch {};
        };
        if (batch.facts.trees.count() > 0) try batch.compareTrees(env);
        if (history) |*task| {
            batch.facts.history = try task.await(io);
            if (!batch.facts.history) for (batch.facts.dates.keys()) |path| try batch.observeTime(path);
        }
    }

    fn compareTrees(batch: *Batch, env: Env) !void {
        const project = batch.project;
        const io = project.io;
        var scratch = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        defer scratch.deinit();
        var temp = project;
        temp.arena = scratch.allocator();
        const trees = &batch.facts.trees;
        var reader: TreeReader = .{
            .project = project,
            .env = env,
            .hashes = trees.keys(),
            .paths = trees.values(),
            .readable = try project.arena.alloc(bool, trees.count()),
        };
        @memset(reader.readable, false);
        var diffs = io.async(TreeReader.readAll, .{&reader});
        defer _ = diffs.cancel(io) catch {};
        var status = if (batch.facts.options.staged) null else io.async(runGit, .{ temp, env, &git_status, max_output });
        defer if (status) |*task| {
            _ = task.cancel(io) catch {};
        };
        const tracked = try runGit(temp, env, &.{ "git", "ls-files", "-v", "-z", "--cached", "--", "." }, max_output);
        if (tracked) |names| {
            var fields = mem.tokenizeScalar(u8, names, 0);
            while (fields.next()) |field| {
                const name = mem.cutPrefix(u8, field, "H ") orelse continue;
                if (batch.facts.worktree.getPtr(name)) |slot| slot.* = .same;
            }
        }
        const available = if (status) |*task| try markWorktree(temp, env, &batch.facts.worktree, try task.await(io)) else true;
        try diffs.await(io);
        for (trees.keys(), trees.values(), reader.readable) |hash, *paths, readable| {
            if (available and readable) continue;
            if (batch.since) |since| if (mem.eql(u8, since, hash)) return error.GitDiffFailed;
            paths.clearRetainingCapacity();
        }
    }
};

pub fn inspect(project: Project, env: Env, base: Baseline, options: Options) !Report {
    return (try inspectAll(project, env, &.{base}, options))[0];
}

pub fn inspectAll(project: Project, env: Env, bases: []const Baseline, options: Options) ![]const Report {
    const batch = try Batch.load(project, env, bases, options);
    const reports = try project.arena.alloc(Report, bases.len);
    for (bases, reports) |base, *report| report.* = try batch.facts.report(project.arena, base);
    return reports;
}

pub fn assess(project: Project, env: Env, bases: []const Baseline, options: Options) ![]const Assessment {
    const batch = try Batch.load(project, env, bases, options);
    const results = try project.arena.alloc(Assessment, bases.len);
    for (bases, results) |base, *result| result.* = try batch.facts.assess(project.arena, base);
    return results;
}

pub const Changes = struct { since: ?Str, reports: []const Report };

pub fn changedWithRevision(project: Project, env: Env, bases: []const Baseline, options: Options) !Changes {
    const batch = try Batch.load(project, env, bases, options);
    var result: std.ArrayList(Report) = .empty;
    for (bases) |base| {
        const report = try batch.facts.report(project.arena, base);
        if (report.changed.len == 0) continue;
        if (batch.since) |hash| {
            const i = batch.facts.firstChangedInput(report, hash) orelse continue;
            if (i != 0) mem.swap(Condition, &report.changed[0], &report.changed[i]);
        }
        try result.append(project.arena, report);
    }
    return .{ .since = batch.since, .reports = result.items };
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

test {
    _ = Evidence;
}

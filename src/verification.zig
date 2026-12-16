const std = @import("std");
const mem = std.mem;
const epoch = std.time.epoch;
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Str = []const u8;

pub const Change = struct {
    path: Str,
    source: enum { git, mtime },
    approximate: bool,
    commits: ?usize,
    latest: Str,
};

const History = struct { count: usize = 0, latest: u64 = 0 };
const Files = std.StringArrayHashMapUnmanaged(History);

const Date = struct { year: u16, month: u4, day: u8 };

fn parseDate(value: Str) ?Date {
    if (value.len != 10 or value[4] != '-' or value[7] != '-') return null;
    const year = std.fmt.parseUnsigned(u16, value[0..4], 10) catch return null;
    const month = std.fmt.parseUnsigned(u4, value[5..7], 10) catch return null;
    const day = std.fmt.parseUnsigned(u8, value[8..], 10) catch return null;
    if (year < epoch.epoch_year or month < 1 or month > 12) return null;
    if (day == 0 or day > epoch.getDaysInMonth(year, @fromBackingInt(month))) return null;
    return .{ .year = year, .month = month, .day = day };
}

pub fn validDate(value: Str) bool {
    return parseDate(value) != null;
}

fn nextMidnight(value: Str) ?u64 {
    const date = parseDate(value) orelse return null;
    const year = date.year;
    const month = date.month;
    var days: u64 = date.day;
    for (epoch.epoch_year..year) |y| days += epoch.getDaysInYear(@intCast(y));
    for (1..month) |m| days += epoch.getDaysInMonth(year, @fromBackingInt(@as(u4, @intCast(m))));
    return days * std.time.s_per_day;
}

fn relative(path: Str) ?Str {
    var name = path;
    while (mem.startsWith(u8, name, "./")) name = name[2..];
    if (mem.findAny(u8, name, "\\:") != null) return null;
    var parts = mem.splitScalar(u8, name, '/');
    while (parts.next()) |part| {
        if (part.len == 0 or mem.eql(u8, part, "..") or mem.eql(u8, part, ".")) return null;
    }
    return name;
}

fn modified(project: Project, path: Str) ?u64 {
    var dir = project.root;
    var owned = false;
    defer if (owned) dir.close(project.io);
    var parts = mem.splitScalar(u8, path, '/');
    while (parts.next()) |part| {
        if (parts.index == null) {
            const stat = dir.statFile(project.io, part, .{ .follow_symlinks = false }) catch return null;
            const seconds = stat.mtime.toSeconds();
            if (stat.kind != .file or seconds < 0) return null;
            return @intCast(seconds);
        }
        const next = dir.openDir(project.io, part, .{ .follow_symlinks = false }) catch return null;
        if (owned) dir.close(project.io);
        owned = true;
        dir = next;
    }
    return null;
}

pub fn runGit(project: Project, env: *const std.process.Environ.Map, argv: []const Str, limit: usize) !?Str {
    return boundedGit(project, env, argv, limit) catch |err| switch (err) {
        error.GitOutputTooLong => null,
        else => err,
    };
}

pub fn boundedGit(project: Project, env: *const std.process.Environ.Map, argv: []const Str, limit: usize) !?Str {
    var local = try env.clone(project.arena);
    for ([_]Str{ "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_DIFF_OPTS", "GIT_EXTERNAL_DIFF", "GIT_LITERAL_PATHSPECS", "GIT_GLOB_PATHSPECS", "GIT_NOGLOB_PATHSPECS" }) |key| {
        _ = local.swapRemove(key);
    }
    try local.put("GIT_OPTIONAL_LOCKS", "0");
    try local.put("LC_ALL", "C");
    try local.put("GIT_NO_LAZY_FETCH", "1");
    try local.put("GIT_ALLOW_PROTOCOL", "");
    try local.put("GIT_TERMINAL_PROMPT", "0");
    const result = std.process.run(project.arena, project.io, .{
        .argv = argv,
        .cwd = .{ .dir = project.root },
        .environ_map = &local,
        .stdout_limit = .limited(limit),
        .stderr_limit = .limited(16 * 1024),
        .timeout = .{ .duration = .{ .clock = .awake, .raw = .fromSeconds(3) } },
    }) catch |err| switch (err) {
        error.StreamTooLong => return error.GitOutputTooLong,
        else => return null,
    };
    return if (result.term.success()) result.stdout else null;
}

fn gitHistory(project: Project, env: *const std.process.Environ.Map, files: *Files, since: u64) !bool {
    const arena = project.arena;
    var argv: std.ArrayList(Str) = .empty;
    try argv.appendSlice(arena, &.{ "git", "--literal-pathspecs", "log", "--no-show-signature", "--no-renames", "--relative", "--format=%x00%ct", "--name-only", "-z", try arena.print("--since=@{d}", .{since}), "--" });
    try argv.appendSlice(arena, files.keys());
    const output = try runGit(project, env, argv.items, 8 * 1024 * 1024) orelse return false;
    var fields = mem.splitScalar(u8, output, 0);
    var timestamp: u64 = 0;
    while (fields.next()) |field| {
        if (field.len == 0) {
            timestamp = std.fmt.parseInt(u64, fields.next() orelse break, 10) catch return false;
        } else if (timestamp >= since) {
            const file = files.getPtr(mem.trimStart(u8, field, "\n")) orelse continue;
            file.count += 1;
            file.latest = @max(file.latest, timestamp);
        }
    }
    return true;
}

pub fn changes(project: Project, record: Record, env: *const std.process.Environ.Map) ![]const Change {
    const since = nextMidnight(record.verified orelse return &.{}) orelse return &.{};
    const arena = project.arena;
    var files: Files = .empty;
    for (record.files) |file| try files.put(arena, relative(file) orelse continue, .{});
    if (files.count() == 0) return &.{};
    const git = try gitHistory(project, env, &files, since);
    var changed: std.ArrayList(Change) = .empty;
    for (files.keys(), files.values()) |path, history| {
        const latest = if (git) history.latest else modified(project, path) orelse continue;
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

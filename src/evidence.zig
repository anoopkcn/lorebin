const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const metadata = @import("metadata.zig");
const sync = @import("sync.zig");
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Replacements = @import("Replacements.zig");
const verification = @import("verification.zig");

const Str = []const u8;
const Env = *const std.process.Environ.Map;
const Versions = std.StringHashMapUnmanaged(Str);

pub const Options = struct {
    tools: Versions = .empty,
    dependencies: Versions = .empty,
    since: ?Str = null,
    staged: bool = false,
};

pub fn version(value: Str) !struct { Str, Str } {
    const name, const number = mem.cutScalar(u8, value, '=') orelse return error.InvalidInput;
    if (name.len == 0 or number.len == 0 or mem.findAny(u8, name, " \t") != null or mem.find(u8, value, "<!--") != null) return error.InvalidInput;
    return .{ name, number };
}

pub const Baseline = struct {
    id: Str,
    path: Str,
    title: Str,
    verified: ?Str,
    check: ?verification.Check,
    inputs: []const Str,

    pub fn fromRecord(arena: mem.Allocator, record: Record) !Baseline {
        var sections = mem.reverseIterator(record.sections);
        const latest = while (sections.next()) |section| {
            if (section.level != 2 or !mem.startsWith(u8, section.heading, verification.heading_prefix)) continue;
            var saved = section;
            saved.heading = try arena.dupe(u8, section.heading);
            saved.text = try arena.dupe(u8, section.text);
            const check = try verification.Check.fromSection(arena, saved) orelse continue;
            if (record.verified) |date| if (!mem.eql(u8, date, check.at[0..10])) break null;
            break try verification.withSavedFiles(check, arena, record);
        } else null;
        const inputs = if (latest) |check| check.supplied.inputs else &.{};
        var paths: std.StringArrayHashMapUnmanaged(void) = .empty;
        for (if (inputs.len > 0) inputs else record.files) |file| {
            try paths.put(arena, try arena.dupe(u8, verification.relativePath(file) orelse file), {});
        }
        return .{
            .id = try arena.dupe(u8, record.summary.id),
            .path = try arena.dupe(u8, record.summary.path),
            .title = try arena.dupe(u8, record.summary.title),
            .verified = if (record.verified) |date| try arena.dupe(u8, date) else null,
            .check = latest,
            .inputs = paths.keys(),
        };
    }
};

const Kind = enum { input, tool, dependency, platform, revision };
pub const Condition = struct {
    kind: Kind,
    name: Str,
    recorded: ?Str = null,
    current: ?Str = null,
    reason: Str,
    approximate: bool = false,

    pub fn describe(c: Condition, arena: mem.Allocator) !Str {
        if (c.recorded) |before| {
            if (c.current) |now| {
                if (mem.eql(u8, before, now)) return arena.print("{s} {s}", .{ c.name, before });
                return arena.print("{s} {s} -> {s}", .{ c.name, before, now });
            }
            return arena.print("{s} {s} ({s})", .{ c.name, before, c.reason });
        }
        return arena.print("{s} ({s}{s})", .{ c.name, c.reason, if (c.approximate) ", approximate" else "" });
    }
};

pub const Report = struct {
    id: Str,
    path: Str,
    title: Str,
    verified: ?Str,
    at: ?Str,
    commit: ?Str,
    local_edits: ?bool,
    changed: []Condition,
    unchanged: []const Condition,
    unknown: []const Condition,

    pub fn warning(report: Report, arena: mem.Allocator) !Str {
        const first = try report.changed[0].describe(arena);
        for (first) |byte| if (byte < 32 or byte == 127) return "verification conditions changed";
        if (first.len > 160) {
            var end: usize = 157;
            while (first[end] & 0xc0 == 0x80) end -= 1;
            return arena.print("{s}...", .{first[0..end]});
        }
        if (report.changed.len == 1) return first;
        return arena.print("{s} (+{d} more)", .{ first, report.changed.len - 1 });
    }
};

const Conditions = struct {
    arena: mem.Allocator,
    changed: std.ArrayList(Condition) = .empty,
    unchanged: std.ArrayList(Condition) = .empty,
    unknown: std.ArrayList(Condition) = .empty,

    fn compareValue(c: *Conditions, kind: Kind, name: Str, before: Str, now: ?Str) !void {
        const equal = if (now) |value| mem.eql(u8, value, before) else false;
        const list = if (now == null) &c.unknown else if (equal) &c.unchanged else &c.changed;
        try list.append(c.arena, .{
            .kind = kind,
            .name = name,
            .recorded = before,
            .current = now,
            .reason = if (now == null) "current version not supplied" else if (equal) "same value" else "different value",
        });
    }

    fn versions(c: *Conditions, kind: Kind, saved: []const Str, current: Versions) !void {
        for (saved) |pair| {
            const name, const before = version(pair) catch {
                try c.unknown.append(c.arena, .{ .kind = kind, .name = pair, .reason = "invalid recorded version" });
                continue;
            };
            try c.compareValue(kind, name, before, current.get(name));
        }
    }

    fn input(c: *Conditions, status: enum { changed, unchanged, unknown }, path: Str, reason: Str, approximate: bool) !void {
        const list = switch (status) {
            .changed => &c.changed,
            .unchanged => &c.unchanged,
            .unknown => &c.unknown,
        };
        try list.append(c.arena, .{ .kind = .input, .name = path, .reason = reason, .approximate = approximate });
    }
};

const State = enum { same, changed, removed, unknown };
const Paths = std.StringHashMapUnmanaged(State);
const Trees = std.StringArrayHashMapUnmanaged(Paths);
const max_output = 8 * 1024 * 1024;

fn resolve(project: Project, env: Env, rev: Str) !Str {
    if (rev.len == 0 or rev[0] == '-') return error.InvalidInput;
    const commit = try project.arena.print("{s}^{{commit}}", .{rev});
    const output = try verification.runGit(project, env, &.{ "git", "rev-parse", "--verify", "--end-of-options", commit }, 128) orelse return error.UnknownRevision;
    return verification.commitHash(mem.trimEnd(u8, output, "\r\n")) orelse error.UnknownRevision;
}

const git_status = [_]Str{ "git", "-c", "core.fsmonitor=false", "status", "--porcelain=v1", "--no-renames", "--untracked-files=no", "-z", "--", "." };

fn markWorktree(project: Project, env: Env, paths: *Paths, status: ?Str) !bool {
    const output = status orelse return false;
    if (output.len == 0) return true;
    const root = try verification.runGit(project, env, &.{ "git", "rev-parse", "--show-prefix" }, 8192) orelse return false;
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
    const output = try verification.runGit(project, env, &.{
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
    options: Options,
    worktree: Paths = .empty,
    trees: Trees = .empty,
    dates: verification.Files = .empty,
    history: bool = false,
    since: ?Str = null,
    contents: std.StringHashMapUnmanaged(verification.Content) = .empty,

    fn checkedFile(batch: Batch, check: verification.Check, path: Str) ?verification.CheckedFile {
        if (batch.options.staged or batch.options.since != null) return null;
        return check.observed.fileAt(path);
    }

    fn track(batch: *Batch, hash: Str, name: Str) !void {
        const arena = batch.project.arena;
        const paths = (try batch.trees.getOrPutValue(arena, hash, .empty)).value_ptr;
        try paths.put(arena, name, .same);
        try batch.worktree.put(arena, name, .unknown);
    }

    fn prepare(batch: *Batch, env: Env, bases: []const Baseline) !void {
        const project = batch.project;
        if (batch.options.since) |rev| batch.since = try resolve(project, env, rev);
        var earliest: u64 = std.math.maxInt(u64);
        for (bases) |base| {
            for (base.inputs) |path| {
                if (verification.relativePath(path) == null) continue;
                if (batch.since) |hash| try batch.track(hash, path);
                if (base.check) |check| {
                    if (batch.checkedFile(check, path) != null) {
                        const content = try batch.contents.getOrPut(project.arena, path);
                        if (!content.found_existing) content.value_ptr.* = try verification.readContent(project, path);
                    } else if (check.observed.local_edits == false) try batch.track(check.observed.commit orelse continue, path);
                } else {
                    const cutoff = verification.nextMidnight(base.verified orelse continue) orelse continue;
                    earliest = @min(earliest, cutoff);
                    const file = try batch.dates.getOrPutValue(project.arena, path, .{});
                    file.value_ptr.settled_at = @max(file.value_ptr.settled_at orelse 0, cutoff);
                }
            }
        }
        const io = project.io;
        var history = if (batch.dates.count() > 0) io.async(verification.gitHistory, .{ project, env, &batch.dates, earliest }) else null;
        defer if (history) |*task| {
            _ = task.cancel(io) catch {};
        };
        if (batch.trees.count() > 0) try batch.compareTrees(env);
        if (history) |*task| batch.history = try task.await(io);
    }

    fn compareTrees(batch: *Batch, env: Env) !void {
        const project = batch.project;
        const io = project.io;
        var scratch = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        defer scratch.deinit();
        var temp = project;
        temp.arena = scratch.allocator();
        const trees = &batch.trees;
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
        var status = if (batch.options.staged) null else io.async(verification.runGit, .{ temp, env, &git_status, max_output });
        defer if (status) |*task| {
            _ = task.cancel(io) catch {};
        };
        const tracked = try verification.runGit(temp, env, &.{ "git", "ls-files", "-v", "-z", "--cached", "--", "." }, max_output);
        if (tracked) |names| {
            var fields = mem.tokenizeScalar(u8, names, 0);
            while (fields.next()) |field| {
                const name = mem.cutPrefix(u8, field, "H ") orelse continue;
                if (batch.worktree.getPtr(name)) |slot| slot.* = .same;
            }
        }
        const available = if (status) |*task| try markWorktree(temp, env, &batch.worktree, try task.await(io)) else true;
        try diffs.await(io);
        for (trees.keys(), trees.values(), reader.readable) |hash, *paths, readable| {
            if (available and readable) continue;
            if (batch.since) |since| if (mem.eql(u8, since, hash)) return error.GitDiffFailed;
            paths.clearRetainingCapacity();
        }
    }

    fn state(batch: Batch, hash: Str, path: Str) ?State {
        const index = (batch.trees.get(hash) orelse return null).get(path) orelse return null;
        const local = batch.worktree.get(path) orelse return null;
        if (local == .removed or index == .removed) return .removed;
        if (local == .changed or index == .changed) return .changed;
        if (local == .unknown or index == .unknown) return .unknown;
        return .same;
    }

    fn compareFile(batch: Batch, c: *Conditions, base: Baseline, path: Str) !void {
        if (verification.relativePath(path) == null) return c.input(.unknown, path, "invalid input path", false);
        if (base.check) |check| {
            if (batch.checkedFile(check, path)) |saved| return switch (batch.contents.get(path).?) {
                .hash => |hash| if (saved.hash == null)
                    c.input(.changed, path, "added since check", false)
                else if (mem.eql(u8, hash, saved.hash.?))
                    c.input(.unchanged, path, "matches checked content", false)
                else
                    c.input(.changed, path, "changed since check", false),
                .missing => if (saved.hash == null)
                    c.input(.unknown, path, "missing when checked", false)
                else
                    c.input(.changed, path, "removed", false),
                .unsupported => c.input(.changed, path, "changed since check", false),
                .unreadable => c.input(.unknown, path, "unavailable", false),
            };
            if (check.observed.local_edits == true) return c.input(.unknown, path, "check included local edits", false);
            if (check.observed.commit) |hash| {
                if (check.observed.local_edits == null) return c.input(.unknown, path, "local edits at check unknown", false);
                const delta = batch.state(hash, path) orelse return c.input(.unknown, path, "recorded revision unavailable", false);
                return switch (delta) {
                    .changed => c.input(.changed, path, "changed since check", false),
                    .removed => c.input(.changed, path, "removed", false),
                    .same => c.input(.unchanged, path, "matches recorded revision", false),
                    .unknown => c.input(.unknown, path, "untracked or unavailable", false),
                };
            }
            if (batch.options.staged) return c.input(.unknown, path, "no recorded revision", false);
            const modified = verification.modifiedMillis(batch.project, path) orelse return c.input(.unknown, path, "no revision or file time", false);
            if (modified > verification.checkMillis(check)) return c.input(.changed, path, "modified after check", true);
            return c.input(.unknown, path, "no recorded revision", false);
        }
        const cutoff = verification.nextMidnight(base.verified orelse return) orelse return c.input(.unknown, path, "invalid verification date", false);
        if (batch.history) {
            if (batch.dates.get(path).?.latest >= cutoff) return c.input(.changed, path, "committed after check day", true);
            return c.input(.unchanged, path, "no later commit by date", true);
        }
        if (batch.options.staged) return c.input(.unknown, path, "no history", false);
        const modified = verification.modifiedMillis(batch.project, path) orelse return c.input(.unknown, path, "no history or file time", false);
        if (modified / std.time.ms_per_s >= cutoff) return c.input(.changed, path, "modified after check day", true);
        return c.input(.unknown, path, "only file time available", true);
    }

    fn report(batch: Batch, base: Baseline) !Report {
        var c: Conditions = .{ .arena = batch.project.arena };
        if (base.check != null or base.verified != null) {
            for (base.inputs) |path| try batch.compareFile(&c, base, path);
        }
        if (base.check) |check| {
            if (check.observed.platform) |platform| try c.compareValue(.platform, "platform", platform, verification.current_platform);
            try c.versions(.tool, check.supplied.tools, batch.options.tools);
            try c.versions(.dependency, check.supplied.dependencies, batch.options.dependencies);
            if (base.inputs.len == 0 and check.observed.commit == null)
                try c.unknown.append(c.arena, .{ .kind = .revision, .name = "Git", .reason = "no recorded revision" });
        }
        return .{
            .id = base.id,
            .path = base.path,
            .title = base.title,
            .verified = base.verified,
            .at = if (base.check) |check| check.at else null,
            .commit = if (base.check) |check| check.observed.commit else null,
            .local_edits = if (base.check) |check| check.observed.local_edits else null,
            .changed = c.changed.items,
            .unchanged = c.unchanged.items,
            .unknown = c.unknown.items,
        };
    }
};

pub fn inspect(project: Project, env: Env, base: Baseline, options: Options) !Report {
    var batch: Batch = .{ .project = project, .options = options };
    try batch.prepare(env, &.{base});
    return batch.report(base);
}

pub const Assessment = struct {
    id: Str,
    status: enum { unverified, recorded, unknown, changed, unchanged },
    verified: ?Str,
    changed: ?Str = null,
    unknown: ?Str = null,

    pub fn describe(a: Assessment, arena: mem.Allocator) !Str {
        const label: Str = switch (a.status) {
            .unverified => return "Unverified",
            .recorded => "Check recorded",
            .unknown => "Comparison incomplete",
            .changed => "Conditions changed",
            .unchanged => "Recorded conditions match",
        };
        return arena.print("{s} (checked {s})", .{ label, a.verified orelse "date unknown" });
    }
};

pub fn assess(project: Project, env: Env, bases: []const Baseline, options: Options) ![]const Assessment {
    var batch: Batch = .{ .project = project, .options = options };
    try batch.prepare(env, bases);
    const results = try project.arena.alloc(Assessment, bases.len);
    for (bases, results) |base, *result| {
        const report = try batch.report(base);
        const date = if (report.at) |at| at[0..10] else report.verified;
        result.* = .{
            .id = base.id,
            .verified = date,
            .status = if (report.changed.len > 0)
                .changed
            else if (report.unknown.len > 0)
                .unknown
            else if (date == null)
                .unverified
            else if (base.check == null or base.inputs.len == 0)
                .recorded
            else
                .unchanged,
            .changed = if (report.changed.len > 0) try report.warning(project.arena) else null,
            .unknown = if (report.unknown.len > 0) try report.unknown[0].describe(project.arena) else null,
        };
    }
    return results;
}

pub fn changed(project: Project, env: Env, bases: []const Baseline, options: Options) ![]const Report {
    var batch: Batch = .{ .project = project, .options = options };
    try batch.prepare(env, bases);
    var result: std.ArrayList(Report) = .empty;
    for (bases) |base| {
        const report = try batch.report(base);
        if (report.changed.len == 0) continue;
        if (batch.since) |hash| {
            for (report.changed, 0..) |condition, i| {
                if (condition.kind != .input) continue;
                const state = batch.state(hash, condition.name) orelse continue;
                if (state == .changed or state == .removed) {
                    if (i != 0) mem.swap(Condition, &report.changed[0], &report.changed[i]);
                    break;
                }
            } else continue;
        }
        try result.append(project.arena, report);
    }
    return result.items;
}

fn verifiedRows(db: *sql.sqlite3, arena: mem.Allocator) ![]const Baseline {
    const replacements = try Replacements.readLinks(db, arena);
    const stmt = try sqlite.prepare(db, "SELECT doc, id, status FROM records WHERE verified IS NOT NULL ORDER BY verified DESC, id");
    defer _ = sql.sqlite3_finalize(stmt);
    const rows = try metadata.Rows.init(db, metadata.selects);
    defer rows.deinit();
    var scratch = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer scratch.deinit();
    var bases: std.ArrayList(Baseline) = .empty;
    while (try sqlite.step(stmt)) {
        if (Record.isUnapproved(try sqlite.optionalColumn(stmt, 2)) or replacements.forId(try sqlite.column(stmt, 1)).len > 0) continue;
        _ = scratch.reset(.retain_capacity);
        const record = try rows.read(scratch.allocator(), sql.sqlite3_column_int64(stmt, 0), false);
        try bases.append(arena, try Baseline.fromRecord(arena, record));
    }
    return bases.items;
}

pub fn stale(project: Project, env: Env, options: Options) ![]const Report {
    const bases = try sync.query([]const Baseline, project, verifiedRows, .{project.arena});
    return changed(project, env, bases, options);
}

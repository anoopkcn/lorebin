const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const metadata = @import("../search/metadata.zig");
const sync = @import("../search/sync.zig");
const Project = @import("Project.zig");
const Record = @import("../model/Record.zig");
const ReplacementRows = @import("../search/ReplacementRows.zig");
const verification = @import("verification.zig");

const Str = []const u8;
const Env = *const std.process.Environ.Map;
const Evidence = @import("../engine/Evidence.zig");
const Paths = Evidence.Paths;
pub const Options = Evidence.Options;
pub const Baseline = Evidence.Baseline;
pub const Report = Evidence.Report;
pub const Assessment = Evidence.Assessment;
pub const Condition = Evidence.Condition;
pub const version = Evidence.version;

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
    facts: Evidence,
    since: ?Str = null,

    fn load(project: Project, env: Env, bases: []const Baseline, options: Options) !Batch {
        var batch = Batch{ .project = project, .facts = .{ .options = options, .platform = verification.current_platform } };
        try batch.prepare(env, bases);
        return batch;
    }

    fn observeTime(batch: *Batch, path: Str) !void {
        if (batch.facts.options.staged or batch.facts.modified.contains(path)) return;
        const modified = verification.modifiedMillis(batch.project, path) orelse return;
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
                        if (!content.found_existing) content.value_ptr.* = try verification.readContent(project, path);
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
        var history = if (batch.facts.dates.count() > 0) io.async(verification.gitHistory, .{ project, env, &batch.facts.dates, earliest }) else null;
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
        var status = if (batch.facts.options.staged) null else io.async(verification.runGit, .{ temp, env, &git_status, max_output });
        defer if (status) |*task| {
            _ = task.cancel(io) catch {};
        };
        const tracked = try verification.runGit(temp, env, &.{ "git", "ls-files", "-v", "-z", "--cached", "--", "." }, max_output);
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
    const batch = try Batch.load(project, env, &.{base}, options);
    return batch.facts.report(project.arena, base);
}

pub fn assess(project: Project, env: Env, bases: []const Baseline, options: Options) ![]const Assessment {
    const batch = try Batch.load(project, env, bases, options);
    const results = try project.arena.alloc(Assessment, bases.len);
    for (bases, results) |base, *result| result.* = try batch.facts.assess(project.arena, base);
    return results;
}

pub fn changed(project: Project, env: Env, bases: []const Baseline, options: Options) ![]const Report {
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
    return result.items;
}

fn verifiedRows(db: *sql.sqlite3, arena: mem.Allocator) ![]const Baseline {
    const replacements = try ReplacementRows.readLinks(db, arena);
    const stmt = try sqlite.prepare(db, "SELECT doc, id, status FROM records WHERE verified IS NOT NULL AND disposition IS NULL ORDER BY verified DESC, id");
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

test {
    _ = Evidence;
}

//! A snapshot of local records in ID order, shared by task and retrieval commands.
const Catalog = @This();
const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const Record = @import("Record.zig");
const Project = @import("Project.zig");
const index = @import("index.zig");
const Str = []const u8;

arena: mem.Allocator,
records: std.StringArrayHashMapUnmanaged(Record) = .empty,
/// The stamp of each record's file, in the order of `records`; null while it is too recent to trust.
stamps: []const ?Str,

/// Reads only regular records, skipping symlinks and directories with no published file.
/// Files are checked across CPUs. From `min_cached` records on, a file that still has the stamp
/// the index cached it under is not read again, and the index is updated when anything changed.
pub fn load(project: Project) !Catalog {
    const arena = project.arena;
    const io = project.io;
    // Taken before any stat, so a stamp is trusted only if the file was settled by then.
    const now = Io.Timestamp.now(io, .real);
    const ids = try project.ids("");
    const slots = try arena.alloc(Slot, ids.len);
    @memset(slots, .pending);
    var loader: Loader = .{ .project = project, .ids = ids, .now = now, .slots = slots };
    const tasks = @min(max_tasks, @max(1, (ids.len + records_per_task - 1) / records_per_task));
    // Reading the cache takes about as long as checking the files, so other tasks check them
    // meanwhile and this one joins in afterwards. Without a free thread, the tasks that run
    // take every record.
    var checking: Io.Group = .init;
    for (1..tasks) |_| checking.concurrent(io, Loader.check, .{&loader}) catch break;
    const cache = if (ids.len >= min_cached) index.cached(project, ids) else null;
    loader.check();
    try checking.await(io);
    if (loader.failed.load(.monotonic)) return loader.firstError();
    loader.rows = if (cache) |c| c.rows else null;
    loader.next = .init(0);
    var loading: Io.Group = .init;
    for (1..tasks) |_| loading.concurrent(io, Loader.load, .{&loader}) catch break;
    loader.load();
    try loading.await(io);
    if (loader.failed.load(.monotonic)) return loader.firstError();

    var catalog: Catalog = .{ .arena = arena, .stamps = &.{} };
    try catalog.records.ensureTotalCapacity(arena, ids.len);
    const stamps = try arena.alloc(?Str, ids.len);
    var current = cache != null and !cache.?.extra;
    for (ids, slots, 0..) |id, slot, i| switch (slot) {
        .loaded => |loaded| {
            stamps[catalog.records.count()] = loaded.stamp;
            catalog.records.putAssumeCapacityNoClobber(id, loaded.record);
            current = current and loaded.current;
        },
        .missing => current = current and cache.?.rows[i] == null,
        .pending, .checked, .failed => unreachable,
    };
    catalog.stamps = stamps[0..catalog.records.count()];
    // The cache only saves work, so a read-only or busy index is no reason to fail.
    if (ids.len >= min_cached and !current) index.store(project, catalog) catch {};
    return catalog;
}

/// Starting SQLite takes over a millisecond, more than the cache saves in a smaller project.
const min_cached = 256;
/// Tasks per load, the calling one included. Reading stops scaling at four threads on APFS, stat
/// calls beyond that slow SQLite's reads, and a JSC login node gives each user only 20 CPUs'
/// worth of time however many it shows (TASK(20261212-2gtmjjcn2b)).
const max_tasks = 4;
/// One task per this many records, so a small project starts few threads.
const records_per_task = 64;

/// A record and whether its index row already matches it, stamp included.
const Loaded = struct { record: Record, stamp: ?Str, current: bool };
const LoadError = ErrorSet(checkFile) || ErrorSet(loadRecord);
const Slot = union(enum) { pending, missing, checked: Io.File.Stat, loaded: Loaded, failed: LoadError };

fn ErrorSet(comptime function: anytype) type {
    return @typeInfo(@typeInfo(@TypeOf(function)).@"fn".return_type.?).error_union.error_set;
}

/// Returns null when the ID has no regular `RECORD.md`.
fn checkFile(project: Project, id: Str) !?Io.File.Stat {
    const stat = project.statListed(id) catch |err| switch (err) {
        error.FileNotFound, error.NotDir, error.SymLinkLoop => return null,
        else => |e| return e,
    };
    return if (stat.kind == .file) stat else null;
}

/// Parses a checked record from its cached text when the stamps match, or else from disk.
/// Returns null when the file disappeared after the check.
fn loadRecord(project: Project, id: Str, stat: Io.File.Stat, now: Io.Timestamp, row: ?index.Cached, buffer: *[Project.read_buffer_len]u8) !?Loaded {
    var stamp_buf: [index.max_stamp_len]u8 = undefined;
    const raw_stamp = index.stamp(&stamp_buf, stat, now);
    const hit = row != null and raw_stamp != null and index.sameStamp(row.?.stamp, raw_stamp);
    const text = if (hit)
        row.?.text
    else
        project.readListed(id, buffer) catch |err| switch (err) {
            error.FileNotFound, error.NotDir, error.SymLinkLoop, error.IsDir => return null,
            else => |e| return e,
        };
    const record = try Record.parse(project.arena, id, text, if (hit) row.?.revision else null);
    const stamp = if (hit) row.?.stamp else if (raw_stamp) |s| try project.arena.dupe(u8, s) else null;
    const current = hit or (if (row) |r| mem.eql(u8, r.revision, record.summary.revision) and index.sameStamp(r.stamp, stamp) else false);
    return .{ .record = record, .stamp = stamp, .current = current };
}

/// What the tasks that load the catalog share. They check every file in a first pass, then
/// load every checked record in a second, once the cached rows are known.
const Loader = struct {
    project: Project,
    ids: []const Str,
    now: Io.Timestamp,
    /// The index row of each ID, set between the passes when the index could be read.
    rows: ?[]const ?index.Cached = null,
    /// One result per ID, written only by the task that claimed it in the current pass.
    slots: []Slot,
    next: std.atomic.Value(usize) = .init(0),
    failed: std.atomic.Value(bool) = .init(false),

    fn check(loader: *Loader) void {
        while (loader.claim()) |i| {
            loader.slots[i] = if (checkFile(loader.project, loader.ids[i])) |checked|
                if (checked) |stat| .{ .checked = stat } else .missing
            else |err| loader.fail(err);
        }
    }

    fn load(loader: *Loader) void {
        var buffer: [Project.read_buffer_len]u8 = undefined;
        while (loader.claim()) |i| {
            const stat = switch (loader.slots[i]) {
                .checked => |stat| stat,
                else => continue,
            };
            const row = if (loader.rows) |rows| rows[i] else null;
            loader.slots[i] = if (loadRecord(loader.project, loader.ids[i], stat, loader.now, row, &buffer)) |loaded|
                if (loaded) |l| .{ .loaded = l } else .missing
            else |err| loader.fail(err);
        }
    }

    fn claim(loader: *Loader) ?usize {
        if (loader.failed.load(.monotonic)) return null;
        const i = loader.next.fetchAdd(1, .monotonic);
        return if (i < loader.ids.len) i else null;
    }

    fn fail(loader: *Loader, err: LoadError) Slot {
        loader.failed.store(true, .monotonic);
        return .{ .failed = err };
    }

    /// A pass claims IDs in order and finishes every claim, so the first failure in ID order
    /// does not depend on which task met it.
    fn firstError(loader: *const Loader) LoadError {
        for (loader.slots) |slot| if (slot == .failed) return slot.failed;
        unreachable;
    }
};

/// Lists dependencies without a closed task, including dangling references.
pub fn unresolved(catalog: Catalog, record: Record) ![]const Str {
    var ids: std.ArrayList(Str) = .empty;
    for (record.links) |link| {
        if (link.kind != .@"DEPENDS-ON") continue;
        if (catalog.records.get(link.target)) |target| {
            const s = target.summary;
            if (s.type == .task and mem.eql(u8, s.status.?, "CLOSED")) continue;
        }
        for (ids.items) |seen| {
            if (mem.eql(u8, seen, link.target)) break;
        } else try ids.append(catalog.arena, link.target);
    }
    return ids.items;
}

const Problem = struct { path: Str, line: usize, reason: Str, target: Str };
const Visit = enum { unseen, visiting, finished };
const LinkKind = @FieldType(Record.Link, "kind");

/// Reports dangling references and each dependency or supersedes edge that closes a cycle.
pub fn problems(catalog: Catalog) ![]const Problem {
    var issues: std.ArrayList(Problem) = .empty;
    const marks = try catalog.arena.alloc(Visit, catalog.records.count());
    for ([_]LinkKind{ .@"DEPENDS-ON", .SUPERSEDES }) |kind| {
        @memset(marks, .unseen);
        for (marks, 0..) |mark, i| {
            if (mark == .unseen) try catalog.visit(i, kind, marks, &issues);
        }
    }
    return issues.items;
}

fn visit(catalog: Catalog, i: usize, kind: LinkKind, marks: []Visit, issues: *std.ArrayList(Problem)) !void {
    marks[i] = .visiting;
    const record = catalog.records.values()[i];
    for (record.links) |link| {
        const reason: Str = if (catalog.records.getIndex(link.target)) |j| blk: {
            if (link.kind != kind) continue;
            if (kind == .@"DEPENDS-ON" and catalog.records.values()[j].summary.type != .task) break :blk "dependency is not a task";
            switch (marks[j]) {
                .visiting => break :blk if (kind == .SUPERSEDES) "supersedes cycle" else "dependency cycle",
                .unseen => try catalog.visit(j, kind, marks, issues),
                .finished => {},
            }
            continue;
        } else if (kind == .@"DEPENDS-ON") "missing target" else continue;
        try issues.append(catalog.arena, .{
            .path = record.summary.path,
            .line = link.line,
            .reason = reason,
            .target = link.target,
        });
    }
    marks[i] = .finished;
}

/// Runs both passes for one record, as `load` does.
fn loadAt(project: Project, id: Str, row: ?index.Cached, now: Io.Timestamp, buffer: *[Project.read_buffer_len]u8) !?Loaded {
    const stat = (try checkFile(project, id)) orelse return null;
    return loadRecord(project, id, stat, now, row, buffer);
}

test "a record comes from the cache only while its file keeps the cached stamp" {
    const testing = std.testing;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena_state = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = testing.io;
    const project = try Project.open(arena, io, try tmp.dir.realPathFileAlloc(io, ".", arena), true);
    defer project.close();
    const id = (try project.createRecord("On disk", .note, "")).id;
    var buffer: [Project.read_buffer_len]u8 = undefined;
    // Ten seconds from now, the file has settled and its stamp is trusted.
    const later: Io.Timestamp = .{ .nanoseconds = Io.Timestamp.now(io, .real).nanoseconds + 10 * std.time.ns_per_s };

    const first = (try loadAt(project, id, null, later, &buffer)).?;
    try testing.expect(first.stamp != null and !first.current);
    const row: index.Cached = .{ .stamp = first.stamp, .revision = "old", .text = "# From the cache\n\n- TYPE: note\n" };
    const cached = (try loadAt(project, id, row, later, &buffer)).?;
    try testing.expectEqualStrings("From the cache", cached.record.summary.title);
    try testing.expectEqualStrings("old", cached.record.summary.revision);
    try testing.expect(cached.current);

    // Rewriting the file in place keeps its inode but changes its size and timestamps.
    const path = try arena.print("{s}/RECORD.md", .{id});
    try project.records.?.writeFile(io, .{ .sub_path = path, .data = "# Edited on disk\n\n- TYPE: note\n" });
    const edited = (try loadAt(project, id, row, later, &buffer)).?;
    try testing.expectEqualStrings("Edited on disk", edited.record.summary.title);
    try testing.expect(!edited.current);

    // Now, the file is too recent to trust, so it is read even when the cached stamp is also null.
    const racy = (try loadAt(project, id, .{ .stamp = null, .revision = "old", .text = row.text }, Io.Timestamp.now(io, .real), &buffer)).?;
    try testing.expect(racy.stamp == null);
    try testing.expectEqualStrings("Edited on disk", racy.record.summary.title);
}

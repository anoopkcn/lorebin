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
    // Taken before any stat, so a stamp is trusted only if the file was settled by then.
    const now = Io.Timestamp.now(project.io, .real);
    const ids = try project.ids("");
    const use_cache = ids.len >= min_cached;
    const cache = if (use_cache) index.cached(project, ids) else null;
    const slots = try arena.alloc(Slot, ids.len);
    @memset(slots, .pending);
    var loader: Loader = .{ .project = project, .ids = ids, .rows = if (cache) |c| c.rows else null, .now = now, .slots = slots };
    const tasks = @min(std.Thread.getCpuCount() catch 1, @max(1, (ids.len + records_per_task - 1) / records_per_task));
    var group: Io.Group = .init;
    // Without a free thread, the tasks that run take every record.
    for (1..tasks) |_| group.concurrent(project.io, Loader.work, .{&loader}) catch break;
    loader.work();
    try group.await(project.io);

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
        .failed => |err| return err,
        // Tasks claim IDs in order and finish every claim, so a failure precedes any unclaimed slot.
        .pending => unreachable,
    };
    catalog.stamps = stamps[0..catalog.records.count()];
    // The cache only saves work, so a read-only or busy index is no reason to fail.
    if (use_cache and !current) index.store(project, catalog) catch {};
    return catalog;
}

/// Starting SQLite takes over a millisecond, more than the cache saves in a smaller project.
const min_cached = 256;
/// One task per this many records, so a small project starts few threads.
const records_per_task = 64;

/// A record and whether its index row already matches it, stamp included.
const Loaded = struct { record: Record, stamp: ?Str, current: bool };
const LoadError = @typeInfo(@typeInfo(@TypeOf(loadRecord)).@"fn".return_type.?).error_union.error_set;
const Slot = union(enum) { pending, missing, loaded: Loaded, failed: LoadError };

/// Returns null when the ID has no regular `RECORD.md`.
fn loadRecord(project: Project, id: Str, row: ?index.Cached, now: Io.Timestamp, buffer: *[Project.read_buffer_len]u8) !?Loaded {
    const stat = project.statListed(id) catch |err| switch (err) {
        error.FileNotFound, error.NotDir, error.SymLinkLoop => return null,
        else => |e| return e,
    };
    if (stat.kind != .file) return null;
    const stamp = try index.stamp(project.arena, stat, now);
    const text = if (row != null and stamp != null and index.sameStamp(row.?.stamp, stamp))
        row.?.text
    else
        project.readListed(id, buffer) catch |err| switch (err) {
            error.FileNotFound, error.NotDir, error.SymLinkLoop, error.IsDir => return null,
            else => |e| return e,
        };
    const record = try Record.parse(project.arena, id, text);
    const current = if (row) |r| mem.eql(u8, r.revision, record.summary.revision) and index.sameStamp(r.stamp, stamp) else false;
    return .{ .record = record, .stamp = stamp, .current = current };
}

/// What the tasks that load the catalog share.
const Loader = struct {
    project: Project,
    ids: []const Str,
    /// The index row of each ID, when the index could be read.
    rows: ?[]const ?index.Cached,
    now: Io.Timestamp,
    /// One result per ID, written only by the task that claimed it.
    slots: []Slot,
    next: std.atomic.Value(usize) = .init(0),
    failed: std.atomic.Value(bool) = .init(false),

    fn work(loader: *Loader) void {
        var buffer: [Project.read_buffer_len]u8 = undefined;
        while (!loader.failed.load(.monotonic)) {
            const i = loader.next.fetchAdd(1, .monotonic);
            if (i >= loader.ids.len) return;
            const row = if (loader.rows) |rows| rows[i] else null;
            loader.slots[i] = if (loadRecord(loader.project, loader.ids[i], row, loader.now, &buffer)) |loaded|
                if (loaded) |l| .{ .loaded = l } else .missing
            else |err| blk: {
                loader.failed.store(true, .monotonic);
                break :blk .{ .failed = err };
            };
        }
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

    const first = (try loadRecord(project, id, null, later, &buffer)).?;
    try testing.expect(first.stamp != null and !first.current);
    const row: index.Cached = .{ .stamp = first.stamp, .revision = "old", .text = "# From the cache\n\n- TYPE: note\n" };
    try testing.expectEqualStrings("From the cache", (try loadRecord(project, id, row, later, &buffer)).?.record.summary.title);

    // Rewriting the file in place keeps its inode but changes its size and timestamps.
    const path = try arena.print("{s}/RECORD.md", .{id});
    try project.records.?.writeFile(io, .{ .sub_path = path, .data = "# Edited on disk\n\n- TYPE: note\n" });
    const edited = (try loadRecord(project, id, row, later, &buffer)).?;
    try testing.expectEqualStrings("Edited on disk", edited.record.summary.title);
    try testing.expect(!edited.current);

    // Now, the file is too recent to trust, so it is read even when the cached stamp is also null.
    const racy = (try loadRecord(project, id, .{ .stamp = null, .revision = "old", .text = row.text }, Io.Timestamp.now(io, .real), &buffer)).?;
    try testing.expect(racy.stamp == null);
    try testing.expectEqualStrings("Edited on disk", racy.record.summary.title);
}

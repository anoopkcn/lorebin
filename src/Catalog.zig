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
stamps: []const ?Str,

pub fn load(project: Project) !Catalog {
    const arena = project.arena;
    const io = project.io;
    const now = Io.Timestamp.now(io, .real);
    const ids = try project.ids("");
    const slots = try arena.alloc(Slot, ids.len);
    @memset(slots, .pending);
    var loader: Loader = .{ .project = project, .ids = ids, .now = now, .slots = slots };
    const tasks = @min(max_tasks, @max(1, (ids.len + records_per_task - 1) / records_per_task));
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
    if (ids.len >= min_cached and !current) index.store(project, catalog) catch {};
    return catalog;
}

const min_cached = 256;
const max_tasks = 4;
const records_per_task = 64;

const Loaded = struct { record: Record, stamp: ?Str, current: bool };
const LoadError = ErrorSet(Project.statListed) || ErrorSet(loadRecord);
const Slot = union(enum) { pending, missing, checked: Io.File.Stat, loaded: Loaded, failed: LoadError };

fn ErrorSet(comptime function: anytype) type {
    return @typeInfo(@typeInfo(@TypeOf(function)).@"fn".return_type.?).error_union.error_set;
}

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

const Loader = struct {
    project: Project,
    ids: []const Str,
    now: Io.Timestamp,
    rows: ?[]const ?index.Cached = null,
    slots: []Slot,
    next: std.atomic.Value(usize) = .init(0),
    failed: std.atomic.Value(bool) = .init(false),

    fn check(loader: *Loader) void {
        while (loader.claim()) |i| {
            loader.slots[i] = if (loader.project.statListed(loader.ids[i])) |checked|
                if (checked) |stat| .{ .checked = stat } else .missing
            else |err|
                loader.fail(err);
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
            else |err|
                loader.fail(err);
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

    fn firstError(loader: *const Loader) LoadError {
        for (loader.slots) |slot| if (slot == .failed) return slot.failed;
        unreachable;
    }
};

const Problem = struct { path: Str, line: usize, reason: Str, target: Str };
const Visit = enum { unseen, visiting, finished };
const LinkKind = @FieldType(Record.Link, "kind");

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
    const later: Io.Timestamp = .{ .nanoseconds = Io.Timestamp.now(io, .real).nanoseconds + 10 * std.time.ns_per_s };

    const initial = (try project.statListed(id)).?;
    const first = (try loadRecord(project, id, initial, later, null, &buffer)).?;
    try testing.expect(first.stamp != null and !first.current);
    const row: index.Cached = .{ .stamp = first.stamp, .revision = "old", .text = "# From the cache\n\n- TYPE: note\n" };
    const cached = (try loadRecord(project, id, initial, later, row, &buffer)).?;
    try testing.expectEqualStrings("From the cache", cached.record.summary.title);
    try testing.expectEqualStrings("old", cached.record.summary.revision);
    try testing.expect(cached.current);

    const path = try arena.print("{s}/RECORD.md", .{id});
    try project.records.?.writeFile(io, .{ .sub_path = path, .data = "# Edited on disk\n\n- TYPE: note\n" });
    const updated = (try project.statListed(id)).?;
    const edited = (try loadRecord(project, id, updated, later, row, &buffer)).?;
    try testing.expectEqualStrings("Edited on disk", edited.record.summary.title);
    try testing.expect(!edited.current);

    const racy = (try loadRecord(project, id, updated, Io.Timestamp.now(io, .real), .{ .stamp = null, .revision = "old", .text = row.text }, &buffer)).?;
    try testing.expect(racy.stamp == null);
    try testing.expectEqualStrings("Edited on disk", racy.record.summary.title);
}

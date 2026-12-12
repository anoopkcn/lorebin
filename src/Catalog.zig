//! A snapshot of local records in ID order, shared by task and retrieval commands.
const Catalog = @This();
const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const Record = @import("Record.zig");
const Project = @import("Project.zig");
const Str = []const u8;

arena: mem.Allocator,
records: std.StringArrayHashMapUnmanaged(Record) = .empty,

/// Reads only regular records, skipping symlinks and directories with no published file.
/// Opening files dominates the cost, so the reads are spread across CPUs.
pub fn load(project: Project) !Catalog {
    var catalog: Catalog = .{ .arena = project.arena };
    const ids = try project.ids("");
    const slots = try project.arena.alloc(Slot, ids.len);
    @memset(slots, .pending);
    var loader: Loader = .{ .project = project, .ids = ids, .slots = slots };
    const tasks = @min(std.Thread.getCpuCount() catch 1, @max(1, (ids.len + records_per_task - 1) / records_per_task));
    var group: Io.Group = .init;
    // Without a free thread, the tasks that run take every record.
    for (1..tasks) |_| group.concurrent(project.io, Loader.work, .{&loader}) catch break;
    loader.work();
    try group.await(project.io);
    try catalog.records.ensureTotalCapacity(project.arena, ids.len);
    for (ids, slots) |id, slot| switch (slot) {
        .record => |record| catalog.records.putAssumeCapacityNoClobber(id, record),
        .missing => {},
        .failed => |err| return err,
        // Tasks claim IDs in order and finish every claim, so a failure precedes any unclaimed slot.
        .pending => unreachable,
    };
    return catalog;
}

/// One task per this many records, so a small project starts few threads.
const records_per_task = 64;
const ReadError = @typeInfo(@typeInfo(@TypeOf(Project.readListed)).@"fn".return_type.?).error_union.error_set;
const Slot = union(enum) { pending, missing, record: Record, failed: ReadError };

/// What the tasks that load the catalog share.
const Loader = struct {
    project: Project,
    ids: []const Str,
    /// One result per ID, written only by the task that claimed it.
    slots: []Slot,
    next: std.atomic.Value(usize) = .init(0),
    failed: std.atomic.Value(bool) = .init(false),

    fn work(loader: *Loader) void {
        var buffer: [Project.read_buffer_len]u8 = undefined;
        while (!loader.failed.load(.monotonic)) {
            const i = loader.next.fetchAdd(1, .monotonic);
            if (i >= loader.ids.len) return;
            loader.slots[i] = if (loader.project.readListed(loader.ids[i], &buffer)) |record|
                .{ .record = record }
            else |err| switch (err) {
                error.FileNotFound, error.NotDir, error.SymLinkLoop, error.IsDir => .missing,
                else => |e| blk: {
                    loader.failed.store(true, .monotonic);
                    break :blk .{ .failed = e };
                },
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

//! A snapshot of local records in ID order, shared by task and retrieval commands.
const Catalog = @This();
const std = @import("std");
const mem = std.mem;
const Record = @import("Record.zig");
const Project = @import("Project.zig");
const Str = []const u8;

arena: mem.Allocator,
records: std.StringArrayHashMapUnmanaged(Record) = .empty,

/// Reads only regular records, skipping symlinks and directories with no published file.
pub fn load(project: Project) !Catalog {
    var catalog: Catalog = .{ .arena = project.arena };
    const all = try project.ids("");
    try catalog.records.ensureTotalCapacity(project.arena, all.len);
    for (all) |id| {
        const record = project.read(id) catch |err| switch (err) {
            error.FileNotFound, error.NotDir, error.SymLinkLoop, error.IsDir => continue,
            else => return err,
        };
        catalog.records.putAssumeCapacityNoClobber(id, record);
    }
    return catalog;
}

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

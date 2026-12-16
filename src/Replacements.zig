const Replacements = @This();
const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Catalog = @import("Catalog.zig");
const Record = @import("Record.zig");
const Str = []const u8;
const Ids = std.StringArrayHashMapUnmanaged(void);

by_predecessor: std.StringHashMapUnmanaged(Ids) = .empty,
conflicts: std.StringHashMapUnmanaged(Str) = .empty,

pub fn annotate(result: Replacements, s: Record.Summary) Record.Summary {
    if (s.type != .decision) return s;
    return s.withConflict(result.conflicts.get(s.id));
}

pub fn forId(replacements: Replacements, id: Str) []const Str {
    const ids = replacements.by_predecessor.get(id) orelse return &.{};
    return ids.keys();
}

pub const Graph = struct {
    earlier: std.StringArrayHashMapUnmanaged(std.ArrayList(Str)) = .empty,
    replaced: std.StringHashMapUnmanaged(Record.Kind) = .empty,

    pub fn add(g: *Graph, arena: mem.Allocator, newer: Str, older: Str, kind: Record.Kind) !void {
        if (mem.eql(u8, newer, older)) return;
        const entry = try g.earlier.getOrPut(arena, newer);
        if (!entry.found_existing) entry.value_ptr.* = .empty;
        try entry.value_ptr.append(arena, older);
        try g.replaced.put(arena, older, kind);
    }

    pub fn resolve(g: Graph, arena: mem.Allocator) !Replacements {
        var result: Replacements = .{};
        var pending: std.ArrayList(Str) = .empty;
        for (g.earlier.keys()) |current| {
            if (g.replaced.contains(current)) continue;
            try pending.append(arena, current);
            while (pending.pop()) |id| {
                const earlier = g.earlier.get(id) orelse continue;
                for (earlier.items) |older| {
                    const successors = (try result.by_predecessor.getOrPutValue(arena, older, .empty)).value_ptr;
                    if ((try successors.getOrPut(arena, current)).found_existing) continue;
                    try pending.append(arena, older);
                    if (successors.count() < 2 or g.replaced.get(older) != .decision) continue;
                    const first = successors.keys()[0];
                    _ = try result.conflicts.getOrPutValue(arena, first, current);
                    _ = try result.conflicts.getOrPutValue(arena, current, first);
                }
            }
        }
        return result;
    }
};

pub fn fromCatalog(catalog: Catalog) !Replacements {
    var graph: Graph = .{};
    for (catalog.records.values()) |record| {
        const newer = record.summary;
        if (newer.type == .task or Record.isUnapproved(newer.status)) continue;
        for (record.links) |link| {
            if (link.kind != .SUPERSEDES) continue;
            const older = catalog.records.get(link.target) orelse continue;
            if (newer.type == older.summary.type) try graph.add(catalog.arena, newer.id, link.target, newer.type);
        }
    }
    return graph.resolve(catalog.arena);
}

pub fn read(db: *sql.sqlite3, arena: mem.Allocator) !Replacements {
    const stmt = try sqlite.prepare(db,
        \\SELECT r.id, l.target, r.status, r.kind FROM links l
        \\JOIN records r ON r.doc = l.doc JOIN records old ON old.id = l.target
        \\WHERE l.kind = 'SUPERSEDES' AND r.kind != 'task' AND r.kind = old.kind
        \\ORDER BY r.id, l.position
    );
    defer _ = sql.sqlite3_finalize(stmt);
    var graph: Graph = .{};
    while (try sqlite.step(stmt)) {
        if (Record.isUnapproved(try sqlite.optionalColumn(stmt, 2))) continue;
        const kind = std.meta.stringToEnum(Record.Kind, try sqlite.column(stmt, 3)) orelse return error.CorruptIndex;
        try graph.add(arena, try sqlite.copyColumn(arena, stmt, 0), try sqlite.copyColumn(arena, stmt, 1), kind);
    }
    return graph.resolve(arena);
}

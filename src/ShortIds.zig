const ShortIds = @This();
const std = @import("std");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const sync = @import("sync.zig");
const Project = @import("Project.zig");
const Registry = @import("Registry.zig");
const Str = []const u8;

blocked: std.StringHashMapUnmanaged(void) = .empty,

pub fn load(project: Project, registry: ?Registry) !ShortIds {
    var ids = try sync.query(ShortIds, project, records, .{project.arena});
    if (registry) |r| if (project.id) |id| {
        const stmt = try sqlite.prepare(r.db,
            \\SELECT id, slug FROM suggestions
            \\LEFT JOIN suggestion_metadata ON suggestion = id AND project = ?1
            \\WHERE sender = ?1 OR recipient = ?1 ORDER BY id
        );
        defer _ = sql.sqlite3_finalize(stmt);
        try sqlite.bind(stmt, 1, id);
        try ids.collect(project.arena, stmt, Project.suggestion_id_len);
    };
    return ids;
}

fn records(db: *sql.sqlite3, arena: std.mem.Allocator) !ShortIds {
    const stmt = try sqlite.prepare(db, "SELECT id, slug FROM records ORDER BY id");
    defer _ = sql.sqlite3_finalize(stmt);
    var ids: ShortIds = .{};
    try ids.collect(arena, stmt, Project.id_len);
    return ids;
}

fn collect(ids: *ShortIds, arena: std.mem.Allocator, stmt: *sql.sqlite3_stmt, comptime width: usize) !void {
    var previous: [width]u8 = @splat(0);
    while (try sqlite.step(stmt)) {
        const id = try sqlite.column(stmt, 0);
        if (id.len != width) return error.CorruptIndex;
        const shared = std.mem.findDiff(u8, &previous, id) orelse return error.CorruptIndex;
        if (shared >= minimum(width)) {
            const prefix = try arena.dupe(u8, id[0..shared]);
            for (minimum(width)..shared + 1) |n| try ids.blocked.put(arena, prefix[0..n], {});
        }
        @memcpy(&previous, id);
        if (try sqlite.copyOptionalColumn(arena, stmt, 1)) |slug| try ids.blocked.put(arena, slug, {});
    }
}

fn minimum(width: usize) usize {
    return if (width == Project.suggestion_id_len) "s-".len + 4 else 4;
}

pub fn shorten(ids: ShortIds, id: Str) Str {
    var n = minimum(id.len);
    while (n < id.len and ids.blocked.contains(id[0..n])) n += 1;
    return id[0..@min(n, id.len)];
}

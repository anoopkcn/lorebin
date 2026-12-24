const ShortIds = @This();
const std = @import("std");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const sync = @import("../search/sync.zig");
const Project = @import("Project.zig");
const Registry = @import("Registry.zig");
const Str = []const u8;

blocked: std.StringHashMapUnmanaged(void) = .empty,

pub fn load(project: Project, registry: ?Registry, displayed: ?[]const Str) !ShortIds {
    var ids: ShortIds = .{};
    try ids.includeProject(project, registry, displayed);
    return ids;
}

pub fn includeProject(ids: *ShortIds, project: Project, registry: ?Registry, displayed: ?[]const Str) !void {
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
    try sync.query(void, project, records, .{ ids, project.arena, displayed });
}

pub fn includeDrafts(ids: *ShortIds, state: @import("State.zig")) !void {
    const stmt = try state.prepare("SELECT id,NULL FROM drafts ORDER BY id", .{});
    defer _ = sql.sqlite3_finalize(stmt);
    try ids.collect(state.project.arena, stmt, Project.suggestion_id_len);
}

pub fn includeSuggestions(ids: *ShortIds, state: @import("State.zig"), author: ?Str) !void {
    const stmt = try state.prepare("SELECT id,NULL FROM proposals WHERE ?1 IS NULL OR actor=?1 ORDER BY id", .{author});
    defer _ = sql.sqlite3_finalize(stmt);
    try ids.collect(state.project.arena, stmt, Project.suggestion_id_len);
}

fn records(db: *sql.sqlite3, ids: *ShortIds, arena: std.mem.Allocator, displayed: ?[]const Str) !void {
    if (displayed) |keys| {
        if (try sqlite.hasIndex(db, "records_slug")) return ids.checkPrefixes(db, arena, keys);
    }
    const stmt = try sqlite.prepare(db, "SELECT id, slug FROM records ORDER BY id");
    defer _ = sql.sqlite3_finalize(stmt);
    try ids.collect(arena, stmt, Project.id_len);
}

fn checkPrefixes(ids: *ShortIds, db: *sql.sqlite3, arena: std.mem.Allocator, keys: []const Str) !void {
    const stmt = try sqlite.prepare(db,
        \\SELECT 1 WHERE EXISTS (SELECT 1 FROM records WHERE slug = ?1)
        \\OR EXISTS (SELECT 1 FROM records WHERE id >= ?1 AND id < ?1 || char(127) AND id != ?2)
    );
    defer _ = sql.sqlite3_finalize(stmt);
    for (keys) |id| {
        if (id.len != Project.id_len and id.len != Project.suggestion_id_len) return error.CorruptIndex;
        try sqlite.bind(stmt, 2, id);
        for (minimum(id.len)..id.len) |n| {
            const prefix = id[0..n];
            if (ids.blocked.contains(prefix)) continue;
            try sqlite.bind(stmt, 1, prefix);
            const blocked = try sqlite.step(stmt);
            try sqlite.check(sql.sqlite3_reset(stmt));
            if (!blocked) break;
            try ids.blocked.put(arena, prefix, {});
        }
    }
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

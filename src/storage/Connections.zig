const Connections = @This();
const std = @import("std");
const Project = @import("Project.zig");
const Registry = @import("Registry.zig");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Str = []const u8;

pub const uses_limit = 200;
pub const Entry = struct { project: Str, uses: ?Str = null };

enabled: []const Entry = &.{},
suggested: []const Str = &.{},

pub fn validUses(text: Str) bool {
    if (text.len == 0 or text.len > uses_limit or !std.unicode.utf8ValidateSlice(text)) return false;
    for (text) |byte| if (std.ascii.isControl(byte)) return false;
    return true;
}

pub fn load(p: Project) !Connections {
    const reg = try Registry.read(p) orelse return .{};
    defer reg.close();
    const stmt = try sqlite.prepare(reg.db, "SELECT target,uses FROM connections WHERE stamp=? AND source=? ORDER BY target");
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ try Registry.stamp(p), p.id });
    var entries: std.ArrayList(Entry) = .empty;
    while (try sqlite.step(stmt)) try entries.append(p.arena, .{
        .project = try sqlite.copyColumn(p.arena, stmt, 0),
        .uses = try sqlite.copyOptionalColumn(p.arena, stmt, 1),
    });
    return .{ .enabled = entries.items };
}

pub fn loadPeer(p: Project) !Connections {
    return load(p) catch |err| if (err == error.OutOfMemory) return err else .{};
}

pub fn targets(c: Connections, p: Project) ![]const Str {
    const ids = try p.arena.alloc(Str, c.enabled.len);
    for (c.enabled, ids) |entry, *id| id.* = entry.project;
    return ids;
}

pub fn find(c: Connections, target: Str) ?Entry {
    for (c.enabled) |entry| if (sqlite.eq(entry.project, target)) return entry;
    return null;
}

pub fn set(p: Project, target: Str, uses: ?Str, enabled: bool) !?Str {
    if (p.readOnly()) return error.ReadOnly;
    if (uses) |text| if (!validUses(text)) return error.InvalidInput;
    const reg = try Registry.forProject(p);
    defer reg.close();
    const stamp = try Registry.stamp(p);
    if (!enabled) {
        try reg.write("DELETE FROM connections WHERE stamp=? AND source=? AND target=?", .{ stamp, p.id, target });
        return null;
    }
    const stmt = try sqlite.prepare(reg.db, "INSERT INTO connections VALUES(?,?,?,?) ON CONFLICT(stamp,source,target) DO UPDATE SET uses=coalesce(excluded.uses,uses) RETURNING uses");
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ stamp, p.id, target, uses });
    if (!try sqlite.step(stmt)) return error.IndexFailed;
    const value = try sqlite.copyOptionalColumn(p.arena, stmt, 0);
    _ = try sqlite.step(stmt);
    return value;
}

test "connections are private to a checkout and project" {
    const testing = std.testing;
    var tmp: @import("../TestProject.zig") = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const a = "p-00000000024f8d3w";
    try testing.expectEqual(0, (try load(p)).enabled.len);
    try testing.expectEqualStrings("Reads the output", (try set(p, a, "Reads the output", true)).?);
    try testing.expectEqualStrings("Reads the output", (try set(p, a, null, true)).?);
    try testing.expectEqual(1, (try load(p)).enabled.len);
    var fork = p;
    fork.id = "p-h905zp1km64f8d3w";
    try testing.expectEqual(0, (try load(fork)).enabled.len);
    try testing.expectEqual(null, try set(p, a, null, false));
    try testing.expectEqual(0, (try load(p)).enabled.len);
}

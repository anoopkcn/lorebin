const Connections = @This();
const std = @import("std");
const diagnostic = @import("../model/diagnostics.zig").diagnostic;
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Record = @import("../model/Record.zig");
const Project = @import("Project.zig");
const Registry = @import("Registry.zig");
const Str = []const u8;

const file_name = "connections";
const ignore_rule = "/" ++ file_name;
const size_limit = 256 * 1024;

enabled: []const Str = &.{},
suggested: []const Str = &.{},
other: Str = "",

fn readFile(p: Project, name: Str) !?Str {
    const file = p.meta.openFile(p.io, name, .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
    defer file.close(p.io);
    var reader = file.readerStreaming(p.io, &.{});
    return try reader.interface.allocRemaining(p.arena, .limited(size_limit));
}

fn parse(p: Project, text: Str) !Connections {
    const key = try Registry.stamp(p);
    var enabled: std.StringArrayHashMapUnmanaged(void) = .empty;
    var suggested: std.StringArrayHashMapUnmanaged(void) = .empty;
    var other: std.ArrayList(u8) = .empty;
    var here = false;
    var lines = mem.splitScalar(u8, mem.trimEnd(u8, text, "\r\n"), '\n');
    while (lines.next()) |raw| {
        const line = mem.trim(u8, raw, " \t\r");
        if (mem.startsWith(u8, line, "checkout ")) {
            var values = mem.tokenizeAny(u8, line["checkout ".len..], " \t");
            const id = values.next() orelse "";
            here = mem.eql(u8, id, p.id) and Registry.sameCheckout(values.next() orelse "", key);
        } else if (line.len != 0) {
            if (!Project.isProjectId(line)) return error.InvalidRecord;
            if (!mem.eql(u8, line, p.id)) try (if (here) &enabled else &suggested).put(p.arena, line, {});
        }
        if (!here and text.len != 0) {
            try other.appendSlice(p.arena, mem.trimEnd(u8, raw, "\r"));
            try other.append(p.arena, '\n');
        }
    }
    for (enabled.keys()) |id| _ = suggested.orderedRemove(id);
    return .{ .enabled = enabled.keys(), .suggested = suggested.keys(), .other = other.items };
}

pub fn load(p: Project) !Connections {
    return parse(p, try readFile(p, file_name) orelse return .{}) catch |err| {
        if (err == error.InvalidRecord) diagnostic(.red, "Expected one project ID per line in {s}/.lorebin/{s}.", .{ p.path, file_name });
        return err;
    };
}

pub fn loadPeer(p: Project) !Connections {
    const text = readFile(p, file_name) catch |err| return if (err == error.OutOfMemory) err else .{};
    return parse(p, text orelse return .{}) catch |err| if (err == error.OutOfMemory) err else .{};
}

pub fn has(c: Connections, project: Str) bool {
    return Record.contains(c.enabled, project);
}

fn ignore(p: Project) !void {
    const text = try readFile(p, ".gitignore") orelse "";
    var lines = mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |raw| {
        const line = mem.trim(u8, raw, " \t");
        if (mem.eql(u8, line, "*") or mem.endsWith(u8, line, ignore_rule)) return;
    }
    const gap: Str = if (text.len == 0 or text[text.len - 1] == '\n') "" else "\n";
    try Project.writeAtomic(p.io, p.meta, ".gitignore", try mem.concat(p.arena, u8, &.{ text, gap, ignore_rule, "\n" }), .default_file);
}

fn lessThan(_: void, a: Str, b: Str) bool {
    return mem.lessThan(u8, a, b);
}

fn save(c: Connections, p: Project, targets: []Str) !void {
    if (try readFile(p, file_name) == null) try ignore(p);
    mem.sort(Str, targets, {}, lessThan);
    var text = std.Io.Writer.Allocating.init(p.arena);
    const w = &text.writer;
    try w.print("{s}checkout {s} {s}\n", .{ c.other, p.id, try Registry.stamp(p) });
    for (targets) |target| try w.print("{s}\n", .{target});
    try Project.writeAtomic(p.io, p.meta, file_name, text.written(), .default_file);
}

pub fn set(p: Project, target: Str, enabled: bool) !void {
    const lock = try p.lockWrite(null);
    defer lock.close(p.io);
    const current = try load(p);
    if (current.has(target) == enabled) return;
    var targets: std.ArrayList(Str) = .empty;
    for (current.enabled) |id| {
        if (!mem.eql(u8, id, target)) try targets.append(p.arena, id);
    }
    if (enabled) try targets.append(p.arena, target);
    try current.save(p, targets.items);
}

pub fn inRegistry(db: *sql.sqlite3) !bool {
    const stmt = try sqlite.prepare(db, "SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = 'connections'");
    defer _ = sql.sqlite3_finalize(stmt);
    return sqlite.step(stmt);
}

pub fn needsMove(db: *sql.sqlite3, project: Str, key: Str) !bool {
    if (!try inRegistry(db)) return false;
    const stmt = try sqlite.prepare(db, "SELECT 1 FROM connections WHERE source = ? AND stamp = ?");
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ project, key });
    return sqlite.step(stmt);
}

pub fn moveFromRegistry(r: Registry, p: Project, key: Str) !void {
    if (!try needsMove(r.db, p.id, key)) return;
    const current = try load(p);
    var targets: std.ArrayList(Str) = .empty;
    try targets.appendSlice(p.arena, current.enabled);
    var stamps: std.StringArrayHashMapUnmanaged(void) = .empty;
    {
        const stmt = try sqlite.prepare(r.db, "SELECT stamp, target FROM connections WHERE source = ?");
        defer _ = sql.sqlite3_finalize(stmt);
        try sqlite.bind(stmt, 1, p.id);
        while (try sqlite.step(stmt)) {
            const stamp = try sqlite.copyColumn(p.arena, stmt, 0);
            if (!Registry.sameCheckout(stamp, key)) continue;
            try stamps.put(p.arena, stamp, {});
            const target = try sqlite.copyColumn(p.arena, stmt, 1);
            if (mem.eql(u8, stamp, key) and !current.has(target)) try targets.append(p.arena, target);
        }
    }
    try current.save(p, targets.items);
    for (stamps.keys()) |stamp| try r.write("DELETE FROM connections WHERE source = ? AND stamp = ?", .{ p.id, stamp });
    const empty = empty: {
        const stmt = try sqlite.prepare(r.db, "SELECT 1 FROM connections LIMIT 1");
        defer _ = sql.sqlite3_finalize(stmt);
        break :empty !try sqlite.step(stmt);
    };
    if (empty) try sqlite.exec(r.db, "DROP TABLE connections");
}

test "connections belong to the checkout that wrote them" {
    const testing = std.testing;
    var tmp: @import("../TestProject.zig") = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const a = "p-00000000024f8d3w";
    const b = "p-h905zp1km64f8d3w";
    try testing.expectEqual(0, (try load(p)).enabled.len);
    try set(p, b, false);
    try testing.expectEqual(null, try readFile(p, file_name));
    try p.meta.writeFile(p.io, .{ .sub_path = ".gitignore", .data = "/cache/" });
    try set(p, b, true);
    try set(p, a, true);
    try testing.expectEqualStrings("/cache/\n/connections\n", (try readFile(p, ".gitignore")).?);
    const text = (try readFile(p, file_name)).?;
    const saved = try load(p);
    try testing.expectEqual(2, saved.enabled.len);
    try testing.expectEqualStrings(a, saved.enabled[0]);
    try testing.expectEqual(0, saved.suggested.len);

    const foreign = try mem.replaceOwned(u8, p.arena, text, p.id, "p-7k3mx9q2v8d4t6wz");
    try p.meta.writeFile(p.io, .{ .sub_path = file_name, .data = foreign });
    const copied = try load(p);
    try testing.expect(copied.enabled.len == 0 and copied.suggested.len == 2);
    try set(p, a, true);
    try testing.expect(mem.startsWith(u8, (try readFile(p, file_name)).?, foreign));
    const joined = try load(p);
    try testing.expect(joined.enabled.len == 1 and joined.suggested.len == 1);
    try testing.expectEqualStrings(b, joined.suggested[0]);

    const bad = "not-a-project\n";
    try p.meta.writeFile(p.io, .{ .sub_path = file_name, .data = bad });
    try testing.expectError(error.InvalidRecord, parse(p, bad));
    try testing.expectEqual(0, (try loadPeer(p)).enabled.len);
}

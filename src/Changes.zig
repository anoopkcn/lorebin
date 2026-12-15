const Changes = @This();
const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Catalog = @import("Catalog.zig");
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Str = []const u8;

const Previous = struct { doc: i64, i: usize, revision: Str, stamp: ?Str };
const Restamp = struct { doc: i64, stamp: ?Str };
pub const Entry = struct { record: *const Record, stamp: ?Str = null };
pub const Summary = struct { added: usize = 0, updated: usize = 0, removed: usize = 0 };

remove: []const i64 = &.{},
restamp: []const Restamp = &.{},
put: []const Entry = &.{},
summary: Summary = .{},

fn fromEntries(remove: []const i64, restamp: []const Restamp, put: []const Entry, updated: usize) Changes {
    return .{
        .remove = remove,
        .restamp = restamp,
        .put = put,
        .summary = .{ .added = put.len - updated, .updated = updated, .removed = remove.len - updated },
    };
}

pub fn targeted(db: *sql.sqlite3, project: Project, ids: []const Str) !Changes {
    const arena = project.arena;
    const row = try sqlite.prepare(db, "SELECT doc, revision FROM records WHERE id = ?");
    defer _ = sql.sqlite3_finalize(row);
    var remove: std.ArrayList(i64) = .empty;
    var put: std.ArrayList(Entry) = .empty;
    var updated: usize = 0;
    for (ids) |id| {
        const current = if (try project.hasRecord(id)) try project.read(id) else null;
        try sqlite.bind(row, 1, id);
        const doc = if (try sqlite.step(row)) sql.sqlite3_column_int64(row, 0) else null;
        const unchanged = doc != null and current != null and mem.eql(u8, current.?.summary.revision, try sqlite.column(row, 1));
        try sqlite.check(sql.sqlite3_reset(row));
        if (unchanged) continue;

        if (doc) |key| try remove.append(arena, key);
        if (current) |value| {
            const record = try arena.create(Record);
            record.* = value;
            try put.append(arena, .{ .record = record });
            if (doc != null) updated += 1;
        }
    }
    return fromEntries(remove.items, &.{}, put.items, updated);
}

pub fn detect(db: *sql.sqlite3, loader: *Catalog.Loader) !Changes {
    const arena = loader.project.arena;
    const ids = loader.ids;
    const current = try arena.alloc(bool, ids.len);
    @memset(current, false);
    var remaining = ids.len;
    var pending: std.ArrayList(Previous) = .empty;
    var remove: std.ArrayList(i64) = .empty;
    var restamp: std.ArrayList(Restamp) = .empty;
    var updated: usize = 0;
    const rows = try sqlite.prepare(db, "SELECT doc, id, revision, stamp FROM records");
    defer _ = sql.sqlite3_finalize(rows);
    var cursor: usize = 0;
    while (try sqlite.step(rows)) {
        const doc = sql.sqlite3_column_int64(rows, 0);
        const id = try sqlite.column(rows, 1);
        const i = Catalog.lookup(ids, id, &cursor) orelse {
            try remove.append(arena, doc);
            continue;
        };
        const stored = try sqlite.optionalColumn(rows, 3);
        if (stored != null and loader.matches(i, stored.?)) {
            current[i] = true;
            remaining -= 1;
        } else {
            try pending.append(arena, .{
                .doc = doc,
                .i = i,
                .revision = try sqlite.copyColumn(arena, rows, 2),
                .stamp = if (stored) |v| try arena.dupe(u8, v) else null,
            });
        }
    }
    if (remaining == 0) return fromEntries(remove.items, &.{}, &.{}, 0);

    try loader.loadRemaining(current, remaining);
    for (pending.items) |row| {
        const item = loader.loaded(row.i);
        if (item == null or !mem.eql(u8, item.?.revision, row.revision)) {
            try remove.append(arena, row.doc);
            if (item != null) updated += 1;
            continue;
        }
        current[row.i] = true;
        remaining -= 1;
        if (!Catalog.sameStamp(row.stamp, item.?.stamp))
            try restamp.append(arena, .{ .doc = row.doc, .stamp = item.?.stamp });
    }
    var put: std.ArrayList(Entry) = try .initCapacity(arena, remaining);
    if (remaining != 0) for (current, 0..) |indexed, i| {
        if (indexed) continue;
        const item = loader.loaded(i) orelse continue;
        item.record = try Record.parse(arena, ids[i], item.text, item.revision);
        put.appendAssumeCapacity(.{ .record = &item.record.?, .stamp = item.stamp });
    };
    return fromEntries(remove.items, restamp.items, put.items, updated);
}

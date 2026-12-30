const std = @import("std");
const State = @import("State.zig");
const Record = @import("../model/Record.zig");
const Command = @import("../engine/Command.zig");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Str = []const u8;

pub const Publication = union(enum) {
    create: Str,
    update: Command.Update,
    suggest: Str,

    pub fn mutation(publication: Publication) Command.Mutation {
        return switch (publication) {
            .create => |text| .{ .create = .{ .text = text } },
            .suggest => |text| .{ .suggest = .{ .text = text } },
            .update => |change| .{ .update = change },
        };
    }
};

pub const Saved = struct { id: Str, base: ?Str, target: ?Str };

pub const Draft = struct {
    id: Str,
    title: Str,
    kind: Record.Kind,
    target: ?Str,
    base: ?Str,
    body: ?Str,
};

pub const Data = struct {
    item: Draft,
    record: Record,
    request: Str,

    pub fn publication(data: Data, suggest: bool) !Publication {
        const text = data.item.body orelse return error.InvalidInput;
        if (data.item.target) |target| {
            if (suggest) return error.InvalidInput;
            const base = Command.revision(data.item.base) orelse return error.StaleRevision;
            return .{ .update = .{ .id = target, .text = text, .revision = base } };
        }
        return if (suggest) .{ .suggest = text } else .{ .create = text };
    }
};

pub fn save(s: State, publication: Publication) !Saved {
    const id = try s.id("d-");
    const text = switch (publication) {
        .update => |change| change.text,
        .suggest, .create => |body| body,
    };
    const saved: Saved = switch (publication) {
        .update => |change| .{ .id = id, .base = change.revision.bytes, .target = change.id },
        .suggest, .create => .{ .id = id, .base = null, .target = null },
    };
    try s.write("INSERT INTO drafts(id,body,base,target,request) VALUES(?,?,?,?,?)", .{ id, text, saved.base, saved.target, try s.id("submit-") });
    return saved;
}

pub fn resolve(s: State, prefix: Str) !?Str {
    const q = try s.prepare("SELECT id FROM drafts WHERE substr(id,1,length(?1))=?1 LIMIT 2", .{prefix});
    defer _ = sql.sqlite3_finalize(q);
    if (!try sqlite.step(q)) return null;
    const id = try sqlite.copyColumn(s.project.arena, q, 0);
    if (try sqlite.step(q)) return error.Ambiguous;
    return id;
}

const columns = "SELECT id,body,base,target,request FROM drafts";

fn read(s: State, q: *sql.sqlite3_stmt, full: bool) !Data {
    const arena = s.project.arena;
    const key = try sqlite.copyColumn(arena, q, 0);
    const body = try sqlite.copyColumn(arena, q, 1);
    const rec = try Record.parse(arena, key, body, null);
    return .{
        .record = rec,
        .request = try sqlite.copyColumn(arena, q, 4),
        .item = .{
            .id = key,
            .title = rec.summary.title,
            .kind = rec.summary.type,
            .base = try sqlite.copyOptionalColumn(arena, q, 2),
            .target = try sqlite.copyOptionalColumn(arena, q, 3),
            .body = if (full) body else null,
        },
    };
}

pub fn load(s: State, id: Str) !Data {
    const q = try s.prepare(columns ++ " WHERE id=?", .{id});
    defer _ = sql.sqlite3_finalize(q);
    if (!try sqlite.step(q)) return error.MissingRecord;
    return read(s, q, true);
}

pub fn list(s: State, limit: ?usize) ![]const Draft {
    var items: std.ArrayList(Draft) = .empty;
    const q = try s.prepare(columns ++ " ORDER BY rowid", .{});
    defer _ = sql.sqlite3_finalize(q);
    while (items.items.len != limit and try sqlite.step(q)) {
        try items.append(s.project.arena, (try read(s, q, false)).item);
    }
    return items.items;
}

pub fn edit(s: State, data: Data, title: ?Str, message: ?Str) !void {
    if (title == null and message == null) return error.InvalidInput;
    var rec = data.record;
    if (title) |value| rec = try s.project.revised(rec, &.{.{ .title = value }});
    if (message) |value| rec = try s.project.revised(rec, &.{.{ .append = .{ .section = "Notes", .text = value } }});
    const before = sql.sqlite3_total_changes64(s.db);
    try s.write("UPDATE drafts SET body=?, request=? WHERE id=? AND request=?", .{ rec.text, try s.id("submit-"), data.item.id, data.request });
    if (sql.sqlite3_total_changes64(s.db) == before) return error.StaleRevision;
}

pub fn remove(s: State, data: Data) !void {
    const before = sql.sqlite3_total_changes64(s.db);
    try s.write("DELETE FROM drafts WHERE id=? AND request=?", .{ data.item.id, data.request });
    if (sql.sqlite3_total_changes64(s.db) == before) return error.StaleRevision;
}

pub const Proposals = @import("Proposals.zig");

test "draft retries use the saved request and cannot acknowledge a later edit" {
    const testing = std.testing;
    var tmp: @import("../TestProject.zig") = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const s = try State.open(p);
    defer s.close();
    const text = try Record.render(p.arena, p.io, "Draft", .task, "");
    const draft = try save(s, .{ .update = .{ .id = "original", .revision = .init("base"), .text = text } });
    const first = try load(s, draft.id);
    const retry = try load(s, draft.id);
    try testing.expectEqualStrings(first.request, retry.request);
    try testing.expectEqualStrings("base", (try retry.publication(false)).update.revision.bytes);
    try testing.expectError(error.InvalidInput, retry.publication(true));
    try edit(s, first, "Changed", null);
    const changed = try load(s, draft.id);
    try testing.expect(!std.mem.eql(u8, first.request, changed.request));
    try testing.expectError(error.StaleRevision, remove(s, retry));
    try testing.expectEqualStrings("Changed", (try list(s, null))[0].title);
    try remove(s, changed);
    try testing.expectError(error.MissingRecord, load(s, draft.id));
}

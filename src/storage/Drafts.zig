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
    try s.write("INSERT INTO drafts VALUES(?,?,?,?,?)", .{ id, text, saved.base, saved.target, try s.id("submit-") });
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
    try s.write("UPDATE drafts SET body=?, request=? WHERE id=? AND request=?", .{ rec.text, try s.id("submit-"), data.item.id, data.request });
    if (sql.sqlite3_changes(s.db) == 0) return error.StaleRevision;
}

pub fn remove(s: State, data: Data) !void {
    try s.write("DELETE FROM drafts WHERE id=? AND request=?", .{ data.item.id, data.request });
    if (sql.sqlite3_changes(s.db) == 0) return error.StaleRevision;
}

pub const Proposals = struct {
    const Records = @import("Records.zig");
    const Project = @import("Project.zig");
    const Writer = @import("Writer.zig");
    const Principal = @import("../engine/Eligibility.zig").Principal;
    const Reply = @import("../protocol.zig").Reply;
    const Suggestion = Reply.Suggestion;
    const Event = Reply.Event;
    const eq = sqlite.eq;

    pub fn readSuggestions(s: State, actor: Principal, r: Command.Suggestions) ![]const Suggestion {
        var rows: std.ArrayList(Suggestion) = .empty;
        const query = "SELECT id,actor,body,status,record FROM proposals ORDER BY rowid";
        const q = try s.prepare(if (r.descending) query ++ " DESC" else query, .{});
        defer _ = sql.sqlite3_finalize(q);
        const p = s.project;
        while (try sqlite.step(q)) {
            const id = try sqlite.copyColumn(p.arena, q, 0);
            const author = try sqlite.copyColumn(p.arena, q, 1);
            const status = try sqlite.copyColumn(p.arena, q, 3);
            const box: Record.model.SuggestionState.Box = if (eq(author, actor.name)) .outbox else .inbox;
            if (actor.role == .worker and box == .inbox) continue;
            if (r.box != null and r.box != box) continue;
            if (r.status) |state| {
                if (!eq(state, status)) continue;
            } else if (!r.all and !eq(status, "pending") and r.id == null) continue;
            if (r.id) |key| {
                if (std.mem.startsWith(u8, key, "s-") and Project.isIdPrefix(key[2..])) {
                    if (!std.mem.startsWith(u8, id, key)) continue;
                } else if (!eq(key, id)) continue;
            }
            const body = try sqlite.copyColumn(p.arena, q, 2);
            const rec = try Record.parse(p.arena, "", body, null);
            if (r.kind) |kind| if (kind != rec.summary.type) continue;
            if (r.tag) |tag| if (!Record.contains(rec.tags, tag)) continue;
            if (r.file) |file| if (!Record.contains(rec.files, file)) continue;
            try rows.append(p.arena, .{ .id = id, .actor = author, .status = status, .title = rec.summary.title, .kind = rec.summary.type, .record = try sqlite.copyOptionalColumn(p.arena, q, 4), .body = if (r.id != null) body else null });
            if (rows.items.len >= (r.limit orelse std.math.maxInt(usize))) break;
        }
        return rows.items;
    }

    fn logEvent(s: State, actor: Principal, id: Str, name: Str, message: ?Str, section: ?Str) !void {
        try s.write("INSERT INTO events VALUES(?,?,?,?,?,?)", .{ id, actor.name, name, message, section, s.now() });
    }

    pub fn submit(s: State, actor: Principal, body: Str) !Reply {
        const p = s.project;
        const rec = try Record.parse(p.arena, "", body, null);
        if (rec.actions.len != 0) return error.InvalidInput;
        try p.validateLinks(rec);
        const id = try s.id("s-");
        try logEvent(s, actor, id, "suggest", null, null);
        try s.write("INSERT INTO proposals VALUES(?,?,?,'pending',NULL,NULL)", .{ id, actor.name, body });
        return .{ .id = id };
    }

    fn find(s: State, actor: Principal, ref: Str) ![]const Suggestion {
        const items = try readSuggestions(s, actor, .{ .id = ref, .limit = 2 });
        if (items.len > 1) return error.Ambiguous;
        if (items.len == 0) return error.NoSuggestion;
        return items;
    }

    pub fn events(s: State, actor: Principal, ref: Str) !Reply {
        const p = s.project;
        const items = try find(s, actor, ref);
        const item = items[0];
        const q = try s.prepare("SELECT actor,event,message,section,created FROM events WHERE proposal=? ORDER BY rowid", .{item.id});
        defer _ = sql.sqlite3_finalize(q);
        var history: std.ArrayList(Event) = .empty;
        while (try sqlite.step(q)) {
            const action = try sqlite.copyColumn(p.arena, q, 1);
            if (eq(action, "review") and actor.role == .worker) continue;
            try history.append(p.arena, .{ .actor = try sqlite.copyColumn(p.arena, q, 0), .event = action, .message = try sqlite.copyOptionalColumn(p.arena, q, 2), .section = try sqlite.copyOptionalColumn(p.arena, q, 3), .created = sql.sqlite3_column_int64(q, 4) });
        }
        return .{ .id = item.id, .history = history.items, .suggestions = items };
    }

    pub const Response = enum { review, request, reply, dismiss, withdraw };

    pub fn respond(s: State, actor: Principal, ref: Str, action: Response, message: ?Str, section: ?Str) !Reply {
        const item = (try find(s, actor, ref))[0];
        if (!eq(item.status, "pending")) return error.NotPending;
        if ((action == .withdraw or action == .reply) and !eq(item.actor, actor.name)) return error.AccessDenied;
        switch (action) {
            .review, .request, .reply => if (message == null or message.?.len == 0) return error.InvalidInput,
            .withdraw, .dismiss => {
                const status: Str = if (action == .dismiss) "dismissed" else "withdrawn";
                try s.write("UPDATE proposals SET status=?,reason=? WHERE id=?", .{ status, message, item.id });
            },
        }
        try logEvent(s, actor, item.id, @tagName(action), message, section);
        return .{ .id = item.id };
    }

    pub fn accept(w: Writer, actor: Principal, ref: Str, kind: ?Record.Kind) !Reply {
        const s = w.state;
        const p = s.project;
        const item = (try find(s, actor, ref))[0];
        if (kind) |expected| if (expected != item.kind) return error.SuggestionType;
        if (eq(item.status, "accepted")) return .{ .id = item.record, .record = (try p.read(item.record.?)).summary };
        if (!eq(item.status, "pending")) return error.NotPending;
        if (try s.acceptance() == .disabled) return error.AcceptanceDisabled;
        if (item.kind == .rule and kind != .rule) return error.RuleApproval;
        const id = try Project.newId(p.arena, p.io);
        const rec = try Record.parse(p.arena, id, item.body.?, null);
        if (actor.role != .owner and try Records.changesRule(p, rec)) return error.RuleOwner;
        const body = rec.bodyOffset();
        const text = try p.arena.print("{s}- SUGGESTION: {s}\n{s}", .{ rec.text[0..body], item.id, rec.text[body..] });
        try s.write("UPDATE proposals SET status='accepted',record=? WHERE id=?", .{ id, item.id });
        const accepted = try Record.parse(p.arena, id, text, null);
        var created = try Record.Timeline.creation(p.arena, accepted, actor.name);
        try Records.bindBases(p, accepted, &created);
        try created.put(p.arena, "suggestion", item.id);
        try created.put(p.arena, "sender", item.actor);
        const saved = try accepted.withAction(p.arena, created);
        const reply = try w.stage(null, saved, .unclaimed);
        try logEvent(s, actor, item.id, "accept", null, null);
        return reply;
    }
};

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

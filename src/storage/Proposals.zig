const std = @import("std");
const Records = @import("Records.zig");
const State = @import("State.zig");
const Project = @import("Project.zig");
const Record = @import("../model/Record.zig");
const Workflow = @import("../model/Workflow.zig");
const index = @import("../search/Index.zig");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Writer = @import("Writer.zig");
const Command = @import("../engine/Command.zig");
const Principal = @import("../engine/Eligibility.zig").Principal;
const Reply = @import("../protocol/Reply.zig");
const Suggestion = Reply.Suggestion;
const Event = Reply.Event;
const Str = []const u8;

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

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
        if (r.tag) |tag| if (!index.contains(rec.tags, tag)) continue;
        if (r.file) |file| if (!index.contains(rec.files, file)) continue;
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
    if (rec.summary.type == .task and !rec.taskHasStatus("OPEN")) return error.InvalidInput;
    if (rec.actions.len != 0) return error.InvalidInput;
    try Workflow.validateWrite(null, rec);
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
    const body = @intFromPtr(rec.sections[0].text.ptr) - @intFromPtr(rec.text.ptr);
    const text = try p.arena.print("{s}- SUGGESTION: {s}\n{s}", .{ rec.text[0..body], item.id, rec.text[body..] });
    try s.write("UPDATE proposals SET status='accepted',record=? WHERE id=?", .{ id, item.id });
    const accepted = try Record.parse(p.arena, id, text, null);
    var created = try Record.Timeline.creation(p.arena, accepted, actor.name);
    try @import("Decisions.zig").bindBases(p, accepted, &created);
    try created.put(p.arena, "suggestion", item.id);
    try created.put(p.arena, "sender", item.actor);
    const saved = try accepted.withAction(p.arena, created);
    const reply = try w.stage(null, saved, .unclaimed);
    try logEvent(s, actor, item.id, "accept", null, null);
    return reply;
}

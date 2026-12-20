const std = @import("std");
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Timeline = Record.Timeline;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const sync = @import("sync.zig");
const Catalog = @import("Catalog.zig");
const Replacements = @import("Replacements.zig");
const Condition = Record.model.Condition;
const Str = []const u8;

pub const Item = struct {
    record: *const Record,
    action: Timeline.Action,
    state: Timeline.Readiness,
};

const Query = struct {
    arena: std.mem.Allocator,
    now: Str,
    context: []const Condition,
    items: std.ArrayList(Item) = .empty,
    changes_only: bool,

    fn consider(q: *Query, rec: *const Record, a: Timeline.Action, closed: bool) !void {
        const state = a.readiness(q.now, q.context, closed);
        if (!state.ready and !state.overdue) return;
        try q.items.append(q.arena, .{ .record = rec, .action = a, .state = state });
    }

    fn indexed(db: *sql.sqlite3, query: Query) ![]const Item {
        var q = query;
        const watched = "p.watch IN (SELECT json_extract(value,'$.name') FROM json_each(?1))";
        const due = "(p.watch IS NULL AND ((p.due IS NULL AND p.prerequisite IS NULL) OR t.status='CLOSED')) OR p.due<=?2";
        const base =
            \\SELECT r.id, r.revision, c.markdown, p.position, t.status='CLOSED'
            \\FROM plans p JOIN records r ON r.doc=p.doc JOIN content c ON c.doc=p.doc
            \\LEFT JOIN records t ON t.id=p.prerequisite AND t.kind='task'
            \\WHERE
        ;
        const order = " ORDER BY r.id,p.position";
        const stmt = try sqlite.prepare(db, if (q.changes_only) base ++ " " ++ watched ++ order else base ++ " " ++ watched ++ " OR " ++ due ++ order);
        defer _ = sql.sqlite3_finalize(stmt);
        try sqlite.bind(stmt, 1, try std.json.Stringify.valueAlloc(q.arena, q.context, .{}));
        if (!q.changes_only) try sqlite.bind(stmt, 2, q.now);
        var history: ?Replacements = null;
        var last: ?*const Record = null;
        while (try sqlite.step(stmt)) {
            if (history == null) history = try Replacements.readLinks(db, q.arena);
            const id = try sqlite.column(stmt, 0);
            if (history.?.forId(id).len != 0) continue;
            if (last == null or !std.mem.eql(u8, last.?.summary.id, id)) {
                const rec = try q.arena.create(Record);
                rec.* = try Record.parse(q.arena, try q.arena.dupe(u8, id), try sqlite.copyColumn(q.arena, stmt, 2), try sqlite.copyColumn(q.arena, stmt, 1));
                last = rec;
            }
            const i = std.math.cast(usize, sql.sqlite3_column_int64(stmt, 3)) orelse return error.CorruptIndex;
            if (i >= last.?.actions.len) return error.CorruptIndex;
            try q.consider(last.?, last.?.actions[i], sql.sqlite3_column_int(stmt, 4) != 0);
        }
        return q.items.items;
    }
};

pub fn select(p: Project, conditions: []const Condition) ![]const Item {
    return load(p, conditions, false);
}

fn load(p: Project, conditions: []const Condition, changes_only: bool) ![]const Item {
    var q = Query{ .arena = p.arena, .now = try Record.timestamp(p.arena, p.io), .context = conditions, .changes_only = changes_only };
    return sync.query([]const Item, p, Query.indexed, .{q}) catch |err| {
        if (!sync.canFallback(err)) return err;
        const catalog = try Catalog.load(p);
        const history = try Replacements.fromCatalog(catalog);
        for (catalog.records.values()) |rec| {
            if (history.forId(rec.summary.id).len != 0) continue;
            for (rec.actions) |a| {
                if (a.period() != .future or !std.mem.eql(u8, a.revision, try rec.contentRevision(p.arena))) continue;
                var closed = false;
                if (a.trigger) |trigger| if (trigger == .closed) {
                    if (catalog.records.get(trigger.closed)) |task| closed = task.taskHasStatus("CLOSED");
                };
                try q.consider(rec, a, closed);
            }
        }
        return q.items.items;
    };
}

pub const Notice = struct {
    id: Str,
    action_id: Str,
    action: Str,
    title: Str,
    reason: Str,

    pub fn print(n: Notice, arena: std.mem.Allocator, list: *@import("List.zig")) !void {
        try list.field("Check", try arena.print("{s}  {s} · {s} · {s} · {s}", .{ n.id, n.title, n.action, n.reason, n.action_id }));
    }
};

pub fn notices(p: Project, conditions: []const Condition, subject: ?Str, file: ?Str, limit: usize) ![]const Notice {
    if (conditions.len == 0 or limit == 0) return &.{};
    var result: std.ArrayList(Notice) = .empty;
    for (try load(p, conditions, true)) |item| {
        if (!item.state.ready or item.state.current == null) continue;
        const rec = item.record;
        if (subject) |name| if (!Record.model.within(rec.subject orelse "", name)) continue;
        if (file) |path| if (!@import("index.zig").contains(rec.files, path)) continue;
        try result.append(p.arena, .{
            .id = rec.summary.id,
            .action_id = item.action.id,
            .action = item.action.action,
            .title = rec.summary.title,
            .reason = try item.state.reason(p.arena, item.action),
        });
        if (result.items.len >= limit) break;
    }
    return result.items;
}

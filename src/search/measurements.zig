const std = @import("std");
const Project = @import("../storage/Project.zig");
const Record = @import("../model/Record.zig");
const model = Record.model;
const index = @import("Index.zig");
const ReplacementRows = @import("ReplacementRows.zig");
const sqlite = @import("../storage/sqlite.zig");
const sql = @import("sqlite");
const Str = []const u8;

pub const Query = struct {
    subject: Str,
    producer: Str,
    run: Str,
    metric: Str,
    event: ?Str,
    from: ?Str,
    to: ?Str,
    conditions: []const model.Condition,
};

const Source = struct { id: Str, revision: Str, event: Str, value: f64, unit: ?Str };
const Status = enum { unknown, conflict, resolved };
const Point = struct {
    value: ?f64 = null,
    unit: ?Str = null,
    conflict: bool = false,
    missing: bool = false,
    fn add(point: *Point, item: Source, duration: bool) void {
        var v = item.value;
        if (duration) {
            if (eq(item.unit orelse "", "utc_s")) v *= 1000 else if (!eq(item.unit orelse "", "utc_ms")) {
                point.missing = true;
                return;
            }
            if (@abs(v) > 9007199254740991 or @trunc(v) != v) {
                point.missing = true;
                return;
            }
        }
        if (point.value) |known| {
            if (!duration and !eq(item.unit orelse "", point.unit orelse "")) point.missing = true else if (v != known) point.conflict = true;
        } else {
            point.value = v;
            point.unit = item.unit;
        }
    }
};

pub const Result = struct {
    project: ?Str,
    query: Query,
    sources: []const Source,
    status: Status = .unknown,
    value: ?f64 = null,
    unit: ?Str = null,
};

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

fn candidates(p: Project, q: Query) ![]const Str {
    const db = try index.openSnapshot(p);
    defer _ = sql.sqlite3_close(db);
    const replacements = try ReplacementRows.readLinks(db, p.arena);
    const stmt = try sqlite.prepare(db,
        \\SELECT r.id FROM properties AS a JOIN properties AS b USING(doc) JOIN records AS r USING(doc)
        \\WHERE a.name='PRODUCER' AND a.value=? AND b.name='RUN' AND b.value=? AND r.subject=?
        \\ORDER BY r.id
    );
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ q.producer, q.run, q.subject });
    var ids: std.ArrayList(Str) = .empty;
    while (try sqlite.step(stmt)) {
        const id = try sqlite.column(stmt, 0);
        if (replacements.isLatest(id)) try ids.append(p.arena, try p.arena.dupe(u8, id));
    }
    return ids.items;
}

pub fn read(p: Project, q: Query) !Result {
    const duration = q.event == null;
    if (duration and (q.from == null or q.to == null or eq(q.from.?, q.to.?)) or !duration and (q.from != null or q.to != null)) return error.InvalidInput;
    const ids = candidates(p, q) catch blk: {
        var all: std.ArrayList(Str) = .empty;
        for (try index.list(p, .{ .kind = .note, .current_only = true })) |item| try all.append(p.arena, item.id);
        break :blk all.items;
    };
    var points = [_]Point{ .{}, .{} };
    var sources: std.ArrayList(Source) = .empty;
    var conditions: ?[]const model.Condition = null;
    var ambiguous = false;
    for (ids) |id| {
        const rec = try p.read(id);
        if (rec.summary.type != .note or rec.summary.disposition != null or !eq(rec.subject orelse "", q.subject) or model.compare(q.conditions, rec.conditions) != .matches) continue;
        const obs = rec.content.execution;
        if (!eq(obs.run orelse "", q.run) or !eq(obs.producer orelse "", q.producer)) continue;
        const event = obs.event orelse continue;
        const slot: usize = if (eq(event, q.event orelse q.from.?)) 0 else if (duration and eq(event, q.to.?)) 1 else continue;
        const entry = rec.content.data.value.object.get(q.metric) orelse continue;
        const m = model.Data.metric(q.metric, entry) orelse continue;
        if (conditions) |previous| {
            if (previous.len != rec.conditions.len or model.compare(previous, rec.conditions) != .matches) ambiguous = true;
        } else conditions = rec.conditions;
        const source = Source{ .id = id, .revision = rec.summary.revision, .event = event, .value = m.value, .unit = m.unit };
        try sources.append(p.arena, source);
        points[slot].add(source, duration);
    }
    var result = Result{ .query = q, .sources = sources.items, .project = p.id };
    if (ambiguous) return result;
    if (points[0].conflict or points[1].conflict) {
        result.status = .conflict;
        return result;
    }
    if (points[0].missing or points[1].missing) return result;
    const first = points[0].value orelse return result;
    if (duration) {
        const last = points[1].value orelse return result;
        if (last < first or last - first > 9007199254740991) return result;
        result.value = (last - first) / 1000;
        result.unit = "s";
    } else {
        result.value = first;
        result.unit = points[0].unit;
    }
    result.status = .resolved;
    return result;
}

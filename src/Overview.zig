const Overview = @This();
const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const api = @import("coordination.zig");
const index = @import("index.zig");
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Suggestion = @import("Suggestion.zig");
const Registry = @import("Registry.zig");
const Session = @import("Session.zig");
const State = @import("State.zig");
const Output = @import("Output.zig");
const terminal = @import("terminal.zig");
const ShortIds = @import("ShortIds.zig");
const Str = []const u8;

const Row = struct {
    id: Str,
    short_id: ?Str = null,
    title: Str,
    slug: ?Str = null,
    type: Record.Kind,
    timestamp: ?Str,
    status: ?Str = null,
    actor: ?Str = null,
    direction: ?enum { received, sent } = null,

    fn key(row: Row, tty: bool) Str {
        return if (tty) row.short_id orelse row.id else row.id;
    }

    fn newer(_: void, a: Row, b: Row) bool {
        return mem.order(u8, a.timestamp orelse "", b.timestamp orelse "") == .gt;
    }

    fn label(row: Row, arena: mem.Allocator) !Str {
        if (row.direction) |direction| {
            if (mem.eql(u8, row.status.?, "pending")) return @tagName(direction);
            return arena.print("{t} {s}", .{ direction, row.status.? });
        }
        if (row.status) |status| {
            if (row.type == .work) return status;
            return arena.print("{t} {s}", .{ row.type, status });
        }
        return @tagName(row.type);
    }
};

const Rows = std.ArrayList(Row);
const default_records: usize = 5;
const sections = .{ "work", "proposals", "drafts", "records" };

items: struct {
    work: []const Row = &.{},
    proposals: []const Row = &.{},
    drafts: []const Row = &.{},
    records: []const Row = &.{},
    counts: struct { work: usize = 0, proposals: usize = 0, drafts: usize = 0, records: usize = 0 } = .{},
} = .{},
summary: ?struct {
    records: Record.Counts = .initFill(0),
    boxes: ?Suggestion.Counts = null,
} = null,

fn limited(rows: Rows, r: api.Request) []Row {
    return rows.items[0..@min(rows.items.len, r.limit orelse rows.items.len)];
}

fn abbreviate(ids: *ShortIds, project: Project, reg: ?Registry, groups: []const []Row) void {
    var keys: [64]Str = undefined;
    var n: usize = 0;
    for (groups) |group| {
        for (group) |row| {
            if (n < keys.len) keys[n] = row.id;
            n += 1;
        }
    }
    if (n == 0) return;
    ids.includeProject(project, reg, if (n <= keys.len) keys[0..n] else null) catch return;
    for (groups) |group| {
        for (group) |*row| row.short_id = ids.shorten(row.id);
    }
}

pub fn load(s: State, registry: ?Registry, actor: api.Principal, r: api.Request) !Overview {
    const p = s.project;
    var overview: Overview = .{};
    if (!r.all and r.kind == null) overview.summary = .{};
    const result = &overview.items;
    var states: index.ListStates = .empty;
    const items = try index.list(p, .{
        .kind = r.kind,
        .work_status = if (r.all) null else "OPEN",
        .current_only = !r.all,
        .descending = true,
        .sort_by = if (r.updated) .updated else .created,
        .states = &states,
    });
    const attempts = try api.activeAttempts(s, false);
    const record_limit = r.limit orelse if (overview.summary != null) default_records else null;
    var work: Rows = .empty;
    var records: Rows = .empty;
    for (items) |rec| {
        if (overview.summary) |*summary| summary.records.getPtr(rec.type).* += 1;
        const is_work = rec.type == .work;
        const count = if (is_work) &result.counts.work else &result.counts.records;
        count.* += 1;
        if (if (is_work) r.limit else record_limit) |limit| if (count.* > limit) continue;
        var row: Row = .{
            .id = rec.id,
            .title = rec.title,
            .slug = rec.slug,
            .type = rec.type,
            .timestamp = if (r.updated) rec.updated else rec.created,
        };
        if (states.get(rec.id)) |state| row.status = @tagName(state);
        if (is_work) {
            if (mem.eql(u8, rec.status.?, "CLOSED")) {
                row.status = "closed";
            } else if (attempts.get(rec.id) orelse null) |attempt| {
                row.status = "claimed";
                row.actor = attempt.actor;
            } else if (row.status == null) row.status = "ready";
            try work.append(p.arena, row);
        } else {
            if (rec.conflicts_with != null) row.status = "conflict";
            try records.append(p.arena, row);
        }
    }
    result.work = work.items;
    result.records = records.items;
    var proposals: Rows = .empty;
    const hosted = try s.setting("hosted") != null;
    const can_list_proposals = if (hosted) actor.role != .reader else registry != null and p.id != null;
    if (can_list_proposals) {
        if (hosted) try sharedProposals(&proposals, s, actor, r) else try localProposals(&proposals, registry.?, p.id.?, r);
        if (overview.summary) |*summary| {
            var inbox: usize = 0;
            for (proposals.items) |row| {
                if (row.direction == .received) inbox += 1;
            }
            summary.boxes = .{ .inbox = inbox, .outbox = proposals.items.len - inbox };
        }
    }
    mem.sort(Row, proposals.items, {}, Row.newer);
    result.counts.proposals = proposals.items.len;
    const visible = limited(proposals, r);
    result.proposals = visible;
    var ids: ShortIds = .{};
    if (hosted and visible.len != 0) try ids.includeProposals(s, if (actor.role == .worker) actor.name else null);
    abbreviate(&ids, p, if (hosted) null else registry, &.{ work.items, visible, records.items });
    return overview;
}

fn localProposals(rows: *Rows, reg: Registry, here: Str, r: api.Request) !void {
    const q = try sqlite.prepare(reg.db,
        \\SELECT s.id,s.kind,s.title,s.status,s.recipient,
        \\  CASE WHEN ?2 THEN max(e.timestamp) ELSE min(e.timestamp) END,m.slug
        \\FROM suggestions s LEFT JOIN suggestion_events e ON e.suggestion=s.id
        \\  AND (e.project=?1 OR e.event!='review')
        \\LEFT JOIN suggestion_metadata m ON m.suggestion=s.id AND m.project=?1
        \\WHERE (s.sender=?1 OR s.recipient=?1) AND (?3 OR s.status IN ('pending','accepting'))
        \\  AND (?4 IS NULL OR s.kind=?4)
        \\GROUP BY s.id ORDER BY s.rowid DESC
    );
    defer _ = sql.sqlite3_finalize(q);
    const kind: ?Str = if (r.kind) |k| @tagName(k) else null;
    try sqlite.bindAll(q, .{ here, @intFromBool(r.updated), @intFromBool(r.all), kind });
    while (try sqlite.step(q)) {
        try rows.append(reg.arena, .{
            .id = try sqlite.copyColumn(reg.arena, q, 0),
            .type = std.meta.stringToEnum(Record.Kind, try sqlite.column(q, 1)) orelse return error.CorruptIndex,
            .title = try sqlite.copyColumn(reg.arena, q, 2),
            .status = try sqlite.copyColumn(reg.arena, q, 3),
            .direction = if (mem.eql(u8, try sqlite.column(q, 4), here)) .received else .sent,
            .timestamp = try sqlite.copyOptionalColumn(reg.arena, q, 5),
            .slug = try sqlite.copyOptionalColumn(reg.arena, q, 6),
        });
    }
}

fn sharedProposals(rows: *Rows, s: State, actor: api.Principal, r: api.Request) !void {
    const arena = s.project.arena;
    const items = try api.readProposals(s, actor, .{ .op = .proposals, .all = r.all, .kind = r.kind, .descending = true });
    const q = try s.prepare(
        \\SELECT strftime('%Y-%m-%dT%H:%M:%fZ', CASE WHEN ?1 THEN max(created) ELSE min(created) END, 'unixepoch')
        \\FROM events WHERE proposal=?3 AND (?2 OR event!='review')
    , .{ @intFromBool(r.updated), @intFromBool(actor.role != .worker) });
    defer _ = sql.sqlite3_finalize(q);
    for (items) |item| {
        try sqlite.bind(q, 3, item.id);
        if (!try sqlite.step(q)) return error.CorruptIndex;
        try rows.append(arena, .{
            .id = item.id,
            .title = item.title,
            .type = item.kind,
            .status = item.status,
            .direction = if (mem.eql(u8, item.actor, actor.name)) .sent else .received,
            .timestamp = try sqlite.copyOptionalColumn(arena, q, 0),
        });
        try sqlite.check(sql.sqlite3_reset(q));
    }
}

pub fn addDrafts(overview: *Overview, client: Session, r: api.Request) !void {
    const result = &overview.items;
    const s = client.state;
    const arena = s.project.arena;
    const q = try s.prepare("SELECT id,body FROM drafts ORDER BY rowid DESC", .{});
    defer _ = sql.sqlite3_finalize(q);
    var rows: Rows = .empty;
    while (try sqlite.step(q)) {
        const id = try sqlite.copyColumn(arena, q, 0);
        const rec = (try Record.parse(arena, id, try sqlite.copyColumn(arena, q, 1), null)).summary;
        if (r.kind) |kind| if (kind != rec.type) continue;
        try rows.append(arena, .{ .id = id, .title = rec.title, .type = rec.type, .timestamp = rec.updated });
    }
    if (r.updated) mem.sort(Row, rows.items, {}, Row.newer);
    result.counts.drafts = rows.items.len;
    const visible = limited(rows, r);
    result.drafts = visible;
    if (visible.len == 0) return;
    const reg = Registry.openLocal(client.init, s.project);
    defer if (reg) |registry| registry.close();
    var ids: ShortIds = .{};
    try ids.includeDrafts(s);
    abbreviate(&ids, s.project, reg, &.{visible});
}

pub fn print(overview: Overview, p: Project, out: Output) !void {
    const result = overview.items;
    if (out.json) return out.result(result);
    const w = out.term.writer;
    const now: u64 = @intCast(std.Io.Timestamp.now(p.io, .real).toMilliseconds());
    var list = out.list();
    if (out.tty and !out.quiet) {
        if (overview.summary) |summary| {
            try list.overview(summary.records, summary.boxes);
            try w.writeByte('\n');
        }
    }
    list.key_width = 0;
    inline for (sections) |field| {
        for (@field(result, field)) |row| list.measure(row.key(out.tty));
    }
    var started = false;
    inline for (sections) |field| {
        const heading = comptime &[_]u8{std.ascii.toUpper(field[0])} ++ field[1..];
        const rows = @field(result, field);
        if (rows.len > 0) {
            if (!out.quiet) {
                if (started) try w.writeByte('\n');
                started = true;
                try terminal.write(out.term, .bold, heading);
                const total = @field(result.counts, field);
                if (total > rows.len) try terminal.line(out.term, .dim, "  {d} of {d}", .{ rows.len, total }) else try terminal.line(out.term, .dim, "  {d}", .{total});
            }
            list.started = false;
            for (rows) |row| {
                if (out.quiet) {
                    try out.printId(row.id);
                    continue;
                }
                const label = try row.label(p.arena);
                const when = try terminal.age(p.arena, now, row.timestamp);
                const note = if (row.actor) |owner| try p.arena.print("({s}){s}{s}", .{ owner, if (when.len == 0) "" else " · ", when }) else when;
                try list.annotated(row.key(out.tty), label, row.title, row.slug, if (note.len == 0) null else note);
            }
        }
    }
    if (!started and !out.quiet) try w.writeAll("No matching items in this project.\n");
}

test "a plain overview shows the five newest records and a filter or limit shows more" {
    const testing = std.testing;
    var tmp: @import("TestProject.zig") = undefined;
    const p = try tmp.open();
    defer tmp.close();
    for (0..6) |_| _ = try p.createRecord(null, "Result", .finding, "");
    _ = try p.createRecord(null, "Run checks", .work, "");
    const s = try State.open(p);
    defer s.close();
    const reader: api.Principal = .{ .name = "reader" };
    const plain = (try load(s, null, reader, .{ .op = .overview })).items;
    try testing.expectEqual(5, plain.records.len);
    try testing.expectEqual(6, plain.counts.records);
    try testing.expectEqual(1, plain.work.len);
    try testing.expectEqual(6, (try load(s, null, reader, .{ .op = .overview, .kind = .finding })).items.records.len);
    try testing.expectEqual(6, (try load(s, null, reader, .{ .op = .overview, .all = true })).items.records.len);
    try testing.expectEqual(6, (try load(s, null, reader, .{ .op = .overview, .limit = 6 })).items.records.len);
}

test "the terminal overview starts with totals for all visible items before limiting each section" {
    const testing = std.testing;
    var tmp: @import("TestProject.zig") = undefined;
    const p = try tmp.open();
    defer tmp.close();
    _ = try p.createRecord(null, "Run checks", .work, "");
    _ = try p.createRecord(null, "First result", .finding, "");
    _ = try p.createRecord(null, "Second result", .finding, "");
    const s = try State.open(p);
    defer s.close();
    try s.set("hosted", "1");
    const editor: api.Principal = .{ .name = "editor", .role = .editor };
    const worker: api.Principal = .{ .name = "worker", .role = .worker };
    for ([_]api.Principal{ editor, worker }) |author| {
        const body = try Record.render(p.arena, p.io, author.name, .finding, "");
        _ = try api.perform(s, null, author, .{ .op = .propose, .text = body });
    }

    const request: api.Request = .{ .op = .overview, .limit = 1, .updated = true };
    const overview = try load(s, null, editor, request);
    var buffer: [1024]u8 = undefined;
    var w = std.Io.Writer.fixed(&buffer);
    var out: Output = .{ .term = .{ .writer = &w, .mode = .no_color }, .tty = true, .json = false };
    try overview.print(p, out);
    try testing.expect(mem.startsWith(u8, w.buffered(), "1 work · 2 findings · 0 decisions · 1 inbox · 1 outbox\n\nWork  1\n"));
    try testing.expect(mem.find(u8, w.buffered(), "Proposals  1 of 2") != null);
    try testing.expect(mem.find(u8, w.buffered(), "Records  1 of 2") != null);

    w.end = 0;
    out.tty = false;
    try overview.print(p, out);
    try testing.expect(mem.startsWith(u8, w.buffered(), "Work  1\n"));
    const own = try load(s, null, worker, request);
    try testing.expectEqual(Suggestion.Counts{ .inbox = 0, .outbox = 1 }, own.summary.?.boxes.?);
    try testing.expect((try load(s, null, editor, .{ .op = .overview, .all = true })).summary == null);
    try testing.expect((try load(s, null, editor, .{ .op = .overview, .kind = .finding })).summary == null);
}

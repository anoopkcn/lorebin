const Overview = @This();
const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("storage/sqlite.zig");
const Command = @import("engine/Command.zig");
const Proposals = @import("storage/Drafts.zig").Proposals;
const Workflow = @import("model/Workflow.zig");
const Reply = @import("protocol.zig").Reply;
const Principal = @import("engine/Eligibility.zig").Principal;
pub const Options = @import("engine/Command.zig").Overview;
const index = @import("search/Index.zig");
const Project = @import("storage/Project.zig");
const Record = @import("model/Record.zig");
const Suggestion = @import("storage/Suggestion.zig");
const Registry = @import("storage/Registry.zig");
const State = @import("storage/State.zig");
const ShortIds = Registry.ShortIds;
const Str = []const u8;

pub const Row = struct {
    id: Str,
    short_id: ?Str = null,
    unique_len: ?usize = null,
    title: Str,
    slug: ?Str = null,
    type: Record.Kind,
    timestamp: ?Str,
    status: ?Str = null,
    workflow: ?Workflow = null,
    actor: ?Str = null,
    action_id: ?Str = null,
    action: ?Str = null,
    reason: ?Str = null,
    instructions: ?Str = null,
    ready: ?bool = null,
    sender: ?Str = null,
    sender_name: ?Str = null,
    record_id: ?Str = null,
    direction: ?enum { received, sent } = null,

    pub fn jsonStringify(row: Row, writer: *std.json.Stringify) !void {
        try writer.beginObject();
        inline for (@typeInfo(Row).@"struct".field_names) |name| {
            if (comptime mem.eql(u8, name, "unique_len")) continue;
            try writer.objectField(name);
            try writer.write(@field(row, name));
        }
        try writer.endObject();
    }

    fn newer(_: void, a: Row, b: Row) bool {
        return mem.order(u8, a.timestamp orelse "", b.timestamp orelse "") == .gt;
    }

    fn inboxOrder(descending: bool, a: Row, b: Row) bool {
        return switch (mem.order(u8, a.timestamp orelse "", b.timestamp orelse "")) {
            .lt => !descending,
            .gt => descending,
            .eq => !descending and a.direction != null and b.direction == null,
        };
    }
};

const Rows = std.ArrayList(Row);

items: struct {
    tasks: []const Row = &.{},
    suggestions: []const Row = &.{},
    drafts: []const Row = &.{},
    records: []const Row = &.{},
    counts: struct { tasks: usize = 0, suggestions: usize = 0, drafts: usize = 0, records: usize = 0 } = .{},
} = .{},
summary: ?struct {
    records: Record.Counts = .initFill(0),
} = null,

fn limited(rows: []Row, r: Options) []Row {
    return rows[0..@min(rows.len, r.limit orelse rows.len)];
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
        for (group) |*row| {
            row.short_id = ids.shorten(row.id);
            row.unique_len = ids.uniqueLen(row.id);
        }
    }
}

pub fn fromList(s: State, registry: ?Registry, actor: Principal, reply: Reply) !Overview {
    const arena = s.project.arena;
    const tasks = try arena.alloc(Row, reply.items.len);
    for (tasks, reply.items) |*row, rec| {
        row.* = .{ .id = rec.id, .type = rec.type, .title = rec.title, .slug = rec.slug, .timestamp = null };
    }
    const suggestions = try arena.alloc(Row, reply.suggestions.len);
    for (suggestions, reply.suggestions) |*row, item| {
        row.* = .{ .id = item.id, .type = item.kind, .title = item.title, .timestamp = null };
    }
    var ids: ShortIds = .{};
    if (suggestions.len != 0) try ids.includeSuggestions(s, if (actor.role == .worker) actor.name else null);
    abbreviate(&ids, s.project, registry, &.{ tasks, suggestions });
    return .{ .items = .{ .tasks = tasks, .suggestions = suggestions, .counts = .{ .tasks = tasks.len, .suggestions = suggestions.len } } };
}

pub fn load(s: State, registry: ?Registry, actor: Principal, r: Options) !Overview {
    const p = s.project;
    var overview: Overview = .{};
    if (!r.all and !r.needs_me and r.kind == null and r.tag == null and r.file == null) overview.summary = .{};
    const result = &overview.items;
    var states: index.ListStates = .empty;
    var workflows: index.Workflows = .empty;
    const claims = try @import("storage/Tasks.zig").activeClaims(s, .full);
    var counts: Record.Counts = undefined;
    const count_tasks = r.limit != null and !r.all and !r.needs_me and (r.kind == null or r.kind == .task) and r.tag == null and r.file == null;
    const items: []const Record.Summary = if (r.needs_me and r.kind != null and r.kind != .task) &.{} else try index.list(p, .{
        .kind = if (r.needs_me or (!r.all and r.kind == null)) .task else r.kind,
        .task_status = if (r.all) null else "OPEN",
        .current_only = !r.all and !count_tasks,
        .limit = if (count_tasks) r.limit else null,
        .counts_by_kind = if (count_tasks) &counts else null,
        .descending = r.descending,
        .tag = r.tag,
        .file = r.file,
        .sort_by = if (r.updated) .updated else .created,
        .states = &states,
        .workflows = &workflows,
        .tasks = if (r.needs_me) .{ .actor = actor, .active = &claims, .operation = .attention } else null,
    });
    var tasks: Rows = .empty;
    var records: Rows = .empty;
    for (items) |rec| {
        const is_open_task = rec.type == .task and mem.eql(u8, rec.status.?, "OPEN");
        if (!is_open_task and !r.all) continue;
        const flow = if (is_open_task) workflows.get(rec.id).? else null;
        const count = if (is_open_task) &result.counts.tasks else &result.counts.records;
        count.* += 1;
        if (r.limit) |limit| if (count.* > limit) continue;
        var row: Row = .{
            .id = rec.id,
            .title = rec.title,
            .slug = rec.slug,
            .type = rec.type,
            .workflow = flow,
            .timestamp = if (r.updated) rec.updated else rec.created,
        };
        if (states.get(rec.id)) |state| row.status = @tagName(state);
        if (is_open_task) {
            if (claims.claim(rec.id)) |claim| {
                row.status = if (flow.?.phase() == .review) "reviewing" else "claimed";
                row.actor = claim.actor;
            } else if (row.status == null) row.status = switch (flow.?.phase()) {
                .submitted => "submitted",
                .review => "review",
                .changes_requested => "changes requested",
                .implementation => "ready",
                .completed, .cancelled, .unavailable => unreachable,
            };
            try tasks.append(p.arena, row);
        } else {
            if (rec.type == .task) row.status = "closed";
            if (rec.disposition) |state| row.status = @tagName(state);
            if (rec.conflicts_with != null) row.status = "conflict";
            try records.append(p.arena, row);
        }
    }
    if (count_tasks) result.counts.tasks = counts.get(.task);
    if (r.needs_me and actor.role != .reader) {
        const plans = try @import("search/queries.zig").attention.select(p, r.context);
        for (plans) |plan| {
            const rec = plan.record;
            if (claims.leases.contains(rec.summary.id)) continue;
            if (r.kind) |kind| if (kind != rec.summary.type) continue;
            if (r.tag) |tag| if (!Record.contains(rec.tags, tag)) continue;
            if (r.file) |file| if (!Record.contains(rec.files, file)) continue;
            result.counts.records += 1;
            if (r.limit) |limit| if (result.counts.records > limit) continue;
            try records.append(p.arena, .{
                .id = rec.summary.id,
                .title = rec.summary.title,
                .type = rec.summary.type,
                .slug = rec.summary.slug,
                .timestamp = plan.action.created.at,
                .action_id = plan.action.id,
                .action = plan.action.action,
                .reason = try plan.state.reason(p.arena, plan.action),
                .ready = plan.state.ready,
                .instructions = plan.action.get("command") orelse rec.content.recheck orelse rec.content.next,
            });
        }
    }
    result.tasks = tasks.items;
    result.records = records.items;
    var suggestions: Rows = .empty;
    const hosted = try s.setting("hosted") != null;
    const can_list_suggestions = if (hosted) actor.role != .reader else registry != null;
    if (can_list_suggestions) {
        if (hosted) try sharedSuggestions(&suggestions, s, actor, r) else try localSuggestions(&suggestions, registry.?, s, r);
    }
    if (overview.summary) |*summary| {
        summary.records.set(.task, result.counts.tasks);
        for (suggestions.items) |row| summary.records.getPtr(row.type).* += 1;
    }
    mem.sort(Row, suggestions.items, {}, Row.newer);
    if (!r.descending) mem.reverse(Row, suggestions.items);
    result.counts.suggestions = suggestions.items.len;
    const visible = limited(suggestions.items, r);
    result.suggestions = visible;
    var ids: ShortIds = .{};
    if (hosted and visible.len != 0) try ids.includeSuggestions(s, if (actor.role == .worker) actor.name else null);
    abbreviate(&ids, p, if (hosted) null else registry, &.{ tasks.items, visible, records.items });
    return overview;
}

fn localSuggestions(rows: *Rows, reg: Registry, s: State, r: Options) !void {
    const p = s.project;
    const here = p.id;
    const query = (
        \\SELECT id,kind,title,status,recipient,
        \\  CASE WHEN ?2 THEN max(e.timestamp) ELSE min(e.timestamp) END,m.slug,sender,sender_name,
        \\  CASE WHEN sender!=recipient AND sender=?1 THEN
    ++ " " ++ Suggestion.open_request ++
        \\ END AS request
        \\FROM suggestions LEFT JOIN suggestion_events e ON e.suggestion=id
        \\  AND (e.project=?1 OR e.event!='review')
        \\LEFT JOIN suggestion_metadata m ON m.suggestion=id AND m.project=?1
        \\WHERE ((?6 AND sender=?1 AND sender!=recipient) OR (?5 AND recipient=?1)
        \\  OR (status IN ('pending','accepting') AND (recipient=?1 OR (?3 AND sender=?1))))
        \\  AND (?4 IS NULL OR kind=?4)
        \\GROUP BY id ORDER BY suggestions.rowid DESC
    );
    const q = try sqlite.prepare(reg.db, query);
    defer _ = sql.sqlite3_finalize(q);
    const kind: ?Str = if (r.kind) |k| @tagName(k) else null;
    try sqlite.bindAll(q, .{ here, @intFromBool(r.updated), @intFromBool(r.all), kind, @intFromBool(r.archived_inbox), @intFromBool(r.needs_me) });
    while (try sqlite.step(q)) {
        const id = try sqlite.copyColumn(reg.arena, q, 0);
        if (r.tag != null or r.file != null) {
            const item = try Suggestion.get(reg, here, null, id);
            const rec = try item.asRecord(p);
            if (r.tag) |tag| if (!Record.contains(rec.tags, tag) and !Record.contains(item.local_tags, tag)) continue;
            if (r.file) |file| if (!Record.contains(rec.files, file)) continue;
        }
        const request = try sqlite.copyOptionalColumn(reg.arena, q, 9);
        const received = mem.eql(u8, try sqlite.column(q, 4), here);
        const answer = if (r.needs_me and !received and request == null) answer: {
            var item = try Suggestion.get(reg, here, .outbox, id);
            break :answer try item.newAnswer(reg, s) orelse continue;
        } else null;
        try rows.append(reg.arena, .{
            .id = id,
            .action = if (request != null) "reply" else if (answer != null) "read" else null,
            .reason = request orelse answer,
            .type = std.meta.stringToEnum(Record.Kind, try sqlite.column(q, 1)) orelse return error.CorruptIndex,
            .title = try sqlite.copyColumn(reg.arena, q, 2),
            .status = try sqlite.copyColumn(reg.arena, q, 3),
            .direction = if (received) .received else .sent,
            .timestamp = try sqlite.copyOptionalColumn(reg.arena, q, 5),
            .slug = try sqlite.copyOptionalColumn(reg.arena, q, 6),
            .sender = try sqlite.copyColumn(reg.arena, q, 7),
            .sender_name = try sqlite.copyOptionalColumn(reg.arena, q, 8),
        });
    }
}

fn sharedSuggestions(rows: *Rows, s: State, actor: Principal, r: Options) !void {
    const arena = s.project.arena;
    const items = try Proposals.readSuggestions(s, actor, .{
        .box = if (r.all) null else .inbox,
        .all = r.archived_inbox,
        .kind = r.kind,
        .tag = r.tag,
        .file = r.file,
        .descending = true,
    });
    const q = try s.prepare(
        \\SELECT strftime('%Y-%m-%dT%H:%M:%fZ', CASE WHEN ?1 THEN max(created) ELSE min(created) END, 'unixepoch')
        \\FROM events WHERE proposal=?3 AND (?2 OR event!='review')
    , .{ @intFromBool(r.updated), @intFromBool(actor.role != .worker) });
    defer _ = sql.sqlite3_finalize(q);
    for (items) |item| {
        const sent = mem.eql(u8, item.actor, actor.name);
        if (r.needs_me and actor.role == .worker) continue;
        try sqlite.bind(q, 3, item.id);
        if (!try sqlite.step(q)) return error.CorruptIndex;
        try rows.append(arena, .{
            .id = item.id,
            .title = item.title,
            .type = item.kind,
            .status = item.status,
            .actor = item.actor,
            .record_id = item.record,
            .direction = if (sent) .sent else .received,
            .timestamp = try sqlite.copyOptionalColumn(arena, q, 0),
        });
        try sqlite.check(sql.sqlite3_reset(q));
    }
}

pub fn addDrafts(overview: *Overview, s: State, init: std.process.Init, r: Options) !void {
    const result = &overview.items;
    const arena = s.project.arena;
    const q = try s.prepare("SELECT id,body FROM drafts ORDER BY rowid DESC", .{});
    defer _ = sql.sqlite3_finalize(q);
    var rows: Rows = .empty;
    while (try sqlite.step(q)) {
        const id = try sqlite.copyColumn(arena, q, 0);
        const draft = try Record.parse(arena, id, try sqlite.copyColumn(arena, q, 1), null);
        const rec = draft.summary;
        if (r.tag) |tag| if (!Record.contains(draft.tags, tag)) continue;
        if (r.file) |file| if (!Record.contains(draft.files, file)) continue;
        if (r.kind) |kind| if (kind != rec.type) continue;
        try rows.append(arena, .{ .id = id, .title = rec.title, .type = rec.type, .slug = rec.slug, .timestamp = rec.updated });
    }
    if (r.updated) mem.sort(Row, rows.items, {}, Row.newer);
    if (!r.descending) mem.reverse(Row, rows.items);
    result.counts.drafts = rows.items.len;
    const visible = limited(rows.items, r);
    result.drafts = visible;
    if (visible.len == 0) return;
    const reg = Registry.openLocal(init, s.project);
    defer if (reg) |registry| registry.close();
    var ids: ShortIds = .{};
    try ids.includeDrafts(s);
    abbreviate(&ids, s.project, reg, &.{visible});
}

pub const Group = struct { heading: Str, rows: []Row, total: usize, counts: ?Record.Counts, kinds: []const Record.Kind };

pub fn inbox(overview: Overview, arena: mem.Allocator, r: Options) !Group {
    const rows = try mem.concat(arena, Row, &.{ overview.items.tasks, overview.items.suggestions });
    mem.sort(Row, rows, r.descending, Row.inboxOrder);
    return .{
        .heading = "Inbox",
        .rows = limited(rows, r),
        .total = overview.items.counts.tasks + overview.items.counts.suggestions,
        .counts = if (overview.summary) |summary| summary.records else null,
        .kinds = std.enums.values(Record.Kind),
    };
}

fn saved(p: Project, registry: ?Registry, r: Options, count: bool) !Group {
    const kinds = std.enums.values(Record.Kind);
    var counts: Record.Counts = undefined;
    const records = try index.list(p, .{
        .kind = r.kind,
        .current_only = true,
        .task_status = "CLOSED",
        .descending = r.descending,
        .sort_by = if (r.updated) .updated else .created,
        .tag = r.tag,
        .file = r.file,
        .limit = if (count) r.limit else null,
        .counts_by_kind = if (count) &counts else null,
    });
    var total = records.len;
    if (count) {
        total = 0;
        for (kinds) |kind| total += counts.get(kind);
    }
    const rows = try p.arena.alloc(Row, @min(records.len, r.limit orelse records.len));
    for (rows, records[0..rows.len]) |*row, rec| {
        row.* = .{
            .id = rec.id,
            .title = rec.title,
            .slug = rec.slug,
            .type = rec.type,
            .timestamp = null,
        };
    }
    var ids: ShortIds = .{};
    abbreviate(&ids, p, registry, &.{rows});
    return .{ .heading = "Records", .rows = rows, .total = total, .counts = if (count) counts else null, .kinds = kinds };
}

pub fn loadGroups(overview: Overview, p: Project, registry: ?Registry, r: Options) ![2]Group {
    return .{
        try overview.inbox(p.arena, r),
        try saved(p, registry, r, overview.summary != null),
    };
}

test "the overview shows active work and only the combined view includes saved knowledge" {
    const testing = std.testing;
    var tmp: @import("TestProject.zig") = undefined;
    const p = try tmp.open();
    defer tmp.close();
    for (0..6) |_| _ = try p.createRecord(null, "Result", .fact, "");
    _ = try p.createRecord(null, "Run checks", .task, "");
    const s = try State.open(p);
    defer s.close();
    const reader: Principal = .{ .name = "reader" };
    const plain = (try load(s, null, reader, .{})).items;
    try testing.expectEqual(0, plain.records.len);
    try testing.expectEqual(0, plain.counts.records);
    try testing.expectEqual(1, plain.tasks.len);
    try testing.expectEqual(0, (try load(s, null, reader, .{ .kind = .fact })).items.records.len);
    try testing.expectEqual(6, (try load(s, null, reader, .{ .all = true })).items.records.len);
    try testing.expectEqual(2, (try load(s, null, reader, .{ .all = true, .limit = 2 })).items.records.len);
}

test "review selection agrees across overview, ready list and claims with and without the index" {
    const Queue = @import("Queue.zig");
    const testing = std.testing;
    var tmp: @import("TestProject.zig") = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const s = try State.open(p);
    defer s.close();
    const alice = Queue.init(s, null, .{ .name = "alice", .role = .worker });
    const bob = Queue.init(s, null, .{ .name = "bob", .role = .worker });
    const reader = Queue.init(s, null, .{ .name = "reader", .role = .reader });
    const dep = try p.createRecord(null, "Install", .task, "");
    const task = try p.createRecord(null, "Check", .task, try p.arena.print("- TAGS: demo\n- REVIEW: independent\n- REQUIRES: {s}\n", .{dep.id}));
    const first = try alice.submit(.{ .claim = .{ .id = dep.id } }, null);
    _ = try alice.submit(.{ .finish = .{ .id = first.id.? } }, null);
    const named: Command.Mutation = .{ .claim = .{ .id = task.id } };
    const lease = try alice.submit(named, null);
    _ = try alice.submit(.{ .finish = .{ .id = lease.id.? } }, null);
    const ready: Command.Query = .{ .list = .{ .ready = true, .tag = "demo" } };
    const attention: Command.Query = .{ .overview = .{ .needs_me = true, .tag = "demo" } };
    const poll: Command.Mutation = .{ .claim = .{ .review = true } };
    for ([_]bool{ true, false }) |indexed| {
        if (!indexed) {
            try p.meta.deleteTree(p.io, "cache");
            try p.meta.writeFile(p.io, .{ .sub_path = "cache", .data = "" });
        }
        try testing.expectEqual(0, (try alice.query(ready)).items.len);
        try testing.expectEqual(0, (try alice.query(attention)).overview.?.items.tasks.len);
        try testing.expectEqual(0, (try reader.query(attention)).overview.?.items.tasks.len);
        try testing.expectEqual(1, (try reader.query(ready)).items.len);
        try testing.expectError(error.AccessDenied, reader.submit(named, null));
        try testing.expectError(error.NotReady, alice.submit(named, null));
        try testing.expect((try alice.submit(poll, null)).empty);
        try testing.expect((try bob.submit(.{ .claim = .{ .tag = "demo" } }, null)).empty);
        try testing.expectEqualStrings(task.id, (try bob.query(ready)).items[0].id);
        try testing.expectEqualStrings(task.id, (try bob.query(attention)).overview.?.items.tasks[0].id);
        const held = try bob.submit(named, null);
        try testing.expectEqual(0, (try bob.query(ready)).items.len);
        try testing.expectEqual(0, (try bob.query(attention)).overview.?.items.tasks.len);
        try testing.expect((try bob.submit(poll, null)).empty);
        try s.write("UPDATE claims SET expiry=? WHERE id=?", .{ s.now(), held.id.? });
        try testing.expectEqual(1, (try bob.query(attention)).overview.?.items.tasks.len);
        const next = try bob.submit(poll, null);
        try testing.expectEqualStrings(task.id, next.record.?.id);
        _ = try bob.submit(.{ .release = .{ .id = next.id.? } }, null);
        _ = try Queue.init(s, null, .{ .name = "editor" }).submit(.{ .reopen = .{ .id = dep.id } }, null);
        try testing.expectEqual(0, (try bob.query(ready)).items.len);
        try testing.expectEqual(0, (try bob.query(attention)).overview.?.items.tasks.len);
        try testing.expectError(error.NotReady, bob.submit(named, null));
        try testing.expect((try bob.submit(poll, null)).empty);
        const again = try alice.submit(.{ .claim = .{ .id = dep.id } }, null);
        _ = try alice.submit(.{ .finish = .{ .id = again.id.? } }, null);
    }
}

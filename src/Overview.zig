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
const ShortIds = @import("ShortIds.zig");
const terminal = @import("terminal.zig");
const Str = []const u8;

const Row = struct {
    id: Str,
    short_id: ?Str = null,
    title: Str,
    slug: ?Str = null,
    type: Record.Kind,
    timestamp: ?Str,
    status: ?Str = null,
    workflow: ?api.Workflow = null,
    actor: ?Str = null,
    action_id: ?Str = null,
    action: ?Str = null,
    reason: ?Str = null,
    instructions: ?Str = null,
    ready: ?bool = null,
    sender: ?Str = null,
    sender_name: ?Str = null,
    direction: ?enum { received, sent } = null,

    fn key(row: Row, tty: bool) Str {
        return if (tty) row.short_id orelse row.id else row.id;
    }

    fn newer(_: void, a: Row, b: Row) bool {
        return mem.order(u8, a.timestamp orelse "", b.timestamp orelse "") == .gt;
    }
};

const Rows = std.ArrayList(Row);
const sections = .{ "tasks", "suggestions", "drafts", "records" };

items: struct {
    tasks: []const Row = &.{},
    suggestions: []const Row = &.{},
    drafts: []const Row = &.{},
    records: []const Row = &.{},
    counts: struct { tasks: usize = 0, suggestions: usize = 0, drafts: usize = 0, records: usize = 0 } = .{},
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

pub fn fromList(s: State, registry: ?Registry, actor: api.Principal, reply: api.Reply) !Overview {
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

pub fn load(s: State, registry: ?Registry, actor: api.Principal, r: api.Request) !Overview {
    const p = s.project;
    var overview: Overview = .{};
    if (!r.all and !r.needs_me and r.kind == null and r.tag == null and r.file == null) overview.summary = .{};
    const result = &overview.items;
    var states: index.ListStates = .empty;
    var workflows: index.Workflows = .empty;
    var counts: Record.Counts = undefined;
    const count_tasks = r.limit != null and !r.all and !r.needs_me and (r.kind == null or r.kind == .task) and r.tag == null and r.file == null;
    const items: []const Record.Summary = if (r.needs_me and r.kind != null and r.kind != .task) &.{} else try index.list(p, .{
        .kind = if (!r.all and r.kind == null) .task else r.kind,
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
        .reviews_only = r.needs_me,
    });
    const attempts = try api.activeAttempts(s, false);
    var tasks: Rows = .empty;
    var records: Rows = .empty;
    for (items) |rec| {
        const is_open_task = rec.type == .task and mem.eql(u8, rec.status.?, "OPEN");
        if (!is_open_task and !r.all) continue;
        const flow = if (is_open_task) workflows.get(rec.id).? else null;
        if (r.needs_me) {
            if (flow == null or states.get(rec.id) == .blocked or attempts.contains(rec.id)) continue;
            switch (flow.?.phase) {
                .submitted => if (@backingInt(actor.role) < @backingInt(api.Role.editor)) continue,
                .review => if (actor.role == .reader or !flow.?.eligible(actor.name)) continue,
                else => continue,
            }
        }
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
            if (attempts.get(rec.id) orelse null) |attempt| {
                row.status = if (flow.?.phase == .review) "reviewing" else "claimed";
                row.actor = attempt.actor;
            } else if (row.status == null) row.status = switch (flow.?.phase) {
                .submitted => "submitted",
                .review => "review",
                .changes_requested => "changes requested",
                .implementation => "ready",
                .completed => unreachable,
            };
            try tasks.append(p.arena, row);
        } else {
            if (rec.type == .task) row.status = "closed";
            if (rec.conflicts_with != null) row.status = "conflict";
            try records.append(p.arena, row);
        }
    }
    if (count_tasks) result.counts.tasks = counts.get(.task);
    if (r.needs_me and actor.role != .reader) {
        const plans = try @import("attention.zig").select(p, r.context);
        for (plans) |plan| {
            const rec = plan.record;
            if (attempts.contains(rec.summary.id)) continue;
            if (r.kind) |kind| if (kind != rec.summary.type) continue;
            if (r.tag) |tag| if (!index.contains(rec.tags, tag)) continue;
            if (r.file) |file| if (!index.contains(rec.files, file)) continue;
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
    const can_list_suggestions = if (hosted) actor.role != .reader else registry != null and p.id != null;
    if (can_list_suggestions) {
        if (hosted) try sharedSuggestions(&suggestions, s, actor, r) else try localSuggestions(&suggestions, registry.?, p, r);
    }
    if (overview.summary) |*summary| {
        summary.records.set(.task, result.counts.tasks);
        for (suggestions.items) |row| summary.records.getPtr(row.type).* += 1;
        if (can_list_suggestions) summary.boxes = .{ .inbox = suggestions.items.len, .outbox = 0 };
    }
    mem.sort(Row, suggestions.items, {}, Row.newer);
    if (!r.descending) mem.reverse(Row, suggestions.items);
    result.counts.suggestions = suggestions.items.len;
    const visible = limited(suggestions, r);
    result.suggestions = visible;
    var ids: ShortIds = .{};
    if (hosted and visible.len != 0) try ids.includeSuggestions(s, if (actor.role == .worker) actor.name else null);
    abbreviate(&ids, p, if (hosted) null else registry, &.{ tasks.items, visible, records.items });
    return overview;
}

fn localSuggestions(rows: *Rows, reg: Registry, p: Project, r: api.Request) !void {
    const here = p.id.?;
    const query = (
        \\SELECT s.id,s.kind,s.title,s.status,s.recipient,
        \\  CASE WHEN ?2 THEN max(e.timestamp) ELSE min(e.timestamp) END,m.slug,s.sender,s.sender_name
        \\FROM suggestions s LEFT JOIN suggestion_events e ON e.suggestion=s.id
        \\  AND (e.project=?1 OR e.event!='review')
        \\LEFT JOIN suggestion_metadata m ON m.suggestion=s.id AND m.project=?1
        \\WHERE (s.sender=?1 OR s.recipient=?1) AND (?3 OR (s.recipient=?1 AND s.status IN ('pending','accepting')))
        \\  AND (?4 IS NULL OR s.kind=?4)
        \\GROUP BY s.id ORDER BY s.rowid DESC
    );
    const q = try sqlite.prepare(reg.db, query);
    defer _ = sql.sqlite3_finalize(q);
    const kind: ?Str = if (r.kind) |k| @tagName(k) else null;
    try sqlite.bindAll(q, .{ here, @intFromBool(r.updated), @intFromBool(r.all), kind });
    while (try sqlite.step(q)) {
        const id = try sqlite.copyColumn(reg.arena, q, 0);
        if (r.tag != null or r.file != null) {
            const item = try Suggestion.get(reg, here, null, id);
            const rec = try item.asRecord(p);
            if (r.tag) |tag| if (!index.contains(rec.tags, tag) and !index.contains(item.local_tags, tag)) continue;
            if (r.file) |file| if (!index.contains(rec.files, file)) continue;
        }
        try rows.append(reg.arena, .{
            .id = id,
            .type = std.meta.stringToEnum(Record.Kind, try sqlite.column(q, 1)) orelse return error.CorruptIndex,
            .title = try sqlite.copyColumn(reg.arena, q, 2),
            .status = try sqlite.copyColumn(reg.arena, q, 3),
            .direction = if (mem.eql(u8, try sqlite.column(q, 4), here)) .received else .sent,
            .timestamp = try sqlite.copyOptionalColumn(reg.arena, q, 5),
            .slug = try sqlite.copyOptionalColumn(reg.arena, q, 6),
            .sender = try sqlite.copyColumn(reg.arena, q, 7),
            .sender_name = try sqlite.copyOptionalColumn(reg.arena, q, 8),
        });
    }
}

fn sharedSuggestions(rows: *Rows, s: State, actor: api.Principal, r: api.Request) !void {
    const arena = s.project.arena;
    const items = try api.readSuggestions(s, actor, .{
        .op = .suggestions,
        .box = if (r.all) null else .inbox,
        .all = r.all,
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
            .direction = if (sent) .sent else .received,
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
        const draft = try Record.parse(arena, id, try sqlite.copyColumn(arena, q, 1), null);
        const rec = draft.summary;
        if (r.tag) |tag| if (!index.contains(draft.tags, tag)) continue;
        if (r.file) |file| if (!index.contains(draft.files, file)) continue;
        if (r.kind) |kind| if (kind != rec.type) continue;
        try rows.append(arena, .{ .id = id, .title = rec.title, .type = rec.type, .slug = rec.slug, .timestamp = rec.updated });
    }
    if (r.updated) mem.sort(Row, rows.items, {}, Row.newer);
    if (!r.descending) mem.reverse(Row, rows.items);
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

pub fn print(overview: Overview, out: Output, request: api.Request) !void {
    if (out.json) return out.result(overview.items);
    if (out.quiet) {
        inline for (sections) |field| {
            for (@field(overview.items, field)) |row| try out.printId(row.id);
        }
        return;
    }
    var visible = overview;
    var shown: usize = 0;
    inline for (sections) |field| {
        const rows = &@field(visible.items, field);
        if (request.limit) |n| rows.* = rows.*[0..@min(rows.len, n - shown)];
        shown += rows.len;
    }
    if (shown == 0) return out.term.writer.writeAll(if (request.needs_me) "Nothing needs your attention.\n" else if (request.all) "No matching items in this project.\n" else "No matching tasks or suggestions.\n");
    try visible.printRows(out);
}

const Group = struct { heading: Str, rows: []Row, total: usize, counts: ?Record.Counts, kinds: []const Record.Kind };

fn openWork(overview: Overview, arena: mem.Allocator, r: api.Request) !Group {
    var rows: Rows = .empty;
    try rows.appendSlice(arena, overview.items.tasks);
    try rows.appendSlice(arena, overview.items.suggestions);
    mem.sort(Row, rows.items, {}, Row.newer);
    if (!r.descending) mem.reverse(Row, rows.items);
    return .{
        .heading = "Inbox",
        .rows = limited(rows, r),
        .total = overview.items.counts.tasks + overview.items.counts.suggestions,
        .counts = if (overview.summary) |summary| summary.records else null,
        .kinds = std.enums.values(Record.Kind),
    };
}

fn saved(p: Project, registry: ?Registry, r: api.Request, count: bool) !Group {
    const kinds: []const Record.Kind = &.{ .note, .fact, .rule };
    var counts: Record.Counts = undefined;
    const records = try index.list(p, .{
        .kind = r.kind,
        .current_only = true,
        .knowledge_only = true,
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

pub fn printGroups(overview: Overview, out: Output, p: Project, registry: ?Registry, r: api.Request) !void {
    const groups = [_]Group{
        try overview.openWork(p.arena, r),
        try saved(p, registry, r, overview.summary != null),
    };
    var list = out.list();
    const w = out.term.writer;
    list.key_width = 0;
    for (groups) |group| {
        for (group.rows) |row| list.measure(row.key(true));
    }
    var separate = false;
    for (groups) |group| {
        if (group.rows.len == 0 and group.counts == null) continue;
        if (separate) try w.writeByte('\n');
        separate = true;
        if (group.counts) |counts| {
            try list.typeCounts(group.heading, counts, group.kinds);
        } else try terminal.line(out.term, .bold, "{s}", .{group.heading});
        list.started = false;
        for (group.rows) |row| try list.typedRow(row.key(true), row.type, row.title, row.slug);
        const hidden = group.total - group.rows.len;
        if (hidden != 0) try terminal.line(out.term, .dim, "{d} more", .{hidden});
    }
    if (!separate) try w.writeAll("No matching tasks, suggestions or records.\n");
}

pub fn printRows(overview: Overview, out: Output) !void {
    var list = out.list();
    list.key_width = 0;
    inline for (sections) |field| {
        for (@field(overview.items, field)) |row| list.measure(row.key(out.tty));
    }
    inline for (sections) |field| {
        for (@field(overview.items, field)) |row| try list.typedRow(row.key(out.tty), row.type, row.title, row.slug);
    }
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
    const reader: api.Principal = .{ .name = "reader" };
    const plain = (try load(s, null, reader, .{ .op = .overview })).items;
    try testing.expectEqual(0, plain.records.len);
    try testing.expectEqual(0, plain.counts.records);
    try testing.expectEqual(1, plain.tasks.len);
    try testing.expectEqual(0, (try load(s, null, reader, .{ .op = .overview, .kind = .fact })).items.records.len);
    try testing.expectEqual(6, (try load(s, null, reader, .{ .op = .overview, .all = true })).items.records.len);
    try testing.expectEqual(2, (try load(s, null, reader, .{ .op = .overview, .all = true, .limit = 2 })).items.records.len);
}

test "the terminal view groups open work and saved knowledge with separate limits" {
    const testing = std.testing;
    var tmp: @import("TestProject.zig") = undefined;
    const p = try tmp.open();
    defer tmp.close();
    for (0..3) |_| _ = try p.createRecord(null, "Run checks", .task, "");
    for (0..4) |_| _ = try p.createRecord(null, "Result", .fact, "- TAGS: kept\n");
    const s = try State.open(p);
    defer s.close();
    try s.set("hosted", "1");
    const editor: api.Principal = .{ .name = "editor", .role = .editor };
    const body = try Record.render(p.arena, p.io, "Suggested result", .note, "");
    _ = try api.perform(s, null, .{ .name = "worker", .role = .worker }, .{ .op = .suggest, .text = body });
    try s.write("UPDATE events SET created=created+60 WHERE proposal IS NOT NULL", .{});
    var buf: [1024]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    const out: Output = .{ .term = .{ .writer = &w, .mode = .no_color }, .tty = true, .json = false };
    var request: api.Request = .{ .op = .overview, .limit = 1, .descending = true };
    try (try load(s, null, editor, request)).printGroups(out, p, null, request);
    const text = w.buffered();
    try testing.expect(mem.startsWith(u8, text, "Inbox  3 tasks · 1 note · 0 facts · 0 rules\ns-"));
    try testing.expect(mem.indexOf(u8, text, "[note]  Suggested result\n3 more\n\nRecords  0 notes · 4 facts · 0 rules\n") != null);
    try testing.expect(mem.endsWith(u8, text, "[fact]  Result\n3 more\n"));
    w.end = 0;
    request.tag = "kept";
    request.limit = 3;
    try (try load(s, null, editor, request)).printGroups(out, p, null, request);
    try testing.expect(mem.startsWith(u8, w.buffered(), "Records\n"));
    try testing.expect(mem.endsWith(u8, w.buffered(), "[fact]  Result\n1 more\n"));
    w.end = 0;
    request.tag = "missing";
    try (try load(s, null, editor, request)).printGroups(out, p, null, request);
    try testing.expectEqualStrings("No matching tasks, suggestions or records.\n", w.buffered());
}

test "shared lists use distinct short IDs even when the limit hides a matching prefix" {
    const testing = std.testing;
    var tmp: @import("TestProject.zig") = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const s = try State.open(p);
    defer s.close();
    try s.set("hosted", "1");
    const editor: api.Principal = .{ .name = "editor", .role = .editor };
    _ = try p.createRecord(null, "Run checks", .task, "- SLUG: checks\n");
    const body = try Record.render(p.arena, p.io, "Check the results", .task, "");
    for ([_]Str{ "s-123450000000", "s-123460000000" }) |id| {
        try s.write("INSERT INTO proposals VALUES(?,'worker',?,'pending',NULL,NULL)", .{ id, body });
    }
    const request: api.Request = .{ .op = .suggestions, .compact = true, .box = .inbox, .limit = 1 };
    const inbox = (try api.perform(s, null, editor, request)).overview.?;
    var buf: [256]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    const out: Output = .{ .term = .{ .writer = &w, .mode = .no_color }, .tty = true, .json = false };
    try inbox.printRows(out);
    try testing.expectEqualStrings("s-12345  [task]  Check the results\n", w.buffered());
    const ready: api.Request = .{ .op = .list, .ready = true, .compact = true };
    const tasks = (try api.perform(s, null, editor, ready)).overview.?;
    w.end = 0;
    try tasks.printRows(out);
    try testing.expectEqualStrings(try p.arena.print("{s}  [task]  Run checks · checks\n", .{tasks.items.tasks[0].id[0..4]}), w.buffered());
}

test "overview counts open tasks and visible incoming suggestions by type before the limit" {
    const testing = std.testing;
    var tmp: @import("TestProject.zig") = undefined;
    const p = try tmp.open();
    defer tmp.close();
    _ = try p.createRecord(null, "Run checks", .task, "");
    _ = try p.createRecord(null, "First result", .fact, "");
    _ = try p.createRecord(null, "Second result", .fact, "");
    const s = try State.open(p);
    defer s.close();
    try s.set("hosted", "1");
    const editor: api.Principal = .{ .name = "editor", .role = .editor };
    const worker: api.Principal = .{ .name = "worker", .role = .worker };
    for ([_]api.Principal{ editor, worker }) |author| {
        const body = try Record.render(p.arena, p.io, author.name, .fact, "");
        _ = try api.perform(s, null, author, .{ .op = .suggest, .text = body });
    }

    const body = try Record.render(p.arena, p.io, "Check the results", .task, "");
    _ = try api.perform(s, null, worker, .{ .op = .suggest, .text = body });
    const request: api.Request = .{ .op = .overview, .updated = true, .limit = 1 };
    const overview = try load(s, null, editor, request);
    try testing.expectEqual(Record.Counts.initDefault(0, .{ .task = 2, .fact = 1 }), overview.summary.?.records);
    var buffer: [1024]u8 = undefined;
    var w = std.Io.Writer.fixed(&buffer);
    var out: Output = .{ .term = .{ .writer = &w, .mode = .no_color }, .tty = true, .json = false };
    try overview.printGroups(out, p, null, request);
    try testing.expect(mem.startsWith(u8, w.buffered(), "Inbox  2 tasks · 0 notes · 1 fact · 0 rules\n"));
    w.end = 0;
    out.tty = false;
    try overview.print(out, request);
    try testing.expect(mem.startsWith(u8, w.buffered(), overview.items.tasks[0].id));
    try testing.expectEqual(1, mem.count(u8, w.buffered(), "\n"));
    const own = try load(s, null, worker, request);
    try testing.expectEqual(Suggestion.Counts{ .inbox = 0, .outbox = 0 }, own.summary.?.boxes.?);
    try testing.expectEqual(Record.Counts.initDefault(0, .{ .task = 1 }), own.summary.?.records);
    const reader = try load(s, null, .{ .name = "reader", .role = .reader }, request);
    w.end = 0;
    out.tty = true;
    try reader.printGroups(out, p, null, request);
    try testing.expect(mem.startsWith(u8, w.buffered(), "Inbox  1 task · 0 notes · 0 facts · 0 rules\n"));
    for ([_]api.Request{
        .{ .op = .overview, .all = true },
        .{ .op = .overview, .kind = .fact },
        .{ .op = .overview, .needs_me = true },
    }) |filtered| try testing.expect((try load(s, null, editor, filtered)).summary == null);
}

const lorebin = @import("lorebin");
const std = @import("std");
const mem = std.mem;
const Overview = lorebin.Overview;
const Options = Overview.Options;
const Output = @import("Output.zig");
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const terminal = @import("terminal.zig");
const State = lorebin.storage.State;
const Record = lorebin.Record;
const Suggestion = lorebin.storage.Suggestion;
const Str = []const u8;
const sections = .{ "tasks", "suggestions", "drafts", "records" };

fn key(row: Overview.Row, tty: bool) Str {
    return if (tty) row.short_id orelse row.id else row.id;
}

pub fn print(overview: Overview, out: Output, request: Options) !void {
    if (out.json) return out.result(overview.items);
    if (out.quiet) return printRows(overview, out);
    var visible = overview;
    var shown: usize = 0;
    inline for (sections) |field| {
        const rows = &@field(visible.items, field);
        if (request.limit) |n| rows.* = rows.*[0..@min(rows.len, n - shown)];
        shown += rows.len;
    }
    if (shown == 0) return out.term.writer.writeAll(if (request.needs_me) "Nothing needs your attention.\n" else if (request.all) "No matching items in this project.\n" else "No matching tasks or suggestions.\n");
    try printRows(visible, out);
}

pub fn printGroups(overview: Overview, out: Output, p: Project, registry: ?Registry, r: Options) !void {
    const groups = try overview.loadGroups(p, registry, r);
    var list = out.list();
    const w = out.term.writer;
    list.key_width = 0;
    for (groups) |group| {
        for (group.rows) |row| list.measure(key(row, true));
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
        for (group.rows) |row| try list.typedRow(key(row, true), row.type, row.title, row.slug);
        const hidden = group.total - group.rows.len;
        if (hidden != 0) try terminal.line(out.term, .dim, "{d} more", .{hidden});
    }
    if (!separate) try w.writeAll("No matching tasks, suggestions or records.\n");
}

pub fn printRows(overview: Overview, out: Output) !void {
    var groups: [sections.len][]const Overview.Row = undefined;
    inline for (sections, 0..) |field, i| groups[i] = @field(overview.items, field);
    return printSections(&groups, out);
}

pub fn printSections(groups: []const []const Overview.Row, out: Output) !void {
    if (out.quiet) {
        for (groups) |rows| {
            for (rows) |row| try out.printId(row.id);
        }
        return;
    }
    var list = out.list();
    list.key_width = 0;
    for (groups) |rows| {
        for (rows) |row| list.measure(key(row, out.tty));
    }
    for (groups) |rows| {
        for (rows) |row| try list.typedRow(key(row, out.tty), row.type, row.title, row.slug);
    }
}

test "the terminal view groups open work and saved knowledge with separate limits" {
    const testing = std.testing;
    var tmp: lorebin.testing.TestProject = undefined;
    const p = try tmp.open();
    defer tmp.close();
    for (0..3) |_| _ = try p.createRecord(null, "Run checks", .task, "");
    for (0..4) |_| _ = try p.createRecord(null, "Result", .fact, "- TAGS: kept\n");
    const s = try State.open(p);
    defer s.close();
    try s.set("hosted", "1");
    const editor: lorebin.Principal = .{ .name = "editor", .role = .editor };
    const body = try Record.render(p.arena, p.io, "Suggested result", .note, "");
    _ = try lorebin.Queue.init(s, null, .{ .name = "worker", .role = .worker }).submit(.{ .suggest = .{ .text = body } }, null);
    try s.write("UPDATE events SET created=created+60 WHERE proposal IS NOT NULL", .{});
    var buf: [1024]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    const out: Output = .{ .term = .{ .writer = &w, .mode = .no_color }, .tty = true, .json = false };
    var request: Options = .{ .limit = 1, .descending = true };
    try printGroups(try Overview.load(s, null, editor, request), out, p, null, request);
    const text = w.buffered();
    try testing.expect(mem.startsWith(u8, text, "Inbox  3 tasks · 1 note · 0 facts · 0 rules\ns-"));
    try testing.expect(mem.indexOf(u8, text, "[note]  Suggested result\n3 more\n\nRecords  0 tasks · 0 notes · 4 facts · 0 rules\n") != null);
    try testing.expect(mem.endsWith(u8, text, "[fact]  Result\n3 more\n"));
    w.end = 0;
    request.tag = "kept";
    request.limit = 3;
    try printGroups(try Overview.load(s, null, editor, request), out, p, null, request);
    try testing.expect(mem.startsWith(u8, w.buffered(), "Records\n"));
    try testing.expect(mem.endsWith(u8, w.buffered(), "[fact]  Result\n1 more\n"));
    w.end = 0;
    request.tag = "missing";
    try printGroups(try Overview.load(s, null, editor, request), out, p, null, request);
    try testing.expectEqualStrings("No matching tasks, suggestions or records.\n", w.buffered());
}

test "finishing a task moves it from Inbox to Records in the terminal" {
    const testing = std.testing;
    var tmp: lorebin.testing.TestProject = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const task = try p.createRecord(null, "Run checks", .task, "");
    const queue = try lorebin.Queue.open(p, null, .{ .name = "owner" });
    defer queue.close();
    const held = try queue.submit(.{ .claim = .{ .id = task.id } }, null);
    const request: Options = .{ .limit = 10, .descending = true };
    const before = (try queue.query(.{ .overview = request })).overview.?;
    const open = try before.loadGroups(p, null, request);
    try testing.expectEqualStrings(task.id, open[0].rows[0].id);
    try testing.expectEqual(0, open[1].total);
    _ = try queue.submit(.{ .finish = .{ .id = held.id.? } }, null);
    const after = (try queue.query(.{ .overview = request })).overview.?;
    const closed = try after.loadGroups(p, null, request);
    try testing.expectEqual(0, closed[0].total);
    try testing.expectEqual(1, closed[1].counts.?.get(.task));
    try testing.expectEqualStrings(task.id, closed[1].rows[0].id);
}

test "shared lists use distinct short IDs even when the limit hides a matching prefix" {
    const testing = std.testing;
    var tmp: lorebin.testing.TestProject = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const s = try State.open(p);
    defer s.close();
    try s.set("hosted", "1");
    const editor = lorebin.Queue.init(s, null, .{ .name = "editor", .role = .editor });
    _ = try p.createRecord(null, "Run checks", .task, "- SLUG: checks\n");
    const body = try Record.render(p.arena, p.io, "Check the results", .task, "");
    for ([_]Str{ "s-123450000000", "s-123460000000" }) |id| {
        try s.write("INSERT INTO proposals VALUES(?,'worker',?,'pending',NULL,NULL)", .{ id, body });
    }
    const request: lorebin.Query = .{ .suggestions = .{ .compact = true, .box = .inbox, .limit = 1 } };
    const inbox = (try editor.query(request)).overview.?;
    var buf: [256]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    const out: Output = .{ .term = .{ .writer = &w, .mode = .no_color }, .tty = true, .json = false };
    try printRows(inbox, out);
    try testing.expectEqualStrings("s-12345  [task]  Check the results\n", w.buffered());
    const ready: lorebin.Query = .{ .list = .{ .ready = true, .compact = true } };
    const tasks = (try editor.query(ready)).overview.?;
    w.end = 0;
    try printRows(tasks, out);
    try testing.expectEqualStrings(try p.arena.print("{s}  [task]  Run checks · checks\n", .{tasks.items.tasks[0].id[0..4]}), w.buffered());
}

test "overview counts open tasks and visible incoming suggestions by type before the limit" {
    const testing = std.testing;
    var tmp: lorebin.testing.TestProject = undefined;
    const p = try tmp.open();
    defer tmp.close();
    _ = try p.createRecord(null, "Run checks", .task, "");
    _ = try p.createRecord(null, "First result", .fact, "");
    _ = try p.createRecord(null, "Second result", .fact, "");
    const s = try State.open(p);
    defer s.close();
    try s.set("hosted", "1");
    const editor: lorebin.Principal = .{ .name = "editor", .role = .editor };
    const worker: lorebin.Principal = .{ .name = "worker", .role = .worker };
    for ([_]lorebin.Principal{ editor, worker }) |author| {
        const body = try Record.render(p.arena, p.io, author.name, .fact, "");
        _ = try lorebin.Queue.init(s, null, author).submit(.{ .suggest = .{ .text = body } }, null);
    }

    const body = try Record.render(p.arena, p.io, "Check the results", .task, "");
    _ = try lorebin.Queue.init(s, null, worker).submit(.{ .suggest = .{ .text = body } }, null);
    const request: Options = .{ .updated = true, .limit = 1 };
    const overview = try Overview.load(s, null, editor, request);
    try testing.expectEqual(Record.Counts.initDefault(0, .{ .task = 2, .fact = 1 }), overview.summary.?.records);
    var buffer: [1024]u8 = undefined;
    var w = std.Io.Writer.fixed(&buffer);
    var out: Output = .{ .term = .{ .writer = &w, .mode = .no_color }, .tty = true, .json = false };
    try printGroups(overview, out, p, null, request);
    try testing.expect(mem.startsWith(u8, w.buffered(), "Inbox  2 tasks · 0 notes · 1 fact · 0 rules\n"));
    w.end = 0;
    out.tty = false;
    try print(overview, out, request);
    try testing.expect(mem.startsWith(u8, w.buffered(), overview.items.tasks[0].id));
    try testing.expectEqual(1, mem.count(u8, w.buffered(), "\n"));
    const own = try Overview.load(s, null, worker, request);
    try testing.expectEqual(Suggestion.Counts{ .inbox = 0, .outbox = 0 }, own.summary.?.boxes.?);
    try testing.expectEqual(Record.Counts.initDefault(0, .{ .task = 1 }), own.summary.?.records);
    const reader = try Overview.load(s, null, .{ .name = "reader", .role = .reader }, request);
    w.end = 0;
    out.tty = true;
    try printGroups(reader, out, p, null, request);
    try testing.expect(mem.startsWith(u8, w.buffered(), "Inbox  1 task · 0 notes · 0 facts · 0 rules\n"));
    for ([_]Options{
        .{ .all = true },
        .{ .kind = .fact },
        .{ .needs_me = true },
    }) |filtered| try testing.expect((try Overview.load(s, null, editor, filtered)).summary == null);
}

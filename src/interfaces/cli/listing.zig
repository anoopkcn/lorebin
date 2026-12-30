const lorebin = @import("lorebin");
const std = @import("std");
const mem = std.mem;
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const State = lorebin.storage.State;
const Drafts = lorebin.storage.Drafts;
const Record = lorebin.Record;
const Overview = lorebin.Overview;
const Output = @import("Output.zig");
const List = Output.List;
const terminal = Output.terminal;
const Suggestion = lorebin.storage.Suggestion;
const index = lorebin.search.Index;
const similarity = lorebin.search.similar;
const Session = @import("Session.zig");
const arguments = @import("arguments.zig");
const checkout = arguments.checkout;
const invalid = arguments.invalid;
const Args = arguments.Args;
const Str = []const u8;

const overview_sections = .{ "tasks", "suggestions", "drafts", "records" };

fn rowKey(row: Overview.Row, tty: bool) terminal.Key {
    if (tty) if (row.short_id) |id| return .{ .text = id, .unique = row.unique_len };
    return .{ .text = row.id };
}

pub fn printOverview(overview: Overview.Result, out: Output, request: Overview.Options) !void {
    if (out.json) return out.result(overview.items);
    if (out.quiet) return printRows(overview, out);
    var visible = overview;
    var shown: usize = 0;
    inline for (overview_sections) |field| {
        const rows = &@field(visible.items, field);
        if (request.limit) |n| rows.* = rows.*[0..@min(rows.len, n - shown)];
        shown += rows.len;
    }
    if (shown == 0) return out.term.writer.writeAll(if (request.needs_me) "Nothing needs your attention.\n" else "No matching items in this project.\n");
    try printRows(visible, out);
}

pub fn printGroups(overview: Overview.Result, out: Output, p: Project, registry: ?Registry, r: Overview.Options) !void {
    const groups = try Overview.loadGroups(overview, p, registry, r);
    var list = out.list();
    const w = out.term.writer;
    list.key_width = 0;
    for (groups) |group| {
        for (group.rows) |row| list.measure(rowKey(row, out.tty).text);
    }
    var hiding: usize = 0;
    for (groups) |group| hiding += @intFromBool(group.total != group.rows.len);
    var separate = false;
    for (groups) |group| {
        if (group.rows.len == 0 and group.counts == null) continue;
        if (separate) try w.writeByte('\n');
        separate = true;
        if (group.counts) |counts| {
            try list.typeCounts(group.heading, counts, group.kinds);
        } else try w.print("{s}\n", .{group.heading});
        for (group.rows) |row| try list.typedRow(rowKey(row, out.tty), row.type, row.title, row.slug);
        const hidden = group.total - group.rows.len;
        if (hidden == 0) continue;
        hiding -= 1;
        try printMore(out, hidden, hiding == 0);
    }
    if (!separate) try w.writeAll("No matching tasks, suggestions or records.\n");
}

fn printMore(out: Output, hidden: usize, last: bool) !void {
    try out.term.writer.writeByte('\n');
    try terminal.line(out.term, .dim, "{d} more.{s}", .{ hidden, if (last) " Use --limit to show more." else "" });
}

pub fn printRows(overview: Overview.Result, out: Output) !void {
    var groups: [overview_sections.len][]const Overview.Row = undefined;
    inline for (overview_sections, 0..) |field, i| groups[i] = @field(overview.items, field);
    return printSections(&groups, out);
}

fn printSections(groups: []const []const Overview.Row, out: Output) !void {
    if (out.quiet) {
        for (groups) |rows| {
            for (rows) |row| try out.printId(row.id);
        }
        return;
    }
    var list = out.list();
    list.key_width = 0;
    for (groups) |rows| {
        for (rows) |row| list.measure(rowKey(row, out.tty).text);
    }
    for (groups) |rows| {
        for (rows) |row| try list.typedRow(rowKey(row, out.tty), row.type, row.title, row.slug);
    }
}

pub fn listDrafts(c: Session, out: Output, limit: ?usize) !void {
    const s = c.state;
    if (!out.json and !out.quiet) {
        var overview: Overview.Result = .{};
        try Overview.addDrafts(&overview, s, c.init, .{ .limit = limit });
        return printRows(overview, out);
    }
    const items = try Drafts.list(s, limit);
    if (out.json) return out.result(items);
    for (items) |item| try out.printId(item.id);
}

pub fn runList(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    const arena = project.arena;
    const kind = try args.recordType();
    const all = args.remove("--all") != null;
    const reverse = args.remove("--reverse") != null;
    const tag = try args.option("--tag");
    const path = if (try args.option("--file")) |v| try arguments.recordPath(arena, v) else null;
    if (args.topic == .suggestion) {
        var statuses: Suggestion.Statuses = .empty;
        while (try args.option("--status")) |name| {
            statuses.insert(std.meta.stringToEnum(Suggestion.Status, name) orelse return invalid("Use pending, accepting, accepted, dismissed or withdrawn for suggestion status.", .{}));
        }
        const has_box = args.flagIndex("--inbox") != null or args.flagIndex("--outbox") != null;
        const box: ?Suggestion.Box = if (has_box) try args.action(Suggestion.Box, null) else null;
        const by_status = statuses.count() != 0;
        if (all and by_status) return invalid("Choose either --all or --status.", .{});
        const inbox = box == .inbox and !by_status;
        const updated = inbox and args.remove("--updated") != null;
        const limit = try args.listLimit(out, all or box == .inbox);
        try args.done();
        const here = project.id;
        var filter: Suggestion.ListFilter = .{ .box = box, .kind = kind };
        if (by_status) filter.statuses = statuses;
        const client = try Session.from(init, project, args.*);
        defer client.close();
        if (inbox) return listInbox(client, out, .{
            .kind = kind,
            .tag = tag,
            .file = path,
            .limit = limit,
            .descending = !reverse,
            .updated = updated,
        });
        if (try client.shared()) {
            var request: lorebin.commands.Suggestions = .{
                .box = box,
                .kind = kind,
                .tag = tag,
                .file = path,
                .limit = limit,
                .descending = !reverse,
            };
            if (statuses.count() < 2) {
                var each = statuses.iterator();
                if (each.next()) |status| request.status = @tagName(status);
                return displaySuggestions(out, try client.queryForOutput(out, .{ .suggestions = request }));
            }
            request.all = true;
            request.limit = null;
            const reply = try client.query(.{ .suggestions = request });
            var rows: std.ArrayList(lorebin.Reply.Suggestion) = .empty;
            for (reply.suggestions) |row| {
                const status = std.meta.stringToEnum(Suggestion.Status, row.status) orelse return error.InvalidResponse;
                if (!statuses.contains(status)) continue;
                try rows.append(arena, row);
                if (limit == rows.items.len) break;
            }
            return displaySuggestions(out, .{ .suggestions = rows.items });
        }
        const r = try checkout.registry(init, project, false);
        defer r.close();
        const items = try Suggestion.list(r, here, filter);
        if (out.json) for (items) |*item| try item.loadOutcome(r, project);
        var filtered: std.ArrayList(Suggestion.View) = .empty;
        for (0..items.len) |i| {
            const item = &items[if (reverse) items.len - 1 - i else i];
            if (tag != null or path != null) {
                const header = try item.asRecord(project);
                if (tag) |v| if (!Record.contains(header.tags, v) and !Record.contains(item.local_tags, v)) continue;
                if (path) |v| if (!Record.contains(header.files, v)) continue;
            }
            try filtered.append(arena, item.view(here));
            if (limit == filtered.items.len) break;
        }
        if (out.json) return out.result(filtered.items);
        var list = out.list();
        if (out.tty and !out.quiet and filtered.items.len > 0) list.abbreviate(project, r, filtered.items);
        for (filtered.items) |entry| {
            const item = entry.item;
            if (out.quiet) try out.printId(item.id) else try list.typedRow(list.displayKey(item.id), item.type, item.title, item.slug);
        }
        return;
    }
    const updated = args.remove("--updated") != null;
    const limit = try args.listLimit(out, all);
    try args.done();
    const show_counts = out.tty and !out.quiet and kind == null and tag == null and path == null;
    var counts: Record.Counts = undefined;
    const records = try index.list(project, .{
        .kind = kind,
        .task_status = "CLOSED",
        .current_only = !all,
        .descending = !reverse,
        .sort_by = if (updated) .updated else .created,
        .tag = tag,
        .file = path,
        .limit = limit,
        .counts_by_kind = if (show_counts) &counts else null,
    });
    if (out.json) return out.result(records);
    if (show_counts) try out.list().typeCounts("Records", counts, std.enums.values(Record.Kind));
    try printRecordRows(init, project, out, records);
    if (!show_counts) return;
    var total: usize = 0;
    for (counts.values) |count| total += count;
    if (total > records.len) try printMore(out, total - records.len, true);
}

const InboxItem = union(enum) {
    task: *const Overview.Row,
    local: Suggestion.View,
    shared: lorebin.Reply.Suggestion,

    pub fn jsonStringify(item: InboxItem, writer: *std.json.Stringify) !void {
        switch (item) {
            inline else => |value| try writer.write(value),
        }
    }
};

fn listInbox(client: Session, out: Output, options: Overview.Options) !void {
    const p = client.state.project;
    const reg = if (try client.shared()) null else try checkout.registry(client.init, p, false);
    defer if (reg) |r| r.close();
    const request: lorebin.Query = .{ .overview = options };
    const reply = if (reg) |r| blk: {
        if (out.json) try r.write("BEGIN", .{});
        break :blk try lorebin.Queue.init(client.state, r, .{ .name = client.actor }).query(request);
    } else try client.query(request);
    const view = reply.overview orelse return error.InvalidResponse;
    const rows = (try view.inbox(p.arena, options)).rows;
    if (!out.json) return printSections(&.{rows}, out);
    var local: std.StringHashMapUnmanaged(Suggestion.View) = .empty;
    if (reg) |r| {
        if (view.items.suggestions.len != 0) {
            const items = try Suggestion.list(r, p.id, .{ .box = .inbox, .kind = options.kind });
            for (items) |*item| try local.put(p.arena, item.id, item.view(p.id));
        }
    }
    const result = try p.arena.alloc(InboxItem, rows.len);
    for (rows, result) |*row, *item| {
        item.* = if (row.direction == null)
            .{ .task = row }
        else if (reg != null)
            .{ .local = local.get(row.id) orelse return error.InvalidResponse }
        else
            .{ .shared = .{
                .id = row.id,
                .title = row.title,
                .actor = row.actor orelse return error.InvalidResponse,
                .kind = row.type,
                .status = row.status orelse return error.InvalidResponse,
                .record = row.record_id,
            } };
    }
    try out.result(result);
}

pub fn printRecordRows(init: std.process.Init, project: Project, out: Output, records: []const Record.Summary) !void {
    if (out.quiet) {
        for (records) |rec| try out.printId(rec.id);
        return;
    }
    var list = out.list();
    if (out.tty and records.len > 0) {
        const registry = Registry.openLocal(init, project);
        defer if (registry) |r| r.close();
        list.abbreviate(project, registry, records);
    }
    for (records) |item| try list.recordRow(item);
}

fn printSimilarMatch(m: similarity.Match, arena: mem.Allocator, list: *List) !void {
    const h = m.best;
    const multiple = m.revisions.items.len > 1;
    if (h.suggestion) |s| {
        try list.suggestion(s.*, .inbox, .brief, try Suggestion.formatSender(arena, s.state.sender, s.sender_name));
    } else try list.header(h.id, if (multiple) @tagName(h.type) else List.recordLabel(h.type, h.status), h.title, null);
    try list.idField("Project", m.project.id);
    if (h.suggestion != null) return list.field("Matched", try mem.join(arena, ", ", h.reasons));
    for (m.revisions.items, 0..) |rev, i| {
        const item = rev.hit;
        if (multiple) {
            const hash = item.revision.?;
            try list.idField("Revision", hash[0..@min(12, hash.len)]);
            if (item.type != h.type) try list.field("Type", @tagName(item.type));
            if (i != 0 and !mem.eql(u8, item.title, h.title)) try list.field("Title", item.title);
        }
        if (item.status) |status| {
            if (multiple or item.type != .task) try list.field("Status", status);
        }
        if (item.reasons.len != 0) {
            try list.field("Matched", try mem.join(arena, ", ", item.reasons));
        } else try list.field("Related", "Same record ID in another checkout");
        for (rev.locations.items) |loc| {
            const label = if (loc.branch) |branch| try arena.print("{s} ({s})", .{ loc.root, branch }) else loc.root;
            try list.field("Checkout", label);
        }
    }
}

pub fn printSimilar(init: std.process.Init, current: ?Project, registry: ?Registry, request: similarity.Request, out: Output) !void {
    var resolved = request;
    if (resolved.selection.mode == .projects) try resolved.selection.resolve(registry orelse return error.ProjectUnavailable);
    const result = try similarity.find(init, current, registry, resolved);
    if (out.json) return out.writeJson(.{
        .version = Output.json_version,
        .result = result.matches,
        .incomplete = result.skipped.len != 0,
        .skipped = result.skipped,
    });
    var list = out.list();
    list.spaced = true;
    for (result.matches) |match| list.measure(match.best.id);
    for (result.matches) |match| try printSimilarMatch(match, init.arena.allocator(), &list);
}

pub fn displaySuggestions(out: Output, reply: lorebin.Reply) !void {
    if (out.json) return out.result(reply.suggestions);
    if (reply.overview) |view| return printRows(view, out);
    var list = out.list();
    for (reply.suggestions) |row| {
        if (out.quiet) try out.printId(row.id) else try list.typedRow(.{ .text = row.id }, row.kind, row.title, null);
    }
}

pub fn displayAccepted(out: Output, reply: lorebin.Reply, dry_run: bool) !void {
    if (out.json) return out.result(reply.suggestions);
    const list = out.list();
    for (reply.suggestions) |row| {
        if (out.quiet) {
            try out.printId(row.id);
        } else if (dry_run) {
            try out.announce("Would accept", .yellow, row.id, @tagName(row.kind), row.title);
        } else if (!out.tty) {
            try out.printId(row.record orelse row.id);
            continue;
        } else try out.announce("Accepted", .green, row.record orelse row.id, @tagName(row.kind), row.title);
        if (!out.quiet) try list.idField("From", row.actor);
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
    var request: Overview.Options = .{ .limit = 1, .descending = true };
    try printGroups(try Overview.load(s, null, editor, request), out, p, null, request);
    const text = w.buffered();
    try testing.expect(mem.startsWith(u8, text, "Inbox 3 tasks · 1 note · 0 facts · 0 rules\ns-"));
    try testing.expect(mem.indexOf(u8, text, "[note] Suggested result\n\n3 more.\n\nRecords 0 tasks · 0 notes · 4 facts · 0 rules\n") != null);
    try testing.expect(mem.endsWith(u8, text, "[fact] Result\n\n3 more. Use --limit to show more.\n"));
    w.end = 0;
    request.tag = "kept";
    request.limit = 3;
    try printGroups(try Overview.load(s, null, editor, request), out, p, null, request);
    try testing.expect(mem.startsWith(u8, w.buffered(), "Records\n"));
    try testing.expect(mem.endsWith(u8, w.buffered(), "[fact] Result\n\n1 more. Use --limit to show more.\n"));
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
    const request: Overview.Options = .{ .limit = 10, .descending = true };
    const before = (try queue.query(.{ .overview = request })).overview.?;
    const open = try Overview.loadGroups(before, p, null, request);
    try testing.expectEqualStrings(task.id, open[0].rows[0].id);
    try testing.expectEqual(0, open[1].total);
    _ = try queue.submit(.{ .finish = .{ .id = held.id.? } }, null);
    const after = (try queue.query(.{ .overview = request })).overview.?;
    const closed = try Overview.loadGroups(after, p, null, request);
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
        try s.write("INSERT INTO proposals(id,actor,body,status,record,reason) VALUES(?,'worker',?,'pending',NULL,NULL)", .{ id, body });
    }
    const request: lorebin.Query = .{ .suggestions = .{ .compact = true, .box = .inbox, .limit = 1 } };
    const inbox = (try editor.query(request)).overview.?;
    var buf: [256]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    const out: Output = .{ .term = .{ .writer = &w, .mode = .no_color }, .tty = true, .json = false };
    try printRows(inbox, out);
    try testing.expectEqualStrings("s-12345 [task] Check the results\n", w.buffered());
    const wire = try std.json.Stringify.valueAlloc(p.arena, inbox, .{});
    try testing.expect(mem.find(u8, wire, "\"short_id\":\"s-12345\"") != null and mem.find(u8, wire, "unique_len") == null);
    const ready: lorebin.Query = .{ .list = .{ .ready = true, .compact = true } };
    const tasks = (try editor.query(ready)).overview.?;
    w.end = 0;
    try printRows(tasks, out);
    try testing.expectEqualStrings(try p.arena.print("{s} [task] Run checks · checks\n", .{tasks.items.tasks[0].id[0..4]}), w.buffered());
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
    const request: Overview.Options = .{ .updated = true, .limit = 1 };
    const overview = try Overview.load(s, null, editor, request);
    try testing.expectEqual(Record.Counts.initDefault(0, .{ .task = 2, .fact = 1 }), overview.summary.?.records);
    var buffer: [1024]u8 = undefined;
    var w = std.Io.Writer.fixed(&buffer);
    var out: Output = .{ .term = .{ .writer = &w, .mode = .no_color }, .tty = true, .json = false };
    try printGroups(overview, out, p, null, request);
    try testing.expect(mem.startsWith(u8, w.buffered(), "Inbox 2 tasks · 0 notes · 1 fact · 0 rules\n"));
    w.end = 0;
    out.tty = false;
    try printOverview(overview, out, request);
    try testing.expect(mem.startsWith(u8, w.buffered(), overview.items.tasks[0].id));
    try testing.expectEqual(1, mem.count(u8, w.buffered(), "\n"));
    const own = try Overview.load(s, null, worker, request);
    try testing.expectEqual(Record.Counts.initDefault(0, .{ .task = 1 }), own.summary.?.records);
    const reader = try Overview.load(s, null, .{ .name = "reader", .role = .reader }, request);
    w.end = 0;
    out.tty = true;
    try printGroups(reader, out, p, null, request);
    try testing.expect(mem.startsWith(u8, w.buffered(), "Inbox 1 task · 0 notes · 0 facts · 0 rules\n"));
    for ([_]Overview.Options{
        .{ .all = true },
        .{ .kind = .fact },
        .{ .needs_me = true },
    }) |filtered| try testing.expect((try Overview.load(s, null, editor, filtered)).summary == null);
}

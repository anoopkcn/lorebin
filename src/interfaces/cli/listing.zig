const checkout = @import("checkout.zig");
const lorebin = @import("lorebin");
const std = @import("std");
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const Record = lorebin.Record;
const Output = @import("Output.zig");
const OverviewOutput = @import("OverviewOutput.zig");
const Suggestion = lorebin.storage.Suggestion;
const index = lorebin.search.Index;
const similarity = lorebin.search.similar;
const arguments = @import("arguments.zig");
const invalid = arguments.invalid;
const Args = arguments.Args;

pub fn runList(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    const arena = project.arena;
    const kind = try args.recordType();
    const all = args.remove("--all") != null;
    const reverse = args.remove("--reverse") != null;
    const tag = try args.option("--tag");
    const path = if (try args.option("--file")) |v| try arguments.recordPath(arena, v) else null;
    if (args.topic == .suggestion) {
        const box = try args.action(Suggestion.Box, null);
        const status = try args.once("--status");
        if (all and status != null) return invalid("Choose either --all or --status.", .{});
        const inbox = box == .inbox and status == null;
        const updated = inbox and args.remove("--updated") != null;
        const limit = try args.listLimit(out, all or box == .inbox);
        try args.done();
        const here = project.id;
        const filter: Suggestion.ListFilter = .{
            .box = box,
            .kind = kind,
            .all = all,
            .status = if (status) |v| std.meta.stringToEnum(Suggestion.Status, v) orelse return invalid("Use pending, accepting, accepted, dismissed or withdrawn for suggestion status.", .{}) else null,
        };
        const client = try args.session(init, project);
        defer client.close();
        if (inbox) return listInbox(client, out, .{
            .kind = kind,
            .tag = tag,
            .file = path,
            .limit = limit,
            .descending = !reverse,
            .updated = updated,
            .archived_inbox = all,
        });
        if (try client.shared()) return displaySuggestions(out, .list, try client.queryForOutput(out, .{ .suggestions = .{
            .box = box,
            .kind = kind,
            .all = all,
            .status = status,
            .tag = tag,
            .file = path,
            .limit = limit,
            .descending = !reverse,
        } }));
        const r = try checkout.registry(init, project, false);
        defer r.close();
        const items = try Suggestion.list(r, here, filter);
        var filtered: std.ArrayList(Suggestion.View) = .empty;
        for (0..items.len) |i| {
            const item = &items[if (reverse) items.len - 1 - i else i];
            if (tag != null or path != null) {
                const header = try item.asRecord(project);
                if (tag) |v| if (!lorebin.Record.contains(header.tags, v) and !lorebin.Record.contains(item.local_tags, v)) continue;
                if (path) |v| if (!lorebin.Record.contains(header.files, v)) continue;
            }
            try filtered.append(arena, item.view(here));
            if (limit == filtered.items.len) break;
        }
        if (out.json) return out.result(filtered.items);
        var list = out.list();
        if (out.tty and !out.quiet and filtered.items.len > 0) list.abbreviate(project, r, filtered.items);
        for (filtered.items) |entry| {
            const item = entry.item;
            if (out.quiet) try out.printId(item.id) else try list.typedRow(item.id, item.type, item.title, item.slug);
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
    if (show_counts) {
        try out.list().typeCounts(null, counts, std.enums.values(Record.Kind));
        if (records.len > 0) try out.term.writer.writeByte('\n');
    }
    try printRecordRows(init, project, out, records);
}

const InboxItem = union(enum) {
    task: *const lorebin.Overview.Row,
    local: Suggestion.View,
    shared: lorebin.Reply.Suggestion,

    pub fn jsonStringify(item: InboxItem, writer: *std.json.Stringify) !void {
        switch (item) {
            inline else => |value| try writer.write(value),
        }
    }
};

fn listInbox(client: @import("Session.zig"), out: Output, options: lorebin.Overview.Options) !void {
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
    if (!out.json) return OverviewOutput.printSections(&.{rows}, out);
    var local: std.StringHashMapUnmanaged(Suggestion.View) = .empty;
    if (reg) |r| {
        if (view.items.suggestions.len != 0) {
            const items = try Suggestion.list(r, p.id, .{ .box = .inbox, .kind = options.kind, .all = options.archived_inbox });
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
    for (result.matches) |match| try @import("RecallOutput.zig").similar(match, init.arena.allocator(), &list);
}

pub fn displaySuggestions(out: Output, action: enum { list, process }, reply: lorebin.Reply) !void {
    if (out.json) return out.result(reply.suggestions);
    if (reply.overview) |view| return OverviewOutput.printRows(view, out);
    var list = out.list();
    for (reply.suggestions) |row| {
        if (out.quiet) {
            try out.printId(row.id);
        } else if (action == .list) {
            try list.typedRow(row.id, row.kind, row.title, null);
        } else try out.term.writer.print("{s}  {s}  {s}  {s}\n", .{ row.id, row.status, row.actor, row.title });
    }
}

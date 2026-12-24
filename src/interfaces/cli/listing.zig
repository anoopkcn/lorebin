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
    const limit = try args.listLimit(out);
    if (args.topic == .suggestion) {
        const box = try args.action(Suggestion.Box, null);
        const status = try args.once("--status");
        if (all and status != null) return invalid("Choose either --all or --status.", .{});
        try args.done();
        const here = project.id orelse return error.LegacyProject;
        const filter: Suggestion.ListFilter = .{
            .box = box,
            .kind = kind,
            .all = all,
            .status = if (status) |v| std.meta.stringToEnum(Suggestion.Status, v) orelse return invalid("Use pending, accepting, accepted, dismissed or withdrawn for suggestion status.", .{}) else null,
        };
        const client = try args.session(init, project);
        defer client.close();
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
                if (tag) |v| if (!index.contains(header.tags, v) and !index.contains(item.local_tags, v)) continue;
                if (path) |v| if (!index.contains(header.files, v)) continue;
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
    for (records) |item| try list.typedRow(item.id, item.type, item.title, item.slug);
}

pub fn printSimilar(init: std.process.Init, current: ?Project, registry: ?Registry, request: similarity.Request, out: Output) !void {
    var resolved = request;
    if (resolved.selection.mode == .projects) try resolved.selection.resolve(registry orelse return error.ProjectUnavailable);
    const result = try similarity.find(init, current, registry, resolved);
    if (out.json) return out.writeJson(.{
        .version = 1,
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

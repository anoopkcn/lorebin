const lorebin = @import("lorebin");
const std = @import("std");
const mem = std.mem;
const graph = lorebin.search.graph;
const List = @import("List.zig");
const Output = @import("Output.zig");
const terminal = @import("terminal.zig");
const Record = lorebin.Record;
const Node = graph.Node;
const Str = []const u8;

fn printNode(node: Node, arena: mem.Allocator, list: *List) !void {
    try list.details(arena, node.record, node);
    if (node.via) |via| try list.field("Via", try via.describe(arena));
    if (node.summary) |text| try list.field("Summary", text);
    if (node.content.evidence) |text| try list.field("Evidence", text);
    if (node.lifecycle != .closed) {
        if (node.content.next) |text| try list.field("Next step", text);
    }
    try list.field("State", try arena.print("{t}, {t}", .{ node.lifecycle, node.applicability }));
    try list.assessment(arena, node.check);
    for (node.assessments) |row| {
        const scope = if (row.applicability) |value| try arena.print(", {t}", .{value}) else "";
        try list.field("Assessment", try arena.print("{t} ({t}{s}) by {s} on {s}", .{ row.judgment, row.standing, scope, row.reviewer, mem.sliceTo(row.note, '@') }));
    }
    try list.replacements(node.superseded_by);
    try list.links(arena, node.links);
}

pub fn printTrace(out: Output, arena: mem.Allocator, result: graph.Result, brief: bool, leads: ?[]const lorebin.search.recall.Lead) !void {
    if (out.json) {
        if (leads) |items| {
            if (brief) return out.result(.{ .matches = try result.briefMatches(arena), .omitted = result.omitted, .leads = items });
            return out.result(.{ .attention = result.attention, .resolution = result.resolution, .matches = result.matches, .omitted = result.omitted, .leads = items });
        }
        if (brief) return out.result(.{ .matches = try result.briefMatches(arena), .omitted = result.omitted });
        return out.result(result);
    }
    if (out.quiet) {
        for (result.matches) |node| try out.printId(node.record.id);
        return;
    }
    var list = out.list();
    if (result.matches.len == 0) return;
    var children: std.StringHashMapUnmanaged(std.ArrayList(usize)) = .empty;
    var tree = TraceTree{ .arena = arena, .term = list.term, .columns = list.columns, .brief = brief };
    var max_depth: usize = 0;
    for (result.matches, 0..) |node, i| {
        max_depth = @max(max_depth, node.depth);
        tree.id_width = @max(tree.id_width, node.depth * 4 + node.record.id.len);
        tree.label_width = @max(tree.label_width, tree.label(node.record).len);
        const edge = node.via orelse continue;
        const parent = if (mem.eql(u8, edge.source, node.record.id)) edge.target else edge.source;
        const group = try children.getOrPutValue(arena, parent, .empty);
        try group.value_ptr.append(arena, i);
    }

    const remaining = try arena.alloc([]const usize, max_depth + 1);
    remaining[0] = &.{0};
    var depth: usize = 0;
    while (true) {
        const siblings = remaining[depth];
        if (siblings.len == 0) {
            if (depth == 0) break;
            depth -= 1;
            continue;
        }
        remaining[depth] = siblings[1..];
        const node = &result.matches[siblings[0]];
        try tree.row(node, remaining[1 .. depth + 1]);
        if (children.get(node.record.id)) |group| {
            depth += 1;
            remaining[depth] = group.items;
        }
    }
    list.started = true;
    try list.omitted(result.omitted, .record, false);
    if (leads) |items| {
        list.spaced = true;
        try @import("RecallOutput.zig").textLeads(items, arena, &list, brief);
    }
}

pub fn print(out: Output, arena: mem.Allocator, result: graph.Result) !void {
    if (out.json) return out.result(result);
    var list = out.list();
    for (result.attention) |notice| try @import("RecallOutput.zig").notice(notice, arena, &list);
    if (result.resolution) |choice| try printChoice(choice, arena, &list);
    list.spaced = true;
    for (result.matches) |node| try printNode(node, arena, &list);
    try list.omitted(result.omitted, .record, false);
    if (result.matches.len == 0) try list.term.writer.writeAll("No matching records.\n");
}

const TraceTree = struct {
    arena: mem.Allocator,
    term: std.Io.Terminal,
    columns: usize,
    brief: bool,
    id_width: usize = 0,
    label_width: usize = 7,

    const Path = []const []const usize;

    fn label(tree: TraceTree, record: Record.Summary) Str {
        if (record.type == .task and record.disposition == .unavailable) return "outcome unknown";
        if (record.disposition) |state| return @tagName(state);
        return if (tree.brief) @tagName(record.type) else List.recordLabel(record.type, record.status);
    }

    fn indent(tree: TraceTree, path: Path) !void {
        for (path) |others| try terminal.write(tree.term, .dim, if (others.len == 0) "    " else "│   ");
    }

    fn line(tree: TraceTree, path: Path, color: ?std.Io.Terminal.Color, text: Str) !void {
        const margin = path.len * 4;
        const available = tree.columns -| margin;
        const width = if (color == null) terminal.titleWidth(text, available) else available;
        var rest = text;
        while (rest.len > 0) {
            try tree.indent(path);
            const end = if (width > 0) terminal.lineEnd(rest, margin, margin + width) else rest.len;
            try terminal.write(tree.term, color, rest[0..end]);
            try tree.term.writer.writeByte('\n');
            rest = mem.trimStart(u8, rest[end..], " \t");
        }
    }

    fn heading(tree: TraceTree, node: *const Node, path: Path) !void {
        const record = node.record;
        const depth = path.len;
        if (depth > 0) {
            const ancestors = path[0 .. depth - 1];
            if (depth == 1 or !tree.brief) {
                try tree.indent(ancestors);
                try terminal.line(tree.term, .dim, "│", .{});
            }
            try tree.indent(ancestors);
            try terminal.write(tree.term, .dim, if (path[depth - 1].len == 0) "└── " else "├── ");
        }
        const term = tree.term;
        const used = depth * 4 + record.id.len;
        const name = tree.label(record);
        const narrow = tree.columns != 0 and tree.id_width + tree.label_width + "  []  Starting memory".len > tree.columns;
        const width = if (narrow) used else tree.id_width;
        const gap = if (narrow) 2 else tree.label_width - name.len + 2;
        try terminal.write(term, terminal.id_color, record.id);
        try term.writer.splatByteAll(' ', width - used + 2);
        try term.writer.print("[{s}]", .{name});
        const steps = if (depth == 0) "Starting memory" else try tree.arena.print("{d} step{s}", .{ depth, if (depth == 1) "" else "s" });
        const end = width + name.len + 4 + gap + steps.len;
        if (tree.columns != 0 and end > tree.columns) {
            try term.writer.writeByte('\n');
            try tree.indent(path);
        } else try term.writer.splatByteAll(' ', gap);
        try terminal.write(term, if (depth == 0) .bold else .dim, steps);
        if (tree.brief) return term.writer.writeByte('\n');
        const edge = node.via orelse return term.writer.writeByte('\n');
        const arrow: Str = if (mem.eql(u8, edge.source, record.id)) "←" else "→";
        const relation = try edge.properties.describe(tree.arena, edge.relation);
        const link = try tree.arena.print("{s} {s}", .{ arrow, relation });
        const space: usize = if (depth == 1) 4 else 3;
        if (tree.columns != 0 and terminal.endColumn(link, end + space) > tree.columns) {
            try term.writer.writeByte('\n');
            return tree.line(path, .green, link);
        }
        try term.writer.splatByteAll(' ', space);
        try terminal.line(term, .green, "{s}", .{link});
    }

    fn row(tree: TraceTree, node: *const Node, path: Path) !void {
        try tree.heading(node, path);
        if (tree.brief) return;
        const record = node.record;
        const title = if (record.slug) |slug| try tree.arena.print("{s} · {s}", .{ record.title, slug }) else record.title;
        try tree.line(path, null, title);
        if (record.type != .task) {
            if (record.status) |status| try tree.line(path, .yellow, status);
        }
        if (record.conflicts_with) |id| try tree.line(path, .yellow, try tree.arena.print("Conflicts with: {s}", .{id}));
        if (node.applicability != .matches) try tree.line(path, .yellow, try tree.arena.print("Context: {t}", .{node.applicability}));
        for (node.superseded_by) |id| try tree.line(path, .yellow, try tree.arena.print("Superseded by: {s}", .{id}));
    }
};

fn printChoice(result: graph.Choice, arena: mem.Allocator, list: *List) !void {
    var heading: List = .{ .term = list.term, .columns = list.columns, .key_width = 0 };
    try heading.item(result.subject, @tagName(result.status), switch (result.status) {
        .resolved => .green,
        .unknown => .dim,
        else => .yellow,
    }, if (result.data) |d| d.bytes else null);
    if (result.missing.len != 0) try list.warningField("Missing context", try mem.join(arena, ", ", result.missing), null);
    switch (result.status) {
        .resolved => for (result.fallbacks) |f| try list.field("Fallback", try arena.print("{s} authorized by {s} on {s}", .{ f.base, f.action, f.rule })),
        .unknown => if (result.missing.len == 0) try list.field("Reason", "No approved rule applies."),
        .conflict => try list.warningField("Reason", "Applicable rules disagree. No value selected.", null),
        .paused => try list.warningField("Reason", "The applicable rule is on hold.", null),
        .withdrawn => try list.warningField("Reason", "The applicable approval was withdrawn.", null),
        .review => try list.warningField("Reason", "Review the exception and its base approval.", null),
        .blocked => try list.warningField("Reason", "A rule explicitly blocks automatic selection.", null),
        .unavailable => try list.warningField("Reason", "The base approval is unavailable.", null),
    }
    list.started = true;
    list.spaced = true;
}

pub fn printResolution(out: Output, arena: mem.Allocator, result: graph.Resolution) !void {
    if (out.json) return out.result(result);
    var list = out.list();
    try printChoice(result.choice, arena, &list);
    for (result.candidates) |node| try printNode(node, arena, &list);
}

const lorebin = @import("lorebin");
const Session = @import("Session.zig");
const std = @import("std");
const mem = std.mem;
const Output = @import("Output.zig");
const List = Output.List;
const terminal = Output.terminal;
const diagnostic = Output.diagnostic;
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const Suggestion = lorebin.storage.Suggestion;
const Record = lorebin.Record;
const index = lorebin.search.Index;
const source = lorebin.search.source;
const evidence = lorebin.storage.evidence;
const graph = lorebin.search.graph;
const memory = lorebin.search.recall;
const excerpt = memory.excerpt;
const Str = []const u8;
const Color = std.Io.Terminal.Color;
const arguments = @import("arguments.zig");
const checkout = arguments.checkout;
const listing = @import("listing.zig");
const records = @import("records.zig");
const invalid = arguments.invalid;
const Args = arguments.Args;
const Item = Session.Item;
const eq = arguments.eq;

const Show = struct {
    arena: mem.Allocator,
    term: std.Io.Terminal,
    columns: usize,
    brief: bool,

    const Context = struct {
        replacements: []const Str = &.{},
        unresolved: []const Str = &.{},
        changed: []const evidence.Change = &.{},
        owner: ?Str = null,
        origin: ?Str = null,
        suggestion: ?Suggestion.View = null,
        sender_label: ?Str = null,
        submitted_by: ?Str = null,
        target: ?Str = null,
    };

    fn init(arena: mem.Allocator, out: Output, brief: bool) Show {
        return .{ .arena = arena, .term = out.term, .columns = out.columns, .brief = brief };
    }

    fn line(s: Show, indent: usize, text: Str, color: ?Color) !void {
        try s.term.writer.splatByteAll(' ', indent);
        try terminal.wrapped(s.term, s.columns, indent, text, color);
    }

    fn heading(s: Show, name: Str) !void {
        try s.term.writer.writeByte('\n');
        try s.line(0, name, .bold);
    }

    fn section(s: Show, name: Str, value: ?Str) !void {
        const text = value orelse return;
        if (text.len == 0) return;
        try s.heading(name);
        try s.line(2, text, null);
    }

    fn reference(s: Show, name: Str, id: Str) !void {
        try s.heading(name);
        try s.line(2, id, terminal.id_color);
    }

    fn timestamp(s: Show, at: Str) !Str {
        if (!Record.validTimestamp(at)) return at;
        const months = [_]Str{ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };
        const month = try std.fmt.parseUnsigned(usize, at[5..7], 10);
        const day = try std.fmt.parseUnsigned(u8, at[8..10], 10);
        return s.arena.print("{d} {s} {s}, {s} UTC", .{ day, months[month - 1], at[0..4], at[11..16] });
    }

    fn header(s: Show, title: Str, id: Str, label: Str, slug: ?Str, created: Str, updated: Str) !void {
        try terminal.wrapped(s.term, terminal.titleWidth(title, s.columns), 0, title, terminal.title_color);
        try s.term.writer.writeByte('\n');
        const date = if (created.len != 0 and !s.brief) try s.timestamp(created) else null;
        try terminal.metadata(s.term, s.columns, .dotted, .{ .text = id }, &.{ label, slug, date });
        if (!s.brief and !eq(created, updated)) {
            try s.line(0, try s.arena.print("Updated {s}", .{try s.timestamp(updated)}), .dim);
        }
    }

    fn metrics(s: Show, values: []const Record.model.Metric) !void {
        if (values.len == 0) return;
        try s.heading("Metrics");
        var name_width: usize = 0;
        var value_width: usize = 0;
        const numbers = try s.arena.alloc(Str, values.len);
        for (values, numbers) |metric, *number| {
            number.* = try s.arena.print("{d}{s}", .{ metric.value, metric.unit orelse "" });
            name_width = @max(name_width, metric.name.len);
            value_width = @max(value_width, number.len);
        }
        const width = name_width + 2 + value_width;
        const paired = values.len > 1 and (s.columns == 0 or s.columns >= @max(60, 2 * width + 7));
        const w = s.term.writer;
        for (values, numbers, 0..) |metric, number, i| {
            if (s.columns != 0 and width + 2 > s.columns) {
                try s.line(2, try s.arena.print("{s}  {s}", .{ metric.name, number }), null);
                continue;
            }
            try w.splatByteAll(' ', if (paired and i % 2 == 1) 5 else 2);
            try w.writeAll(metric.name);
            try w.splatByteAll(' ', width - metric.name.len - number.len);
            try terminal.write(s.term, .bold, number);
            if (!paired or i % 2 == 1 or i + 1 == values.len) try w.writeByte('\n');
        }
    }

    fn note(s: Show, execution: Record.model.Execution, has_summary: bool, values: []const Record.model.Metric) !void {
        if (s.brief) {
            if (has_summary) return;
            if (values.len == 0) return s.section("Command", try s.preview(execution.command));
            var buffer = std.Io.Writer.Allocating.init(s.arena);
            for (values[0..@min(3, values.len)], 0..) |metric, i| {
                if (i != 0) try buffer.writer.writeAll(" · ");
                try buffer.writer.print("{s}={d}{s}", .{ metric.name, metric.value, metric.unit orelse "" });
            }
            if (values.len > 3) try buffer.writer.writeAll(" ...");
            try s.term.writer.writeByte('\n');
            return s.line(0, buffer.written(), null);
        }
        try s.metrics(values);
        if (execution.command) |command| {
            try s.heading("Command");
            try s.term.writer.writeAll("  ");
            try terminal.wrapped(s.term, s.columns, 4, command, null);
        }
        try s.section("Producer", execution.producer);
        try s.section("Run", execution.run);
        try s.section("Event", execution.event);
    }

    fn context(s: Show, rec: Record) !void {
        try s.section("Subject", rec.subject);
        if (rec.conditions.len > 0) {
            try s.heading("Context");
            for (rec.conditions) |condition| {
                try s.line(2, try s.arena.print("{s}={s}", .{ condition.name, condition.value }), null);
            }
        }
    }

    fn body(s: Show, rec: Record) !void {
        var lead: ?Str = null;
        var scope: ?Str = null;
        var rationale: ?Str = null;
        var evidence_text: ?Str = null;
        const rule = rec.summary.type == .rule;
        var more: std.ArrayList(Record.Section) = .empty;
        for (rec.sections) |part| {
            const name = part.baseHeading();
            const text = mem.trim(u8, part.text, " \t\r\n");
            if (text.len == 0) continue;
            if (std.ascii.eqlIgnoreCase(name, "Applicability")) {
                scope = text;
            } else if (std.ascii.eqlIgnoreCase(name, "Evidence")) {
                evidence_text = text;
            } else if (std.ascii.eqlIgnoreCase(name, "Rationale")) {
                rationale = text;
            } else if (rule and std.ascii.eqlIgnoreCase(name, "Recheck")) {
                continue;
            } else if (lead == null or std.ascii.eqlIgnoreCase(name, "Rule") or std.ascii.eqlIgnoreCase(name, "Findings")) {
                if (try evidence.Check.fromSection(s.arena, part) != null) continue;
                var paragraphs = part.paragraphs();
                lead = if (rule) text else paragraphs.next();
            } else if (rule) try more.append(s.arena, part);
        }
        const data = rec.content.data;
        const values = try data.displayMetrics(s.arena, rec.summary.type);
        if (!data.empty() and values.len == 0) try s.section("Data", try s.preview(data.bytes));
        if (try s.preview(lead)) |text| {
            try s.term.writer.writeByte('\n');
            const cut = s.brief and more.items.len != 0 and !mem.endsWith(u8, text, " ...");
            try s.line(0, if (cut) try mem.concat(s.arena, u8, &.{ text, " ..." }) else text, null);
        }
        if (!s.brief) for (more.items) |part| try s.section(part.baseHeading(), mem.trim(u8, part.text, " \t\r\n"));
        try s.note(rec.content.execution, lead != null, values);
        if (!s.brief or lead == null) try s.section("Evidence", try s.preview(evidence_text));
        try s.context(rec);
        if (!s.brief) try s.section("Applicability", try s.preview(scope));
        try s.section("Rationale", try s.preview(rationale));
        try s.section("Recheck", rec.content.recheck);
    }

    fn preview(s: Show, value: ?Str) !?Str {
        const text = value orelse return null;
        if (!s.brief or text.len <= 240) return text;
        var end: usize = 240;
        while (end > 96) : (end -= 1) {
            if (std.ascii.isWhitespace(text[end]) and mem.findScalar(u8, ".!?", text[end - 1]) != null)
                return try s.arena.print("{s} ...", .{text[0..end]});
        }
        return try excerpt(s.arena, text, 240, .start);
    }

    fn task(s: Show, rec: Record, info: Context) !void {
        const details = rec.taskSummary();
        if (!rec.content.data.empty()) try s.section("Data", try s.preview(rec.content.data.bytes));
        try s.section("Evidence", try s.preview(rec.content.evidence));
        try s.section("Next step", details.next);
        if (details.objective) |text| {
            if (!eq(text, rec.summary.title)) try s.section("Objective", try s.preview(text));
        }
        if (details.progress) |text| try s.section("Progress", if (s.brief) try excerpt(s.arena, text, 480, .end) else text);
        if (info.unresolved.len != 0) {
            try s.heading("Blocked by");
            for (info.unresolved) |id| try s.line(2, id, terminal.id_color);
        }
        if (details.verification) |text| try s.section("Verification", if (s.brief) try excerpt(s.arena, text, 320, .end) else text);
        try s.section("Verified", rec.verified);
        if (info.changed.len > 0) {
            try s.heading("Since check");
            for (info.changed) |change| try s.line(2, try change.describe(s.arena), .yellow);
        }
        if (!s.brief) try s.context(rec);
    }

    fn references(s: Show, rec: Record, info: Context) !void {
        if (rec.files.len > 0) {
            try s.heading("Files");
            for (rec.files) |file| try s.line(2, file, null);
        }
        if (rec.tags.len > 0) try s.section("Tags", try mem.join(s.arena, ", ", rec.tags));
        if (info.target) |id| try s.reference("Target", id);
        inline for (std.enums.values(Record.LinkField)) |kind| {
            var started = false;
            for (rec.links) |link| {
                if (link.kind != kind) continue;
                if (kind == .REQUIRES and Record.contains(info.unresolved, link.target)) continue;
                if (!started) {
                    try s.heading(kind.name(.label));
                    started = true;
                }
                const id = try link.display(s.arena);
                try s.line(2, id, terminal.id_color);
            }
        }
    }

    fn showClaim(s: Show, title: Str, claim: lorebin.Claim) !void {
        const label = try s.arena.print("{s} claim #{d} · {s}", .{ claim.status, claim.number, claim.actor });
        try s.header(title, claim.id, label, null, "", "");
        try s.section("Reason", claim.reason);
        try s.reference("Work", claim.task);
    }

    fn render(s: Show, rec: Record, info: Context) !void {
        const r = rec.summary;
        const kind = @tagName(r.type);
        var disposition: [48]u8 = undefined;
        const label = if (info.origin) |origin|
            try s.arena.print("{s} · {s}", .{ origin, kind })
        else if (r.disposition) |d|
            try List.dispositionLabel(&disposition, r.type, d)
        else if (r.type == .task)
            if (rec.taskHasStatus("CLOSED")) "closed task" else if (info.owner) |actor| try s.arena.print("task · claimed by {s}", .{actor}) else "open task"
        else if (r.status) |status|
            try s.arena.print("{s} · {s}", .{ kind, status })
        else
            kind;
        try s.header(r.title, r.id, label, r.slug, r.created, r.updated);
        if (r.conflicts_with) |id| try s.line(0, try s.arena.print("Conflicts with {s}", .{id}), .yellow);
        for (info.replacements) |id| try s.line(0, try s.arena.print("Superseded by {s}", .{id}), .yellow);
        if (info.suggestion) |suggestion| {
            const item = suggestion.item;
            try s.reference("From", info.sender_label orelse item.state.sender);
            if (suggestion.box == .outbox) try s.reference("To", item.state.recipient);
            try s.section("Request", item.request);
            try s.section("Reason", item.reason);
            if (item.state.record_id) |id| try s.reference("Record", if (suggestion.box == .outbox) try s.arena.print("{s}/{s}", .{ item.state.recipient, id }) else id);
            try s.section("Outcome", item.outcome);
        }
        if (rec.summary.type == .task) {
            const flow = rec.workflow.?;
            if (flow.review != .none) {
                try s.section("Review", @tagName(flow.review));
                try s.section("Stage", @tagName(flow.phase()));
                try s.section("Implemented by", flow.implementer());
                try s.section("Check", flow.implementationCheck());
                try s.section("Approved by", flow.approvedBy());
                try s.section("Reviewed by", flow.reviewer());
            }
            try s.section("Commit", flow.commit());
            try s.task(rec, info);
        } else try s.body(rec);
        if (s.brief) return;
        if (info.submitted_by) |author| try s.section("Submitted by", author);
        if (info.suggestion) |suggestion| {
            const tags = suggestion.item.local_tags;
            if (tags.len > 0) try s.section("Local tags", try mem.join(s.arena, ", ", tags));
        }
        try s.references(rec, info);
    }
};

fn printNode(node: graph.Node, arena: mem.Allocator, list: *List) !void {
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

    fn line(tree: TraceTree, path: Path, color: ?Color, text: Str) !void {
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

    fn heading(tree: TraceTree, node: *const graph.Node, path: Path) !void {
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
        const arrow: Str = if (eq(edge.source, record.id)) "←" else "→";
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

    fn row(tree: TraceTree, node: *const graph.Node, path: Path) !void {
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

fn printTrace(out: Output, arena: mem.Allocator, result: graph.Result, brief: bool, leads: ?[]const memory.Lead) !void {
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
        const parent = if (eq(edge.source, node.record.id)) edge.target else edge.source;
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
        try list.textLeads(arena, items, brief);
    }
}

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

pub fn printGraph(out: Output, arena: mem.Allocator, result: graph.Result) !void {
    if (out.json) return out.result(result);
    var list = out.list();
    for (result.attention) |item| try list.notice(arena, item);
    if (result.resolution) |choice| try printChoice(choice, arena, &list);
    list.spaced = true;
    for (result.matches) |node| try printNode(node, arena, &list);
    try list.omitted(result.omitted, .record, false);
    if (result.matches.len == 0) try list.term.writer.writeAll("No matching records.\n");
}

fn printResolution(out: Output, arena: mem.Allocator, result: graph.Resolution) !void {
    if (out.json) return out.result(result);
    var list = out.list();
    try printChoice(result.choice, arena, &list);
    for (result.candidates) |node| try printNode(node, arena, &list);
}

fn showEvidence(init: std.process.Init, project: Project, record: Record, options: evidence.Options, out: Output) !void {
    const arena = project.arena;
    const report = try evidence.inspect(project, init.environ_map, try .fromRecord(arena, record), options);
    if (out.json) return out.result(report);
    var list = out.list();
    try list.record(record.summary);
    try list.field("Last check", report.at orelse report.verified orelse "Not recorded");
    if (report.at != null) {
        try list.field("Commit", report.commit orelse "Unavailable");
        try list.field("Local edits", if (report.local_edits) |dirty| if (dirty) "Yes" else "No" else "Unknown");
    }
    for (report.changed) |condition| try list.warningField("Changed", try condition.describe(arena), null);
    for (report.unknown) |condition| try list.field("Unknown", try condition.describe(arena));
    for (report.unchanged) |condition| try list.field("Unchanged", try condition.describe(arena));
    try list.field("Path", report.path);
}

pub fn runGraph(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    const arena = project.arena;
    var context = try arguments.versionContext(try arguments.readContext(init, project, args));
    if (args.topic == .resolve) {
        const result = try graph.resolve(try args.one(), context);
        return printResolution(out, arena, result);
    }
    const relation = if (try args.once("--relation")) |name| try arguments.parseLinkField(name) else null;
    const view: graph.View = if (args.topic.show == .trace) .trace else .direct;
    if (try args.once("--follow")) |value| {
        context.follow = std.meta.stringToEnum(graph.Follow, value) orelse return invalid("Use --follow reasons or --follow effects with --trace.", .{});
    }
    const question = try args.once("--leads");
    if (question) |value| {
        if (view != .trace or context.follow == null) return invalid("Use --leads with --trace and --follow reasons or effects.", .{});
        if (mem.trim(u8, value, " \t\n\r").len == 0) return invalid("Supply a question for --leads.", .{});
        if (out.quiet) return invalid("Omit --quiet to keep text leads separate from saved links.", .{});
    }
    const brief = view == .trace and args.remove("--brief") != null;
    const depth = if (view == .direct) 1 else try args.count("--depth", 0) orelse 2;
    const limit = try args.limit() orelse 30;
    const id = try project.resolve(try args.one());
    const result = try graph.traverse(id, context, view, relation, depth, limit);
    if (view == .trace) {
        const leads = if (question) |text| try lorebin.search.ranking.leads.forTrace(project, result, text, context.follow.?, limit, brief) else null;
        return printTrace(out, arena, result, brief, leads);
    }
    return printGraph(out, arena, result);
}

const ItemView = union(enum) {
    summary,
    inspect,
    brief,
    full,
    similar: struct { selection: Registry.Selection, limit: ?usize },
};

pub fn runShow(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const arena = init.arena.allocator();
    if (args.topic.show != .trace and args.flagIndex("--follow") != null) return invalid("Use --follow with --trace.", .{});
    switch (args.topic.show) {
        .item => if (args.flagIndex("--relation") == null) return showItem(init, args, root, out),
        .history => return records.runHistory(init, args, root, out),
        .handoff => return runItem(init, root, out, try args.one(), .inspect, .{ .agent = args.agent }),
        else => {},
    }
    const project = try checkout.open(init, root, false);
    defer project.close();
    switch (args.topic.show) {
        .item, .trace => return runGraph(init, args, project, out),
        .evidence => {
            const options = try arguments.comparisonOptions(arena, args);
            const id = try project.resolve(try args.one());
            return showEvidence(init, project, try project.read(id), options, out);
        },
        .references => {
            var refs: Registry.References = .{ .init = init, .local = project, .registry = Registry.openLocal(init, project) };
            defer if (refs.registry) |r| r.close();
            const hits = try source.scan(project, .{ .id = try refs.resolveTarget(try args.one()) });
            if (out.json) return out.result(hits);
            for (hits) |hit| {
                if (hit.id) |id| {
                    try terminal.write(out.term, terminal.id_color, id);
                    try out.term.writer.writeAll("  ");
                }
                try out.location(try arguments.displayPath(arena, hit.path), hit.line, null, hit.text);
            }
        },
        .history, .handoff => unreachable,
    }
}

fn showItem(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const mode = try args.showView();
    const rev = try args.once("--revision");
    const format = try args.once("--format");
    if (format) |f| if (!eq(f, "markdown") or mode != null) return error.InvalidInput;
    if (args.values.items.len == 1) {
        const ref = args.values.items[0];
        const draft = mem.startsWith(u8, ref, "d-");
        const suggestion = mem.startsWith(u8, ref, "s-");
        const partial = (draft or suggestion) and Project.isIdPrefix(ref[2..]);
        if (partial or Project.isClaimId(ref) or ((draft or suggestion) and Project.isId(ref[2..]))) {
            const project = if (partial)
                try arguments.openCheckout(init, root, true)
            else
                try checkout.openUnchecked(init, root, false);
            if (project) |p| {
                defer p.close();
                const c = try Session.from(init, p, args.*);
                defer c.close();
                if (try showSessionItem(c, out, ref, partial, rev, format, mode)) return;
            }
        }
    }
    if (args.flagIndex("--since") != null or args.flagIndex("--limit") != null)
        return invalid("Use 'doctor' to list records with changed conditions.", .{});
    if (args.flagIndex("--tool") != null or args.flagIndex("--dependency") != null)
        return invalid("Use 'show ID --evidence' or 'doctor' to compare versions.", .{});
    const view: ItemView = if (mode) |selected| switch (selected) {
        .brief => .brief,
        .full => .full,
    } else .summary;
    if (args.values.items.len != 1)
        return invalid("Use '{s}' with one ID or slug.", .{if (mode) |v| v.usage() else "show ID"});
    return runItem(init, root, out, try args.one(), view, .{ .revision = rev, .markdown = format != null, .agent = args.agent });
}

fn showSessionItem(c: Session, out: Output, ref: Str, partial: bool, rev: ?Str, format: ?Str, mode: ?arguments.ShowView) !bool {
    const arena = c.state.project.arena;
    const show = Show.init(arena, out, mode == .brief);
    if (Project.isClaimId(ref)) {
        const result = c.query(.{ .inspect = .{ .id = ref } }) catch |err| {
            if (err != error.UnknownClaim or !Record.validSlugReference(ref)) return err;
            _ = c.state.project.resolve(ref) catch |resolve_err| return if (resolve_err == error.MissingRecord) err else resolve_err;
            return false;
        };
        if (rev != null or format != null) return error.InvalidInput;
        if (out.json) {
            const actions = try arguments.access.actions(c.init, result.actions);
            try out.result(.{ .id = result.id, .claim = result.claim, .record = result.record, .available_actions = actions.available_actions, .blocked_actions = actions.blocked_actions });
        } else if (out.quiet) {
            try out.printId(ref);
        } else if (mode == .full) {
            const a = result.claim.?;
            try out.term.writer.print("{s}  {s}  {s}  {s}  #{d}\n", .{ a.id, a.task, a.actor, a.status, a.number });
        } else try show.showClaim(result.record.?.title, result.claim.?);
        return true;
    }
    const id = try c.sessionItemId(ref, partial) orelse return false;
    if (rev != null) return error.InvalidInput;
    if (mem.startsWith(u8, ref, "d-")) {
        const data = try c.draftData(id);
        if (out.json) {
            try out.result(data.item);
        } else if (format != null or mode == .full) {
            try out.term.writer.writeAll(data.record.text);
        } else if (out.quiet) {
            try out.printId(id);
        } else try show.render(data.record, .{ .origin = "private draft", .target = data.item.target });
    } else {
        const result = try c.query(.{ .suggestions = .{ .id = ref, .limit = 2 } });
        if (result.suggestions.len == 0) return if (partial) false else error.NoSuggestion;
        if (result.suggestions.len > 1) {
            diagnostic(.red, "Multiple suggestions match '{s}'. Use the full ID.", .{ref});
            return error.Ambiguous;
        }
        const suggestion = result.suggestions[0];
        if (out.json) {
            try out.result(suggestion);
        } else if (format != null or mode == .full) {
            try out.term.writer.writeAll(suggestion.body.?);
        } else if (out.quiet) {
            try out.printId(suggestion.id);
        } else {
            const rec = try Record.parse(arena, suggestion.id, suggestion.body.?, null);
            try show.render(rec, .{
                .origin = try arena.print("{s} suggestion", .{suggestion.status}),
                .submitted_by = suggestion.actor,
                .target = suggestion.record,
            });
        }
    }
    return true;
}

fn readRevision(init: std.process.Init, project: Project, id: Str, revision: Str) !Str {
    if (try project.readIfPresent(id)) |current| {
        if (eq(current.summary.revision, revision)) return current.text;
    }
    const client = try Session.open(init, project, null, null);
    defer client.close();
    const reply = try client.query(.{ .history = .{ .id = id, .revision = .{ .bytes = revision } } });
    const body = reply.body orelse return error.InvalidResponse;
    if (!eq(try Record.revision(project.arena, body), revision)) return error.StaleRevision;
    return body;
}

pub fn runItem(init: std.process.Init, root: ?Str, out: Output, value: Str, view: ItemView, options: struct { revision: ?Str = null, markdown: bool = false, agent: ?Str = null }) !void {
    const arena = init.arena.allocator();
    var selection: Registry.Selection = if (view == .similar) view.similar.selection else .{};
    var reference = try Project.splitReference(value);
    const info = Project.isProjectId(value);
    const bare_slug = view == .summary and Record.validSlug(value);
    const name = if (info) value else reference.project;
    const current = try arguments.openCheckout(init, root, name != null or bare_slug);
    defer if (current) |p| p.close();
    const registry = if (current != null and (name == null or eq(current.?.id, name.?)) and !selection.allowsNoProject())
        Registry.openLocal(init, current.?)
    else
        try checkout.registry(init, current, false);
    defer if (registry) |r| r.close();
    var target = name;
    var item_here: ?Item = null;
    if (bare_slug) {
        if (current) |p| {
            item_here = Session.resolveItem(p, registry, reference) catch |err| if (err == error.MissingItem) null else return err;
        }
        if (item_here == null) {
            if (registry) |r| target = try (try r.slugs()).lookup(value);
            if (target == null) return if (current == null) error.NoProject else error.MissingItem;
        }
    } else if (reference.project) |key| {
        if (!Project.isProjectId(key)) reference.project = try registry.?.projectId(key);
        target = reference.project;
    }
    const local = target == null or (current != null and eq(current.?.id, target.?));
    const project = if (local) current.? else try registry.?.resolve(target.?);
    defer if (!local) project.close();
    if (info or (bare_slug and target != null)) {
        if (view != .summary or options.revision != null or options.markdown) return error.InvalidInput;
        return out.projectInfo(project, registry);
    }
    const no_handoff = "Only an open task has a handoff. Use 'lorebin show ID' to read other items.";
    if (view == .inspect and mem.startsWith(u8, reference.ref, "s-") and
        (Project.isSuggestionId(reference.ref) or Project.isIdPrefix(reference.ref[2..])))
    {
        const client = try Session.open(init, project, null, null);
        defer client.close();
        const work = client.query(.{ .list = .{ .id = reference.ref } }) catch |err| switch (err) {
            error.NotReady => return invalid(no_handoff, .{}),
            else => return err,
        };
        if (work.items.len == 0) return invalid(no_handoff, .{});
        reference.ref = work.items[0].id;
    }
    var target_item: Item = if (options.revision != null and Project.isId(reference.ref))
        .{ .record = reference.ref }
    else
        item_here orelse try Session.resolveItem(project, registry, reference);
    var record = switch (target_item) {
        .record => |id| if (options.revision) |rev| blk: {
            const body = try readRevision(init, project, id, rev);
            if (options.markdown) return if (out.json) out.result(body) else out.term.writer.writeAll(body);
            break :blk try Record.parseStored(arena, id, body, rev);
        } else try project.read(id),
        .suggestion => |item| if (options.revision == null) try item.asRecord(project) else return error.InvalidInput,
    };
    if (view == .inspect and !record.taskHasStatus("OPEN")) return invalid(no_handoff, .{});
    if (options.markdown) return if (out.json) out.result(record.text) else out.term.writer.writeAll(record.text);
    if (out.quiet) return out.printId(record.summary.id);
    if (view != .similar and record.summary.state == .suggested) {
        const item = &target_item.suggestion;
        const here = project.id;
        if (view == .brief and out.json) record.content = record.content.preview(480);
        if (view == .full) try item.loadEvidence(registry.?, here) else item.body = null;
        try item.loadOutcome(registry.?, project);
        item.markAnswerSeen(project) catch |err| if (err == error.OutOfMemory) return err;
        if (out.json) {
            var result = item.view(here);
            result.record = &record;
            return out.result(result);
        }
        if (view == .full) {
            var list = out.list();
            list.term.mode = .no_color;
            return list.suggestionDetails(project, item.*, record, .full);
        }
        return Show.init(arena, out, view == .brief).render(record, .{
            .origin = try arena.print("{t} suggestion", .{item.state.status}),
            .suggestion = item.view(here),
            .sender_label = try item.senderLabel(project),
        });
    }
    if (view == .similar) {
        if (!local and selection.mode == null) {
            selection.mode = .projects;
            try selection.projects.put(arena, target.?, 0);
        }
        if (current == null and !selection.allowsNoProject()) return error.NoProject;
        var query: lorebin.search.similar.SimilarQuery = .{ .title = record.summary.title, .files = record.files };
        if (record.summary.state == .recorded) query.exclude = record.summary.id else query.exclude_suggestion = record.summary.id;
        return listing.printSimilar(init, current, registry, .{
            .selection = selection,
            .limit = view.similar.limit,
            .external = if (local) null else project,
            .query = query,
        }, out);
    }
    var claim: ?lorebin.Claim = null;
    const actions: lorebin.Eligibility.Actions = if (out.json and record.summary.type == .task and options.revision == null) blk: {
        var observing = project;
        observing.observing = true;
        const session = try Session.open(init, observing, options.agent, null);
        defer session.close();
        const live = session.query(.{ .timeline = .{ .id = record.summary.id } }) catch |err| switch (err) {
            error.Offline, error.GenerationChanged => break :blk .{},
            else => return err,
        };
        if (!eq(live.record.?.revision, record.summary.revision)) break :blk .{};
        claim = live.claim;
        break :blk try arguments.access.actions(init, live.actions);
    } else .{};
    const replacements: ?[]const Str = if (options.revision != null or record.summary.type == .task) null else blk: {
        const history = index.replacementHistory(project) catch |err| {
            diagnostic(.yellow, "Could not check for replacements ({t}).", .{err});
            break :blk null;
        };
        record.summary = history.annotate(record.summary);
        break :blk history.forId(record.summary.id);
    };
    if (view == .full) {
        if (out.json) {
            var timeline = Record.Timeline.fromRecord(record);
            if (options.revision == null or record.summary.type != .fact) timeline.assessments = try lorebin.storage.assessments(project, record, &.{});
            return out.result(.{
                .record = record.summary,
                .memory = try record.memory(arena),
                .claim = claim,
                .available_actions = actions.available_actions,
                .blocked_actions = actions.blocked_actions,
                .timeline = timeline,
                .subject = record.subject,
                .conditions = record.conditions,
                .content = record.content,
                .links = record.links,
                .text = record.text,
                .workflow = record.workflow,
                .superseded_by = replacements,
                .checks = try evidence.checks(arena, record),
            });
        }
        for (replacements orelse &.{}) |id| diagnostic(.yellow, "Superseded by {s}.", .{id});
        if (record.summary.conflicts_with) |id| diagnostic(.yellow, "Conflicts with {s}. Run 'lorebin doctor'.", .{id});
        return out.term.writer.print("{s}  revision {s}\n{s}", .{ record.summary.id, record.summary.revision, record.text });
    }
    if (record.summary.type != .task) {
        if (!out.json) return Show.init(arena, out, view == .brief).render(record, .{ .replacements = replacements orelse &.{} });
        if (view == .brief) record.content = record.content.preview(480);
        var summary: Str = "";
        for (record.sections) |section| {
            if (try evidence.Check.fromSection(arena, section) != null) continue;
            const heading = section.baseHeading();
            if (record.summary.type == .rule and (std.ascii.eqlIgnoreCase(heading, "Recheck") or std.ascii.eqlIgnoreCase(heading, "Rationale"))) continue;
            var paragraphs = section.paragraphs();
            const text = paragraphs.next() orelse continue;
            if (summary.len == 0) summary = text;
            if (std.ascii.eqlIgnoreCase(heading, "Rule") or std.ascii.eqlIgnoreCase(heading, "Findings")) summary = text;
        }
        if (view == .brief) {
            summary = try excerpt(arena, summary, 480, .start);
            return out.result(.{ .record = briefRecord(record.summary), .subject = record.subject, .conditions = record.conditions, .content = record.content, .summary = summary, .superseded_by = replacements });
        }
        return out.result(.{ .record = record.summary, .subject = record.subject, .conditions = record.conditions, .content = record.content, .summary = summary, .tags = record.tags, .files = record.files, .links = record.links, .superseded_by = replacements });
    }
    const live_work = if (options.revision == null) try workContext(project, record, init.environ_map) else null;
    if (!out.json and view != .inspect) {
        const owner = if (options.revision == null and record.taskHasStatus("OPEN"))
            Session.workOwner(init, project, record.summary.id) catch |err| blk: {
                diagnostic(.yellow, "Could not check the current claim ({t}).", .{err});
                break :blk null;
            }
        else
            null;
        const details: Show.Context = if (live_work) |context| .{
            .owner = owner,
            .unresolved = context.unresolved,
            .changed = context.changed,
        } else .{};
        return Show.init(arena, out, view == .brief).render(record, details);
    }
    const commands = if (local and view == .inspect and out.json)
        try HandoffCommands.prepare(project, record.summary, actions, claim)
    else
        HandoffCommands{};
    try printWorkSummary(arena, record, live_work, view, out, actions, claim, commands);
}

const WorkContext = struct {
    unresolved: []const Str,
    changed: []const evidence.Change,
};

fn workContext(project: Project, record: Record, env: *const std.process.Environ.Map) !WorkContext {
    const arena = project.arena;
    var unresolved: std.ArrayList(Str) = .empty;
    for (record.links) |link| {
        if (link.kind != .REQUIRES) continue;
        if (project.read(link.target)) |dependency| {
            if (dependency.taskCompleted()) continue;
        } else |err| switch (err) {
            error.FileNotFound, error.NotDir, error.SymLinkLoop, error.IsDir, error.MissingRecord => {},
            else => return err,
        }
        if (!Record.contains(unresolved.items, link.target)) try unresolved.append(arena, link.target);
    }
    return .{ .unresolved = unresolved.items, .changed = try changedInputs(project, record, env) };
}

fn changedInputs(project: Project, record: Record, env: *const std.process.Environ.Map) ![]const evidence.Change {
    if (record.verified == null) return &.{};
    const base = try evidence.Baseline.fromRecord(project.arena, record);
    if (base.check == null) return evidence.changes(project, record, env);
    const report = try evidence.inspect(project, env, base, .{});
    var changed: std.ArrayList(evidence.Change) = .empty;
    for (report.changed) |condition| {
        if (condition.kind != .input) continue;
        try changed.append(project.arena, .{
            .path = condition.name,
            .source = if (condition.approximate) .mtime else if (base.check.?.observed.fileAt(condition.name) != null) .content else .git,
            .approximate = condition.approximate,
            .commits = null,
            .latest = null,
        });
    }
    return changed.items;
}

const BriefRecord = struct {
    id: Str,
    title: Str,
    type: Record.Kind,
    state: Record.State,
    status: ?Str,
    disposition: ?Record.Standing.Disposition,
    conflicts_with: ?Str,

    pub fn jsonStringify(s: BriefRecord, writer: *std.json.Stringify) !void {
        try Record.writeSummary(s, writer);
    }
};

fn briefRecord(s: Record.Summary) BriefRecord {
    return .{ .id = s.id, .title = s.title, .type = s.type, .state = s.state, .status = s.status, .disposition = s.disposition, .conflicts_with = s.conflicts_with };
}

const HandoffCommands = struct {
    claim: ?[6]Str = null,
    add: ?[12]Str = null,
    finish: ?[8]Str = null,

    fn prepare(project: Project, task: Record.Summary, actions: lorebin.Eligibility.Actions, claim: ?lorebin.Claim) !HandoffCommands {
        var result: HandoffCommands = .{};
        for (actions.available_actions) |action| {
            switch (action) {
                .claim => result.claim = .{ "lorebin", "claim", task.id, "--request-id", try key(project, "claim"), "--json" },
                .add, .finish => {
                    const active = claim orelse return error.InvalidResponse;
                    if (!eq(active.task, task.id) or !eq(active.status, "active")) return error.InvalidResponse;
                    const request = try key(project, @tagName(action));
                    if (action == .add) {
                        result.add = .{ "lorebin", "add", "TITLE", "--claim", active.id, "--check", "passed|failed", "--revision", task.revision, "--request-id", request, "--json" };
                    } else {
                        result.finish = .{ "lorebin", "finish", active.id, "--revision", task.revision, "--request-id", request, "--json" };
                    }
                },
                else => {},
            }
        }
        return result;
    }

    fn key(project: Project, verb: Str) !Str {
        return project.arena.print("{s}-{s}", .{ verb, try Project.newId(project.arena, project.io) });
    }
};

fn printWorkSummary(arena: mem.Allocator, record: Record, current: ?WorkContext, view: ItemView, out: Output, actions: lorebin.Eligibility.Actions, claim: ?lorebin.Claim, commands: HandoffCommands) !void {
    const unresolved = if (current) |context| context.unresolved else null;
    const changed = if (current) |context| context.changed else null;
    const work = record.taskSummary();
    const flow = record.workflow.?;
    if (view == .brief) {
        return out.result(.{
            .record = briefRecord(record.summary),
            .workflow = flow,
            .claim = claim,
            .available_actions = actions.available_actions,
            .blocked_actions = actions.blocked_actions,
            .objective = if (work.objective) |text| try excerpt(arena, text, 240, .start) else null,
            .progress = if (work.progress) |text| try excerpt(arena, text, 480, .end) else null,
            .verification = if (work.verification) |text| try excerpt(arena, text, 320, .end) else null,
            .verified = record.verified,
            .changed_files = changed,
            .unresolved = unresolved,
            .next_step = work.next,
        });
    }
    const handoff = view == .inspect;
    var progress = work.progress;
    if (handoff and work.attempts != null and progress != null and eq(work.attempts.?, progress.?)) progress = null;
    if (out.json) {
        const format: enum { summary, changed, handoff } = if (handoff) .handoff else if (changed != null and changed.?.len > 0) .changed else .summary;
        switch (format) {
            inline else => |mode| return out.result(.{
                .record = record.summary,
                .subject = record.subject,
                .conditions = record.conditions,
                .content = record.content,
                .files = record.files,
                .tags = if (mode == .handoff) {} else record.tags,
                .links = record.links,
                .workflow = flow,
                .claim = claim,
                .available_actions = actions.available_actions,
                .blocked_actions = actions.blocked_actions,
                .commands = if (mode == .handoff) commands else {},
                .objective = work.objective orelse record.summary.title,
                .attempts = if (mode == .handoff) work.attempts else {},
                .progress = progress,
                .verification = work.verification,
                .verified = record.verified,
                .changed_files = if (mode == .summary) {} else changed,
                .unresolved = unresolved,
                .next_step = work.next,
            }),
        }
    }
    var list = out.list();
    try list.details(arena, record.summary, record);
    if (flow.review != .none) {
        try list.field("Review", @tagName(flow.review));
        try list.field("Stage", @tagName(flow.phase()));
        if (flow.implementationCheck()) |check| try list.field("Check", check);
    }
    if (flow.commit()) |commit| try list.field("Commit", commit);
    if (record.files.len != 0) try list.field("Files", try mem.join(arena, ", ", record.files));
    if (work.objective) |text| {
        if (!eq(text, record.summary.title)) try list.field("Objective", text);
    }
    if (work.attempts) |text| try list.field("Attempts", text);
    if (progress) |text| try list.field("Progress", text);
    if (work.verification) |text| try list.field("Verification", text);
    if (record.verified) |date| try list.field("Verified", date);
    for (changed orelse &.{}) |change| {
        try list.warningField("Since check", try change.describe(arena), null);
    }
    if (unresolved) |ids| {
        if (ids.len != 0) try list.warningField("Unresolved", try mem.join(arena, ", ", ids), terminal.id_color);
    }
    if (work.next) |text| try list.field("Next step", text);
}

test "brief excerpts prefer whole words and keep UTF-8 intact" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("First ...", try excerpt(a, "First middle last", 8, .start));
    try std.testing.expectEqualStrings("... last", try excerpt(a, "First middle last", 7, .end));
    try std.testing.expectEqualStrings("日本 ...", try excerpt(a, "日本語版", 7, .start));
    try std.testing.expectEqualStrings("... 語版", try excerpt(a, "日本語版", 8, .end));
}

test "notes put the summary first and lay out metrics for the available width" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const rec = try Record.parse(a, "abcdn1234567",
        \\# Import took less time
        \\
        \\- TYPE: note
        \\- CREATED: 2026-12-18T00:16:04.464Z
        \\- COMMAND: node benchmark report
        \\- DATA: {"cases":48,"correct":23,"delta":-1.5}
        \\- FILES: a.zig, b.zig
        \\- SOURCE: bbcdf1234567
        \\
        \\The second run was faster.
        \\
        \\## Applicability
        \\
        \\Only with a warm cache.
    , null);
    var buf: [1024]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    var show: Show = .{ .arena = a, .term = .{ .writer = &w, .mode = .no_color }, .columns = 80, .brief = false };
    try show.render(rec, .{});
    try std.testing.expectEqualStrings(
        \\Import took less time
        \\
        \\abcdn1234567 · note · 18 Dec 2026, 00:16 UTC
        \\
        \\The second run was faster.
        \\
        \\Metrics
        \\  cases      48     correct    23
        \\  delta    -1.5
        \\
        \\Command
        \\  node benchmark report
        \\
        \\Applicability
        \\  Only with a warm cache.
        \\
        \\Files
        \\  a.zig
        \\  b.zig
        \\
        \\Source
        \\  bbcdf1234567
        \\
    , w.buffered());
    w.end = 0;
    show.columns = 36;
    try show.render(rec, .{});
    try std.testing.expect(mem.find(u8, w.buffered(), "  cases      48\n  correct    23\n  delta    -1.5\n") != null);
    var lines = mem.splitScalar(u8, w.buffered(), '\n');
    while (lines.next()) |text| try std.testing.expectEqual(text.len, terminal.lineEnd(text, 0, 36));
    w.end = 0;
    show.brief = true;
    try show.render(rec, .{});
    try std.testing.expectEqualStrings("Import took less time\n\nabcdn1234567 · note\n\nThe second run was faster.\n", w.buffered());
}

test "a brief description prefers a complete sentence and keeps warnings" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const sentence = "The initial import completed successfully on the first attempt with an empty cache and a single worker.";
    const title = "A fixed reader answered 23 of 48 engineering cases and met the citation rule on 17";
    const rest = " We repeated the experiment with different cache sizes and additional workers to check whether the improvement held across all configurations.";
    const rec = try Record.parse(a, "abcdn1234567", "# " ++ title ++ "\n\n- TYPE: fact\n- CREATED: 2026-12-18T00:16:04.464Z\n\n" ++ sentence ++ rest, null);
    var buf: [512]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    const show: Show = .{ .arena = a, .term = .{ .writer = &w, .mode = .no_color }, .columns = 80, .brief = true };
    try show.render(rec, .{ .replacements = &.{"bbcdf1234567"} });
    try std.testing.expect(mem.find(u8, w.buffered(), "citation rule on 17\n") != null);
    try std.testing.expect(mem.find(u8, w.buffered(), "Superseded by bbcdf1234567") != null);
    try std.testing.expect(mem.endsWith(u8, w.buffered(), "single worker. ...\n"));
}

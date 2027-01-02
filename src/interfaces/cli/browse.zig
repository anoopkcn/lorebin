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
    list: List,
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
        return .{ .arena = arena, .list = out.list(), .brief = brief };
    }

    fn reference(s: Show, name: Str, id: Str) !void {
        try s.list.heading(name, null);
        try s.list.line(id, .id);
    }

    fn related(s: Show, label: Str, id: Str) !void {
        try s.list.term.writer.print("{s} ", .{label});
        try terminal.line(s.list.term, .id, "{s}", .{id});
    }

    fn state(s: Show, rec: Record, info: Context) !?Str {
        const r = rec.summary;
        if (info.origin) |origin| return origin;
        if (r.disposition) |disposition| return switch (disposition) {
            .paused => "Paused",
            .withdrawn => "Withdrawn",
            .cancelled => "Cancelled",
            .unavailable => "Closed, outcome unknown",
        };
        if (r.type != .task) return r.status;
        if (rec.taskHasStatus("CLOSED")) return "Closed";
        return if (info.owner) |actor| try s.arena.print("Open, claimed by {s}", .{actor}) else "Open";
    }

    fn metrics(s: Show, values: []const Record.model.Metric) !void {
        if (values.len == 0) return;
        try s.list.heading("Metrics", null);
        var name_width: usize = 0;
        var value_width: usize = 0;
        const numbers = try s.arena.alloc(Str, values.len);
        for (values, numbers) |metric, *number| {
            number.* = try s.arena.print("{d}{s}", .{ metric.value, metric.unit orelse "" });
            name_width = @max(name_width, metric.name.len);
            value_width = @max(value_width, number.len);
        }
        const width = name_width + 2 + value_width;
        const paired = values.len > 1 and (s.list.columns == 0 or s.list.columns >= @max(60, 2 * width + 7));
        const w = s.list.term.writer;
        for (values, numbers, 0..) |metric, number, i| {
            if (s.list.columns != 0 and width + 2 > s.list.columns) {
                try s.list.line(try s.arena.print("{s}  {s}", .{ metric.name, number }), null);
                continue;
            }
            try w.splatByteAll(' ', if (paired and i % 2 == 1) 5 else 2);
            try w.writeAll(metric.name);
            try w.splatByteAll(' ', width - metric.name.len - number.len);
            try w.writeAll(number);
            if (!paired or i % 2 == 1 or i + 1 == values.len) try w.writeByte('\n');
        }
    }

    fn note(s: Show, execution: Record.model.Execution, has_summary: bool, values: []const Record.model.Metric) !void {
        if (s.brief) {
            if (has_summary) return;
            if (values.len == 0) return s.list.section("Command", try s.preview(execution.command));
            var buffer = std.Io.Writer.Allocating.init(s.arena);
            for (values[0..@min(3, values.len)], 0..) |metric, i| {
                if (i != 0) try buffer.writer.writeAll(" · ");
                try buffer.writer.print("{s}={d}{s}", .{ metric.name, metric.value, metric.unit orelse "" });
            }
            if (values.len > 3) try buffer.writer.writeAll(" ...");
            try s.list.term.writer.writeByte('\n');
            return s.list.wrapped(0, buffer.written(), null);
        }
        try s.metrics(values);
        if (execution.command) |command| {
            try s.list.heading("Command", null);
            try s.list.term.writer.writeAll("  ");
            try s.list.wrapped(4, command, null);
        }
        try s.list.section("Producer", execution.producer);
        try s.list.section("Run", execution.run);
        try s.list.section("Event", execution.event);
    }

    fn context(s: Show, rec: Record) !void {
        try s.list.section("Subject", rec.subject);
        if (rec.conditions.len > 0) {
            try s.list.heading("Context", null);
            for (rec.conditions) |condition| {
                try s.list.line(try s.arena.print("{s}={s}", .{ condition.name, condition.value }), null);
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
        if (!data.empty() and values.len == 0) try s.list.section("Data", try s.preview(data.bytes));
        if (try s.preview(lead)) |text| {
            try s.list.term.writer.writeByte('\n');
            const cut = s.brief and more.items.len != 0 and !mem.endsWith(u8, text, " ...");
            try s.list.wrapped(0, if (cut) try mem.concat(s.arena, u8, &.{ text, " ..." }) else text, null);
        }
        if (!s.brief) for (more.items) |part| try s.list.section(part.baseHeading(), mem.trim(u8, part.text, " \t\r\n"));
        try s.note(rec.content.execution, lead != null, values);
        if (!s.brief or lead == null) try s.list.section("Evidence", try s.preview(evidence_text));
        try s.context(rec);
        if (!s.brief) try s.list.section("Applicability", try s.preview(scope));
        try s.list.section("Rationale", try s.preview(rationale));
        try s.list.section("Recheck", rec.content.recheck);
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
        if (!rec.content.data.empty()) try s.list.section("Data", try s.preview(rec.content.data.bytes));
        try s.list.section("Evidence", try s.preview(rec.content.evidence));
        try s.list.section("Next step", details.next);
        if (details.objective) |text| {
            if (!eq(text, rec.summary.title)) try s.list.section("Objective", try s.preview(text));
        }
        if (details.progress orelse details.attempts) |text| try s.list.section("Progress", if (s.brief) try excerpt(s.arena, text, 480, .end) else text);
        if (info.unresolved.len != 0) {
            try s.list.heading("Blocked by", null);
            for (info.unresolved) |id| try s.list.line(id, .id);
        }
        if (details.verification) |text| try s.list.section("Verification", if (s.brief) try excerpt(s.arena, text, 320, .end) else text);
        try s.list.section("Verified", rec.verified);
        if (info.changed.len > 0) {
            try s.list.heading("Changed since the last check", null);
            for (info.changed) |change| try s.list.line(try describeChange(s.arena, change), null);
        }
        if (!s.brief) try s.context(rec);
    }

    fn references(s: Show, rec: Record, info: Context) !void {
        if (rec.files.len > 0) {
            try s.list.heading("Files", null);
            for (rec.files) |file| try s.list.line(file, null);
        }
        if (rec.tags.len > 0) try s.list.section("Tags", try mem.join(s.arena, ", ", rec.tags));
        if (info.target) |id| try s.reference("Target", id);
        inline for (std.enums.values(Record.LinkField)) |kind| {
            var started = false;
            for (rec.links) |link| {
                if (link.kind != kind) continue;
                if (kind == .REQUIRES and Record.contains(info.unresolved, link.target)) continue;
                if (!started) {
                    try s.list.heading(kind.name(.label), null);
                    started = true;
                }
                const id = try link.display(s.arena);
                try s.list.line(id, .id);
            }
        }
    }

    fn showClaim(s: Show, title: Str, claim: lorebin.Claim) !void {
        var list = s.list;
        const status = try s.arena.dupe(u8, claim.status);
        status[0] = std.ascii.toUpper(status[0]);
        try list.page(s.arena, claim.id, "claim", title, .{ .state = try s.arena.print("{s}, held by {s}", .{ status, claim.actor }) });
        try list.section("Reason", claim.reason);
        try s.reference("Task", claim.task);
    }

    fn render(s: Show, rec: Record, info: Context) !void {
        const r = rec.summary;
        var list = s.list;
        try list.page(s.arena, r.id, @tagName(r.type), r.title, .{
            .state = try s.state(rec, info),
            .slug = r.slug,
            .created = if (s.brief) "" else r.created,
            .updated = r.updated,
        });
        if (r.conflicts_with) |id| try s.related("Conflicts with", id);
        for (info.replacements) |id| try s.related("Superseded by", id);
        if (info.suggestion) |suggestion| {
            const item = suggestion.item;
            try s.reference("From", info.sender_label orelse item.state.sender);
            if (suggestion.box == .outbox) try s.reference("To", item.state.recipient);
            try s.list.section("Request", item.request);
            try s.list.section("Reason", item.reason);
            if (item.state.record_id) |id| try s.reference("Record", if (suggestion.box == .outbox) try s.arena.print("{s}/{s}", .{ item.state.recipient, id }) else id);
            try s.list.section("Outcome", item.outcome);
        }
        if (rec.summary.type == .task) {
            const flow = rec.workflow.?;
            if (flow.review != .none) {
                try s.list.section("Review", @tagName(flow.review));
                try s.list.section("Stage", @tagName(flow.phase()));
                try s.list.section("Implemented by", flow.implementer());
                try s.list.section("Check", flow.implementationCheck());
                try s.list.section("Approved by", flow.approvedBy());
                try s.list.section("Reviewed by", flow.reviewer());
            }
            try s.list.section("Commit", flow.commit());
            try s.task(rec, info);
        } else try s.body(rec);
        if (s.brief) return;
        if (info.submitted_by) |author| try s.list.section("Submitted by", author);
        if (info.suggestion) |suggestion| {
            const tags = suggestion.item.local_tags;
            if (tags.len > 0) try s.list.section("Local tags", try mem.join(s.arena, ", ", tags));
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
    if (node.lifecycle != .current or node.applicability != .matches)
        try list.field("State", try arena.print("{t}, {t}", .{ node.lifecycle, node.applicability }));
    if (node.check.status != .unverified) try list.assessment(arena, node.check);
    for (node.assessments) |row| {
        const scope = if (row.applicability) |value| try arena.print(", {t}", .{value}) else "";
        try list.field("Assessment", try arena.print("{t} ({t}{s}) by {s} on {s}", .{ row.judgment, row.standing, scope, row.reviewer, mem.sliceTo(row.note, '@') }));
    }
    try list.replacements(node.superseded_by);
    try list.links(arena, node.links);
}

const TreePrinter = struct {
    arena: mem.Allocator,
    list: List,
    brief: bool,
    step: usize,
    prefix: std.ArrayList(u8) = .empty,

    const Path = []const []const usize;

    fn branch(tree: TreePrinter, edge: graph.Edge, child: Str) !?Str {
        const relation = Record.LinkField.parseVerb(edge.relation) orelse return error.InvalidInput;
        const reverse = eq(edge.source, child);
        const label: Str = if (reverse) switch (relation) {
            .REQUIRES => "required by",
            .EXTENDS => "extended by",
            .SUPPORTS => "supported by",
            .INFORMS => "informed by",
            .PRODUCES => "produced by",
            .MANDATES => "mandated by",
            .ASSUMES => "assumed by",
            .GOVERNS => "governed by",
            .IMPLEMENTS => "implemented by",
            .TESTS => "tested by",
            .GUIDES => "guided by",
            .EXPLAINS => "explained by",
            .ASSESSES => "assessed by",
            .PROMPTS => "prompted by",
            .QUALIFIES => "qualified by",
            .REVISITS => "revisited by",
            .SOURCE => "cited by",
            .ORIGIN => "origin of",
            .@"BASED-ON" => "basis for",
            .@"DERIVED-FROM" => "source for",
        } else switch (relation) {
            .REQUIRES => return null,
            .SOURCE => "cites",
            .ORIGIN => "originated from",
            .@"BASED-ON" => "based on",
            .@"DERIVED-FROM" => "derived from",
            else => edge.relation,
        };
        if (reverse and edge.properties.supersedes) {
            return try tree.arena.print("{s} ({s}superseded by)", .{ label, if (edge.properties.contradicts) "contradicts, " else "" });
        }
        return try edge.properties.describe(tree.arena, label);
    }

    fn branchWidth(columns: usize, depth: usize) usize {
        if (columns == 0 or depth == 0) return 4;
        const available = columns / depth;
        if (available < 20) return 2;
        if (available < 28) return 3;
        return 4;
    }

    fn indent(tree: *TreePrinter, path: Path) !List {
        tree.prefix.clearRetainingCapacity();
        for (path, 0..) |others, i| {
            if (i + 1 == path.len) {
                const joint: Str = if (others.len == 0) "└" else "├";
                const arm: Str = switch (tree.step) {
                    2 => "─",
                    3 => "─ ",
                    else => "── ",
                };
                try terminal.print(tree.list.term, .dim, "{s}{s}{s}", .{ tree.prefix.items, joint, arm });
            }
            try tree.prefix.appendSlice(tree.arena, if (others.len == 0) " " else "│");
            try tree.prefix.appendNTimes(tree.arena, ' ', tree.step - 1);
        }
        var list = tree.list;
        list.prefix = tree.prefix.items;
        list.indent = path.len * tree.step;
        return list;
    }

    fn row(tree: *TreePrinter, node: anytype, path: Path, has_children: bool) !void {
        const record = node.record;
        var list = try tree.indent(path);
        if (!tree.brief) if (node.via) |edge| {
            if (try tree.branch(edge, record.id)) |label| {
                try list.wrapped(list.indent, label, .dim);
                try terminal.write(list.term, .dim, list.prefix);
            }
        };
        if (has_children) {
            try tree.prefix.appendSlice(tree.arena, "│");
            list.prefix = tree.prefix.items;
        }
        const repeated = @TypeOf(node.*) == graph.TaskTree.Match and node.repeated;
        list.dim_details = repeated and list.term.mode != .no_color;
        var label: [48]u8 = undefined;
        const key = list.displayKey(record.id);
        const kind = if (repeated and list.term.mode == .no_color)
            "shared task"
        else if (tree.brief or (record.type == .task and eq(record.status.?, "OPEN")))
            @tagName(record.type)
        else
            try List.summaryLabel(&label, record);
        if (tree.brief) return list.rowAfter(list.indent, key, kind, null, null);
        try list.rowAfter(list.indent, key, kind, record.title, record.slug);
        if (@TypeOf(node.*) == graph.Node) {
            if (record.type != .task) if (record.status) |status| try list.field("Status", status);
            if (record.conflicts_with) |id| try list.idField("Conflicts with", list.displayKey(id).text);
            if (node.applicability != .matches) try list.field("Context", @tagName(node.applicability));
            try list.replacements(node.superseded_by);
        }
    }
};

fn printTree(out: Output, project: Project, registry: ?Registry, result: anytype, brief: bool, leads: ?[]const memory.Lead) !void {
    const arena = project.arena;
    const tasks = @TypeOf(result) == graph.TaskTree;
    if (out.json) {
        if (tasks) return out.result(result);
        if (leads) |items| {
            if (brief) return out.result(.{ .matches = try result.briefMatches(arena), .omitted = result.omitted, .leads = items });
            return out.result(.{ .attention = result.attention, .resolution = result.resolution, .matches = result.matches, .omitted = result.omitted, .leads = items });
        }
        if (brief) return out.result(.{ .matches = try result.briefMatches(arena), .omitted = result.omitted });
        return out.result(result);
    }
    if (out.quiet) {
        for (result.matches) |node| {
            if (tasks and node.repeated) continue;
            try out.printId(node.record.id);
        }
        return;
    }
    var list = out.list();
    if (result.matches.len == 0) return list.hint("No matching tasks.");
    var children: std.StringHashMapUnmanaged(std.ArrayList(usize)) = .empty;
    if (out.tty) {
        var ids: std.ArrayList(Str) = .empty;
        for (result.matches) |node| try ids.append(arena, node.record.id);
        for (leads orelse &.{}) |lead| try ids.append(arena, lead.record.id);
        list.abbreviateIds(project, registry, ids.items);
    }
    var max_depth: usize = 0;
    var roots: std.ArrayList(usize) = .empty;
    for (result.matches, 0..) |node, i| {
        max_depth = @max(max_depth, node.depth);
        const edge = node.via orelse {
            try roots.append(arena, i);
            continue;
        };
        const parent = if (eq(edge.source, node.record.id)) edge.target else edge.source;
        const group = try children.getOrPutValue(arena, parent, .empty);
        try group.value_ptr.append(arena, i);
    }

    var tree: TreePrinter = .{ .arena = arena, .list = list, .brief = brief, .step = TreePrinter.branchWidth(list.columns, max_depth) };
    const remaining = try arena.alloc([]const usize, max_depth + 1);
    remaining[0] = roots.items;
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
        const descendants = if (tasks and node.repeated) null else children.get(node.record.id);
        try tree.row(node, remaining[1 .. depth + 1], descendants != null);
        if (descendants) |group| {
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

pub fn printChoice(result: graph.Choice, arena: mem.Allocator, list: *List) !void {
    const width = list.key_width;
    list.key_width = 0;
    defer list.key_width = width;
    try list.row(.{ .text = result.subject }, @tagName(result.status), if (result.data) |d| (if (d.empty()) null else d.bytes) else null, null);
    if (result.missing.len != 0) try list.field("Missing", try mem.join(arena, ", ", result.missing));
    switch (result.status) {
        .resolved => for (result.fallbacks) |f| try list.field("Fallback", try arena.print("{s} authorized by {s} on {s}", .{ f.base, f.action, f.rule })),
        .unknown => if (result.missing.len == 0) try list.field("Reason", "No approved rule applies."),
        .conflict => try list.field("Reason", "Applicable rules disagree. No value selected."),
        .paused => try list.field("Reason", "The applicable rule is on hold."),
        .withdrawn => try list.field("Reason", "The applicable approval was withdrawn."),
        .review => try list.field("Reason", "Review the exception and its base approval."),
        .blocked => try list.field("Reason", "A rule explicitly blocks automatic selection."),
        .unavailable => try list.field("Reason", "The base approval is unavailable."),
    }
}

fn graphList(out: Output, project: Project, registry: ?Registry, nodes: []const graph.Node) !List {
    var list = out.list();
    list.spaced = true;
    if (!out.tty) return list;
    var ids: std.ArrayList(Str) = .empty;
    for (nodes) |node| {
        try ids.append(project.arena, node.record.id);
        try ids.appendSlice(project.arena, node.superseded_by);
        for (node.links) |link| try ids.append(project.arena, link.target);
    }
    list.abbreviateIds(project, registry, ids.items);
    return list;
}

pub fn printGraph(out: Output, project: Project, registry: ?Registry, result: graph.Result) !void {
    if (out.json) return out.result(result);
    const arena = project.arena;
    var list = try graphList(out, project, registry, result.matches);
    for (result.attention) |item| try list.notice(arena, item);
    if (result.resolution) |choice| try printChoice(choice, arena, &list);
    for (result.matches) |node| try printNode(node, arena, &list);
    try list.omitted(result.omitted, .record, false);
    try printChecks(&list, result.matches);
    if (result.matches.len == 0) try list.hint("No matching records.");
}

fn printResolution(out: Output, project: Project, registry: ?Registry, result: graph.Resolution) !void {
    if (out.json) return out.result(result);
    var list = try graphList(out, project, registry, result.candidates);
    try printChoice(result.choice, project.arena, &list);
    for (result.candidates) |node| try printNode(node, project.arena, &list);
    try printChecks(&list, result.candidates);
}

fn printChecks(list: *List, nodes: []const graph.Node) !void {
    for (nodes) |node| if (node.check.status != .unverified) return;
    if (nodes.len == 0) return;
    try list.term.writer.writeByte('\n');
    try list.hint(List.uncheckedNote(nodes.len));
}

fn showEvidence(init: std.process.Init, project: Project, record: Record, options: evidence.Options, out: Output) !void {
    const arena = project.arena;
    const report = try evidence.inspect(project, init.environ_map, try .fromRecord(arena, record), options);
    if (out.json) return out.result(report);
    var list = out.list();
    try list.record(record.summary);
    const checked = report.at orelse report.verified;
    try list.field("Last check", if (checked) |at| try terminal.date(arena, at, .minute) else "Not recorded");
    if (report.at != null) {
        if (report.commit) |hash| try list.idField("Commit", hash) else try list.field("Commit", "Unavailable");
        if (report.local_edits orelse true) try list.field("Local edits", if (report.local_edits == null) "Unknown" else "Yes");
    }
    for (report.changed) |condition| try list.field("Changed", try condition.describe(arena));
    for (report.unknown) |condition| try list.field("Unknown", try condition.describe(arena));
    for (report.unchanged) |condition| try list.field("Unchanged", try condition.describe(arena));
}

pub fn runGraph(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    var context = try arguments.versionContext(try arguments.readContext(init, project, args));
    const registry = if (out.tty and !out.quiet) Registry.openLocal(init, project) else null;
    defer if (registry) |r| r.close();
    if (args.topic == .resolve) {
        const result = try graph.resolve(try args.one(), context);
        return printResolution(out, project, registry, result);
    }
    const relation = if (try args.once("--relation")) |name| try arguments.parseLinkField(name) else null;
    if (try args.once("--follow")) |value| {
        context.follow = std.meta.stringToEnum(graph.Follow, value) orelse return invalid("Use --follow reasons or --follow effects.", .{});
    }
    const question = try args.once("--leads");
    if (question) |value| {
        if (context.follow == null) return invalid("Use --leads with --follow reasons or effects.", .{});
        if (mem.trim(u8, value, " \t\n\r").len == 0) return invalid("Supply a question for --leads.", .{});
        if (out.quiet) return invalid("Omit --quiet to keep text leads separate from saved links.", .{});
    }
    const brief = args.remove("--brief") != null;
    const requested_depth = try args.count("--depth", 0);
    const requested_limit = try args.limit();
    const kind = try args.recordType();
    if (kind != null and kind != .task) return invalid("Use --type task for a task hierarchy or omit --type to trace all memory types.", .{});
    const all = args.remove("--all") != null;
    if (kind == .task or args.values.items.len == 0) {
        const root = if (args.values.items.len == 0) null else try project.resolve(try args.one());
        if (root == null and context.follow != null) return invalid("Supply a starting memory for --follow.", .{});
        if (question != null or context.conditions.len != 0 or (relation != null and relation != .REQUIRES))
            return invalid("Use 'tree ID' without --type for a trace with these options.", .{});
        const result = graph.TaskTree.read(project, .{
            .root = root,
            .all = all,
            .effects = context.follow == .effects,
            .depth = requested_depth orelse std.math.maxInt(usize),
            .limit = requested_limit orelse std.math.maxInt(usize),
        }) catch |err| switch (err) {
            error.ExpectedTask => return invalid("Start with a task or omit --type task to follow this memory's links.", .{}),
            else => return err,
        };
        return printTree(out, project, registry, result, brief, null);
    }
    if (all) return invalid("A memory trace already includes closed tasks. Use --all with 'tree' or 'tree ID --type task'.", .{});
    const depth = requested_depth orelse 2;
    const limit = requested_limit orelse 30;
    const id = try project.resolve(try args.one());
    const result = try graph.traverse(id, context, .trace, relation, depth, limit);
    const leads = if (question) |text| try lorebin.search.ranking.leads.forTrace(project, result, text, context.follow.?, limit, brief) else null;
    return printTree(out, project, registry, result, brief, leads);
}

const ItemView = union(enum) {
    summary,
    brief,
    full,
    similar: struct { selection: Registry.Selection, limit: ?usize },
};

pub fn runShow(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const arena = init.arena.allocator();
    switch (args.topic.show) {
        .item => return showItem(init, args, root, out),
        .history => return records.runHistory(init, args, root, out),
        else => {},
    }
    const project = try checkout.open(init, root, false);
    defer project.close();
    switch (args.topic.show) {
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
                    try terminal.write(out.term, .id, id);
                    try out.term.writer.writeByte(' ');
                }
                try out.location(try arguments.displayPath(arena, hit.path), hit.line, null, hit.text);
            }
        },
        .item, .history => unreachable,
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
            const claim = result.claim.?;
            var list = out.list();
            try list.header(claim.id, "claim", result.record.?.title, null);
            try list.idField("Task", claim.task);
            try list.field("Agent", claim.actor);
            try list.field("Status", claim.status);
            try list.field("Number", try arena.print("{d}", .{claim.number}));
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
        } else try show.render(data.record, .{ .origin = "Private draft", .target = data.item.target });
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
                .origin = try suggestionState(arena, suggestion.status),
                .submitted_by = suggestion.actor,
                .target = suggestion.record,
            });
        }
    }
    return true;
}

fn suggestionState(arena: mem.Allocator, status: Str) !Str {
    return arena.print("{c}{s} suggestion", .{ std.ascii.toUpper(status[0]), status[1..] });
}

const Version = struct { revision: Str, body: Str };

fn readRevision(init: std.process.Init, project: Project, id: Str, prefix: Str) !Version {
    if (prefix.len > 64 or mem.findNone(u8, prefix, "0123456789abcdef") != null) return error.MissingRecord;
    if (prefix.len < 4) return invalid("Use at least the first 4 characters of a revision hash.", .{});
    const current = try project.readIfPresent(id);
    if (current) |record| {
        if (eq(record.summary.revision, prefix)) return .{ .revision = prefix, .body = record.text };
    }
    const client = try Session.open(init, project, null, null);
    defer client.close();
    const revision = if (prefix.len == 64) prefix else blk: {
        const reply = try client.query(.{ .history = .{ .id = id, .compact = true } });
        var match: ?Str = null;
        var saved = mem.tokenizeScalar(u8, reply.body orelse "", '\n');
        while (saved.next()) |hash| match = try matchRevision(match, hash, prefix);
        for (reply.archived) |hash| match = try matchRevision(match, hash, prefix);
        break :blk match orelse return error.MissingRecord;
    };
    if (current) |record| if (eq(record.summary.revision, revision)) return .{ .revision = revision, .body = record.text };
    const reply = try client.query(.{ .history = .{ .id = id, .revision = .{ .bytes = revision } } });
    const body = reply.body orelse return error.InvalidResponse;
    if (!eq(try Record.revision(project.arena, body), revision)) return error.StaleRevision;
    return .{ .revision = revision, .body = body };
}

fn matchRevision(found: ?Str, hash: Str, prefix: Str) !?Str {
    if (!mem.startsWith(u8, hash, prefix)) return found;
    if (found) |other| if (!eq(other, hash)) {
        diagnostic(.red, "Several revisions start with '{s}'. Use more characters.", .{prefix});
        return error.Ambiguous;
    };
    return hash;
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
    }
    const project, const local = try checkout.select(current, registry, target);
    if (reference.project != null) reference.project = project.id;
    defer if (!local) project.close();
    if (info or (bare_slug and target != null)) {
        if (view != .summary or options.revision != null or options.markdown) return error.InvalidInput;
        return out.projectInfo(project, registry);
    }
    var target_item: Item = if (options.revision != null and Project.isId(reference.ref))
        .{ .record = reference.ref }
    else
        item_here orelse try Session.resolveItem(project, registry, reference);
    var record = switch (target_item) {
        .record => |id| if (options.revision) |rev| blk: {
            const version = try readRevision(init, project, id, rev);
            if (options.markdown) return if (out.json) out.result(version.body) else out.term.writer.writeAll(version.body);
            break :blk try Record.parseStored(arena, id, version.body, version.revision);
        } else try project.read(id),
        .suggestion => |item| if (options.revision == null) try item.asRecord(project) else return error.InvalidInput,
    };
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
            .origin = try suggestionState(arena, @tagName(item.state.status)),
            .suggestion = item.view(here),
            .sender_label = try item.senderLabel(project),
        });
    }
    if (view == .similar) {
        if (!local and selection.mode == null) {
            selection.mode = .projects;
            try selection.projects.put(arena, project.id, 0);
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
    const live = if (out.json and record.summary.type == .task and options.revision == null)
        try taskAccess(init, project, record.summary, options.agent)
    else
        TaskAccess{};
    const replacements: ?[]const Str = if (options.revision != null or record.summary.type == .task) null else blk: {
        const history = index.replacementHistory(project) catch |err| {
            diagnostic(null, "Could not check for replacements ({t}).", .{err});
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
                .claim = live.claim,
                .available_actions = live.actions.available_actions,
                .blocked_actions = live.actions.blocked_actions,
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
        for (replacements orelse &.{}) |id| diagnostic(null, "Superseded by {s}.", .{id});
        if (record.summary.conflicts_with) |id| diagnostic(null, "Conflicts with {s}. Run 'lorebin doctor'.", .{id});
        return out.term.writer.print("{s} revision {s}\n{s}", .{ record.summary.id, record.summary.revision, record.text });
    }
    if (record.summary.type != .task) {
        if (!out.json) return Show.init(arena, out, view == .brief).render(record, .{ .replacements = replacements orelse &.{} });
        if (view == .brief) record.content = record.content.preview(480);
        var summary = try record.description(arena);
        if (view == .brief) {
            summary = try excerpt(arena, summary, 480, .start);
            return out.result(.{ .record = briefRecord(record.summary), .subject = record.subject, .conditions = record.conditions, .content = record.content, .summary = summary, .superseded_by = replacements });
        }
        return out.result(.{ .record = record.summary, .subject = record.subject, .conditions = record.conditions, .content = record.content, .summary = summary, .tags = record.tags, .files = record.files, .links = record.links, .superseded_by = replacements });
    }
    const live_work = if (options.revision == null) try workContext(project, record, init.environ_map) else null;
    if (!out.json) {
        const owner = if (options.revision == null and record.taskHasStatus("OPEN"))
            Session.workOwner(init, project, record.summary.id) catch |err| blk: {
                diagnostic(null, "Could not check the current claim ({t}).", .{err});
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
    try printWorkSummary(arena, record, live_work, view == .brief, out, live);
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
        if (try project.prerequisiteCompleted(link.target)) continue;
        if (!Record.contains(unresolved.items, link.target)) try unresolved.append(arena, link.target);
    }
    return .{ .unresolved = unresolved.items, .changed = try changedInputs(project, record, env) };
}

fn describeChange(arena: mem.Allocator, change: evidence.Change) !Str {
    const latest = try terminal.date(arena, change.latest orelse
        return arena.print("{s} ({s})", .{ change.path, if (change.approximate) "modified, approximate" else if (change.source == .content) "changed since check" else "changed since recorded commit" }), .day);
    const count = change.commits orelse return arena.print("{s} (modified {s}, approximate)", .{ change.path, latest });
    return arena.print("{s} ({d} commit{s}, latest {s})", .{ change.path, count, if (count == 1) "" else "s", latest });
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

pub const TaskAccess = struct {
    claim: ?lorebin.Claim = null,
    actions: lorebin.Eligibility.Actions = .{},
    available: bool = false,
};

pub fn taskAccess(init: std.process.Init, project: Project, task: Record.Summary, agent: ?Str) !TaskAccess {
    var observing = project;
    observing.observing = true;
    const session = try Session.open(init, observing, agent, null);
    defer session.close();
    const live = session.query(.{ .timeline = .{ .id = task.id } }) catch |err| switch (err) {
        error.Offline, error.GenerationChanged => return .{},
        else => return err,
    };
    if (!eq(live.record.?.revision, task.revision)) return .{};
    return .{ .claim = live.claim, .actions = try arguments.access.actions(init, live.actions), .available = true };
}

fn printWorkSummary(arena: mem.Allocator, record: Record, current: ?WorkContext, brief: bool, out: Output, live: TaskAccess) !void {
    const unresolved = if (current) |context| context.unresolved else null;
    const changed = if (current) |context| context.changed else null;
    const work = record.taskSummary();
    const flow = record.workflow.?;
    const progress = work.progress orelse work.attempts;
    if (brief) {
        return out.result(.{
            .record = briefRecord(record.summary),
            .workflow = flow,
            .claim = live.claim,
            .available_actions = live.actions.available_actions,
            .blocked_actions = live.actions.blocked_actions,
            .objective = if (work.objective) |text| try excerpt(arena, text, 240, .start) else null,
            .progress = if (progress) |text| try excerpt(arena, text, 480, .end) else null,
            .verification = if (work.verification) |text| try excerpt(arena, text, 320, .end) else null,
            .verified = record.verified,
            .changed_files = changed,
            .unresolved = unresolved,
            .next_step = work.next,
        });
    }
    const format: enum { summary, changed } = if (changed != null and changed.?.len > 0) .changed else .summary;
    switch (format) {
        inline else => |mode| return out.result(.{
            .record = record.summary,
            .subject = record.subject,
            .conditions = record.conditions,
            .content = record.content,
            .files = record.files,
            .tags = record.tags,
            .links = record.links,
            .workflow = flow,
            .claim = live.claim,
            .available_actions = live.actions.available_actions,
            .blocked_actions = live.actions.blocked_actions,
            .objective = work.objective orelse record.summary.title,
            .progress = progress,
            .verification = work.verification,
            .verified = record.verified,
            .changed_files = if (mode == .summary) {} else changed,
            .unresolved = unresolved,
            .next_step = work.next,
        }),
    }
}

test "tree lines continue through wrapped parents but stop at leaves and repeated tasks" {
    var tmp: lorebin.testing.TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const task = struct {
        fn make(id: Str, title: Str, slug: ?Str, parent: ?Str, depth: usize, repeated: bool) graph.TaskTree.Match {
            return .{
                .record = mem.zeroInit(Record.Summary, .{ .type = .task, .status = "OPEN", .id = id, .title = title, .slug = slug }),
                .depth = depth,
                .via = if (parent) |parent_id| .{ .source = parent_id, .target = id, .relation = "requires" } else null,
                .repeated = repeated,
            };
        }
    }.make;
    const goal = task("z7vb", "Improve speech recognition accuracy", "speech", null, 0, false);
    const parent = task("aftr", "Evaluate the model on real recordings", null, "z7vb", 1, false);
    const repeated = task("aftr", parent.record.title, null, "z7vb", 1, true);
    const leaf = task("xwxa", "Establish a baseline for dictation", null, "aftr", 2, false);
    var buf: [1024]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    var out: Output = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 48, .tty = false, .json = false };
    const tree: graph.TaskTree = .{ .matches = &.{ goal, parent, repeated, leaf }, .omitted = 0 };
    try printTree(out, project, null, tree, false, null);
    try std.testing.expectEqualStrings(
        \\z7vb [task] Improve speech recognition accuracy
        \\│           · speech
        \\├─ aftr [task] Evaluate the model on real
        \\│  │           recordings
        \\│  └─ xwxa [task] Establish a baseline for
        \\│                 dictation
        \\└─ aftr [shared task] Evaluate the model on real
        \\                      recordings
        \\
    , w.buffered());
    w.end = 0;
    out.columns = 96;
    try printTree(out, project, null, tree, true, null);
    try std.testing.expectEqualStrings(
        \\z7vb [task]
        \\├── aftr [task]
        \\│   └── xwxa [task]
        \\└── aftr [shared task]
        \\
    , w.buffered());
    w.end = 0;
    out.term.mode = .escape_codes;
    try printTree(out, project, null, tree, true, null);
    try std.testing.expect(mem.find(u8, w.buffered(), "\x1b[2m├── \x1b[0m\x1b[36maftr\x1b[0m \x1b[2m\x1b[35mtask\x1b[0m\n") != null);
    try std.testing.expect(mem.endsWith(u8, w.buffered(), "\x1b[2m└── \x1b[0m\x1b[36maftr\x1b[0m \x1b[2mtask\x1b[0m\n"));
    w.end = 0;
    out.columns = 48;
    try printTree(out, project, null, tree, false, null);
    try std.testing.expect(mem.endsWith(u8, w.buffered(), "\x1b[2m└─ \x1b[0m\x1b[36maftr\x1b[0m \x1b[2mtask\x1b[0m \x1b[2mEvaluate the model on real\x1b[0m\n" ++
        "\x1b[2m   \x1b[0m          \x1b[2mrecordings\x1b[0m\n"));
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
    var show: Show = .{ .arena = a, .list = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 80 }, .brief = false };
    try show.render(rec, .{});
    try std.testing.expectEqualStrings(
        \\abcdn1234567 [note] Import took less time
        \\Created 18 Dec 2026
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
    show.list.columns = 36;
    try show.render(rec, .{});
    try std.testing.expect(mem.find(u8, w.buffered(), "  cases      48\n  correct    23\n  delta    -1.5\n") != null);
    var lines = mem.splitScalar(u8, w.buffered(), '\n');
    while (lines.next()) |text| try std.testing.expectEqual(text.len, terminal.lineEnd(text, 0, 36));
    w.end = 0;
    show.list.columns = 80;
    show.brief = true;
    try show.render(rec, .{});
    try std.testing.expectEqualStrings("abcdn1234567 [note] Import took less time\n\nThe second run was faster.\n", w.buffered());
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
    const show: Show = .{ .arena = a, .list = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 120 }, .brief = true };
    try show.render(rec, .{ .replacements = &.{"bbcdf1234567"} });
    try std.testing.expect(mem.find(u8, w.buffered(), "citation rule on 17\n") != null);
    try std.testing.expect(mem.find(u8, w.buffered(), "Superseded by bbcdf1234567") != null);
    try std.testing.expect(mem.endsWith(u8, w.buffered(), "single worker. ...\n"));
}

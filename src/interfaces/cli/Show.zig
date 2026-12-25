const lorebin = @import("lorebin");
const Show = @This();
const std = @import("std");
const mem = std.mem;
const terminal = @import("terminal.zig");
const Output = @import("Output.zig");
const Record = lorebin.Record;
const List = @import("List.zig");
const Suggestion = lorebin.storage.Suggestion;
const verification = lorebin.storage.verification;
const excerpt = lorebin.search.recall.excerpt;
const Str = []const u8;
const Color = std.Io.Terminal.Color;

arena: mem.Allocator,
term: std.Io.Terminal,
columns: usize,
brief: bool,

pub const Context = struct {
    replacements: []const Str = &.{},
    unresolved: []const Str = &.{},
    changed: []const verification.Change = &.{},
    owner: ?Str = null,
    origin: ?Str = null,
    suggestion: ?Suggestion.View = null,
    sender_label: ?Str = null,
    submitted_by: ?Str = null,
    target: ?Str = null,
};

pub fn init(arena: mem.Allocator, out: Output, brief: bool) Show {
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
    try terminal.metadata(s.term, s.columns, .dotted, &.{ id, label, slug, date });
    if (!s.brief and !mem.eql(u8, created, updated)) {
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
    var evidence: ?Str = null;
    for (rec.sections) |part| {
        const name = part.baseHeading();
        const text = mem.trim(u8, part.text, " \t\r\n");
        if (text.len == 0) continue;
        if (std.ascii.eqlIgnoreCase(name, "Applicability")) {
            scope = text;
        } else if (std.ascii.eqlIgnoreCase(name, "Evidence")) {
            evidence = text;
        } else if (std.ascii.eqlIgnoreCase(name, "Rationale")) {
            rationale = text;
        } else if (rec.summary.type == .rule and std.ascii.eqlIgnoreCase(name, "Recheck")) {
            continue;
        } else if (lead == null or std.ascii.eqlIgnoreCase(name, "Rule") or std.ascii.eqlIgnoreCase(name, "Findings")) {
            if (try verification.Check.fromSection(s.arena, part) != null) continue;
            var paragraphs = part.paragraphs();
            lead = paragraphs.next();
        }
    }
    const data = rec.content.data;
    const values = try data.displayMetrics(s.arena, rec.summary.type);
    if (!data.empty() and values.len == 0) try s.section("Data", try s.preview(data.bytes));
    if (try s.preview(lead)) |text| {
        try s.term.writer.writeByte('\n');
        try s.line(0, text, null);
    }
    try s.note(rec.content.execution, lead != null, values);
    if (!s.brief or lead == null) try s.section("Evidence", try s.preview(evidence));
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
        if (!mem.eql(u8, text, rec.summary.title)) try s.section("Objective", try s.preview(text));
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
            if (kind == .REQUIRES and lorebin.search.Index.contains(info.unresolved, link.target)) continue;
            if (!started) {
                try s.heading(kind.name(.label));
                started = true;
            }
            const id = try link.display(s.arena);
            try s.line(2, id, terminal.id_color);
        }
    }
}

pub fn claim(s: Show, title: Str, attempt: lorebin.Attempt) !void {
    const label = try s.arena.print("{s} claim #{d} · {s}", .{ attempt.status, attempt.number, attempt.actor });
    try s.header(title, attempt.id, label, null, "", "");
    try s.section("Reason", attempt.reason);
    try s.reference("Work", attempt.task);
}

pub fn render(s: Show, rec: Record, info: Context) !void {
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
        if (item.state.record_id) |id| try s.reference("Record", id);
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

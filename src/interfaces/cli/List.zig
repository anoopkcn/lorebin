const lorebin = @import("lorebin");
const List = @This();
const std = @import("std");
const Io = std.Io;
const terminal = @import("terminal.zig");
const Color = Io.Terminal.Color;
const mem = std.mem;
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const ShortIds = lorebin.storage.ShortIds;
const Record = lorebin.Record;
const Passage = lorebin.search.retrieval.Passage;
const Assessment = lorebin.storage.evidence.Assessment;
const Suggestion = lorebin.storage.Suggestion;
const Str = []const u8;

term: Io.Terminal,
columns: usize = 0,
key_width: usize = Project.id_len,
table_column: ?usize = null,
short_ids: ?ShortIds = null,
spaced: bool = false,
started: bool = false,
shared_paths: bool = false,
layout: enum { details, compact } = .details,

const label_width: usize = 16;

fn itemId(entry: anytype) Str {
    if (@TypeOf(entry) == Suggestion.View) return entry.item.id;
    return if (@hasField(@TypeOf(entry), "id")) entry.id else entry.record.id;
}

pub fn abbreviate(list: *List, project: Project, registry: ?Registry, items: anytype) void {
    var keys: [64]Str = undefined;
    const displayed = if (items.len <= keys.len) blk: {
        for (items, 0..) |entry, i| keys[i] = itemId(entry);
        break :blk keys[0..items.len];
    } else null;
    list.short_ids = ShortIds.load(project, registry, displayed) catch null;
    if (list.short_ids != null) list.key_width = 0;
    for (items) |entry| list.measure(itemId(entry));
}

pub fn displayKey(list: List, id: Str) Str {
    return if (list.short_ids) |ids| ids.shorten(id) else id;
}

pub fn measure(list: *List, id: Str) void {
    list.key_width = @max(list.key_width, list.displayKey(id).len);
}

pub fn recordLabel(kind: Record.Kind, status: ?Str) Str {
    if (kind != .task) return @tagName(kind);
    return if (mem.eql(u8, status.?, "CLOSED")) "closed task" else "open task";
}

pub fn dispositionLabel(buf: []u8, kind: Record.Kind, disposition: Record.Standing.Disposition) !Str {
    if (kind == .task and disposition == .unavailable) return "closed task, outcome unknown";
    return std.fmt.bufPrint(buf, "{t} {t}", .{ disposition, kind });
}

pub fn recordTitle(list: *List, id: Str, kind: Record.Kind, status: ?Str, title: Str, slug: ?Str) !void {
    try list.header(id, recordLabel(kind, status), if (kind == .task) statusColor(status.?) else null, title, slug);
}

pub fn header(list: *List, id: Str, label: Str, color: ?Color, title: Str, slug: ?Str) !void {
    if (list.layout == .compact) return list.row(.item, list.displayKey(id), label, color, title, slug);
    try list.item(id, label, color, null);
    try list.titleField(title);
    if (slug) |name| try list.idField("Slug", name);
}

fn statusColor(status: Str) ?Color {
    if (std.ascii.eqlIgnoreCase(status, "OPEN")) return .yellow;
    for ([_]Str{ "CLOSED", "APPROVED", "ACCEPTED" }) |label| {
        if (std.ascii.eqlIgnoreCase(status, label)) return .green;
    }
    for ([_]Str{ "WITHDRAWN", "REJECTED", "DISMISSED" }) |label| {
        if (std.ascii.eqlIgnoreCase(status, label)) return .dim;
    }
    return if (Record.isUnapproved(status)) .yellow else null;
}

pub fn record(list: *List, s: Record.Summary) !void {
    if (s.disposition) |d| {
        var label: [48]u8 = undefined;
        return list.header(s.id, try dispositionLabel(&label, s.type, d), .yellow, s.title, s.slug);
    }
    try list.recordTitle(s.id, s.type, s.status, s.title, s.slug);
    if (s.conflicts_with) |id| try list.warningField("Conflicts with", id, terminal.id_color);
    if (s.type != .task) {
        if (s.status) |status| try list.statusField(status);
    }
}

pub fn typeCounts(list: List, heading: ?Str, counts: Record.Counts, kinds: []const Record.Kind) !void {
    var buf: [256]u8 = undefined;
    var line = Io.Writer.fixed(&buf);
    var start: usize = 0;
    var indent: usize = 0;
    if (heading) |text| {
        try terminal.write(list.term, .bold, text);
        try list.term.writer.writeAll("  ");
        indent = text.len + 2;
    }
    for (kinds) |kind| {
        const n = counts.get(kind);
        const end = line.end;
        if (end != 0) try line.writeAll(" · ");
        const next_start = line.end;
        try line.print("{d} {t}{s}", .{ n, kind, if (n == 1) "" else "s" });
        if (end != 0 and list.columns != 0 and terminal.endColumn(line.buffered()[start..], indent) > list.columns) {
            try terminal.line(list.term, .dim, "{s}", .{line.buffered()[start..end]});
            try list.term.writer.splatByteAll(' ', indent);
            start = next_start;
        }
    }
    try terminal.line(list.term, .dim, "{s}", .{line.buffered()[start..]});
}

pub fn details(list: *List, arena: mem.Allocator, summary: Record.Summary, data: anytype) !void {
    try list.record(summary);
    try list.contentDetails(arena, summary, data, true);
}

fn contentDetails(list: *List, arena: mem.Allocator, summary: Record.Summary, data: anytype, sections: bool) !void {
    if (data.subject) |name| try list.field("Subject", name);
    for (data.conditions) |c| try list.field("Context", try arena.print("{s}={s}", .{ c.name, c.value }));
    const content = data.content;
    if (content.execution.command) |command| try list.field("Command", command);
    const metrics = try content.data.displayMetrics(arena, summary.type);
    if (metrics.len > 0) {
        var values = Io.Writer.Allocating.init(arena);
        for (metrics, 0..) |metric, i| {
            if (i != 0) try values.writer.writeByte(' ');
            try values.writer.print("{s}={d}{s}", .{ metric.name, metric.value, metric.unit orelse "" });
        }
        try list.field(if (metrics.len == 1) "Metric" else "Metrics", values.written());
    } else if (!content.data.empty()) try list.field("Data", content.data.bytes);
    if (!sections) return;
    if (content.recheck) |text| try list.field("Recheck", text);
    if (content.rationale) |text| try list.field("Rationale", text);
}

pub fn pathTemplate(list: List) !void {
    try list.term.writer.writeByte('\n');
    try list.field("Paths", ".lorebin/records/<ID>/RECORD.md");
}

pub fn passages(list: List, summary: Record.Summary, items: []const Passage, truncated: bool) !void {
    for (items, 0..) |p, i| {
        const title = p.line == 1 and mem.eql(u8, p.text, summary.title);
        const label = if (summary.type == .task and p.heading.len == 0) "Task" else p.heading;
        if (list.shared_paths and i == 0) {
            var buf: [32]u8 = undefined;
            if (!title and label.len == 0) {
                try list.field(std.fmt.bufPrint(&buf, "Line {d}", .{p.line}) catch unreachable, p.text);
                continue;
            }
            try list.field("Line", std.fmt.bufPrint(&buf, "{d}", .{p.line}) catch unreachable);
        }
        if (!title) try list.passage(label, p.text);
    }
    if (truncated) try list.warningField("More context", "Use show ID --full before relying on this passage.", null);
}

pub fn assessment(list: List, arena: mem.Allocator, check: Assessment) !void {
    try list.field("Verification", try check.describe(arena));
    if (check.changed) |reason| try list.warningField("Recheck", reason, null);
    if (check.unknown) |reason| try list.field("Unknown", reason);
}

pub fn links(list: List, arena: mem.Allocator, items: []const Record.Link) !void {
    for (items) |link| switch (link.kind) {
        inline else => |kind| try list.idField(kind.name(.label), try link.display(arena)),
    };
}

pub fn replacements(list: List, ids: []const Str) !void {
    for (ids) |id| try list.warningField("Superseded by", id, terminal.id_color);
}

pub fn correction(list: List, fix: lorebin.search.retrieval.Correction) !void {
    try terminal.line(list.term, .yellow, "Spelling: {s} -> {s}", .{ fix.from, fix.to });
}

pub const weak_notice = "Weak matches: these records may cover the topic without answering the question.";

pub fn unmatchedWords(arena: mem.Allocator, words: []const Str) !Str {
    const text = try mem.join(arena, ", ", words);
    return lorebin.search.recall.excerpt(arena, text, 120, .start);
}

pub fn weak(list: *List) !void {
    try terminal.line(list.term, .yellow, weak_notice, .{});
    try list.term.writer.writeByte('\n');
}

pub fn omitted(list: List, count: usize, unit: enum { record, match, passage }, adjustable: bool) !void {
    if (count == 0) return;
    if (list.started) try list.term.writer.writeByte('\n');
    const plural: Str = if (count == 1) "" else if (unit == .match) "es" else "s";
    try terminal.line(list.term, .dim, "{d} {t}{s} omitted.{s}", .{ count, unit, plural, if (adjustable) " Use --limit or --max-bytes to show more." else "" });
}

const SuggestionView = enum { brief, full, history };

pub fn suggestion(list: *List, s: Suggestion, box: Suggestion.Box, view: SuggestionView, sender: Str) !void {
    var buf: [32]u8 = undefined;
    const label = std.fmt.bufPrint(&buf, "{t} {t}", .{ s.state.status, s.type }) catch unreachable;
    if (list.layout == .compact) list.table_column = list.key_width + label.len + 6;
    try list.header(s.id, label, switch (s.state.status) {
        .pending, .accepting => .yellow,
        .accepted => .green,
        .dismissed, .withdrawn => .dim,
    }, s.title, s.slug);
    if (view != .brief or (box == .inbox and !s.state.isLocal())) try list.idField("From", sender);
    if (box == .outbox) try list.idField("To", s.state.recipient);
    if (view != .history or s.state.status == .accepting) {
        if (s.reason) |reason| try list.field("Reason", reason);
        if (s.state.record_id) |id| try list.idField("Record", id);
    }
    if (view == .brief) {
        if (s.request) |text| try list.field("Request", text);
    }
}

pub fn suggestionDetails(list: *List, project: Project, s: Suggestion, draft: Record, view: SuggestionView) !void {
    try list.suggestion(s, s.state.boxFor(project.id), view, try s.senderLabel(project));
    try list.contentDetails(project.arena, draft.summary, draft, view != .full);
    try list.links(project.arena, draft.links);
    if (draft.files.len != 0) try list.field("Files", try mem.join(project.arena, ", ", draft.files));
    if (draft.tags.len != 0) try list.field("Tags", try mem.join(project.arena, ", ", draft.tags));
    for (s.local_tags) |tag| try list.field("Local tag", tag);
    if (view == .full) {
        const body = mem.trimEnd(u8, s.body orelse "", "\r\n");
        if (body.len != 0) try list.term.writer.print("\n{s}\n", .{body});
        for (s.evidence orelse &.{}) |entry| {
            try list.term.writer.writeByte('\n');
            try list.field(switch (entry.event) {
                .changes_requested => "Request",
                .follow_up => "Follow-up",
                else => "Review",
            }, entry.section);
            try list.term.writer.print("\n{s}\n", .{entry.text});
        }
    }
}

pub fn history(list: *List, entries: []const Suggestion.Entry) !void {
    list.key_width = "2000-01-01T00:00:00.000Z".len;
    list.spaced = true;
    for (entries) |entry| {
        const label: Str, const color: ?Color = switch (entry.event) {
            .submitted => .{ "submitted", .yellow },
            .edited => .{ "edited", .yellow },
            .review => .{ "review", null },
            .changes_requested => .{ "request", .yellow },
            .follow_up => .{ "follow-up", null },
            .accepted => .{ "accepted", .green },
            .dismissed, .withdrawn => .{ @tagName(entry.event), .dim },
        };
        try list.row(.event, entry.timestamp orelse "Time unknown", label, color, entry.project, null);
        if (entry.title) |title| try list.field("Title", title);
        if (entry.reviewer) |name| try list.field("Reviewer", name);
        if (entry.record_id) |id| try list.idField("Record", id);
        if (entry.reason) |reason| try list.field("Reason", reason);
        if (entry.text) |text| {
            if (text.len != 0) try list.passage(entry.section orelse "Submission", mem.trimEnd(u8, text, "\r\n"));
        }
        if (entry.branch) |branch| try list.field("Branch", branch);
        if (entry.commit) |commit| try list.idField("Commit", commit);
        if (entry.revision) |rev| try list.idField("Revision", rev);
    }
}

pub fn item(list: *List, id: Str, label: Str, color: ?Color, title: ?Str) !void {
    try list.row(.item, list.displayKey(id), label, color, title, null);
}

pub fn typedRow(list: *List, id: Str, kind: Record.Kind, title: Str, slug: ?Str) !void {
    try list.row(.listed, list.displayKey(id), @tagName(kind), null, title, slug);
}

pub fn recordRow(list: *List, s: Record.Summary) !void {
    const state = s.disposition orelse return list.typedRow(s.id, s.type, s.title, s.slug);
    var label: [48]u8 = undefined;
    try list.row(.listed, list.displayKey(s.id), try dispositionLabel(&label, s.type, state), .yellow, s.title, s.slug);
}

fn stackTitle(list: List, column: usize) bool {
    return list.columns != 0 and list.columns < column + 16;
}

fn row(list: *List, kind: enum { item, listed, event }, key: Str, label: Str, color: ?Color, title: ?Str, slug: ?Str) !void {
    list.key_width = @max(list.key_width, key.len);
    const w = list.term.writer;
    const used = list.key_width + 4 + label.len;
    const column = if (kind == .listed) used + 2 else @max(used + 2, list.table_column orelse list.key_width + 4 + label_width);
    const stacked = list.stackTitle(column);
    if (list.started and (list.spaced or stacked)) try w.writeByte('\n');
    list.started = true;
    try terminal.write(list.term, if (kind == .event) .dim else terminal.id_color, key);
    const width = if (stacked and kind != .listed) key.len else list.key_width;
    const split = list.columns != 0 and width + 4 + label.len > list.columns;
    if (split) try w.writeByte('\n');
    try w.splatByteAll(' ', if (split) 2 else width - key.len + 2);
    try w.writeByte('[');
    try terminal.write(list.term, color, label);
    try w.writeByte(']');
    const text = title orelse return w.writeByte('\n');
    if (stacked) try w.writeAll("\n  ") else try w.splatByteAll(' ', column - used);
    const indent = if (stacked) 2 else column;
    const tint = if (kind == .event) terminal.id_color else terminal.title_color;
    const name = slug orelse return list.value(indent, text, tint);
    var rest = text;
    while (true) {
        const end = if (list.columns > indent) terminal.lineEnd(rest, indent, list.columns) else rest.len;
        try terminal.write(list.term, tint, rest[0..end]);
        if (end == rest.len) break;
        try w.writeByte('\n');
        try w.splatByteAll(' ', indent);
        rest = mem.trimStart(u8, rest[end..], " \t");
    }
    const col = terminal.endColumn(rest, indent);
    var lead: Str = " · ";
    if (list.columns > indent and terminal.endColumn(name, terminal.endColumn(lead, col)) > list.columns) {
        try w.writeByte('\n');
        try w.splatByteAll(' ', indent);
        lead = "· ";
    }
    try terminal.write(list.term, .dim, lead);
    try terminal.write(list.term, terminal.id_color, name);
    try w.writeByte('\n');
}

pub fn field(list: List, label: Str, text: Str) !void {
    try list.detail(label, text, .bold, null);
}

pub fn idField(list: List, label: Str, text: Str) !void {
    try list.detail(label, text, .bold, terminal.id_color);
}

pub fn titleField(list: List, title: Str) !void {
    try list.detail("Title", title, .bold, terminal.title_color);
}

pub fn statusField(list: List, status: Str) !void {
    try list.detail("Status", status, .bold, statusColor(status));
}

pub fn warningField(list: List, label: Str, text: Str, color: ?Color) !void {
    try list.detail(label, text, .yellow, color);
}

fn detail(list: List, label: Str, text: Str, label_color: Color, color: ?Color) !void {
    const w = list.term.writer;
    const aligned = list.table_column != null and !list.stackTitle(list.table_column.?);
    const margin = if (aligned) list.key_width + 2 else 2;
    try w.splatByteAll(' ', margin);
    try terminal.write(list.term, if (aligned and label_color == .bold) .dim else label_color, label);
    try w.writeByte(':');
    if (list.columns != 0 and list.columns < 32) {
        try w.writeAll("\n  ");
        return list.value(2, text, color);
    }
    const used = margin + label.len + 1;
    const column = if (aligned) list.table_column.? else if (list.columns != 0 and list.columns < 48) 0 else label_width + 4;
    const indent = @max(used + 1, column);
    try w.splatByteAll(' ', indent - used);
    try list.value(indent, text, color);
}

pub fn passage(list: List, heading: Str, text: Str) !void {
    const label = mem.trimEnd(u8, heading, ":");
    if (label.len != 0 and label.len < label_width and mem.max(u8, label) < 128) {
        return list.field(label, text);
    }
    if (heading.len != 0) try list.field("Section", heading);
    try list.field("Passage", text);
}

fn value(list: List, indent: usize, text: Str, color: ?Color) !void {
    try terminal.wrapped(list.term, list.columns, indent, text, color);
}

test "a terminal list aligns slugs and wrapped titles across mixed labels and ID lengths" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var list: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 40, .key_width = 0 };
    const records = [_]Record.Summary{
        mem.zeroInit(Record.Summary, .{ .id = "zs7s", .type = .fact, .title = "Investigate slow builds", .slug = "slow-builds" }),
        mem.zeroInit(Record.Summary, .{ .id = "d56r7", .type = .rule, .title = "Use a cache", .slug = "lru" }),
    };
    for (records) |entry| list.measure(entry.id);
    for (records) |entry| try list.typedRow(entry.id, entry.type, entry.title, entry.slug);
    try std.testing.expectEqualStrings(
        \\zs7s   [fact]  Investigate slow builds
        \\               · slow-builds
        \\d56r7  [rule]  Use a cache · lru
        \\
    , w.buffered());
}

test "group counts share the heading line and wrap below the first count" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var list: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 80 };
    const kinds: []const Record.Kind = &.{ .note, .fact, .rule };
    try list.typeCounts("Records", .initDefault(0, .{ .note = 3, .fact = 1 }), kinds);
    list.columns = 26;
    try list.typeCounts("Records", .initDefault(0, .{ .note = 3, .fact = 1 }), kinds);
    try std.testing.expectEqualStrings(
        \\Records  3 notes · 1 fact · 0 rules
        \\Records  3 notes · 1 fact
        \\         0 rules
        \\
    , w.buffered());
}

test "type counts include zeros and wrap between types in a narrow terminal" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var list: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 100 };
    const counts = Record.Counts.initDefault(0, .{ .task = 2, .rule = 1, .note = 3, .fact = 1 });
    try list.typeCounts(null, counts, std.enums.values(Record.Kind));
    try list.typeCounts(null, .initFill(0), std.enums.values(Record.Kind));
    try list.typeCounts(null, .initDefault(0, .{ .fact = 1, .rule = 2 }), std.enums.values(Record.Kind));
    list.columns = 17;
    try list.typeCounts(null, counts, std.enums.values(Record.Kind));
    try std.testing.expectEqualStrings(
        \\2 tasks · 3 notes · 1 fact · 1 rule
        \\0 tasks · 0 notes · 0 facts · 0 rules
        \\0 tasks · 0 notes · 1 fact · 2 rules
        \\2 tasks · 3 notes
        \\1 fact · 1 rule
        \\
    , w.buffered());
}

test "record details align file names and multiline text" {
    var buf: [1024]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var list: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 80 };
    try list.record(.{
        .id = "5q9xdm994nrp",
        .type = .task,
        .status = "OPEN",
        .title = "0.10 - Record the revision and conditions of a verification",
        .slug = "evidence-capture",
        .path = "",
        .created = "",
        .updated = "",
        .revision = "",
    });
    try list.field("Files", "src/Record.zig, src/verification.zig, src/index.zig, tests/cli.sh, build.zig");
    try list.field("Objective", "Let a maintainer record exactly what they tested. Keep a plain date.\r\n\r\n  Indented text.");
    try list.warningField("Unresolved", "gtkhc87kpdgg", terminal.id_color);
    try std.testing.expectEqualStrings(
        \\5q9xdm994nrp  [open task]
        \\  Title:            0.10 - Record the revision and conditions of a verification
        \\  Slug:             evidence-capture
        \\  Files:            src/Record.zig, src/verification.zig, src/index.zig,
        \\                    tests/cli.sh, build.zig
        \\  Objective:        Let a maintainer record exactly what they tested. Keep a
        \\                    plain date.
        \\
        \\                      Indented text.
        \\  Unresolved:       gtkhc87kpdgg
        \\
    , w.buffered());
}

test "show puts values below the labels when the terminal is very narrow" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var list: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 24 };
    try list.recordTitle("gtkhc87kpdgg", .task, "OPEN", "Check the file locations", null);
    try list.field("Next step", "Try again.");
    try std.testing.expectEqualStrings(
        \\gtkhc87kpdgg
        \\  [open task]
        \\  Title:
        \\  Check the file
        \\  locations
        \\  Next step:
        \\  Try again.
        \\
    , w.buffered());
}

test "narrow terminals stack colored titles and keep passages plain" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var list: List = .{ .term = .{ .writer = &w, .mode = .escape_codes }, .columns = 40, .layout = .compact };
    try list.recordTitle("gtkhc87kpdgg", .task, "OPEN", "Move the JUPITER environment's bytecode cache off scratch", null);
    try list.passage("Reason", "Stale");
    try std.testing.expectEqualStrings(
        "\x1b[36mgtkhc87kpdgg\x1b[0m  [\x1b[33mopen task\x1b[0m]\n" ++
            "  \x1b[1mMove the JUPITER environment's\x1b[0m\n" ++
            "  \x1b[1mbytecode cache off scratch\x1b[0m\n" ++
            "  \x1b[1mReason\x1b[0m: Stale\n",
        w.buffered(),
    );
}

test "history highlights the outcome and project ID separately from the timestamp" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var list: List = .{ .term = .{ .writer = &w, .mode = .escape_codes } };
    const entry = mem.zeroInit(Suggestion.Entry, .{
        .sequence = 1,
        .timestamp = "2026-12-01T00:00:00.000Z",
        .event = .accepted,
        .project = "p-h905zp1km64f8d3w",
    });
    try list.history(&.{entry});
    try std.testing.expectEqualStrings(
        "\x1b[2m2026-12-01T00:00:00.000Z\x1b[0m  [\x1b[32maccepted\x1b[0m]        \x1b[36mp-h905zp1km64f8d3w\x1b[0m\n",
        w.buffered(),
    );
}

test "status fields highlight known states and leave custom values plain" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    const list: List = .{ .term = .{ .writer = &w, .mode = .escape_codes }, .columns = 40 };
    for ([_]Str{ "OPEN", "CLOSED", "In review", "Research" }) |status| try list.statusField(status);
    try std.testing.expectEqualStrings(
        "  \x1b[1mStatus\x1b[0m: \x1b[33mOPEN\x1b[0m\n" ++
            "  \x1b[1mStatus\x1b[0m: \x1b[32mCLOSED\x1b[0m\n" ++
            "  \x1b[1mStatus\x1b[0m: \x1b[33mIn review\x1b[0m\n" ++
            "  \x1b[1mStatus\x1b[0m: Research\n",
        w.buffered(),
    );
}

test "long search headings and multiline passages keep their text" {
    var buf: [512]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    const list: List = .{ .term = .{ .writer = &w, .mode = .no_color } };
    try list.passage("Findings (2026-12-14)", "First line\n  Indented line");
    try std.testing.expectEqualStrings(
        \\  Section:          Findings (2026-12-14)
        \\  Passage:          First line
        \\                      Indented line
        \\
    , w.buffered());
}

test "wraps at the margin without splitting a UTF-8 character" {
    try std.testing.expectEqual("café".len, terminal.lineEnd("café!", 0, 4));
    try std.testing.expectEqual("東京".len, terminal.lineEnd("東京駅", 0, 4));
    try std.testing.expectEqual("e\u{301}".len, terminal.lineEnd("e\u{301}x", 0, 1));
    try std.testing.expectEqual(4, terminal.lineEnd("test words", 0, 4));
    try std.testing.expectEqual(4, terminal.lineEnd("testing", 0, 4));
}

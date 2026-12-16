const List = @This();
const std = @import("std");
const Io = std.Io;
const terminal = @import("terminal.zig");
const Color = Io.Terminal.Color;
const mem = std.mem;
const Project = @import("Project.zig");
const Registry = @import("Registry.zig");
const ShortIds = @import("ShortIds.zig");
const Record = @import("Record.zig");
const Suggestion = @import("Suggestion.zig");
const Str = []const u8;

term: Io.Terminal,
columns: usize = 0,
summary_column: ?usize = null,
key_width: usize = Project.id_len,
short_ids: ?ShortIds = null,
spaced: bool = false,
started: bool = false,

const label_width = "[dismissed task]".len;
const summary_indent = "Verification:  ".len;

pub fn terminalWidth(io: Io) !usize {
    const file = Io.File.stdout();
    if (@import("builtin").os.tag == .windows) {
        var info = std.os.windows.CONSOLE.USER_IO.GET_SCREEN_BUFFER_INFO;
        if (try info.operate(io, file) != .SUCCESS) return 0;
        return @intCast(@max(0, info.Data.dwWindowSize.X));
    }
    var size: std.posix.winsize = std.mem.zeroes(std.posix.winsize);
    const result = try io.operate(.{ .device_io_control = .{
        .file = file,
        .code = std.posix.T.IOCGWINSZ,
        .arg = &size,
    } });
    return if (result.device_io_control < 0) 0 else size.col;
}

fn itemId(entry: anytype) Str {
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

fn displayKey(list: List, id: Str) Str {
    return if (list.short_ids) |ids| ids.shorten(id) else id;
}

pub fn measure(list: *List, id: Str) void {
    list.key_width = @max(list.key_width, list.displayKey(id).len);
}

pub fn recordTitle(list: *List, id: Str, kind: Record.Kind, status: ?Str, title: Str) !void {
    if (kind != .task) return list.item(id, @tagName(kind), null, title);
    const closed = mem.eql(u8, status.?, "CLOSED");
    try list.item(id, if (closed) "closed task" else "open task", statusColor(status.?), title);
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
    try list.recordTitle(s.id, s.type, s.status, s.title);
    if (s.slug) |slug| try list.idField("Slug", slug);
    if (s.conflicts_with) |id| try list.idField("Conflicts with", id);
    if (s.type != .task) {
        if (s.status) |status| try list.statusField(status);
    }
}

pub fn showRecord(list: *List, s: Record.Summary) !void {
    list.summary_column = if (s.conflicts_with != null) "Conflicts with: ".len else summary_indent;
    try list.record(s);
}

pub fn overview(list: List, counts: Record.Counts, inbox: ?usize) !void {
    var buf: [160]u8 = undefined;
    var line = Io.Writer.fixed(&buf);
    const tasks = counts.get(.task);
    try line.print("{d} open task{s}", .{ tasks, if (tasks == 1) "" else "s" });
    for ([_]Record.Kind{ .note, .decision }) |kind| {
        const n = counts.get(kind);
        try line.print(" · {d} {t}{s}", .{ n, kind, if (n == 1) "" else "s" });
    }
    if (inbox) |n| try line.print(" · {d} inbox", .{n}) else try line.writeAll(" · inbox unavailable");
    if (list.started) try list.term.writer.writeByte('\n');
    const separator = " · ";
    var rest = line.buffered();
    while (list.columns != 0) {
        const end = lineEnd(rest, 0, list.columns, .paths);
        if (end == rest.len) break;
        const margin = @min(rest.len, end + separator.len);
        const split = mem.findLast(u8, rest[0..margin], separator) orelse mem.find(u8, rest, separator) orelse break;
        try list.value(0, rest[0..split], .dim);
        rest = rest[split + separator.len ..];
    }
    try list.value(0, rest, .dim);
}

pub fn suggestion(list: *List, s: Suggestion, box: Suggestion.Box, view: enum { brief, summary, full, history }) !void {
    if (view == .summary) list.summary_column = summary_indent;
    var buf: [label_width]u8 = undefined;
    const label = std.fmt.bufPrint(&buf, "{t} {t}", .{ s.status, s.type }) catch unreachable;
    try list.item(s.id, label, switch (s.status) {
        .pending, .accepting => .yellow,
        .accepted => .green,
        .dismissed, .withdrawn => .dim,
    }, s.title);
    if (s.slug) |slug| try list.idField("Slug", slug);
    if (!s.isLocal()) {
        if (box == .inbox) try list.idField("From", s.sender) else try list.idField("To", s.recipient);
    }
    if (view != .history or s.status == .accepting) {
        if (s.reason) |reason| try list.field("Reason", reason);
        if (s.record_id) |id| try list.idField("Record", id);
    }
    if (view == .brief or view == .summary) {
        if (s.request) |text| try list.field("Request", text);
    }
    if (view != .brief) {
        if (s.source) |id| {
            if (s.isLocal()) {
                try list.idField("Source", id);
            } else {
                var origin: [Project.qualified_len]u8 = undefined;
                try list.idField("Origin", try std.fmt.bufPrint(&origin, "{s}/{s}", .{ s.sender, id }));
            }
        }
        var lines = mem.tokenizeScalar(u8, s.properties, '\n');
        while (lines.next()) |line| {
            if (mem.cutPrefix(u8, line, "- FILES: ")) |files| {
                try list.field("Files", files);
            } else if (mem.cutPrefix(u8, line, "- TAGS: ")) |tags| {
                try list.field("Tags", tags);
            } else try list.field("Property", line);
        }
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
}

pub fn history(list: *List, entries: []const Suggestion.Entry) !void {
    list.key_width = "2000-01-01T00:00:00.000Z".len;
    list.spaced = true;
    for (entries) |entry| {
        const label: Str, const color: ?Color = switch (entry.event) {
            .submitted => .{ "submitted", .yellow },
            .review => .{ "review", null },
            .changes_requested => .{ "request", .yellow },
            .follow_up => .{ "follow-up", null },
            .accepted => .{ "accepted", .green },
            .dismissed, .withdrawn => .{ @tagName(entry.event), .dim },
        };
        try list.row(.event, entry.timestamp orelse "Time unknown", label, color, entry.project);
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

fn valueColumn(list: List) usize {
    return list.summary_column orelse list.key_width + 2 + label_width + 2;
}

fn narrow(list: List) bool {
    return list.columns != 0 and list.columns < list.valueColumn() + 16;
}

pub fn item(list: *List, id: Str, label: Str, color: ?Color, title: Str) !void {
    try list.row(.item, list.displayKey(id), label, color, title);
}

fn row(list: *List, kind: enum { item, event }, key: Str, label: Str, color: ?Color, title: Str) !void {
    list.key_width = @max(list.key_width, key.len);
    const w = list.term.writer;
    const stacked = list.narrow();
    if (list.started and (list.spaced or stacked)) try w.writeByte('\n');
    list.started = true;
    try terminal.write(list.term, if (kind == .event) .dim else terminal.id_color, key);
    if (list.columns != 0 and key.len + 4 + label.len > list.columns) try w.writeByte('\n');
    try w.splatByteAll(' ', if (stacked) 2 else (list.key_width -| key.len) + 2);
    try w.writeByte('[');
    try terminal.write(list.term, color, label);
    try w.writeByte(']');
    if (list.summary_column != null) {
        try w.writeByte('\n');
        return list.titleField(title);
    }
    if (stacked) {
        try w.writeAll("\n  ");
    } else {
        try w.splatByteAll(' ', label_width - label.len);
    }
    try list.value(if (stacked) 2 else list.valueColumn(), title, if (kind == .event) terminal.id_color else terminal.title_color);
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
    const stacked = list.narrow();
    const margin: usize = if (list.summary_column != null) 0 else if (stacked) 2 else list.key_width + 2;
    try w.splatByteAll(' ', margin);
    try terminal.write(list.term, label_color, label);
    try w.writeByte(':');
    if (stacked and list.summary_column != null) {
        try w.writeAll("\n  ");
        return list.value(2, text, color);
    }
    const used = margin + label.len + 1;
    const indent = if (stacked) used + 1 else @max(used + 1, list.valueColumn());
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
    const w = list.term.writer;
    var lines = mem.splitScalar(u8, text, '\n');
    var first = true;
    while (lines.next()) |line| {
        var rest = if (list.summary_column != null) mem.trimEnd(u8, line, "\r") else line;
        while (true) {
            if (!first and rest.len != 0) try w.splatByteAll(' ', indent);
            first = false;
            const end = if (list.columns > indent) lineEnd(rest, indent, list.columns, if (list.summary_column != null) .words else .paths) else rest.len;
            try terminal.write(list.term, color, rest[0..end]);
            try w.writeByte('\n');
            if (end == rest.len) break;
            rest = mem.trimStart(u8, rest[end..], " \t");
            if (rest.len == 0) break;
        }
    }
}

fn lineEnd(text: Str, indent: usize, columns: usize, prefer: enum { words, paths }) usize {
    var col = indent;
    var pos: usize = 0;
    var boundary: usize = 0;
    var split_path = true;
    while (pos < text.len) {
        const c = text[pos];
        if (c == ' ' or c == '\t') {
            boundary = pos;
            split_path = prefer == .paths;
        }
        const n = std.unicode.utf8ByteSequenceLength(c) catch 1;
        const len: usize = if (n <= text.len - pos) n else 1;
        const cp = if (len == 1) c else std.unicode.utf8Decode(text[pos..][0..len]) catch c;
        col += switch (cp) {
            '\t' => 8 - col % 8,
            0x300...0x36f, 0x200d, 0xfe00...0xfe0f => 0,
            0x1100...0x115f, 0x2e80...0xa4cf, 0xac00...0xd7a3, 0xf900...0xfaff, 0xff01...0xff60, 0x1f300...0x1faff, 0x20000...0x3fffd => 2,
            else => 1,
        };
        if (col > columns) {
            if (boundary != 0) return boundary;
            return if (pos == 0) len else pos;
        }
        pos += len;
        if (split_path and (c == '/' or c == '\\') and pos > 1) boundary = pos;
    }
    return pos;
}

test "the overview stands alone for an empty list and follows open tasks" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var list: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 80 };
    try list.overview(.initDefault(0, .{ .note = 9 }), 1);
    try list.recordTitle("gtkhc87kpdgg", .task, "OPEN", "Check versions");
    try list.overview(.initFill(1), null);
    try std.testing.expectEqualStrings(
        \\0 open tasks · 9 notes · 0 decisions · 1 inbox
        \\gtkhc87kpdgg  [open task]       Check versions
        \\
        \\1 open task · 1 note · 1 decision · inbox unavailable
        \\
    , w.buffered());
}

test "a narrow overview keeps each count with its label" {
    var buf: [128]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    const list: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 40 };
    try list.overview(.initDefault(0, .{ .task = 1, .note = 9 }), 0);
    try std.testing.expectEqualStrings("1 open task · 9 notes · 0 decisions\n0 inbox\n", w.buffered());
}

test "titles and details wrap in the same column at 80 columns" {
    var buf: [1024]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var list: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 80 };
    try list.item("gtkhc87kpdgg", "dismissed task", .dim, "Move the JUPITER environment's bytecode cache off scratch");
    try list.idField("To", "p-h905zp1km64f8d3w");
    try list.field("Reason", "Already addressed in the environment setup.");
    try list.field("Path", ".lorebin/records/gtkhc87kpdgg/RECORD.md");
    try std.testing.expectEqualStrings(
        \\gtkhc87kpdgg  [dismissed task]  Move the JUPITER environment's bytecode cache
        \\                                off scratch
        \\              To:               p-h905zp1km64f8d3w
        \\              Reason:           Already addressed in the environment setup.
        \\              Path:             .lorebin/records/gtkhc87kpdgg/RECORD.md
        \\
    , w.buffered());
}

test "show aligns the title, file names and multiline text under the same column" {
    var buf: [1024]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var list: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 80 };
    try list.showRecord(.{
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
        \\Title:         0.10 - Record the revision and conditions of a verification
        \\Slug:          evidence-capture
        \\Files:         src/Record.zig, src/verification.zig, src/index.zig,
        \\               tests/cli.sh, build.zig
        \\Objective:     Let a maintainer record exactly what they tested. Keep a plain
        \\               date.
        \\
        \\                 Indented text.
        \\Unresolved:    gtkhc87kpdgg
        \\
    , w.buffered());
}

test "show puts values below the labels when the terminal is very narrow" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var list: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 24, .summary_column = summary_indent };
    try list.recordTitle("gtkhc87kpdgg", .task, "OPEN", "Check the file locations");
    try list.field("Next step", "Try again.");
    try std.testing.expectEqualStrings(
        \\gtkhc87kpdgg
        \\  [open task]
        \\Title:
        \\  Check the file
        \\  locations
        \\Next step:
        \\  Try again.
        \\
    , w.buffered());
}

test "narrow terminals stack colored titles and keep passages plain" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var list: List = .{ .term = .{ .writer = &w, .mode = .escape_codes }, .columns = 40 };
    try list.recordTitle("gtkhc87kpdgg", .task, "OPEN", "Move the JUPITER environment's bytecode cache off scratch");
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
        \\              Section:          Findings (2026-12-14)
        \\              Passage:          First line
        \\                                  Indented line
        \\
    , w.buffered());
}

test "wraps at the margin without splitting a UTF-8 character" {
    try std.testing.expectEqual("café".len, lineEnd("café!", 0, 4, .paths));
    try std.testing.expectEqual("東京".len, lineEnd("東京駅", 0, 4, .paths));
    try std.testing.expectEqual("e\u{301}".len, lineEnd("e\u{301}x", 0, 1, .paths));
    try std.testing.expectEqual(4, lineEnd("test words", 0, 4, .paths));
    try std.testing.expectEqual(4, lineEnd("testing", 0, 4, .paths));
}

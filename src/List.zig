const List = @This();
const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const Record = @import("Record.zig");
const Suggestion = @import("Suggestion.zig");
const Str = []const u8;

writer: *Io.Writer,
columns: usize = 0,
key_width: usize = 19,
spaced: bool = false,
started: bool = false,

const label_width = "[dismissed task]".len;

pub fn init(io: Io, file: Io.File, writer: *Io.Writer) !List {
    return .{ .writer = writer, .columns = try terminalWidth(io, file) };
}

fn terminalWidth(io: Io, file: Io.File) !usize {
    if (!try file.isTty(io)) return 0;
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

pub fn record(list: *List, s: Record.Summary) !void {
    const label: Str = switch (s.type) {
        .task => if (mem.eql(u8, s.status.?, "CLOSED")) "closed task" else "open task",
        .note => "note",
        .decision => "decision",
    };
    try list.item(s.id, label, s.title);
    if (s.slug) |slug| try list.field("Slug", slug);
    if (s.type != .task) {
        if (s.status) |status| try list.field("Status", status);
    }
}

pub fn suggestion(list: *List, s: Suggestion, box: Suggestion.Box, view: enum { brief, summary, full }) !void {
    var buf: [label_width]u8 = undefined;
    const label = std.fmt.bufPrint(&buf, "{t} {t}", .{ s.status, s.type }) catch unreachable;
    try list.item(s.id, label, s.title);
    if (!s.isLocal()) {
        if (box == .inbox) try list.field("From", s.sender) else try list.field("To", s.recipient);
    }
    if (s.reason) |reason| try list.field("Reason", reason);
    if (s.record_id) |id| try list.field("Record", id);
    if (view != .brief) {
        if (s.source) |id| {
            if (s.isLocal()) {
                try list.field("Source", id);
            } else {
                var origin: [41]u8 = undefined;
                try list.field("Origin", try std.fmt.bufPrint(&origin, "{s}/{s}", .{ s.sender, id }));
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
        if (view == .full) {
            const body = mem.trimEnd(u8, s.body orelse "", "\r\n");
            if (body.len != 0) try list.writer.print("\n{s}\n", .{body});
        }
    }
}

fn valueColumn(list: List) usize {
    return list.key_width + 2 + label_width + 2;
}

fn narrow(list: List) bool {
    return list.columns != 0 and list.columns < list.valueColumn() + 16;
}

pub fn item(list: *List, key: Str, label: Str, title: Str) !void {
    const w = list.writer;
    if (list.started and (list.spaced or list.narrow())) try w.writeByte('\n');
    list.started = true;
    try w.writeAll(key);
    if (list.narrow()) {
        if (key.len + 4 + label.len > list.columns) try w.writeByte('\n');
        try w.print("  [{s}]\n  ", .{label});
        return list.value(2, title);
    }
    try w.splatByteAll(' ', (list.key_width -| key.len) + 2);
    try w.print("[{s}]", .{label});
    try w.splatByteAll(' ', label_width - label.len);
    try list.value(list.valueColumn(), title);
}

pub fn field(list: List, label: Str, text: Str) !void {
    const w = list.writer;
    if (list.narrow()) {
        try w.print("  {s}: ", .{label});
        return list.value(label.len + 4, text);
    }
    try w.splatByteAll(' ', list.key_width + 2);
    try w.print("{s}:", .{label});
    try w.splatByteAll(' ', label_width + 1 - label.len);
    try list.value(list.valueColumn(), text);
}

pub fn passage(list: List, heading: Str, text: Str) !void {
    const label = mem.trimEnd(u8, heading, ":");
    if (label.len != 0 and label.len < label_width and mem.max(u8, label) < 128) {
        return list.field(label, text);
    }
    if (heading.len != 0) try list.field("Section", heading);
    try list.field("Passage", text);
}

fn value(list: List, indent: usize, text: Str) !void {
    const w = list.writer;
    var lines = mem.splitScalar(u8, text, '\n');
    var first = true;
    while (lines.next()) |line| {
        var rest = line;
        while (true) {
            if (!first and rest.len != 0) try w.splatByteAll(' ', indent);
            first = false;
            const end = if (list.columns > indent) lineEnd(rest, indent, list.columns) else rest.len;
            try w.writeAll(rest[0..end]);
            try w.writeByte('\n');
            if (end == rest.len) break;
            rest = mem.trimStart(u8, rest[end..], " \t");
            if (rest.len == 0) break;
        }
    }
}

fn lineEnd(text: Str, indent: usize, columns: usize) usize {
    var col = indent;
    var pos: usize = 0;
    var boundary: usize = 0;
    while (pos < text.len) {
        const c = text[pos];
        if (c == ' ' or c == '\t') boundary = pos;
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
        if ((c == '/' or c == '\\') and pos > 1) boundary = pos;
    }
    return pos;
}

test "titles and details wrap in the same column at 80 columns" {
    var buf: [1024]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var list: List = .{ .writer = &w, .columns = 80 };
    try list.item("20261214-gtkhc87kpd", "dismissed task", "Move the JUPITER environment's bytecode cache off scratch");
    try list.field("To", "p-20261214-h905zp1km6");
    try list.field("Reason", "Already addressed in the environment setup.");
    try list.field("Path", ".lorebin/records/20261214-gtkhc87kpd/RECORD.md");
    try std.testing.expectEqualStrings(
        \\20261214-gtkhc87kpd  [dismissed task]  Move the JUPITER environment's bytecode
        \\                                       cache off scratch
        \\                     To:               p-20261214-h905zp1km6
        \\                     Reason:           Already addressed in the environment
        \\                                       setup.
        \\                     Path:             .lorebin/records/20261214-gtkhc87kpd/
        \\                                       RECORD.md
        \\
    , w.buffered());
}

test "narrow terminals stack the title below the identifier" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var list: List = .{ .writer = &w, .columns = 40 };
    try list.item("20261214-gtkhc87kpd", "pending task", "Move the JUPITER environment's bytecode cache off scratch");
    try list.field("From", "p-20261214-h905zp1km6");
    try std.testing.expectEqualStrings(
        \\20261214-gtkhc87kpd  [pending task]
        \\  Move the JUPITER environment's
        \\  bytecode cache off scratch
        \\  From: p-20261214-h905zp1km6
        \\
    , w.buffered());
}

test "long search headings and multiline passages keep their text" {
    var buf: [512]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    const list: List = .{ .writer = &w };
    try list.passage("Findings (2026-12-14)", "First line\n  Indented line");
    try std.testing.expectEqualStrings(
        \\                     Section:          Findings (2026-12-14)
        \\                     Passage:          First line
        \\                                         Indented line
        \\
    , w.buffered());
}

test "wraps at the margin without splitting a UTF-8 character" {
    try std.testing.expectEqual("café".len, lineEnd("café!", 0, 4));
    try std.testing.expectEqual("東京".len, lineEnd("東京駅", 0, 4));
    try std.testing.expectEqual("e\u{301}".len, lineEnd("e\u{301}x", 0, 1));
    try std.testing.expectEqual(4, lineEnd("test words", 0, 4));
    try std.testing.expectEqual(4, lineEnd("testing", 0, 4));
}

const lorebin = @import("lorebin");
const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const Color = Io.Terminal.Color;
const Str = []const u8;

pub const id_color: Color = .cyan;
pub const title_color: ?Color = null;
pub threadlocal var capture: ?*Io.Writer = null;
pub var color_allowed = false;

fn print(t: Io.Terminal, color: ?Color, comptime fmt: Str, args: anytype) !void {
    if (t.mode == .no_color or color == null) return t.writer.print(fmt, args);
    try t.setColor(color.?);
    try t.writer.print(fmt, args);
    try t.setColor(.reset);
}

pub fn write(t: Io.Terminal, color: ?Color, text: Str) !void {
    try print(t, color, "{s}", .{text});
}

pub fn line(t: Io.Terminal, color: ?Color, comptime fmt: Str, args: anytype) !void {
    try print(t, color, fmt, args);
    try t.writer.writeByte('\n');
}

pub fn idAndTitle(t: Io.Terminal, id: Str, title: Str) !void {
    try write(t, id_color, id);
    try t.writer.writeAll("  ");
    try line(t, title_color, "{s}", .{title});
}

fn lockStderr(buffer: []u8) Io.Terminal {
    var t = std.debug.lockStderr(buffer).terminal();
    if (!color_allowed or !(Io.File.stderr().isTty(std.Options.debug_io) catch false)) t.mode = .no_color;
    return t;
}

pub fn diagnostic(color: Color, comptime fmt: Str, args: anytype) void {
    if (capture) |w| return w.print(fmt ++ "\n", args) catch {};
    var buffer: [256]u8 = undefined;
    const t = lockStderr(&buffer);
    defer std.debug.unlockStderr();
    line(t, color, fmt, args) catch {};
}

pub fn diagnosticCandidate(id: Str, title: Str) void {
    if (capture) |w| return w.print("{s}  {s}\n", .{ id, title }) catch {};
    var buffer: [256]u8 = undefined;
    const t = lockStderr(&buffer);
    defer std.debug.unlockStderr();
    idAndTitle(t, id, title) catch {};
}

pub fn wrapped(term: Io.Terminal, columns: usize, indent: usize, text: Str, color: ?Color) !void {
    const w = term.writer;
    var lines = mem.splitScalar(u8, text, '\n');
    var first = true;
    while (lines.next()) |part| {
        var rest = mem.trimEnd(u8, part, "\r");
        while (true) {
            if (!first and rest.len != 0) try w.splatByteAll(' ', indent);
            first = false;
            const end = if (columns > indent) lineEnd(rest, indent, columns) else rest.len;
            try write(term, color, rest[0..end]);
            try w.writeByte('\n');
            if (end == rest.len) break;
            rest = mem.trimStart(u8, rest[end..], " \t");
            if (rest.len == 0) break;
        }
    }
}

pub fn titleWidth(title: Str, columns: usize) usize {
    if (columns < 48) return columns;
    const end = lineEnd(title, 0, columns);
    return if (end < title.len and title.len - end < 16) columns - 16 else columns;
}

fn glyph(text: Str, pos: usize, col: usize) struct { len: usize, width: usize } {
    const c = text[pos];
    const n = std.unicode.utf8ByteSequenceLength(c) catch 1;
    const len: usize = if (n <= text.len - pos) n else 1;
    const cp = if (len == 1) c else std.unicode.utf8Decode(text[pos..][0..len]) catch c;
    return .{ .len = len, .width = switch (cp) {
        '\t' => 8 - col % 8,
        0x300...0x36f, 0x200d, 0xfe00...0xfe0f => 0,
        0x1100...0x115f, 0x2e80...0xa4cf, 0xac00...0xd7a3, 0xf900...0xfaff, 0xff01...0xff60, 0x1f300...0x1faff, 0x20000...0x3fffd => 2,
        else => 1,
    } };
}

pub fn endColumn(text: Str, start: usize) usize {
    var col = start;
    var pos: usize = 0;
    while (pos < text.len) {
        const g = glyph(text, pos, col);
        col += g.width;
        pos += g.len;
    }
    return col;
}

pub fn lineEnd(text: Str, indent: usize, columns: usize) usize {
    var col = indent;
    var pos: usize = 0;
    var boundary: usize = 0;
    var split_path = true;
    while (pos < text.len) {
        const c = text[pos];
        if (c == ' ' or c == '\t') {
            boundary = pos;
            split_path = false;
        }
        const g = glyph(text, pos, col);
        col += g.width;
        if (col > columns) {
            if (boundary != 0) return boundary;
            return if (pos == 0) g.len else pos;
        }
        pos += g.len;
        if (split_path and (c == '/' or c == '\\') and pos > 1) boundary = pos;
    }
    return pos;
}

pub fn age(arena: mem.Allocator, now: u64, timestamp: ?Str) !Str {
    const at = timestamp orelse return "";
    if (!lorebin.Record.validTimestamp(at)) return "";
    const elapsed = (now -| lorebin.Check.timestampMillis(at)) / std.time.ms_per_s;
    if (elapsed < 60) return "now";
    if (elapsed < 3600) return arena.print("{d}m ago", .{elapsed / 60});
    if (elapsed < 86400) return arena.print("{d}h ago", .{elapsed / 3600});
    return arena.print("{d}d ago", .{elapsed / 86400});
}

pub fn metadata(t: Io.Terminal, columns: usize, after_id: enum { spaced, dotted }, fields: []const ?Str) !void {
    var used: usize = 0;
    for (fields, 0..) |part, i| {
        const text = part orelse continue;
        if (text.len == 0) continue;
        const color: Color = if (i == 0) id_color else .dim;
        const space = i == 1 and after_id == .spaced;
        const gap: usize = if (space) 2 else 3;
        if (used > 0 and columns != 0 and used + gap + text.len > columns) {
            try t.writer.writeByte('\n');
            used = 0;
        } else if (used > 0) {
            try write(t, .dim, if (space) "  " else " · ");
            used += gap;
        }
        if (columns != 0 and text.len > columns) {
            try wrapped(t, columns, 0, text, color);
            used = 0;
        } else {
            try write(t, color, text);
            used += text.len;
        }
    }
    if (used != 0) try t.writer.writeByte('\n');
}

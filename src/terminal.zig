const std = @import("std");
const Io = std.Io;
const Color = Io.Terminal.Color;
const Str = []const u8;

pub const id_color: Color = .cyan;
pub const title_color: Color = .bold;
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

pub fn line(t: Io.Terminal, color: Color, comptime fmt: Str, args: anytype) !void {
    try print(t, color, fmt, args);
    try t.writer.writeByte('\n');
}

pub fn idAndTitle(t: Io.Terminal, id: Str, title: Str) !void {
    try write(t, id_color, id);
    try t.writer.writeAll("  ");
    try line(t, title_color, "{s}", .{title});
}

pub fn idField(t: Io.Terminal, label: Str, id: Str) !void {
    try write(t, .bold, label);
    try t.writer.writeByte(' ');
    try line(t, id_color, "{s}", .{id});
}

fn lockStderr(buffer: []u8) Io.Terminal {
    var t = std.debug.lockStderr(buffer).terminal();
    if (!color_allowed or !(Io.File.stderr().isTty(std.Options.debug_io) catch false)) t.mode = .no_color;
    return t;
}

pub fn diagnostic(color: Color, comptime fmt: Str, args: anytype) void {
    var buffer: [256]u8 = undefined;
    const t = lockStderr(&buffer);
    defer std.debug.unlockStderr();
    t.setColor(color) catch {};
    t.writer.print(fmt, args) catch {};
    t.setColor(.reset) catch {};
    t.writer.writeByte('\n') catch {};
}

pub fn diagnosticCandidate(id: Str, title: Str) void {
    var buffer: [256]u8 = undefined;
    const t = lockStderr(&buffer);
    defer std.debug.unlockStderr();
    idAndTitle(t, id, title) catch {};
}

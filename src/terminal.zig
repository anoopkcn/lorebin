const std = @import("std");
const Io = std.Io;
const Color = Io.Terminal.Color;

pub var color_allowed = false;

pub fn write(t: Io.Terminal, color: ?Color, text: []const u8) !void {
    if (t.mode == .no_color or color == null) return t.writer.writeAll(text);
    try t.setColor(color.?);
    try t.writer.writeAll(text);
    try t.setColor(.reset);
}

pub fn diagnostic(color: Color, comptime fmt: []const u8, args: anytype) void {
    var buffer: [256]u8 = undefined;
    const t = std.debug.lockStderr(&buffer).terminal();
    defer std.debug.unlockStderr();
    const use_color = color_allowed and t.mode != .no_color and (Io.File.stderr().isTty(std.Options.debug_io) catch false);
    if (use_color) t.setColor(color) catch {};
    t.writer.print(fmt, args) catch {};
    if (use_color) t.setColor(.reset) catch {};
    t.writer.writeByte('\n') catch {};
}

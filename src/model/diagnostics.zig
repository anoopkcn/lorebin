const root = @import("root");
const std = @import("std");

pub const id_color: std.Io.Terminal.Color = .cyan;

pub fn diagnostic(color: std.Io.Terminal.Color, comptime format: []const u8, args: anytype) void {
    if (@hasDecl(root, "lorebin_diagnostics")) root.lorebin_diagnostics.diagnostic(color, format, args);
}

pub fn diagnosticCandidate(id: []const u8, title: []const u8) void {
    if (@hasDecl(root, "lorebin_diagnostics")) root.lorebin_diagnostics.diagnosticCandidate(id, title);
}

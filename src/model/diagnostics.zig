const root = @import("root");

pub const Tone = enum { plain, dim, red };

pub fn diagnostic(tone: Tone, comptime format: []const u8, args: anytype) void {
    if (!@hasDecl(root, "lorebin_diagnostics")) return;
    root.lorebin_diagnostics.diagnostic(switch (tone) {
        .plain => null,
        .dim => .dim,
        .red => .red,
    }, format, args);
}

pub fn diagnosticRow(id: []const u8, label: []const u8, title: []const u8) void {
    if (@hasDecl(root, "lorebin_diagnostics")) root.lorebin_diagnostics.diagnosticRow(id, label, title);
}

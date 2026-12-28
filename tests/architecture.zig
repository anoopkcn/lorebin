const std = @import("std");
const Dir = std.Io.Dir;
const mem = std.mem;
const Str = []const u8;

fn isSnapshot(source: Str) bool {
    return mem.eql(u8, Dir.path.basename(source), "snapshot.zig");
}

fn permitted(arena: mem.Allocator, source: Str, name: Str) !bool {
    if (mem.eql(u8, name, "std")) return true;
    if (mem.eql(u8, Dir.path.basename(source), "Checkout.zig")) return mem.eql(u8, name, "builtin");
    if (isSnapshot(source)) return mem.eql(u8, name, "sqlite") or mem.eql(u8, name, "../storage/sqlite.zig") or mem.eql(u8, name, "../storage/Checkout.zig");
    if (mem.eql(u8, name, "root")) return mem.eql(u8, Dir.path.basename(source), "diagnostics.zig");
    if (!mem.endsWith(u8, name, ".zig")) return false;
    const dest = try Dir.path.resolveAlloc(arena, &.{ Dir.path.dirname(source) orelse ".", name });
    const module = mem.sliceTo(dest, Dir.path.sep);
    if (mem.eql(u8, source, "protocol.zig") and mem.eql(u8, dest, "results.zig")) return true;
    const values = mem.eql(u8, source, "protocol.zig") or mem.eql(u8, source, "results.zig");
    return mem.eql(u8, module, "model") or
        (mem.eql(u8, module, "engine") and (values or mem.eql(u8, mem.sliceTo(source, Dir.path.sep), "engine")));
}

fn check(arena: mem.Allocator, source: Str, bytes: [:0]const u8) !void {
    var tokens = std.zig.Tokenizer.init(bytes);
    while (true) {
        const token = tokens.next();
        if (token.tag == .eof) return;
        if (token.tag != .builtin or !mem.eql(u8, bytes[token.loc.start..token.loc.end], "@import")) continue;
        if (tokens.next().tag != .l_paren) return error.InvalidImport;
        const arg = tokens.next();
        if (arg.tag != .string_literal or tokens.next().tag != .r_paren) return error.InvalidImport;
        const name = try std.zig.string_literal.parseAlloc(arena, bytes[arg.loc.start..arg.loc.end]);
        if (!try permitted(arena, source, name)) {
            std.debug.print("{s}:{d} cannot import {s}\n", .{ source, 1 + mem.countScalar(u8, bytes[0..token.loc.start], '\n'), name });
            return error.InvalidDependency;
        }
    }
}

test "model, decisions, protocol and snapshot dependencies stay within their boundaries" {
    const io = std.testing.io;
    var dir = try Dir.cwd().openDir(io, "src", .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(std.testing.allocator);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file or !mem.endsWith(u8, entry.path, ".zig")) continue;
        const module = mem.sliceTo(entry.path, Dir.path.sep);
        const values = mem.eql(u8, module, "protocol.zig") or mem.eql(u8, module, "results.zig");
        const files = isSnapshot(entry.path) or mem.eql(u8, entry.basename, "Checkout.zig");
        if (!values and !files and !mem.eql(u8, module, "model") and !mem.eql(u8, module, "engine")) continue;
        var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
        defer scratch.deinit();
        const bytes = try entry.dir.readFileAllocOptions(io, entry.basename, scratch.allocator(), .unlimited, .@"1", 0);
        try check(scratch.allocator(), entry.path, bytes);
    }
}

test "a nested path cannot bypass the boundary" {
    var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    try std.testing.expect(try permitted(arena, "engine/Eligibility.zig", "../model/Workflow.zig"));
    try std.testing.expect(!try permitted(arena, "model/Record.zig", "../engine/Eligibility.zig"));
    try std.testing.expect(!try permitted(arena, "engine/Resolution.zig", "../model/../search/ranking.zig"));
    try std.testing.expect(!try permitted(arena, "engine/Resolution.zig", "sqlite"));
    try std.testing.expect(!try permitted(arena, "protocol.zig", "storage/State.zig"));
    try std.testing.expect(!try permitted(arena, "search/snapshot.zig", "../storage/Project.zig"));
}

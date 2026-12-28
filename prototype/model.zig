const std = @import("std");
const mem = std.mem;
pub const Str = []const u8;

pub const Kind = enum { task, observation, claim, decision };
pub const Outcome = enum { open, completed, cancelled };
pub const Link = struct {
    kind: enum { requires, depends_on, evidence, supersedes, conflicts_with },
    target: Str,
    judgment: ?enum { consistent, contrary, inconclusive } = null,
};

pub const Checkpoint = struct {
    progress: Str = "",
    attempts: Str = "",
    next: Str,
    checks: []const Str = &.{},
};

pub const Item = struct {
    id: Str,
    kind: Kind,
    title: Str,
    text: Str = "",
    subject: ?Str = null,
    files: []const Str = &.{},
    conditions: []const Str = &.{},
    links: []const Link = &.{},
    checkpoint: ?Checkpoint = null,
    outcome: Outcome = .open,
    approved: bool = false,

    pub fn validate(item: Item) !void {
        if (!validKey(item.id) or mem.trim(u8, item.title, " \r\n\t").len == 0) return error.InvalidItem;
        if (item.subject) |s| if (!validKey(s)) return error.InvalidSubject;
        if (item.approved and item.kind != .decision) return error.NotDecision;
        if (item.kind != .task and (item.checkpoint != null or item.outcome != .open)) return error.NotTask;
        if (item.checkpoint) |cp| {
            if (item.outcome == .open and mem.trim(u8, cp.next, " \t\r\n").len == 0) return error.MissingNext;
        }
        try validateScope(item.files, item.conditions);
        for (item.links) |link| {
            if (!validKey(link.target) or mem.eql(u8, link.target, item.id)) return error.InvalidLink;
            if (link.kind != .evidence and link.judgment != null) return error.InvalidJudgment;
        }
    }
};

pub const Batch = struct {
    base: i64,
    request: ?Str = null,
    question: Str = "",
    items: []const Item,
};

pub const Query = struct {
    task: ?Str = null,
    question: Str = "",
    files: []const Str = &.{},
    conditions: []const Str = &.{},
};

pub fn validKey(s: Str) bool {
    if (s.len == 0 or s.len > 128) return false;
    for (s) |c| if (!std.ascii.isAlphanumeric(c) and c != '.' and c != '-' and c != '_') return false;
    return true;
}

pub fn validateScope(files: []const Str, conditions: []const Str) !void {
    for (files, 0..) |path, i| {
        if (mem.findAny(u8, path, "\\:\x00") != null) return error.InvalidPath;
        var parts = mem.splitScalar(u8, path, '/');
        while (parts.next()) |part| {
            if (part.len == 0 or mem.eql(u8, part, "..") or mem.eql(u8, part, ".") or
                mem.eql(u8, part, ".git") or mem.eql(u8, part, ".lorebin-prototype")) return error.InvalidPath;
        }
        for (files[0..i]) |earlier| if (mem.eql(u8, path, earlier)) return error.DuplicatePath;
    }
    for (conditions, 0..) |pair, i| {
        const name, const value = mem.cutScalar(u8, pair, '=') orelse return error.InvalidCondition;
        if (!validKey(name) or value.len == 0) return error.InvalidCondition;
        for (conditions[0..i]) |earlier| {
            if (mem.eql(u8, name, mem.sliceTo(earlier, '='))) return error.DuplicateCondition;
        }
    }
}

pub fn digest(arena: mem.Allocator, bytes: Str) !Str {
    var hash: [32]u8 = undefined;
    std.crypto.hash.Blake3.hash(bytes, &hash, .{});
    return arena.dupe(u8, &std.fmt.bytesToHex(hash, .lower));
}

pub fn fingerprint(arena: mem.Allocator, io: std.Io, path: Str) !?Str {
    var dir = std.Io.Dir.cwd();
    defer if (dir.handle != std.Io.Dir.cwd().handle) dir.close(io);
    var parts = mem.splitScalar(u8, path, '/');
    while (parts.next()) |part| {
        if (parts.index == null) {
            const info = dir.statFile(io, part, .{ .follow_symlinks = false }) catch return null;
            const limit = 8 * 1024 * 1024;
            if (info.kind != .file or info.size > limit) return null;
            const file = dir.openFile(io, part, .{ .follow_symlinks = false }) catch return null;
            defer file.close(io);
            var reader = file.readerStreaming(io, &.{});
            const data = reader.interface.allocRemaining(std.heap.page_allocator, .limited(limit)) catch return null;
            defer std.heap.page_allocator.free(data);
            return try digest(arena, data);
        }
        const child = dir.openDir(io, part, .{ .follow_symlinks = false }) catch return null;
        if (dir.handle != std.Io.Dir.cwd().handle) dir.close(io);
        dir = child;
    }
    return null;
}

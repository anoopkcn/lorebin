//! Source references and TODOs share one project-bounded walk.
const std = @import("std");
const mem = std.mem;
const Project = @import("Project.zig");
const Catalog = @import("Catalog.zig");
const Record = @import("Record.zig");
const index = @import("index.zig");
const Str = []const u8;

/// Select either incoming references or TODO comments to preview or convert.
pub const Scan = union(enum) {
    ref: Str,
    todo: struct { file: ?Str, line: ?usize, revision: ?Str, apply: bool },
};

const Hit = struct {
    path: Str,
    line: usize,
    text: Str,
    revision: Str,
    id: ?Str = null,

    fn before(_: void, a: Hit, b: Hit) bool {
        return switch (mem.order(u8, a.path, b.path)) {
            .eq => a.line < b.line,
            .lt => true,
            .gt => false,
        };
    }
};

/// Finds incoming links or TODOs. Each applied task exists before its marker is published.
pub fn scan(project: Project, request: Scan) ![]const Hit {
    const arena = project.arena;
    const io = project.io;
    var hits: std.ArrayList(Hit) = .empty;
    if (request == .ref) {
        const catalog = try Catalog.load(project);
        if (!catalog.records.contains(request.ref)) return error.MissingRecord;
        for (try index.search(project, catalog, request.ref)) |match| {
            for (match.lines) |line| {
                if (mem.find(u8, line.text, request.ref) == null) continue;
                try hits.append(arena, .{
                    .id = match.record.id,
                    .path = match.record.path,
                    .line = line.number,
                    .text = line.text,
                    .revision = match.record.revision,
                });
            }
        }
    }

    var walker = try project.root.walkSelectively(arena);
    defer walker.deinit();
    const apply = request == .todo and request.todo.apply;
    const selected = if (request == .todo) request.todo.file else null;
    // Two conversions must never create separate tasks for the same marker.
    const lock = if (apply) try project.meta.openFile(io, ".", .{ .lock = .exclusive }) else null;
    defer if (lock) |dir| dir.close(io);
    while (try walker.next(io)) |entry| {
        if (entry.kind == .directory) {
            if (selected) |path| {
                if (!mem.startsWith(u8, path, entry.path)) continue;
            }
            for ([_]Str{ ".git", ".lorebin", "tasks", ".zig-cache", "zig-out", "node_modules" }) |skip| {
                if (mem.eql(u8, entry.basename, skip)) break;
            } else try walker.enter(io, entry);
            continue;
        }
        if (entry.kind != .file) continue;
        if (selected) |path| {
            if (!mem.eql(u8, path, entry.path)) continue;
        }
        const file = try entry.dir.openFile(io, entry.basename, .{ .follow_symlinks = false });
        defer file.close(io);
        var reader = file.reader(io, &.{});
        const text = try reader.interface.allocRemaining(std.heap.page_allocator, .unlimited);
        defer std.heap.page_allocator.free(text);
        if (mem.findScalar(u8, text, 0) != null or !std.unicode.utf8ValidateSlice(text)) continue;
        if (selected == null and mem.find(u8, text, if (request == .ref) request.ref else "TODO") == null) continue;
        const path = try arena.dupe(u8, entry.path);
        const revision = try Record.revision(arena, text);
        if (apply) {
            if (request.todo.revision) |expected| {
                if (!mem.eql(u8, expected, revision)) return error.StaleRevision;
            }
        }

        var lines = mem.splitScalar(u8, text, '\n');
        var number: usize = 0;
        var start: usize = 0;
        var updated = std.Io.Writer.Allocating.init(arena);
        while (lines.next()) |line| {
            number += 1;
            var hit: Hit = .{ .path = path, .line = number, .revision = revision, .text = line };
            switch (request) {
                .ref => |id| if (mem.find(u8, line, id) == null) continue,
                .todo => |todo| {
                    if (todo.line != null and todo.line != number) continue;
                    const marker = todoMarker(line) orelse continue;
                    hit.text = marker.title;
                    if (apply) {
                        const markdown = try arena.print("# {s}\n\n- TYPE: task\n- STATUS: OPEN\n- FILES: {s}\n", .{ hit.text, path });
                        const record = try project.createRecord(markdown);
                        hit.id = record.summary.id;
                        const offset = @intFromPtr(line.ptr) - @intFromPtr(text.ptr) + marker.at;
                        try updated.writer.print("{s}TASK({s})", .{ text[start..offset], record.summary.id });
                        start = offset + 4;
                    }
                },
            }
            hit.text = try arena.dupe(u8, hit.text);
            try hits.append(arena, hit);
        }
        if (start != 0) {
            const stat = try file.stat(io);
            var atomic = try entry.dir.createFileAtomic(io, entry.basename, .{ .replace = true, .permissions = stat.permissions });
            defer atomic.deinit(io);
            try atomic.file.writeStreamingAll(io, updated.written());
            try atomic.file.writeStreamingAll(io, text[start..]);
            try atomic.replace(io);
        }
    }
    mem.sort(Hit, hits.items, {}, Hit.before);
    return hits.items;
}

fn todoMarker(line: Str) ?struct { at: usize, title: Str } {
    const at = mem.find(u8, line, "TODO") orelse return null;
    const prefix = mem.trimEnd(u8, line[0..at], " \t");
    for ([_]Str{ "//", "#", "/*", "--", ";" }) |comment| {
        if (mem.endsWith(u8, prefix, comment)) break;
    } else return null;
    // Exclude comment examples inside single-line string literals.
    var quote: ?u8 = null;
    var escaped = false;
    for (prefix) |c| {
        if (escaped) {
            escaped = false;
        } else if (quote) |q| {
            if (c == q) quote = null;
            escaped = c == '\\';
        } else if (c == '"' or c == '\'' or c == '`') quote = c;
    }
    if (quote != null or mem.find(u8, line, "TASK(") != null) return null;
    const after = line[at + 4 ..];
    if (after.len == 0 or mem.findScalar(u8, ": \t", after[0]) == null) return null;
    var title = mem.trim(u8, after, " \t:\r");
    if (mem.endsWith(u8, title, "*/")) title = mem.trimEnd(u8, title[0 .. title.len - 2], " \t");
    if (title.len == 0) return null;
    return .{ .at = at, .title = title };
}

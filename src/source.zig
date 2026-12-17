const std = @import("std");
const mem = std.mem;
const Project = @import("Project.zig");
const TestProject = @import("TestProject.zig");
const Catalog = @import("Catalog.zig");
const Record = @import("Record.zig");
const Str = []const u8;

pub const scan_limit = 8 * 1024 * 1024;
pub const Line = struct { path: Str, number: usize, text: Str, file_size: u64 };

fn openSource(project: Project, path: Str) !struct { file: std.Io.File, size: u64 } {
    if (mem.findScalar(u8, path, 0) != null or std.Io.Dir.path.isAbsoluteWindows(path)) return error.InvalidInput;
    const io = project.io;
    var dir = project.root;
    var owned = false;
    defer if (owned) dir.close(io);
    var parts = mem.splitScalar(u8, path, '/');
    while (parts.next()) |part| {
        if (part.len == 0 or mem.eql(u8, part, "..") or mem.eql(u8, part, ".") or
            (std.Io.Dir.path.sep == '\\' and mem.findScalar(u8, part, ':') != null)) return error.InvalidInput;
        if (parts.index == null) {
            const stat = try dir.statFile(io, part, .{ .follow_symlinks = false });
            if (stat.kind != .file) return error.InvalidInput;
            return .{ .file = try dir.openFile(io, part, .{ .follow_symlinks = false }), .size = stat.size };
        }
        const next = try dir.openDir(io, part, .{ .follow_symlinks = false });
        if (owned) dir.close(io);
        owned = true;
        dir = next;
    }
    return error.InvalidInput;
}

pub fn readLine(project: Project, name: Str, number: usize) !Line {
    if (number == 0) return error.InvalidInput;
    var path = if (mem.findScalar(u8, name, '\\') != null) try mem.replaceOwned(u8, project.arena, name, "\\", "/") else name;
    while (mem.startsWith(u8, path, "./")) path = path[2..];
    const opened = try openSource(project, path);
    defer opened.file.close(project.io);
    var buf: [16 * 1024]u8 = undefined;
    var reader = opened.file.readerStreaming(project.io, &buf);
    var remaining: usize = scan_limit;
    for (0..number) |i| {
        const line = try reader.interface.takeDelimiter('\n') orelse return error.InvalidInput;
        if (line.len >= remaining) return error.StreamTooLong;
        remaining -= line.len + 1;
        if (mem.findScalar(u8, line, 0) != null) return error.InvalidInput;
        if (i + 1 == number) {
            if (!std.unicode.utf8ValidateSlice(line)) return error.InvalidInput;
            return .{
                .path = path,
                .number = number,
                .text = try project.arena.dupe(u8, mem.trimEnd(u8, line, "\r")),
                .file_size = opened.size,
            };
        }
    }
    unreachable;
}

const Reference = struct {
    id: Str,
    qualified: ?Str = null,
    catalog: ?Catalog = null,

    fn matches(ref: Reference, line: Str) bool {
        return mentions(line, ref.id) or (ref.qualified != null and mentions(line, ref.qualified.?));
    }
};

const Hit = struct {
    path: Str,
    line: usize,
    text: Str,
    revision: Str,
    id: ?Str = null,

    fn before(_: void, a: Hit, b: Hit) bool {
        const order = mem.order(u8, a.path, b.path);
        return order == .lt or (order == .eq and a.line < b.line);
    }
};

const Visible = struct {
    files: std.StringHashMapUnmanaged(void) = .empty,
    dirs: std.StringHashMapUnmanaged(void) = .empty,
};

fn visibleFiles(project: Project) !?Visible {
    const arena = project.arena;
    const io = project.io;
    const Dir = std.Io.Dir;
    var path = project.path;
    while (true) {
        if (Dir.accessAbsolute(io, try Dir.path.join(arena, &.{ path, ".git" }), .{})) |_| break else |_| {}
        path = Dir.path.dirname(path) orelse return null;
    }
    const result = std.process.run(arena, io, .{
        .argv = &.{ "git", "ls-files", "-z", "--cached", "--others", "--exclude-standard" },
        .cwd = .{ .dir = project.root },
    }) catch return error.GitFailed;
    if (!result.term.success()) {
        std.debug.print("{s}", .{result.stderr});
        return error.GitFailed;
    }
    if (Dir.path.sep != '/') mem.replaceScalar(u8, result.stdout, '/', Dir.path.sep);
    var visible: Visible = .{};
    var entries = mem.splitScalar(u8, result.stdout, 0);
    while (entries.next()) |entry| {
        if (entry.len == 0 or entry[entry.len - 1] == Dir.path.sep) continue;
        try visible.files.put(arena, entry, {});
        var dir = Dir.path.dirname(entry);
        while (dir) |d| : (dir = Dir.path.dirname(d)) {
            if ((try visible.dirs.getOrPut(arena, d)).found_existing) break;
        }
    }
    return visible;
}

fn wordByte(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_';
}

fn boundaryBefore(line: Str, at: usize) bool {
    return at == 0 or !wordByte(line[at - 1]);
}

fn mentions(line: Str, ref: Str) bool {
    const qualified = mem.startsWith(u8, ref, "p-");
    const prefix_len = Project.project_id_len + 1;
    var start: usize = 0;
    while (mem.findPos(u8, line, start, ref)) |at| {
        start = at + ref.len;
        if (!boundaryBefore(line, at) or (start < line.len and wordByte(line[start]))) continue;
        if (qualified) return true;
        if (mem.endsWith(u8, line[0..at], "s-") and boundaryBefore(line, at - 2)) continue;
        if (at >= prefix_len and line[at - 1] == '/' and boundaryBefore(line, at - prefix_len) and
            Project.isProjectId(line[at - prefix_len .. at - 1])) continue;
        return true;
    }
    return false;
}

test "record references exclude suggestions, qualified sources and longer words" {
    const id = "k7mx4p9q2v8d";
    const source = "p-7mx4p9q2v8dk3nfw/" ++ id;
    try std.testing.expect(mentions("notes-" ++ id ++ ".md", id));
    try std.testing.expect(mentions("s-" ++ id ++ " " ++ id, id));
    try std.testing.expect(!mentions("s-" ++ id, id));
    try std.testing.expect(!mentions("p-" ++ id ++ "abcd", id));
    try std.testing.expect(!mentions("abc" ++ id, id));
    try std.testing.expect(!mentions(source, id));
    try std.testing.expect(mentions(source, source));
}

fn recordHits(arena: mem.Allocator, hits: *std.ArrayList(Hit), ref: Reference, record: *const Record) !void {
    if (mem.find(u8, record.text, ref.id) == null) return;
    var lines = mem.splitScalar(u8, record.text, '\n');
    var number: usize = 0;
    while (lines.next()) |line| {
        number += 1;
        if (!ref.matches(line)) continue;
        try hits.append(arena, .{
            .id = record.summary.id,
            .path = try arena.dupe(u8, record.summary.path),
            .line = number,
            .text = try arena.dupe(u8, mem.trimEnd(u8, line, "\r")),
            .revision = try arena.dupe(u8, record.summary.revision),
        });
    }
}

pub fn scan(project: Project, ref: Reference) ![]const Hit {
    const arena = project.arena;
    var hits: std.ArrayList(Hit) = .empty;
    if (ref.catalog) |catalog| {
        for (catalog.records.values()) |record| try recordHits(arena, &hits, ref, record);
    } else {
        var batches = try Catalog.Batches.init(project);
        defer batches.deinit();
        while (try batches.next(.catalog)) |batch| {
            for (batch) |item| try recordHits(arena, &hits, ref, item.record);
        }
    }

    try scanFiles(project, ref, try visibleFiles(project), &hits);
    mem.sort(Hit, hits.items, {}, Hit.before);
    return hits.items;
}

fn scanFiles(project: Project, ref: Reference, visible: ?Visible, hits: *std.ArrayList(Hit)) !void {
    const arena = project.arena;
    const io = project.io;
    var walker = try project.root.walkSelectively(arena);
    defer walker.deinit();
    var file_buf = std.Io.Writer.Allocating.init(std.heap.page_allocator);
    defer file_buf.deinit();
    var read_buf: [8192]u8 = undefined;
    while (try walker.next(io)) |entry| {
        if (entry.kind == .directory) {
            if (visible) |v| {
                if (!v.dirs.contains(entry.path)) continue;
            }
            for ([_]Str{ ".git", ".lorebin", "tasks", ".zig-cache", "zig-out", "zig-pkg", "node_modules" }) |skip| {
                if (mem.eql(u8, entry.basename, skip)) break;
            } else try walker.enter(io, entry);
            continue;
        }
        if (entry.kind != .file) continue;
        if (visible) |v| {
            if (!v.files.contains(entry.path)) continue;
        }
        const file = try entry.dir.openFile(io, entry.basename, .{ .follow_symlinks = false });
        defer file.close(io);
        var reader = file.readerStreaming(io, &read_buf);
        const head = reader.interface.peekGreedy(1) catch |err| switch (err) {
            error.EndOfStream => "",
            else => return err,
        };
        if (mem.findScalar(u8, head, 0) != null) continue;
        file_buf.clearRetainingCapacity();
        _ = try reader.interface.streamRemaining(&file_buf.writer);
        const text = file_buf.written();
        if (mem.find(u8, text, ref.id) == null or mem.findScalar(u8, text, 0) != null or !std.unicode.utf8ValidateSlice(text)) continue;
        var revision: ?Str = null;
        var path: ?Str = null;
        var lines = mem.splitScalar(u8, text, '\n');
        var number: usize = 0;
        while (lines.next()) |line| {
            number += 1;
            if (!ref.matches(line)) continue;
            const p = path orelse blk: {
                const duped = try arena.dupe(u8, entry.path);
                if (std.Io.Dir.path.sep != '/') mem.replaceScalar(u8, duped, std.Io.Dir.path.sep, '/');
                path = duped;
                break :blk duped;
            };
            const rev = revision orelse blk: {
                const computed = try Record.revision(arena, text);
                revision = computed;
                break :blk computed;
            };
            try hits.append(arena, .{
                .path = p,
                .line = number,
                .revision = rev,
                .text = try arena.dupe(u8, mem.trimEnd(u8, line, "\r")),
            });
        }
    }
}

test "source lookup stops at the requested line and rejects invalid locations" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    const alloc = project.arena;
    try project.root.createDirPath(io, "source files");
    const path = "source files/test file";
    try project.root.writeFile(io, .{ .sub_path = path, .data = "first\r\n\nlast" });
    try testing.expectEqualStrings("first", (try readLine(project, path, 1)).text);
    try testing.expectEqualStrings("", (try readLine(project, path, 2)).text);
    try testing.expectEqualStrings("last", (try readLine(project, path, 3)).text);
    for ([_]usize{ 0, 4, std.math.maxInt(usize) }) |number| {
        try testing.expectError(error.InvalidInput, readLine(project, path, number));
    }
    for ([_]Str{ "/absolute", "source files", "../outside", "source files/../file" }) |bad| {
        try testing.expectError(error.InvalidInput, readLine(project, bad, 1));
    }
    if (@import("builtin").os.tag != .windows) {
        try project.root.symLink(io, path, "link", .{});
        try testing.expectError(error.InvalidInput, readLine(project, "link", 1));
        try project.root.symLink(io, "source files", "alias", .{});
        if (readLine(project, "alias/test file", 1)) |_| return error.TestUnexpectedResult else |err| switch (err) {
            error.SymLinkLoop, error.NotDir => {},
            else => return err,
        }
    }
    const data = try alloc.alloc(u8, 6 + 16384);
    @memcpy(data[0..6], "first\n");
    @memset(data[6..], 'x');
    try project.root.writeFile(io, .{ .sub_path = path, .data = data });
    try testing.expectEqualStrings("first", (try readLine(project, path, 1)).text);
    try testing.expectError(error.StreamTooLong, readLine(project, path, 2));
    try project.root.writeFile(io, .{ .sub_path = path, .data = "bad\x00input\n" });
    try testing.expectError(error.InvalidInput, readLine(project, path, 1));
}

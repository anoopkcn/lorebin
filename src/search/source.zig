const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const Project = @import("../storage/Project.zig");
const TestProject = @import("../TestProject.zig");
const Catalog = @import("../storage/Catalog.zig");
const Record = @import("../model/Record.zig");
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

pub const Scan = struct {
    id: Str,
    qualified: ?Str = null,
    locations_only: bool = false,
    hits: std.ArrayList(Hit) = .empty,

    fn matches(ref: Scan, line: Str) bool {
        return mentions(line, ref.id) or (ref.qualified != null and mentions(line, ref.qualified.?));
    }

    pub fn record(ref: *Scan, arena: mem.Allocator, item: *const Record) !void {
        if (mem.find(u8, item.text, ref.id) == null) return;
        try ref.lines(arena, item.text, item.summary.path, item);
    }

    fn lines(ref: *Scan, arena: mem.Allocator, text: Str, path: Str, item: ?*const Record) !void {
        var saved: ?Str = null;
        var revision: Str = "";
        var iter = mem.splitScalar(u8, text, '\n');
        var number: usize = 0;
        while (iter.next()) |line| {
            number += 1;
            if (!ref.matches(line)) continue;
            if (item) |rec| {
                if (mem.eql(u8, rec.summary.id, ref.id) and @intFromPtr(line.ptr) < @intFromPtr(rec.sections[0].text.ptr) and
                    mem.startsWith(u8, mem.trimStart(u8, line, " \t"), "- ACTION:")) continue;
            }
            if (saved == null) {
                const normalized = try arena.dupe(u8, path);
                if (Io.Dir.path.sep != '/') mem.replaceScalar(u8, normalized, Io.Dir.path.sep, '/');
                saved = normalized;
                if (!ref.locations_only) revision = if (item) |r| try arena.dupe(u8, r.summary.revision) else try Record.revision(arena, text);
            }
            try ref.hits.append(arena, .{
                .id = if (item) |r| r.summary.id else null,
                .path = saved.?,
                .line = number,
                .text = if (ref.locations_only) "" else try arena.dupe(u8, mem.trimEnd(u8, line, "\r")),
                .revision = revision,
            });
        }
    }

    pub fn finish(ref: *Scan, project: Project) ![]const Hit {
        try scanDirectory(project, ref, try visibleFiles(project), project.root, "");
        try scanAttachments(project, ref);
        mem.sort(Hit, ref.hits.items, {}, Hit.before);
        return ref.hits.items;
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

pub fn scan(project: Project, request: Scan) ![]const Hit {
    var ref = request;
    var batches = try Catalog.Batches.init(project);
    defer batches.deinit();
    batches.reference = ref.id;
    while (try batches.next(.catalog)) |batch| {
        for (batch) |item| try ref.record(project.arena, item.record);
    }
    return ref.finish(project);
}

const DirectoryBatch = struct {
    buffer: [32 * 1024]u8 align(@alignOf(usize)),
    entries: [256]Io.Dir.Entry,
    paths: [256]Str,
};

const records_prefix = ".lorebin" ++ Io.Dir.path.sep_str ++ "records" ++ Io.Dir.path.sep_str;

fn scanAttachments(project: Project, ref: *Scan) !void {
    const records = project.records orelse return;
    const batch = try std.heap.page_allocator.create(DirectoryBatch);
    defer std.heap.page_allocator.destroy(batch);
    var prefix: [records_prefix.len + Project.id_len]u8 = undefined;
    for (try project.ids()) |id| {
        if (mem.eql(u8, id, ref.id)) continue;
        const dir = records.openDir(project.io, id, .{ .iterate = true, .follow_symlinks = false }) catch |err| switch (err) {
            error.FileNotFound => continue,
            else => return err,
        };
        defer dir.close(project.io);
        try scanEntries(project, ref, null, dir, try std.fmt.bufPrint(&prefix, records_prefix ++ "{s}", .{id}), batch);
    }
}

fn scanDirectory(project: Project, ref: *Scan, visible: ?Visible, dir: Io.Dir, prefix: Str) !void {
    const batch = try std.heap.page_allocator.create(DirectoryBatch);
    defer std.heap.page_allocator.destroy(batch);
    return scanEntries(project, ref, visible, dir, prefix, batch);
}

fn scanEntries(project: Project, ref: *Scan, visible: ?Visible, dir: Io.Dir, prefix: Str, batch: *DirectoryBatch) anyerror!void {
    const io = project.io;
    var scratch: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer scratch.deinit();
    const in_record = prefix.len == records_prefix.len + Project.id_len and mem.startsWith(u8, prefix, records_prefix);
    var reader = Io.Dir.Reader.init(dir, &batch.buffer);
    while (true) {
        const n = try reader.read(io, &batch.entries);
        if (n == 0 and reader.state == .finished) break;
        _ = scratch.reset(.retain_capacity);
        var count: usize = 0;
        var dirs: usize = batch.paths.len;
        for (batch.entries[0..n]) |entry| {
            if (entry.kind != .file and entry.kind != .directory) continue;
            if (in_record and entry.kind == .file and mem.eql(u8, entry.name, "RECORD.md")) continue;
            const path = if (prefix.len == 0) entry.name else try Io.Dir.path.join(scratch.allocator(), &.{ prefix, entry.name });
            if (entry.kind == .file) {
                if (visible) |v| if (!v.files.contains(path)) continue;
                batch.paths[count] = path;
                count += 1;
            } else {
                if (visible) |v| if (!v.dirs.contains(path)) continue;
                for ([_]Str{ ".git", ".lorebin", "tasks", ".zig-cache", "zig-out", "zig-pkg", "node_modules" }) |skip| {
                    if (mem.eql(u8, entry.name, skip)) break;
                } else {
                    dirs -= 1;
                    batch.paths[dirs] = path;
                }
            }
        }
        try scanFiles(project, ref, dir, batch.paths[0..count]);
        for (batch.paths[dirs..]) |path| {
            const child = try dir.openDir(io, Io.Dir.path.basename(path), .{ .iterate = true, .follow_symlinks = false });
            defer child.close(io);
            try scanDirectory(project, ref, visible, child, path);
        }
    }
}

const ReadError = Io.File.OpenError || Io.Reader.StreamRemainingError || mem.Allocator.Error;
const LargeFile = struct {
    lock: Io.Mutex = .init,
    buffer: Io.Writer.Allocating = .init(std.heap.page_allocator),
};

fn scanFiles(project: Project, ref: *Scan, dir: Io.Dir, paths: []const Str) !void {
    if (paths.len == 0) return;
    var large: LargeFile = .{};
    defer large.buffer.deinit();
    const max_workers = 4;
    const count = @min(max_workers, @max(1, paths.len / 16));
    var workers: [max_workers - 1]Scan = undefined;
    var tasks: [max_workers - 1]Io.Future(ReadError!void) = undefined;
    var started: usize = 0;
    errdefer for (tasks[0..started]) |*task| task.cancel(project.io) catch {};
    var start: usize = 0;
    while (started + 1 < count) : (started += 1) {
        const end = paths.len * (started + 1) / count;
        workers[started] = ref.*;
        workers[started].hits = .empty;
        tasks[started] = project.io.async(readFiles, .{ project, &workers[started], dir, paths[start..end], &large });
        start = end;
    }
    try readFiles(project, ref, dir, paths[start..], &large);
    for (tasks[0..started], workers[0..started]) |*task, *worker| {
        try task.await(project.io);
        try ref.hits.appendSlice(project.arena, worker.hits.items);
    }
}

fn readFiles(project: Project, ref: *Scan, dir: Io.Dir, paths: []const Str, large: *LargeFile) ReadError!void {
    const io = project.io;
    var read_buf: [8192]u8 = undefined;
    for (paths) |path| {
        const file = try dir.openFile(io, Io.Dir.path.basename(path), .{ .follow_symlinks = false });
        defer file.close(io);
        var reader = file.readerStreaming(io, &read_buf);
        const head = reader.interface.peekGreedy(read_buf.len) catch |err| switch (err) {
            error.EndOfStream => reader.interface.buffered(),
            error.ReadFailed => return error.ReadFailed,
        };
        const full = head.len == read_buf.len;
        if (full) {
            if (mem.findScalar(u8, head, 0) != null) continue;
            try large.lock.lock(io);
        }
        defer if (full) large.lock.unlock(io);
        const text = if (full) blk: {
            large.buffer.clearRetainingCapacity();
            _ = try reader.interface.streamRemaining(&large.buffer.writer);
            break :blk large.buffer.written();
        } else head;
        if (mem.find(u8, text, ref.id) == null or mem.findScalar(u8, text, 0) != null or !std.unicode.utf8ValidateSlice(text)) continue;
        try ref.lines(project.arena, text, path, null);
    }
}

test "parallel reference scans sort matches and skip binary, invalid and excluded files" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    const arena = project.arena;
    const id = "k7mx4p9q2v8d";
    const git = try std.process.run(arena, io, .{ .argv = &.{ "git", "init", "-q" }, .cwd = .{ .dir = project.root } });
    try testing.expect(git.term.success());
    const padding: [8188]u8 = @splat(' ');
    const contents = &padding ++ "\r\n" ++ id ++ "\r\nsee " ++ id;
    try project.root.writeFile(io, .{ .sub_path = ".gitignore", .data = "ignored\n" });
    try project.root.writeFile(io, .{ .sub_path = "ignored", .data = contents });
    try project.root.createDirPath(io, "source files/tasks");
    for (0..300) |i| {
        const path = try arena.print("source files/{d:0>3}", .{i});
        try project.root.writeFile(io, .{ .sub_path = path, .data = if (i % 75 == 0) contents else "another file" });
    }
    try project.root.writeFile(io, .{ .sub_path = "source files/tasks/skip", .data = contents });
    try project.root.writeFile(io, .{ .sub_path = "source files/binary", .data = contents ++ "\x00" });
    try project.root.writeFile(io, .{ .sub_path = "source files/invalid", .data = contents ++ "\xff" });
    if (@import("builtin").os.tag != .windows) {
        try project.root.symLink(io, "source files/000", "link", .{});
        try project.root.symLink(io, "source files", "alias", .{});
    }
    const hits = try scan(project, .{ .id = id });
    try testing.expectEqual(8, hits.len);
    const revision = try Record.revision(arena, contents);
    for (hits, 0..) |hit, i| {
        try testing.expectEqualStrings(try arena.print("source files/{d:0>3}", .{i / 2 * 75}), hit.path);
        try testing.expectEqual(2 + i % 2, hit.line);
        try testing.expectEqualStrings(if (i % 2 == 0) id else "see " ++ id, hit.text);
        try testing.expectEqualStrings(revision, hit.revision);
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

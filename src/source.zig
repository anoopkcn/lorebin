const std = @import("std");
const mem = std.mem;
const Project = @import("Project.zig");
const Catalog = @import("Catalog.zig");
const Record = @import("Record.zig");
const diagnostic = @import("terminal.zig").diagnostic;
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

pub const Scan = union(enum) {
    ref: Reference,
    todo: struct { file: ?Str, line: ?usize, revision: ?Str, apply: bool },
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

    fn needsPathCheck(self: *const Visible) bool {
        var files = self.files.keyIterator();
        while (files.next()) |path| {
            if (!Record.validListItem(path.*)) return true;
        }
        return false;
    }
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

pub fn scan(project: Project, request: Scan) ![]const Hit {
    const arena = project.arena;
    const io = project.io;
    var hits: std.ArrayList(Hit) = .empty;
    if (request == .ref) {
        if (request.ref.catalog) |catalog| {
            for (catalog.records.values()) |record| try recordHits(arena, &hits, request.ref, record);
        } else {
            var batches = try Catalog.Batches.init(project);
            defer batches.deinit();
            while (try batches.next(.catalog)) |batch| {
                for (batch) |item| try recordHits(arena, &hits, request.ref, item.record);
            }
        }
    }

    const apply = request == .todo and request.todo.apply;
    const selected: ?Str = if (request == .todo and request.todo.file != null) blk: {
        var path = request.todo.file.?;
        const sep = std.Io.Dir.path.sep_str;
        if (std.Io.Dir.path.sep != '/') path = try mem.replaceOwned(u8, arena, path, "/", sep);
        while (mem.startsWith(u8, path, "." ++ sep)) path = path[2..];
        break :blk path;
    } else null;
    const visible = if (selected == null) try visibleFiles(project) else null;
    const lock = if (apply) try project.lockWrite(null) else null;
    defer if (lock) |file| file.close(io);
    if (apply and selected == null and (visible == null or visible.?.needsPathCheck())) {
        try scanFiles(project, request, null, visible, .check_paths, &hits);
    }
    try scanFiles(project, request, selected, visible, if (apply) .apply else .read, &hits);
    mem.sort(Hit, hits.items, {}, Hit.before);
    return hits.items;
}

const Pass = enum { read, check_paths, apply };

fn scanFiles(project: Project, request: Scan, selected: ?Str, visible: ?Visible, pass: Pass, hits: *std.ArrayList(Hit)) !void {
    const arena = project.arena;
    const io = project.io;
    const apply = pass == .apply;
    var walker = try project.root.walkSelectively(arena);
    defer walker.deinit();
    var matched_selected = false;
    var file_buf = std.Io.Writer.Allocating.init(std.heap.page_allocator);
    defer file_buf.deinit();
    var read_buf: [8192]u8 = undefined;
    while (try walker.next(io)) |entry| {
        if (entry.kind == .directory) {
            if (selected) |path| {
                if (path.len <= entry.path.len or !mem.startsWith(u8, path, entry.path) or path[entry.path.len] != std.Io.Dir.path.sep) continue;
            }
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
        if (pass == .check_paths and Record.validListItem(entry.path)) continue;
        if (selected) |path| {
            if (!mem.eql(u8, path, entry.path)) continue;
            matched_selected = true;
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
        if (selected == null and mem.find(u8, text, if (request == .ref) request.ref.id else "TODO") == null) continue;
        if (mem.findScalar(u8, text, 0) != null or !std.unicode.utf8ValidateSlice(text)) continue;
        if (apply) if (request.todo.revision) |expected| {
            if (!mem.eql(u8, expected, try Record.revision(arena, text))) return error.StaleRevision;
        };
        var revision: ?Str = null;
        var path: ?Str = null;
        const file_hit_start = hits.items.len;
        var lines = mem.splitScalar(u8, text, '\n');
        var number: usize = 0;
        var start: usize = 0;
        var updated = std.Io.Writer.Allocating.init(arena);
        while (lines.next()) |line| {
            number += 1;
            var hit_text = mem.trimEnd(u8, line, "\r");
            var hit_id: ?Str = null;
            const marker = switch (request) {
                .ref => |ref| blk: {
                    if (!ref.matches(line)) continue;
                    break :blk null;
                },
                .todo => |todo| blk: {
                    if (todo.line != null and todo.line != number) continue;
                    break :blk todoMarker(line, entry.path) orelse continue;
                },
            };
            const p = path orelse blk: {
                const duped = try arena.dupe(u8, entry.path);
                if (std.Io.Dir.path.sep != '/') mem.replaceScalar(u8, duped, std.Io.Dir.path.sep, '/');
                if (pass != .read and !Record.validListItem(duped)) {
                    diagnostic(.red, "Cannot store \"{f}\" as one FILES entry. Rename the path or use --file to select another file.", .{std.zig.fmtString(duped)});
                    return error.UsageError;
                }
                path = duped;
                break :blk duped;
            };
            if (marker) |m| {
                hit_text = m.title;
                if (apply) {
                    const properties = try arena.print("- FILES: {s}\n", .{p});
                    const task = try project.createRecord(null, hit_text, .task, properties);
                    hit_id = task.id;
                    const offset = @intFromPtr(line.ptr) - @intFromPtr(text.ptr) + m.at;
                    try updated.writer.print("{s}TASK({s})", .{ text[start..offset], task.id });
                    start = offset + m.len;
                }
            }
            const rev = if (apply) "" else revision orelse blk: {
                const computed = try Record.revision(arena, text);
                revision = computed;
                break :blk computed;
            };
            try hits.append(arena, .{
                .path = p,
                .line = number,
                .revision = rev,
                .text = try arena.dupe(u8, hit_text),
                .id = hit_id,
            });
        }
        if (start != 0) {
            try updated.writer.writeAll(text[start..]);
            const stat = try file.stat(io);
            var atomic = try entry.dir.createFileAtomic(io, entry.basename, .{ .replace = true, .permissions = stat.permissions });
            defer atomic.deinit(io);
            try atomic.file.writeStreamingAll(io, updated.written());
            try atomic.replace(io);
            const new_revision = try Record.revision(arena, updated.written());
            for (hits.items[file_hit_start..]) |*hit| hit.revision = new_revision;
        }
    }
    if (selected != null and !matched_selected) return error.FileNotFound;
}

fn todoMarker(line: Str, path: Str) ?struct { at: usize, len: usize, title: Str } {
    var pos: ?usize = mem.find(u8, line, "TODO") orelse return null;
    if (mem.find(u8, line, "TASK(") != null) return null;
    const ext = std.Io.Dir.path.extension(path);
    const allow_hash = !std.ascii.eqlIgnoreCase(ext, ".md") and !std.ascii.eqlIgnoreCase(ext, ".markdown");
    const allow_semi = for ([_]Str{ ".ini", ".cfg", ".conf", ".asm", ".s", ".lisp", ".el", ".scm", ".clj" }) |e| {
        if (std.ascii.eqlIgnoreCase(ext, e)) break true;
    } else false;
    const allow_dash = for ([_]Str{ ".sql", ".lua", ".hs", ".elm", ".adb", ".ads", ".vhd", ".vhdl" }) |e| {
        if (std.ascii.eqlIgnoreCase(ext, e)) break true;
    } else false;

    while (pos) |at| : (pos = mem.findPos(u8, line, at + 4, "TODO")) {
        const prefix = mem.trimEnd(u8, line[0..at], " \t");
        const comment: Str = if (mem.endsWith(u8, prefix, "//!"))
            "//!"
        else if (mem.endsWith(u8, prefix, "//"))
            "//"
        else if (mem.endsWith(u8, prefix, "/*"))
            "/*"
        else if (allow_hash and mem.endsWith(u8, prefix, "#"))
            "#"
        else if (allow_dash and mem.endsWith(u8, prefix, "--"))
            "--"
        else if (allow_semi and mem.endsWith(u8, prefix, ";"))
            ";"
        else
            continue;
        const before = prefix[0 .. prefix.len - comment.len];
        var quote: ?u8 = null;
        var escaped = false;
        var i: usize = 0;
        while (i < before.len) : (i += 1) {
            const c = before[i];
            if (escaped) {
                escaped = false;
            } else if (quote) |q| {
                if (c == q) quote = null;
                escaped = c == '\\';
            } else if (c == '/' and i + 1 < before.len and before[i + 1] == '/') {
                break;
            } else if (c == '"' or c == '\'' or c == '`') {
                quote = c;
            }
        }
        if (quote) |q| {
            if (q != '\'' or mem.findScalar(u8, line[at + 4 ..], '\'') != null) continue;
        }
        var len: usize = 4;
        var after = line[at + len ..];
        if (after.len > 2 and after[0] == '(') {
            if (mem.findScalar(u8, after, ')')) |close| {
                len += close + 1;
                after = line[at + len ..];
            }
        }
        if (after.len == 0 or mem.findScalar(u8, ": \t", after[0]) == null) continue;
        var title = mem.trimEnd(u8, mem.trimStart(u8, after, " \t:"), " \t\r");
        if (mem.eql(u8, comment, "/*")) {
            if (mem.find(u8, title, "*/")) |close| title = mem.trimEnd(u8, title[0..close], " \t");
        }
        if (title.len == 0) continue;
        return .{ .at = at, .len = len, .title = title };
    }
    return null;
}

test "todoMarker avoids code and markdown false positives and handles comments accurately" {
    const testing = std.testing;
    try testing.expect(todoMarker("case1: doWork(); TODO = 1;", "src/a.zig") == null);
    try testing.expect(todoMarker("# TODO: Roadmap", "README.md") == null);
    try testing.expect(todoMarker("Some prose; TODO items.", "README.md") == null);
    try testing.expect(todoMarker("const s = \"// TODO: string\";", "src/a.zig") == null);

    const second = todoMarker("const TODO_LIMIT = 10; // TODO: make configurable", "src/a.zig").?;
    try testing.expectEqualStrings("make configurable", second.title);

    const mod_doc = todoMarker("//! TODO(alice): document module", "src/a.zig").?;
    try testing.expectEqualStrings("document module", mod_doc.title);
    try testing.expectEqual(@as(usize, 11), mod_doc.len);

    const block = todoMarker("/* TODO: trim block */ const x = 1;", "src/a.c").?;
    try testing.expectEqualStrings("trim block", block.title);

    const apostrophe = todoMarker("// Don't forget // TODO: keep this", "src/a.zig").?;
    try testing.expectEqualStrings("keep this", apostrophe.title);

    const lifetime = todoMarker("fn f<'a>(x: &'a str) { // TODO: rust lifetime", "src/a.rs").?;
    try testing.expectEqualStrings("rust lifetime", lifetime.title);

    const sql_todo = todoMarker("SELECT 1 -- TODO: add index", "db.sql").?;
    try testing.expectEqualStrings("add index", sql_todo.title);

    const trailing_colon = todoMarker("// TODO: support IPv6 ::", "src/a.zig").?;
    try testing.expectEqualStrings("support IPv6 ::", trailing_colon.title);
}

test "source lookup stops at the requested line and rejects invalid locations" {
    const testing = std.testing;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    const project = try Project.open(alloc, io, try tmp.dir.realPathFileAlloc(io, ".", alloc), true);
    defer project.close();
    try tmp.dir.createDirPath(io, "source files");
    const path = "source files/test file";
    try tmp.dir.writeFile(io, .{ .sub_path = path, .data = "first\r\n\nlast" });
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
        try tmp.dir.symLink(io, path, "link", .{});
        try testing.expectError(error.InvalidInput, readLine(project, "link", 1));
        try tmp.dir.symLink(io, "source files", "alias", .{});
        if (readLine(project, "alias/test file", 1)) |_| return error.TestUnexpectedResult else |err| switch (err) {
            error.SymLinkLoop, error.NotDir => {},
            else => return err,
        }
    }
    const data = try alloc.alloc(u8, 6 + 16384);
    @memcpy(data[0..6], "first\n");
    @memset(data[6..], 'x');
    try tmp.dir.writeFile(io, .{ .sub_path = path, .data = data });
    try testing.expectEqualStrings("first", (try readLine(project, path, 1)).text);
    try testing.expectError(error.StreamTooLong, readLine(project, path, 2));
    try tmp.dir.writeFile(io, .{ .sub_path = path, .data = "bad\x00input\n" });
    try testing.expectError(error.InvalidInput, readLine(project, path, 1));
}

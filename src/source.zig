//! Source references and TODOs share one project-bounded walk.
const std = @import("std");
const mem = std.mem;
const Project = @import("Project.zig");
const Catalog = @import("Catalog.zig");
const Record = @import("Record.zig");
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

/// Files and their parent directories that Git lists for the project root.
const Visible = struct {
    files: std.StringHashMapUnmanaged(void) = .empty,
    dirs: std.StringHashMapUnmanaged(void) = .empty,
};

/// Lists the tracked and untracked files Git does not ignore, or returns null outside a Git work tree.
/// Fails with error.GitFailed when the project is in a work tree but Git cannot list it.
fn visibleFiles(project: Project) !?Visible {
    const arena = project.arena;
    const io = project.io;
    const Dir = std.Io.Dir;
    var path: Str = try project.root.realPathFileAlloc(io, ".", arena);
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
    var visible: Visible = .{};
    var entries = mem.splitScalar(u8, result.stdout, 0);
    while (entries.next()) |entry| {
        // Untracked nested repositories end in a slash. Like submodules, their files are not listed.
        if (entry.len == 0 or entry[entry.len - 1] == '/') continue;
        const file = try arena.dupe(u8, entry);
        if (Dir.path.sep != '/') mem.replaceScalar(u8, file, '/', Dir.path.sep);
        try visible.files.put(arena, file, {});
        var dir = Dir.path.dirname(file);
        while (dir) |d| : (dir = Dir.path.dirname(d)) {
            if ((try visible.dirs.getOrPut(arena, d)).found_existing) break;
        }
    }
    return visible;
}

/// Finds incoming links or TODOs in files Git does not ignore.
/// Each applied task exists before its marker is published.
pub fn scan(project: Project, request: Scan) ![]const Hit {
    const arena = project.arena;
    const io = project.io;
    var hits: std.ArrayList(Hit) = .empty;
    if (request == .ref) {
        const catalog = try Catalog.load(project);
        if (!catalog.records.contains(request.ref)) return error.MissingRecord;
        for (catalog.records.values()) |record| {
            if (mem.find(u8, record.text, request.ref) == null) continue;
            var lines = mem.splitScalar(u8, record.text, '\n');
            var number: usize = 0;
            while (lines.next()) |line| {
                number += 1;
                if (mem.find(u8, line, request.ref) == null) continue;
                try hits.append(arena, .{
                    .id = record.summary.id,
                    .path = record.summary.path,
                    .line = number,
                    .text = mem.trimEnd(u8, line, "\r"),
                    .revision = record.summary.revision,
                });
            }
        }
    }

    var walker = try project.root.walkSelectively(arena);
    defer walker.deinit();
    const apply = request == .todo and request.todo.apply;
    const selected: ?Str = if (request == .todo and request.todo.file != null) blk: {
        var path = request.todo.file.?;
        while (mem.startsWith(u8, path, "./")) path = path[2..];
        break :blk path;
    } else null;
    var matched_selected = false;
    // A file named with --file is scanned even when Git ignores it.
    const visible = if (selected == null) try visibleFiles(project) else null;
    var file_buf = std.Io.Writer.Allocating.init(std.heap.page_allocator);
    defer file_buf.deinit();
    var read_buf: [8192]u8 = undefined;
    // Two conversions must never create separate tasks for the same marker.
    const lock = if (apply) try project.meta.openFile(io, ".", .{ .lock = .exclusive }) else null;
    defer if (lock) |dir| dir.close(io);
    while (try walker.next(io)) |entry| {
        if (entry.kind == .directory) {
            if (selected) |path| {
                if (path.len <= entry.path.len or !mem.startsWith(u8, path, entry.path) or path[entry.path.len] != std.Io.Dir.path.sep) continue;
            }
            if (visible) |v| {
                if (!v.dirs.contains(entry.path)) continue;
            }
            for ([_]Str{ ".git", ".lorebin", "tasks", ".zig-cache", "zig-out", "node_modules" }) |skip| {
                if (mem.eql(u8, entry.basename, skip)) break;
            } else try walker.enter(io, entry);
            continue;
        }
        if (entry.kind != .file) continue;
        if (visible) |v| {
            if (!v.files.contains(entry.path)) continue;
        }
        if (selected) |path| {
            if (!mem.eql(u8, path, entry.path)) continue;
            matched_selected = true;
        }
        const file = try entry.dir.openFile(io, entry.basename, .{ .follow_symlinks = false });
        defer file.close(io);
        var reader = file.reader(io, &read_buf);
        const head = reader.interface.peekGreedy(1) catch |err| switch (err) {
            error.EndOfStream => "",
            else => return err,
        };
        if (mem.findScalar(u8, head, 0) != null) continue;
        file_buf.clearRetainingCapacity();
        _ = try reader.interface.streamRemaining(&file_buf.writer);
        const text = file_buf.written();
        if (mem.findScalar(u8, text, 0) != null or !std.unicode.utf8ValidateSlice(text)) continue;
        if (selected == null and mem.find(u8, text, if (request == .ref) request.ref else "TODO") == null) continue;
        var revision: ?Str = null;
        if (apply) {
            if (request.todo.revision) |expected| {
                revision = try Record.revision(arena, text);
                if (!mem.eql(u8, expected, revision.?)) return error.StaleRevision;
            }
        }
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
                .ref => |id| blk: {
                    if (mem.find(u8, line, id) == null) continue;
                    break :blk null;
                },
                .todo => |todo| blk: {
                    if (todo.line != null and todo.line != number) continue;
                    break :blk todoMarker(line, entry.path) orelse continue;
                },
            };
            const p = path orelse blk: {
                const duped = try arena.dupe(u8, entry.path);
                path = duped;
                break :blk duped;
            };
            if (marker) |m| {
                hit_text = m.title;
                if (apply) {
                    const properties = try arena.print("- FILES: {s}\n", .{p});
                    const task = try project.createRecord(hit_text, .task, properties);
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
    mem.sort(Hit, hits.items, {}, Hit.before);
    return hits.items;
}

fn todoMarker(line: Str, path: Str) ?struct { at: usize, len: usize, title: Str } {
    if (mem.find(u8, line, "TASK(") != null) return null;
    const ext = std.Io.Dir.path.extension(path);
    const allow_hash = !std.ascii.eqlIgnoreCase(ext, ".md") and !std.ascii.eqlIgnoreCase(ext, ".markdown");
    const allow_semi = for ([_]Str{ ".ini", ".cfg", ".conf", ".asm", ".s", ".lisp", ".el", ".scm", ".clj" }) |e| {
        if (std.ascii.eqlIgnoreCase(ext, e)) break true;
    } else false;
    const allow_dash = for ([_]Str{ ".sql", ".lua", ".hs", ".elm", ".adb", ".ads", ".vhd", ".vhdl" }) |e| {
        if (std.ascii.eqlIgnoreCase(ext, e)) break true;
    } else false;

    var pos: usize = 0;
    while (mem.findPos(u8, line, pos, "TODO")) |at| : (pos = at + 4) {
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
        // Exclude comment examples inside single-line string literals.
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

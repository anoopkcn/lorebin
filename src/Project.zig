//! Directory handles anchor every operation to the selected project.
const Project = @This();
const std = @import("std");
const Io = std.Io;
const Dir = Io.Dir;
const mem = std.mem;
const Record = @import("Record.zig");
const Str = []const u8;
const alphabet = "0123456789abcdefghjkmnpqrstvwxyz";

arena: mem.Allocator,
io: Io,
root: Dir,
meta: Dir,
records: Dir,

/// Opens the nearest project or the exact requested root. Initialization never walks up.
pub fn open(arena: mem.Allocator, io: Io, selected: ?Str, create: bool) !Project {
    var path: Str = try Dir.cwd().realPathFileAlloc(io, selected orelse ".", arena);
    while (true) {
        const root = try Dir.openDirAbsolute(io, path, .{ .iterate = true });
        errdefer root.close(io);
        if (create) try root.createDirPath(io, ".lorebin");
        const meta = root.openDir(io, ".lorebin", .{ .follow_symlinks = false }) catch |err| switch (err) {
            error.FileNotFound => {
                if (selected != null) return error.NoProject;
                path = Dir.path.dirname(path) orelse return error.NoProject;
                root.close(io);
                continue;
            },
            else => return err,
        };
        errdefer meta.close(io);
        if (create) {
            try meta.createDirPath(io, "records");
            meta.writeFile(io, .{
                .sub_path = ".gitignore",
                .data = "/cache/\n",
                .flags = .{ .exclusive = true },
            }) catch |err| if (err != error.PathAlreadyExists) return err;
        }
        return .{
            .arena = arena,
            .io = io,
            .root = root,
            .meta = meta,
            .records = try meta.openDir(io, "records", .{ .iterate = true, .follow_symlinks = false }),
        };
    }
}

/// Releases the project directories.
pub fn close(p: Project) void {
    Dir.closeMany(p.io, &.{ p.records, p.meta, p.root });
}

fn newId(arena: mem.Allocator, io: Io) !Str {
    const now: std.time.epoch.EpochSeconds = .{ .secs = @intCast(Io.Timestamp.now(io, .real).toSeconds()) };
    const year = now.getEpochDay().calculateYearDay();
    const date = year.calculateMonthDay();
    var suffix: [10]u8 = undefined;
    try io.randomSecure(&suffix);
    for (&suffix) |*c| c.* = alphabet[c.* & 31];
    return arena.print("{d:0>4}{d:0>2}{d:0>2}-{s}", .{
        year.year, date.month.numeric(), date.day_index + 1, suffix,
    });
}

fn reserve(records: Dir, arena: mem.Allocator, io: Io, first: Str) !Str {
    var id = first;
    while (true) {
        records.createDir(io, id, .default_dir) catch |err| switch (err) {
            error.PathAlreadyExists => {
                id = try newId(arena, io);
                continue;
            },
            else => return err,
        };
        return id;
    }
}

/// Publishes a new record under an exclusively reserved ID.
pub fn createRecord(p: Project, title: Str, kind: Record.Kind, properties: Str) !Record.Summary {
    const status: Str = if (kind == .task) "- STATUS: OPEN\n" else "";
    const text = try p.arena.print("# {s}\n\n- TYPE: {t}\n{s}{s}", .{ title, kind, status, properties });
    const id = try reserve(p.records, p.arena, p.io, try newId(p.arena, p.io));
    errdefer p.records.deleteDir(p.io, id) catch {};
    const dir = try p.records.openDir(p.io, id, .{ .follow_symlinks = false });
    defer dir.close(p.io);
    return p.save(dir, id, text, false);
}

fn save(p: Project, dir: Dir, id: Str, text: Str, replace: bool) !Record.Summary {
    const record = try Record.parse(p.arena, id, text);
    var file = try dir.createFileAtomic(p.io, "RECORD.md", .{ .replace = replace });
    defer file.deinit(p.io);
    try file.file.writeStreamingAll(p.io, text);
    if (replace) try file.replace(p.io) else try file.link(p.io);
    return record.summary;
}

fn isId(name: Str) bool {
    return name.len == 19 and name[8] == '-' and
        mem.findNone(u8, name[0..8], "0123456789") == null and
        mem.findNone(u8, name[9..], alphabet) == null;
}

fn byId(_: void, a: Str, b: Str) bool {
    return mem.lessThan(u8, a, b);
}

/// Lists record directories matching a suffix prefix, in full ID order.
pub fn ids(p: Project, prefix: Str) ![]const Str {
    var list: std.ArrayList(Str) = .empty;
    var it = p.records.iterate();
    while (try it.next(p.io)) |entry| {
        if (entry.kind == .directory and isId(entry.name) and mem.startsWith(u8, entry.name[9..], prefix))
            try list.append(p.arena, try p.arena.dupe(u8, entry.name));
    }
    mem.sort(Str, list.items, {}, byId);
    return list.items;
}

/// Resolves suffixes across all statuses and reports every ambiguous match.
pub fn resolve(p: Project, ref: Str) !Str {
    if (isId(ref)) return ref;
    if (ref.len == 0 or mem.findNone(u8, ref, alphabet) != null) return error.InvalidInput;
    const matches = try p.ids(ref);
    switch (matches.len) {
        0 => return error.MissingRecord,
        1 => return matches[0],
        else => {
            std.debug.print("ambiguous reference '{s}':\n{s}\n", .{ ref, try mem.join(p.arena, "\n", matches) });
            return error.Ambiguous;
        },
    }
}

/// Reads a resolved ID directly from disk, even when the cache is unavailable.
pub fn read(p: Project, id: Str) !Record {
    const dir = try p.records.openDir(p.io, id, .{ .follow_symlinks = false });
    defer dir.close(p.io);
    return p.readFrom(dir, id);
}

fn readFrom(p: Project, dir: Dir, id: Str) !Record {
    const file = try dir.openFile(p.io, "RECORD.md", .{ .follow_symlinks = false });
    defer file.close(p.io);
    var reader = file.reader(p.io, &.{});
    return Record.parse(p.arena, id, try reader.interface.allocRemaining(p.arena, .unlimited));
}

/// Checks the caller's revision under a lock and commits the edit with one rename.
pub fn update(p: Project, id: Str, revision: ?Str, edit: Record.Edit) !Record.Summary {
    // The directory stays locked even as the file's inode changes.
    const lock = try p.records.openFile(p.io, id, .{ .lock = .exclusive, .follow_symlinks = false });
    defer lock.close(p.io);
    const dir = try p.records.openDir(p.io, id, .{ .follow_symlinks = false });
    defer dir.close(p.io);
    const record = try p.readFrom(dir, id);
    if (revision) |expected| {
        if (!mem.eql(u8, record.summary.revision, expected)) return error.StaleRevision;
    }
    const text = try record.edited(p.arena, edit);
    return p.save(dir, id, text, true);
}

test "an occupied ID is left intact and creation retries with fresh randomness" {
    const testing = std.testing;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = testing.io;
    const id = try newId(testing.allocator, io);
    defer testing.allocator.free(id);
    try tmp.dir.createDir(io, id, .default_dir);
    const other = try reserve(tmp.dir, testing.allocator, io, id);
    defer testing.allocator.free(other);
    try testing.expect(isId(other) and !mem.eql(u8, id, other));
    try tmp.dir.access(io, id, .{});
}

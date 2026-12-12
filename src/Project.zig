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
records: ?Dir,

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
            .records = meta.openDir(io, "records", .{ .iterate = true, .follow_symlinks = false }) catch |err| switch (err) {
                error.FileNotFound => null,
                else => return err,
            },
        };
    }
}

/// Releases the project directories.
pub fn close(p: Project) void {
    if (p.records) |records| records.close(p.io);
    Dir.closeMany(p.io, &.{ p.meta, p.root });
}

fn newId(arena: mem.Allocator, io: Io) !Str {
    var random: [6]u8 = undefined;
    try io.randomSecure(&random);
    return formatId(arena, @intCast(Io.Timestamp.now(io, .real).toMilliseconds()), random);
}

/// Formats the UTC date, four characters for the time of day and six random characters.
/// The time counts 2^20 steps of about 82 ms, so IDs from one day sort by creation time.
fn formatId(arena: mem.Allocator, ms: u64, random: [6]u8) !Str {
    const ms_per_day = std.time.ms_per_day;
    const day: std.time.epoch.EpochSeconds = .{ .secs = ms / 1000 };
    const year = day.getEpochDay().calculateYearDay();
    const date = year.calculateMonthDay();
    const step = ms % ms_per_day * (1 << 20) / ms_per_day;
    var suffix: [10]u8 = undefined;
    // The alphabet is in ASCII order, so the characters sort like the numbers they encode.
    for (suffix[0..4], 0..) |*c, i| c.* = alphabet[(step >> @intCast(15 - 5 * i)) & 31];
    for (suffix[4..], random) |*c, r| c.* = alphabet[r & 31];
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
    const records = p.records orelse blk: {
        try p.meta.createDirPath(p.io, "records");
        break :blk try p.meta.openDir(p.io, "records", .{ .iterate = true, .follow_symlinks = false });
    };
    defer if (p.records == null) records.close(p.io);
    const id = try reserve(records, p.arena, p.io, try newId(p.arena, p.io));
    errdefer records.deleteDir(p.io, id) catch {};
    const dir = try records.openDir(p.io, id, .{ .follow_symlinks = false });
    defer dir.close(p.io);
    return p.save(dir, id, text, null);
}

fn save(p: Project, dir: Dir, id: Str, text: Str, permissions: ?Io.File.Permissions) !Record.Summary {
    const record = try Record.parse(p.arena, id, text, null);
    var file = try dir.createFileAtomic(
        p.io,
        "RECORD.md",
        if (permissions) |perms| .{ .replace = true, .permissions = perms } else .{ .replace = false },
    );
    defer file.deinit(p.io);
    try file.file.writeStreamingAll(p.io, text);
    if (permissions != null) try file.replace(p.io) else try file.link(p.io);
    return record.summary;
}

/// Checks the full record ID format without looking up the record.
pub fn isId(name: Str) bool {
    return name.len == 19 and name[8] == '-' and
        mem.findNone(u8, name[0..8], "0123456789") == null and
        mem.findNone(u8, name[9..], alphabet) == null;
}

fn byId(_: void, a: Str, b: Str) bool {
    return mem.lessThan(u8, a, b);
}

fn hasRecord(records: Dir, io: Io, id: Str) !bool {
    const dir = records.openDir(io, id, .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound, error.NotDir, error.SymLinkLoop => return false,
        else => return err,
    };
    defer dir.close(io);
    const stat = dir.statFile(io, "RECORD.md", .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound, error.NotDir, error.SymLinkLoop => return false,
        else => return err,
    };
    return stat.kind == .file;
}

/// Lists record directories matching a suffix prefix, in full ID order. Symlinks are left out.
pub fn ids(p: Project, prefix: Str) ![]const Str {
    const records = p.records orelse return &.{};
    var list: std.ArrayList(Str) = .empty;
    // `iterate` reads about 40 entries per system call; this buffer takes over a thousand.
    var buffer: [64 * 1024]u8 align(@alignOf(usize)) = undefined;
    var reader: Dir.Reader = .init(records, &buffer);
    var entries: [256]Dir.Entry = undefined;
    while (true) {
        const n = try reader.read(p.io, &entries);
        if (n == 0 and reader.state == .finished) break;
        for (entries[0..n]) |entry| {
            if (entry.kind == .directory and isId(entry.name) and mem.startsWith(u8, entry.name[9..], prefix))
                try list.append(p.arena, try p.arena.dupe(u8, entry.name));
        }
    }
    mem.sort(Str, list.items, {}, byId);
    return list.items;
}

/// Resolves full IDs and unique suffixes across all statuses, reporting ambiguous matches.
pub fn resolve(p: Project, ref: Str) !Str {
    const valid_suffix = ref.len != 0 and ref.len <= 10 and mem.findNone(u8, ref, alphabet) == null;
    if (!isId(ref) and !valid_suffix) return error.InvalidInput;
    const records = p.records orelse return error.MissingRecord;
    if (isId(ref)) return if (try hasRecord(records, p.io, ref)) ref else error.MissingRecord;
    var matches: std.ArrayList(Str) = .empty;
    for (try p.ids(ref)) |id| {
        if (try hasRecord(records, p.io, id)) try matches.append(p.arena, id);
    }
    switch (matches.items.len) {
        0 => return error.MissingRecord,
        1 => return matches.items[0],
        else => {
            std.debug.print("ambiguous reference '{s}':\n{s}\n", .{ ref, try mem.join(p.arena, "\n", matches.items) });
            return error.Ambiguous;
        },
    }
}

/// Reads a resolved ID directly from disk, even when the cache is unavailable.
pub fn read(p: Project, id: Str) !Record {
    if (!isId(id)) return error.MissingRecord;
    const records = p.records orelse return error.MissingRecord;
    const dir = try records.openDir(p.io, id, .{ .follow_symlinks = false });
    defer dir.close(p.io);
    const file = try dir.openFile(p.io, "RECORD.md", .{ .follow_symlinks = false });
    defer file.close(p.io);
    var buffer: [read_buffer_len]u8 = undefined;
    return Record.parse(p.arena, id, try readAll(p.arena, p.io, file, &buffer), null);
}

/// Large enough for nearly every record to take one read and one copy.
pub const read_buffer_len = 64 * 1024;

// The functions below take an ID that `ids` just listed and reach `ID/RECORD.md` in one call.
// Opening the directory separately would double the cost; `ids` lists only real directories.

/// Returns the metadata of a listed record's regular file, or null if absent or non-regular.
pub fn statListed(p: Project, id: Str) !?Io.File.Stat {
    var path: [32]u8 = undefined;
    const stat = p.records.?.statFile(p.io, std.fmt.bufPrint(&path, "{s}/RECORD.md", .{id}) catch unreachable, .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound, error.NotDir, error.SymLinkLoop => return null,
        else => |e| return e,
    };
    return if (stat.kind == .file) stat else null;
}

/// Reads the text of a listed record, refusing a symlinked file.
pub fn readListed(p: Project, id: Str, buffer: *[read_buffer_len]u8) ![]u8 {
    var path: [32]u8 = undefined;
    const file = try p.records.?.openFile(p.io, std.fmt.bufPrint(&path, "{s}/RECORD.md", .{id}) catch unreachable, .{ .follow_symlinks = false });
    defer file.close(p.io);
    return readAll(p.arena, p.io, file, buffer);
}

/// Reads to the end of `file` through `buffer`, so a small file costs no size check or regrowth.
fn readAll(arena: mem.Allocator, io: Io, file: Io.File, buffer: []u8) ![]u8 {
    var len: usize = 0;
    while (len < buffer.len) {
        len += file.readStreaming(io, &.{buffer[len..]}) catch |err| switch (err) {
            error.EndOfStream => return arena.dupe(u8, buffer[0..len]),
            else => |e| return e,
        };
    }
    var list: std.ArrayList(u8) = try .initCapacity(arena, 2 * buffer.len);
    list.appendSliceAssumeCapacity(buffer);
    var reader = file.readerStreaming(io, &.{});
    try reader.interface.appendRemaining(arena, &list, .unlimited);
    return list.items;
}

/// Checks the caller's revision under a lock and commits the edit with one rename.
pub fn update(p: Project, id: Str, revision: ?Str, edit: Record.Edit) !Record.Summary {
    const records = p.records orelse return error.MissingRecord;
    // The directory stays locked even as the file's inode changes.
    const lock = try records.openFile(p.io, id, .{ .lock = .exclusive, .follow_symlinks = false });
    defer lock.close(p.io);
    const dir = try records.openDir(p.io, id, .{ .follow_symlinks = false });
    defer dir.close(p.io);
    const file = try dir.openFile(p.io, "RECORD.md", .{ .follow_symlinks = false });
    defer file.close(p.io);
    const stat = try file.stat(p.io);
    var buffer: [read_buffer_len]u8 = undefined;
    const record = try Record.parse(p.arena, id, try readAll(p.arena, p.io, file, &buffer), null);
    if (revision) |expected| {
        if (!mem.eql(u8, record.summary.revision, expected)) return error.StaleRevision;
    }
    const text = try record.edited(p.arena, edit);
    return p.save(dir, id, text, stat.permissions);
}

test "IDs from one day sort by creation time" {
    const testing = std.testing;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    const midnight: u64 = 1796947200000; // 2026-12-11T00:00:00Z
    const high: [6]u8 = @splat(31);
    const low: [6]u8 = @splat(0);
    try testing.expectEqualStrings("20261211-0000000000", try formatId(alloc, midnight, low));
    try testing.expectEqualStrings("20261211-zzzzzzzzzz", try formatId(alloc, midnight + std.time.ms_per_day - 1, high));
    try testing.expectEqualStrings("20261212-0000000000", try formatId(alloc, midnight + std.time.ms_per_day, low));
    // Random characters never outweigh a later time step.
    var previous = try formatId(alloc, midnight, high);
    var ms = midnight + 83;
    while (ms < midnight + std.time.ms_per_day) : (ms += 83 * 997) {
        const id = try formatId(alloc, ms, low);
        try testing.expect(isId(id) and mem.lessThan(u8, previous, id));
        previous = try formatId(alloc, ms, high);
    }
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

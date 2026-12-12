const Registry = @This();
const std = @import("std");
const builtin = @import("builtin");
const mem = std.mem;
const Io = std.Io;
const Dir = Io.Dir;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Project = @import("Project.zig");
const Str = []const u8;

arena: mem.Allocator,
io: Io,
db: *sql.sqlite3,

pub const Checkout = struct {
    id: Str,
    path: Str,
    available: bool = true,
};

pub fn open(init: std.process.Init) !Registry {
    const arena = init.arena.allocator();
    const env = init.environ_map;
    const base = env.get("XDG_DATA_HOME") orelse if (builtin.os.tag == .windows) env.get("LOCALAPPDATA") else null;
    const path = if (base != null and Dir.path.isAbsolute(base.?))
        try Dir.path.join(arena, &.{ base.?, "lorebin" })
    else
        try Dir.path.join(arena, &.{ env.get("HOME") orelse return error.MissingHome, ".local/share/lorebin" });
    try Dir.cwd().createDirPath(init.io, path);
    const dir = try Dir.cwd().realPathFileAlloc(init.io, path, arena);
    const file = try arena.printSentinel("{s}/registry.sqlite", .{dir}, 0);
    var db: ?*sql.sqlite3 = null;
    errdefer _ = sql.sqlite3_close(db);
    _ = try sqlite.open(&db, file, false);
    try sqlite.check(sql.sqlite3_exec(db,
        \\CREATE TABLE IF NOT EXISTS checkouts (
        \\  id TEXT, stamp TEXT PRIMARY KEY, path TEXT
        \\);
    , null, null, null));
    return .{ .arena = arena, .io = init.io, .db = db.? };
}

pub fn close(r: Registry) void {
    _ = sql.sqlite3_close(r.db);
}

fn stamp(p: Project) !Str {
    switch (builtin.os.tag) {
        .macos => {
            var st: std.c.Stat = undefined;
            if (std.c.fstat(p.meta.handle, &st) != 0) return error.StatFailed;
            return p.arena.print("{d}:{d}:{d}:{d}", .{ st.dev, st.ino, st.birthtimespec.sec, st.birthtimespec.nsec });
        },
        .linux => {
            const linux = std.os.linux;
            var st: linux.Statx = undefined;
            if (linux.statx(p.meta.handle, "", linux.AT.EMPTY_PATH, .{ .INO = true, .BTIME = true }, &st) != 0) return error.StatFailed;
            return p.arena.print("{d}:{d}:{d}:{d}:{d}", .{ st.dev_major, st.dev_minor, st.ino, st.btime.sec, st.btime.nsec });
        },
        else => return p.arena.print("{s}:{d}:{d}", .{ Dir.path.diskDesignator(p.path), (try p.root.stat(p.io)).inode, (try p.meta.stat(p.io)).inode }),
    }
}

pub fn register(r: Registry, p: Project) !void {
    const stmt = try sqlite.prepare(r.db,
        \\INSERT INTO checkouts(id, stamp, path) VALUES (?, ?, ?)
        \\ON CONFLICT(stamp) DO UPDATE SET id = excluded.id, path = excluded.path
        \\WHERE id != excluded.id OR path != excluded.path
    );
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.run(stmt, .{ p.id.?, try stamp(p), p.path });
}

pub fn remember(init: std.process.Init, project: Project) void {
    if (project.id == null) return;
    const r = open(init) catch |err| return std.debug.print("Could not open the project registry: {t}\n", .{err});
    defer r.close();
    r.register(project) catch |err| std.debug.print("Could not register {s}: {t}\n", .{ project.path, err });
}

pub fn forget(r: Registry, dir: Str) !Str {
    const cwd = Dir.cwd();
    const path = cwd.realPathFileAlloc(r.io, dir, r.arena) catch |err| switch (err) {
        error.FileNotFound => blk: {
            const parent = Dir.path.dirname(dir) orelse ".";
            const base = cwd.realPathFileAlloc(r.io, parent, r.arena) catch
                break :blk try Dir.path.resolveAlloc(r.arena, &.{ try cwd.realPathFileAlloc(r.io, ".", r.arena), dir });
            break :blk try Dir.path.join(r.arena, &.{ base, Dir.path.basename(dir) });
        },
        else => return err,
    };
    const stmt = try sqlite.prepare(r.db, "DELETE FROM checkouts WHERE path = ?");
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.run(stmt, .{path});
    if (sql.sqlite3_changes(r.db) == 0) return error.FileNotFound;
    return path;
}

pub fn list(r: Registry) ![]const Checkout {
    const stmt = try sqlite.prepare(r.db, "SELECT id, path, stamp FROM checkouts ORDER BY id, path");
    defer _ = sql.sqlite3_finalize(stmt);
    var found: std.ArrayList(Checkout) = .empty;
    while (try sqlite.step(stmt)) {
        const id = try r.arena.dupe(u8, try sqlite.column(stmt, 0));
        const path = try r.arena.dupe(u8, try sqlite.column(stmt, 1));
        const available = if (Project.open(r.arena, r.io, path, false)) |p| blk: {
            defer p.close();
            break :blk mem.eql(u8, p.id orelse "", id) and mem.eql(u8, try stamp(p), try sqlite.column(stmt, 2));
        } else |_| false;
        try found.append(r.arena, .{ .id = id, .path = path, .available = available });
    }
    return found.items;
}

pub fn discover(r: Registry, path: Str) ![]const Checkout {
    const root = try Dir.cwd().openDir(r.io, path, .{ .iterate = true });
    defer root.close(r.io);
    var walker = try root.walkSelectively(r.arena);
    defer walker.deinit();
    var found: std.ArrayList(Checkout) = .empty;
    while (try walker.next(r.io)) |entry| {
        if (entry.kind != .directory or mem.eql(u8, entry.basename, ".git")) continue;
        if (!mem.eql(u8, entry.basename, ".lorebin")) {
            try walker.enter(r.io, entry);
            continue;
        }
        const dir = try entry.dir.realPathFileAlloc(r.io, ".", r.arena);
        const p = try Project.open(r.arena, r.io, dir, false);
        defer p.close();
        const id = p.id orelse continue;
        try r.register(p);
        try found.append(r.arena, .{ .id = id, .path = dir });
    }
    return found.items;
}

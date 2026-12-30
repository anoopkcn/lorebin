const std = @import("std");
const builtin = @import("builtin");
const mem = std.mem;
const Dir = std.Io.Dir;
const Checkout = @This();
const Str = []const u8;

arena: mem.Allocator,
io: std.Io,
path: Str,
root: Dir,
meta: Dir,
environment: ?*const std.process.Environ.Map = null,
id: Str = "",

pub fn stamp(p: Checkout) !Str {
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
            if (!st.mask.BTIME) return p.arena.print("{d}:{d}:{d}:{d}", .{ st.dev_major, st.dev_minor, st.ino, (try p.root.stat(p.io)).inode });
            return p.arena.print("{d}:{d}:{d}:{d}:{d}", .{ st.dev_major, st.dev_minor, st.ino, st.btime.sec, st.btime.nsec });
        },
        else => return p.arena.print("{s}:{d}:{d}", .{ Dir.path.diskDesignator(p.path), (try p.root.stat(p.io)).inode, (try p.meta.stat(p.io)).inode }),
    }
}

pub fn withoutDevice(key: Str) Str {
    const parts: usize = switch (builtin.os.tag) {
        .macos => 1,
        .linux => 2,
        else => 0,
    };
    var rest = key;
    for (0..parts) |_| _, rest = mem.cutScalar(u8, rest, ':') orelse return key;
    return rest;
}

pub fn sameCheckout(a: Str, b: Str) bool {
    return mem.eql(u8, owner(a), owner(b));
}

fn variable(env: ?*const std.process.Environ.Map, comptime name: [:0]const u8) ?Str {
    if (env) |map| return map.get(name);
    return mem.span(std.c.getenv(name) orelse return null);
}

pub fn dataPath(arena: mem.Allocator, env: ?*const std.process.Environ.Map) !Str {
    const data = variable(env, "XDG_DATA_HOME") orelse "";
    const base = if (Dir.path.isAbsolute(data)) data else if (builtin.os.tag == .windows)
        variable(env, "LOCALAPPDATA") orelse return error.MissingHome
    else
        try Dir.path.join(arena, &.{ variable(env, "HOME") orelse return error.MissingHome, ".local/share" });
    if (!Dir.path.isAbsolute(base)) return error.MissingHome;
    return Dir.path.join(arena, &.{ base, "lorebin" });
}

pub fn openDirectory(io: std.Io, path: Str, create: bool) !Dir {
    const options: Dir.OpenOptions = .{ .follow_symlinks = false };
    if (!create) return Dir.cwd().openDir(io, path, options);
    return Dir.cwd().createDirPathOpen(io, path, .{
        .open_options = options,
        .permissions = if (@hasDecl(Dir.Permissions, "fromMode")) .fromMode(0o700) else .default_dir,
    });
}

pub fn directory(p: Checkout, create: bool) !Dir {
    const path = if (builtin.is_test and p.environment == null)
        try Dir.path.join(p.arena, &.{ p.path, "user-data" })
    else
        try dataPath(p.arena, p.environment);
    return openDirectory(p.io, path, create);
}

pub fn database(p: Checkout, comptime name: Str, create: bool) ![:0]const u8 {
    const dir = try p.directory(create);
    defer dir.close(p.io);
    const path = try dir.realPathFileAlloc(p.io, ".", p.arena);
    return p.arena.printSentinel("{s}/" ++ name ++ ".sqlite", .{path}, 0);
}

pub fn storageKey(p: Checkout) !Str {
    return owner(try p.stamp());
}

pub fn owner(key: Str) Str {
    if (builtin.os.tag == .linux and mem.countScalar(u8, key, ':') == 3) return key;
    return withoutDevice(key);
}

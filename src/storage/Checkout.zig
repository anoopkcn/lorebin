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
    return mem.eql(u8, withoutDevice(a), withoutDevice(b));
}

//! Times ways to read every RECORD.md under a records directory, fastest of 9 runs.
//! Copy src/Record.zig next to this file, then:
//!   zig build-exe -OReleaseSafe read_bench.zig && ./read_bench RECORDS_DIR VARIANT THREADS
//! Variants: a = Project.read before this task, b = one open and a read until EOF,
//! c = b but a short read ends the file, d = b with the directory opened first, s = stat only.
const std = @import("std");
const Io = std.Io;
const Dir = Io.Dir;
const Record = @import("Record.zig");

const Ctx = struct {
    io: Io,
    arena: std.mem.Allocator,
    records: Dir,
    ids: []const []const u8,
    next: std.atomic.Value(usize) = .init(0),
    bytes: std.atomic.Value(usize) = .init(0),
    variant: u8,

    fn work(c: *Ctx) void {
        var buf: [64 * 1024]u8 = undefined;
        while (true) {
            const i = c.next.fetchAdd(1, .monotonic);
            if (i >= c.ids.len) return;
            const n = c.one(c.ids[i], &buf) catch |e| std.debug.panic("{s}: {t}", .{ c.ids[i], e });
            _ = c.bytes.fetchAdd(n, .monotonic);
        }
    }

    fn one(c: *Ctx, id: []const u8, buf: []u8) !usize {
        switch (c.variant) {
            // Current Project.read.
            'a' => {
                const dir = try c.records.openDir(c.io, id, .{ .follow_symlinks = false });
                defer dir.close(c.io);
                const file = try dir.openFile(c.io, "RECORD.md", .{ .follow_symlinks = false });
                defer file.close(c.io);
                var reader = file.reader(c.io, &.{});
                const text = try reader.interface.allocRemaining(c.arena, .unlimited);
                _ = try Record.parse(c.arena, id, text);
                return text.len;
            },
            // One open of ID/RECORD.md, read until EOF into a reused buffer.
            'b', 'c' => {
                var path: [64]u8 = undefined;
                const p = try std.fmt.bufPrint(&path, "{s}/RECORD.md", .{id});
                const file = try c.records.openFile(c.io, p, .{ .follow_symlinks = false });
                defer file.close(c.io);
                var len: usize = 0;
                while (true) {
                    const n = file.readStreaming(c.io, &.{buf[len..]}) catch |e| switch (e) {
                        error.EndOfStream => break,
                        else => return e,
                    };
                    len += n;
                    // 'c': a short read of a regular file means end of file.
                    if (c.variant == 'c' and len < buf.len) break;
                }
                const text = try c.arena.dupe(u8, buf[0..len]);
                _ = try Record.parse(c.arena, id, text);
                return len;
            },
            // Symlink-safe: open the directory without following, then the file.
            'd' => {
                const dir = try c.records.openDir(c.io, id, .{ .follow_symlinks = false });
                defer dir.close(c.io);
                const file = try dir.openFile(c.io, "RECORD.md", .{ .follow_symlinks = false });
                defer file.close(c.io);
                var len: usize = 0;
                while (true) {
                    len += file.readStreaming(c.io, &.{buf[len..]}) catch |e| switch (e) {
                        error.EndOfStream => break,
                        else => return e,
                    };
                }
                const text = try c.arena.dupe(u8, buf[0..len]);
                _ = try Record.parse(c.arena, id, text);
                return len;
            },
            // What a cache keyed by file metadata would still need: one stat per record.
            's' => {
                var path: [64]u8 = undefined;
                const p = try std.fmt.bufPrint(&path, "{s}/RECORD.md", .{id});
                const st = try c.records.statFile(c.io, p, .{ .follow_symlinks = false });
                return @intCast(st.size);
            },
            else => unreachable,
        }
    }
};

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const records = try Dir.cwd().openDir(io, args[1], .{ .iterate = true });
    var ids: std.ArrayList([]const u8) = .empty;
    var it = records.iterate();
    while (try it.next(io)) |e| if (e.kind == .directory) try ids.append(init.arena.allocator(), try init.arena.allocator().dupe(u8, e.name));
    const variant = args[2][0];
    const threads = try std.fmt.parseInt(usize, args[3], 10);
    var best: i96 = std.math.maxInt(i96);
    for (0..9) |_| {
        var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
        defer arena.deinit();
        var c: Ctx = .{ .io = io, .arena = arena.allocator(), .records = records, .ids = ids.items, .variant = variant };
        const start = Io.Timestamp.now(io, .awake).nanoseconds;
        var group: Io.Group = .init;
        for (1..threads) |_| group.concurrent(io, Ctx.work, .{&c}) catch break;
        c.work();
        try group.await(io);
        best = @min(best, Io.Timestamp.now(io, .awake).nanoseconds - start);
        if (c.bytes.raw == 0) return error.Nothing;
    }
    std.debug.print("{c} threads={d:>2} records={d} best={d:.1} ms\n", .{ variant, threads, ids.items.len, @as(f64, @floatFromInt(best)) / 1e6 });
}

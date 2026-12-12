//! Times a full read of the cached text in SQLite while N threads stat record files or spin.
//! Usage: zig build-exe -OReleaseSafe contention.zig -lsqlite3 -lc && ./contention PROJECT stat|spin THREADS
//! PROJECT is a generated project whose index has been built, for example by `lorebin ls`.
const std = @import("std");
const Io = std.Io;
const sql = struct {
    const sqlite3 = opaque {};
    const stmt = opaque {};
    extern fn sqlite3_open_v2(path: [*:0]const u8, db: *?*sqlite3, flags: c_int, vfs: ?[*:0]const u8) c_int;
    extern fn sqlite3_prepare_v2(db: *sqlite3, sql: [*:0]const u8, n: c_int, s: *?*stmt, tail: ?*anyopaque) c_int;
    extern fn sqlite3_step(s: *stmt) c_int;
    extern fn sqlite3_column_text(s: *stmt, i: c_int) ?[*]const u8;
    extern fn sqlite3_column_bytes(s: *stmt, i: c_int) c_int;
    extern fn sqlite3_finalize(s: *stmt) c_int;
    extern fn sqlite3_close(db: ?*sqlite3) c_int;
};

const Ctx = struct { io: Io, records: Io.Dir, ids: []const []const u8, done: std.atomic.Value(bool) = .init(false), stat_mode: bool, work: std.atomic.Value(usize) = .init(0) };

fn background(c: *Ctx) void {
    var i: usize = 0;
    var x: u64 = 1;
    while (!c.done.load(.monotonic)) : (i += 1) {
        if (c.stat_mode) {
            var path: [64]u8 = undefined;
            const p = std.fmt.bufPrint(&path, "{s}/RECORD.md", .{c.ids[i % c.ids.len]}) catch unreachable;
            _ = c.records.statFile(c.io, p, .{ .follow_symlinks = false }) catch {};
        } else {
            for (0..2000) |_| x = x *% 6364136223846793005 +% 1442695040888963407;
            std.mem.doNotOptimizeAway(x);
        }
    }
    _ = c.work.fetchAdd(i, .monotonic);
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    const root = args[1];
    const records = try Io.Dir.cwd().openDir(io, try std.fmt.allocPrint(a, "{s}/.lorebin/records", .{root}), .{ .iterate = true });
    var ids: std.ArrayList([]const u8) = .empty;
    var it = records.iterate();
    while (try it.next(io)) |e| try ids.append(a, try a.dupe(u8, e.name));
    const path = try std.fmt.allocPrintSentinel(a, "{s}/.lorebin/cache/index.sqlite", .{root}, 0);
    const threads = try std.fmt.parseInt(usize, args[3], 10);
    var best: i96 = std.math.maxInt(i96);
    for (0..7) |_| {
        var c: Ctx = .{ .io = io, .records = records, .ids = ids.items, .stat_mode = std.mem.eql(u8, args[2], "stat") };
        var group: Io.Group = .init;
        for (0..threads) |_| group.concurrent(io, background, .{&c}) catch break;
        var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
        defer arena.deinit();
        const start = Io.Timestamp.now(io, .awake).nanoseconds;
        var db: ?*sql.sqlite3 = null;
        _ = sql.sqlite3_open_v2(path, &db, 1, null);
        var s: ?*sql.stmt = null;
        _ = sql.sqlite3_prepare_v2(db.?, "SELECT d.id, d.revision, d.markdown FROM docs d", -1, &s, null);
        var bytes: usize = 0;
        while (sql.sqlite3_step(s.?) == 100) {
            for (0..3) |col| {
                const n: usize = @intCast(sql.sqlite3_column_bytes(s.?, @intCast(col)));
                const text = (sql.sqlite3_column_text(s.?, @intCast(col)) orelse continue)[0..n];
                bytes += (try arena.allocator().dupe(u8, text)).len;
            }
        }
        _ = sql.sqlite3_finalize(s.?);
        _ = sql.sqlite3_close(db);
        best = @min(best, Io.Timestamp.now(io, .awake).nanoseconds - start);
        c.done.store(true, .monotonic);
        try group.await(io);
    }
    std.debug.print("{s} x{d}: SQLite read best {d:.1} ms\n", .{ args[2], threads, @as(f64, @floatFromInt(best)) / 1e6 });
}

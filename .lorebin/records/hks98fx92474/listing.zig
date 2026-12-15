//! Times listing a records directory with the default iterator and with larger reader buffers.
//! Usage: zig build-exe -OReleaseSafe listing.zig && ./listing RECORDS_DIR
const std = @import("std");
const Io = std.Io;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const dir = try Io.Dir.cwd().openDir(io, args[1], .{ .iterate = true });
    for ([_]usize{ 0, 16 << 10, 64 << 10, 256 << 10 }) |len| {
        var best: i96 = std.math.maxInt(i96);
        var count: usize = 0;
        for (0..15) |_| {
            var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
            defer arena.deinit();
            const a = arena.allocator();
            const start = Io.Timestamp.now(io, .awake).nanoseconds;
            var list: std.ArrayList([]const u8) = .empty;
            if (len == 0) {
                var it = dir.iterate();
                while (try it.next(io)) |e| if (e.kind == .directory) try list.append(a, try a.dupe(u8, e.name));
            } else {
                const buffer = try a.alignedAlloc(u8, .of(usize), len);
                var reader: Io.Dir.Reader = .init(dir, buffer);
                var entries: [256]Io.Dir.Entry = undefined;
                while (true) {
                    const n = try reader.read(io, &entries);
                    for (entries[0..n]) |e| if (e.kind == .directory) try list.append(a, try a.dupe(u8, e.name));
                    if (n == 0 and reader.state == .finished) break;
                }
            }
            std.mem.sort([]const u8, list.items, {}, struct {
                fn f(_: void, x: []const u8, y: []const u8) bool {
                    return std.mem.lessThan(u8, x, y);
                }
            }.f);
            best = @min(best, Io.Timestamp.now(io, .awake).nanoseconds - start);
            count = list.items.len;
        }
        std.debug.print("buffer {d:>6} B: {d} entries, best {d:.2} ms\n", .{ if (len == 0) 2048 else len, count, @as(f64, @floatFromInt(best)) / 1e6 });
    }
}

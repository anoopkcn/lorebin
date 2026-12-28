const std = @import("std");
const model = @import("model.zig");
const Store = @import("Store.zig");
const context = @import("context.zig");
const Str = model.Str;

fn command(init: std.process.Init, latest: *?i64) !Str {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 2 or args.len > 3) return error.ExpectedContextOrRecord;
    const write = std.mem.eql(u8, args[1], "record");
    if (!write and !std.mem.eql(u8, args[1], "context")) return error.ExpectedContextOrRecord;
    const input = if (args.len == 3) args[2] else if (write) blk: {
        var reader = std.Io.File.stdin().readerStreaming(init.io, &.{});
        break :blk try reader.interface.allocRemaining(arena, .limited(8 * 1024 * 1024));
    } else "";
    const text = std.mem.trim(u8, input, " \n\r\t");
    const options: std.json.ParseOptions = .{ .allocate = .alloc_always };
    if (write) {
        const batch = try std.json.parseFromSliceLeaky(model.Batch, arena, text, options);
        const store = (try Store.open(arena, init.io, true)).?;
        defer store.close();
        latest.* = store.version;
        return store.record(batch);
    }
    const query: model.Query = if (std.mem.startsWith(u8, text, "{"))
        try std.json.parseFromSliceLeaky(model.Query, arena, text, options)
    else
        .{ .question = text };
    try model.validateScope(query.files, query.conditions);
    if (query.task) |key| if (!model.validKey(key)) return error.InvalidTask;
    const store = try Store.open(arena, init.io, false) orelse
        return std.json.Stringify.valueAlloc(arena, .{ .version = 0, .status = "empty", .issues = .{}, .matches = .{} }, .{});
    defer store.close();
    return context.read(store, query);
}

pub fn main(init: std.process.Init) !u8 {
    var buffer: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    var latest: ?i64 = null;
    var code: u8 = 0;
    const result = command(init, &latest) catch |err| blk: {
        code = 2;
        break :blk try std.json.Stringify.valueAlloc(init.arena.allocator(), .{ .@"error" = @errorName(err), .version = latest }, .{});
    };
    try stdout.interface.print("{s}\n", .{result});
    try stdout.interface.flush();
    return code;
}

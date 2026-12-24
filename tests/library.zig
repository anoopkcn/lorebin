const std = @import("std");
const lorebin = @import("lorebin");
const testing = std.testing;

test "a library client can retry a claim across sessions and finish the same attempt" {
    var checkout: lorebin.testing.TestProject = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const actor: lorebin.Principal = .{ .name = "alice" };
    const create: lorebin.Command = .{ .create = .{ .text = try lorebin.Record.render(p.arena, p.io, "Check the queue", .task, "") } };
    const task, const attempt = blk: {
        const queue = try lorebin.Queue.open(p, null, actor);
        defer queue.close();
        const saved = try queue.submit(create, "create");
        const ready: lorebin.Query = .{ .list = .{ .ready = true } };
        const tasks = (try queue.query(ready)).items;
        try testing.expectEqual(1, tasks.len);
        try testing.expectEqualStrings(saved.id.?, tasks[0].id);
        const claim = try queue.submit(.{ .claim = .{ .id = saved.id } }, "claim");
        try testing.expectEqual(0, (try queue.query(ready)).items.len);
        const current = try p.read(saved.id.?);
        try testing.expectError(error.AlreadyClaimed, queue.submit(.{ .update = .{
            .id = saved.id.?,
            .revision = current.recordRevision(),
            .text = current.text,
        } }, null));
        break :blk .{ saved.id.?, claim.attempt.?.id };
    };
    const queue = try lorebin.Queue.open(p, null, actor);
    defer queue.close();
    const replay = try queue.submit(.{ .claim = .{ .id = task } }, "claim");
    try testing.expectEqualStrings(attempt, replay.attempt.?.id);
    try testing.expectError(error.KeyReused, queue.submit(create, "claim"));
    _ = try queue.submit(.{ .finish = .{ .id = attempt } }, "finish");
    try testing.expect((try p.read(task)).taskHasStatus("CLOSED"));
}

test "a reader cannot claim work and a joined mirror cannot act as the local queue" {
    var checkout: lorebin.testing.TestProject = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const reader: lorebin.Principal = .{ .name = "bob", .role = .reader };
    try testing.expectError(error.InvalidInput, lorebin.Queue.open(p, null, .{ .name = "" }));
    {
        const queue = try lorebin.Queue.open(p, null, reader);
        defer queue.close();
        _ = try queue.query(.{ .list = .{} });
        try testing.expectError(error.AccessDenied, queue.submit(.{ .claim = .{} }, null));
    }
    {
        const state = try lorebin.storage.State.open(p);
        defer state.close();
        try state.set("url", "http://localhost");
        try state.dir.writeFile(p.io, .{ .sub_path = "joined", .data = "1\n" });
    }
    try testing.expectError(error.AccessDenied, lorebin.Queue.open(p, null, reader));
    try testing.expectError(error.AccessDenied, lorebin.Project.open(p.arena, p.io, p.path, false));
}

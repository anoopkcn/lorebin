const TestProject = @This();
const std = @import("std");
const Project = @import("storage/Project.zig");
const Record = @import("model/Record.zig");

tmp: std.testing.TmpDir,
arena: std.heap.ArenaAllocator,
project: Project,

pub fn open(test_project: *TestProject) !Project {
    test_project.tmp = std.testing.tmpDir(.{});
    errdefer test_project.tmp.cleanup();
    test_project.arena = .init(std.testing.allocator);
    errdefer test_project.arena.deinit();
    const alloc = test_project.arena.allocator();
    const path = try test_project.tmp.dir.realPathFileAlloc(std.testing.io, ".", alloc);
    test_project.project = try Project.open(alloc, std.testing.io, path, true);
    return test_project.project;
}

pub fn close(test_project: *TestProject) void {
    test_project.project.close();
    test_project.arena.deinit();
    test_project.tmp.cleanup();
}

pub fn blockIndex(test_project: *TestProject) !void {
    const p = test_project.project;
    const data = try p.checkout().directory(true);
    defer data.close(p.io);
    try data.deleteTree(p.io, "index.sqlite");
    try data.createDir(p.io, "index.sqlite", .default_dir);
}

pub fn published(allocator: std.mem.Allocator, id: []const u8, text: []const u8) ![]const u8 {
    const record = try Record.parse(allocator, id, text, null);
    return (try record.withAction(allocator, try Record.Timeline.creation(allocator, record, "tester"))).text;
}

pub fn completeTask(project: Project, task: Record.Summary) !Record.Summary {
    const record = try project.read(task.id);
    var action = Record.Timeline.Action.event("done", "close", record.statement, .{ .at = task.created, .actor = "tester" });
    try action.put(project.arena, "result", "completed");
    const updated = try record.withAction(project.arena, action);
    try project.replaceRecord(null, updated, task.revision);
    return updated.summary;
}

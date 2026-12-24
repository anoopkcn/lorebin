const TestProject = @This();
const std = @import("std");
const Project = @import("../storage/Project.zig");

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

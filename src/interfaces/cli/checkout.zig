const std = @import("std");
const lorebin = @import("lorebin");
const Project = lorebin.Project;
const Registry = lorebin.storage.Registry;
const Str = []const u8;

pub fn open(init: std.process.Init, root: ?Str, create: bool) !Project {
    return Project.openWith(init.arena.allocator(), init.io, root, create, lorebin.http.access(init.environ_map));
}

pub fn openUnchecked(init: std.process.Init, root: ?Str, create: bool) !Project {
    var project = try Project.openUnchecked(init.arena.allocator(), init.io, root, create);
    project.access = lorebin.http.access(init.environ_map);
    return project;
}

pub fn registry(init: std.process.Init, project: ?Project, writable: bool) !Registry {
    return Registry.open(init, project, writable, lorebin.http.access(init.environ_map));
}

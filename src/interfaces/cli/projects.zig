const checkout = @import("checkout.zig");
const lorebin = @import("lorebin");
const std = @import("std");
const mem = std.mem;
const terminal = @import("terminal.zig");
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const Output = @import("Output.zig");
const skill = @import("skill.zig");
const Str = []const u8;
const arguments = @import("arguments.zig");
const Args = arguments.Args;

pub fn runSkill(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const action = try args.action(enum { show, setup, remove, status, hook }, .show);
    if (action == .hook or action == .show) {
        const agent = if (action == .hook) try args.once("--agent") else null;
        const reader = if (agent) |name| std.meta.stringToEnum(skill.Agent, name) orelse return error.InvalidInput else null;
        try args.done();
        const text = if (action == .hook) try skill.notice(init.arena.allocator(), init.io, reader) else skill.guide;
        return if (out.json) out.result(text) else out.term.writer.writeAll(text);
    }
    var options: skill.Options = .{ .root = root };
    options.project = args.remove("--project") != null;
    options.dry_run = args.remove("--dry-run") != null;
    options.force = args.remove("--force") != null;
    options.hook = args.remove("--no-hook") == null;
    while (try args.option("--agent")) |name| {
        options.agents.insert(std.meta.stringToEnum(skill.Agent, name) orelse return error.InvalidInput);
    }
    try args.done();
    if ((root != null and !options.project) or (options.force and action != .setup) or
        (options.dry_run and action == .status)) return error.InvalidInput;

    const report = try skill.manage(init, std.meta.stringToEnum(skill.Action, @tagName(action)).?, options);
    try out.render(init.arena.allocator(), report);
    if (report.conflict) return error.SkillConflict;
}

pub fn runProject(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const action = args.topic.project;
    if (action == .show or action == .init or action == .upgrade or action == .fork) {
        try args.done();
        var project = try checkout.open(init, root, action == .init);
        defer project.close();
        if (action == .upgrade or action == .fork) {
            const client = try args.session(init, project);
            defer client.close();
            if (try client.shared()) return error.AccessDenied;
            try project.assignId(action == .fork);
            if (action == .fork) try client.state.fork();
        }
        const registry = Registry.openLocal(init, project);
        defer if (registry) |r| r.close();
        if (action == .init) {
            if (out.json) return out.result(.{ .path = ".lorebin/records" });
            try out.term.writer.writeAll("Initialized ");
            return terminal.line(out.term, .bold, ".lorebin/records/", .{});
        }
        return out.projectInfo(project, registry);
    }

    if (action == .connections or action == .connect or action == .disconnect or action == .scope) {
        const project = try checkout.open(init, root, false);
        defer project.close();
        const id = project.id orelse return error.LegacyProject;
        if (action == .scope) {
            const update = if (args.values.items.len == 0) null else std.meta.stringToEnum(Registry.Scope, args.take()) orelse return error.InvalidInput;
            try args.done();
            const registry = try checkout.registry(init, project, update != null);
            defer registry.close();
            const scope = try registry.searchScope(project, update);
            if (out.json) return out.result(.{ .scope = scope });
            return terminal.line(out.term, .bold, "{t}", .{scope});
        }
        if (action == .connections) {
            try args.done();
            const registry = try checkout.registry(init, project, false);
            defer registry.close();
            const suggested = try project.suggestedConnections();
            const enabled = try registry.projectIds(project);
            if (out.json) return out.result(.{ .suggested = suggested, .enabled = enabled });
            var list = out.list();
            const names = try registry.slugs();
            for ([_][]const Str{ suggested, enabled }, 0..) |targets, i| {
                for (targets) |target| {
                    const path = try registry.location(target);
                    try list.item(target, if (i == 0) "suggested" else "enabled", if (i == 0) .yellow else .green, path);
                    if (names.forCheckout(target, path)) |slug| try list.idField("Slug", slug);
                }
            }
            return;
        }
        const name = try args.one();
        const registry = try checkout.registry(init, project, true);
        defer registry.close();
        const target = if (Project.isProjectRef(name)) try registry.projectId(name) else blk: {
            if (mem.findAny(u8, name, "/\\") == null) return error.InvalidInput;
            const peer = try checkout.open(init, name, false);
            defer peer.close();
            const peer_id = peer.id orelse return error.LegacyProject;
            const registered = try checkout.registry(init, peer, true);
            registered.close();
            break :blk peer_id;
        };
        if (mem.eql(u8, id, target)) return error.InvalidInput;
        const enabled = action == .connect;
        try registry.setConnection(project, target, enabled);
        if (out.json) return out.result(.{ .target = target, .enabled = enabled });
        var list = out.list();
        return list.item(target, if (enabled) "enabled" else "disabled", if (enabled) .green else .dim, null);
    }

    if (root != null) return error.InvalidInput;
    switch (action) {
        .prefer => {
            const project = try checkout.open(init, try args.one(), false);
            defer project.close();
            if (project.id == null) return error.LegacyProject;
            const registry = try checkout.registry(init, project, true);
            defer registry.close();
            try registry.prefer(project);
            return out.projectInfo(project, registry);
        },
        .forget => {
            const dir = try args.one();
            const registry = try checkout.registry(init, null, true);
            defer registry.close();
            const path = try registry.forget(dir);
            if (out.json) return out.result(.{ .path = path });
            try out.term.writer.writeAll("Forgot ");
            return terminal.line(out.term, .bold, "{s}", .{path});
        },
        .list, .discover => {
            const dir = if (action == .discover) try args.one() else blk: {
                try args.done();
                break :blk null;
            };
            const registry = try checkout.registry(init, null, action == .discover);
            defer registry.close();
            const entries = if (dir) |path| try registry.discover(path) else try registry.list();
            const names = try registry.slugs();
            for (entries) |*e| e.slug = names.forCheckout(e.id, e.path);
            if (out.json) return out.result(entries);
            var list = out.list();
            for (entries) |e| {
                const preferred = e.preferred orelse false;
                const label: Str = if (!e.available) "unavailable" else if (preferred) "preferred" else "available";
                try list.item(e.id, label, if (e.available) .green else .yellow, e.path);
                if (e.slug) |slug| try list.idField("Slug", slug);
                if (!e.available and preferred) try list.field("Preferred", "yes");
            }
        },
        else => unreachable,
    }
}

const std = @import("std");
const mem = std.mem;
const Project = @import("../storage/Project.zig");
const Registry = @import("../storage/Registry.zig");
const ranking = @import("ranking.zig");
const recall_query = @import("recall_query.zig");
const diagnostic = @import("../model/diagnostics.zig").diagnostic;
const retrieval = @import("retrieval.zig");
const index = @import("Index.zig");
const Str = []const u8;
const Candidate = retrieval.Candidate;
const Skipped = struct { project: Str, reason: enum { ambiguous, unavailable, index_error } };
const Correction = struct { project: Str, spelling: retrieval.Correction };

pub const Coverage = struct {
    searched: []const Str,
    skipped: []const Skipped,
    corrections: []const Correction,
    deferred: usize,
    record_limit_reached: bool = false,
    byte_limit_reached: bool = false,
};

pub const Result = struct {
    ranked: retrieval.Ranked,
    coverage: ?Coverage = null,
    empty_store: bool,
};

const Queue = std.PriorityQueue([]*Candidate, void, compare);

fn compare(_: void, a: []*Candidate, b: []*Candidate) std.math.Order {
    if (Candidate.recallOrder({}, a[0], b[0])) return .lt;
    if (Candidate.recallOrder({}, b[0], a[0])) return .gt;
    return .eq;
}

pub const Projects = struct {
    groups: []const retrieval.Group,
    skipped: []const Skipped,
    empty: bool,

    pub fn evidence(projects: Projects, arena: mem.Allocator) !Result {
        var queue: Queue = .empty;
        var order: std.ArrayList(*Candidate) = .empty;
        var corrections: std.ArrayList(Correction) = .empty;
        const searched = try arena.alloc(Str, projects.groups.len);
        var correction: ?retrieval.Correction = null;
        var omitted: usize = 0;
        for (projects.groups, searched) |*group, *id| {
            id.* = group.project.id orelse "local";
            const ranked = group.ranked;
            omitted += ranked.omitted;
            if (ranked.correction) |fix| {
                if (group.project.local) {
                    correction = fix;
                } else try corrections.append(arena, .{ .project = id.*, .spelling = fix });
            }
            if (ranked.order.len == 0) continue;
            for (ranked.order) |candidate| candidate.project = &group.project;
            if (group.project.local) {
                try order.append(arena, ranked.order[0]);
                if (ranked.order.len > 1) try queue.push(arena, ranked.order[1..]);
            } else try queue.push(arena, ranked.order);
        }
        while (queue.pop()) |items| {
            if (items.len > 1) try queue.push(arena, items[1..]);
            try order.append(arena, items[0]);
        }
        if (order.items.len > 1) try recall_query.preferDistinctNotes(arena, order.items);
        return .{
            .ranked = .{ .order = order.items, .omitted = omitted, .correction = correction },
            .empty_store = projects.empty and projects.skipped.len == 0,
            .coverage = .{
                .searched = searched,
                .skipped = projects.skipped,
                .corrections = corrections.items,
                .deferred = omitted,
            },
        };
    }
};

fn read(project: Project, query: index.Query, empty: *bool) !retrieval.Ranked {
    const matches = try ranking.collect(project, query);
    if (empty.*) empty.* = matches.order.len == 0 and (try index.list(project, .{ .limit = 1 })).len == 0;
    return matches;
}

pub fn local(project: Project, query: index.Query) !Result {
    var empty = true;
    const ranked = try read(project, query, &empty);
    return .{ .ranked = ranked, .empty_store = empty };
}

pub fn collect(current: ?Project, registry: Registry, selection: Registry.Selection, depth: usize, request: index.Query) !Projects {
    const arena = registry.arena;
    var selected = selection.projects;
    if (selection.mode == .connected) {
        try selected.put(arena, current.?.id.?, depth);
    } else if (selection.mode == .global) {
        if (current) |p| try selected.put(arena, p.id orelse "", 0);
        for (try registry.projectIds(null)) |id| try selected.put(arena, id, 0);
    }
    var groups: std.ArrayList(retrieval.Group) = .empty;
    var skipped: std.ArrayList(Skipped) = .empty;
    var empty = request.budget == .recall;
    var failed: ?anyerror = null;
    var i: usize = 0;
    while (i < selected.count()) : (i += 1) {
        const id = selected.keys()[i];
        const here = current != null and mem.eql(u8, current.?.id orelse "", id);
        const project = if (here) current.? else registry.resolve(id) catch |err| {
            const reason: @FieldType(Skipped, "reason") = switch (err) {
                error.Ambiguous => .ambiguous,
                error.ProjectUnavailable => .unavailable,
                else => return err,
            };
            if (request.budget != .recall and err == error.ProjectUnavailable)
                diagnostic(.yellow, "Skipping unavailable project {s}.", .{id});
            try skipped.append(arena, .{ .project = id, .reason = reason });
            failed = err;
            continue;
        };
        defer if (!here) project.close();
        const remaining = selected.values()[i];
        if (remaining > 0) {
            for (try registry.projectIds(project)) |target| {
                const entry = try selected.getOrPut(arena, target);
                if (!entry.found_existing) entry.value_ptr.* = remaining - 1;
            }
        }
        var query = request;
        query.multi_project = request.budget != .recall and selected.count() > 1;
        const ranked = read(project, query, &empty) catch |err| {
            if (here or err == error.OutOfMemory) return err;
            if (request.budget != .recall) diagnostic(.yellow, "Skipping {s} ({s}): {t}", .{ id, project.path, err });
            try skipped.append(arena, .{ .project = id, .reason = .index_error });
            failed = err;
            continue;
        };
        try groups.append(arena, .{
            .project = .{ .id = project.id, .root = project.path, .local = here },
            .ranked = ranked,
        });
    }
    if (groups.items.len == 0) if (failed) |err| return err;
    return .{ .groups = groups.items, .skipped = skipped.items, .empty = empty };
}

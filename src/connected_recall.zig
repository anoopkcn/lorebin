const std = @import("std");
const mem = std.mem;
const Project = @import("Project.zig");
const Registry = @import("Registry.zig");
const ranking = @import("recall_rank.zig");
const query = @import("recall_query.zig");
const retrieval = @import("retrieval.zig");
const index = @import("index.zig");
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

const Result = struct { coverage: Coverage, empty_store: bool };

const Queue = std.PriorityQueue([]*Candidate, void, compare);

fn compare(_: void, a: []*Candidate, b: []*Candidate) std.math.Order {
    if (Candidate.recallOrder({}, a[0], b[0])) return .lt;
    if (Candidate.recallOrder({}, b[0], a[0])) return .gt;
    return .eq;
}

fn read(peer: Project, text: Str, limit: usize, budget: usize, empty: *bool) !retrieval.Ranked {
    const matches = try ranking.collect(peer, text, null, .{ .limit = limit, .connected = true }, budget);
    if (empty.*) empty.* = matches.order.len == 0 and (try index.list(peer, .{ .limit = 1 })).len == 0;
    return matches;
}

pub fn collect(project: Project, registry: Registry, text: Str, limit: usize, budget: usize, ranked: *retrieval.Ranked) !Result {
    const arena = project.arena;
    var searched: std.ArrayList(Str) = .empty;
    var skipped: std.ArrayList(Skipped) = .empty;
    var corrections: std.ArrayList(Correction) = .empty;
    var queue: Queue = .empty;
    var order: std.ArrayList(*Candidate) = .empty;
    var empty = ranked.order.len == 0;
    try searched.append(arena, project.id.?);
    const local = try arena.create(retrieval.Origin);
    local.* = .{ .id = project.id, .root = project.path, .local = true };
    for (ranked.order) |candidate| candidate.project = local;
    if (ranked.order.len != 0) {
        try order.append(arena, ranked.order[0]);
        if (ranked.order.len > 1) try queue.push(arena, ranked.order[1..]);
    }
    for (try registry.projectIds(project)) |id| {
        const peer = registry.resolve(id) catch |err| {
            const reason: @FieldType(Skipped, "reason") = switch (err) {
                error.Ambiguous => .ambiguous,
                error.ProjectUnavailable => .unavailable,
                else => return err,
            };
            try skipped.append(arena, .{ .project = id, .reason = reason });
            continue;
        };
        defer peer.close();
        const matches = read(peer, text, limit, budget, &empty) catch |err| {
            if (err == error.OutOfMemory) return err;
            try skipped.append(arena, .{ .project = id, .reason = .index_error });
            continue;
        };
        try searched.append(arena, id);
        if (matches.order.len == 0) continue;
        if (matches.correction) |fix| try corrections.append(arena, .{ .project = id, .spelling = fix });
        const source = try arena.create(retrieval.Origin);
        source.* = .{ .id = id, .root = peer.path, .local = false };
        for (matches.order) |candidate| candidate.project = source;
        try queue.push(arena, matches.order);
        ranked.omitted += matches.omitted;
    }
    while (queue.pop()) |items| {
        if (items.len > 1) try queue.push(arena, items[1..]);
        try order.append(arena, items[0]);
    }
    if (order.items.len > 1) try query.preferDistinctObservations(arena, order.items);
    ranked.order = order.items;
    return .{
        .empty_store = empty and skipped.items.len == 0 and (try index.list(project, .{ .limit = 1 })).len == 0,
        .coverage = .{
            .searched = searched.items,
            .skipped = skipped.items,
            .corrections = corrections.items,
            .deferred = ranked.omitted,
        },
    };
}

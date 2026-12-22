const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const metadata = @import("metadata.zig");
const graph = @import("graph.zig");
const Record = @import("Record.zig");
const Replacements = @import("Replacements.zig");
const List = @import("List.zig");
const retrieval = @import("retrieval.zig");
const Str = []const u8;

pub const Match = struct {
    record: Record.Summary,
    via: graph.Edge,
    superseded_by: []const Str,
    summary: ?Str,

    pub fn print(match: Match, arena: mem.Allocator, list: *List) !void {
        try list.record(match.record);
        try list.field("Via", try arena.print("{s} {s} {s}", .{ match.via.source, match.via.relation, match.via.target }));
        try list.replacements(match.superseded_by);
        if (match.summary) |text| try list.field("Summary", text);
    }
};

const max_matches = 3;
const max_seeds = 3;
const max_steps = 4;
const decay = 0.5;

fn rankWeight(position: usize) f64 {
    return 1 / @as(f64, @floatFromInt(position + 3));
}

const Found = struct { score: f64, strongest: f64, via: graph.Edge };

fn spread(arena: mem.Allocator, edges: *sql.sqlite3_stmt, seed: Str, weight: f64, found: *std.StringArrayHashMapUnmanaged(Found)) !void {
    const Reached = struct { share: f64, via: ?graph.Edge };
    var reached: std.StringArrayHashMapUnmanaged(Reached) = .empty;
    try reached.put(arena, seed, .{ .share = weight, .via = null });
    var i: usize = 0;
    while (i < reached.count()) : (i += 1) {
        const share = reached.values()[i].share * decay;
        if (share < weight * std.math.pow(f64, decay, max_steps)) break;
        const id = reached.keys()[i];
        try sqlite.check(sql.sqlite3_reset(edges));
        try sqlite.bind(edges, 1, id);
        while (try sqlite.step(edges)) {
            const kind = std.meta.stringToEnum(Record.Relation, try sqlite.column(edges, 1)) orelse return error.CorruptIndex;
            if (kind == .SOURCE or kind == .ORIGIN or kind == .@"DERIVED-FROM") continue;
            const outgoing = sql.sqlite3_column_int(edges, 4) != 0;
            const next = try sqlite.copyColumn(arena, edges, if (outgoing) 2 else 0);
            if (reached.contains(next)) continue;
            try reached.put(arena, next, .{ .share = share, .via = .{
                .source = if (outgoing) id else next,
                .relation = kind.verb(),
                .target = if (outgoing) next else id,
            } });
        }
    }
    for (reached.keys()[1..], reached.values()[1..]) |id, item| {
        const entry = try found.getOrPutValue(arena, id, .{ .score = 0, .strongest = 0, .via = item.via.? });
        entry.value_ptr.score += item.share;
        if (item.share > entry.value_ptr.strongest) {
            entry.value_ptr.strongest = item.share;
            entry.value_ptr.via = item.via.?;
        }
    }
}

pub fn find(db: *sql.sqlite3, arena: mem.Allocator, ranked: retrieval.Ranked, limit: usize) ![]const Match {
    const shown = ranked.order[0..@min(ranked.order.len, limit)];
    const edges = try sqlite.prepare(db, graph.neighbor_query);
    defer _ = sql.sqlite3_finalize(edges);
    var found: std.StringArrayHashMapUnmanaged(Found) = .empty;
    for (shown[0..@min(shown.len, max_seeds)], 0..) |candidate, i| try spread(arena, edges, candidate.id, rankWeight(i), &found);
    for (shown) |candidate| _ = found.orderedRemove(candidate.id);
    for (ranked.order, 0..) |candidate, i| if (found.getPtr(candidate.id)) |item| {
        item.score += rankWeight(i);
    };
    for (ranked.deferred, ranked.order.len..) |candidate, i| if (found.getPtr(candidate.id)) |item| {
        item.score += rankWeight(i);
    };
    if (found.count() == 0) return &.{};
    const history = try Replacements.read(db, arena);
    const Order = struct {
        items: []const Found,
        pub fn lessThan(order: @This(), a: usize, b: usize) bool {
            return order.items[a].score > order.items[b].score;
        }
    };
    found.sort(Order{ .items = found.values() });
    const lookup = try sqlite.prepare(db, "SELECT doc FROM records WHERE id = ?");
    defer _ = sql.sqlite3_finalize(lookup);
    const rows = try metadata.Rows.init(db, metadata.selects);
    defer rows.deinit();
    const matches = try arena.alloc(Match, @min(found.count(), max_matches));
    for (matches, found.keys()[0..matches.len], found.values()[0..matches.len]) |*match, id, item| {
        try sqlite.check(sql.sqlite3_reset(lookup));
        try sqlite.bind(lookup, 1, id);
        if (!try sqlite.step(lookup)) return error.CorruptIndex;
        const record = try rows.read(arena, sql.sqlite3_column_int64(lookup, 0), false);
        var intro = record.sections[0].paragraphs();
        match.* = .{ .record = history.annotate(record.summary), .via = item.via, .superseded_by = history.forId(id), .summary = intro.next() };
    }
    return matches;
}

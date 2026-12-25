const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const sync = @import("sync.zig");
const metadata = @import("metadata.zig");
const Project = @import("../storage/Project.zig");
const Catalog = @import("../storage/Catalog.zig");
const Record = @import("../model/Record.zig");
const Replacements = @import("../engine/Replacements.zig");
const ReplacementRows = @import("ReplacementRows.zig");
const Str = []const u8;

pub const View = enum { direct, trace };
pub const Follow = enum { reasons, effects };

pub const Edge = struct {
    source: Str,
    relation: Str,
    target: Str,
    properties: Record.LinkProperties = .{},

    pub fn jsonStringify(edge: Edge, writer: *std.json.Stringify) !void {
        if (edge.properties.hasFlags() or edge.properties.revision != null) {
            try writer.write(.{ .source = edge.source, .relation = edge.relation, .target = edge.target, .properties = edge.properties });
        } else try writer.write(.{ .source = edge.source, .relation = edge.relation, .target = edge.target });
    }

    pub fn describe(edge: Edge, arena: mem.Allocator) !Str {
        const target = try edge.properties.describe(arena, edge.target);
        return arena.print("{s} {s} {s}", .{ edge.source, edge.relation, target });
    }
};

const Step = struct {
    depth: usize,
    via: ?Edge = null,
};

const Queue = struct {
    const Fallback = struct { id: Str, step: Step };

    arena: mem.Allocator,
    query: Query,
    found: std.StringArrayHashMapUnmanaged(Step) = .empty,
    fallbacks: std.ArrayList(Fallback) = .empty,
    has_specific: bool = false,

    fn expand(queue: *Queue, store: anytype, id: Str, depth: usize) !void {
        const first = queue.fallbacks.items.len;
        queue.has_specific = false;
        try store.expand(queue, id, depth);
        if (queue.has_specific) queue.fallbacks.shrinkRetainingCapacity(first);
    }

    fn add(queue: *Queue, id: Str, next: Str, link: Record.Link, outgoing: bool, depth: usize) !void {
        const fallback = (link.kind == .SOURCE and queue.query.relation == null) or queue.query.assessmentContext(link.kind, outgoing);
        if (!fallback) queue.has_specific = true;
        if (fallback and queue.has_specific) return;
        if (queue.found.contains(next)) return;
        const neighbor = try queue.arena.dupe(u8, next);
        const via = Edge{ .source = if (outgoing) id else neighbor, .relation = link.kind.verb(), .target = if (outgoing) neighbor else id, .properties = link.properties };
        const step = Step{ .depth = depth, .via = via };
        if (fallback) return queue.fallbacks.append(queue.arena, .{ .id = neighbor, .step = step });
        try queue.found.put(queue.arena, neighbor, step);
    }
};

pub const neighbor_query =
    \\SELECT r.id, l.kind, l.target, l.position, 1, l.supersedes, l.contradicts, l.is_constraint, l.revision FROM records r JOIN links l USING(doc)
    \\JOIN records t ON t.id = l.target WHERE r.id = ?1 AND (l.revision IS NULL OR l.revision = CASE WHEN l.kind='SUPPORTS' THEN t.statement ELSE t.revision END)
    \\UNION ALL
    \\SELECT r.id, l.kind, l.target, l.position, 0, l.supersedes, l.contradicts, l.is_constraint, l.revision FROM links l JOIN records r USING(doc)
    \\JOIN records t ON t.id = l.target WHERE l.target = ?1 AND (l.revision IS NULL OR l.revision = CASE WHEN l.kind='SUPPORTS' THEN t.statement ELSE t.revision END) ORDER BY 1, 4
;

pub fn readEdge(arena: mem.Allocator, edges: *sql.sqlite3_stmt) !Record.Link {
    return .{
        .kind = std.meta.stringToEnum(Record.LinkField, try sqlite.column(edges, 1)) orelse return error.CorruptIndex,
        .target = try sqlite.column(edges, 2),
        .properties = try metadata.readLinkProperties(arena, edges, 5),
        .line = 0,
    };
}

const Indexed = struct {
    edges: *sql.sqlite3_stmt,
    lookup: *sql.sqlite3_stmt,
    rows: metadata.Rows,

    fn expand(store: Indexed, queue: *Queue, id: Str, level: usize) !void {
        try sqlite.check(sql.sqlite3_reset(store.edges));
        try sqlite.bind(store.edges, 1, id);
        while (try sqlite.step(store.edges)) {
            const outgoing = sql.sqlite3_column_int(store.edges, 4) != 0;
            const link = try readEdge(queue.arena, store.edges);
            if (!queue.query.follows(link, outgoing)) continue;
            const next = if (outgoing) link.target else try sqlite.column(store.edges, 0);
            try queue.add(id, next, link, outgoing, level);
        }
    }

    fn read(store: Indexed, arena: mem.Allocator, id: Str) !*const Record {
        try sqlite.check(sql.sqlite3_reset(store.lookup));
        try sqlite.bind(store.lookup, 1, id);
        if (!try sqlite.step(store.lookup)) return error.MissingRecord;
        const record = try arena.create(Record);
        record.* = try store.rows.readGraph(arena, sql.sqlite3_column_int64(store.lookup, 0));
        return record;
    }
};

const InMemory = struct {
    const Neighbor = struct { id: Str, link: Record.Link, outgoing: bool };
    catalog: Catalog,
    edges: std.StringHashMapUnmanaged(std.ArrayList(Neighbor)) = .empty,

    fn expand(store: InMemory, queue: *Queue, id: Str, level: usize) !void {
        const neighbors = store.edges.get(id) orelse return;
        for (neighbors.items) |next| try queue.add(id, next.id, next.link, next.outgoing, level);
    }

    fn read(store: InMemory, _: mem.Allocator, id: Str) !*const Record {
        return store.catalog.records.get(id) orelse error.MissingRecord;
    }
};

pub const Result = struct {
    matches: []const Match,
    omitted: usize,
    history: Replacements,
};

pub const Match = struct {
    record: *const Record,
    depth: usize,
    via: ?Edge,
};

pub const Query = struct {
    id: Str,
    view: View,
    follow: ?Follow,
    relation: ?Record.LinkField,
    depth: usize,
    limit: usize,

    fn assessmentContext(trace: Query, kind: Record.LinkField, outgoing: bool) bool {
        return trace.relation == null and trace.follow == .effects and !outgoing and kind == .ASSESSES;
    }

    fn follows(trace: Query, link: Record.Link, outgoing: bool) bool {
        if (trace.relation) |only| if (link.kind != only) return false;
        const direction = trace.follow orelse return trace.relation != null or link.kind.typed() != null;
        if (trace.relation == null and link.kind == .ORIGIN) return false;
        if (link.properties.contradicts or trace.assessmentContext(link.kind, outgoing)) return true;
        const forward: Follow = if (link.properties.supersedes) .reasons else switch (link.kind) {
            .REQUIRES, .EXTENDS, .ASSUMES, .IMPLEMENTS, .TESTS, .REVISITS => .reasons,
            .SOURCE, .ORIGIN, .@"BASED-ON", .@"DERIVED-FROM" => .reasons,
            .SUPPORTS, .INFORMS, .PRODUCES, .MANDATES, .GOVERNS, .GUIDES, .EXPLAINS, .ASSESSES, .PROMPTS, .QUALIFIES => .effects,
        };
        return if (outgoing) direction == forward else direction != forward;
    }

    fn walk(trace: Query, arena: mem.Allocator, store: anytype, history: Replacements) !Result {
        var queue: Queue = .{ .arena = arena, .query = trace };
        const found = &queue.found;
        try found.put(arena, trace.id, .{ .depth = 0 });
        var i: usize = 0;
        while (i < found.count()) : (i += 1) {
            const depth = found.values()[i].depth;
            if (depth >= trace.depth) break;
            try queue.expand(store, found.keys()[i], depth + 1);
        }
        for (queue.fallbacks.items) |fallback| _ = try found.getOrPutValue(arena, fallback.id, fallback.step);
        const skip = @intFromBool(trace.view == .direct);
        const matches = try arena.alloc(Match, @min(trace.limit, found.count() - skip));
        for (matches, skip..) |*match, j| {
            const step = found.values()[j];
            match.* = .{
                .record = try store.read(arena, found.keys()[j]),
                .depth = step.depth,
                .via = step.via,
            };
        }
        return .{ .matches = matches, .omitted = found.count() - skip - matches.len, .history = history };
    }

    fn indexed(db: *sql.sqlite3, arena: mem.Allocator, trace: Query) !Result {
        const edges = try sqlite.prepare(db, neighbor_query);
        defer _ = sql.sqlite3_finalize(edges);
        const lookup = try sqlite.prepare(db, "SELECT doc FROM records WHERE id = ?");
        defer _ = sql.sqlite3_finalize(lookup);
        const rows = try metadata.Rows.init(db, metadata.selects);
        defer rows.deinit();
        const store = Indexed{ .edges = edges, .lookup = lookup, .rows = rows };
        return trace.walk(arena, store, try ReplacementRows.read(db, arena));
    }

    pub fn load(trace: Query, project: Project) !Result {
        const arena = project.arena;
        return sync.query(Result, project, indexed, .{ arena, trace }) catch |err| {
            if (!sync.canFallback(err)) return err;
            const catalog = try Catalog.load(project);
            var store = InMemory{ .catalog = catalog };
            for (catalog.records.values()) |record| {
                for (record.links) |link| {
                    const linked = catalog.records.get(link.target) orelse continue;
                    if (!link.matchesVersion(linked.summary.revision, linked.statement.bytes)) continue;
                    for ([_]bool{ true, false }) |outgoing| {
                        if (!trace.follows(link, outgoing)) continue;
                        const start, const end = if (outgoing) .{ record.summary.id, link.target } else .{ link.target, record.summary.id };
                        const list = try store.edges.getOrPutValue(arena, start, .empty);
                        try list.value_ptr.append(arena, .{ .id = end, .link = link, .outgoing = outgoing });
                    }
                }
            }
            return trace.walk(arena, store, try Replacements.fromRecords(arena, catalog.records));
        };
    }
};

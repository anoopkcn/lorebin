const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const Record = @import("../model/Record.zig");
const Project = @import("../storage/Project.zig");
const Query = @import("ContextQuery.zig");
const index = @import("Index.zig");
const graph = @import("graph.zig");
const linked = @import("linked.zig");
const metadata = @import("metadata.zig");
const ranking = @import("ranking.zig");
const retrieval = @import("retrieval.zig");
const recall_query = @import("recall_query.zig");
const Str = []const u8;

pub const Lead = struct {
    record: Record.Summary,
    seed: Str,
    terms: []const Str,
    passage: ?retrieval.Passage,
};

const Hit = struct {
    lead: Lead,
    score: f64,
};

const Order = struct {
    items: []const Hit,

    pub fn lessThan(order: Order, left: usize, right: usize) bool {
        const a = order.items[left];
        const b = order.items[right];
        if (a.score != b.score) return a.score > b.score;
        return mem.lessThan(u8, a.lead.record.id, b.lead.record.id);
    }
};

const pool: usize = 10;

fn seedQuery(arena: mem.Allocator, seed: *const retrieval.Candidate, bytes: usize) !Query {
    const passage = try ranking.selectPassage(arena, seed, bytes, null) orelse return .{ .arena = arena };
    return textQuery(arena, &.{ seed.source.loaded.summary.title, passage.text });
}

fn textQuery(arena: mem.Allocator, texts: []const Str) !Query {
    var query: Query = .{ .arena = arena };
    for (texts) |text| {
        var words = mem.tokenizeAny(u8, text, " \t\r\n.,;:!?(){}[]'\"\x60/\\-_+=@#$%&*<>|~^");
        next: while (words.next()) |word| {
            if (word.len < 3 or word.len > 64 or Project.isId(word) or Query.common(word) or recall_query.isFiller(word)) continue;
            for (query.terms.items) |term| if (std.ascii.eqlIgnoreCase(term.raw, word)) continue :next;
            try query.terms.append(arena, .{ .raw = word });
            if (query.terms.items.len == 64) return query;
        }
    }
    return query;
}

fn match(arena: mem.Allocator, scorer: *Query.Scorer, seed: Str, record: *const Record) !?Lead {
    var candidate = retrieval.Candidate.loaded(record);
    candidate.locations = (try scorer.score(record.*)).locations;
    const passage = try ranking.selectPassage(arena, &candidate, std.math.maxInt(usize), null);
    const body = if (passage) |p| candidate.locations.wordsIn(p.text).mask else 0;
    var mask = candidate.locations.wordsIn(record.summary.title).mask | body;
    var stems: [5]Str = undefined;
    var words: [stems.len]Str = undefined;
    var count: usize = 0;
    while (mask != 0 and count < stems.len) : (mask &= mask - 1) {
        const term = scorer.query.terms.items[@ctz(mask)];
        const stem = term.stem orelse term.raw;
        if (index.contains(stems[0..count], stem)) continue;
        stems[count] = stem;
        words[count] = term.raw;
        count += 1;
    }
    if (count < 2) return null;
    return .{ .record = record.summary, .seed = seed, .terms = try arena.dupe(Str, words[0..count]), .passage = if (body != 0) passage else null };
}

fn weight(position: usize) f64 {
    return 1 / @as(f64, @floatFromInt(position + 1));
}

pub fn restore(db: *sql.sqlite3, arena: mem.Allocator, seed: *const retrieval.Candidate, bytes: usize, record: *const Record) !Lead {
    const query = try seedQuery(arena, seed, bytes);
    var scorer = try Query.Scorer.init(query, try index.ftsApi(db));
    defer scorer.deinit();
    return try match(arena, &scorer, seed.id, record) orelse error.CorruptIndex;
}

const Seed = struct { id: Str, query: Query };

const TraceFilter = struct {
    question: *Query.Scorer,
    follow: graph.Follow,

    fn relevance(filter: TraceFilter, record: Record, lead: Lead) !f64 {
        const words = (try filter.question.score(record)).locations;
        const title = words.wordsIn(record.summary.title).mask;
        const needs_strong_title = switch (filter.follow) {
            .reasons => record.summary.type == .task,
            .effects => record.summary.type == .note,
        };
        if (needs_strong_title and @popCount(title) < 3) return 0;
        const body = if (lead.passage) |p| words.wordsIn(p.text).mask else 0;
        const overlap = @popCount(title | body);
        if (title == 0 and overlap < 2) return 0;
        return @floatFromInt(overlap);
    }
};

const Search = struct {
    seeds: std.ArrayList(Seed) = .empty,
    exclude: std.StringHashMapUnmanaged(void) = .empty,
    order: []const *retrieval.Candidate = &.{},
    trace: ?TraceFilter = null,
    slots: usize,
};

pub fn forTrace(project: Project, result: graph.Result, question: Str, follow: graph.Follow, limit: usize, brief: bool) ![]const Lead {
    if (result.matches.len == 0 or result.matches.len >= limit or result.omitted != 0) return &.{};
    const query = try textQuery(project.arena, &.{question});
    if (query.terms.items.len == 0) return &.{};
    const slots = @min(linked.max_matches, limit - result.matches.len);
    return @import("sync.zig").query([]const Lead, project, traceIndexed, .{ query, result.matches, follow, slots, brief });
}

fn traceIndexed(db: *sql.sqlite3, question: Query, nodes: []const graph.Node, follow: graph.Follow, slots: usize, brief: bool) ![]const Lead {
    const arena = question.arena;
    var scorer = try Query.Scorer.init(question, try index.ftsApi(db));
    defer scorer.deinit();
    var search: Search = .{ .slots = slots, .trace = .{ .question = &scorer, .follow = follow } };
    for (nodes) |node| {
        try search.exclude.put(arena, node.record.id, {});
        if (search.seeds.items.len == linked.max_seeds or node.record.disposition != null) continue;
        const query = try textQuery(arena, &.{ node.record.title, node.summary orelse "", node.content.evidence orelse "" });
        if (query.terms.items.len >= 2) try search.seeds.append(arena, .{ .id = node.record.id, .query = query });
    }
    const leads = try collect(db, arena, search);
    for (leads) |*lead| {
        if (brief or (lead.passage != null and lead.passage.?.text.len > 640)) lead.passage = null;
    }
    return leads;
}

pub fn find(db: *sql.sqlite3, arena: mem.Allocator, ranked: retrieval.Ranked, budget: retrieval.RecallBudget) ![]const Lead {
    const slots = linked.max_matches - ranked.linked.len;
    const shown = ranked.order[0..@min(ranked.order.len, budget.limit)];
    if (slots == 0 or shown.len == 0) return &.{};
    var input: Search = .{ .slots = slots, .order = ranked.order };
    for (shown) |item| try input.exclude.put(arena, item.id, {});
    for (ranked.linked) |item| try input.exclude.put(arena, item.record.id, {});
    for (shown[0..@min(shown.len, linked.max_seeds)]) |seed| {
        if (seed.source.loaded.summary.disposition != null) continue;
        const query = try seedQuery(arena, seed, budget.max_bytes);
        if (query.terms.items.len >= 2) try input.seeds.append(arena, .{ .id = seed.id, .query = query });
    }
    return collect(db, arena, input);
}

fn collect(db: *sql.sqlite3, arena: mem.Allocator, input: Search) ![]Lead {
    const search = try sqlite.prepare(db,
        \\SELECT r.doc, r.id, r.status FROM docs CROSS JOIN records r ON r.doc = docs.rowid
        \\WHERE docs MATCH ? AND r.disposition IS NULL ORDER BY bm25(docs), r.id LIMIT ?
    );
    defer _ = sql.sqlite3_finalize(search);
    const history = try @import("ReplacementRows.zig").read(db, arena);
    const rows = try metadata.Rows.init(db, metadata.selects);
    defer rows.deinit();
    var hits: std.StringArrayHashMapUnmanaged(Hit) = .empty;
    for (input.seeds.items) |seed| {
        if (!history.isLatest(seed.id)) continue;
        const query = seed.query;
        try sqlite.check(sql.sqlite3_reset(search));
        try sqlite.bindAll(search, .{ try query.expression(), pool });
        var scorer = try Query.Scorer.init(query, try index.ftsApi(db));
        defer scorer.deinit();
        var position: usize = 0;
        while (try sqlite.step(search)) : (position += 1) {
            const id = try sqlite.column(search, 1);
            if (input.exclude.contains(id)) continue;
            if (!history.isLatest(id) or Record.isUnapproved(try sqlite.optionalColumn(search, 2))) continue;
            const record = try rows.readSearchable(arena, sql.sqlite3_column_int64(search, 0), false);
            var lead = try match(arena, &scorer, seed.id, &record) orelse continue;
            const relevance = if (input.trace) |trace| try trace.relevance(record, lead) else 1;
            if (relevance == 0) continue;
            lead.record = history.annotate(lead.record);
            const entry = try hits.getOrPutValue(arena, lead.record.id, .{ .lead = lead, .score = 0 });
            if (lead.terms.len > entry.value_ptr.lead.terms.len) entry.value_ptr.lead = lead;
            entry.value_ptr.score += weight(position) * relevance;
        }
    }
    for (input.order[0..@min(input.order.len, pool)], 0..) |item, i| {
        if (hits.getPtr(item.id)) |hit| hit.score += weight(i);
    }
    hits.sort(Order{ .items = hits.values() });
    const leads = try arena.alloc(Lead, @min(input.slots, hits.count()));
    for (leads, hits.values()[0..leads.len]) |*lead, hit| lead.* = hit.lead;
    return leads;
}

const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const Record = @import("../model/Record.zig");
const Project = @import("../storage/Project.zig");
const index = @import("Index.zig");
const sync = @import("sync.zig");
const graph = @import("graph.zig");
const retrieval = @import("retrieval.zig");
const recall_query = retrieval.recall_query;
const Query = @import("ContextQuery.zig");
const Locations = Query.Locations;
const verification = @import("../storage/evidence.zig");
const Str = []const u8;
const Passage = retrieval.Passage;

fn headingWeight(name: Str) usize {
    for ([_]Str{ "Rule", "Findings", "Note", "Resolution", "Cause" }) |key| {
        if (std.ascii.eqlIgnoreCase(key, name)) return 3;
    }
    if (std.ascii.eqlIgnoreCase(name, "Attempts") or std.ascii.eqlIgnoreCase(name, "Progress")) return 2;
    return if (name.len == 0) 1 else 0;
}

pub const context_headings = [_]Str{ "Applicability", "Recheck", "Next step", "Evidence", "Why", "Rationale" };

fn workStage(name: Str) enum { attempt, resolution, other } {
    if (std.ascii.eqlIgnoreCase(name, "Resolution")) return .resolution;
    if (name.len == 0 or std.ascii.eqlIgnoreCase(name, "Attempts") or std.ascii.eqlIgnoreCase(name, "Progress")) return .attempt;
    return .other;
}

pub fn selectPassage(arena: mem.Allocator, candidate: *const retrieval.Candidate, budget: usize, previous: ?Passage) !?Passage {
    const record = candidate.source.loaded;
    const stage = if (previous != null and record.taskHasStatus("CLOSED")) workStage(Record.headingName(previous.?.heading)) else .other;
    const covered: ?Locations.Span = if (previous) |p| .{ .heading = p.heading, .text = p.text } else null;
    var primary: ?Passage = null;
    var best: usize = 0;
    var has_body = false;
    for (record.sections) |section| {
        if (mem.startsWith(u8, section.heading, verification.heading_prefix)) continue;
        const name = section.baseHeading();
        const extra = for (context_headings) |heading| {
            if (std.ascii.eqlIgnoreCase(name, heading)) break true;
        } else false;
        if (extra) continue;
        const other_stage = switch (stage) {
            .attempt => workStage(name) == .resolution,
            .resolution => workStage(name) == .attempt,
            .other => false,
        };
        const heading = if (previous == null) section.heading else "";
        var paragraphs = section.paragraphs();
        while (paragraphs.next()) |text| {
            has_body = true;
            if (section.heading.len + text.len > budget) continue;
            if (previous) |first| if (mem.eql(u8, text, first.text)) continue;
            const coverage = candidate.locations.coverage(heading, text, if (other_stage) null else covered);
            if (previous != null and coverage.words == 0) continue;
            const weight: usize = switch (coverage.priority()) {
                .word => 4 + 4 * coverage.words + 8 * coverage.focused,
                .part => 4,
                .other => 0,
            };
            const score = weight + headingWeight(name);
            if (primary != null and score <= best) continue;
            primary = try .fromRecord(arena, record, section.heading, text);
            best = score;
        }
    }
    if (!has_body and previous == null and record.summary.title.len <= budget)
        return try Passage.fromRecord(arena, record, "", record.summary.title);
    return primary;
}

pub const linked = struct {
    pub const Match = retrieval.LinkedMatch;
    pub const max_matches = 3;
    pub const max_seeds = 3;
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
                const link = try graph.readEdge(arena, edges);
                const kind = link.kind;
                if (kind == .SOURCE or kind == .ORIGIN or kind == .@"DERIVED-FROM") continue;
                const outgoing = sql.sqlite3_column_int(edges, 4) != 0;
                const next = try sqlite.copyColumn(arena, edges, if (outgoing) 2 else 0);
                if (reached.contains(next)) continue;
                try reached.put(arena, next, .{ .share = share, .via = .{
                    .source = if (outgoing) id else next,
                    .relation = kind.verb(),
                    .properties = link.properties,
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
        return findIn(db, arena, ranked, limit, null);
    }

    fn findIn(db: *sql.sqlite3, arena: mem.Allocator, ranked: retrieval.Ranked, limit: usize, view: ?*sync.Read) ![]const Match {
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
        const history = if (view) |v| try v.history(db) else try sync.ReplacementRows.read(db, arena);
        const Order = struct {
            items: []const Found,
            pub fn lessThan(order: @This(), a: usize, b: usize) bool {
                return order.items[a].score > order.items[b].score;
            }
        };
        found.sort(Order{ .items = found.values() });
        const lookup = try sqlite.prepare(db, "SELECT doc FROM records WHERE id = ?");
        defer _ = sql.sqlite3_finalize(lookup);
        const rows = try sync.metadata.Reader.init(db);
        defer rows.deinit();
        const matches = try arena.alloc(Match, @min(found.count(), max_matches));
        for (matches, found.keys()[0..matches.len], found.values()[0..matches.len]) |*match, id, item| {
            const record = try rows.readSearchable(arena, try sync.metadata.lookupDoc(lookup, id), false);
            var intro = record.sections[0].paragraphs();
            match.* = .{ .record = history.annotate(record.summary), .via = item.via, .superseded_by = history.forId(id), .summary = intro.next() };
        }
        return matches;
    }
};

pub const leads = struct {
    pub const Lead = retrieval.Lead;

    const LeadHit = struct {
        lead: Lead,
        score: f64,
    };

    const Order = struct {
        items: []const LeadHit,

        pub fn lessThan(order: Order, left: usize, right: usize) bool {
            const a = order.items[left];
            const b = order.items[right];
            if (a.score != b.score) return a.score > b.score;
            return mem.lessThan(u8, a.lead.record.id, b.lead.record.id);
        }
    };

    const pool: usize = 10;

    fn seedQuery(arena: mem.Allocator, seed: *const retrieval.Candidate, bytes: usize) !Query {
        const passage = try selectPassage(arena, seed, bytes, null) orelse return .{ .arena = arena };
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
        const passage = try selectPassage(arena, &candidate, std.math.maxInt(usize), null);
        const body = if (passage) |p| candidate.locations.wordsIn(p.text).mask else 0;
        var mask = candidate.locations.wordsIn(record.summary.title).mask | body;
        var stems: [5]Str = undefined;
        var words: [stems.len]Str = undefined;
        var count: usize = 0;
        while (mask != 0 and count < stems.len) : (mask &= mask - 1) {
            const term = scorer.query.terms.items[@ctz(mask)];
            const stem = term.stem orelse term.raw;
            if (Record.contains(stems[0..count], stem)) continue;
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
        var scorer = try Query.Scorer.init(query, try Query.ftsApi(db));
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
        return sync.query([]const Lead, project, traceIndexed, .{ query, result.matches, follow, slots, brief });
    }

    fn traceIndexed(db: *sql.sqlite3, question: Query, nodes: []const graph.Node, follow: graph.Follow, slots: usize, brief: bool) ![]const Lead {
        const arena = question.arena;
        var scorer = try Query.Scorer.init(question, try Query.ftsApi(db));
        defer scorer.deinit();
        var search: Search = .{ .slots = slots, .trace = .{ .question = &scorer, .follow = follow } };
        for (nodes) |node| {
            try search.exclude.put(arena, node.record.id, {});
            if (search.seeds.items.len == linked.max_seeds or node.record.disposition != null) continue;
            const query = try textQuery(arena, &.{ node.record.title, node.summary orelse "", node.content.evidence orelse "" });
            if (query.terms.items.len >= 2) try search.seeds.append(arena, .{ .id = node.record.id, .query = query });
        }
        const items = try collectLeads(db, arena, search);
        for (items) |*lead| {
            if (brief or (lead.passage != null and lead.passage.?.text.len > 640)) lead.passage = null;
        }
        return items;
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
        return collectLeads(db, arena, input);
    }

    fn collectLeads(db: *sql.sqlite3, arena: mem.Allocator, input: Search) ![]Lead {
        const search = try sqlite.prepare(db,
            \\SELECT r.doc, r.id, r.status FROM docs CROSS JOIN records r ON r.doc = docs.rowid
            \\WHERE docs MATCH ? AND r.disposition IS NULL ORDER BY bm25(docs), r.id LIMIT ?
        );
        defer _ = sql.sqlite3_finalize(search);
        const history = try sync.ReplacementRows.read(db, arena);
        const rows = try sync.metadata.Reader.init(db);
        defer rows.deinit();
        var hits: std.StringArrayHashMapUnmanaged(LeadHit) = .empty;
        for (input.seeds.items) |seed| {
            if (!history.isLatest(seed.id)) continue;
            const query = seed.query;
            try sqlite.check(sql.sqlite3_reset(search));
            try sqlite.bindAll(search, .{ try query.expression(), pool });
            var scorer = try Query.Scorer.init(query, try Query.ftsApi(db));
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
        const result = try arena.alloc(Lead, @min(input.slots, hits.count()));
        for (result, hits.values()[0..result.len]) |*lead, hit| lead.* = hit.lead;
        return result;
    }
};

const Cache = struct {
    const Hash = std.crypto.hash.Blake3;
    const Digest = [32]u8;
    const max_bytes = 8192;
    const max_shown = 16;
    const min_omitted = 1024;

    const Entry = struct {
        id: Str,
        focus: u64,
        overlap: f64,
        missing_pair: bool,
        missing_focus: bool,
    };

    const LeadRef = struct { id: Str, seed: Str };

    const Plan = struct {
        matches: []const Entry,
        omitted: usize,
        unmatched: []const usize,
        leads: []const LeadRef,
    };

    project: Project,
    db: *sql.sqlite3,
    text: Str,
    budget: retrieval.RecallBudget,
    key: Digest,
    name: Str,

    fn init(db: *sql.sqlite3, project: Project, request: index.Query) !?Cache {
        const budget = request.budget.recall;
        if (!budget.reuse_ranking or budget.connected or budget.limit > max_shown or
            request.multi_project or request.max_hits != null or
            request.kind != null or request.tag != null or request.status != null) return null;
        const generation = try sqlite.prepare(db, "SELECT hex(token) FROM generation WHERE EXISTS(SELECT 1 FROM records WHERE doc > ?)");
        defer _ = sql.sqlite3_finalize(generation);
        try sqlite.check(sql.sqlite3_bind_int64(generation, 1, min_omitted));
        if (!try sqlite.step(generation)) return null;
        var hash = Hash.init(.{});
        hash.update("recall-3");
        hash.update(try sqlite.column(generation, 0));
        hash.update(mem.asBytes(&budget.limit));
        hash.update(mem.asBytes(&budget.max_bytes));
        hash.update(mem.asBytes(&budget.expand));
        hash.update(request.text.?);
        var key: Digest = undefined;
        hash.final(&key);
        return .{
            .project = project,
            .db = db,
            .text = request.text.?,
            .budget = budget,
            .key = key,
            .name = try project.arena.print("recall-{x}", .{key[0] % 64}),
        };
    }

    fn checksum(cache: Cache, body: Str) Digest {
        var hash = Hash.init(.{});
        hash.update(&cache.key);
        hash.update(body);
        var bytes: Digest = undefined;
        hash.final(&bytes);
        return bytes;
    }

    fn save(cache: Cache, ranked: retrieval.Ranked) !void {
        const p = cache.project;
        if (p.readOnly() or ranked.omitted < min_omitted or ranked.correction != null or ranked.linked.len != 0) return;
        const n = @min(ranked.order.len, cache.budget.limit);
        if (n == 0) return;
        var entries: [max_shown]Entry = undefined;
        for (entries[0..n], ranked.order[0..n]) |*entry, candidate| {
            if (!candidate.matched_text or candidate.conflicts_with != null or candidate.superseded_by.len != 0) return;
            entry.* = .{
                .id = candidate.id,
                .focus = candidate.locations.focus,
                .overlap = candidate.overlap,
                .missing_pair = candidate.missing_pair,
                .missing_focus = candidate.missing_focus,
            };
        }
        const refs = try p.arena.alloc(LeadRef, ranked.leads.len);
        for (refs, ranked.leads) |*item, lead| {
            if (lead.record.conflicts_with != null) return;
            item.* = .{ .id = lead.record.id, .seed = lead.seed };
        }
        const unmatched = try p.arena.alloc(usize, ranked.unmatched.len);
        if (unmatched.len > 0) {
            const query = try Query.parse(p.arena, cache.text);
            for (unmatched, ranked.unmatched) |*i, word| {
                for (query.terms.items, 0..) |term, j| {
                    if (mem.eql(u8, word, term.raw)) {
                        i.* = j;
                        break;
                    }
                } else return;
            }
        }
        const plan = Plan{
            .matches = entries[0..n],
            .omitted = ranked.omitted + ranked.order.len - n,
            .unmatched = unmatched,
            .leads = refs,
        };
        const body = try std.json.Stringify.valueAlloc(p.arena, plan, .{});
        const bytes = try mem.concat(p.arena, u8, &.{ &cache.checksum(body), body });
        if (bytes.len > max_bytes) return;
        const dir = try p.meta.openDir(p.io, "cache", .{ .follow_symlinks = false });
        defer dir.close(p.io);
        try Project.writeAtomic(p.io, dir, cache.name, bytes, if (@hasDecl(std.Io.File.Permissions, "fromMode")) .fromMode(0o600) else .default_file);
    }

    fn record(cache: Cache, rows: sync.metadata.Reader, stmt: *sql.sqlite3_stmt, id: Str) !*const Record {
        const r = try cache.project.arena.create(Record);
        r.* = try rows.read(cache.project.arena, try sync.metadata.lookupDoc(stmt, id), true);
        if (Record.isUnapproved(r.summary.status)) return error.CorruptIndex;
        return r;
    }

    fn load(cache: Cache) !?retrieval.Ranked {
        const p = cache.project;
        const dir = try p.meta.openDir(p.io, "cache", .{ .follow_symlinks = false });
        defer dir.close(p.io);
        const stat = try dir.statFile(p.io, cache.name, .{ .follow_symlinks = false });
        const offset = @sizeOf(Digest);
        if (stat.kind != .file or stat.size <= offset or stat.size > max_bytes) return null;
        const file = try dir.openFile(p.io, cache.name, .{ .follow_symlinks = false });
        defer file.close(p.io);
        var buf: [max_bytes]u8 = undefined;
        const len = try file.readPositionalAll(p.io, &buf, 0);
        if (len != stat.size) return null;
        const body = buf[offset..len];
        if (!mem.eql(u8, buf[0..offset], &cache.checksum(body))) return null;
        const arena = p.arena;
        const plan = try std.json.parseFromSliceLeaky(Plan, arena, body, .{ .allocate = .alloc_always });
        if (plan.matches.len == 0 or plan.matches.len > cache.budget.limit or plan.leads.len > linked.max_matches or
            plan.omitted > std.math.maxInt(usize) - plan.matches.len) return null;
        const query = try Query.parse(arena, cache.text);
        var scorer = try Query.Scorer.init(query, try Query.ftsApi(cache.db));
        defer scorer.deinit();
        scorer.explain = false;
        const unmatched = try arena.alloc(Str, plan.unmatched.len);
        for (unmatched, plan.unmatched) |*word, i| {
            if (i >= query.terms.items.len) return null;
            word.* = query.terms.items[i].raw;
        }
        const rows = try sync.metadata.Reader.init(cache.db);
        defer rows.deinit();
        const stmt = try sqlite.prepare(cache.db, "SELECT doc FROM records WHERE id = ?");
        defer _ = sql.sqlite3_finalize(stmt);
        const order = try arena.alloc(*retrieval.Candidate, plan.matches.len);
        for (order, plan.matches) |*slot, entry| {
            const rec = try cache.record(rows, stmt, entry.id);
            const candidate = try arena.create(retrieval.Candidate);
            candidate.* = .loaded(rec);
            candidate.matched_text = true;
            candidate.locations = (try scorer.score(rec.*)).locations;
            candidate.locations.focus = entry.focus;
            candidate.overlap = entry.overlap;
            candidate.missing_pair = entry.missing_pair;
            candidate.missing_focus = entry.missing_focus;
            slot.* = candidate;
        }
        const restored = try arena.alloc(leads.Lead, plan.leads.len);
        for (restored, plan.leads) |*lead, item| {
            for (order) |seed| {
                if (!mem.eql(u8, seed.id, item.seed)) continue;
                const rec = try cache.record(rows, stmt, item.id);
                lead.* = try leads.restore(cache.db, arena, seed, cache.budget.max_bytes, rec);
                break;
            } else return null;
        }
        return .{ .order = order, .omitted = plan.omitted, .unmatched = unmatched, .leads = restored };
    }
};

const SupportMask = u16;
const support_limit = @bitSizeOf(SupportMask);
const SupportWord = struct {
    hits: SupportMask = 0,
    capitalized: SupportMask = 0,
    inside: bool = false,
};
const SupportWords = std.StringArrayHashMapUnmanaged(SupportWord);
const word_score = 2 * Query.Weight.body;

const separators = " \t\r\n.,;:!?(){}[]'\"`/\\";

fn containsWord(text: Str, words: []const Str) bool {
    var tokens = mem.tokenizeAny(u8, text, separators);
    while (tokens.next()) |token| {
        for (words) |word| if (std.ascii.eqlIgnoreCase(token, word)) return true;
    }
    return false;
}

const Change = enum { none, revision, withdrawal };

fn reportedChange(title: Str, text: Str) Change {
    const sample = text[0..@min(text.len, 4096)];
    const withdrawals = &[_]Str{ "withdrew", "retracted", "revoked", "retired" };
    const revisions = &[_]Str{ "replaced", "supersedes", "superseding", "corrected" };
    const uncertain = &[_]Str{ "not", "never", "neither", "if", "would", "could", "suggested", "suggestion", "proposed", "proposal", "pending", "draft", "declined" };
    const change: Change = if (containsWord(sample, withdrawals) or containsWord(title, withdrawals))
        .withdrawal
    else if (containsWord(sample, revisions) or containsWord(title, revisions))
        .revision
    else
        return .none;
    if (containsWord(sample, uncertain) or containsWord(title, uncertain)) return .none;
    return change;
}

fn indexSupportWords(arena: mem.Allocator, postings: *SupportWords, locations: Locations, text: Str, bit: SupportMask) !u64 {
    var tokens = mem.tokenizeAny(u8, text[0..@min(text.len, 4096)], separators);
    var phrases: u64 = 0;
    var previous: u64 = 0;
    while (tokens.next()) |token| {
        const mask = locations.wordsIn(token).mask;
        const pair = (previous << 1) & mask;
        phrases |= pair | (pair >> 1);
        previous = mask;
        var buf: [64]u8 = undefined;
        if (mask != 0 or token.len < 4 or token.len > buf.len or Query.common(token)) continue;
        if (std.ascii.isDigit(token[0]) and !isIdentifier(token)) continue;
        const key = std.ascii.lowerString(&buf, token);
        const entry = try postings.getOrPut(arena, key);
        if (!entry.found_existing) {
            entry.key_ptr.* = try arena.dupe(u8, key);
            entry.value_ptr.* = .{};
        }
        entry.value_ptr.hits |= bit;
        if (std.ascii.isUpper(token[0])) {
            entry.value_ptr.capitalized |= bit;
            if (token.ptr != text.ptr) entry.value_ptr.inside = true;
        }
    }
    return phrases;
}

const Measurement = struct {
    value: Str,
    unit: Str,
    clock: bool,
};

fn measurement(text: Str) ?Measurement {
    var tokens = mem.tokenizeAny(u8, text[0..@min(text.len, 4096)], " \t\n\r,;!?()[]");
    var found: ?Measurement = null;
    while (tokens.next()) |value| {
        if (!std.ascii.isDigit(value[0])) continue;
        if (found != null) return null;
        const clock = mem.findScalar(u8, value, ':') != null;
        if (clock) {
            if (value.len != 5 or value[2] != ':') return null;
            if ((std.fmt.parseUnsigned(u8, value[0..2], 10) catch return null) >= 24) return null;
            if ((std.fmt.parseUnsigned(u8, value[3..], 10) catch return null) >= 60) return null;
        } else {
            if (value[value.len - 1] == '.' or mem.findNone(u8, value, "0123456789.") != null or mem.countScalar(u8, value, '.') > 1) return null;
        }
        const unit = mem.trimEnd(u8, tokens.next() orelse return null, ".");
        if (unit.len == 0 or Query.common(unit)) return null;
        for (unit) |letter| if (!std.ascii.isAlphabetic(letter)) return null;
        found = .{ .value = value, .unit = unit, .clock = clock };
    }
    return found;
}

const Hit = struct {
    candidate: *retrieval.Candidate,
    words: u64 = 0,
    phrases: u64 = 0,
    named_support: bool = false,
    text: Str = "",
    change: Change = .none,
    passage: Locations.Words = .{},
    score: usize,

    fn complementaryValues(a: Hit, b: Hit) bool {
        const av = measurement(a.text) orelse return false;
        const bv = measurement(b.text) orelse return false;
        return av.clock == bv.clock and mem.eql(u8, av.unit, bv.unit) and !mem.eql(u8, av.value, bv.value);
    }

    fn boostPhraseOrChange(self: *Hit, leader: Hit) void {
        if (self.candidate.kind() != leader.candidate.kind()) return;
        if (self.score + word_score >= leader.score and self.words & ~leader.words != 0 and
            leader.phrases & ~self.phrases == 0 and @popCount(self.phrases & ~leader.phrases) >= 2)
            self.score = leader.score + 1;
        if (leader.change != .none or self.change == .none) return;
        const shared: usize = @popCount(self.words & leader.words);
        const total = @popCount(leader.words);
        if (shared >= 2 and shared * 2 >= total and self.candidate.score + 3 * word_score >= leader.score) {
            self.score = leader.score + 1;
        } else if (self.change == .withdrawal and shared >= 3 and shared * 3 >= total) {
            self.score = @max(self.score, leader.score);
        }
    }

    fn support(self: *Hit, other: Hit, leader: Hit, named: bool) void {
        const extra: usize = @min(3, @popCount(other.words & ~self.words));
        if (extra == 0) return;
        const complementary = self.words & ~other.words != 0;
        var boosted = self.candidate.score + word_score * extra;
        if (named and complementary) {
            self.named_support = true;
            const coverage: usize = @popCount(self.words | other.words);
            boosted = @max(boosted, word_score * (coverage + 1));
        }
        boosted += @intFromBool(complementary);
        if ((self.words | other.words) & ~leader.words == 0) boosted = @min(boosted, leader.candidate.score);
        self.score = @max(self.score, boosted);
    }

    fn before(_: void, a: Hit, b: Hit) bool {
        if (a.score != b.score) return a.score > b.score;
        const direct = a.candidate.score == a.score;
        if (direct != (b.candidate.score == b.score)) return direct;
        return a.named_support and !b.named_support;
    }
};

fn isIdentifier(token: Str) bool {
    var letter = false;
    var digit = false;
    for (token) |c| {
        if (!std.ascii.isAlphanumeric(c)) return false;
        letter = letter or std.ascii.isAlphabetic(c);
        digit = digit or std.ascii.isDigit(c);
    }
    return letter and digit;
}

const IdentifierMask = u8;

fn identifierMask(text: Str, ids: []const Str) IdentifierMask {
    var tokens = mem.tokenizeAny(u8, text, separators);
    var mask: IdentifierMask = 0;
    while (tokens.next()) |token| {
        for (ids, 0..) |id, i| {
            if (std.ascii.eqlIgnoreCase(token, id)) mask |= @as(IdentifierMask, 1) << @intCast(i);
        }
    }
    return mask;
}

fn endpoint(mask: SupportMask, bridge: Str, hits: []const Hit) ?Hit {
    var found: ?Hit = null;
    var remaining = mask;
    while (remaining != 0) : (remaining &= remaining - 1) {
        const hit = hits[@ctz(remaining)];
        if (mem.eql(u8, hit.candidate.id, bridge)) continue;
        if (found != null or !Record.isEvidence(hit.candidate.kind())) return null;
        found = hit;
    }
    return found;
}

const EvidencePath = [3]*retrieval.Candidate;

fn findEvidencePath(db: *sql.sqlite3, project: Project, hits: []const Hit, postings: SupportWords, request: index.Query) !?EvidencePath {
    const arena = project.arena;
    var ids: [@bitSizeOf(IdentifierMask)]Str = undefined;
    var masks: [ids.len]SupportMask = undefined;
    var count: usize = 0;
    for (postings.keys(), postings.values()) |key, word| {
        if (@popCount(word.hits) > 2 or !isIdentifier(key)) continue;
        if (count == ids.len) return null;
        ids[count] = key;
        masks[count] = word.hits;
        count += 1;
    }
    if (count < 2) return null;
    var bridge_query = request;
    bridge_query.text = try mem.join(arena, " ", ids[0..count]);
    bridge_query.budget = .{ .recall = .{ .limit = support_limit } };
    bridge_query.max_hits = support_limit;
    const candidates = try index.matches(db, project, bridge_query, false);
    if (candidates.omitted != 0) return null;
    var best: ?EvidencePath = null;
    var strength: usize = 0;
    for (candidates.order) |bridge| {
        if (bridge.superseded_by.len != 0 or !Record.isEvidence(bridge.kind())) continue;
        const passage = try selectPassage(arena, bridge, request.budget.recall.max_bytes, null) orelse continue;
        const pair = identifierMask(passage.text, ids[0..count]);
        if (@popCount(pair) != 2) continue;
        const a = endpoint(masks[@ctz(pair)], bridge.id, hits) orelse continue;
        const b = endpoint(masks[@ctz(pair & (pair - 1))], bridge.id, hits) orelse continue;
        if (@popCount(a.words) < 2 or @popCount(b.words) < 2 or a.words & ~b.words == 0 or b.words & ~a.words == 0) continue;
        const union_words = a.words | b.words;
        const coverage: usize = @popCount(union_words);
        if (union_words & ~hits[0].words == 0 or coverage < @popCount(hits[0].words) or
            a.score + b.score < hits[0].score or coverage < strength) continue;
        if (coverage == strength) {
            best = null;
            continue;
        }
        strength = coverage;
        const a_first = if (a.score != b.score) a.score > b.score else @ctz(a.words) <= @ctz(b.words);
        best = if (a_first) .{ a.candidate, bridge, b.candidate } else .{ b.candidate, bridge, a.candidate };
    }
    return best;
}

fn promote(arena: mem.Allocator, ranked: *retrieval.Ranked, path: EvidencePath) !void {
    var order: std.ArrayList(*retrieval.Candidate) = try .initCapacity(arena, ranked.order.len + path.len);
    order.appendSliceAssumeCapacity(&path);
    outer: for (ranked.order) |candidate| {
        for (path) |chosen| if (mem.eql(u8, candidate.id, chosen.id)) continue :outer;
        order.appendAssumeCapacity(candidate);
    }
    for (ranked.deferred) |candidate| {
        if (mem.eql(u8, candidate.id, path[1].id)) {
            ranked.omitted -= 1;
            break;
        }
    }
    ranked.order = order.items;
}

const past = &[_]Str{ "before", "previous", "previously", "original", "historical", "formerly", "earlier", "old" };

fn allocation(hits: []const Hit) ?EvidencePath {
    var match: ?EvidencePath = null;
    for (hits) |rule| {
        if (!containsWord(rule.text, &.{ "equally", "evenly" }) or containsWord(rule.text, past)) continue;
        if (containsWord(rule.text, &.{ "not", "never", "no", "if", "would", "proposed" }) or mem.findAny(u8, rule.text, "0123456789") != null) continue;
        const scope = rule.passage.mask;
        if (@popCount(scope) < @popCount(hits[0].passage.mask)) continue;
        for (hits) |total| {
            if (!containsWord(total.text, &.{"total"}) or containsWord(total.text, past)) continue;
            const amount = measurement(total.text) orelse continue;
            if (amount.clock) continue;
            const numerator = total.passage.mask;
            if (numerator & ~scope != 0 or numerator == scope) continue;
            for (hits) |count| {
                const denominator = count.passage.mask;
                if (numerator | denominator != scope or numerator & ~denominator == 0 or @popCount(numerator & denominator) < 3) continue;
                const quantity = measurement(count.text) orelse continue;
                if (quantity.clock or containsWord(count.text, past)) continue;
                if (match != null) return null;
                match = .{ total.candidate, rule.candidate, count.candidate };
            }
        }
    }
    return match;
}

fn rankSupport(db: *sql.sqlite3, project: Project, order: []*retrieval.Candidate, request: index.Query) !?EvidencePath {
    const query = request.text.?;
    const arena = project.arena;
    var n: usize = 0;
    for (order[0..@min(order.len, support_limit)]) |candidate| {
        if (candidate.priority != .exact or !candidate.matched_text or candidate.superseded_by.len != 0) break;
        n += 1;
    }
    if (n < 2) return null;
    var hits: [support_limit]Hit = undefined;
    var postings: SupportWords = .empty;
    const historical = containsWord(query, past);
    const leader = order[0];
    for (order[0..n], hits[0..n], 0..) |candidate, *hit, i| {
        hit.* = .{ .candidate = candidate, .score = candidate.score };
        const passage = try selectPassage(arena, candidate, request.budget.recall.max_bytes, null) orelse continue;
        const title = candidate.source.loaded.summary.title;
        hit.text = passage.text;
        hit.passage = candidate.locations.wordsIn(passage.text);
        hit.words = candidate.locations.wordsIn(title).mask | hit.passage.mask;
        if (hit.words == 0) continue;
        const bit = @as(SupportMask, 1) << @intCast(i);
        hit.phrases = try indexSupportWords(arena, &postings, candidate.locations, title, bit);
        if (title.ptr != passage.text.ptr)
            hit.phrases |= try indexSupportWords(arena, &postings, candidate.locations, passage.text, bit);
        if (!historical and Record.isEvidence(candidate.kind())) hit.change = reportedChange(title, passage.text);
        if (i != 0) hit.boostPhraseOrChange(hits[0]);
    }
    if (hits[0].words == 0) return null;
    if (Record.isEvidence(leader.kind())) {
        if (try findEvidencePath(db, project, hits[0..n], postings, request)) |path| return path;
    }
    const measurements = !historical and containsWord(query, &.{ "many", "much", "long" }) and for (hits[0..n]) |hit| {
        const c = hit.candidate;
        if (hit.change != .none or !Record.isEvidence(c.kind()) or c.links.len != 0 or c.referenced or c.conflicts_with != null) break false;
    } else true;
    if (measurements and containsWord(query, &.{ "each", "per" }))
        if (allocation(hits[0..n])) |path| return path;
    var pair: ?EvidencePath = null;
    var ambiguous = false;
    var shared = mem.zeroes([support_limit][support_limit]u8);
    for (postings.values()) |word| {
        if (n < 3) break;
        const named = word.inside and word.capitalized == word.hits;
        if (@popCount(word.hits) > @as(usize, if (named) 3 else 2)) continue;
        var left = word.hits;
        while (left != 0) {
            const a = &hits[@ctz(left)];
            left &= left - 1;
            var right = left;
            while (right != 0) : (right &= right - 1) {
                const b = &hits[@ctz(right)];
                if (measurements and a.candidate != leader and @popCount(word.hits) == 2 and a.passage.mask == b.passage.mask and @popCount(a.passage.mask & hits[0].words) >= 3) {
                    const count = &shared[@ctz(word.hits)][@ctz(right)];
                    count.* +|= 1;
                    if (count.* == 2 and a.complementaryValues(b.*)) {
                        if (pair != null) ambiguous = true;
                        pair = .{ leader, a.candidate, b.candidate };
                    }
                }
                if (@popCount(a.words ^ b.words) < 2 or (!named and a.candidate.score == b.candidate.score)) continue;
                a.support(b.*, hits[0], named);
                b.support(a.*, hits[0], named);
            }
        }
    }
    if (!ambiguous and pair != null) return pair;
    mem.sort(Hit, hits[0..n], {}, Hit.before);
    for (hits[0..n], order[0..n]) |hit, *candidate| candidate.* = hit.candidate;

    const first = hits[0];
    if (@popCount(first.passage.mask) < 2) return null;
    var best: usize = 0;
    for (hits[1..n], 1..) |hit, i| {
        if (hit.score != first.score) break;
        if (hit.candidate.score != first.candidate.score or hit.candidate.kind() != first.candidate.kind()) continue;
        if (hit.words != first.words or hit.passage.mask != first.passage.mask) continue;
        if (hit.passage.spread < hits[best].passage.spread) best = i;
    }
    if (best != 0) mem.rotate(*retrieval.Candidate, order[0 .. best + 1], best);
    return null;
}

fn expanded(db: *sql.sqlite3, view: *sync.Read, request: index.Query) !retrieval.Ranked {
    const project = view.project;
    var query = request;
    query.text = try recall_query.normalize(project.arena, request.text.?);
    const cache = Cache.init(db, project, query) catch null;
    if (cache) |c| if (c.load() catch null) |result| return result;
    query.budget.recall.limit = @max(query.budget.recall.limit, support_limit);
    var ranked = try index.matchesIn(db, view, query, false);
    const path = if (mem.findAny(u8, query.text.?, " \t") != null) try rankSupport(db, project, ranked.order, query) else null;
    if (path) |evidence| try promote(project.arena, &ranked, evidence);
    recall_query.refine(&ranked);
    const budget = request.budget.recall;
    if (request.kind == null and request.tag == null and request.status == null and !budget.connected) {
        ranked.linked = try linked.findIn(db, project.arena, ranked, budget.limit, view);
        if (budget.expand and budget.max_bytes != 0 and ranked.hasOverlap(budget.limit))
            ranked.leads = try leads.find(db, project.arena, ranked, budget);
    }
    if (cache) |c| if (path == null) c.save(ranked) catch {};
    return ranked;
}

pub fn readQuestion(view: *sync.Read, query: index.Query) !retrieval.Ranked {
    return view.run(retrieval.Ranked, expanded, .{ view, query });
}

pub fn collect(project: Project, query: index.Query) !retrieval.Ranked {
    if (query.budget == .recall and query.file == null and query.text != null) {
        var view: sync.Read = .{ .project = project };
        defer view.close();
        return readQuestion(&view, query);
    }
    return index.collect(project, query);
}

fn expectEvidence(question: Str, notes: []const Str, required: []const usize) !void {
    var tmp: @import("../TestProject.zig") = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const ids = try project.arena.alloc(Str, notes.len);
    for (notes, ids) |text, *id| {
        id.* = (try project.createRecord(null, "Report", .fact, try project.arena.print("\n{s}\n", .{text}))).id;
    }
    _ = try sync.refresh(project, &.{});
    const ranked = try collect(project, .{ .text = question, .budget = .{ .recall = .{ .limit = 3 } } });
    for (required) |i| {
        for (ranked.order[0..@min(3, ranked.order.len)]) |candidate| {
            if (mem.eql(u8, ids[i], candidate.id)) break;
        } else return error.MissingEvidence;
    }
}

test "a quantity question keeps compatible observations together" {
    const question = "How many minutes elapsed during the Orion warehouse restart in March?";
    try expectEvidence(question, &.{
        "The March Orion warehouse restart has a five minute target.",
        "The February Orion warehouse restart lasted 23 minutes.",
        "The March Orion warehouse migration took 48 minutes.",
        "At 14:02 UTC the March Orion warehouse failover rehearsal began.",
        "At 14:16 UTC the March Vega warehouse restart ended.",
        "The March Orion warehouse failover rehearsal finished at 14:19 UTC.",
    }, &.{ 3, 5 });
    try expectEvidence(question, &.{
        "The March Orion warehouse restart has a five minute target.",
        "The March Orion warehouse restart began at 11:20.",
        "The Orion warehouse restart ended at 11:41 in March.",
        "The March Orion warehouse field manual includes 14 illustrations.",
        "The March Orion warehouse field manual includes 19 definitions.",
    }, &.{ 1, 2 });
}

test "equal shares need a total, a rule and a current count for the same scope" {
    try expectEvidence("How much bandwidth does each North data center in the Atlas cluster receive?", &.{
        "The Atlas cluster has 6 North data centers.",
        "The Atlas cluster divides its North bandwidth evenly among North data centers.",
        "Each South data center has 20 units of bandwidth in the Atlas cluster.",
        "The Atlas cluster has 90 units of North bandwidth in total.",
        "The Atlas cluster previously had 5 North data centers.",
        "Each North data center in the Titan cluster gets 12 units of bandwidth.",
    }, &.{ 0, 1, 3 });
}

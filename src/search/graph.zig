const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const sync = @import("sync.zig");
const metadata = sync.metadata;
const Project = @import("../storage/Project.zig");
const Catalog = @import("../storage/Catalog.zig");
const Record = @import("../model/Record.zig");
const Replacements = @import("../engine/Replacements.zig");
const Rules = @import("../engine/Resolution.zig");
const queries = @import("queries.zig");
const retrieval = @import("retrieval.zig");
const model = Record.model;
const Str = []const u8;
const evidence = @import("../storage/evidence.zig");

pub const View = enum { direct, trace };
pub const Follow = enum { reasons, effects };
pub const Edge = retrieval.Edge;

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

fn readStoredRow(arena: mem.Allocator, stmt: *sql.sqlite3_stmt) !*const Record {
    const id = try sqlite.copyColumn(arena, stmt, 0);
    const rev = try sqlite.copyColumn(arena, stmt, 1);
    const markdown = try sqlite.copyColumn(arena, stmt, 2);
    const record = try arena.create(Record);
    record.* = try Record.parseStored(arena, id, markdown, rev);
    return record;
}

const Subjects = struct {
    path: Str,
    scope: enum { exact, subtree },

    fn load(query: Subjects, view: *sync.Read) !Catalog {
        const project = view.project;
        if (!model.validName(query.path)) return error.InvalidInput;
        return view.run(Catalog, indexed, .{ project.arena, query }) catch |err| {
            if (!sync.canFallback(err)) return err;
            return query.filter(try Catalog.load(project));
        };
    }

    fn indexed(db: *sql.sqlite3, arena: mem.Allocator, query: Subjects) !Catalog {
        const statement = try sqlite.prepare(db, switch (query.scope) {
            .exact => "SELECT r.id, r.revision, c.markdown FROM records r JOIN content c USING(doc) WHERE r.subject = ?1 ORDER BY r.id",
            .subtree => "SELECT r.id, r.revision, c.markdown FROM records r JOIN content c USING(doc) WHERE r.subject = ?1 OR (r.subject >= ?1 || '.' AND r.subject < ?1 || '/') ORDER BY r.id",
        });
        defer _ = sql.sqlite3_finalize(statement);
        try sqlite.bind(statement, 1, query.path);
        var found = Catalog{ .arena = arena };
        while (try sqlite.step(statement)) {
            const record = try readStoredRow(arena, statement);
            try found.records.put(arena, record.summary.id, record);
        }
        return found;
    }

    fn filter(query: Subjects, all: Catalog) !Catalog {
        var found = Catalog{ .arena = all.arena };
        for (all.records.values()) |record| {
            const path = record.subject orelse continue;
            const selected = switch (query.scope) {
                .exact => mem.eql(u8, path, query.path),
                .subtree => model.within(path, query.path),
            };
            if (selected) try found.records.put(all.arena, record.summary.id, record);
        }
        return found;
    }
};

fn selectSubjectCandidates(catalog: Catalog, rules: Rules, conditions: []const model.Condition, limit: usize) ![]const Rules.Candidate {
    const arena = catalog.arena;
    const capacity = @min(limit, catalog.records.count());
    var selected: std.StringArrayHashMapUnmanaged(Rules.Candidate) = .empty;
    try selected.ensureTotalCapacity(arena, capacity);
    for (rules.candidates.values()) |candidate| {
        if (selected.count() == capacity) return selected.values();
        if (candidate.relevant(rules.outcome)) selected.putAssumeCapacityNoClobber(candidate.record.summary.id, candidate);
    }
    if (rules.outcome == .resolved) {
        var start: usize = 0;
        for (0..2) |_| {
            const end = selected.count();
            for (start..end) |i| {
                for (selected.values()[i].record.links) |link| {
                    if (selected.count() == capacity) return selected.values();
                    if (!link.kind.isBasis() or selected.contains(link.target)) continue;
                    const source = catalog.records.get(link.target) orelse continue;
                    if (link.properties.revision) |rev| if (!mem.eql(u8, rev, source.summary.revision)) continue;
                    if (!Record.isEvidence(source.summary.type)) continue;
                    const candidate = rules.candidates.get(link.target) orelse Rules.Candidate.assess(source, rules.history, conditions);
                    if (candidate.lifecycle == .current and candidate.applicability == .matches)
                        selected.putAssumeCapacityNoClobber(link.target, candidate);
                }
            }
            start = end;
        }
    }
    for ([_]model.Applicability{ .matches, .unknown, .changed }) |state| {
        for ([_]bool{ true, false }) |current| {
            for (catalog.records.values()) |record| {
                if (selected.count() == capacity) return selected.values();
                const id = record.summary.id;
                if (selected.contains(id)) continue;
                const candidate = rules.candidates.get(id) orelse Rules.Candidate.assess(record, rules.history, conditions);
                if (candidate.applicability != state or (candidate.lifecycle == .current) != current) continue;
                selected.putAssumeCapacityNoClobber(id, candidate);
            }
        }
    }
    return selected.values();
}

const Trace = struct {
    const Step = struct { depth: usize, via: ?Edge = null };
    const Match = struct { record: *const Record, depth: usize, via: ?Edge };
    const TraceResult = struct { matches: []const Match, omitted: usize, history: Replacements };

    const Queue = struct {
        const Fallback = struct { id: Str, step: Step };

        arena: mem.Allocator,
        query: TraceQuery,
        found: std.StringArrayHashMapUnmanaged(void) = .empty,
        steps: std.ArrayList(Step) = .empty,
        fallbacks: std.ArrayList(Fallback) = .empty,
        has_specific: bool = false,

        fn expand(queue: *Queue, store: anytype, id: Str, depth: usize) !void {
            const first = queue.fallbacks.items.len;
            queue.has_specific = false;
            try store.expand(queue, id, depth);
            if (queue.has_specific) queue.fallbacks.shrinkRetainingCapacity(first);
        }

        fn enqueue(queue: *Queue, id: Str, step: Step) !void {
            if ((try queue.found.getOrPut(queue.arena, id)).found_existing) return;
            if (queue.query.view == .direct and step.depth == 0) return;
            if (queue.steps.items.len < queue.query.limit) try queue.steps.append(queue.arena, step);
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
            try queue.enqueue(neighbor, step);
        }
    };

    const Indexed = struct {
        edges: *sql.sqlite3_stmt,
        lookup: *sql.sqlite3_stmt,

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
            return readStoredRow(arena, store.lookup);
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

    const TraceQuery = struct {
        starts: []const Str,
        view: View,
        follow: ?Follow,
        relation: ?Record.LinkField,
        depth: usize,
        limit: usize,

        fn assessmentContext(trace: TraceQuery, kind: Record.LinkField, outgoing: bool) bool {
            return trace.relation == null and trace.follow == .effects and !outgoing and kind == .ASSESSES;
        }

        fn follows(trace: TraceQuery, link: Record.Link, outgoing: bool) bool {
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

        fn walk(trace: TraceQuery, arena: mem.Allocator, store: anytype, history: Replacements) !TraceResult {
            var queue: Queue = .{ .arena = arena, .query = trace };
            const found = &queue.found;
            for (trace.starts) |id| try queue.enqueue(id, .{ .depth = 0 });
            const skip = if (trace.view == .direct) found.count() else 0;
            var first: usize = 0;
            var depth: usize = 0;
            while (first < found.count() and depth < trace.depth) {
                const end = found.count();
                depth += 1;
                while (first < end) : (first += 1) try queue.expand(store, found.keys()[first], depth);
            }
            for (queue.fallbacks.items) |fallback| try queue.enqueue(fallback.id, fallback.step);
            const matches = try arena.alloc(Match, queue.steps.items.len);
            for (matches, queue.steps.items, skip..) |*match, step, j| {
                match.* = .{
                    .record = try store.read(arena, found.keys()[j]),
                    .depth = step.depth,
                    .via = step.via,
                };
            }
            return .{ .matches = matches, .omitted = found.count() - skip - matches.len, .history = history };
        }

        fn indexed(db: *sql.sqlite3, view: *sync.Read, trace: TraceQuery) !TraceResult {
            const arena = view.project.arena;
            const edges = try sqlite.prepare(db, neighbor_query);
            defer _ = sql.sqlite3_finalize(edges);
            const lookup = try sqlite.prepare(db, "SELECT r.id, r.revision, c.markdown FROM records r JOIN content c USING(doc) WHERE r.id = ?");
            defer _ = sql.sqlite3_finalize(lookup);
            const store = Indexed{ .edges = edges, .lookup = lookup };
            return trace.walk(arena, store, try view.history(db));
        }

        fn load(trace: TraceQuery, view: *sync.Read) !TraceResult {
            const project = view.project;
            const arena = project.arena;
            return view.run(TraceResult, indexed, .{ view, trace }) catch |err| {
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
};

pub const Context = struct {
    project: Project,
    env: *const std.process.Environ.Map,
    conditions: []const model.Condition,
    comparison: evidence.Options,
    follow: ?Follow = null,
    view: ?*sync.Read = null,

    fn present(context: Context, candidates: []const Rules.Candidate, history: Replacements, scope: enum { subject, project }) ![]Node {
        const arena = context.project.arena;
        const bases = try arena.alloc(evidence.Baseline, candidates.len);
        for (bases, candidates) |*base, candidate| base.* = try .fromRecord(arena, candidate.record.*);
        const checks = try evidence.assess(context.project, context.env, bases, context.comparison);
        const nodes = try arena.alloc(Node, candidates.len);
        var reader: @import("../storage/Records.zig").AssessmentReader = .{ .project = context.project, .history = if (scope == .project) history else null };
        for (nodes, candidates, checks) |*node, candidate, check| {
            node.* = Node.init(candidate, history, check);
            node.assessments = try reader.read(candidate.record.*, context.conditions);
        }
        return nodes;
    }
};

pub fn select(project: Project, subject: Str, descendants: bool) !Catalog {
    const query: Subjects = .{ .path = subject, .scope = if (descendants) .subtree else .exact };
    var view: sync.Read = .{ .project = project };
    defer view.close();
    return query.load(&view);
}

pub const Node = struct {
    record: Record.Summary,
    subject: ?Str,
    conditions: []const model.Condition,
    content: Record.Content,
    links: []const Record.Link,
    applicability: model.Applicability,
    check: evidence.Assessment,
    assessments: []const Record.Standing.Assessment = &.{},
    summary: ?Str,
    superseded_by: []const Str,
    lifecycle: Rules.Lifecycle,
    depth: usize = 0,
    via: ?Edge = null,

    fn init(candidate: Rules.Candidate, history: Replacements, check: evidence.Assessment) Node {
        const record = candidate.record;
        const summary = history.annotate(record.summary);
        const replacements = history.forId(summary.id);
        var intro = record.sections[0].paragraphs();
        const text = intro.next();
        return .{
            .summary = if (text != null and text.?.len <= 640) text else null,
            .record = summary,
            .subject = record.subject,
            .conditions = record.conditions,
            .content = record.content.preview(640),
            .links = record.links,
            .applicability = candidate.applicability,
            .check = check,
            .superseded_by = replacements,
            .lifecycle = candidate.lifecycle,
        };
    }
};

pub const Result = struct {
    attention: []const queries.attention.Notice = &.{},
    resolution: ?Choice = null,
    matches: []const Node,
    omitted: usize,

    const BriefMatch = struct {
        record: Record.Summary,
        depth: usize,
        via: ?Edge,
        applicability: model.Applicability,
        superseded_by: []const Str,
    };

    pub fn briefMatches(result: Result, arena: mem.Allocator) ![]const BriefMatch {
        const matches = try arena.alloc(BriefMatch, result.matches.len);
        for (result.matches, matches) |node, *match| match.* = .{
            .record = node.record,
            .depth = node.depth,
            .via = node.via,
            .applicability = node.applicability,
            .superseded_by = node.superseded_by,
        };
        return matches;
    }
};

pub const Choice = struct {
    subject: Str,
    status: Rules.Status = .unknown,
    fallbacks: []const Rules.Fallback = &.{},
    data: ?model.Data = null,
    ids: []const Str = &.{},
    missing: []const Str = &.{},

    pub fn fromRules(rules: Rules) Choice {
        return switch (rules.outcome) {
            .resolved => |decision| .{ .subject = rules.subject, .status = .resolved, .data = decision.data, .ids = decision.ids, .fallbacks = decision.fallbacks },
            .unknown => |missing| .{ .subject = rules.subject, .status = .unknown, .missing = missing },
            .conflict => |missing| .{ .subject = rules.subject, .status = .conflict, .missing = missing },
            else => .{ .subject = rules.subject, .status = std.meta.activeTag(rules.outcome) },
        };
    }
};

pub fn recall(catalog: Catalog, subject: Str, context: Context, limit: usize) !Result {
    const rules = try Rules.evaluate(catalog.arena, .{ .subject = subject, .conditions = context.conditions }, catalog.records);
    const selected = try selectSubjectCandidates(catalog, rules, context.conditions, limit);
    const matches = try context.present(selected, rules.history, .subject);
    return .{
        .attention = try queries.attention.notices(context.project, context.conditions, subject, null, limit),
        .matches = matches,
        .omitted = catalog.records.count() - matches.len,
        .resolution = if (rules.candidates.count() != 0) .fromRules(rules) else null,
    };
}

pub const Resolution = struct {
    choice: Choice,
    candidates: []const Node,

    pub fn jsonStringify(result: Resolution, writer: *std.json.Stringify) !void {
        try writer.beginObject();
        inline for (@typeInfo(Choice).@"struct".field_names) |name| {
            try writer.objectField(name);
            try writer.write(@field(result.choice, name));
        }
        try writer.objectField("candidates");
        try writer.write(result.candidates);
        try writer.endObject();
    }
};

pub fn evaluate(subject: Str, context: Context) !Rules {
    const query: Subjects = .{ .path = subject, .scope = .exact };
    const catalog = if (context.view) |view| try query.load(view) else try select(context.project, subject, false);
    return Rules.evaluate(catalog.arena, .{ .subject = subject, .conditions = context.conditions }, catalog.records);
}

pub fn resolve(subject: Str, context: Context) !Resolution {
    const rules = try evaluate(subject, context);
    var candidates: std.ArrayList(Rules.Candidate) = try .initCapacity(context.project.arena, rules.candidates.count());
    for ([_]bool{ true, false }) |relevant| {
        for (rules.candidates.values()) |candidate| {
            if (candidate.relevant(rules.outcome) == relevant) candidates.appendAssumeCapacity(candidate);
        }
    }
    return .{ .choice = .fromRules(rules), .candidates = try context.present(candidates.items, rules.history, .subject) };
}

pub fn walk(starts: []const Str, context: Context, view: View, relation: ?Record.LinkField, depth: usize, limit: usize) !Trace.TraceResult {
    const query: Trace.TraceQuery = .{
        .starts = starts,
        .view = view,
        .follow = if (view == .trace) context.follow else null,
        .relation = relation,
        .depth = depth,
        .limit = limit,
    };
    var local: sync.Read = .{ .project = context.project };
    defer local.close();
    return query.load(context.view orelse &local);
}

pub fn traverse(id: Str, context: Context, view: View, relation: ?Record.LinkField, depth: usize, limit: usize) !Result {
    const trace = try walk(&.{id}, context, view, relation, depth, limit);
    const candidates = try context.project.arena.alloc(Rules.Candidate, trace.matches.len);
    for (trace.matches, candidates) |match, *candidate| candidate.* = .assess(match.record, trace.history, context.conditions);
    const nodes = try context.present(candidates, trace.history, .project);
    for (trace.matches, nodes) |match, *node| {
        node.depth = match.depth;
        node.via = match.via;
    }
    return .{ .matches = nodes, .omitted = trace.omitted };
}

test "graph traversal and limited subject recall agree with and without the index" {
    const testing = std.testing;
    var tmp: @import("../TestProject.zig") = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const arena = project.arena;
    var env: std.process.Environ.Map = .init(arena);
    defer env.deinit();
    const context: Context = .{ .project = project, .env = &env, .conditions = &.{}, .comparison = .{} };
    const subject = "mail.rate";
    const prefix = "- SUBJECT: " ++ subject ++ "\n- DATA: ";
    const first = try project.createRecord(null, "Old", .rule, prefix ++ "{\"max\":4}\n");
    const current = try project.createRecord(null, "Current", .rule, try arena.print("{s}{{\"max\":8}}\n- EXTENDS: {s}+supersedes\n", .{ prefix, first.id }));
    _ = try project.createRecord(null, "Conflict", .rule, prefix ++ "{\"max\":12}\n");
    _ = try project.createRecord(null, "Child", .rule, "- SUBJECT: mail.rate.other\n");
    _ = try project.createRecord(null, "Neighbor", .rule, "- SUBJECT: mail.rates\n");
    _ = try sync.refresh(project, &.{});
    var indexed: ?Str = null;
    for ([_]bool{ true, false }) |cache| {
        if (!cache) {
            try project.meta.deleteTree(project.io, "cache");
            try project.meta.writeFile(project.io, .{ .sub_path = "cache", .data = "" });
        }
        const direct = try walk(&.{ first.id, current.id }, context, .direct, .EXTENDS, 1, 1);
        try testing.expectEqual(0, direct.matches.len);
        try testing.expectEqual(0, direct.omitted);
        const resolved = try resolve(subject, context);
        try testing.expectEqual(.conflict, resolved.choice.status);
        try testing.expect(resolved.choice.data == null);
        try testing.expectEqual(0, resolved.choice.ids.len);
        try testing.expectEqual(3, resolved.candidates.len);
        const json = try std.json.Stringify.valueAlloc(arena, resolved, .{});
        if (indexed) |prior| try testing.expectEqualStrings(prior, json) else indexed = json;
        const all = try select(project, subject, true);
        try testing.expectEqual(4, all.records.count());
        for ([_]usize{ 0, 1, 4 }) |limit| {
            const found = try recall(all, subject, context, limit);
            try testing.expectEqual(limit, found.matches.len);
            try testing.expectEqual(4 - limit, found.omitted);
            try testing.expectEqualDeep(resolved.choice, found.resolution.?);
            if (limit > 0) try testing.expect(found.matches[0].record.conflicts_with != null);
        }
    }
}

test {
    _ = Rules;
    _ = evidence;
}

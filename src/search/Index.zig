const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const ascii = std.ascii;
const sql = @import("sqlite");
const Project = @import("../storage/Project.zig");
const TestProject = @import("../TestProject.zig");
const Catalog = @import("../storage/Catalog.zig");
const sync = @import("sync.zig");
const Record = @import("../model/Record.zig");
const Workflow = @import("../model/Workflow.zig");
const Eligibility = @import("../engine/Eligibility.zig");
const Replacements = @import("../engine/Replacements.zig");
const ContextQuery = @import("ContextQuery.zig");
const Str = []const u8;

const metadata = sync.metadata;
const ReplacementRows = sync.ReplacementRows;
const sqlite = @import("../storage/sqlite.zig");
const prepare = sqlite.prepare;
const check = sqlite.check;
const step = sqlite.step;
const bind = sqlite.bind;
const column = sqlite.column;
const optionalColumn = sqlite.optionalColumn;
const preview = ContextQuery.preview;
const retrieval = @import("retrieval.zig");
const recall_query = retrieval.recall_query;
const Result = retrieval.Result;
const min_staged_hits = 128;
const max_filter_rows: usize = 2048;

pub const Cached = sync.Cached;
pub const Cache = sync.Cache;
pub const cached = sync.cached;
pub const openSnapshot = sync.openSnapshot;
pub const ftsApi = ContextQuery.ftsApi;

pub const ListStates = std.StringHashMapUnmanaged(enum { blocked, superseded });
pub const Workflows = std.StringHashMapUnmanaged(Workflow);

pub const Filter = struct {
    kind: ?Record.Kind = null,
    task_status: ?Str = null,
    current_only: bool = false,
    knowledge_only: bool = false,
    descending: bool = false,
    sort_by: enum { created, updated } = .created,
    tag: ?Str = null,
    file: ?Str = null,
    ref: ?Str = null,
    ids: ?[]const Str = null,
    limit: ?usize = null,
    states: ?*ListStates = null,
    workflows: ?*Workflows = null,
    tasks: ?Eligibility.Filter = null,
    counts_by_kind: ?*Record.Counts = null,

    fn needsWorkflow(filter: Filter) bool {
        return filter.workflows != null or filter.tasks != null;
    }

    fn needsBlocked(filter: Filter) bool {
        return filter.states != null or filter.tasks != null;
    }

    fn needsReplacements(filter: Filter) bool {
        if (filter.kind == .task and (!filter.current_only or filter.counts_by_kind == null)) return false;
        return filter.states != null or filter.current_only or (filter.ref == null and (filter.kind == null or filter.kind == .rule));
    }

    fn noteState(filter: Filter, arena: mem.Allocator, id: Str, replacements: Replacements, blocked: bool) !void {
        const states = filter.states orelse return;
        if (replacements.by_predecessor.contains(id)) {
            try states.put(arena, id, .superseded);
        } else if (blocked) try states.put(arena, id, .blocked);
    }
};

fn byTime(filter: Filter, a: Record.Summary, b: Record.Summary) bool {
    const date = switch (filter.sort_by) {
        .created => mem.order(u8, a.created, b.created),
        .updated => mem.order(u8, a.updated, b.updated),
    };
    const order = if (date == .eq) mem.order(u8, a.id, b.id) else date;
    return if (filter.descending) order == .gt else order == .lt;
}

const terminal = @import("../model/diagnostics.zig");

pub fn resolve(view: *sync.Read, ref: Str) !Str {
    if (Project.isId(ref)) return if (try view.project.hasRecord(ref)) ref else error.MissingRecord;
    if (Project.isSuggestionId(ref)) return error.MissingRecord;
    if (!Record.validSlugReference(ref)) return error.InvalidInput;
    const candidates = try listIn(view, .{ .ref = ref });
    if (candidates.len == 0) return error.MissingRecord;
    if (candidates.len == 1) return candidates[0].id;
    terminal.diagnostic(.red, "ambiguous reference '{s}':", .{ref});
    for (candidates) |item| terminal.diagnosticRow(item.id, @tagName(item.type), item.title);
    return error.Ambiguous;
}

pub fn list(project: Project, filter: Filter) ![]const Record.Summary {
    var view: sync.Read = .{ .project = project };
    defer view.close();
    return listIn(&view, filter);
}

pub fn listIn(view: *sync.Read, filter: Filter) ![]const Record.Summary {
    const project = view.project;
    return view.run([]const Record.Summary, listRows, .{ view, filter }) catch |err| {
        if (!sync.canFallback(err)) return err;
        const catalog = try Catalog.load(project);
        const replacements: Replacements = if (filter.needsReplacements()) try Replacements.fromRecords(catalog.arena, catalog.records) else .{};
        var results: std.ArrayList(Record.Summary) = .empty;
        if (filter.counts_by_kind) |counts| counts.* = .initFill(0);
        for (catalog.records.values()) |record| {
            if (filter.current_only and (replacements.by_predecessor.contains(record.summary.id) or
                (record.summary.type != .task and record.summary.disposition != null))) continue;
            if (filter.task_status) |status| {
                if (record.summary.type == .task and !mem.eql(u8, record.summary.status.?, status)) continue;
            }
            if (filter.counts_by_kind) |counts| counts.getPtr(record.summary.type).* += 1;
            if (filter.knowledge_only and record.summary.type == .task) continue;
            if (filter.kind) |kind| if (record.summary.type != kind) continue;
            if (filter.ids) |ids| if (!Record.contains(ids, record.summary.id)) continue;
            if (filter.tag) |tag| if (!Record.contains(record.tags, tag)) continue;
            if (filter.file) |file| if (!Record.contains(record.files, file)) continue;
            if (filter.ref) |ref| if (!mem.eql(u8, record.summary.slug orelse "", ref) and !mem.startsWith(u8, record.summary.id, ref)) continue;
            var blocked = false;
            if (filter.needsBlocked()) for (record.links) |link| {
                if (link.kind != .REQUIRES) continue;
                if (catalog.records.get(link.target)) |target| if (target.taskCompleted()) continue;
                blocked = true;
                break;
            };
            if (filter.needsWorkflow() and record.summary.type == .task) {
                const flow = record.workflow.?;
                if (filter.tasks) |tasks| if (!tasks.includes(record.summary.id, blocked, flow)) continue;
                if (filter.workflows) |flows| try flows.put(project.arena, record.summary.id, flow);
            }
            try filter.noteState(project.arena, record.summary.id, replacements, blocked);
            try results.append(project.arena, replacements.annotate(record.summary));
        }
        mem.sort(Record.Summary, results.items, filter, byTime);
        return results.items[0..@min(results.items.len, filter.limit orelse results.items.len)];
    };
}

fn listRows(db: *sql.sqlite3, view: *sync.Read, filter: Filter) ![]const Record.Summary {
    const arena = view.project.arena;
    const replacements: Replacements = if (filter.needsReplacements()) try view.history(db) else .{};
    if (filter.counts_by_kind) |counts| {
        counts.* = .initFill(0);
        const totals = try prepare(db, "SELECT kind, count(*) FROM records WHERE ?1 IS NULL OR kind != 'task' OR status = ?1 GROUP BY kind");
        defer _ = sql.sqlite3_finalize(totals);
        try sqlite.bindAll(totals, .{filter.task_status});
        while (try step(totals)) {
            const kind = std.meta.stringToEnum(Record.Kind, try column(totals, 0)) orelse return error.CorruptIndex;
            const total: usize = @intCast(sql.sqlite3_column_int64(totals, 1));
            const excluded = if (filter.current_only) replacements.superseded_counts.get(kind) else 0;
            counts.set(kind, total - excluded);
        }
        if (filter.current_only) {
            const inactive = try prepare(db, "SELECT id, kind FROM records WHERE kind != 'task' AND disposition IS NOT NULL");
            defer _ = sql.sqlite3_finalize(inactive);
            while (try step(inactive)) {
                if (replacements.by_predecessor.contains(try column(inactive, 0))) continue;
                const kind = std.meta.stringToEnum(Record.Kind, try column(inactive, 1)) orelse return error.CorruptIndex;
                counts.getPtr(kind).* -= 1;
            }
        }
    }
    const blocked =
        \\EXISTS (
        \\   SELECT 1 FROM links l
        \\   LEFT JOIN records task ON task.id = l.target
        \\   WHERE l.doc = r.doc AND l.kind = 'REQUIRES'
        \\     AND (task.kind IS NOT 'task' OR json_extract(task.workflow, '$.result') IS NOT 'completed')
        \\ )
    ;
    const tag: Str = if (try Selection.useIndex(db, Selection.by_tag, filter.tag, filter.limit))
        "r.doc IN (" ++ Selection.by_tag ++ "?3)"
    else
        "(?3 IS NULL OR EXISTS (SELECT 1 FROM tags WHERE doc = r.doc AND tag = ?3))";
    const file: Str = if (try Selection.useIndex(db, Selection.by_file, filter.file, filter.limit))
        "r.doc IN (" ++ Selection.by_file ++ "?4)"
    else
        "(?4 IS NULL OR EXISTS (SELECT 1 FROM files WHERE doc = r.doc AND path = ?4))";
    const reference: Str = if (filter.ref != null)
        "(slug = ?5 OR (id >= ?5 AND id < ?5 || char(127)))"
    else
        "?5 IS NULL";
    const direction: Str = if (filter.descending) "DESC" else "ASC";
    const kind: ?Str = if (filter.kind) |k| @tagName(k) else null;
    const by_kind = kind != null and try Selection.probe(db, Selection.by_kind, kind.?) != null;
    const task_id = if (filter.tasks) |tasks| tasks.id else null;
    const operation = if (filter.tasks) |tasks| tasks.operation else null;
    const show_blocked = filter.needsBlocked() and operation == null;
    const workflow_column = if (filter.needsWorkflow()) ", workflow" else "";
    const query = try arena.printSentinel(
        \\SELECT id, revision, title, kind, status, slug, created, updated, disposition{s}{s} FROM records r
        \\WHERE {s} AND (?2 IS NULL OR kind != 'task' OR status = ?2){s}
        \\AND {s} AND {s} AND {s}{s}{s}{s}
        \\ORDER BY {s} {s}, id {s}
    , .{
        if (show_blocked) ", kind = 'task' AND " ++ blocked else "",
        workflow_column,
        if (by_kind) "kind = ?1" else "(?1 IS NULL OR kind = ?1)",
        if (operation != null) " AND NOT " ++ blocked else "",
        tag,
        file,
        reference,
        if (filter.knowledge_only) " AND kind != 'task'" else "",
        if (filter.ids != null) " AND id IN (SELECT value FROM json_each(?6))" else "",
        if (task_id != null) " AND id=?7" else "",
        @tagName(filter.sort_by),
        direction,
        direction,
    }, 0);
    const stmt = try prepare(db, query);
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ kind, filter.task_status, filter.tag, filter.file, filter.ref });
    if (task_id) |id| try bind(stmt, 7, id);
    if (filter.ids) |ids| try bind(stmt, 6, try std.json.Stringify.valueAlloc(arena, ids, .{}));
    var results: std.ArrayList(Record.Summary) = .empty;
    const limit = filter.limit orelse std.math.maxInt(usize);
    while (results.items.len < limit and try step(stmt)) {
        const id = try column(stmt, 0);
        if (filter.current_only and replacements.by_predecessor.contains(id)) continue;
        if (filter.current_only and try sqlite.optionalColumn(stmt, 8) != null and !mem.eql(u8, try column(stmt, 3), "task")) continue;
        const is_blocked = show_blocked and sql.sqlite3_column_int(stmt, 9) != 0;
        var workflow: ?Workflow = null;
        if (filter.needsWorkflow() and mem.eql(u8, try column(stmt, 3), "task")) {
            const data = try sqlite.optionalColumn(stmt, if (show_blocked) 10 else 9) orelse return error.CorruptIndex;
            workflow = std.json.parseFromSliceLeaky(Workflow, arena, data, .{ .allocate = .alloc_always }) catch return error.CorruptIndex;
            if (filter.tasks) |tasks| if (!tasks.includes(id, is_blocked, workflow.?)) continue;
        }
        const row = try metadata.summary(arena, stmt, 8);
        try filter.noteState(arena, row.id, replacements, is_blocked);
        if (workflow) |flow| {
            if (filter.workflows) |flows| try flows.put(arena, row.id, flow);
        }
        try results.append(arena, replacements.annotate(row));
    }
    return results.items;
}

pub const Labels = enum { tags, subjects };

pub fn labels(project: Project, set: Labels) ![]const Str {
    return sync.query([]const Str, project, labelRows, .{ project.arena, set });
}

fn labelRows(db: *sql.sqlite3, arena: mem.Allocator, set: Labels) ![]const Str {
    const stmt = try prepare(db, switch (set) {
        .tags => "SELECT DISTINCT tag FROM tags ORDER BY tag",
        .subjects => "SELECT path FROM subjects ORDER BY path",
    });
    defer _ = sql.sqlite3_finalize(stmt);
    var names: std.ArrayList(Str) = .empty;
    while (try step(stmt)) try names.append(arena, try sqlite.copyColumn(arena, stmt, 0));
    return names.items;
}

pub fn replacementHistory(project: Project) !Replacements {
    return sync.query(Replacements, project, ReplacementRows.read, .{project.arena}) catch |err| {
        if (!sync.canFallback(err)) return err;
        const catalog = try Catalog.load(project);
        return Replacements.fromRecords(catalog.arena, catalog.records);
    };
}

pub const Query = struct {
    text: ?Str = null,
    multi_project: bool = false,
    file: ?Str = null,
    kind: ?Record.Kind = null,
    status: ?Str = null,
    tag: ?Str = null,
    budget: retrieval.Budget = .{ .passage_bytes = 8000 },
    max_hits: ?usize = null,

    fn includes(q: Query, kind: Record.Kind, status: ?Str, tags: []const Str) bool {
        if (q.budget == .recall and Record.isUnapproved(status)) return false;
        if (q.kind) |expected| if (kind != expected) return false;
        if (q.status) |expected| if (!mem.eql(u8, status orelse "", expected)) return false;
        if (q.tag) |tag| if (!Record.contains(tags, tag)) return false;
        return true;
    }
};

pub fn search(project: Project, query: Query) !Result {
    return retrieval.assemble(project.arena, try collectMode(project, query, true), query.budget);
}

pub fn collect(project: Project, query: Query) !retrieval.Ranked {
    return collectMode(project, query, false);
}

fn collectMode(project: Project, query: Query, single: bool) !retrieval.Ranked {
    return sync.query(retrieval.Ranked, project, matches, .{ project, query, single }) catch |err| {
        if (query.text != null or !sync.canFallback(err)) return err;
        const catalog = try Catalog.load(project);
        var entries: retrieval.Candidates = .empty;
        for (catalog.records.values()) |record| {
            if (!query.includes(record.summary.type, record.summary.status, record.tags)) continue;
            try entries.putNoClobber(project.arena, record.summary.id, .loaded(record));
        }
        return retrieval.rank(project.arena, entries, try Replacements.fromRecords(catalog.arena, catalog.records), query.file, query.budget, null, single);
    };
}

const Selection = struct {
    const by_tag = "SELECT doc FROM tags WHERE tag = ";
    const by_file = "SELECT doc FROM files WHERE path = ";
    const by_kind = "SELECT doc FROM records WHERE kind = ";
    const by_task_status = "SELECT doc FROM records WHERE kind = 'task' AND status = ";
    const by_status = "SELECT doc FROM records WHERE kind IN ('task','note','fact','rule') AND status = ";

    query: Str,
    value: Str,
    first: i64,
    last: i64,

    fn useIndex(db: *sql.sqlite3, comptime query: Str, value: ?Str, limit: ?usize) !bool {
        const key = value orelse return false;
        return limit == null or try probe(db, query, key) != null;
    }

    fn probe(db: *sql.sqlite3, comptime query: Str, value: Str) !?Selection {
        const stmt = try prepare(db, std.fmt.comptimePrint(
            "SELECT count(*), min(doc), max(doc) FROM ({s}? LIMIT {d})",
            .{ query, max_filter_rows + 1 },
        ));
        defer _ = sql.sqlite3_finalize(stmt);
        try bind(stmt, 1, value);
        if (!try step(stmt)) return error.CorruptIndex;
        if (sql.sqlite3_column_int(stmt, 0) > max_filter_rows) return null;
        return .{ .query = query, .value = value, .first = sql.sqlite3_column_int64(stmt, 1), .last = sql.sqlite3_column_int64(stmt, 2) };
    }

    fn find(db: *sql.sqlite3, request: Query) !?Selection {
        if (request.tag) |tag| {
            if (try probe(db, by_tag, tag)) |filter| return filter;
        }
        const status = request.status orelse "";
        if (status.len != 0) {
            if (request.kind == .task) return probe(db, by_task_status, status);
            return probe(db, by_status, status);
        }
        if (request.kind) |kind| return probe(db, by_kind, @tagName(kind));
        return null;
    }
};

pub fn matches(db: *sql.sqlite3, project: Project, request: Query, single: bool) !retrieval.Ranked {
    var view: sync.Read = .{ .project = project };
    return matchesIn(db, &view, request, single);
}

pub fn matchesIn(db: *sql.sqlite3, view: *sync.Read, request: Query, single: bool) !retrieval.Ranked {
    const project = view.project;
    const arena = project.arena;
    const query = try arena.create(ContextQuery);
    query.* = try ContextQuery.parse(arena, request.text orelse "");
    const correction = try spelling.correct(db, query, request);
    const selection = try Selection.find(db, request);
    if (selection) |filter| if (filter.last == 0) return .{ .order = &.{}, .omitted = 0, .correction = correction };
    for (query.terms.items) |*term| {
        if (!Project.isId(term.raw)) continue;
        const lookup = try prepare(db, "SELECT 1 FROM records WHERE id = ?");
        defer _ = sql.sqlite3_finalize(lookup);
        try bind(lookup, 1, term.raw);
        term.reference = try step(lookup);
    }
    const fts = try ContextQuery.ftsApi(db);
    var scorer = try ContextQuery.Scorer.init(query.*, fts);
    defer scorer.deinit();
    const text_recall = request.budget == .recall and request.file == null;
    const weighted = text_recall and request.max_hits == null;
    const long_query = weighted and query.wordCount() > 3;
    if (text_recall and request.budget.recall.reuse_ranking) scorer.explain = false;

    const has_links = blk: {
        const links = try prepare(db, "SELECT 1 FROM links LIMIT 1");
        defer _ = sql.sqlite3_finalize(links);
        break :blk try step(links);
    };
    const expression = try query.expression();
    var entries: retrieval.Candidates = .empty;
    const unfiltered = request.kind == null and request.tag == null and request.status == null;
    var total_hits: usize = 0;
    const staged = blk: {
        const supported = preview.supports(query.*);
        if (request.max_hits == null and unfiltered and (supported or long_query)) {
            const count = try prepare(db, "SELECT count(*) FROM docs WHERE docs MATCH ?");
            defer _ = sql.sqlite3_finalize(count);
            try bind(count, 1, expression);
            if (!try step(count)) return error.CorruptIndex;
            total_hits = @intCast(sql.sqlite3_column_int64(count, 0));
            if (total_hits < min_staged_hits) break :blk false;
            try entries.ensureTotalCapacity(arena, total_hits);
            break :blk supported;
        }
        if (request.max_hits == null and !supported) break :blk false;
        const probe = try prepare(db, "SELECT 1 FROM docs WHERE docs MATCH ? LIMIT 1 OFFSET ?");
        defer _ = sql.sqlite3_finalize(probe);
        try bind(probe, 1, expression);
        try check(sql.sqlite3_bind_int64(probe, 2, @intCast(request.max_hits orelse (min_staged_hits - 1))));
        const exceeded = try step(probe);
        if (exceeded and request.max_hits != null) return .{ .order = &.{}, .omitted = 0 };
        break :blk exceeded;
    };
    if (staged) try check(fts.xCreateFunction.?(fts, "preview", query, preview.rank, null));
    const expand = has_links or request.file != null;
    const inline_relevance = long_query and total_hits >= min_staged_hits and (staged or !expand);
    const relevance = if (inline_relevance) ", -bm25(docs)" else "";
    const direct =
        \\WITH RECURSIVE hits(doc) AS MATERIALIZED (SELECT rowid FROM docs WHERE docs MATCH ?1),
        \\direct(doc) AS (
        \\  SELECT doc FROM hits UNION SELECT doc FROM files WHERE path = ?2
        \\),
        \\neighbors(doc) AS (
        \\  SELECT doc FROM files WHERE path = ?2
        \\  UNION SELECT l.doc FROM direct d CROSS JOIN records s ON s.doc = d.doc CROSS JOIN links l ON l.target = s.id
        \\  UNION SELECT s.doc FROM direct d CROSS JOIN links l ON l.doc = d.doc CROSS JOIN records s ON s.id = l.target
        \\), wanted(doc) AS (
        \\  SELECT doc FROM neighbors
        \\  UNION SELECT l.doc FROM wanted w JOIN records s ON s.doc = w.doc
        \\    JOIN links l ON l.target = s.id WHERE l.supersedes
        \\)
    ;
    const text_hits = if (staged)
        try arena.print("SELECT docs.rowid, 1, s.id, preview(docs, r.spans, r.markdown{s}), s.kind, s.status, s.created, s.revision, s.statement{s} " ++
            "FROM docs CROSS JOIN records s ON docs.rowid = s.doc LEFT JOIN content r ON s.doc = r.doc WHERE docs MATCH ?1", .{ if (request.budget == .recall and request.budget.recall.connected) ", s.kind" else "", relevance })
    else if (expand)
        "SELECT h.doc, 1, s.id, NULL, NULL, NULL, NULL, NULL, NULL FROM hits h CROSS JOIN records s ON s.doc = h.doc"
    else
        try arena.print("SELECT rowid, 1, NULL, NULL, NULL, NULL, NULL, NULL, NULL{s} FROM docs WHERE docs MATCH ?1", .{relevance});
    const related =
        \\ UNION ALL SELECT w.doc, 0, s.id, NULL, s.kind, s.status, s.created, s.revision, s.statement
        \\{s} FROM wanted w CROSS JOIN records s ON s.doc = w.doc WHERE w.doc NOT IN hits
    ;
    const statement = try arena.printSentinel("{s} {s}{s}{s}{s}", .{
        if (expand) direct else "",
        text_hits,
        if (selection) |filter| try arena.print(" {s} IN ({s}?3)", .{
            if (staged or !expand) "AND docs.rowid BETWEEN ?4 AND ?5 AND +docs.rowid" else "WHERE h.doc", filter.query,
        }) else "",
        if (expand) try arena.print(related, .{if (inline_relevance) ", NULL" else ""}) else "",
        if (has_links and request.budget == .passage_bytes) " ORDER BY 3" else "",
    }, 0);
    const stmt = try prepare(db, statement);
    defer _ = sql.sqlite3_finalize(stmt);
    try bind(stmt, 1, expression);
    if (request.file) |file| try bind(stmt, 2, file);
    if (selection) |filter| {
        try bind(stmt, 3, filter.value);
        if (staged or !expand) {
            try check(sql.sqlite3_bind_int64(stmt, 4, filter.first));
            try check(sql.sqlite3_bind_int64(stmt, 5, filter.last));
        }
    }
    const reader = try metadata.Reader.init(db);
    defer reader.deinit();
    var to_score: std.ArrayList(*const Record) = .empty;
    if (!staged) try to_score.ensureTotalCapacity(arena, total_hits);
    var bonuses: std.ArrayList(usize) = try .initCapacity(arena, if (inline_relevance) total_hits else 0);
    var preview_terms: u8 = 0;
    while (try step(stmt)) {
        const doc = sql.sqlite3_column_int64(stmt, 0);
        const text_hit = sql.sqlite3_column_int(stmt, 1) != 0;
        const blob = sql.sqlite3_column_blob(stmt, 3);
        if (blob != null or (!text_hit and request.budget != .passage_bytes)) {
            const estimate: preview.Estimate = if (blob) |ptr| @as(*align(1) const preview.Estimate, @ptrCast(ptr)).* else .{};
            const id = try arena.dupe(u8, try column(stmt, 2));
            const kind = std.meta.stringToEnum(Record.Kind, try column(stmt, 4)) orelse return error.CorruptIndex;
            const tags = if (request.tag != null) try reader.strings(arena, .tags, doc) else &.{};
            if (!request.includes(kind, try optionalColumn(stmt, 5), tags)) continue;
            preview_terms |= estimate.matched;
            try entries.putNoClobber(arena, id, .{
                .id = id,
                .revision = if (has_links) try sqlite.copyColumn(arena, stmt, 7) else "",
                .statement = if (has_links) try sqlite.copyColumn(arena, stmt, 8) else "",
                .created = try sqlite.copyColumn(arena, stmt, 6),
                .source = .{ .pending = .{ .doc = doc, .estimate = estimate, .kind = kind } },
                .files = if (request.file != null) try reader.strings(arena, .files, doc) else &.{},
                .tags = tags,
                .links = try reader.links(arena, doc, has_links),
                .score = estimate.score,
                .priority = if (!text_hit) .none else if (estimate.exact != 0) .exact else .text,
            });
        } else {
            const record = try arena.create(Record);
            record.* = try reader.readSearchable(arena, doc, has_links);
            if (!request.includes(record.summary.type, record.summary.status, record.tags)) continue;
            if (text_hit) try to_score.append(arena, record);
            var candidate: retrieval.Candidate = .loaded(record);
            candidate.without_content = .{ .doc = doc, .record = record };
            try entries.putNoClobber(arena, record.summary.id, candidate);
        }
        if (inline_relevance and text_hit) bonuses.appendAssumeCapacity(relevanceBonus(stmt, 9));
    }
    const hits = try scorer.scoreAll(project.io, fts, to_score.items);
    if (text_recall and !query.supportsRecall(hits, preview_terms))
        return .{ .order = &.{}, .omitted = 0 };
    for (hits) |hit| {
        const candidate = entries.getPtr(hit.id).?;
        candidate.score = hit.score;
        candidate.priority = hit.priority;
        candidate.locations = hit.locations;
        candidate.reasons = hit.reasons;
    }
    var term_stats: recall_query.TermStats = .{};
    if (weighted and !recall_query.weigh(query.*, entries.values(), &term_stats)) return .{ .order = &.{}, .omitted = 0 };
    if (long_query) try addRelevance(db, expression, &entries, bonuses.items);
    const replacements: Replacements = for (entries.values()) |*entry| {
        if (entry.kind() == .rule) break try view.history(db);
    } else if (has_links) view.replacements orelse try ReplacementRows.readLinks(db, arena) else .{};
    var ranked = try retrieval.rank(arena, entries, replacements, request.file, request.budget, .{ .rows = reader, .scorer = &scorer, .has_links = has_links }, single);
    if (long_query and unfiltered and ranked.order.len != 0)
        ranked.unmatched = try recall_query.measureOverlap(query.*, entries.values(), ranked.order, try recordCount(db), term_stats);
    ranked.correction = correction;
    return ranked;
}

fn recordCount(db: *sql.sqlite3) !usize {
    const stmt = try prepare(db, "SELECT count(*) FROM records");
    defer _ = sql.sqlite3_finalize(stmt);
    if (!try step(stmt)) return error.CorruptIndex;
    return @intCast(sql.sqlite3_column_int64(stmt, 0));
}

fn relevanceBonus(stmt: *sql.sqlite3_stmt, col: c_int) usize {
    return @trunc(20 * @max(0, sql.sqlite3_column_double(stmt, col)));
}

fn addRelevance(db: *sql.sqlite3, expression: Str, entries: *retrieval.Candidates, bonuses: []const usize) !void {
    const min_hits = 16;
    var hits: usize = 0;
    for (entries.values()) |candidate| hits += @intFromBool(candidate.priority == .exact or candidate.priority == .text);
    if (hits < min_hits) return;
    if (bonuses.len != 0) {
        for (entries.values()[0..bonuses.len], bonuses) |*candidate, bonus| candidate.score += bonus;
        return;
    }
    const rows = try prepare(db, "SELECT s.id, -bm25(docs) FROM docs CROSS JOIN records s ON s.doc = docs.rowid WHERE docs MATCH ?");
    defer _ = sql.sqlite3_finalize(rows);
    try bind(rows, 1, expression);
    while (try step(rows)) {
        const candidate = entries.getPtr(try column(rows, 0)) orelse continue;
        candidate.score += relevanceBonus(rows, 1);
    }
}

pub const spelling = struct {
    const max_word = ContextQuery.max_spelling_word;
    const names = @import("../model/Memory.zig");
    const oneEdit = names.oneEdit;
    const near = names.near;
    const subject_names = "SELECT DISTINCT subject FROM records WHERE subject IS NOT NULL AND id != ?1 ORDER BY subject";
    const condition_names = "SELECT DISTINCT name FROM conditions JOIN records USING(doc) WHERE id != ?1 ORDER BY name";

    pub const Correction = ContextQuery.Correction;

    fn similar(arena: mem.Allocator, db: *sql.sqlite3, statement: [:0]const u8, id: Str, name: Str) !?Str {
        if (name.len < 4) return null;
        const rows = try prepare(db, statement);
        defer _ = sql.sqlite3_finalize(rows);
        try sqlite.bindAll(rows, .{id});
        var found: ?Str = null;
        while (try step(rows)) {
            const known = try column(rows, 0);
            if (mem.eql(u8, known, name)) return null;
            if (found == null and near(name, known)) found = try arena.dupe(u8, known);
        }
        return found;
    }

    fn suggest(label: Str, name: Str, known: Str) void {
        @import("../model/diagnostics.zig").diagnostic(.plain, "{s} '{s}' is new. Did you mean '{s}'?", .{ label, name, known });
    }

    pub fn checkNames(project: Project, prior: ?Record, record: Record) !void {
        if (record.subject == null and record.conditions.len == 0) return;
        return sync.query(void, project, suggestNames, .{ project.arena, prior, record });
    }

    fn suggestNames(db: *sql.sqlite3, arena: mem.Allocator, prior: ?Record, record: Record) !void {
        const id = record.summary.id;
        if (record.subject) |name| {
            const known = if (prior) |old| mem.eql(u8, old.subject orelse "", name) else false;
            if (!known) if (try similar(arena, db, subject_names, id, name)) |other| suggest("Subject", name, other);
        }
        for (record.conditions) |condition| {
            const known = if (prior) |old| for (old.conditions) |c| {
                if (mem.eql(u8, c.name, condition.name)) break true;
            } else false else false;
            if (!known) if (try similar(arena, db, condition_names, id, condition.name)) |other| suggest("Context key", condition.name, other);
        }
    }

    pub fn checkPlan(project: Project, action: Str, changed: ?Str) !void {
        if (near(action, "verify")) suggest("Action", action, "verify");
        const name = mem.sliceTo(changed orelse return, '=');
        return sync.query(void, project, suggestCondition, .{ project.arena, name });
    }

    fn suggestCondition(db: *sql.sqlite3, arena: mem.Allocator, name: Str) !void {
        if (try similar(arena, db, condition_names, "", name)) |other| suggest("Context key", name, other);
    }

    fn eligible(stmt: *sql.sqlite3_stmt, key: Str, request: Query) !bool {
        if (request.budget != .recall and request.kind == null and request.status == null and request.tag == null) return true;
        const kind: ?Str = if (request.kind) |k| @tagName(k) else null;
        try sqlite.bindAll(stmt, .{ key, kind, request.status, request.tag });
        defer _ = sql.sqlite3_clear_bindings(stmt);
        defer _ = sql.sqlite3_reset(stmt);
        while (try step(stmt)) {
            if (request.budget != .recall or !Record.isUnapproved(try optionalColumn(stmt, 0))) return true;
        }
        return false;
    }

    pub fn correct(db: *sql.sqlite3, query: *ContextQuery, request: Query) !?Correction {
        var missing: [16]*ContextQuery.Term = undefined;
        const terms = query.terms.items;
        if (request.file != null or terms.len == 0 or terms.len > missing.len) return null;
        if (request.multi_project and terms.len != 1) return null;
        const probe = try prepare(db, "SELECT 1 FROM docs WHERE docs MATCH ? LIMIT 1");
        defer _ = sql.sqlite3_finalize(probe);
        var count: usize = 0;
        for (terms) |*term| {
            if (term.part or term.raw.len < 5 or !ContextQuery.plainWord(term.raw) or ContextQuery.common(term.raw)) continue;
            try bind(probe, 1, try query.arena.print("\"{s}\"", .{term.raw}));
            if (!try step(probe)) {
                missing[count] = term;
                count += 1;
            }
            try check(sql.sqlite3_reset(probe));
        }
        if (count == 0) return null;

        const rows = try prepare(db, "SELECT term FROM vocabulary WHERE term >= ?1 AND term < ?1 || '{'");
        defer _ = sql.sqlite3_finalize(rows);
        const filter = try prepare(db,
            \\SELECT r.status FROM spelling CROSS JOIN records r ON r.doc = spelling.rowid
            \\WHERE spelling MATCH ?1 AND (?2 IS NULL OR r.kind = ?2) AND (?3 IS NULL OR r.status = ?3)
            \\AND (?4 IS NULL OR EXISTS (SELECT 1 FROM tags WHERE doc = r.doc AND tag = ?4))
        );
        defer _ = sql.sqlite3_finalize(filter);
        var found: ?*ContextQuery.Term = null;
        var replacement: Str = "";
        for (missing[0..count]) |term| {
            var forward: [max_word]u8 = undefined;
            const lower = ascii.lowerString(&forward, term.raw);
            const half = (lower.len - 1) / 2;
            var reverse: [max_word + 1]u8 = undefined;
            reverse[0] = '0';
            _ = ContextQuery.reverseWord(reverse[1..], lower[half + 1 ..]);
            for ([_]Str{ lower[0..half], reverse[0 .. lower.len - half] }) |prefix| {
                try bind(rows, 1, prefix);
                defer _ = sql.sqlite3_clear_bindings(rows);
                defer _ = sql.sqlite3_reset(rows);
                while (try step(rows)) {
                    const key = try column(rows, 0);
                    if (key.len == 0 or key.len > max_word + 1) return error.CorruptIndex;
                    var scratch: [max_word]u8 = undefined;
                    const word = if (key[0] == '0') ContextQuery.reverseWord(&scratch, key[1..]) else key;
                    if (!oneEdit(lower, word) or ContextQuery.common(word)) continue;
                    if (found == term and mem.eql(u8, replacement, word)) continue;
                    if (!try eligible(filter, key, request)) continue;
                    if (found != null) return null;
                    found = term;
                    replacement = try query.arena.dupe(u8, word);
                }
            }
        }
        const term = found orelse return null;
        for (terms) |other| if (ascii.eqlIgnoreCase(other.raw, replacement)) return null;
        const original = term.raw;
        term.raw = replacement;
        return .{ .from = original, .to = replacement };
    }
};

fn testWriteIndex(path: [:0]const u8, loader: *Catalog.Loader) !void {
    const db = try sync.begin(loader.project.checkout(), path, .create);
    defer _ = sql.sqlite3_close(db);
    try sync.apply(db, loader.project.arena, try sync.Changes.detect(db, loader));
    try sqlite.exec(db, "COMMIT");
}

test "list states agree with and without the index" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const arena = project.arena;
    const review = try project.createRecord(null, "Review", .task, "");
    const publish = try project.createRecord(null, "Publish", .task, try arena.print("- REQUIRES: {s}\n", .{review.id}));
    const original = try project.createRecord(null, "Original", .fact, "");
    const supersedes = try arena.print("- QUALIFIES: {s}+supersedes\n", .{original.id});
    _ = try project.createRecord(null, "Replacement", .fact, supersedes);
    _ = try project.createRecord(null, "Other replacement", .fact, supersedes);
    const closed = try project.createRecord(null, "Prepare", .task, "");
    _ = try TestProject.completeTask(project, closed);
    for (0..2) |i| {
        if (i == 1) try tmp.blockIndex();
        var states: ListStates = .empty;
        try testing.expectEqual(6, (try list(project, .{ .states = &states })).len);
        try testing.expectEqual(2, states.count());
        try testing.expectEqual(.blocked, states.get(publish.id).?);
        try testing.expectEqual(.superseded, states.get(original.id).?);
        const ready = try list(project, .{
            .kind = .task,
            .task_status = "OPEN",
            .tasks = .{ .active = &.{ .now = 5 }, .actor = .{ .name = "owner" }, .operation = .ready },
        });
        try testing.expectEqual(1, ready.len);
        try testing.expectEqualStrings(review.id, ready[0].id);
        for ([_]bool{ true, false }) |current| {
            var counts: Record.Counts = undefined;
            const records = try list(project, .{ .task_status = "CLOSED", .current_only = current, .limit = 1, .counts_by_kind = &counts });
            try testing.expectEqual(1, records.len);
            try testing.expectEqual(Record.Counts.initDefault(0, .{ .task = 1, .fact = if (current) 2 else 3 }), counts);
        }
    }
}

test "selective filters preserve matches and counts on common search terms" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    for (0..min_staged_hits) |_| _ = try project.createRecord(null, "Pilot rollout", .task, "");
    const note = try project.createRecord(null, "Pilot report", .note, "- TAGS: deploy\n- FILES: src/main.zig\n");
    _ = try sync.refresh(project, &.{});

    for ([_]Filter{
        .{ .kind = .note, .limit = 10 },
        .{ .tag = "deploy", .limit = 10 },
        .{ .file = "src/main.zig", .limit = 10 },
    }) |filter| {
        const records = try list(project, filter);
        try testing.expectEqual(1, records.len);
        try testing.expectEqualStrings(note.id, records[0].id);
    }
    const budget: retrieval.Budget = .{ .recall = .{ .limit = 1 } };
    for ([_]Query{
        .{ .text = "pilot", .kind = .note, .budget = budget },
        .{ .text = "pilot", .tag = "deploy", .budget = budget },
        .{ .text = "pilot", .status = "", .budget = budget },
    }) |query| {
        const ranked = try collect(project, query);
        try testing.expectEqual(1, ranked.order.len);
        try testing.expectEqualStrings(note.id, ranked.order[0].id);
        try testing.expectEqual(0, ranked.omitted);
    }
    const empty = try collect(project, .{ .text = "pilot", .kind = .task, .tag = "deploy" });
    try testing.expectEqual(0, empty.order.len);
}

test "recall combines distinct terms from previews and fully scored records before limiting results" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    for (0..min_staged_hits) |_| _ = try project.createRecord(null, "Pilot rollout", .fact, "");
    _ = try project.createRecord(null, "Zürich gateway", .fact, "");
    _ = try sync.refresh(project, &.{});

    const weak = try collect(project, .{ .text = "pilot pilots capacity planning", .budget = .{ .recall = .{ .limit = 1 } } });
    try testing.expectEqual(0, weak.order.len);
    try testing.expectEqual(0, weak.omitted);
    const split = try collect(project, .{ .text = "pilot gateway capacity planning", .budget = .{ .recall = .{ .limit = 1 } } });
    try testing.expectEqual(1, split.order.len);
    try testing.expectEqual(min_staged_hits, split.omitted);
}

test "a question ranks a rare word above common words in a title" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    for (0..20) |_| _ = try project.createRecord(null, "Import job report", .fact, "\nThe worker finished.\n");
    const wanted = try project.createRecord(null, "Notes", .fact, "\nThe quota is reached every night.\n");
    _ = try sync.refresh(project, &.{});
    const db = try sync.begin(project.checkout(), try sync.cachePath(project), .existing);
    defer _ = sql.sqlite3_close(db);
    const ranked = try matches(db, project, .{ .text = "Which quota limits the import job report", .budget = .{ .recall = .{ .limit = 3 } } }, false);
    try testing.expectEqualStrings(wanted.id, ranked.order[0].id);
}

test "previews preserve identifier matches, shared fields and linked records" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const source = try project.createRecord(null, "Background", .fact, "");
    const fields = "- FILES: src/main.zig\n- TAGS: deploy\n";
    const anchor = try project.createRecord(null, "Pilot compass cacheTimeout", .fact, try project.arena.print(fields ++ "- SOURCE: {s}\n", .{source.id}));
    const related = try project.createRecord(null, "Pilot cacheTimeout", .fact, fields);
    for (0..min_staged_hits) |_| _ = try project.createRecord(null, "Pilot cacheTimeout", .fact, "");
    _ = try sync.refresh(project, &.{});
    const db = try sync.begin(project.checkout(), try sync.cachePath(project), .existing);
    defer _ = sql.sqlite3_close(db);
    const queries = [_]Query{
        .{ .text = "pilot compass", .budget = .{ .recall = .{ .limit = 2 } } },
        .{ .text = "timeout", .budget = .{ .recall = .{ .limit = 2 } } },
        .{ .text = "cachetimeout", .budget = .{ .titles = 3 } },
        .{ .text = "pilot", .tag = "deploy" },
        .{ .text = "pilot", .file = "src/main.zig" },
    };
    var staged: [queries.len]retrieval.Ranked = undefined;
    for (queries, &staged) |query, *result| result.* = try matches(db, project, query, true);
    try testing.expectEqualStrings(anchor.id, staged[0].order[0].id);
    try testing.expectEqualStrings(related.id, staged[0].order[1].id);
    try testing.expectEqual(min_staged_hits + 1, staged[0].omitted);
    try testing.expect(staged[0].deferred[0].source == .pending);
    try testing.expect(staged[1].deferred[0].source == .loaded);
    try sqlite.exec(db, "UPDATE content SET spans = NULL");
    for (queries, staged) |query, result| {
        const full = try matches(db, project, query, true);
        try testing.expectEqual(full.omitted, result.omitted);
        try testing.expectEqual(full.order.len, result.order.len);
        for (full.order, result.order) |expected, actual| {
            try testing.expectEqualStrings(expected.id, actual.id);
            try testing.expectEqual(expected.score, actual.score);
            try testing.expectEqual(expected.priority, actual.priority);
            try testing.expectEqual(expected.shared_fields, actual.shared_fields);
            if (query.budget == .passage_bytes) try testing.expectEqualDeep(expected.reasons.items, actual.reasons.items);
        }
    }
}

test "file recall ranks links and replacements before loading selected bodies" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const note = try project.createRecord(null, "Replay", .note, "- DATA: {\"ticks\":123}\n");
    const old = try project.createRecord(null, "Previous", .rule, "- FILES: settings\n");
    const choice = try project.createRecord(null, "Current", .rule, try project.arena.print(
        "- FILES: settings\n- EXTENDS: {s}+supersedes\n- BASED-ON: {s}\n",
        .{ old.id, note.id },
    ));
    _ = try sync.refresh(project, &.{});
    const db = try sync.begin(project.checkout(), try sync.cachePath(project), .existing);
    defer _ = sql.sqlite3_close(db);
    try sqlite.exec(db, "DELETE FROM content WHERE doc IN (SELECT doc FROM records WHERE kind = 'note')");
    const ranked = try matches(db, project, .{ .file = "settings", .budget = .{ .recall = .{ .limit = 1 } } }, true);
    try testing.expectEqual(1, ranked.order.len);
    try testing.expectEqual(1, ranked.omitted);
    try testing.expectEqualStrings(choice.id, ranked.order[0].source.loaded.summary.id);
    try testing.expectEqualDeep((try project.read(choice.id)).links, ranked.order[0].links);
    try testing.expectError(error.CorruptIndex, matches(db, project, .{ .file = "settings", .budget = .{ .recall = .{ .limit = 2 } } }, true));
}

test "new snapshots include lookup indexes" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    const alloc = project.arena;
    const id = "zzzzzzzzzzzz";
    _ = try project.publish(null, id, try TestProject.published(alloc, id, try Record.render(alloc, io, "Last", .fact, "- SLUG: endpoint\n- TAGS: end, end\n- FILES: last, last\n")));
    _ = try sync.refresh(project, &.{});
    try testing.expectEqualStrings(id, try project.resolve("endpoint"));
    try testing.expectEqualStrings(id, try project.resolve("zzzz"));
    try testing.expectEqual(1, (try list(project, .{ .tag = "end", .file = "last" })).len);
    const db = try openSnapshot(project);
    defer _ = sql.sqlite3_close(db);
    for ([_]Str{ "records_slug", "records_kind_status", "tags_tag" }) |name| {
        const stmt = try sqlite.prepare(db, "SELECT 1 FROM sqlite_schema WHERE type = 'index' AND name = ?");
        defer _ = sql.sqlite3_finalize(stmt);
        try sqlite.bind(stmt, 1, try alloc.print("{s}{s}", .{ sqlite.Partition.get(db).?.prefix, name }));
        try testing.expect(try sqlite.step(stmt));
    }
}

test "a failed index replacement leaves the saved file and the previous snapshot intact" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    _ = try sync.refresh(project, &.{});
    const task = try project.createRecord(null, "Keep the original", .task, "- FILES: example.zig\n- VERIFIED: 2026-12-10\n");
    const path = try sync.cachePath(project);
    {
        const db = try sync.begin(project.checkout(), path, .existing);
        defer _ = sql.sqlite3_close(db);
        try sqlite.exec(db, "CREATE TRIGGER reject_content BEFORE INSERT ON content BEGIN SELECT RAISE(ABORT, 'fail'); END; COMMIT");
    }

    const closed = try TestProject.completeTask(project, task);
    try testing.expectEqualDeep(closed, (try project.read(task.id)).summary);
    try testing.expectError(error.IndexFailed, sync.refresh(project, &.{}));
    try testing.expectError(error.IndexFailed, search(project, .{ .text = "original" }));
    try testing.expectEqualStrings(task.revision, cached(project, &.{task.id}).?[0].?.revision);
    {
        const db = try sync.begin(project.checkout(), path, .existing);
        defer _ = sql.sqlite3_close(db);
        try sqlite.exec(db, "DROP TRIGGER reject_content; COMMIT");
    }

    _ = try project.createRecord(null, "Another save", .note, "");
    {
        const opened = try sync.open(project.checkout(), path, .read_only);
        defer _ = sql.sqlite3_close(opened.db);
        try testing.expect(opened.pending);
    }
    const current = try search(project, .{ .file = "example.zig" });
    try testing.expectEqualDeep(closed, current.matches[0].record);
    {
        const refreshed = try sync.open(project.checkout(), path, .read_only);
        defer _ = sql.sqlite3_close(refreshed.db);
        try testing.expect(!refreshed.pending);
    }
    try testing.expectEqualDeep(sync.Changes.Summary{}, try sync.refresh(project, &.{}));
}

test "search rebuilds incompatible indices" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const summary = try project.createRecord(null, "Schema rebuild check", .task, "");
    _ = try search(project, .{ .text = "schema" });
    const cache = cached(project, &.{summary.id}).?;
    try testing.expect(cache[0].?.stamp == null);
    try testing.expectEqualStrings((try project.read(summary.id)).text, cache[0].?.text);

    const db_path = try sync.cachePath(project);
    for ([_][:0]const u8{ "PRAGMA user_version = 8", "PRAGMA user_version = 0" }) |version| {
        var db: ?*sql.sqlite3 = null;
        try check(sql.sqlite3_open_v2(db_path, &db, sql.SQLITE_OPEN_READWRITE, null));
        try check(sql.sqlite3_exec(db, version, null, null, null));
        try check(sql.sqlite3_close(db));
        try testing.expect(cached(project, &.{summary.id}) == null);
        const result = try search(project, .{ .text = "rebuild" });
        try testing.expectEqualStrings(summary.id, result.matches[0].record.id);
    }

    var loader = try Catalog.scan(project, .search);
    loader.now.nanoseconds += 10 * std.time.ns_per_s;
    try testWriteIndex(db_path, &loader);
    try testing.expect(cached(project, &.{summary.id}).?[0].?.stamp != null);
}

test "reconciliation loads only changed files" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    const alloc = project.arena;
    const one = try project.createRecord(null, "Alpha marker", .fact, "");
    _ = try project.createRecord(null, "Bravo marker", .fact, "");
    const later: Io.Timestamp = .{ .nanoseconds = Io.Timestamp.now(io, .real).nanoseconds + 10 * std.time.ns_per_s };
    var initial = try Catalog.scan(project, .search);
    initial.now = later;
    _ = try search(project, .{ .text = "marker" });
    const db_path = try sync.cachePath(project);
    try testWriteIndex(db_path, &initial);
    var scan = try Catalog.scan(project, .search);
    scan.now = later;
    try testWriteIndex(db_path, &scan);
    for (scan.slots) |slot| try testing.expect(slot == .checked);

    const path = try alloc.print("{s}/RECORD.md", .{one.id});
    try project.records.?.writeFile(io, .{ .sub_path = path, .data = try TestProject.published(alloc, one.id, "# Longer marker\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n") });
    scan = try Catalog.scan(project, .search);
    scan.now = later;
    try testWriteIndex(db_path, &scan);
    for (scan.ids, scan.slots) |id, slot|
        try testing.expect(if (mem.eql(u8, id, one.id)) slot == .loaded else slot == .checked);
    try testing.expectEqualStrings(one.id, (try search(project, .{ .text = "longer" })).matches[0].record.id);
}

test "indexed verification conditions preserve manual text and distinguish repeated checks" {
    const testing = std.testing;
    const verification = @import("../storage/evidence.zig");
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const alloc = project.arena;
    const task = try project.createRecord(null, "Checks", .task, "- VERIFIED: 2026-12-10\r\n\r\n## Verification\r\n\r\nBoth checks passed.\r\n\r\n" ++
        "## Verification conditions (2026-12-10T09:00:00.000Z)\r\n\r\n- Supplied tool: zig=0.17.1\r\n\r\n" ++
        "The following is an example.\r\n\r\n- Observed local edits: yes\r\n");
    _ = try project.update(null, task.id, null, &.{.{ .new_section = .{
        .section = "Verification conditions (2026-12-10T09:00:00.000Z)",
        .text = "- Observed local edits: no\n- Supplied input: build.zig",
    } }});
    _ = try sync.refresh(project, &.{});
    const db = try openSnapshot(project);
    defer _ = sql.sqlite3_close(db);
    const rows = try metadata.Reader.init(db);
    defer rows.deinit();
    const stmt = try prepare(db, "SELECT doc FROM records");
    defer _ = sql.sqlite3_finalize(stmt);
    try testing.expect(try step(stmt));
    const indexed = try rows.read(alloc, sql.sqlite3_column_int64(stmt, 0), false);
    const file = try project.read(task.id);
    const checks = try verification.checks(alloc, indexed);
    try testing.expectEqualDeep(try verification.checks(alloc, file), checks);
    try testing.expectEqualStrings(file.text, indexed.text);
    try testing.expectEqual(2, checks.len);
    try testing.expect(checks[0].observed.local_edits == null);
    try testing.expectEqualStrings("zig=0.17.1", checks[0].supplied.tools[0]);
    try testing.expectEqual(false, checks[1].observed.local_edits.?);
    try testing.expectEqualStrings("build.zig", checks[1].supplied.inputs[0]);
}

test "search restores indexed fields and follows only relevant links" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    const alloc = project.arena;
    const original = try project.createRecord(null, "Evidence", .fact, "");
    const related = try project.createRecord(null, "Background", .fact, "");
    const task = try project.createRecord(null, "Placeholder", .task, "");
    const path = try alloc.print("{s}/RECORD.md", .{task.id});
    const markdown = try alloc.print(
        "# Checking packages\r\n\r\n- TYPE: task\r\n- CREATED: 2026-12-01T00:00:00.000Z\r\n- STATUS: OPEN\r\n- VERIFIED: 2026-12-12\r\n" ++
            "- FILES: src/build.zig, build.zig\r\n- TAGS: uv, cluster\r\n- SOURCE: {s}\r\n" ++
            "- ORIGIN: p-k7mx4p9q2v4f8d3w/{s}\r\n" ++
            "\r\nIntro.\r\n\r\n## Findings\r\n\r\nUse local wheels.\r\n\r\n### Empty\r\n",
        .{ original.id, related.id },
    );
    try project.records.?.writeFile(io, .{ .sub_path = path, .data = try TestProject.published(alloc, task.id, markdown) });
    const cold = try search(project, .{ .text = "wheels" });
    try testing.expectEqual(2, cold.matches.len);
    try testing.expectEqualDeep((try project.read(task.id)).summary, cold.matches[0].record);
    try testing.expectEqualStrings("Use local wheels.", cold.matches[0].passages[1].text);
    try testing.expectEqualStrings(original.id, cold.matches[1].record.id);

    const db_path = try sync.cachePath(project);
    var loader = try Catalog.scan(project, .search);
    loader.now.nanoseconds = 0;
    try testWriteIndex(db_path, &loader);
    const warm = try collectMode(project, .{ .file = "build.zig" }, true);
    for (loader.slots) |slot| try testing.expect(slot.loaded.record == null);
    try testing.expectEqualStrings(task.id, warm.order[0].id);
    try testing.expectEqualDeep((try project.read(task.id)).links, warm.order[0].links);
    try testing.expectEqualStrings(task.id, (try search(project, .{ .text = "evidence" })).matches[1].record.id);

    const edited = try alloc.print("# New title\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n- SOURCE: {s}\n- FILES: next.zig\n- TAGS: new\n", .{related.id});
    try project.records.?.writeFile(io, .{ .sub_path = path, .data = try TestProject.published(alloc, task.id, edited) });
    try testing.expectEqual(2, (try search(project, .{ .text = "wheels" })).matches.len);
    try testing.expectEqualDeep(sync.Changes.Summary{ .updated = 1 }, try sync.refresh(project, &.{task.id}));
    try testing.expectEqual(0, (try search(project, .{ .text = "wheels", .file = "build.zig" })).matches.len);
    const changed = try search(project, .{ .file = "next.zig" });
    try testing.expectEqual(2, changed.matches.len);
    try testing.expectEqualDeep((try project.read(task.id)).summary, changed.matches[0].record);
    try testing.expectEqualStrings(related.id, changed.matches[1].record.id);
    var db: ?*sql.sqlite3 = null;
    try check(sql.sqlite3_open_v2(db_path, &db, sql.SQLITE_OPEN_READWRITE, null));
    try check(sql.sqlite3_exec(db, "UPDATE i1_sections SET end = 999999", null, null, null));
    try check(sql.sqlite3_close(db));
    try testing.expectEqualDeep(changed.matches[0].record, (try search(project, .{ .text = "title" })).matches[0].record);

    try project.records.?.deleteTree(io, task.id);
    try testing.expectEqualDeep(sync.Changes.Summary{ .removed = 1 }, try sync.refresh(project, &.{task.id}));
    try testing.expectEqual(@as(usize, 1), (try search(project, .{ .text = "background", .file = "next.zig" })).matches.len);
}

test "one edit includes a dropped letter, an extra letter, a substitution or a transposition" {
    for ([_]Str{ "etrieval", "retrievall", "retrievel", "retreival" }) |word|
        try std.testing.expect(spelling.oneEdit(word, "Retrieval"));
    for ([_]Str{ "retrieval", "Reteival", "retriev", "retrevial" }) |word|
        try std.testing.expect(!spelling.oneEdit(word, "Retrieval"));
}

test "near names differ by one letter or by case, never by a digit" {
    for ([_][2]Str{ .{ "csv.row", "csv.rows" }, .{ "worker.memroy", "worker.memory" }, .{ "CSV.rows", "csv.rows" }, .{ "v2.row", "v2.rows" } }) |pair|
        try std.testing.expect(spelling.near(pair[0], pair[1]));
    for ([_][2]Str{ .{ "csv.rows", "csv.rows" }, .{ "node1", "node2" }, .{ "node", "node2" }, .{ "node2", "node" }, .{ "csv.rows", "csv.bytes" } }) |pair|
        try std.testing.expect(!spelling.near(pair[0], pair[1]));
}

test "correction works across the former two MiB limit and rejects an ambiguous word" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const limit = 2 * 1024 * 1024;
    const text = try project.arena.alloc(u8, limit + 1);
    const record = try Record.render(project.arena, project.io, "Report", .fact, "\n(Silverfin.)\n");
    @memcpy(text[0..record.len], record);
    @memset(text[record.len..], ' ');
    const first = try project.publish(null, null, text[0..limit]);
    const found = try search(project, .{ .text = "silverfn" });
    try testing.expectEqualStrings("silverfin", found.correction.?.to);
    try testing.expectEqualStrings(first.id, found.matches[0].record.id);

    const path = try project.arena.print("{s}/RECORD.md", .{first.id});
    try project.records.?.writeFile(project.io, .{ .sub_path = path, .data = try TestProject.published(project.arena, first.id, text) });
    _ = try sync.refresh(project, &.{first.id});
    const request: Query = .{ .text = "silverfn", .budget = .{ .recall = .{ .limit = 3 } } };
    try testing.expectEqualStrings("silverfin", (try collect(project, request)).correction.?.to);
    _ = try project.createRecord(null, "Silverfan", .fact, "");
    try testing.expect((try collect(project, request)).correction == null);
}

test "correction keeps only eligible words from matching records as they change" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const first = try project.createRecord(null, "Silverfin", .fact, "- TAGS: alpha\n\nsilverFin, silverfun.zig\n");
    const second = try project.createRecord(null, "Silverfan", .note, "- STATUS: DRAFT\n");
    try testing.expect((try search(project, .{ .text = "silverfn" })).correction == null);
    for ([_]Query{
        .{ .text = "silverfn", .kind = .fact },
        .{ .text = "silverfn", .tag = "alpha" },
        .{ .text = "silverfn", .budget = .{ .recall = .{ .limit = 3 } } },
        .{ .text = "tilverfin", .multi_project = true },
        .{ .text = "silverfix" },
    }) |request| try testing.expectEqualStrings("silverfin", (try collect(project, request)).correction.?.to);
    try testing.expectEqualStrings("silverfan", (try search(project, .{ .text = "silverfn", .status = "DRAFT" })).correction.?.to);
    for ([_]Query{
        .{ .text = "silverfix", .file = "main.zig" },
        .{ .text = "silverfix alpha", .multi_project = true },
        .{ .text = "silverfix silverfin" },
        .{ .text = "alpah" },
    }) |request| try testing.expect((try collect(project, request)).correction == null);
    _ = try project.update(null, first.id, null, &.{.{ .title = "Renamed" }});
    try testing.expectEqualStrings("silverfan", (try search(project, .{ .text = "silverfn" })).correction.?.to);
    try project.records.?.deleteTree(project.io, second.id);
    _ = try sync.refresh(project, &.{second.id});
    try testing.expect((try search(project, .{ .text = "silverfn" })).correction == null);
}

test "a read shares one snapshot and history across temporary and disk queries" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    var project = try tmp.open();
    defer tmp.close();
    const old = try project.createRecord(null, "Old", .fact, "");
    const current = try project.createRecord(null, "New", .fact, try project.arena.print("- QUALIFIES: {s}+supersedes\n- SLUG: active-fact\n", .{old.id}));
    _ = try sync.refresh(project, &.{});
    project.observing = true;
    for (0..3) |mode| {
        if (mode == 1) {
            const db = try sync.begin(project.checkout(), try sync.cachePath(project), .existing);
            defer _ = sql.sqlite3_close(db);
            try sqlite.exec(db, "UPDATE partitions SET pending=1; COMMIT");
        }
        if (mode == 2) try std.Io.Dir.cwd().deleteFile(project.io, try sync.cachePath(project));
        var view: sync.Read = .{ .project = project };
        defer view.close();
        try testing.expectEqualStrings(current.id, try resolve(&view, "active-fact"));
        const db = view.db.?;
        try testing.expect(view.replacements == null);
        const first = try listIn(&view, .{ .current_only = true });
        try testing.expectEqual(1, first.len);
        const prior = view.replacements.?.forId(old.id);
        try testing.expectEqualStrings(current.id, prior[0]);
        for (0..12) |_| _ = try listIn(&view, .{ .current_only = true, .file = "missing" });
        try testing.expect(view.db.? == db);
        try testing.expect(view.replacements.?.forId(old.id).ptr == prior.ptr);
        if (mode == 1) try testing.expectEqualStrings("", std.mem.span(sql.sqlite3_db_filename(db, "main")));
        if (mode == 2) try testing.expectError(error.FileNotFound, std.Io.Dir.cwd().access(project.io, try sync.cachePath(project), .{}));
    }
}

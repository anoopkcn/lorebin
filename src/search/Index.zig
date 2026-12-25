const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const sql = @import("sqlite");
const Project = @import("../storage/Project.zig");
const TestProject = @import("../testing/TestProject.zig");
const Catalog = @import("../storage/Catalog.zig");
const Changes = @import("Changes.zig");
const sync = @import("sync.zig");
const Record = @import("../model/Record.zig");
const Workflow = @import("../model/Workflow.zig");
const Eligibility = @import("../engine/Eligibility.zig");
const Replacements = @import("../engine/Replacements.zig");
const ReplacementRows = @import("ReplacementRows.zig");
const Registry = @import("../storage/Registry.zig");
const Suggestion = @import("../storage/Suggestion.zig");
const ContextQuery = @import("ContextQuery.zig");
const spelling = @import("spelling.zig");
const Str = []const u8;

const metadata = @import("metadata.zig");
const sqlite = @import("../storage/sqlite.zig");
const prepare = sqlite.prepare;
const check = sqlite.check;
const step = sqlite.step;
const bind = sqlite.bind;
const column = sqlite.column;
const optionalColumn = sqlite.optionalColumn;
const preview = @import("preview.zig");
const recall_query = @import("recall_query.zig");
const retrieval = @import("retrieval.zig");
const Result = retrieval.Result;
const schema_version: c_int = 26;
const min_staged_hits = 128;
const max_filter_rows: usize = 2048;

pub const Cached = struct { stamp: ?Str, revision: Str, text: Str };

pub const Cache = []const ?Cached;

pub fn cached(project: Project, ids: []const Str) ?Cache {
    return readCache(project, ids) catch null;
}

fn cachePath(project: Project) ![:0]const u8 {
    const cache = try project.meta.openDir(project.io, "cache", .{ .follow_symlinks = false });
    defer cache.close(project.io);
    return indexPath(project, cache);
}

pub fn indexPath(project: Project, cache: Io.Dir) ![:0]const u8 {
    const dir = try cache.realPathFileAlloc(project.io, ".", project.arena);
    return try project.arena.printSentinel("{s}/index.sqlite", .{dir}, 0);
}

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

pub fn contains(items: []const Str, value: Str) bool {
    for (items) |item| if (mem.eql(u8, item, value)) return true;
    return false;
}

fn byTime(filter: Filter, a: Record.Summary, b: Record.Summary) bool {
    const date = switch (filter.sort_by) {
        .created => mem.order(u8, a.created, b.created),
        .updated => mem.order(u8, a.updated, b.updated),
    };
    const order = if (date == .eq) mem.order(u8, a.id, b.id) else date;
    return if (filter.descending) order == .gt else order == .lt;
}

pub fn list(project: Project, filter: Filter) ![]const Record.Summary {
    return sync.query([]const Record.Summary, project, listRows, .{ project.arena, filter }) catch |err| {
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
            if (filter.ids) |ids| if (!contains(ids, record.summary.id)) continue;
            if (filter.tag) |tag| if (!contains(record.tags, tag)) continue;
            if (filter.file) |file| if (!contains(record.files, file)) continue;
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

fn workflowColumn(arena: mem.Allocator, record: Record) !?Str {
    if (record.summary.type != .task) return null;
    const flow = record.workflow.?;
    return try std.json.Stringify.valueAlloc(arena, flow, .{ .emit_null_optional_fields = false });
}

fn checkedFilesColumn(arena: mem.Allocator, record: Record) !?Str {
    var actions = mem.reverseIterator(record.actions);
    while (actions.next()) |action| {
        if (action.data.object.contains("checked_at")) return try std.json.Stringify.valueAlloc(arena, action.data, .{});
    }
    return null;
}

fn listRows(db: *sql.sqlite3, arena: mem.Allocator, filter: Filter) ![]const Record.Summary {
    const replacements: Replacements = if (filter.needsReplacements()) try ReplacementRows.read(db, arena) else .{};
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
    const operation = if (filter.tasks) |tasks| tasks.operation else null;
    const show_blocked = filter.needsBlocked() and operation == null;
    const workflow_column = if (filter.needsWorkflow()) ", workflow" else "";
    const query = try arena.printSentinel(
        \\SELECT id, revision, title, kind, status, slug, created, updated, disposition{s}{s} FROM records r
        \\WHERE {s} AND (?2 IS NULL OR kind != 'task' OR status = ?2){s}
        \\AND {s} AND {s} AND {s}{s}{s}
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
        @tagName(filter.sort_by),
        direction,
        direction,
    }, 0);
    const stmt = try prepare(db, query);
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ kind, filter.task_status, filter.tag, filter.file, filter.ref });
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
        if (q.tag) |tag| if (!contains(tags, tag)) return false;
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

pub fn ftsApi(db: *sql.sqlite3) !*sql.fts5_api {
    var api: ?*sql.fts5_api = null;
    const get_api = try prepare(db, "SELECT fts5(?)");
    defer _ = sql.sqlite3_finalize(get_api);
    try check(sql.sqlite3_bind_pointer(get_api, 1, @ptrCast(&api), "fts5_api_ptr", null));
    _ = try step(get_api);
    return api orelse error.IndexFailed;
}

pub const Duplicate = struct { id: Str, title: Str };

pub fn duplicates(project: Project, registry: ?Registry, title: Str, kind: Record.Kind, files: []const Str) ![]const Duplicate {
    return sync.query([]const Duplicate, project, duplicateRows, .{ project, registry, title, kind, files });
}

fn duplicateRows(db: *sql.sqlite3, project: Project, registry: ?Registry, title: Str, kind: Record.Kind, files: []const Str) ![]const Duplicate {
    const arena = project.arena;
    const query = try ContextQuery.parse(arena, title);
    const replacements: Replacements = if (kind == .task) .{} else try ReplacementRows.readLinks(db, arena);
    const stmt = try prepare(db,
        \\SELECT id, title FROM records WHERE kind = ?1 AND (
        \\  title = ?2 COLLATE NOCASE OR doc IN (
        \\    SELECT doc FROM files WHERE path IN (SELECT value FROM json_each(?3))
        \\  )
        \\) ORDER BY doc
    );
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ @tagName(kind), title, try std.json.Stringify.valueAlloc(arena, files, .{}) });
    var exact: std.ArrayList(Duplicate) = .empty;
    var related: std.ArrayList(Duplicate) = .empty;
    while (try step(stmt)) {
        if (replacements.by_predecessor.contains(try column(stmt, 0))) continue;
        const candidate = try column(stmt, 1);
        const same = std.ascii.eqlIgnoreCase(title, candidate);
        if (!same and !try query.hasSimilarTitle(candidate)) continue;
        const results = if (same) &exact else &related;
        try results.append(arena, .{ .id = try sqlite.copyColumn(arena, stmt, 0), .title = try arena.dupe(u8, candidate) });
    }
    if (registry != null) {
        for (try Suggestion.list(registry.?, project.id, .{ .box = .inbox, .kind = kind })) |item| {
            const same = std.ascii.eqlIgnoreCase(title, item.title);
            if (!same) {
                if (files.len == 0 or !try query.hasSimilarTitle(item.title)) continue;
                for ((try item.asRecord(project)).files) |path| {
                    if (contains(files, path)) break;
                } else continue;
            }
            const results = if (same) &exact else &related;
            try results.append(arena, .{ .id = item.id, .title = item.title });
        }
    }
    try exact.appendSlice(arena, related.items);
    return exact.items[0..@min(3, exact.items.len)];
}

pub const SimilarQuery = struct {
    title: Str,
    limit: ?usize = null,
    files: []const Str = &.{},
    kind: ?Record.Kind = null,
    exclude: ?Str = null,
    exclude_suggestion: ?Str = null,
};

pub const SimilarMatch = struct {
    type: Record.Kind,
    status: ?Str,
    id: Str,
    title: Str,
    revision: ?Str = null,
    reasons: []const Str = &.{},
    suggestion: ?*const Suggestion = null,
    priority: ContextQuery.MatchPriority = .none,
    score: usize = 0,

    fn compare(m: SimilarMatch, priority: ContextQuery.MatchPriority, score: usize) std.math.Order {
        if (m.priority != priority) return std.math.order(@backingInt(priority), @backingInt(m.priority));
        return std.math.order(m.score, score);
    }

    pub fn stronger(a: SimilarMatch, b: SimilarMatch) bool {
        return a.compare(b.priority, b.score) == .gt;
    }

    fn weakest(_: void, a: SimilarMatch, b: SimilarMatch) std.math.Order {
        return a.compare(b.priority, b.score).differ() orelse mem.order(u8, b.id, a.id);
    }

    fn fromRow(arena: mem.Allocator, stmt: *sql.sqlite3_stmt) !SimilarMatch {
        return .{
            .id = try sqlite.copyColumn(arena, stmt, 0),
            .title = try sqlite.copyColumn(arena, stmt, 1),
            .type = std.meta.stringToEnum(Record.Kind, try column(stmt, 2)) orelse return error.CorruptIndex,
            .status = try sqlite.copyOptionalColumn(arena, stmt, 3),
            .revision = try sqlite.copyColumn(arena, stmt, 4),
        };
    }
};

pub fn similar(project: Project, registry: ?Registry, request: SimilarQuery) ![]const SimilarMatch {
    return sync.query([]const SimilarMatch, project, similarRows, .{ project, registry, request });
}

fn similarRows(db: *sql.sqlite3, project: Project, registry: ?Registry, request: SimilarQuery) ![]const SimilarMatch {
    const arena = project.arena;
    var ranked: std.PriorityQueue(SimilarMatch, void, SimilarMatch.weakest) = .empty;
    const query = try ContextQuery.parse(arena, request.title);
    var scorer = try ContextQuery.Scorer.init(query, try ftsApi(db));
    defer scorer.deinit();
    const stmt = try prepare(db, if (request.files.len == 0)
        \\SELECT r.id, r.title, r.kind, r.status, r.revision, NULL
        \\FROM docs CROSS JOIN records r ON r.doc = docs.rowid
        \\WHERE docs MATCH ?1 AND r.disposition IS NULL AND r.id IS NOT ?3 AND (?4 IS NULL OR r.kind = ?4)
    else
        \\WITH hits(doc, path) AS (
        \\  SELECT rowid, NULL FROM docs WHERE docs MATCH ?1
        \\  UNION
        \\  SELECT doc, path FROM files WHERE path IN (SELECT value FROM json_each(?2))
        \\)
        \\SELECT r.id, r.title, r.kind, r.status, r.revision, group_concat(h.path, char(10) ORDER BY h.path)
        \\FROM hits h JOIN records r ON r.doc = h.doc
        \\WHERE r.disposition IS NULL AND r.id IS NOT ?3 AND (?4 IS NULL OR r.kind = ?4)
        \\GROUP BY r.doc
    );
    defer _ = sql.sqlite3_finalize(stmt);
    const kind: ?Str = if (request.kind) |k| @tagName(k) else null;
    const files_json = try std.json.Stringify.valueAlloc(arena, request.files, .{});
    try sqlite.bindAll(stmt, .{ try query.expression(), files_json, request.exclude, kind });
    const replacements: Replacements = if (request.kind == .task) .{} else try ReplacementRows.readLinks(db, arena);
    while (try step(stmt)) {
        const id = try column(stmt, 0);
        if (replacements.by_predecessor.contains(id)) continue;
        const paths = try optionalColumn(stmt, 5);
        const full = ranked.items.len == request.limit;
        var hit = try scorer.scoreTitle(id, try column(stmt, 1), !full);
        if (full) {
            const worst = ranked.peek() orelse continue;
            const order = worst.compare(if (paths != null) .file else hit.priority, hit.score);
            if (order == .gt or (order == .eq and !mem.lessThan(u8, id, worst.id))) continue;
            hit = try scorer.explainTitle(id);
        }
        if (paths) |text| {
            hit.priority = .file;
            var files = mem.tokenizeScalar(u8, text, '\n');
            while (files.next()) |path| try hit.reasons.append(arena, try arena.print("file {s}", .{path}));
        }
        if (hit.reasons.items.len == 0) continue;
        var match = try SimilarMatch.fromRow(arena, stmt);
        match.reasons = hit.reasons.items;
        match.priority = hit.priority;
        match.score = hit.score;
        if (full) _ = ranked.pop();
        try ranked.push(arena, match);
    }

    const inbox = registry orelse return ranked.items;
    const items = try Suggestion.list(inbox, project.id, .{ .box = .inbox, .kind = request.kind });
    var last_match: std.StringHashMapUnmanaged(usize) = .empty;
    for (request.files) |path| try last_match.put(arena, path, 0);
    for (items, 1..) |*item, i| {
        if (mem.eql(u8, item.id, request.exclude_suggestion orelse "")) continue;
        var hit = try scorer.scoreTitle(item.id, item.title, true);
        if (last_match.count() != 0) {
            for ((try item.asRecord(project)).files) |path| {
                const seen = last_match.getPtr(path) orelse continue;
                if (seen.* == i) continue;
                seen.* = i;
                hit.priority = .file;
                try hit.reasons.append(arena, try arena.print("file {s}", .{path}));
            }
        }
        if (hit.reasons.items.len == 0) continue;
        try ranked.push(arena, .{
            .id = item.id,
            .title = item.title,
            .type = item.type,
            .status = @tagName(item.state.status),
            .suggestion = item,
            .reasons = hit.reasons.items,
            .priority = hit.priority,
            .score = hit.score,
        });
    }
    return ranked.items;
}

pub fn copies(project: Project, ids: []const Str) ![]const SimilarMatch {
    return sync.query([]const SimilarMatch, project, copyRows, .{ project.arena, ids });
}

fn copyRows(db: *sql.sqlite3, arena: mem.Allocator, ids: []const Str) ![]const SimilarMatch {
    const stmt = try prepare(db,
        \\SELECT id, title, kind, status, revision FROM records
        \\WHERE id IN (SELECT value FROM json_each(?))
    );
    defer _ = sql.sqlite3_finalize(stmt);
    try bind(stmt, 1, try std.json.Stringify.valueAlloc(arena, ids, .{}));
    const replacements = try ReplacementRows.readLinks(db, arena);
    var records: std.ArrayList(SimilarMatch) = .empty;
    while (try step(stmt)) {
        if (replacements.by_predecessor.contains(try column(stmt, 0))) continue;
        try records.append(arena, try SimilarMatch.fromRow(arena, stmt));
    }
    return records.items;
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
    const fts = try ftsApi(db);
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
    const reader = try metadata.Rows.init(db, metadata.selects);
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
    if (weighted and !recall_query.weigh(query.*, entries.values())) return .{ .order = &.{}, .omitted = 0 };
    if (long_query) try addRelevance(db, expression, &entries, bonuses.items);
    const replacements: Replacements = for (entries.values()) |*entry| {
        if (entry.kind() == .rule) break try ReplacementRows.read(db, arena);
    } else if (has_links) try ReplacementRows.readLinks(db, arena) else .{};
    var ranked = try retrieval.rank(arena, entries, replacements, request.file, request.budget, .{ .rows = reader, .scorer = &scorer }, single);
    if (long_query and unfiltered and ranked.order.len != 0)
        ranked.unmatched = try recall_query.measureOverlap(query.*, entries.values(), ranked.order, try recordCount(db));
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

pub fn openSnapshot(project: Project) !*sql.sqlite3 {
    return begin(try cachePath(project), .read_only);
}

fn readCache(project: Project, ids: []const Str) !Cache {
    if (ids.len == 0) return &.{};
    const db = try openSnapshot(project);
    defer _ = sql.sqlite3_close(db);
    const arena = project.arena;
    const rows = try arena.alloc(?Cached, ids.len);
    @memset(rows, null);
    const stmt = try prepare(db, "SELECT id, stamp, revision, markdown FROM records LEFT JOIN content USING(doc) WHERE id BETWEEN ?1 AND ?2");
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ ids[0], ids[ids.len - 1] });
    var cursor: usize = 0;
    while (try step(stmt)) {
        const id = try column(stmt, 0);
        const i = Catalog.lookup(ids, id, &cursor) orelse continue;
        rows[i] = .{
            .stamp = if (try optionalColumn(stmt, 1)) |s| try arena.dupe(u8, s) else null,
            .revision = try arena.dupe(u8, try column(stmt, 2)),
            .text = try arena.dupe(u8, try column(stmt, 3)),
        };
    }
    return rows;
}

pub fn begin(path: [:0]const u8, mode: sqlite.Mode) !*sql.sqlite3 {
    return (try open(path, mode)).db;
}

pub fn open(path: [:0]const u8, mode: sqlite.Mode) !struct { db: *sql.sqlite3, created: bool } {
    var db: ?*sql.sqlite3 = null;
    errdefer _ = sql.sqlite3_close(db);
    if (!try sqlite.open(&db, path, mode)) return error.IndexFailed;
    const handle = db.?;
    try sqlite.exec(handle, if (sql.sqlite3_db_readonly(handle, "main") == 1)
        "BEGIN;"
    else
        "PRAGMA synchronous = NORMAL; BEGIN IMMEDIATE;");

    const ver = try sqlite.userVersion(handle);
    if (ver == schema_version) return .{ .db = handle, .created = false };
    if (ver == 25) {
        if (sql.sqlite3_db_readonly(handle, "main") == 0) try addGeneration(handle);
        return .{ .db = handle, .created = false };
    }
    if (mode != .create) return error.IndexFailed;
    if (ver != 0 or try sqlite.hasSchema(handle)) return error.CorruptIndex;
    try sqlite.exec(handle,
        \\CREATE VIRTUAL TABLE docs USING fts5(markdown, id, parts, tokenize='porter', content='', contentless_delete=1);
        \\CREATE VIRTUAL TABLE spelling USING fts5(words, tokenize='ascii', content='', contentless_delete=1, detail='none');
        \\CREATE VIRTUAL TABLE vocabulary USING fts5vocab(spelling, 'row');
        \\CREATE TABLE records(doc INTEGER PRIMARY KEY, id TEXT UNIQUE, revision TEXT, stamp TEXT, title TEXT, kind TEXT, status TEXT, slug TEXT, verified TEXT, created TEXT NOT NULL, updated TEXT NOT NULL, subject TEXT, workflow TEXT, checked_files TEXT, disposition TEXT, statement TEXT NOT NULL);
        \\CREATE TABLE conditions(doc INTEGER, position INTEGER, name TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE TABLE metrics(doc INTEGER, position INTEGER, name TEXT NOT NULL, value REAL NOT NULL, unit TEXT, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE TABLE plans(doc INTEGER NOT NULL, position INTEGER NOT NULL, watch TEXT, prerequisite TEXT, due TEXT, PRIMARY KEY(doc,position)) WITHOUT ROWID;
        \\CREATE INDEX plans_watch ON plans(watch,doc);
        \\CREATE INDEX plans_due ON plans(due,doc) WHERE due IS NOT NULL;
        \\CREATE TABLE properties(doc INTEGER, name TEXT, value TEXT NOT NULL, PRIMARY KEY(doc, name)) WITHOUT ROWID;
        \\CREATE VIEW subjects AS SELECT DISTINCT subject AS path FROM records WHERE subject IS NOT NULL;
        \\CREATE TABLE content(doc INTEGER PRIMARY KEY, markdown TEXT, spans BLOB, updated_key INTEGER);
        \\CREATE TABLE sections(doc INTEGER, position INTEGER, heading TEXT, level INTEGER, start INTEGER, body INTEGER, end INTEGER, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE TABLE files(doc INTEGER, position INTEGER, path TEXT, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE TABLE tags(doc INTEGER, position INTEGER, tag TEXT, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE TABLE links(doc INTEGER, position INTEGER, kind TEXT, target TEXT, line INTEGER, revision TEXT, supersedes INTEGER, contradicts INTEGER, is_constraint INTEGER, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE INDEX records_subject ON records(subject, doc) WHERE subject IS NOT NULL;
        \\CREATE INDEX note_identity ON properties(name,value,doc);
        \\CREATE INDEX conditions_key ON conditions(name, value, doc);
        \\CREATE INDEX records_created ON records(created, id);
        \\CREATE INDEX records_updated ON records(updated, id);
        \\CREATE INDEX files_path ON files(path, doc);
        \\CREATE INDEX links_target ON links(target, doc);
        \\CREATE INDEX links_supersedes ON links(target, doc) WHERE supersedes;
        \\CREATE INDEX records_slug ON records(slug) WHERE slug IS NOT NULL;
        \\CREATE INDEX records_kind_status ON records(kind, status);
        \\CREATE INDEX tags_tag ON tags(tag, doc);
    );
    try addGeneration(handle);
    return .{ .db = handle, .created = true };
}

fn addGeneration(db: *sql.sqlite3) !void {
    try sqlite.exec(db, std.fmt.comptimePrint(
        \\CREATE TABLE generation(token BLOB NOT NULL);
        \\INSERT INTO generation VALUES(randomblob(16));
        \\PRAGMA user_version = {d};
    , .{schema_version}));
}

pub const Change = union(enum) { put: Record, remove: Str };

pub fn updateRecord(db: *sql.sqlite3, arena: mem.Allocator, change: Change) !void {
    const doc = blk: {
        const lookup = try prepare(db, "SELECT doc FROM records WHERE id = ?");
        defer _ = sql.sqlite3_finalize(lookup);
        try bind(lookup, 1, if (change == .put) change.put.summary.id else change.remove);
        break :blk if (try step(lookup)) sql.sqlite3_column_int64(lookup, 0) else null;
    };
    try apply(db, arena, .{
        .remove = if (doc) |id| &.{id} else &.{},
        .put = if (change == .put) &.{.{ .record = &change.put }} else &.{},
    });
}

pub fn apply(db: *sql.sqlite3, arena: mem.Allocator, changes: Changes) !void {
    if (sql.sqlite3_db_readonly(db, "main") == 1) {
        if (changes.put.len != 0 or changes.remove.len != 0) return error.IndexFailed;
        return;
    }
    if (changes.remove.len != 0 or changes.put.len != 0)
        try sqlite.exec(db, "UPDATE generation SET token = randomblob(16)");
    if (changes.remove.len != 0) for ([_][:0]const u8{
        "DELETE FROM docs WHERE rowid = ?",
        "DELETE FROM spelling WHERE rowid = ?",
        "DELETE FROM records WHERE doc = ?",
        "DELETE FROM content WHERE doc = ?",
        "DELETE FROM sections WHERE doc = ?",
        "DELETE FROM conditions WHERE doc = ?",
        "DELETE FROM metrics WHERE doc = ?",
        "DELETE FROM plans WHERE doc = ?",
        "DELETE FROM properties WHERE doc = ?",
        "DELETE FROM files WHERE doc = ?",
        "DELETE FROM tags WHERE doc = ?",
        "DELETE FROM links WHERE doc = ?",
    }) |text| {
        const remove = try prepare(db, text);
        defer _ = sql.sqlite3_finalize(remove);
        for (changes.remove) |doc| try sqlite.run(remove, .{doc});
    };
    if (changes.restamp.len != 0) {
        const update = try prepare(db, "UPDATE records SET stamp = ? WHERE doc = ?");
        defer _ = sql.sqlite3_finalize(update);
        for (changes.restamp) |r| try sqlite.run(update, .{ r.stamp, r.doc });
    }
    if (changes.put.len != 0) {
        const fields = try metadata.Rows.init(db, metadata.inserts);
        defer fields.deinit();
        const insert_record = try prepare(db, "INSERT INTO records(id, revision, stamp, title, kind, status, slug, verified, created, updated, subject, workflow, checked_files, disposition, statement) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)");
        defer _ = sql.sqlite3_finalize(insert_record);
        const insert_plan = try prepare(db, "INSERT INTO plans VALUES(?,?,?,?,?)");
        defer _ = sql.sqlite3_finalize(insert_plan);
        var buffer: std.ArrayList(u8) = .empty;
        defer buffer.deinit(arena);
        const insert_doc = try prepare(db, "INSERT INTO docs(rowid, markdown, id, parts) VALUES (?, ?, ?, ?)");
        defer _ = sql.sqlite3_finalize(insert_doc);
        const insert_spelling = try prepare(db, "INSERT INTO spelling(rowid, words) VALUES (?, ?)");
        defer _ = sql.sqlite3_finalize(insert_spelling);
        for (changes.put) |item| {
            const record = item.record.*;
            const s = record.summary;
            try spelling.collect(arena, &buffer, record);
            try sqlite.run(insert_record, .{ s.id, s.revision, item.stamp, s.title, @tagName(s.type), s.status, s.slug, record.verified, s.created, s.updated, record.subject, try workflowColumn(arena, record), try checkedFilesColumn(arena, record), if (s.disposition) |v| @tagName(v) else null, record.statement.bytes });
            const doc = sql.sqlite3_last_insert_rowid(db);
            try sqlite.run(insert_spelling, .{ doc, buffer.items });
            try check(sql.sqlite3_clear_bindings(insert_spelling));
            for (record.actions, 0..) |action, i| {
                if (action.period() != .future) continue;
                if (!action.statement.eql(record.statement)) continue;
                var watch: ?Str = null;
                var prerequisite: ?Str = null;
                if (action.trigger) |trigger| switch (trigger) {
                    .changed => |c| watch = c.name,
                    .closed => |id| prerequisite = id,
                };
                try sqlite.run(insert_plan, .{ doc, i, watch, prerequisite, action.due });
            }
            const searchable = if (record.updated_key == 0 and record.actions.len == 0) record.text else blk: {
                try buffer.resize(arena, record.text.len);
                @memcpy(buffer.items, record.text);
                if (record.updated_key != 0) @memset(buffer.items[record.updated_key..][0.."UPDATED".len], ' ');
                if (record.actions.len != 0) for (record.properties) |prop| {
                    if (!mem.eql(u8, prop.key, "ACTION")) continue;
                    const start = @intFromPtr(prop.span.ptr) - @intFromPtr(record.text.ptr);
                    @memset(buffer.items[start..][0..mem.trimEnd(u8, prop.span, "\r\n").len], ' ');
                };
                break :blk buffer.items;
            };
            const parts = try ContextQuery.identifierParts(arena, searchable);
            try sqlite.run(insert_doc, .{ doc, searchable, s.id, parts });
            try check(sql.sqlite3_clear_bindings(insert_doc));
            try fields.insert(doc, record, try preview.layout(arena, record, searchable));
        }
    }
}

fn write(path: [:0]const u8, loader: *Catalog.Loader) !void {
    const db = try begin(path, .create);
    defer _ = sql.sqlite3_close(db);
    try apply(db, loader.project.arena, try Changes.detect(db, loader));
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
        if (i == 1) {
            try project.meta.deleteTree(project.io, "cache");
            try project.meta.writeFile(project.io, .{ .sub_path = "cache", .data = "" });
        }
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

test "limited similar search preserves score, ID tie breaks and file explanations" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    _ = try project.createRecord(null, "Pilot", .fact, "");
    const left = try project.createRecord(null, "Pilot rollout", .fact, "");
    const right = try project.createRecord(null, "Pilot rollout", .fact, "");
    const file = try project.createRecord(null, "Settings", .fact, "- FILES: src/main.zig\n");
    _ = try sync.refresh(project, &.{});
    const query: SimilarQuery = .{ .title = "pilot rollout", .limit = 1 };
    const best = try similar(project, null, query);
    try testing.expectEqual(1, best.len);
    try testing.expectEqualStrings(if (mem.lessThan(u8, left.id, right.id)) left.id else right.id, best[0].id);
    try testing.expectEqual(2, best[0].reasons.len);
    var filtered = query;
    filtered.files = &.{"src/main.zig"};
    const by_file = try similar(project, null, filtered);
    try testing.expectEqual(1, by_file.len);
    try testing.expectEqualStrings(file.id, by_file[0].id);
    try testing.expectEqualStrings("file src/main.zig", by_file[0].reasons[0]);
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
    const db = try begin(try cachePath(project), .existing);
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
    const db = try begin(try cachePath(project), .existing);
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
    const db = try begin(try cachePath(project), .existing);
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
        try testing.expect(try sqlite.hasIndex(db, name));
    }
}

test "a failed index replacement leaves the saved file and the previous snapshot intact" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    _ = try sync.refresh(project, &.{});
    const task = try project.createRecord(null, "Keep the original", .task, "- FILES: example.zig\n- VERIFIED: 2026-12-10\n");
    const path = try cachePath(project);
    {
        const db = try begin(path, .existing);
        defer _ = sql.sqlite3_close(db);
        try sqlite.exec(db, "CREATE TRIGGER reject_content BEFORE INSERT ON content BEGIN SELECT RAISE(ABORT, 'fail'); END; COMMIT");
    }

    const closed = try TestProject.completeTask(project, task);
    try testing.expectEqualDeep(closed, (try project.read(task.id)).summary);
    try testing.expectError(error.IndexFailed, sync.refresh(project, &.{}));
    try testing.expectError(error.IndexFailed, search(project, .{ .text = "original" }));
    try testing.expectEqualStrings(task.revision, cached(project, &.{task.id}).?[0].?.revision);
    {
        const db = try begin(path, .existing);
        defer _ = sql.sqlite3_close(db);
        try sqlite.exec(db, "DROP TRIGGER reject_content; COMMIT");
    }

    const current = try search(project, .{ .file = "example.zig" });
    try testing.expectEqualDeep(closed, current.matches[0].record);
    try testing.expectEqualDeep(Changes.Summary{}, try sync.refresh(project, &.{}));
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

    const db_path = try cachePath(project);
    for ([_][:0]const u8{ "DROP TABLE records; PRAGMA user_version = 8", "DROP TABLE records; PRAGMA user_version = 0" }) |version| {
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
    try write(db_path, &loader);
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
    const db_path = try cachePath(project);
    try write(db_path, &initial);
    var scan = try Catalog.scan(project, .search);
    scan.now = later;
    try write(db_path, &scan);
    for (scan.slots) |slot| try testing.expect(slot == .checked);

    const path = try alloc.print("{s}/RECORD.md", .{one.id});
    try project.records.?.writeFile(io, .{ .sub_path = path, .data = try TestProject.published(alloc, one.id, "# Longer marker\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n") });
    scan = try Catalog.scan(project, .search);
    scan.now = later;
    try write(db_path, &scan);
    for (scan.ids, scan.slots) |id, slot|
        try testing.expect(if (mem.eql(u8, id, one.id)) slot == .loaded else slot == .checked);
    try testing.expectEqualStrings(one.id, (try search(project, .{ .text = "longer" })).matches[0].record.id);
}

test "indexed verification conditions preserve manual text and distinguish repeated checks" {
    const testing = std.testing;
    const verification = @import("../storage/verification.zig");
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
    const rows = try metadata.Rows.init(db, metadata.selects);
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

    const db_path = try cachePath(project);
    var loader = try Catalog.scan(project, .search);
    loader.now.nanoseconds = 0;
    try write(db_path, &loader);
    const warm = try collectMode(project, .{ .file = "build.zig" }, true);
    for (loader.slots) |slot| try testing.expect(slot.loaded.record == null);
    try testing.expectEqualStrings(task.id, warm.order[0].id);
    try testing.expectEqualDeep((try project.read(task.id)).links, warm.order[0].links);
    try testing.expectEqualStrings(task.id, (try search(project, .{ .text = "evidence" })).matches[1].record.id);

    const edited = try alloc.print("# New title\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n- SOURCE: {s}\n- FILES: next.zig\n- TAGS: new\n", .{related.id});
    try project.records.?.writeFile(io, .{ .sub_path = path, .data = try TestProject.published(alloc, task.id, edited) });
    try testing.expectEqual(2, (try search(project, .{ .text = "wheels" })).matches.len);
    try testing.expectEqualDeep(Changes.Summary{ .updated = 1 }, try sync.refresh(project, &.{task.id}));
    try testing.expectEqual(0, (try search(project, .{ .text = "wheels", .file = "build.zig" })).matches.len);
    const changed = try search(project, .{ .file = "next.zig" });
    try testing.expectEqual(2, changed.matches.len);
    try testing.expectEqualDeep((try project.read(task.id)).summary, changed.matches[0].record);
    try testing.expectEqualStrings(related.id, changed.matches[1].record.id);
    var db: ?*sql.sqlite3 = null;
    try check(sql.sqlite3_open_v2(db_path, &db, sql.SQLITE_OPEN_READWRITE, null));
    try check(sql.sqlite3_exec(db, "UPDATE sections SET end = 999999", null, null, null));
    try check(sql.sqlite3_close(db));
    try testing.expectEqualDeep(changed.matches[0].record, (try search(project, .{ .text = "title" })).matches[0].record);

    try project.records.?.deleteTree(io, task.id);
    try testing.expectEqualDeep(Changes.Summary{ .removed = 1 }, try sync.refresh(project, &.{task.id}));
    try testing.expectEqual(@as(usize, 1), (try search(project, .{ .text = "background", .file = "next.zig" })).matches.len);
}

const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const Project = @import("../storage/Project.zig");
const Registry = @import("../storage/Registry.zig");
const Connections = @import("../storage/Connections.zig");
const Suggestion = @import("../storage/Suggestion.zig");
const Record = @import("../model/Record.zig");
const Replacements = @import("../engine/Replacements.zig");
const ContextQuery = @import("ContextQuery.zig");
const sync = @import("sync.zig");
const diagnostic = @import("../model/diagnostics.zig").diagnostic;
const Str = []const u8;

pub const Duplicate = struct { id: Str, title: Str };

pub fn duplicates(project: Project, registry: ?Registry, title: Str, kind: Record.Kind, files: []const Str) ![]const Duplicate {
    return sync.query([]const Duplicate, project, duplicateRows, .{ project, registry, title, kind, files });
}

fn duplicateRows(db: *sql.sqlite3, project: Project, registry: ?Registry, title: Str, kind: Record.Kind, files: []const Str) ![]const Duplicate {
    const arena = project.arena;
    const query = try ContextQuery.parse(arena, title);
    const replacements: Replacements = if (kind == .task) .{} else try sync.ReplacementRows.readLinks(db, arena);
    const stmt = try sqlite.prepare(db,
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
    while (try sqlite.step(stmt)) {
        if (replacements.by_predecessor.contains(try sqlite.column(stmt, 0))) continue;
        const candidate = try sqlite.column(stmt, 1);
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
                    if (Record.contains(files, path)) break;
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
            .type = std.meta.stringToEnum(Record.Kind, try sqlite.column(stmt, 2)) orelse return error.CorruptIndex,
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
    var scorer = try ContextQuery.Scorer.init(query, try ContextQuery.ftsApi(db));
    defer scorer.deinit();
    const stmt = try sqlite.prepare(db, if (request.files.len == 0)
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
    const replacements: Replacements = if (request.kind == .task) .{} else try sync.ReplacementRows.readLinks(db, arena);
    while (try sqlite.step(stmt)) {
        const id = try sqlite.column(stmt, 0);
        if (replacements.by_predecessor.contains(id)) continue;
        const paths = try sqlite.optionalColumn(stmt, 5);
        const full = ranked.items.len == request.limit;
        var hit = try scorer.scoreTitle(id, try sqlite.column(stmt, 1), !full);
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

fn copies(project: Project, ids: []const Str) ![]const SimilarMatch {
    return sync.query([]const SimilarMatch, project, copyRows, .{ project.arena, ids });
}

fn copyRows(db: *sql.sqlite3, arena: mem.Allocator, ids: []const Str) ![]const SimilarMatch {
    const stmt = try sqlite.prepare(db,
        \\SELECT id, title, kind, status, revision FROM records
        \\WHERE id IN (SELECT value FROM json_each(?))
    );
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bind(stmt, 1, try std.json.Stringify.valueAlloc(arena, ids, .{}));
    const replacements = try sync.ReplacementRows.readLinks(db, arena);
    var records: std.ArrayList(SimilarMatch) = .empty;
    while (try sqlite.step(stmt)) {
        if (replacements.by_predecessor.contains(try sqlite.column(stmt, 0))) continue;
        try records.append(arena, try SimilarMatch.fromRow(arena, stmt));
    }
    return records.items;
}

pub const Request = struct {
    selection: Registry.Selection,
    query: SimilarQuery,
    limit: ?usize,
    external: ?Project = null,
};

const Location = struct {
    root: Str,
    branch: ?Str = null,
    checked: bool = false,
    key: ?Str = null,

    pub fn jsonStringify(loc: Location, writer: *std.json.Stringify) !void {
        try writer.write(.{ .root = loc.root, .branch = loc.branch });
    }
};

const Revision = struct {
    hit: SimilarMatch,
    locations: std.ArrayList(*Location) = .empty,

    pub fn jsonStringify(rev: Revision, writer: *std.json.Stringify) !void {
        const h = rev.hit;
        try writer.write(.{
            .revision = h.revision.?,
            .title = h.title,
            .type = h.type,
            .status = h.status,
            .reasons = h.reasons,
            .locations = rev.locations.items,
        });
    }
};

pub const Match = struct {
    project: struct { id: Str, local: bool },
    best: SimilarMatch,
    revisions: std.ArrayList(Revision) = .empty,

    fn add(m: *Match, arena: mem.Allocator, hit: SimilarMatch, loc: *Location) !void {
        for (m.revisions.items) |*rev| {
            if (mem.eql(u8, rev.hit.revision.?, hit.revision.?)) return rev.locations.append(arena, loc);
        }
        var rev: Revision = .{ .hit = hit };
        try rev.locations.append(arena, loc);
        if (hit.stronger(m.best)) {
            m.best = hit;
            try m.revisions.insert(arena, 0, rev);
        } else try m.revisions.append(arena, rev);
    }

    fn before(_: void, a: Match, b: Match) bool {
        if (a.best.stronger(b.best)) return true;
        if (b.best.stronger(a.best)) return false;
        if (a.project.local != b.project.local) return a.project.local;
        const order = mem.order(u8, a.project.id, b.project.id);
        if (order != .eq) return order == .lt;
        return mem.lessThan(u8, a.best.id, b.best.id);
    }

    pub fn jsonStringify(m: Match, writer: *std.json.Stringify) !void {
        const h = m.best;
        try writer.write(.{
            .id = h.id,
            .title = h.title,
            .type = h.type,
            .status = h.status,
            .scope = if (h.suggestion != null) @as(Str, "inbox") else "record",
            .reasons = h.reasons,
            .project = m.project,
            .revisions = m.revisions.items,
        });
    }
};

const Skipped = struct { project: ?Str, root: ?Str, reason: Str };
pub const Result = struct { matches: []const Match, skipped: []const Skipped };

const Collector = struct {
    arena: mem.Allocator,
    query: SimilarQuery,
    exclude_project: Str,
    matches: std.ArrayList(Match) = .empty,
    local_records: std.StringArrayHashMapUnmanaged(usize) = .empty,
    worktrees: std.ArrayList(*Location) = .empty,
    skipped: std.ArrayList(Skipped) = .empty,

    fn skip(c: *Collector, id: ?Str, root: ?Str, err: anyerror) !void {
        if (err == error.OutOfMemory) return err;
        try c.skipped.append(c.arena, .{ .project = id, .root = root, .reason = @errorName(err) });
        const reason = switch (err) {
            error.Ambiguous => "several checkouts are available",
            error.ProjectUnavailable => "checkout unavailable",
            error.RegistryUnavailable => "registry unavailable",
            else => @errorName(err),
        };
        diagnostic(.yellow, "Incomplete results for {s} ({s}).", .{ root orelse id orelse "local project", reason });
    }

    fn collect(c: *Collector, p: Project, inbox: ?Registry, local: bool, key: ?Str) !void {
        var query = c.query;
        if (!mem.eql(u8, p.id, c.exclude_project)) query.exclude = null;
        const hits = similar(p, inbox, query) catch |err| {
            if (local and key == null) return err;
            return c.skip(p.id, p.path, err);
        };
        const loc = try c.arena.create(Location);
        loc.* = .{ .root = p.path, .key = key };
        if (local) try c.worktrees.append(c.arena, loc);
        for (hits) |hit| {
            var i = c.matches.items.len;
            if (local and hit.suggestion == null) {
                const entry = try c.local_records.getOrPut(c.arena, hit.id);
                if (entry.found_existing) i = entry.value_ptr.* else entry.value_ptr.* = i;
            }
            if (i == c.matches.items.len) try c.matches.append(c.arena, .{
                .project = .{ .id = p.id, .local = local },
                .best = hit,
            });
            if (hit.suggestion == null) try c.matches.items[i].add(c.arena, hit, loc);
        }
    }

    fn addCopies(c: *Collector, r: Registry, current: Project, matches: []Match) !void {
        const missing = &c.local_records;
        for (c.worktrees.items) |loc| {
            missing.clearRetainingCapacity();
            records: for (matches, 0..) |m, i| {
                if (!m.project.local or m.best.suggestion != null) continue;
                for (m.revisions.items) |rev| {
                    if (mem.indexOfScalar(*Location, rev.locations.items, loc) != null) continue :records;
                }
                try missing.put(c.arena, m.best.id, i);
            }
            if (missing.count() == 0) continue;
            const p = if (loc.key) |key| try r.checkout(current.id, loc.root, key) orelse {
                try c.skip(current.id, loc.root, error.ProjectUnavailable);
                continue;
            } else current;
            defer if (loc.key != null) p.close();
            const found = copies(p, missing.keys()) catch |err| {
                try c.skip(p.id, p.path, err);
                continue;
            };
            for (found) |record| try matches[missing.get(record.id).?].add(c.arena, record, loc);
        }
    }
};

pub fn find(init: std.process.Init, current: ?Project, registry: ?Registry, request: Request) !Result {
    const arena = init.arena.allocator();
    const selection = request.selection;
    const here = if (current) |p| p.id else null;
    const external_id = if (request.external) |p| p.id else null;
    const limit = request.limit orelse 10;
    var c: Collector = .{ .arena = arena, .query = request.query, .exclude_project = external_id orelse here orelse "" };
    var mode = selection.mode orelse .local;
    if (selection.mode == null and here != null and registry != null)
        mode = if (try registry.?.searchScope(current.?, null) == .connected) .connected else .worktrees;
    if ((mode == .connected or mode == .worktrees) and here == null) return error.NoProject;
    if (current != null and (mode != .projects or selection.projects.contains(here orelse ""))) {
        const trees: []const Registry.Worktree = if (mode != .local and registry != null)
            try registry.?.worktrees(current.?)
        else
            &.{};
        if (trees.len == 0) c.query.limit = limit;
        try c.collect(current.?, registry, true, null);
        if (registry == null) try c.skip(here, current.?.path, error.RegistryUnavailable);
        for (trees) |tree| {
            const p = try registry.?.checkout(here.?, tree.path, tree.key) orelse {
                try c.skip(here, tree.path, error.ProjectUnavailable);
                continue;
            };
            defer p.close();
            try c.collect(p, null, true, tree.key);
        }
    }
    if (registry) |r| {
        c.query.limit = limit;
        const targets: []const Str = switch (mode) {
            .local, .worktrees => &.{},
            .projects => selection.projects.keys(),
            .connected => try (try Connections.load(current.?)).targets(current.?),
            .global => try r.projectIds(),
        };
        for (targets) |id| {
            if (mem.eql(u8, here orelse "", id)) continue;
            const resolved = mem.eql(u8, id, external_id orelse "");
            const p = if (resolved) request.external.? else r.resolve(id) catch |err| {
                try c.skip(id, null, err);
                continue;
            };
            defer if (!resolved) p.close();
            try c.collect(p, null, false, null);
        }
    }
    mem.sort(Match, c.matches.items, {}, Match.before);
    const matches = c.matches.items[0..@min(limit, c.matches.items.len)];
    if (c.worktrees.items.len > 1) try c.addCopies(registry.?, current.?, matches);
    for (matches) |m| {
        for (m.revisions.items) |rev| {
            for (rev.locations.items) |loc| {
                if (loc.checked) continue;
                loc.branch = Project.gitBranch(arena, init.io, loc.root);
                loc.checked = true;
            }
        }
    }
    return .{ .matches = matches, .skipped = c.skipped.items };
}

test "limited similar search preserves score, ID tie breaks and file explanations" {
    const testing = std.testing;
    var tmp: @import("../TestProject.zig") = undefined;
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

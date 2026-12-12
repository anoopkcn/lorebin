const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const sql = @import("sqlite");
const Project = @import("Project.zig");
const Catalog = @import("Catalog.zig");
const Record = @import("Record.zig");
const ContextQuery = @import("ContextQuery.zig");
const Str = []const u8;

const Line = struct { number: usize, text: Str };
const metadata = @import("metadata.zig");
const sqlite = @import("sqlite.zig");
const prepare = sqlite.prepare;
const check = sqlite.check;
const step = sqlite.step;
const bind = sqlite.bind;
const column = sqlite.column;
const optionalColumn = sqlite.optionalColumn;
const schema_version: c_int = 5;
pub const max_stamp_len = 128;

pub const Match = struct { record: Record.Summary, lines: []const Line };

const Ranked = struct {
    rank: f64,
    match: Match,

    fn before(_: void, a: Ranked, b: Ranked) bool {
        if (a.rank != b.rank) return a.rank < b.rank;
        return mem.lessThan(u8, a.match.record.id, b.match.record.id);
    }
};

pub const Cached = struct { stamp: ?Str, revision: Str, text: Str };

pub const Cache = struct { rows: []const ?Cached, extra: bool };

const racy_ns = 2 * std.time.ns_per_s;

pub fn stamp(buf: *[max_stamp_len]u8, stat: Io.File.Stat, now: Io.Timestamp) ?Str {
    const settled = now.nanoseconds - racy_ns;
    if (stat.mtime.nanoseconds >= settled or stat.ctime.nanoseconds >= settled) return null;
    return std.fmt.bufPrint(buf, "{d}-{d}-{d}-{d}", .{
        stat.inode, stat.size, stat.mtime.nanoseconds, stat.ctime.nanoseconds,
    }) catch unreachable;
}

pub fn sameStamp(a: ?Str, b: ?Str) bool {
    if (a == null or b == null) return a == null and b == null;
    return mem.eql(u8, a.?, b.?);
}

pub fn cached(project: Project, ids: []const Str) ?Cache {
    const path = indexPath(project, false) catch return null;
    return readCache(project.arena, path, ids) catch null;
}

pub fn store(loader: *Catalog.Loader) !void {
    const project = loader.project;
    const path = try indexPath(project, true);
    write(path, loader) catch |err| switch (err) {
        error.CorruptIndex => {
            try removeIndex(project);
            try write(path, loader);
        },
        else => return err,
    };
}

pub fn search(project: Project, query: Str) ![]const Match {
    const arena = project.arena;
    var expression = std.Io.Writer.Allocating.init(arena);
    var words = mem.tokenizeAny(u8, query, " \t");
    while (words.next()) |word| {
        if (expression.written().len != 0) try expression.writer.writeAll(" OR ");
        try expression.writer.print("\"{s}\"", .{try mem.replaceOwned(u8, arena, word, "\"", "\"\"")});
    }

    return (try execute(project, .{ .search = expression.written() })).search;
}

pub const Context = struct {
    records: std.StringArrayHashMapUnmanaged(Record) = .empty,
    hits: []const ContextQuery.Hit = &.{},
};

const Request = struct { text: ?Str, file: ?Str };

const Query = union(enum) { search: Str, context: Request };
const Result = union(enum) { search: []const Match, context: Context };

pub fn context(project: Project, query: ?Str, file: ?Str) !Context {
    const result = execute(project, .{ .context = .{ .text = query, .file = file } }) catch |err| {
        if (query != null) return err;
        switch (err) {
            error.OutOfMemory, error.InvalidRecord, error.Ambiguous => return err,
            else => return .{ .records = (try Catalog.load(project)).records },
        }
    };
    return result.context;
}

fn execute(project: Project, query: Query) !Result {
    const path = try indexPath(project, true);
    var loader = try Catalog.scan(project, .search);
    for (0..2) |attempt| {
        for ([_]bool{ true, false }) |read_only| {
            const result = tryQuery(path, &loader, query, read_only) catch |err| {
                if (err != error.CorruptIndex) return err;
                if (attempt == 1) {
                    std.debug.print("SQLite index {s}: corrupt index\n", .{path});
                    return err;
                }
                try removeIndex(project);
                break;
            };
            if (result) |hits| return hits;
        }
    }
    unreachable;
}

fn indexPath(project: Project, create: bool) ![:0]const u8 {
    const cache = if (create)
        try project.meta.createDirPathOpen(project.io, "cache", .{ .open_options = .{ .follow_symlinks = false } })
    else
        try project.meta.openDir(project.io, "cache", .{ .follow_symlinks = false });
    defer cache.close(project.io);
    const dir = try cache.realPathFileAlloc(project.io, ".", project.arena);
    return try project.arena.printSentinel("{s}/index.sqlite", .{dir}, 0);
}

fn removeIndex(project: Project) !void {
    const cache = try project.meta.openDir(project.io, "cache", .{ .follow_symlinks = false });
    defer cache.close(project.io);
    for ([_]Str{ "index.sqlite", "index.sqlite-journal", "index.sqlite-wal", "index.sqlite-shm" }) |name| {
        cache.deleteFile(project.io, name) catch |err| if (err != error.FileNotFound) return err;
    }
}

fn tryQuery(path: [:0]const u8, loader: *Catalog.Loader, query: Query, read_only: bool) !?Result {
    var db: ?*sql.sqlite3 = null;
    defer _ = sql.sqlite3_close(db);
    errdefer if (db != null) {
        const code = sql.sqlite3_errcode(db);
        if (code != sql.SQLITE_OK and code != sql.SQLITE_CORRUPT and code != sql.SQLITE_NOTADB)
            std.debug.print("SQLite index {s}: {s}\n", .{ path, sql.sqlite3_errmsg(db) });
    };
    if (!try begin(&db, path, read_only)) return null;
    const state = try sync(db.?, loader, read_only);
    if (state == .stale) return null;
    const hits: Result = switch (query) {
        .search => |expression| .{ .search = try literalMatches(db.?, loader.project.arena, expression) },
        .context => |request| .{ .context = try contextMatches(db.?, loader.project, request) },
    };
    try check(sql.sqlite3_exec(db, "COMMIT", null, null, null));
    if (state == .restamp) write(path, loader) catch {};
    return hits;
}

fn contextMatches(db: *sql.sqlite3, project: Project, request: Request) !Context {
    const arena = project.arena;
    const query = try ContextQuery.parse(arena, request.text orelse "");
    for (query.terms.items) |*term| {
        if (!Project.isId(term.raw)) continue;
        const lookup = try prepare(db, "SELECT 1 FROM stamps WHERE id = ?");
        defer _ = sql.sqlite3_finalize(lookup);
        try bind(lookup, 1, term.raw);
        term.reference = try step(lookup);
    }
    var api: ?*sql.fts5_api = null;
    const get_api = try prepare(db, "SELECT fts5(?)");
    defer _ = sql.sqlite3_finalize(get_api);
    try check(sql.sqlite3_bind_pointer(get_api, 1, @ptrCast(&api), "fts5_api_ptr", null));
    _ = try step(get_api);
    const fts = api orelse return error.IndexFailed;
    var scorer = try ContextQuery.Scorer.init(query, fts);
    defer scorer.deinit();

    const has_links = blk: {
        const links = try prepare(db, "SELECT 1 FROM links LIMIT 1");
        defer _ = sql.sqlite3_finalize(links);
        break :blk try step(links);
    };
    const matches =
        \\WITH RECURSIVE hits(doc) AS (
        \\  SELECT rowid FROM docs WHERE docs MATCH ?
        \\  UNION SELECT rowid FROM stems WHERE stems MATCH ?
        \\)
    ;
    const direct = matches ++
        \\, direct(doc) AS (
        \\  SELECT doc FROM hits UNION SELECT doc FROM files WHERE path = ?
        \\)
    ;
    const related = direct ++
        \\, replacements(doc) AS (
        \\  SELECT doc FROM direct
        \\  UNION SELECT l.doc FROM replacements r JOIN stamps s ON s.doc = r.doc
        \\    JOIN links l ON l.target = s.id WHERE l.kind = 'SUPERSEDES'
        \\), wanted(doc) AS (
        \\  SELECT doc FROM replacements
        \\  UNION SELECT l.doc FROM direct d CROSS JOIN stamps s ON s.doc = d.doc CROSS JOIN links l ON l.target = s.id
        \\  UNION SELECT s.doc FROM direct d CROSS JOIN links l ON l.doc = d.doc CROSS JOIN stamps s ON s.id = l.target
        \\  UNION SELECT s.doc FROM replacements r CROSS JOIN links l ON l.doc = r.doc
        \\    CROSS JOIN stamps s ON s.id = l.target WHERE l.kind = 'SUPERSEDES'
        \\)
        \\SELECT w.doc, w.doc IN hits FROM wanted w CROSS JOIN stamps s ON s.doc = w.doc ORDER BY s.id
    ;
    const stmt = try prepare(db, if (has_links)
        related
    else if (request.file != null)
        direct ++ " SELECT doc, doc IN hits FROM direct"
    else
        matches ++ " SELECT doc, 1 FROM hits");
    defer _ = sql.sqlite3_finalize(stmt);
    try bind(stmt, 1, try query.expression(false));
    try bind(stmt, 2, try query.expression(true));
    if (request.file) |file| try bind(stmt, 3, file);
    const reader = try metadata.Rows.init(db, metadata.selects);
    defer reader.deinit();
    var result: Context = .{};
    var indices: std.ArrayList(usize) = .empty;
    while (try step(stmt)) {
        const record = try reader.read(arena, sql.sqlite3_column_int64(stmt, 0), has_links);
        if (sql.sqlite3_column_int(stmt, 1) != 0) try indices.append(arena, result.records.count());
        try result.records.putNoClobber(arena, record.summary.id, record);
    }
    result.hits = try scorer.scoreAll(project.io, fts, result.records.values(), indices.items);
    return result;
}

fn literalMatches(db: *sql.sqlite3, arena: mem.Allocator, expression: Str) ![]const Match {
    const stmt = try prepare(db,
        \\SELECT stamps.id, revision, title, kind, status, highlight(docs, 1, char(1), ''), rank, markdown
        \\FROM docs LEFT JOIN stamps ON stamps.doc = docs.rowid LEFT JOIN records USING(doc)
        \\WHERE docs MATCH ?
    );
    defer _ = sql.sqlite3_finalize(stmt);
    try bind(stmt, 1, expression);
    var ranked: std.ArrayList(Ranked) = .empty;
    while (try step(stmt)) {
        const summary = try metadata.summary(arena, stmt);
        var lines: std.ArrayList(Line) = .empty;
        var highlighted = mem.splitScalar(u8, try column(stmt, 5), '\n');
        var source = mem.splitScalar(u8, try column(stmt, 7), '\n');
        var number: usize = 0;
        while (source.next()) |line| {
            number += 1;
            const marked = highlighted.next() orelse return error.CorruptIndex;
            if (marked.len > line.len)
                try lines.append(arena, .{ .number = number, .text = try arena.dupe(u8, mem.trimEnd(u8, line, "\r")) });
        }
        try ranked.append(arena, .{
            .rank = sql.sqlite3_column_double(stmt, 6),
            .match = .{ .record = summary, .lines = lines.items },
        });
    }
    mem.sort(Ranked, ranked.items, {}, Ranked.before);
    const matches = try arena.alloc(Match, ranked.items.len);
    for (matches, ranked.items) |*match, entry| match.* = entry.match;
    return matches;
}

fn readCache(arena: mem.Allocator, path: [:0]const u8, ids: []const Str) !?Cache {
    var db: ?*sql.sqlite3 = null;
    defer _ = sql.sqlite3_close(db);
    if (!try begin(&db, path, true)) return null;
    const rows = try arena.alloc(?Cached, ids.len);
    @memset(rows, null);
    var extra = false;
    const stmt = try prepare(db.?, "SELECT d.id, s.stamp, s.revision, d.markdown FROM docs d LEFT JOIN stamps s ON s.doc = d.rowid");
    defer _ = sql.sqlite3_finalize(stmt);
    var cursor: usize = 0;
    while (try step(stmt)) {
        const id = try column(stmt, 0);
        const i = if (cursor < ids.len and mem.eql(u8, ids[cursor], id))
            cursor
        else
            std.sort.binarySearch(Str, ids, id, orderIds) orelse {
                extra = true;
                continue;
            };
        cursor = i + 1;
        if (rows[i] != null) {
            extra = true;
            continue;
        }
        rows[i] = .{
            .stamp = if (try optionalColumn(stmt, 1)) |s| try arena.dupe(u8, s) else null,
            .revision = try arena.dupe(u8, try column(stmt, 2)),
            .text = try arena.dupe(u8, try column(stmt, 3)),
        };
    }
    try check(sql.sqlite3_exec(db, "COMMIT", null, null, null));
    return .{ .rows = rows, .extra = extra };
}

fn orderIds(id: Str, item: Str) std.math.Order {
    return mem.order(u8, id, item);
}

fn write(path: [:0]const u8, loader: *Catalog.Loader) !void {
    var db: ?*sql.sqlite3 = null;
    defer _ = sql.sqlite3_close(db);
    _ = try begin(&db, path, false);
    _ = try sync(db.?, loader, false);
    try check(sql.sqlite3_exec(db, "COMMIT", null, null, null));
}

fn begin(db: *?*sql.sqlite3, path: [:0]const u8, read_only: bool) !bool {
    const flags = if (read_only)
        sql.SQLITE_OPEN_READONLY | sql.SQLITE_OPEN_NOFOLLOW
    else
        sql.SQLITE_OPEN_READWRITE | sql.SQLITE_OPEN_CREATE | sql.SQLITE_OPEN_NOFOLLOW;
    const open_rc = sql.sqlite3_open_v2(path, db, flags, null);
    if (read_only and open_rc == sql.SQLITE_CANTOPEN) return false;
    try check(open_rc);
    try check(sql.sqlite3_busy_timeout(db.*, 5000));
    try check(sql.sqlite3_exec(db.*, if (read_only)
        "PRAGMA trusted_schema = OFF; BEGIN;"
    else
        "PRAGMA trusted_schema = OFF; PRAGMA synchronous = NORMAL; BEGIN IMMEDIATE;", null, null, null));

    const ver = blk: {
        const s = try prepare(db.*.?, "PRAGMA user_version");
        defer _ = sql.sqlite3_finalize(s);
        break :blk if (try step(s)) sql.sqlite3_column_int(s, 0) else 0;
    };
    if (ver == schema_version) return true;
    if (read_only) return false;
    if (ver != 0 or blk: {
        const s = try prepare(db.*.?, "SELECT 1 FROM sqlite_master LIMIT 1");
        defer _ = sql.sqlite3_finalize(s);
        break :blk try step(s);
    }) return error.CorruptIndex;
    try check(sql.sqlite3_exec(db.*,
        \\CREATE VIRTUAL TABLE docs USING fts5(id, markdown);
        \\CREATE TABLE stamps(doc INTEGER PRIMARY KEY, id TEXT UNIQUE, revision TEXT, stamp TEXT);
        \\CREATE VIRTUAL TABLE stems USING fts5(words, tokenize='porter', content='', contentless_delete=1, detail=none);
        \\CREATE TABLE records(doc INTEGER PRIMARY KEY, title TEXT, kind TEXT, status TEXT, verified TEXT);
        \\CREATE TABLE sections(doc INTEGER, position INTEGER, heading TEXT, level INTEGER, start INTEGER, body INTEGER, end INTEGER, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE TABLE files(doc INTEGER, position INTEGER, path TEXT, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE INDEX files_path ON files(path, doc);
        \\CREATE TABLE tags(doc INTEGER, position INTEGER, tag TEXT, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE TABLE links(doc INTEGER, position INTEGER, kind TEXT, target TEXT, line INTEGER, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE INDEX links_target ON links(target, doc);
        \\PRAGMA user_version = 5;
    , null, null, null));
    return true;
}

const IndexState = enum { current, stale, restamp };

const Changes = struct {
    const Previous = struct { doc: i64, i: usize, revision: Str, stamp: ?Str };
    const Restamp = struct { doc: i64, stamp: ?Str };

    arena: mem.Allocator,
    current: []bool,
    remaining: usize,
    stale: std.ArrayList(i64) = .empty,
    restamp: std.ArrayList(Restamp) = .empty,

    fn keep(changes: *Changes, i: usize) void {
        changes.current[i] = true;
        changes.remaining -= 1;
    }

    fn checkRevisions(changes: *Changes, loader: *Catalog.Loader, pending: []const Previous) !void {
        try loader.loadRemaining(changes.current, changes.remaining);
        for (pending) |row| {
            const item = loader.loaded(row.i);
            if (item == null or !mem.eql(u8, item.?.revision, row.revision)) {
                try changes.stale.append(changes.arena, row.doc);
                continue;
            }
            changes.keep(row.i);
            if (!sameStamp(row.stamp, item.?.stamp))
                try changes.restamp.append(changes.arena, .{ .doc = row.doc, .stamp = item.?.stamp });
        }
        for (changes.current, 0..) |indexed, i| {
            if (!indexed and loader.loaded(i) == null) changes.keep(i);
        }
    }
};

fn sync(db: *sql.sqlite3, loader: *Catalog.Loader, read_only: bool) !IndexState {
    const arena = loader.project.arena;
    const keys = loader.ids;
    var changes: Changes = .{
        .arena = arena,
        .current = try arena.alloc(bool, keys.len),
        .remaining = keys.len,
    };
    @memset(changes.current, false);
    var pending: std.ArrayList(Changes.Previous) = .empty;
    const rows = try prepare(db, "SELECT doc, id, revision, stamp FROM stamps");
    defer _ = sql.sqlite3_finalize(rows);
    var cursor: usize = 0;
    while (try step(rows)) {
        const doc = sql.sqlite3_column_int64(rows, 0);
        const id = try column(rows, 1);
        const idx = if (cursor < keys.len and mem.eql(u8, keys[cursor], id))
            cursor
        else
            std.sort.binarySearch(Str, keys, id, orderIds);
        if (idx) |i| {
            cursor = i + 1;
            const stored = try optionalColumn(rows, 3);
            if (stored != null and loader.matches(i, stored.?)) {
                changes.keep(i);
            } else {
                try pending.append(arena, .{
                    .doc = doc,
                    .i = i,
                    .revision = try arena.dupe(u8, try column(rows, 2)),
                    .stamp = if (stored) |v| try arena.dupe(u8, v) else null,
                });
            }
            continue;
        }
        if (read_only) return .stale;
        try changes.stale.append(arena, doc);
    }
    if (changes.remaining != 0)
        try changes.checkRevisions(loader, pending.items);
    if (read_only) {
        if (changes.remaining != 0 or changes.stale.items.len != 0) return .stale;
        return if (changes.restamp.items.len > 0) .restamp else .current;
    }
    try applyChanges(db, loader, changes);
    return .current;
}

fn applyChanges(db: *sql.sqlite3, loader: *Catalog.Loader, changes: Changes) !void {
    const arena = changes.arena;
    if (changes.stale.items.len != 0) {
        for ([_][:0]const u8{
            "DELETE FROM stems WHERE rowid = ?",
            "DELETE FROM docs WHERE rowid = ?",
            "DELETE FROM stamps WHERE doc = ?",
            "DELETE FROM records WHERE doc = ?",
            "DELETE FROM sections WHERE doc = ?",
            "DELETE FROM files WHERE doc = ?",
            "DELETE FROM tags WHERE doc = ?",
            "DELETE FROM links WHERE doc = ?",
        }) |text| {
            const remove = try prepare(db, text);
            defer _ = sql.sqlite3_finalize(remove);
            for (changes.stale.items) |doc| try sqlite.run(remove, .{doc});
        }
    }
    if (changes.restamp.items.len != 0) {
        const update = try prepare(db, "UPDATE stamps SET stamp = ? WHERE doc = ?");
        defer _ = sql.sqlite3_finalize(update);
        for (changes.restamp.items) |r| try sqlite.run(update, .{ r.stamp, r.doc });
    }
    if (changes.remaining != 0) {
        const fields = try metadata.Rows.init(db, metadata.inserts);
        defer fields.deinit();
        const insert_doc = try prepare(db, "INSERT INTO docs(id, markdown) VALUES (?, ?)");
        defer _ = sql.sqlite3_finalize(insert_doc);
        const insert_stems = try prepare(db, "INSERT INTO stems(rowid, words) VALUES (?, ?)");
        defer _ = sql.sqlite3_finalize(insert_stems);
        const insert_stamp = try prepare(db, "INSERT INTO stamps(doc, id, revision, stamp) VALUES (?, ?, ?, ?)");
        defer _ = sql.sqlite3_finalize(insert_stamp);
        for (changes.current, 0..) |indexed, i| {
            if (indexed) continue;
            const item = loader.loaded(i).?;
            const record = item.record orelse try Record.parse(arena, loader.ids[i], item.text, item.revision);
            try sqlite.run(insert_doc, .{ record.summary.id, record.text });
            const doc = sql.sqlite3_last_insert_rowid(db);
            try sqlite.run(insert_stems, .{ doc, try ContextQuery.splitCase(arena, record.text) });
            try sqlite.run(insert_stamp, .{ doc, record.summary.id, record.summary.revision, item.stamp });
            try fields.insert(doc, record);
        }
    }
}

test "search rebuilds incompatible schema and serves warm queries read-only" {
    const testing = std.testing;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", alloc);
    const project = try Project.open(alloc, testing.io, root, true);
    defer project.close();
    const summary = try project.createRecord("Schema rebuild check", .task, "");
    var initial = try Catalog.scan(project, .catalog);
    const catalog = try initial.finish();
    try store(&initial);
    const cache = cached(project, &.{summary.id}).?;
    try testing.expect(!cache.extra and cache.rows[0].?.stamp == null);
    try testing.expectEqualStrings(catalog.records.values()[0].text, cache.rows[0].?.text);
    try testing.expect(cached(project, &.{}).?.extra);

    const db_path = try indexPath(project, false);
    for ([_][:0]const u8{ "DROP TABLE records; PRAGMA user_version = 4", "DROP TABLE records; PRAGMA user_version = 0" }) |version| {
        var db: ?*sql.sqlite3 = null;
        try check(sql.sqlite3_open_v2(db_path, &db, sql.SQLITE_OPEN_READWRITE, null));
        try check(sql.sqlite3_exec(db, version, null, null, null));
        try check(sql.sqlite3_close(db));
        const hits = try search(project, "rebuild");
        try testing.expectEqualStrings(summary.id, hits[0].record.id);
    }

    var loader = try Catalog.scan(project, .search);
    loader.now.nanoseconds += 10 * std.time.ns_per_s;
    const ro_hits = try tryQuery(db_path, &loader, .{ .search = "\"rebuild\"" }, true);
    try testing.expectEqualDeep(summary, ro_hits.?.search[0].record);
    try testing.expect(cached(project, &.{summary.id}).?.rows[0].?.stamp != null);
}

test "literal search loads only changed files and orders equal ranks by ID" {
    const testing = std.testing;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const io = testing.io;
    const alloc = arena.allocator();
    const project = try Project.open(alloc, io, try tmp.dir.realPathFileAlloc(io, ".", alloc), true);
    defer project.close();
    const one = try project.createRecord("Alpha marker", .note, "");
    _ = try project.createRecord("Bravo marker", .note, "");
    const later: Io.Timestamp = .{ .nanoseconds = Io.Timestamp.now(io, .real).nanoseconds + 10 * std.time.ns_per_s };
    var initial = try Catalog.scan(project, .search);
    initial.now = later;
    const catalog = try initial.finish();
    try store(&initial);

    const path_db = try indexPath(project, false);
    var scan = try Catalog.scan(project, .search);
    scan.now = later;
    const matches = (try tryQuery(path_db, &scan, .{ .search = "marker" }, true)).?.search;
    try testing.expectEqual(@as(usize, 2), matches.len);
    for (scan.slots) |slot| try testing.expect(slot == .checked);
    try testing.expect(mem.lessThan(u8, matches[0].record.id, matches[1].record.id));
    for (matches) |hit| {
        const original = catalog.records.get(hit.record.id).?;
        try testing.expectEqualDeep(original.summary, hit.record);
        try testing.expectEqualStrings(mem.sliceTo(original.text, '\n'), hit.lines[0].text);
        try testing.expectEqual(@as(usize, 1), hit.lines[0].number);
    }

    const path = try alloc.print("{s}/RECORD.md", .{one.id});
    try project.records.?.writeFile(io, .{ .sub_path = path, .data = "# Longer marker\n\n- TYPE: note\n" });
    scan = try Catalog.scan(project, .search);
    scan.now = later;
    try testing.expect(try tryQuery(path_db, &scan, .{ .search = "longer" }, true) == null);
    for (scan.ids, scan.slots) |id, slot|
        try testing.expect(if (mem.eql(u8, id, one.id)) slot == .loaded else slot == .checked);
    try testing.expectEqualStrings(one.id, (try tryQuery(path_db, &scan, .{ .search = "longer" }, false)).?.search[0].record.id);
}

test "context restores indexed fields and follows only relevant links" {
    const testing = std.testing;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const io = testing.io;
    const alloc = arena.allocator();
    const project = try Project.open(alloc, io, try tmp.dir.realPathFileAlloc(io, ".", alloc), true);
    defer project.close();
    const original = try project.createRecord("Evidence", .note, "");
    const related = try project.createRecord("Background", .note, "");
    const task = try project.createRecord("Placeholder", .task, "");
    const path = try alloc.print("{s}/RECORD.md", .{task.id});
    const markdown = try alloc.print(
        "# Checking packages\r\n\r\n- TYPE: task\r\n- STATUS: CLOSED\r\n- VERIFIED: 2026-12-12\r\n" ++
            "- FILES: src/build.zig, build.zig\r\n- TAGS: uv, cluster\r\n- SOURCE: {s}\r\n" ++
            "\r\nIntro.\r\n\r\n## Findings\r\n\r\nUse local wheels.\r\n\r\n### Empty\r\n",
        .{original.id},
    );
    try project.records.?.writeFile(io, .{ .sub_path = path, .data = markdown });
    const parsed = try project.read(task.id);
    const cold = try context(project, "wheels", null);
    try testing.expectEqualDeep(parsed, cold.records.get(task.id).?);
    try testing.expect(cold.records.contains(original.id));
    try testing.expect(!cold.records.contains(related.id));

    const db_path = try indexPath(project, false);
    var loader = try Catalog.scan(project, .search);
    loader.now.nanoseconds = 0;
    const warm = (try tryQuery(db_path, &loader, .{ .context = .{ .text = null, .file = "build.zig" } }, true)).?.context;
    for (loader.slots) |slot| try testing.expect(slot.loaded.record == null);
    try testing.expect(warm.records.contains(task.id));
    try testing.expectEqual(@as(usize, 0), warm.hits.len);
    try testing.expect((try context(project, "evidence", null)).records.contains(task.id));

    const edited = try alloc.print("# New title\n\n- TYPE: note\n- SOURCE: {s}\n- FILES: next.zig\n- TAGS: new\n", .{related.id});
    try project.records.?.writeFile(io, .{ .sub_path = path, .data = edited });
    try testing.expectEqual(@as(usize, 0), (try context(project, "wheels", "build.zig")).records.count());
    const changed = try context(project, null, "next.zig");
    try testing.expectEqualDeep(try project.read(task.id), changed.records.get(task.id).?);
    try testing.expect(!changed.records.contains(original.id));
    try testing.expect(changed.records.contains(related.id));
    var db: ?*sql.sqlite3 = null;
    try check(sql.sqlite3_open_v2(db_path, &db, sql.SQLITE_OPEN_READWRITE, null));
    try check(sql.sqlite3_exec(db, "UPDATE sections SET end = 999999", null, null, null));
    try check(sql.sqlite3_close(db));
    try testing.expectEqualDeep(changed.records.get(task.id).?, (try context(project, "title", null)).records.get(task.id).?);

    try project.records.?.deleteTree(io, task.id);
    try testing.expectEqual(@as(usize, 1), (try context(project, "background", "next.zig")).records.count());
}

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
const schema_version: c_int = 4;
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

    var loader = try Catalog.scan(project, .search);
    return execute(Match, &loader, expression.written(), literalMatches);
}

const Request = struct { catalog: Catalog, text: Str };

pub fn context(loader: *Catalog.Loader, catalog: Catalog, query: Str) ![]const ContextQuery.Hit {
    return execute(ContextQuery.Hit, loader, Request{ .catalog = catalog, .text = query }, contextMatches);
}

fn execute(comptime T: type, loader: *Catalog.Loader, query: anytype, comptime run: anytype) ![]const T {
    const project = loader.project;
    const path = try indexPath(project, true);
    for (0..2) |attempt| {
        for ([_]bool{ true, false }) |read_only| {
            const result = tryQuery(T, path, loader, query, read_only, run) catch |err| {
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

fn tryQuery(comptime T: type, path: [:0]const u8, loader: *Catalog.Loader, expression: anytype, read_only: bool, comptime run: anytype) !?[]const T {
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
    const hits = try run(db.?, loader.project.arena, expression);
    try check(sql.sqlite3_exec(db, "COMMIT", null, null, null));
    if (state == .restamp) write(path, loader) catch {};
    return hits;
}

fn contextMatches(db: *sql.sqlite3, arena: mem.Allocator, request: Request) ![]const ContextQuery.Hit {
    const catalog = request.catalog;
    const query = try ContextQuery.parse(arena, request.text);
    if (query.terms.items.len == 0) return &.{};
    for (query.terms.items) |*term| term.reference = catalog.records.contains(term.raw);
    var api: ?*sql.fts5_api = null;
    const get_api = try prepare(db, "SELECT fts5(?)");
    defer _ = sql.sqlite3_finalize(get_api);
    try check(sql.sqlite3_bind_pointer(get_api, 1, @ptrCast(&api), "fts5_api_ptr", null));
    _ = try step(get_api);
    var scorer = try ContextQuery.Scorer.init(query, api orelse return error.IndexFailed);
    defer scorer.deinit();

    const stems = try query.expression(true);
    const stmt = try prepare(db, if (stems.len == 0)
        "SELECT id FROM docs WHERE docs MATCH ?"
    else
        \\SELECT id FROM docs WHERE docs MATCH ?
        \\UNION SELECT id FROM stamps WHERE doc IN (SELECT rowid FROM stems WHERE stems MATCH ?)
    );
    defer _ = sql.sqlite3_finalize(stmt);
    try bind(stmt, 1, try query.expression(false));
    if (stems.len != 0) try bind(stmt, 2, stems);
    var hits: std.ArrayList(ContextQuery.Hit) = .empty;
    while (try step(stmt)) {
        const record = catalog.records.get(try column(stmt, 0)) orelse return error.CorruptIndex;
        try hits.append(arena, try scorer.score(record));
    }
    return hits.items;
}

fn literalMatches(db: *sql.sqlite3, arena: mem.Allocator, expression: Str) ![]const Match {
    const stmt = try prepare(db,
        \\SELECT docs.id, highlight(docs, 1, char(1), ''), rank, markdown, revision
        \\FROM docs JOIN stamps ON stamps.doc = docs.rowid
        \\WHERE docs MATCH ?
    );
    defer _ = sql.sqlite3_finalize(stmt);
    try bind(stmt, 1, expression);
    var ranked: std.ArrayList(Ranked) = .empty;
    while (try step(stmt)) {
        const record = try Record.parse(
            arena,
            try arena.dupe(u8, try column(stmt, 0)),
            try arena.dupe(u8, try column(stmt, 3)),
            try arena.dupe(u8, try column(stmt, 4)),
        );
        var lines: std.ArrayList(Line) = .empty;
        var highlighted = mem.splitScalar(u8, try column(stmt, 1), '\n');
        var source = mem.splitScalar(u8, record.text, '\n');
        var number: usize = 0;
        while (source.next()) |line| {
            number += 1;
            const marked = highlighted.next() orelse return error.CorruptIndex;
            if (marked.len > line.len)
                try lines.append(arena, .{ .number = number, .text = mem.trimEnd(u8, line, "\r") });
        }
        try ranked.append(arena, .{
            .rank = sql.sqlite3_column_double(stmt, 2),
            .match = .{ .record = record.summary, .lines = lines.items },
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
        \\CREATE TABLE stamps(doc INTEGER PRIMARY KEY, id TEXT, revision TEXT, stamp TEXT);
        \\CREATE VIRTUAL TABLE stems USING fts5(words, tokenize='porter', content='', contentless_delete=1, detail=none);
        \\PRAGMA user_version = 4;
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
            const item = if (changes.current[row.i]) null else loader.loaded(row.i);
            if (item == null or !mem.eql(u8, item.?.record.summary.revision, row.revision)) {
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
            if (!changes.current[i] and stored != null and loader.matches(i, stored.?)) {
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
    if (changes.remaining != 0 or pending.items.len != 0)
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
        for ([_][:0]const u8{ "DELETE FROM stems WHERE rowid = ?", "DELETE FROM docs WHERE rowid = ?", "DELETE FROM stamps WHERE doc = ?" }) |text| {
            const remove = try prepare(db, text);
            defer _ = sql.sqlite3_finalize(remove);
            for (changes.stale.items) |doc| {
                try check(sql.sqlite3_bind_int64(remove, 1, doc));
                _ = try step(remove);
                try check(sql.sqlite3_reset(remove));
            }
        }
    }
    if (changes.restamp.items.len != 0) {
        const update = try prepare(db, "UPDATE stamps SET stamp = ? WHERE doc = ?");
        defer _ = sql.sqlite3_finalize(update);
        for (changes.restamp.items) |r| {
            if (r.stamp) |v| try bind(update, 1, v) else try check(sql.sqlite3_bind_null(update, 1));
            try check(sql.sqlite3_bind_int64(update, 2, r.doc));
            _ = try step(update);
            try check(sql.sqlite3_reset(update));
        }
    }
    if (changes.remaining != 0) {
        const insert_doc = try prepare(db, "INSERT INTO docs(id, markdown) VALUES (?, ?)");
        defer _ = sql.sqlite3_finalize(insert_doc);
        const insert_stems = try prepare(db, "INSERT INTO stems(rowid, words) VALUES (?, ?)");
        defer _ = sql.sqlite3_finalize(insert_stems);
        const insert_stamp = try prepare(db, "INSERT INTO stamps(doc, id, revision, stamp) VALUES (?, ?, ?, ?)");
        defer _ = sql.sqlite3_finalize(insert_stamp);
        for (changes.current, 0..) |indexed, i| {
            if (indexed) continue;
            const item = loader.loaded(i).?;
            const record = item.record;
            try bind(insert_doc, 1, record.summary.id);
            try bind(insert_doc, 2, record.text);
            _ = try step(insert_doc);
            try check(sql.sqlite3_reset(insert_doc));
            const rowid = sql.sqlite3_last_insert_rowid(db);
            try check(sql.sqlite3_bind_int64(insert_stems, 1, rowid));
            try bind(insert_stems, 2, try ContextQuery.splitCase(arena, record.text));
            _ = try step(insert_stems);
            try check(sql.sqlite3_reset(insert_stems));
            try check(sql.sqlite3_bind_int64(insert_stamp, 1, rowid));
            try bind(insert_stamp, 2, record.summary.id);
            try bind(insert_stamp, 3, record.summary.revision);
            if (item.stamp) |v| try bind(insert_stamp, 4, v) else try check(sql.sqlite3_bind_null(insert_stamp, 4));
            _ = try step(insert_stamp);
            try check(sql.sqlite3_reset(insert_stamp));
        }
    }
}

fn prepare(db: *sql.sqlite3, statement: [:0]const u8) !*sql.sqlite3_stmt {
    var stmt: ?*sql.sqlite3_stmt = null;
    try check(sql.sqlite3_prepare_v2(db, statement, -1, &stmt, null));
    return stmt.?;
}

fn bind(stmt: *sql.sqlite3_stmt, index: c_int, text: Str) !void {
    try check(sql.sqlite3_bind_text(stmt, index, text.ptr, @intCast(text.len), null));
}

fn step(stmt: *sql.sqlite3_stmt) !bool {
    const rc = sql.sqlite3_step(stmt);
    if (rc == sql.SQLITE_ROW) return true;
    if (rc != sql.SQLITE_DONE) try check(rc);
    return false;
}

fn check(rc: c_int) !void {
    return switch (rc) {
        sql.SQLITE_OK => {},
        sql.SQLITE_CORRUPT, sql.SQLITE_NOTADB => error.CorruptIndex,
        else => error.IndexFailed,
    };
}

fn column(stmt: *sql.sqlite3_stmt, index: c_int) !Str {
    const ptr = sql.sqlite3_column_text(stmt, index) orelse return error.CorruptIndex;
    return ptr[0..@intCast(sql.sqlite3_column_bytes(stmt, index))];
}

fn optionalColumn(stmt: *sql.sqlite3_stmt, index: c_int) !?Str {
    if (sql.sqlite3_column_type(stmt, index) == sql.SQLITE_NULL) return null;
    return try column(stmt, index);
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

    try removeIndex(project);
    const db_path = try indexPath(project, true);
    var db: ?*sql.sqlite3 = null;
    try testing.expectEqual(sql.SQLITE_OK, sql.sqlite3_open_v2(db_path, &db, sql.SQLITE_OPEN_READWRITE | sql.SQLITE_OPEN_CREATE, null));
    try testing.expectEqual(sql.SQLITE_OK, sql.sqlite3_exec(db, "CREATE TABLE docs(x);", null, null, null));
    _ = sql.sqlite3_close(db);

    const hits = try search(project, "rebuild");
    try testing.expectEqual(@as(usize, 1), hits.len);
    try testing.expectEqualStrings(summary.id, hits[0].record.id);

    var loader = try Catalog.scan(project, .search);
    loader.now.nanoseconds += 10 * std.time.ns_per_s;
    const ro_hits = try tryQuery(Match, db_path, &loader, "\"rebuild\"", true, literalMatches);
    try testing.expectEqualDeep(hits, ro_hits.?);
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
    const matches = (try tryQuery(Match, path_db, &scan, "marker", true, literalMatches)).?;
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
    try testing.expect(try tryQuery(Match, path_db, &scan, "longer", true, literalMatches) == null);
    for (scan.ids, scan.slots) |id, slot|
        try testing.expect(if (mem.eql(u8, id, one.id)) slot == .loaded else slot == .checked);
    try testing.expectEqualStrings(one.id, (try tryQuery(Match, path_db, &scan, "longer", false, literalMatches)).?[0].record.id);
}

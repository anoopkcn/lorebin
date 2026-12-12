//! SQLite is a disposable full-text index that also caches record text. Return lines from the Markdown snapshot.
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

/// One ranked record with its matching source lines.
pub const Match = struct { record: Record.Summary, lines: []const Line };

/// A record's text as the index holds it, with the stamp of the file it was read from.
pub const Cached = struct { stamp: ?Str, revision: Str, text: Str };

/// Cached rows by position in the listed IDs, and whether the index also holds other rows.
pub const Cache = struct { rows: []const ?Cached, extra: bool };

/// Timestamps younger than this cannot tell a later write apart on every filesystem.
const racy_ns = 2 * std.time.ns_per_s;

/// Formats file metadata that changes whenever the content can have changed. Returns null while
/// the file is younger than `racy_ns` at `now`, since a second write within one timestamp tick
/// could keep every field; Git treats such "racily clean" files the same way.
pub fn stamp(buf: *[max_stamp_len]u8, stat: Io.File.Stat, now: Io.Timestamp) ?Str {
    const settled = now.nanoseconds - racy_ns;
    if (stat.mtime.nanoseconds >= settled or stat.ctime.nanoseconds >= settled) return null;
    return std.fmt.bufPrint(buf, "{d}-{d}-{d}-{d}", .{
        stat.inode, stat.size, stat.mtime.nanoseconds, stat.ctime.nanoseconds,
    }) catch unreachable;
}

/// Compares stamps, where null means not yet trusted.
pub fn sameStamp(a: ?Str, b: ?Str) bool {
    if (a == null or b == null) return a == null and b == null;
    return mem.eql(u8, a.?, b.?);
}

/// Reads the cached rows of the listed IDs without writing anything. Returns null when the index
/// is missing, has another schema or cannot be read: the cache only saves work.
pub fn cached(project: Project, ids: []const Str) ?Cache {
    const path = indexPath(project, false) catch return null;
    return readCache(project.arena, path, ids) catch null;
}

/// Brings the index and its stamps up to date with the catalog, rebuilding it once if corrupt.
pub fn store(project: Project, catalog: Catalog) !void {
    const path = try indexPath(project, true);
    write(path, catalog) catch |err| switch (err) {
        error.CorruptIndex => {
            try removeIndex(project);
            try write(path, catalog);
        },
        else => return err,
    };
}

/// Searches literal terms and retries once with a fresh index after corruption.
pub fn search(project: Project, catalog: Catalog, query: Str) ![]const Match {
    const arena = project.arena;
    var expression = std.Io.Writer.Allocating.init(arena);
    var words = mem.tokenizeAny(u8, query, " \t");
    while (words.next()) |word| {
        if (expression.written().len != 0) try expression.writer.writeAll(" OR ");
        try expression.writer.print("\"{s}\"", .{try mem.replaceOwned(u8, arena, word, "\"", "\"\"")});
    }

    return execute(Match, project, catalog, expression.written(), literalMatches);
}

/// Retrieves ranked evidence separately from literal line matches.
pub fn context(project: Project, catalog: Catalog, query: Str) ![]const ContextQuery.Hit {
    return execute(ContextQuery.Hit, project, catalog, query, contextMatches);
}

fn execute(comptime T: type, project: Project, catalog: Catalog, query: Str, comptime run: anytype) ![]const T {
    const path = try indexPath(project, true);
    for (0..2) |attempt| {
        for ([_]bool{ true, false }) |read_only| {
            const result = tryQuery(T, path, catalog, query, read_only, run) catch |err| {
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
    const cache = project.meta.openDir(project.io, "cache", .{ .follow_symlinks = false }) catch |err| blk: {
        if (!create or err != error.FileNotFound) return err;
        try project.meta.createDirPath(project.io, "cache");
        break :blk try project.meta.openDir(project.io, "cache", .{ .follow_symlinks = false });
    };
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

fn tryQuery(comptime T: type, path: [:0]const u8, catalog: Catalog, expression: Str, read_only: bool, comptime run: anytype) !?[]const T {
    var db: ?*sql.sqlite3 = null;
    defer _ = sql.sqlite3_close(db);
    errdefer if (db != null) {
        const code = sql.sqlite3_errcode(db);
        if (code != sql.SQLITE_OK and code != sql.SQLITE_CORRUPT and code != sql.SQLITE_NOTADB)
            std.debug.print("SQLite index {s}: {s}\n", .{ path, sql.sqlite3_errmsg(db) });
    };
    if (!try begin(&db, path, read_only)) return null;
    if (!try sync(db.?, catalog, read_only)) return null;
    const hits = try run(db.?, catalog, expression);
    try check(sql.sqlite3_exec(db, "COMMIT", null, null, null));
    return hits;
}

fn contextMatches(db: *sql.sqlite3, catalog: Catalog, text: Str) ![]const ContextQuery.Hit {
    const query = try ContextQuery.parse(catalog.arena, text);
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
        try hits.append(catalog.arena, try scorer.score(record));
    }
    return hits.items;
}

fn literalMatches(db: *sql.sqlite3, catalog: Catalog, expression: Str) ![]const Match {
    const stmt = try prepare(db,
        \\SELECT id, highlight(docs, 1, char(1), '') FROM docs
        \\WHERE docs MATCH ? ORDER BY rank, id
    );
    defer _ = sql.sqlite3_finalize(stmt);
    try bind(stmt, 1, expression);
    var matches: std.ArrayList(Match) = .empty;
    while (try step(stmt)) {
        const id = try column(stmt, 0);
        const record = catalog.records.get(id) orelse return error.CorruptIndex;
        var lines: std.ArrayList(Line) = .empty;
        // Highlight adds a byte at each token hit. Keep the unmodified source line.
        var highlighted = mem.splitScalar(u8, try column(stmt, 1), '\n');
        var source = mem.splitScalar(u8, record.text, '\n');
        var number: usize = 0;
        while (source.next()) |line| {
            number += 1;
            const marked = highlighted.next() orelse return error.CorruptIndex;
            if (marked.len > line.len)
                try lines.append(catalog.arena, .{ .number = number, .text = mem.trimEnd(u8, line, "\r") });
        }
        try matches.append(catalog.arena, .{ .record = record.summary, .lines = lines.items });
    }
    return matches.items;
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

fn write(path: [:0]const u8, catalog: Catalog) !void {
    var db: ?*sql.sqlite3 = null;
    defer _ = sql.sqlite3_close(db);
    _ = try begin(&db, path, false);
    _ = try sync(db.?, catalog, false);
    try check(sql.sqlite3_exec(db, "COMMIT", null, null, null));
}

/// Opens the index and starts a transaction, creating the schema when writing. Returns false
/// when reading an index that is missing or has another schema. The caller closes `db`.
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
    const has_tables = blk: {
        const s = try prepare(db.*.?, "SELECT 1 FROM sqlite_master LIMIT 1");
        defer _ = sql.sqlite3_finalize(s);
        break :blk try step(s);
    };
    if (ver != 0 or has_tables) return error.CorruptIndex;
    try check(sql.sqlite3_exec(db.*,
        \\CREATE VIRTUAL TABLE docs USING fts5(id, markdown);
        \\CREATE TABLE stamps(doc INTEGER PRIMARY KEY, id TEXT, revision TEXT, stamp TEXT);
        \\CREATE VIRTUAL TABLE stems USING fts5(words, tokenize='porter', content='', contentless_delete=1, detail=none);
        \\PRAGMA user_version = 4;
    , null, null, null));
    return true;
}

/// Matches index rows to the catalog. A search needs only equal revisions; a write also
/// updates stamps, which live outside the full-text table so that changing one does not
/// reindex the record. Returns false in read-only mode when rows need updates.
fn sync(db: *sql.sqlite3, catalog: Catalog, read_only: bool) !bool {
    const arena = catalog.arena;
    const keys = catalog.records.keys();
    const values = catalog.records.values();
    const current = try arena.alloc(bool, values.len);
    @memset(current, false);
    var matched: usize = 0;
    var stale: std.ArrayList(i64) = .empty;
    var restamp: std.ArrayList(struct { doc: i64, stamp: ?Str }) = .empty;
    const rows = try prepare(db, "SELECT doc, id, revision, stamp FROM stamps");
    defer _ = sql.sqlite3_finalize(rows);
    var cursor: usize = 0;
    while (try step(rows)) {
        const doc = sql.sqlite3_column_int64(rows, 0);
        const id = try column(rows, 1);
        const idx = if (cursor < keys.len and mem.eql(u8, keys[cursor], id))
            cursor
        else
            catalog.records.getIndex(id);
        if (idx) |i| {
            cursor = i + 1;
            if (!current[i] and mem.eql(u8, values[i].summary.revision, try column(rows, 2))) {
                current[i] = true;
                matched += 1;
                if (!read_only and !sameStamp(try optionalColumn(rows, 3), catalog.stamps[i]))
                    try restamp.append(arena, .{ .doc = doc, .stamp = catalog.stamps[i] });
                continue;
            }
        }
        if (read_only) return false;
        try stale.append(arena, doc);
    }
    if (read_only) return matched == values.len;
    if (stale.items.len != 0) {
        // A prepared statement runs only the first of several, so each table gets its own.
        for ([_][:0]const u8{ "DELETE FROM stems WHERE rowid = ?", "DELETE FROM docs WHERE rowid = ?", "DELETE FROM stamps WHERE doc = ?" }) |text| {
            const remove = try prepare(db, text);
            defer _ = sql.sqlite3_finalize(remove);
            for (stale.items) |doc| {
                try check(sql.sqlite3_bind_int64(remove, 1, doc));
                _ = try step(remove);
                try check(sql.sqlite3_reset(remove));
            }
        }
    }
    if (restamp.items.len != 0) {
        const update = try prepare(db, "UPDATE stamps SET stamp = ? WHERE doc = ?");
        defer _ = sql.sqlite3_finalize(update);
        for (restamp.items) |r| {
            if (r.stamp) |v| try bind(update, 1, v) else try check(sql.sqlite3_bind_null(update, 1));
            try check(sql.sqlite3_bind_int64(update, 2, r.doc));
            _ = try step(update);
            try check(sql.sqlite3_reset(update));
        }
    }
    if (matched != values.len) {
        const insert_doc = try prepare(db, "INSERT INTO docs(id, markdown) VALUES (?, ?)");
        defer _ = sql.sqlite3_finalize(insert_doc);
        const insert_stems = try prepare(db, "INSERT INTO stems(rowid, words) VALUES (?, ?)");
        defer _ = sql.sqlite3_finalize(insert_stems);
        const insert_stamp = try prepare(db, "INSERT INTO stamps(doc, id, revision, stamp) VALUES (?, ?, ?, ?)");
        defer _ = sql.sqlite3_finalize(insert_stamp);
        for (values, catalog.stamps, current) |record, record_stamp, indexed| {
            if (indexed) continue;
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
            if (record_stamp) |v| try bind(insert_stamp, 4, v) else try check(sql.sqlite3_bind_null(insert_stamp, 4));
            _ = try step(insert_stamp);
            try check(sql.sqlite3_reset(insert_stamp));
        }
    }
    return true;
}

fn prepare(db: *sql.sqlite3, statement: [:0]const u8) !*sql.sqlite3_stmt {
    var stmt: ?*sql.sqlite3_stmt = null;
    try check(sql.sqlite3_prepare_v2(db, statement, -1, &stmt, null));
    return stmt.?;
}

fn bind(stmt: *sql.sqlite3_stmt, index: c_int, text: Str) !void {
    // All bindings borrow arena strings that outlive the statement.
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
    const catalog = try Catalog.load(project);

    // A just-written file gets no trusted stamp yet.
    try store(project, catalog);
    const cache = cached(project, &.{summary.id}).?;
    try testing.expect(!cache.extra and cache.rows[0].?.stamp == null);
    try testing.expectEqualStrings(catalog.records.values()[0].text, cache.rows[0].?.text);
    try testing.expect(cached(project, &.{}).?.extra);

    try removeIndex(project);
    const db_path = try alloc.printSentinel("{s}/.lorebin/cache/index.sqlite", .{root}, 0);
    var db: ?*sql.sqlite3 = null;
    try testing.expectEqual(sql.SQLITE_OK, sql.sqlite3_open_v2(db_path, &db, sql.SQLITE_OPEN_READWRITE | sql.SQLITE_OPEN_CREATE, null));
    try testing.expectEqual(sql.SQLITE_OK, sql.sqlite3_exec(db, "CREATE TABLE docs(x);", null, null, null));
    _ = sql.sqlite3_close(db);

    const hits = try search(project, catalog, "rebuild");
    try testing.expectEqual(@as(usize, 1), hits.len);
    try testing.expectEqualStrings(summary.id, hits[0].record.id);

    const ro_hits = try tryQuery(Match, db_path, catalog, "\"rebuild\"", true, literalMatches);
    try testing.expect(ro_hits != null);
    try testing.expectEqual(@as(usize, 1), ro_hits.?.len);
}

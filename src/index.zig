//! SQLite is a disposable full-text index that also caches record text. Return lines from the Markdown snapshot.
const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const sql = @import("sqlite");
const Project = @import("Project.zig");
const Catalog = @import("Catalog.zig");
const Record = @import("Record.zig");
const Str = []const u8;

const Line = struct { number: usize, text: Str };
const schema_version: c_int = 2;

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
pub fn stamp(arena: mem.Allocator, stat: Io.File.Stat, now: Io.Timestamp) !?Str {
    const settled = now.nanoseconds - racy_ns;
    if (stat.mtime.nanoseconds >= settled or stat.ctime.nanoseconds >= settled) return null;
    return try arena.print("{d}-{d}-{d}-{d}", .{ stat.inode, stat.size, stat.mtime.nanoseconds, stat.ctime.nanoseconds });
}

/// Compares stamps, where null means not yet trusted.
pub fn sameStamp(a: ?Str, b: ?Str) bool {
    if (a == null or b == null) return a == null and b == null;
    return mem.eql(u8, a.?, b.?);
}

/// Reads the cached rows of the listed IDs without writing anything. Returns null when the index
/// is missing, has another schema or cannot be read: the cache only saves work.
pub fn cached(project: Project, ids: []const Str) ?Cache {
    const path = (indexPath(project, false) catch return null) orelse return null;
    return readCache(project.arena, path, ids) catch null;
}

/// Brings the index and its stamps up to date with the catalog, rebuilding it once if corrupt.
pub fn store(project: Project, catalog: Catalog) !void {
    const path = (try indexPath(project, true)).?;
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

    const path = (try indexPath(project, true)).?;
    return queryIndex(path, catalog, expression.written()) catch |err| switch (err) {
        error.CorruptIndex => {
            try removeIndex(project);
            return queryIndex(path, catalog, expression.written()) catch |retry_err| {
                if (retry_err == error.CorruptIndex) std.debug.print("SQLite index {s}: corrupt index\n", .{path});
                return retry_err;
            };
        },
        else => return err,
    };
}

/// Returns the absolute index path, or null when the cache directory is missing and not created.
fn indexPath(project: Project, create: bool) !?[:0]const u8 {
    const cache = project.meta.openDir(project.io, "cache", .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => blk: {
            if (!create) return null;
            try project.meta.createDirPath(project.io, "cache");
            break :blk try project.meta.openDir(project.io, "cache", .{ .follow_symlinks = false });
        },
        else => return err,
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

fn queryIndex(path: [:0]const u8, catalog: Catalog, expression: Str) ![]const Match {
    if (try tryQuery(path, catalog, expression, true)) |matches| return matches;
    return (try tryQuery(path, catalog, expression, false)).?;
}

fn tryQuery(path: [:0]const u8, catalog: Catalog, expression: Str, read_only: bool) !?[]const Match {
    var db: ?*sql.sqlite3 = null;
    defer _ = sql.sqlite3_close(db);
    errdefer if (db != null) {
        const code = sql.sqlite3_errcode(db);
        if (code != sql.SQLITE_OK and code != sql.SQLITE_CORRUPT and code != sql.SQLITE_NOTADB)
            std.debug.print("SQLite index {s}: {s}\n", .{ path, sql.sqlite3_errmsg(db) });
    };
    if (!try begin(&db, path, read_only)) return null;
    if (!try sync(db.?, catalog, read_only)) return null;
    const stmt = try prepare(db.?,
        \\SELECT id, highlight(docs, 2, char(1), '') FROM docs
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
    try check(sql.sqlite3_exec(db, "COMMIT", null, null, null));
    return matches.items;
}

fn readCache(arena: mem.Allocator, path: [:0]const u8, ids: []const Str) !?Cache {
    var db: ?*sql.sqlite3 = null;
    defer _ = sql.sqlite3_close(db);
    if (!try begin(&db, path, true)) return null;
    const rows = try arena.alloc(?Cached, ids.len);
    @memset(rows, null);
    var extra = false;
    const stmt = try prepare(db.?, "SELECT d.id, s.stamp, d.revision, d.markdown FROM docs d LEFT JOIN stamps s ON s.doc = d.rowid");
    defer _ = sql.sqlite3_finalize(stmt);
    while (try step(stmt)) {
        const i = std.sort.binarySearch(Str, ids, try column(stmt, 0), orderIds) orelse {
            extra = true;
            continue;
        };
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
        \\CREATE VIRTUAL TABLE docs USING fts5(id, revision UNINDEXED, markdown);
        \\CREATE TABLE stamps(doc INTEGER PRIMARY KEY, stamp TEXT);
        \\PRAGMA user_version = 2;
    , null, null, null));
    return true;
}

/// Matches index rows to the catalog. A search needs only equal revisions; a write also
/// updates stamps, which live outside the full-text table so that changing one does not
/// reindex the record. Returns false in read-only mode when rows need updates.
fn sync(db: *sql.sqlite3, catalog: Catalog, read_only: bool) !bool {
    const arena = catalog.arena;
    const current = try arena.alloc(bool, catalog.records.count());
    @memset(current, false);
    var matched: usize = 0;
    var last_doc: i64 = 0;
    var stale: std.ArrayList(i64) = .empty;
    var restamp: std.ArrayList(struct { doc: i64, stamp: ?Str }) = .empty;
    const rows = try prepare(db, "SELECT d.rowid, d.id, d.revision, s.stamp FROM docs d LEFT JOIN stamps s ON s.doc = d.rowid");
    defer _ = sql.sqlite3_finalize(rows);
    while (try step(rows)) {
        const doc = sql.sqlite3_column_int64(rows, 0);
        last_doc = @max(last_doc, doc);
        if (catalog.records.getIndex(try column(rows, 1))) |i| {
            const revision = catalog.records.values()[i].summary.revision;
            if (!current[i] and mem.eql(u8, revision, try column(rows, 2))) {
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
    if (read_only) return matched == catalog.records.count();
    if (stale.items.len != 0) {
        // A prepared statement runs only the first of several, so each table gets its own.
        for ([_][:0]const u8{ "DELETE FROM docs WHERE rowid = ?", "DELETE FROM stamps WHERE doc = ?" }) |text| {
            const remove = try prepare(db, text);
            defer _ = sql.sqlite3_finalize(remove);
            for (stale.items) |doc| {
                try check(sql.sqlite3_bind_int64(remove, 1, doc));
                _ = try step(remove);
                try check(sql.sqlite3_reset(remove));
            }
        }
    }
    const set_stamp = try prepare(db, "INSERT OR REPLACE INTO stamps VALUES (?, ?)");
    defer _ = sql.sqlite3_finalize(set_stamp);
    for (restamp.items) |r| try setStamp(set_stamp, r.doc, r.stamp);
    if (matched != catalog.records.count()) {
        const insert = try prepare(db, "INSERT INTO docs(rowid, id, revision, markdown) VALUES (?, ?, ?, ?)");
        defer _ = sql.sqlite3_finalize(insert);
        for (catalog.records.values(), catalog.stamps, current) |record, record_stamp, indexed| {
            if (indexed) continue;
            last_doc += 1;
            try check(sql.sqlite3_bind_int64(insert, 1, last_doc));
            try bind(insert, 2, record.summary.id);
            try bind(insert, 3, record.summary.revision);
            try bind(insert, 4, record.text);
            _ = try step(insert);
            try check(sql.sqlite3_reset(insert));
            try setStamp(set_stamp, last_doc, record_stamp);
        }
    }
    return true;
}

fn setStamp(stmt: *sql.sqlite3_stmt, doc: i64, value: ?Str) !void {
    try check(sql.sqlite3_bind_int64(stmt, 1, doc));
    if (value) |v| try bind(stmt, 2, v) else try check(sql.sqlite3_bind_null(stmt, 2));
    _ = try step(stmt);
    try check(sql.sqlite3_reset(stmt));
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

    const ro_hits = try tryQuery(db_path, catalog, "\"rebuild\"", true);
    try testing.expect(ro_hits != null);
    try testing.expectEqual(@as(usize, 1), ro_hits.?.len);
}

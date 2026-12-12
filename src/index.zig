//! SQLite is a disposable full-text index. Return lines from the Markdown snapshot.
const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const Project = @import("Project.zig");
const Catalog = @import("Catalog.zig");
const Record = @import("Record.zig");
const Str = []const u8;

const Line = struct { number: usize, text: Str };
const schema_version: c_int = 1;

/// One ranked record with its matching source lines.
pub const Match = struct { record: Record.Summary, lines: []const Line };

/// Searches literal terms and retries once with a fresh index after corruption.
pub fn search(project: Project, catalog: Catalog, query: Str) ![]const Match {
    const arena = project.arena;
    var expression = std.Io.Writer.Allocating.init(arena);
    var words = mem.tokenizeAny(u8, query, " \t");
    while (words.next()) |word| {
        if (expression.written().len != 0) try expression.writer.writeAll(" OR ");
        try expression.writer.print("\"{s}\"", .{try mem.replaceOwned(u8, arena, word, "\"", "\"\"")});
    }

    const cache = project.meta.openDir(project.io, "cache", .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => blk: {
            try project.meta.createDirPath(project.io, "cache");
            break :blk try project.meta.openDir(project.io, "cache", .{ .follow_symlinks = false });
        },
        else => return err,
    };
    defer cache.close(project.io);
    const dir = try cache.realPathFileAlloc(project.io, ".", arena);
    const path = try arena.printSentinel("{s}/index.sqlite", .{dir}, 0);
    return queryIndex(path, catalog, expression.written()) catch |err| switch (err) {
        error.CorruptIndex => {
            for ([_]Str{ "index.sqlite", "index.sqlite-journal", "index.sqlite-wal", "index.sqlite-shm" }) |name| {
                cache.deleteFile(project.io, name) catch |del_err| if (del_err != error.FileNotFound) return del_err;
            }
            return queryIndex(path, catalog, expression.written()) catch |retry_err| {
                if (retry_err == error.CorruptIndex) std.debug.print("SQLite index {s}: corrupt index\n", .{path});
                return retry_err;
            };
        },
        else => return err,
    };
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

    const flags = if (read_only)
        sql.SQLITE_OPEN_READONLY | sql.SQLITE_OPEN_NOFOLLOW
    else
        sql.SQLITE_OPEN_READWRITE | sql.SQLITE_OPEN_CREATE | sql.SQLITE_OPEN_NOFOLLOW;
    const open_rc = sql.sqlite3_open_v2(path, &db, flags, null);
    if (read_only and open_rc == sql.SQLITE_CANTOPEN) return null;
    try check(open_rc);
    try check(sql.sqlite3_busy_timeout(db, 5000));
    try check(sql.sqlite3_exec(db, if (read_only)
        "PRAGMA trusted_schema = OFF; BEGIN;"
    else
        "PRAGMA trusted_schema = OFF; PRAGMA synchronous = NORMAL; BEGIN IMMEDIATE;", null, null, null));

    const ver = blk: {
        const s = try prepare(db.?, "PRAGMA user_version");
        defer _ = sql.sqlite3_finalize(s);
        break :blk if (try step(s)) sql.sqlite3_column_int(s, 0) else 0;
    };
    if (ver != schema_version) {
        if (read_only) return null;
        const has_tables = blk: {
            const s = try prepare(db.?, "SELECT 1 FROM sqlite_master LIMIT 1");
            defer _ = sql.sqlite3_finalize(s);
            break :blk try step(s);
        };
        if (ver != 0 or has_tables) return error.CorruptIndex;
        try check(sql.sqlite3_exec(db,
            \\CREATE VIRTUAL TABLE docs USING fts5(id, revision UNINDEXED, markdown);
            \\PRAGMA user_version = 1;
        , null, null, null));
    }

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

/// Returns false in read-only mode when the index needs updates.
fn sync(db: *sql.sqlite3, catalog: Catalog, read_only: bool) !bool {
    const arena = catalog.arena;
    const current = try arena.alloc(bool, catalog.records.count());
    @memset(current, false);
    var matched: usize = 0;
    var stale: std.ArrayList(i64) = .empty;
    const rows = try prepare(db, "SELECT rowid, id, revision FROM docs");
    defer _ = sql.sqlite3_finalize(rows);
    while (try step(rows)) {
        const id = try column(rows, 1);
        if (catalog.records.getIndex(id)) |i| {
            const revision = catalog.records.values()[i].summary.revision;
            if (!current[i] and mem.eql(u8, revision, try column(rows, 2))) {
                current[i] = true;
                matched += 1;
                continue;
            }
        }
        if (read_only) return false;
        try stale.append(arena, sql.sqlite3_column_int64(rows, 0));
    }
    if (read_only) return matched == catalog.records.count();
    if (stale.items.len != 0) {
        const remove = try prepare(db, "DELETE FROM docs WHERE rowid = ?");
        defer _ = sql.sqlite3_finalize(remove);
        for (stale.items) |rowid| {
            try check(sql.sqlite3_bind_int64(remove, 1, rowid));
            _ = try step(remove);
            try check(sql.sqlite3_reset(remove));
        }
    }
    if (matched != catalog.records.count()) {
        const insert = try prepare(db, "INSERT INTO docs VALUES (?, ?, ?)");
        defer _ = sql.sqlite3_finalize(insert);
        for (catalog.records.values(), current) |record, indexed| {
            if (indexed) continue;
            try bind(insert, 1, record.summary.id);
            try bind(insert, 2, record.summary.revision);
            try bind(insert, 3, record.text);
            _ = try step(insert);
            try check(sql.sqlite3_reset(insert));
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

    try project.meta.createDirPath(testing.io, "cache");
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

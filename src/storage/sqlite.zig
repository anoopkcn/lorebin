const sql = @import("sqlite");
const std = @import("std");
const Str = []const u8;

pub fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

pub fn openMemory(schema_sql: [:0]const u8) !*sql.sqlite3 {
    var db: ?*sql.sqlite3 = null;
    errdefer _ = sql.sqlite3_close(db);
    _ = try open(&db, ":memory:", .create);
    try exec(db.?, schema_sql);
    try exec(db.?, "PRAGMA query_only=ON");
    return db.?;
}

pub const Mode = enum { read_only, existing, create };

pub fn open(db: *?*sql.sqlite3, path: [:0]const u8, mode: Mode) !bool {
    const flags = switch (mode) {
        .read_only => sql.SQLITE_OPEN_READONLY,
        .existing => sql.SQLITE_OPEN_READWRITE,
        .create => sql.SQLITE_OPEN_READWRITE | sql.SQLITE_OPEN_CREATE,
    };
    const rc = sql.sqlite3_open_v2(path, db, flags | sql.SQLITE_OPEN_NOFOLLOW, null);
    if (mode == .read_only and rc == sql.SQLITE_CANTOPEN) return false;
    try check(rc);
    try check(sql.sqlite3_busy_timeout(db.*, 5000));
    try exec(db.*.?, "PRAGMA trusted_schema = OFF");
    return true;
}

pub fn prepare(db: *sql.sqlite3, statement: [:0]const u8) !*sql.sqlite3_stmt {
    var stmt: ?*sql.sqlite3_stmt = null;
    try check(sql.sqlite3_prepare_v2(db, statement, -1, &stmt, null));
    return stmt.?;
}

pub fn exec(db: *sql.sqlite3, statement: [:0]const u8) !void {
    try check(sql.sqlite3_exec(db, statement, null, null, null));
}

pub fn bind(stmt: *sql.sqlite3_stmt, index: c_int, text: Str) !void {
    try check(sql.sqlite3_bind_text(stmt, index, text.ptr, @intCast(text.len), null));
}

pub fn bindAll(stmt: *sql.sqlite3_stmt, values: anytype) !void {
    inline for (values, 1..) |value, i| {
        switch (@typeInfo(@TypeOf(value))) {
            .float => try check(sql.sqlite3_bind_double(stmt, i, value)),
            .int => try check(sql.sqlite3_bind_int64(stmt, i, @intCast(value))),
            .optional => if (value) |s| try bind(stmt, i, s) else try check(sql.sqlite3_bind_null(stmt, i)),
            else => try bind(stmt, i, value),
        }
    }
}

pub fn run(stmt: *sql.sqlite3_stmt, values: anytype) !void {
    try bindAll(stmt, values);
    _ = try step(stmt);
    try check(sql.sqlite3_reset(stmt));
}

pub fn step(stmt: *sql.sqlite3_stmt) !bool {
    const rc = sql.sqlite3_step(stmt);
    if (rc == sql.SQLITE_ROW) return true;
    if (rc != sql.SQLITE_DONE) try check(rc);
    return false;
}

pub fn userVersion(db: *sql.sqlite3) !c_int {
    const stmt = try prepare(db, "PRAGMA user_version");
    defer _ = sql.sqlite3_finalize(stmt);
    return if (try step(stmt)) sql.sqlite3_column_int(stmt, 0) else 0;
}

pub fn hasSchema(db: *sql.sqlite3) !bool {
    const stmt = try prepare(db, "SELECT 1 FROM sqlite_schema LIMIT 1");
    defer _ = sql.sqlite3_finalize(stmt);
    return step(stmt);
}

pub fn check(rc: c_int) !void {
    return switch (rc) {
        sql.SQLITE_OK => {},
        sql.SQLITE_CORRUPT, sql.SQLITE_NOTADB => error.CorruptIndex,
        sql.SQLITE_READONLY => error.AccessDenied,
        else => error.IndexFailed,
    };
}

pub fn column(stmt: *sql.sqlite3_stmt, index: c_int) !Str {
    const ptr = sql.sqlite3_column_text(stmt, index) orelse return error.CorruptIndex;
    return ptr[0..@intCast(sql.sqlite3_column_bytes(stmt, index))];
}

pub fn optionalColumn(stmt: *sql.sqlite3_stmt, index: c_int) !?Str {
    if (sql.sqlite3_column_type(stmt, index) == sql.SQLITE_NULL) return null;
    return try column(stmt, index);
}

pub fn copyColumn(arena: std.mem.Allocator, stmt: *sql.sqlite3_stmt, index: c_int) !Str {
    return arena.dupe(u8, try column(stmt, index));
}

pub fn copyOptionalColumn(arena: std.mem.Allocator, stmt: *sql.sqlite3_stmt, index: c_int) !?Str {
    return try arena.dupe(u8, try optionalColumn(stmt, index) orelse return null);
}

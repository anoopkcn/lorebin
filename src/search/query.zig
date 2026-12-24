const std = @import("std");
const diagnostic = @import("../model/diagnostics.zig").diagnostic;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const index = @import("Index.zig");
const Project = @import("../storage/Project.zig");
const Str = []const u8;

const Result = struct {
    columns: []const Str,
    rows: []const []const std.json.Value,

    pub fn print(result: Result, writer: *std.Io.Writer) !void {
        for (result.columns, 0..) |name, i| {
            if (i != 0) try writer.writeByte('\t');
            try writer.print("{f}", .{std.zig.fmtString(name)});
        }
        try writer.writeByte('\n');
        for (result.rows) |row| {
            for (row, 0..) |cell, i| {
                if (i != 0) try writer.writeByte('\t');
                switch (cell) {
                    .null => try writer.writeAll("NULL"),
                    .string => |s| try writer.print("{f}", .{std.zig.fmtString(s)}),
                    .integer => |n| try writer.print("{d}", .{n}),
                    .float => |f| try writer.print("{d}", .{f}),
                    else => unreachable,
                }
            }
            try writer.writeByte('\n');
        }
    }
};

pub fn run(project: Project, text: Str) !Result {
    if (std.mem.findScalar(u8, text, 0) != null or !std.unicode.utf8ValidateSlice(text))
        return invalid("Expected UTF-8 SQL without NUL bytes.");
    const statement = try project.arena.dupeSentinel(u8, text, 0);
    const db = index.openSnapshot(project) catch |err| switch (err) {
        error.FileNotFound, error.NotDir, error.SymLinkLoop, error.CorruptIndex, error.IndexFailed => return error.NoQueryIndex,
        else => return err,
    };
    defer _ = sql.sqlite3_close(db);
    return read(db, project.arena, statement);
}

fn authorize(_: ?*anyopaque, action: c_int, name: [*c]const u8, arg: [*c]const u8, _: [*c]const u8, _: [*c]const u8) callconv(.c) c_int {
    switch (action) {
        sql.SQLITE_READ, sql.SQLITE_SELECT, sql.SQLITE_RECURSIVE, sql.SQLITE_FUNCTION => return sql.SQLITE_OK,
        sql.SQLITE_PRAGMA => {
            const pragma = std.mem.span(name);
            for ([_]Str{ "table_list", "table_info", "table_xinfo", "index_list", "index_info", "index_xinfo", "foreign_key_list" }) |allowed| {
                if (std.ascii.eqlIgnoreCase(pragma, allowed)) return sql.SQLITE_OK;
            }
            if (arg == null) for ([_]Str{ "database_list", "data_version", "schema_version", "user_version", "query_only" }) |allowed| {
                if (std.ascii.eqlIgnoreCase(pragma, allowed)) return sql.SQLITE_OK;
            };
        },
        else => {},
    }
    return sql.SQLITE_DENY;
}

fn invalid(message: Str) error{InvalidQuery} {
    diagnostic(.red, "lorebin query: {s}", .{message});
    return error.InvalidQuery;
}

fn sqlError(db: *sql.sqlite3, rc: c_int) error{ InvalidQuery, IndexFailed, OutOfMemory } {
    return switch (rc) {
        sql.SQLITE_AUTH, sql.SQLITE_READONLY => invalid("Only read-only queries and supported metadata pragmas are allowed."),
        sql.SQLITE_CORRUPT, sql.SQLITE_NOTADB, sql.SQLITE_IOERR, sql.SQLITE_BUSY, sql.SQLITE_LOCKED => error.IndexFailed,
        sql.SQLITE_NOMEM => error.OutOfMemory,
        else => invalid(std.mem.span(sql.sqlite3_errmsg(db))),
    };
}

fn read(db: *sql.sqlite3, arena: std.mem.Allocator, text: [:0]const u8) !Result {
    const expected = "Expected one read-only SQL statement.";
    try sqlite.exec(db, "PRAGMA query_only = ON");
    try sqlite.check(sql.sqlite3_set_authorizer(db, authorize, null));
    var prepared: ?*sql.sqlite3_stmt = null;
    var tail: [*c]const u8 = null;
    const prep = sql.sqlite3_prepare_v2(db, text.ptr, -1, &prepared, &tail);
    if (prep != sql.SQLITE_OK) return sqlError(db, prep);
    const stmt = prepared orelse return invalid(expected);
    defer _ = sql.sqlite3_finalize(stmt);
    const count = sql.sqlite3_column_count(stmt);
    var extra: ?*sql.sqlite3_stmt = null;
    defer _ = sql.sqlite3_finalize(extra);
    if (sql.sqlite3_stmt_readonly(stmt) == 0 or count == 0 or
        sql.sqlite3_prepare_v2(db, tail, -1, &extra, null) != sql.SQLITE_OK or extra != null)
        return invalid(expected);
    const columns = try arena.alloc(Str, @intCast(count));
    for (columns, 0..) |*name, i| {
        const ptr = sql.sqlite3_column_name(stmt, @intCast(i)) orelse return error.OutOfMemory;
        name.* = try arena.dupe(u8, std.mem.span(ptr));
    }
    var rows: std.ArrayList([]const std.json.Value) = .empty;
    while (true) {
        const rc = sql.sqlite3_step(stmt);
        if (rc == sql.SQLITE_DONE) break;
        if (rc != sql.SQLITE_ROW) return sqlError(db, rc);
        const row = try arena.alloc(std.json.Value, columns.len);
        for (row, 0..) |*cell, i| cell.* = try value(arena, stmt, @intCast(i));
        try rows.append(arena, row);
    }
    return .{ .columns = columns, .rows = rows.items };
}

fn value(arena: std.mem.Allocator, stmt: *sql.sqlite3_stmt, i: c_int) !std.json.Value {
    switch (sql.sqlite3_column_type(stmt, i)) {
        sql.SQLITE_NULL => return .null,
        sql.SQLITE_INTEGER => return .{ .integer = sql.sqlite3_column_int64(stmt, i) },
        sql.SQLITE_FLOAT => {
            const f = sql.sqlite3_column_double(stmt, i);
            if (std.math.isFinite(f)) return .{ .float = f };
        },
        sql.SQLITE_BLOB => {
            const ptr = sql.sqlite3_column_blob(stmt, i) orelse return .{ .string = "X''" };
            const bytes = @as([*]const u8, @ptrCast(ptr))[0..@intCast(sql.sqlite3_column_bytes(stmt, i))];
            return .{ .string = try arena.print("X'{X}'", .{bytes}) };
        },
        else => {},
    }
    const bytes = try sqlite.column(stmt, i);
    if (!std.unicode.utf8ValidateSlice(bytes)) return .{ .string = try arena.print("X'{X}'", .{bytes}) };
    return .{ .string = try arena.dupe(u8, bytes) };
}

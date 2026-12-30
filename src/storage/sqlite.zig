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

pub const Partition = struct {
    prefix: Str,
    number: i64,

    const tables = std.StaticStringMap(void).initComptime(.{
        .{"docs"},            .{"spelling"},    .{"vocabulary"},   .{"records"},          .{"content"},       .{"generation"},          .{"subjects"},
        .{"conditions"},      .{"metrics"},     .{"plans"},        .{"properties"},       .{"sections"},      .{"files"},               .{"tags"},
        .{"links"},           .{"plans_watch"}, .{"plans_due"},    .{"records_subject"},  .{"note_identity"}, .{"conditions_key"},      .{"records_created"},
        .{"records_updated"}, .{"files_path"},  .{"links_target"}, .{"links_supersedes"}, .{"records_slug"},  .{"records_kind_status"}, .{"tags_tag"},
    });

    pub fn set(db: *sql.sqlite3, arena: std.mem.Allocator, number: i64) !void {
        const part = try arena.create(Partition);
        part.* = .{ .number = number, .prefix = try arena.print("i{d}_", .{number}) };
        try check(sql.sqlite3_set_clientdata(db, "lorebin.index", part, null));
    }

    pub fn get(db: *sql.sqlite3) ?*Partition {
        return @ptrCast(@alignCast(sql.sqlite3_get_clientdata(db, "lorebin.index") orelse return null));
    }

    fn identifier(c: u8) bool {
        return std.ascii.isAlphanumeric(c) or c == '_' or c == '$' or c >= 128;
    }

    pub fn logicalName(part: Partition, name: Str) Str {
        const bare = std.mem.cutPrefix(u8, name, part.prefix) orelse return name;
        return if (known(bare)) bare else name;
    }

    fn known(name: Str) bool {
        var lower: [24]u8 = undefined;
        return name.len <= lower.len and tables.has(std.ascii.lowerString(&lower, name));
    }

    pub fn qualify(part: Partition, alloc: std.mem.Allocator, statement: Str) ![:0]const u8 {
        var result: std.ArrayList(u8) = .empty;
        errdefer result.deinit(alloc);
        var start: usize = 0;
        var i: usize = 0;
        while (i < statement.len) {
            const c = statement[i];
            if (c == '-' and std.mem.startsWith(u8, statement[i..], "--")) {
                i = std.mem.findScalarPos(u8, statement, i + 2, '\n') orelse break;
                continue;
            }
            if (c == '/' and std.mem.startsWith(u8, statement[i..], "/*")) {
                i = (std.mem.findPos(u8, statement, i + 2, "*/") orelse break) + 2;
                continue;
            }
            const word = i;
            if (c == 39 or c == '"' or c == 96 or c == '[') {
                const end = std.mem.findScalarPos(u8, statement, i + 1, if (c == '[') ']' else c) orelse break;
                i = end + 1;
                if (c == 39 or !known(statement[word + 1 .. end])) continue;
            } else {
                if (!identifier(c)) {
                    i += 1;
                    continue;
                }
                while (i < statement.len and identifier(statement[i])) i += 1;
                if (i < statement.len and statement[i] == '=') continue;
                if (!known(statement[word..i])) continue;
            }
            const offset = if (identifier(c)) word else word + 1;
            try result.appendSlice(alloc, statement[start..offset]);
            try result.appendSlice(alloc, part.prefix);
            start = offset;
        }
        try result.appendSlice(alloc, statement[start..]);
        return result.toOwnedSliceSentinel(alloc, 0);
    }
};

pub fn prepare(db: *sql.sqlite3, statement: [:0]const u8) !*sql.sqlite3_stmt {
    var stmt: ?*sql.sqlite3_stmt = null;
    const alloc = std.heap.c_allocator;
    const scoped = if (Partition.get(db)) |part| try part.qualify(alloc, statement) else statement;
    defer if (scoped.ptr != statement.ptr) alloc.free(scoped);
    try check(sql.sqlite3_prepare_v2(db, scoped, -1, &stmt, null));
    return stmt.?;
}

pub fn exec(db: *sql.sqlite3, statement: [:0]const u8) !void {
    const alloc = std.heap.c_allocator;
    const scoped = if (Partition.get(db)) |part| try part.qualify(alloc, statement) else statement;
    defer if (scoped.ptr != statement.ptr) alloc.free(scoped);
    try check(sql.sqlite3_exec(db, scoped, null, null, null));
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

const std = @import("std");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Record = @import("Record.zig");
const Str = []const u8;
const Statement = *sql.sqlite3_stmt;

const Table = enum { records, sections, files, tags, links };
const Queries = std.EnumArray(Table, [:0]const u8);

pub const inserts = Queries.init(.{
    .records = "INSERT INTO records VALUES (?,?,?,?,?)",
    .sections = "INSERT INTO sections VALUES (?,?,?,?,?,?,?)",
    .files = "INSERT INTO files VALUES (?,?,?)",
    .tags = "INSERT INTO tags VALUES (?,?,?)",
    .links = "INSERT INTO links VALUES (?,?,?,?,?)",
});

pub const Rows = struct {
    statements: std.EnumArray(Table, Statement),

    pub fn init(db: *sql.sqlite3, queries: Queries) !Rows {
        var rows: Rows = undefined;
        for (&rows.statements.values, queries.values, 0..) |*stmt, query, i| {
            stmt.* = sqlite.prepare(db, query) catch |err| {
                for (rows.statements.values[0..i]) |prepared| _ = sql.sqlite3_finalize(prepared);
                return err;
            };
        }
        return rows;
    }

    pub fn deinit(rows: Rows) void {
        for (rows.statements.values) |stmt| _ = sql.sqlite3_finalize(stmt);
    }

    pub fn insert(rows: Rows, doc: i64, record: Record) !void {
        const s = record.summary;
        try sqlite.run(rows.statements.get(.records), .{ doc, s.title, @tagName(s.type), s.status, record.verified });
        for (record.sections, 0..) |section, i| {
            const body = @intFromPtr(section.text.ptr) - @intFromPtr(record.text.ptr);
            try sqlite.run(rows.statements.get(.sections), .{ doc, i, section.heading, section.level, section.start, body, body + section.text.len });
        }
        for (record.files, 0..) |file, i| try sqlite.run(rows.statements.get(.files), .{ doc, i, file });
        for (record.tags, 0..) |tag, i| try sqlite.run(rows.statements.get(.tags), .{ doc, i, tag });
        for (record.links, 0..) |link, i| try sqlite.run(rows.statements.get(.links), .{ doc, i, @tagName(link.kind), link.target, link.line });
    }
};

fn text(arena: std.mem.Allocator, stmt: Statement, i: c_int) !Str {
    return arena.dupe(u8, try sqlite.column(stmt, i));
}

fn optionalText(arena: std.mem.Allocator, stmt: Statement, i: c_int) !?Str {
    return try arena.dupe(u8, try sqlite.optionalColumn(stmt, i) orelse return null);
}

pub fn summary(arena: std.mem.Allocator, stmt: Statement) !Record.Summary {
    const id = try text(arena, stmt, 0);
    return .{
        .id = id,
        .path = try std.mem.concat(arena, u8, &.{ ".lorebin/records/", id, "/RECORD.md" }),
        .revision = try text(arena, stmt, 1),
        .title = try text(arena, stmt, 2),
        .type = std.meta.stringToEnum(Record.Kind, try sqlite.column(stmt, 3)) orelse return error.CorruptIndex,
        .status = try optionalText(arena, stmt, 4),
    };
}

const std = @import("std");
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const Record = @import("../model/Record.zig");
const Str = []const u8;
const Statement = *sql.sqlite3_stmt;

const Table = enum { records, sections, files, tags, links, conditions, metrics, properties };
const Queries = std.EnumArray(Table, [:0]const u8);

pub const inserts = Queries.init(.{
    .conditions = "INSERT INTO conditions VALUES (?,?,?,?)",
    .metrics = "INSERT INTO metrics VALUES (?,?,?,?,?)",
    .properties = "INSERT INTO properties VALUES (?,?,?)",
    .records = "INSERT INTO content VALUES (?,?,?,?)",
    .sections = "INSERT INTO sections VALUES (?,?,?,?,?,?,?)",
    .files = "INSERT INTO files VALUES (?,?,?)",
    .tags = "INSERT INTO tags VALUES (?,?,?)",
    .links = "INSERT INTO links VALUES (?,?,?,?,?,?,?,?,?)",
});

pub const selects = Queries.init(.{
    .conditions = "SELECT name, value FROM conditions WHERE doc = ? ORDER BY position",
    .metrics = "SELECT name, value FROM metrics WHERE doc = ? ORDER BY position",
    .properties = "SELECT name, value FROM properties WHERE doc = ?",
    .records = "SELECT id, revision, title, kind, status, slug, created, updated, verified, markdown, updated_key, subject, checked_files, disposition, statement FROM records JOIN content USING(doc) WHERE doc = ?",
    .sections = "SELECT heading, level, start, body, end FROM sections WHERE doc = ? ORDER BY position",
    .files = "SELECT path FROM files WHERE doc = ? ORDER BY position",
    .tags = "SELECT tag FROM tags WHERE doc = ? ORDER BY position",
    .links = "SELECT kind, target, line, supersedes, contradicts, is_constraint, revision FROM links WHERE doc = ? ORDER BY position",
});

pub fn readLinkProperties(arena: std.mem.Allocator, stmt: Statement, first: c_int) !Record.LinkProperties {
    return .{
        .supersedes = sql.sqlite3_column_int(stmt, first) != 0,
        .contradicts = sql.sqlite3_column_int(stmt, first + 1) != 0,
        .constraint = sql.sqlite3_column_int(stmt, first + 2) != 0,
        .revision = try optionalText(arena, stmt, first + 3),
    };
}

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

    pub fn insert(rows: Rows, doc: i64, record: Record, spans: ?Str) !void {
        const stmt = rows.statements.get(.records);
        if (spans) |data| {
            try sqlite.check(sql.sqlite3_bind_blob(stmt, 3, data.ptr, @intCast(data.len), null));
        } else try sqlite.check(sql.sqlite3_bind_null(stmt, 3));
        try sqlite.check(sql.sqlite3_bind_int64(stmt, 4, @intCast(record.updated_key)));
        try sqlite.run(stmt, .{ doc, record.text });
        for (record.conditions, 0..) |entry, i| try sqlite.run(rows.statements.get(.conditions), .{ doc, i, entry.name, entry.value });
        const properties = rows.statements.get(.properties);
        inline for (.{ "command", "producer", "run", "event" }, .{ "COMMAND", "PRODUCER", "RUN", "EVENT" }) |name, label| {
            if (@field(record.content.execution, name)) |v| try sqlite.run(properties, .{ doc, @as(Str, label), v });
        }
        const data = record.content.data;
        if (!data.empty() or record.summary.type == .rule) try sqlite.run(properties, .{ doc, "DATA", data.bytes });
        if (record.summary.type == .note) {
            var entries = data.value.object.iterator();
            var i_metric: usize = 0;
            while (entries.next()) |entry| {
                const metric = Record.model.Data.metric(entry.key_ptr.*, entry.value_ptr.*) orelse continue;
                try sqlite.run(rows.statements.get(.metrics), .{ doc, i_metric, metric.name, metric.value, metric.unit });
                i_metric += 1;
            }
        }
        for (record.sections, 0..) |section, i| {
            const body = @intFromPtr(section.text.ptr) - @intFromPtr(record.text.ptr);
            try sqlite.run(rows.statements.get(.sections), .{ doc, i, section.heading, section.level, section.start, body, body + section.text.len });
        }
        for (record.files, 0..) |file, i| try sqlite.run(rows.statements.get(.files), .{ doc, i, file });
        for (record.tags, 0..) |tag, i| try sqlite.run(rows.statements.get(.tags), .{ doc, i, tag });
        for (record.links, 0..) |link, i| try sqlite.run(rows.statements.get(.links), .{ doc, i, @tagName(link.kind), link.target, link.line, link.properties.revision, @intFromBool(link.properties.supersedes), @intFromBool(link.properties.contradicts), @intFromBool(link.properties.constraint) });
    }

    fn select(rows: Rows, table: Table, doc: i64) !Statement {
        const stmt = rows.statements.get(table);
        try sqlite.check(sql.sqlite3_reset(stmt));
        try sqlite.check(sql.sqlite3_bind_int64(stmt, 1, doc));
        return stmt;
    }

    pub fn strings(rows: Rows, arena: std.mem.Allocator, table: Table, doc: i64) ![]const Str {
        const stmt = try rows.select(table, doc);
        var list: std.ArrayList(Str) = .empty;
        while (try sqlite.step(stmt)) try list.append(arena, try text(arena, stmt, 0));
        return list.items;
    }

    pub fn links(rows: Rows, arena: std.mem.Allocator, doc: i64, has_links: bool) ![]const Record.Link {
        if (!has_links) return &.{};
        const edges = try rows.select(.links, doc);
        var list: std.ArrayList(Record.Link) = .empty;
        while (try sqlite.step(edges)) {
            try list.append(arena, .{
                .kind = std.meta.stringToEnum(Record.LinkField, try sqlite.column(edges, 0)) orelse return error.CorruptIndex,
                .target = try text(arena, edges, 1),
                .line = try number(edges, 2),
                .properties = try readLinkProperties(arena, edges, 3),
            });
        }
        return list.items;
    }

    pub fn readGraph(rows: Rows, arena: std.mem.Allocator, doc: i64) !Record {
        const row = try rows.select(.records, doc);
        if (!try sqlite.step(row)) return error.CorruptIndex;
        return Record.parseStored(arena, try text(arena, row, 0), try text(arena, row, 9), try text(arena, row, 1));
    }

    pub fn read(rows: Rows, arena: std.mem.Allocator, doc: i64, has_links: bool) !Record {
        var record = try rows.readSearchable(arena, doc, has_links);
        try rows.readContent(arena, doc, &record);
        return record;
    }

    pub fn readContent(rows: Rows, arena: std.mem.Allocator, doc: i64, record: *Record) !void {
        var fields: Record.model.Fields = .{};
        fields.conditions = try readConditions(arena, try rows.select(.conditions, doc));
        const properties = try rows.select(.properties, doc);
        while (try sqlite.step(properties)) {
            if (!try fields.property(arena, try sqlite.column(properties, 0), try text(arena, properties, 1))) return error.CorruptIndex;
        }
        record.content = fields.content(record.sections) catch return error.CorruptIndex;
        record.conditions = fields.conditions.items;
    }

    pub fn readSearchable(rows: Rows, arena: std.mem.Allocator, doc: i64, has_links: bool) !Record {
        const row = try rows.select(.records, doc);
        if (!try sqlite.step(row)) return error.CorruptIndex;
        const markdown = try text(arena, row, 9);
        const parts = try rows.select(.sections, doc);
        var sections: std.ArrayList(Record.Section) = .empty;
        while (try sqlite.step(parts)) {
            const start = try number(parts, 2);
            const body = try number(parts, 3);
            const end = try number(parts, 4);
            if (start > body or body > end or end > markdown.len) return error.CorruptIndex;
            try sections.append(arena, .{
                .heading = try text(arena, parts, 0),
                .level = try number(parts, 1),
                .start = start,
                .text = markdown[body..end],
            });
        }
        if (sections.items.len == 0) return error.CorruptIndex;
        const key = try number(row, 10);
        const header = markdown[0 .. @intFromPtr(sections.items[0].text.ptr) - @intFromPtr(markdown.ptr)];
        if (key != 0 and (key >= header.len or !std.mem.startsWith(u8, header[key..], "UPDATED"))) return error.CorruptIndex;

        const info = try summary(arena, row, 13);
        return .{
            .summary = info,
            .statement = .init(try text(arena, row, 14)),
            .content = .{},
            .subject = try optionalText(arena, row, 11),
            .text = markdown,
            .updated_key = key,
            .verified = try optionalText(arena, row, 8),
            .checked_files = try optionalText(arena, row, 12),
            .sections = sections.items,
            .files = try rows.strings(arena, .files, doc),
            .tags = try rows.strings(arena, .tags, doc),
            .links = try rows.links(arena, doc, has_links),
        };
    }
};

pub fn readConditions(arena: std.mem.Allocator, stmt: Statement) !std.ArrayList(Record.model.Condition) {
    var conditions: std.ArrayList(Record.model.Condition) = .empty;
    while (try sqlite.step(stmt)) try conditions.append(arena, .{ .name = try text(arena, stmt, 0), .value = try text(arena, stmt, 1) });
    return conditions;
}

pub fn summary(arena: std.mem.Allocator, row: Statement, disposition_column: c_int) !Record.Summary {
    const id = try text(arena, row, 0);
    const kind = std.meta.stringToEnum(Record.Kind, try sqlite.column(row, 3)) orelse return error.CorruptIndex;
    const status = try optionalText(arena, row, 4);
    if (kind == .task and status == null) return error.CorruptIndex;
    return .{
        .id = id,
        .path = try arena.print(".lorebin/records/{s}/RECORD.md", .{id}),
        .revision = try text(arena, row, 1),
        .title = try text(arena, row, 2),
        .type = kind,
        .status = status,
        .disposition = if (try sqlite.optionalColumn(row, disposition_column)) |v| std.meta.stringToEnum(Record.Standing.Disposition, v) orelse return error.CorruptIndex else null,
        .slug = try optionalText(arena, row, 5),
        .created = try text(arena, row, 6),
        .updated = try text(arena, row, 7),
    };
}

const text = sqlite.copyColumn;
const optionalText = sqlite.copyOptionalColumn;

fn number(stmt: Statement, i: c_int) !usize {
    return std.math.cast(usize, sql.sqlite3_column_int64(stmt, i)) orelse error.CorruptIndex;
}

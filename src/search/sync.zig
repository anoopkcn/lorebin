const sync = @This();
const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const Project = @import("../storage/Project.zig");
const Catalog = @import("../storage/Catalog.zig");
const Record = @import("../model/Record.zig");
const Replacements = @import("../engine/Replacements.zig");
const ContextQuery = @import("ContextQuery.zig");
const Str = []const u8;

const snapshot = @import("snapshot.zig");
pub const Cached = snapshot.Cached;
pub const Cache = snapshot.Cache;

pub fn cached(p: Project, ids: []const Str) ?Cache {
    return snapshot.cached(p.checkout(), ids);
}

pub fn cachePath(p: Project) ![:0]const u8 {
    return snapshot.cachePath(p.checkout());
}

pub fn openSnapshot(p: Project) !*sql.sqlite3 {
    return snapshot.openSnapshot(p.checkout());
}

pub const begin = snapshot.begin;
pub const open = snapshot.open;

pub const metadata = struct {
    const Statement = *sql.sqlite3_stmt;
    const text = sqlite.copyColumn;
    const optionalText = sqlite.copyOptionalColumn;

    const InsertTable = enum { records, sections, files, tags, links, conditions, metrics, properties };
    pub const SelectTable = enum { records, sections, files, tags, links, conditions, properties };

    const inserts = std.EnumArray(InsertTable, [:0]const u8).init(.{
        .conditions = "INSERT INTO conditions VALUES (?,?,?,?)",
        .metrics = "INSERT INTO metrics VALUES (?,?,?,?,?)",
        .properties = "INSERT INTO properties VALUES (?,?,?)",
        .records = "INSERT INTO content VALUES (?,?,?,?)",
        .sections = "INSERT INTO sections VALUES (?,?,?,?,?,?,?)",
        .files = "INSERT INTO files VALUES (?,?,?)",
        .tags = "INSERT INTO tags VALUES (?,?,?)",
        .links = "INSERT INTO links VALUES (?,?,?,?,?,?,?,?,?)",
    });

    pub const conditions_query = "SELECT name, value FROM conditions WHERE doc = ? ORDER BY position";

    const selects = std.EnumArray(SelectTable, [:0]const u8).init(.{
        .conditions = conditions_query,
        .properties = "SELECT name, value FROM properties WHERE doc = ?",
        .records = "SELECT id, revision, title, kind, status, slug, created, updated, verified, markdown, updated_key, subject, checked_files, disposition, statement FROM records JOIN content USING(doc) WHERE doc = ?",
        .sections = "SELECT heading, level, start, body, end FROM sections WHERE doc = ? ORDER BY position",
        .files = "SELECT path FROM files WHERE doc = ? ORDER BY position",
        .tags = "SELECT tag FROM tags WHERE doc = ? ORDER BY position",
        .links = "SELECT kind, target, line, supersedes, contradicts, is_constraint, revision FROM links WHERE doc = ? ORDER BY position",
    });

    fn prepareAll(comptime T: type, db: *sql.sqlite3, queries: std.EnumArray(T, [:0]const u8)) !std.EnumArray(T, Statement) {
        var stmts: std.EnumArray(T, Statement) = undefined;
        for (&stmts.values, queries.values, 0..) |*stmt, q, i| {
            stmt.* = sqlite.prepare(db, q) catch |err| {
                for (stmts.values[0..i]) |prepared| _ = sql.sqlite3_finalize(prepared);
                return err;
            };
        }
        return stmts;
    }

    pub fn lookupDoc(stmt: Statement, id: Str) !i64 {
        try sqlite.check(sql.sqlite3_reset(stmt));
        try sqlite.bind(stmt, 1, id);
        if (!try sqlite.step(stmt)) return error.CorruptIndex;
        return sql.sqlite3_column_int64(stmt, 0);
    }

    pub fn readLinkProperties(arena: mem.Allocator, stmt: Statement, first: c_int) !Record.LinkProperties {
        return .{
            .supersedes = sql.sqlite3_column_int(stmt, first) != 0,
            .contradicts = sql.sqlite3_column_int(stmt, first + 1) != 0,
            .constraint = sql.sqlite3_column_int(stmt, first + 2) != 0,
            .revision = try optionalText(arena, stmt, first + 3),
        };
    }

    pub const Writer = struct {
        statements: std.EnumArray(InsertTable, Statement),

        pub fn init(db: *sql.sqlite3) !Writer {
            return .{ .statements = try prepareAll(InsertTable, db, inserts) };
        }

        pub fn deinit(writer: Writer) void {
            for (writer.statements.values) |stmt| _ = sql.sqlite3_finalize(stmt);
        }

        pub fn insert(writer: Writer, doc: i64, record: Record, spans: ?Str) !void {
            const stmt = writer.statements.get(.records);
            if (spans) |data| {
                try sqlite.check(sql.sqlite3_bind_blob(stmt, 3, data.ptr, @intCast(data.len), null));
            } else try sqlite.check(sql.sqlite3_bind_null(stmt, 3));
            try sqlite.check(sql.sqlite3_bind_int64(stmt, 4, @intCast(record.updated_key)));
            try sqlite.run(stmt, .{ doc, record.text });
            for (record.conditions, 0..) |entry, i| try sqlite.run(writer.statements.get(.conditions), .{ doc, i, entry.name, entry.value });
            const properties = writer.statements.get(.properties);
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
                    try sqlite.run(writer.statements.get(.metrics), .{ doc, i_metric, metric.name, metric.value, metric.unit });
                    i_metric += 1;
                }
            }
            for (record.sections, 0..) |section, i| {
                const body = @intFromPtr(section.text.ptr) - @intFromPtr(record.text.ptr);
                try sqlite.run(writer.statements.get(.sections), .{ doc, i, section.heading, section.level, section.start, body, body + section.text.len });
            }
            for (record.files, 0..) |file, i| try sqlite.run(writer.statements.get(.files), .{ doc, i, file });
            for (record.tags, 0..) |tag, i| try sqlite.run(writer.statements.get(.tags), .{ doc, i, tag });
            for (record.links, 0..) |link, i| try sqlite.run(writer.statements.get(.links), .{ doc, i, @tagName(link.kind), link.target, link.line, link.properties.revision, @intFromBool(link.properties.supersedes), @intFromBool(link.properties.contradicts), @intFromBool(link.properties.constraint) });
        }
    };

    pub const Reader = struct {
        statements: std.EnumArray(SelectTable, Statement),

        pub fn init(db: *sql.sqlite3) !Reader {
            return .{ .statements = try prepareAll(SelectTable, db, selects) };
        }

        pub fn deinit(reader: Reader) void {
            for (reader.statements.values) |stmt| _ = sql.sqlite3_finalize(stmt);
        }

        fn select(reader: Reader, table: SelectTable, doc: i64) !Statement {
            const stmt = reader.statements.get(table);
            try sqlite.check(sql.sqlite3_reset(stmt));
            try sqlite.check(sql.sqlite3_bind_int64(stmt, 1, doc));
            return stmt;
        }

        pub fn strings(reader: Reader, arena: mem.Allocator, table: SelectTable, doc: i64) ![]const Str {
            const stmt = try reader.select(table, doc);
            var list: std.ArrayList(Str) = .empty;
            while (try sqlite.step(stmt)) try list.append(arena, try text(arena, stmt, 0));
            return list.items;
        }

        pub fn links(reader: Reader, arena: mem.Allocator, doc: i64, has_links: bool) ![]const Record.Link {
            if (!has_links) return &.{};
            const edges = try reader.select(.links, doc);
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

        pub fn read(reader: Reader, arena: mem.Allocator, doc: i64, has_links: bool) !Record {
            var record = try reader.readSearchable(arena, doc, has_links);
            try reader.readContent(arena, doc, &record);
            return record;
        }

        pub fn readContent(reader: Reader, arena: mem.Allocator, doc: i64, record: *Record) !void {
            var fields: Record.model.Fields = .{};
            fields.conditions = try readConditions(arena, try reader.select(.conditions, doc));
            const properties = try reader.select(.properties, doc);
            while (try sqlite.step(properties)) {
                if (!try fields.property(arena, try sqlite.column(properties, 0), try text(arena, properties, 1))) return error.CorruptIndex;
            }
            record.content = fields.content(record.sections) catch return error.CorruptIndex;
            record.conditions = fields.conditions.items;
        }

        pub fn readSearchable(reader: Reader, arena: mem.Allocator, doc: i64, has_links: bool) !Record {
            const row = try reader.select(.records, doc);
            if (!try sqlite.step(row)) return error.CorruptIndex;
            const markdown = try text(arena, row, 9);
            const parts = try reader.select(.sections, doc);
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
            if (key != 0 and (key >= header.len or !mem.startsWith(u8, header[key..], "UPDATED"))) return error.CorruptIndex;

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
                .files = try reader.strings(arena, .files, doc),
                .tags = try reader.strings(arena, .tags, doc),
                .links = try reader.links(arena, doc, has_links),
            };
        }
    };

    pub fn readConditions(arena: mem.Allocator, stmt: Statement) !std.ArrayList(Record.model.Condition) {
        var conditions: std.ArrayList(Record.model.Condition) = .empty;
        while (try sqlite.step(stmt)) try conditions.append(arena, .{ .name = try text(arena, stmt, 0), .value = try text(arena, stmt, 1) });
        return conditions;
    }

    pub fn summary(arena: mem.Allocator, row: Statement, disposition_column: c_int) !Record.Summary {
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

    fn number(stmt: Statement, i: c_int) !usize {
        return std.math.cast(usize, sql.sqlite3_column_int64(stmt, i)) orelse error.CorruptIndex;
    }
};

pub const ReplacementRows = struct {
    fn readDomain(arena: mem.Allocator, stmt: *sql.sqlite3_stmt, first: c_int, conditions: *sql.sqlite3_stmt) !Record.Domain {
        try sqlite.check(sql.sqlite3_reset(conditions));
        try sqlite.bindAll(conditions, .{sql.sqlite3_column_int64(stmt, first)});
        return .{
            .kind = std.meta.stringToEnum(Record.Kind, try sqlite.column(stmt, first + 1)) orelse return error.CorruptIndex,
            .subject = try sqlite.optionalColumn(stmt, first + 2),
            .conditions = (try metadata.readConditions(arena, conditions)).items,
        };
    }

    pub fn readLinks(db: *sql.sqlite3, arena: mem.Allocator) !Replacements {
        const stmt = try sqlite.prepare(db,
            \\SELECT r.id, l.target, r.status, l.kind, r.doc, r.kind, r.subject, old.doc, old.kind, old.subject,
            \\       l.supersedes, l.contradicts, l.is_constraint, l.revision FROM links l
            \\JOIN records r ON r.doc = l.doc JOIN records old ON old.id = l.target
            \\WHERE l.supersedes
            \\ORDER BY r.id, l.position
        );
        defer _ = sql.sqlite3_finalize(stmt);
        const conditions = try sqlite.prepare(db, metadata.conditions_query);
        defer _ = sql.sqlite3_finalize(conditions);
        var graph: Replacements.Graph = .{};
        while (try sqlite.step(stmt)) {
            if (Record.isUnapproved(try sqlite.optionalColumn(stmt, 2))) continue;
            const newer = try readDomain(arena, stmt, 4, conditions);
            const older = try readDomain(arena, stmt, 7, conditions);
            const link = Record.Link{
                .kind = std.meta.stringToEnum(Record.LinkField, try sqlite.column(stmt, 3)) orelse return error.CorruptIndex,
                .target = try sqlite.copyColumn(arena, stmt, 1),
                .line = 0,
                .properties = try metadata.readLinkProperties(arena, stmt, 10),
            };
            try graph.consider(arena, try sqlite.copyColumn(arena, stmt, 0), newer, link, older);
        }
        return graph.resolve(arena);
    }

    pub fn read(db: *sql.sqlite3, arena: mem.Allocator) !Replacements {
        var result = try readLinks(db, arena);
        const stmt = try sqlite.prepare(db,
            \\SELECT r.doc, r.id, r.status, r.subject, p.value FROM records r
            \\JOIN properties p ON p.doc = r.doc AND p.name = 'DATA'
            \\WHERE +r.kind = 'rule' AND r.disposition IS NULL AND r.subject IN (
            \\  SELECT subject FROM records WHERE +kind = 'rule' AND subject IS NOT NULL
            \\  GROUP BY subject HAVING count(*) > 1
            \\) ORDER BY r.id
        );
        defer _ = sql.sqlite3_finalize(stmt);
        const conditions = try sqlite.prepare(db, metadata.conditions_query);
        defer _ = sql.sqlite3_finalize(conditions);
        var choices: Replacements.Choices = .{};
        while (try sqlite.step(stmt)) {
            if (Record.isUnapproved(try sqlite.optionalColumn(stmt, 2)) or result.by_predecessor.contains(try sqlite.column(stmt, 1))) continue;
            try sqlite.check(sql.sqlite3_reset(conditions));
            try sqlite.bindAll(conditions, .{sql.sqlite3_column_int64(stmt, 0)});
            const domain = Record.Domain{
                .kind = .rule,
                .subject = try sqlite.copyColumn(arena, stmt, 3),
                .conditions = (try metadata.readConditions(arena, conditions)).items,
            };
            try choices.add(arena, &result, try sqlite.copyColumn(arena, stmt, 1), domain, try sqlite.copyColumn(arena, stmt, 4));
        }
        return result;
    }
};

fn workflowColumn(arena: mem.Allocator, record: Record) !?Str {
    if (record.summary.type != .task) return null;
    const flow = record.workflow.?;
    return try std.json.Stringify.valueAlloc(arena, flow, .{ .emit_null_optional_fields = false });
}

fn checkedFilesColumn(arena: mem.Allocator, record: Record) !?Str {
    var actions = mem.reverseIterator(record.actions);
    while (actions.next()) |action| {
        if (action.data.object.contains("checked_at")) return try std.json.Stringify.valueAlloc(arena, action.data, .{});
    }
    return null;
}

pub const Change = union(enum) { put: Record, remove: Str };

fn updateRecord(db: *sql.sqlite3, arena: mem.Allocator, change: Change) !void {
    const doc = blk: {
        const lookup = try sqlite.prepare(db, "SELECT doc FROM records WHERE id = ?");
        defer _ = sql.sqlite3_finalize(lookup);
        try sqlite.bind(lookup, 1, if (change == .put) change.put.summary.id else change.remove);
        break :blk if (try sqlite.step(lookup)) sql.sqlite3_column_int64(lookup, 0) else null;
    };
    try apply(db, arena, .{
        .remove = if (doc) |id| &.{id} else &.{},
        .put = if (change == .put) &.{.{ .record = &change.put }} else &.{},
    });
}

pub fn apply(db: *sql.sqlite3, arena: mem.Allocator, changes: Changes) !void {
    if (sql.sqlite3_db_readonly(db, "main") == 1) {
        if (changes.put.len != 0 or changes.remove.len != 0) return error.IndexFailed;
        return;
    }
    if (changes.remove.len != 0 or changes.put.len != 0)
        try sqlite.exec(db, "UPDATE generation SET token = randomblob(16)");
    if (changes.remove.len != 0) for ([_][:0]const u8{
        "DELETE FROM docs WHERE rowid = ?",
        "DELETE FROM spelling WHERE rowid = ?",
        "DELETE FROM records WHERE doc = ?",
        "DELETE FROM content WHERE doc = ?",
        "DELETE FROM sections WHERE doc = ?",
        "DELETE FROM conditions WHERE doc = ?",
        "DELETE FROM metrics WHERE doc = ?",
        "DELETE FROM plans WHERE doc = ?",
        "DELETE FROM properties WHERE doc = ?",
        "DELETE FROM files WHERE doc = ?",
        "DELETE FROM tags WHERE doc = ?",
        "DELETE FROM links WHERE doc = ?",
    }) |text| {
        const remove = try sqlite.prepare(db, text);
        defer _ = sql.sqlite3_finalize(remove);
        for (changes.remove) |doc| try sqlite.run(remove, .{doc});
    };
    if (changes.restamp.len != 0) {
        const update_stamp = try sqlite.prepare(db, "UPDATE records SET stamp = ? WHERE doc = ?");
        defer _ = sql.sqlite3_finalize(update_stamp);
        for (changes.restamp) |r| try sqlite.run(update_stamp, .{ r.stamp, r.doc });
    }
    if (changes.put.len != 0) {
        const fields = try metadata.Writer.init(db);
        defer fields.deinit();
        const insert_record = try sqlite.prepare(db, "INSERT INTO records(id, revision, stamp, title, kind, status, slug, verified, created, updated, subject, workflow, checked_files, disposition, statement) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)");
        defer _ = sql.sqlite3_finalize(insert_record);
        const insert_plan = try sqlite.prepare(db, "INSERT INTO plans VALUES(?,?,?,?,?)");
        defer _ = sql.sqlite3_finalize(insert_plan);
        var buffer: std.ArrayList(u8) = .empty;
        defer buffer.deinit(arena);
        const insert_doc = try sqlite.prepare(db, "INSERT INTO docs(rowid, markdown, id, parts) VALUES (?, ?, ?, ?)");
        defer _ = sql.sqlite3_finalize(insert_doc);
        const insert_spelling = try sqlite.prepare(db, "INSERT INTO spelling(rowid, words) VALUES (?, ?)");
        defer _ = sql.sqlite3_finalize(insert_spelling);
        for (changes.put) |item| {
            const record = item.record.*;
            const s = record.summary;
            try ContextQuery.collectSpellingWords(arena, &buffer, record);
            try sqlite.run(insert_record, .{ s.id, s.revision, item.stamp, s.title, @tagName(s.type), s.status, s.slug, record.verified, s.created, s.updated, record.subject, try workflowColumn(arena, record), try checkedFilesColumn(arena, record), if (s.disposition) |v| @tagName(v) else null, record.statement.bytes });
            const doc = sql.sqlite3_last_insert_rowid(db);
            try sqlite.run(insert_spelling, .{ doc, buffer.items });
            try sqlite.check(sql.sqlite3_clear_bindings(insert_spelling));
            for (record.actions, 0..) |action, i| {
                if (action.period() != .future) continue;
                if (!action.statement.eql(record.statement)) continue;
                var watch: ?Str = null;
                var prerequisite: ?Str = null;
                if (action.trigger) |trigger| switch (trigger) {
                    .changed => |c| watch = c.name,
                    .closed => |id| prerequisite = id,
                };
                try sqlite.run(insert_plan, .{ doc, i, watch, prerequisite, action.due });
            }
            const searchable = if (record.updated_key == 0 and record.actions.len == 0) record.text else blk: {
                try buffer.resize(arena, record.text.len);
                @memcpy(buffer.items, record.text);
                if (record.updated_key != 0) @memset(buffer.items[record.updated_key..][0.."UPDATED".len], ' ');
                if (record.actions.len != 0) for (record.properties) |prop| {
                    if (!mem.eql(u8, prop.key, "ACTION")) continue;
                    const start = @intFromPtr(prop.span.ptr) - @intFromPtr(record.text.ptr);
                    @memset(buffer.items[start..][0..mem.trimEnd(u8, prop.span, "\r\n").len], ' ');
                };
                break :blk buffer.items;
            };
            const parts = try ContextQuery.identifierParts(arena, searchable);
            try sqlite.run(insert_doc, .{ doc, searchable, s.id, parts });
            try sqlite.check(sql.sqlite3_clear_bindings(insert_doc));
            try fields.insert(doc, record, try ContextQuery.preview.layout(arena, record, searchable));
        }
    }
}

pub const Changes = struct {
    const Previous = struct { doc: i64, i: usize, revision: Str, stamp: ?Str };
    const Restamp = struct { doc: i64, stamp: ?Str };
    const Entry = Catalog.Entry;
    pub const Summary = struct { added: usize = 0, updated: usize = 0, removed: usize = 0 };

    remove: []const i64 = &.{},
    restamp: []const Restamp = &.{},
    put: []const Entry = &.{},
    summary: Summary = .{},

    fn fromEntries(remove: []const i64, restamp: []const Restamp, put: []const Entry, updated: usize) Changes {
        return .{
            .remove = remove,
            .restamp = restamp,
            .put = put,
            .summary = .{ .added = put.len - updated, .updated = updated, .removed = remove.len - updated },
        };
    }

    pub fn targeted(db: *sql.sqlite3, project: Project, ids: []const Str) !Changes {
        const arena = project.arena;
        const row = try sqlite.prepare(db, "SELECT doc, revision FROM records WHERE id = ?");
        defer _ = sql.sqlite3_finalize(row);
        var remove: std.ArrayList(i64) = .empty;
        var put: std.ArrayList(Entry) = .empty;
        var updated: usize = 0;
        for (ids) |id| {
            const current = if (try project.hasRecord(id)) try project.read(id) else null;
            try sqlite.bind(row, 1, id);
            const doc = if (try sqlite.step(row)) sql.sqlite3_column_int64(row, 0) else null;
            const unchanged = doc != null and current != null and mem.eql(u8, current.?.summary.revision, try sqlite.column(row, 1));
            try sqlite.check(sql.sqlite3_reset(row));
            if (unchanged) continue;

            if (doc) |key| try remove.append(arena, key);
            if (current) |value| {
                const record = try arena.create(Record);
                record.* = value;
                try put.append(arena, .{ .record = record });
                if (doc != null) updated += 1;
            }
        }
        return fromEntries(remove.items, &.{}, put.items, updated);
    }

    pub fn detect(db: *sql.sqlite3, loader: *Catalog.Loader) !Changes {
        const arena = loader.project.arena;
        const ids = loader.ids;
        const current = try arena.alloc(bool, ids.len);
        @memset(current, false);
        var remaining = ids.len;
        var pending: std.ArrayList(Previous) = .empty;
        var remove: std.ArrayList(i64) = .empty;
        var restamp: std.ArrayList(Restamp) = .empty;
        var updated: usize = 0;
        const rows = try sqlite.prepare(db, "SELECT doc, id, revision, stamp FROM records");
        defer _ = sql.sqlite3_finalize(rows);
        var cursor: usize = 0;
        while (try sqlite.step(rows)) {
            const doc = sql.sqlite3_column_int64(rows, 0);
            const id = try sqlite.column(rows, 1);
            const i = Catalog.lookup(ids, id, &cursor) orelse {
                try remove.append(arena, doc);
                continue;
            };
            const stored = try sqlite.optionalColumn(rows, 3);
            if (stored != null and loader.matches(i, stored.?)) {
                current[i] = true;
                remaining -= 1;
            } else {
                try pending.append(arena, .{
                    .doc = doc,
                    .i = i,
                    .revision = try sqlite.copyColumn(arena, rows, 2),
                    .stamp = if (stored) |v| try arena.dupe(u8, v) else null,
                });
            }
        }
        if (remaining == 0) return fromEntries(remove.items, &.{}, &.{}, 0);

        try loader.loadRemaining(current, remaining);
        for (pending.items) |row| {
            const item = loader.loaded(row.i);
            if (item == null or !mem.eql(u8, item.?.revision, row.revision)) {
                try remove.append(arena, row.doc);
                if (item != null) updated += 1;
                continue;
            }
            current[row.i] = true;
            remaining -= 1;
            if (!Catalog.sameStamp(row.stamp, item.?.stamp))
                try restamp.append(arena, .{ .doc = row.doc, .stamp = item.?.stamp });
        }
        var put: std.ArrayList(Entry) = try .initCapacity(arena, remaining);
        if (remaining != 0) for (current, 0..) |indexed, i| {
            if (indexed) continue;
            const item = loader.loaded(i) orelse continue;
            try item.parse(arena, ids[i]);
            put.appendAssumeCapacity(item.entry());
        };
        return fromEntries(remove.items, restamp.items, put.items, updated);
    }
};

pub fn canFallback(err: anyerror) bool {
    return switch (err) {
        error.OutOfMemory, error.InvalidRecord, error.Ambiguous => false,
        else => true,
    };
}

fn exists(io: Io, dir: Io.Dir, name: Str) !bool {
    _ = dir.statFile(io, name, .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return err,
    };
    return true;
}

pub fn refresh(project: Project, ids: []const Str) !Changes.Summary {
    if (project.readOnly()) return error.ReadOnly;
    var selected: std.StringArrayHashMapUnmanaged(void) = .empty;
    for (ids) |id| {
        if (!Project.isId(id)) return error.InvalidInput;
        try selected.put(project.arena, id, {});
    }
    return reconcile(project, .sync, selected.keys());
}

pub const Read = struct {
    project: Project,
    db: ?*sql.sqlite3 = null,
    replacements: ?Replacements = null,
    ranking: ?struct { slot: u8, body: Str, partition: i64 } = null,

    fn cacheRanking(self: Read) !void {
        const entry = self.ranking orelse return;
        var db: ?*sql.sqlite3 = null;
        defer _ = sql.sqlite3_close(db);
        _ = try sqlite.open(&db, try cachePath(self.project), .existing);
        try sqlite.check(sql.sqlite3_busy_timeout(db, 0));
        const stmt = try sqlite.prepare(db.?, "INSERT OR REPLACE INTO rankings SELECT number,?,? FROM partitions WHERE number=? AND project=? AND checkout=?");
        defer _ = sql.sqlite3_finalize(stmt);
        try sqlite.check(sql.sqlite3_bind_int(stmt, 1, entry.slot));
        try sqlite.check(sql.sqlite3_bind_blob(stmt, 2, entry.body.ptr, @intCast(entry.body.len), null));
        try sqlite.check(sql.sqlite3_bind_int64(stmt, 3, entry.partition));
        try sqlite.bind(stmt, 4, self.project.id);
        try sqlite.bind(stmt, 5, try self.project.checkout().storageKey());
        _ = try sqlite.step(stmt);
    }

    pub fn close(self: *Read) void {
        if (self.db) |db| _ = sql.sqlite3_close(db);
        self.cacheRanking() catch {};
        self.* = .{ .project = self.project };
    }

    pub fn history(self: *Read, db: *sql.sqlite3) !Replacements {
        if (self.replacements == null) self.replacements = try ReplacementRows.read(db, self.project.arena);
        return self.replacements.?;
    }

    fn acquire(self: *Read) !*sql.sqlite3 {
        const p = self.project;
        const opened = try open(p.checkout(), try cachePath(p), .read_only);
        if (!opened.pending) return opened.db;
        _ = sql.sqlite3_close(opened.db);
        return error.IndexFailed;
    }

    fn recoverIndex(self: *Read, err: anyerror) !*sql.sqlite3 {
        const mode: Mode = switch (err) {
            error.FileNotFound, error.IndexFailed, error.NotDir => .ensure,
            error.CorruptIndex => .rebuild,
            else => return err,
        };
        const p = self.project;
        if (!p.readOnly() and err != error.NotDir) {
            _ = try reconcile(p, mode, &.{});
            return openSnapshot(p);
        }
        const db = try begin(p.checkout(), ":memory:", .create);
        errdefer _ = sql.sqlite3_close(db);
        _ = try populate(db, p);
        try sqlite.exec(db, "PRAGMA query_only=ON");
        return db;
    }

    pub fn run(self: *Read, comptime T: type, comptime read: anytype, args: anytype) !T {
        if (self.db) |db| return @call(.auto, read, .{db} ++ args);
        return self.first(T, read, args) catch |err| {
            self.close();
            self.db = try self.recoverIndex(err);
            return @call(.auto, read, .{self.db.?} ++ args);
        };
    }

    fn first(self: *Read, comptime T: type, comptime read: anytype, args: anytype) !T {
        self.db = try self.acquire();
        return @call(.auto, read, .{self.db.?} ++ args);
    }
};

pub fn query(comptime T: type, project: Project, comptime read: anytype, args: anytype) !T {
    var view: Read = .{ .project = project };
    defer view.close();
    return view.run(T, read, args);
}

const Mode = enum { sync, ensure, rebuild };

fn reconcile(project: Project, mode: Mode, ids: []const Str) !Changes.Summary {
    return update(project, mode, ids) catch |err| switch (err) {
        error.CorruptIndex => if (mode == .rebuild) err else update(project, .rebuild, &.{}),
        else => err,
    };
}

fn update(project: Project, mode: Mode, ids: []const Str) !Changes.Summary {
    const cache = try project.checkout().directory(true);
    defer cache.close(project.io);
    const lock = indexLock(project.io, cache) catch |err| switch (err) {
        error.AccessDenied, error.ReadOnlyFileSystem, error.PermissionDenied => null,
        else => return err,
    };
    defer if (lock) |file| file.close(project.io);
    if (mode == .rebuild) {
        if (lock == null) return error.IndexFailed;
        for ([_]Str{ "index.sqlite", "index.sqlite-journal", "index.sqlite-wal", "index.sqlite-shm" }) |name| {
            cache.deleteFile(project.io, name) catch |err| if (err != error.FileNotFound) return err;
        }
    }

    const path = try cachePath(project);
    const opened = try open(project.checkout(), path, if (lock == null) .read_only else .create);
    const pending = opened.pending;
    const db = opened.db;
    defer _ = sql.sqlite3_close(db);
    const complete = !opened.created and !pending;
    if (mode == .ensure and complete) return .{};
    var current = project;
    current.records = try project.openRecords();
    defer if (current.records) |dir| dir.close(project.io);
    const summary = if (opened.created)
        try populate(db, current)
    else
        try refreshExisting(db, current, if (pending) &.{} else ids);
    if (pending) try snapshot.mark(db, false);
    try sqlite.exec(db, "COMMIT");
    return summary;
}

fn refreshExisting(db: *sql.sqlite3, project: Project, ids: []const Str) !Changes.Summary {
    const changes = if (ids.len != 0)
        try Changes.targeted(db, project, ids)
    else blk: {
        var loader = try Catalog.scan(project, .search);
        break :blk try Changes.detect(db, &loader);
    };
    try apply(db, project.arena, changes);
    return changes.summary;
}

fn populate(db: *sql.sqlite3, project: Project) !Changes.Summary {
    const Batches = Catalog.Batches;
    var first = try Batches.init(project);
    defer first.deinit();
    var second: Batches = .{ .project = project, .ids = &.{} };
    defer second.deinit();
    if (first.ids.len > Batches.size) {
        first.batch_size = Batches.size / 2;
        second.batch_size = first.batch_size;
    }
    var current = &first;
    var next = &second;
    var pending = try current.next(.search);
    var summary: Changes.Summary = .{};
    while (pending) |batch| {
        next.ids = current.ids;
        var loading = if (next.ids.len != 0) project.io.async(Batches.next, .{ next, .search }) else null;
        defer if (loading) |*task| {
            _ = task.cancel(project.io) catch {};
        };
        try apply(db, current.scratch.allocator(), .{ .put = batch });
        summary.added += batch.len;
        pending = if (loading) |*task| try task.await(project.io) else null;
        std.mem.swap(*Batches, &current, &next);
    }
    return summary;
}

fn indexLock(io: Io, dir: Io.Dir) !Io.File {
    if (@import("builtin").os.tag == .windows) return Project.lockFile(io, dir, "index.lock");
    return dir.openFile(io, ".", .{ .lock = .exclusive });
}

pub const Save = struct {
    project: Project,
    lock: Io.File,
    indexed: bool = false,
    owns_marker: bool = false,

    pub fn begin(project: Project) !Save {
        const io = project.io;
        const cache = try project.checkout().directory(true);
        defer cache.close(io);
        const lock = try indexLock(io, cache);
        errdefer lock.close(io);
        var save: Save = .{ .project = project, .lock = lock };
        if (!try exists(io, cache, "index.sqlite")) return save;
        const opened = snapshot.open(project.checkout(), try cachePath(project), .existing) catch |err| if (err == error.FileNotFound) return save else return err;
        defer _ = sql.sqlite3_close(opened.db);
        save.indexed = true;
        save.owns_marker = !opened.pending;
        if (save.owns_marker) try snapshot.mark(opened.db, true);
        try sqlite.exec(opened.db, "COMMIT");
        return save;
    }

    pub fn close(save: Save) void {
        save.lock.close(save.project.io);
    }

    pub fn clearMarker(save: Save) !void {
        if (!save.owns_marker) return;
        const db = try sync.begin(save.project.checkout(), try cachePath(save.project), .existing);
        defer _ = sql.sqlite3_close(db);
        try snapshot.mark(db, false);
        try sqlite.exec(db, "COMMIT");
    }

    pub fn finish(save: Save, change: Change) !void {
        if (!save.indexed) return;
        const db = try sync.begin(save.project.checkout(), try cachePath(save.project), .existing);
        defer _ = sql.sqlite3_close(db);
        try updateRecord(db, save.project.arena, change);
        if (save.owns_marker) try snapshot.mark(db, false);
        try sqlite.exec(db, "COMMIT");
    }
};

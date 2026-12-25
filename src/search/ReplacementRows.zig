const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const Record = @import("../model/Record.zig");
const metadata = @import("metadata.zig");
const Replacements = @import("../engine/Replacements.zig");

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
    const conditions = try sqlite.prepare(db, metadata.selects.get(.conditions));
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
    const conditions = try sqlite.prepare(db, metadata.selects.get(.conditions));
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

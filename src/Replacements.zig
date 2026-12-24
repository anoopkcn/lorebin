const Replacements = @This();
const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Catalog = @import("Catalog.zig");
const Record = @import("Record.zig");
const metadata = @import("metadata.zig");
const Str = []const u8;
const Ids = std.StringArrayHashMapUnmanaged(void);

by_predecessor: std.StringHashMapUnmanaged(Ids) = .empty,
superseded_counts: Record.Counts = .initFill(0),
conflicts: std.StringHashMapUnmanaged(Str) = .empty,

pub fn annotate(result: Replacements, s: Record.Summary) Record.Summary {
    if (s.type != .rule) return s;
    return s.withConflict(result.conflicts.get(s.id));
}

pub fn forId(replacements: Replacements, id: Str) []const Str {
    const ids = replacements.by_predecessor.get(id) orelse return &.{};
    return ids.keys();
}

fn conflict(result: *Replacements, arena: mem.Allocator, a: Str, b: Str) !void {
    _ = try result.conflicts.getOrPutValue(arena, a, b);
    _ = try result.conflicts.getOrPutValue(arena, b, a);
}

pub const Choices = struct {
    const Group = struct {
        domain: Record.Domain,
        value: Str,
        first: Str,
        alternate: ?Str = null,
        agreeing: std.ArrayList(Str) = .empty,
    };

    by_subject: std.StringHashMapUnmanaged(std.ArrayList(Group)) = .empty,

    pub fn add(choices: *Choices, arena: mem.Allocator, result: *Replacements, id: Str, domain: Record.Domain, value: Str) !void {
        const subject = domain.subject orelse return;
        if (result.by_predecessor.contains(id)) return;
        const groups = (try choices.by_subject.getOrPutValue(arena, subject, .empty)).value_ptr;
        for (groups.items) |*group| {
            if (!domain.same(group.domain)) continue;
            if (!mem.eql(u8, value, group.value)) {
                try result.conflict(arena, group.first, id);
                if (group.alternate == null) {
                    group.alternate = id;
                    for (group.agreeing.items) |peer| try result.conflict(arena, peer, id);
                }
            } else if (group.alternate) |other| {
                try result.conflict(arena, id, other);
            } else try group.agreeing.append(arena, id);
            return;
        }
        try groups.append(arena, .{ .domain = domain, .value = value, .first = id });
    }
};

pub const Graph = struct {
    earlier: std.StringArrayHashMapUnmanaged(std.ArrayList(Str)) = .empty,
    replaced: std.StringHashMapUnmanaged(Record.Kind) = .empty,

    pub fn add(g: *Graph, arena: mem.Allocator, newer: Str, older: Str, kind: Record.Kind) !void {
        if (mem.eql(u8, newer, older)) return;
        const entry = try g.earlier.getOrPut(arena, newer);
        if (!entry.found_existing) entry.value_ptr.* = .empty;
        try entry.value_ptr.append(arena, older);
        try g.replaced.put(arena, older, kind);
    }

    pub fn resolve(g: Graph, arena: mem.Allocator) !Replacements {
        var result: Replacements = .{};
        var pending: std.ArrayList(Str) = .empty;
        for (g.earlier.keys()) |current| {
            if (g.replaced.contains(current)) continue;
            try pending.append(arena, current);
            while (pending.pop()) |id| {
                const earlier = g.earlier.get(id) orelse continue;
                for (earlier.items) |older| {
                    const successors = (try result.by_predecessor.getOrPutValue(arena, older, .empty)).value_ptr;
                    if ((try successors.getOrPut(arena, current)).found_existing) continue;
                    try pending.append(arena, older);
                    const kind = g.replaced.get(older).?;
                    if (successors.count() == 1) {
                        result.superseded_counts.getPtr(kind).* += 1;
                    } else if (kind == .rule) try result.conflict(arena, successors.keys()[0], current);
                }
            }
        }
        return result;
    }
};

pub fn fromCatalog(catalog: Catalog) !Replacements {
    var graph: Graph = .{};
    for (catalog.records.values()) |record| {
        const newer = record.summary;
        if (newer.type == .task or Record.isUnapproved(newer.status)) continue;
        for (record.links) |link| {
            if (!link.properties.supersedes) continue;
            const older = catalog.records.get(link.target) orelse continue;
            if (record.domain().issue(link, older.domain()) == null)
                try graph.add(catalog.arena, newer.id, link.target, newer.type);
        }
    }
    var result = try graph.resolve(catalog.arena);
    var choices: Choices = .{};
    for (catalog.records.values()) |record| {
        if (record.summary.type != .rule or Record.isUnapproved(record.summary.status)) continue;
        try choices.add(catalog.arena, &result, record.summary.id, record.domain(), record.content.data.bytes);
    }
    return result;
}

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
        \\SELECT r.id, l.target, r.status, l.kind, r.doc, r.kind, r.subject, old.doc, old.kind, old.subject FROM links l
        \\JOIN records r ON r.doc = l.doc JOIN records old ON old.id = l.target
        \\WHERE l.supersedes
        \\ORDER BY r.id, l.position
    );
    defer _ = sql.sqlite3_finalize(stmt);
    const conditions = try sqlite.prepare(db, metadata.selects.get(.conditions));
    defer _ = sql.sqlite3_finalize(conditions);
    var graph: Graph = .{};
    while (try sqlite.step(stmt)) {
        if (Record.isUnapproved(try sqlite.optionalColumn(stmt, 2))) continue;
        const newer = try readDomain(arena, stmt, 4, conditions);
        const older = try readDomain(arena, stmt, 7, conditions);
        const link = Record.Link{
            .kind = std.meta.stringToEnum(Record.LinkField, try sqlite.column(stmt, 3)) orelse return error.CorruptIndex,
            .target = try sqlite.copyColumn(arena, stmt, 1),
            .line = 0,
            .properties = .{ .supersedes = true },
        };
        if (newer.issue(link, older) == null)
            try graph.add(arena, try sqlite.copyColumn(arena, stmt, 0), link.target, newer.kind);
    }
    return graph.resolve(arena);
}

pub fn read(db: *sql.sqlite3, arena: mem.Allocator) !Replacements {
    var result = try readLinks(db, arena);
    const stmt = try sqlite.prepare(db,
        \\SELECT r.doc, r.id, r.status, r.subject, p.value FROM records r
        \\JOIN properties p ON p.doc = r.doc AND p.name = 'DATA'
        \\WHERE +r.kind = 'rule' AND r.subject IN (
        \\  SELECT subject FROM records WHERE +kind = 'rule' AND subject IS NOT NULL
        \\  GROUP BY subject HAVING count(*) > 1
        \\) ORDER BY r.id
    );
    defer _ = sql.sqlite3_finalize(stmt);
    const conditions = try sqlite.prepare(db, metadata.selects.get(.conditions));
    defer _ = sql.sqlite3_finalize(conditions);
    var choices: Choices = .{};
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

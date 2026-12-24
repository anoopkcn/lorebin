const Subjects = @This();
const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const sync = @import("sync.zig");
const metadata = @import("metadata.zig");
const Project = @import("../storage/Project.zig");
const Catalog = @import("../storage/Catalog.zig");
const Record = @import("../model/Record.zig");
const model = Record.model;

path: []const u8,
scope: enum { exact, subtree },

pub fn load(query: Subjects, project: Project) !Catalog {
    if (!model.validName(query.path)) return error.InvalidInput;
    return sync.query(Catalog, project, indexed, .{ project.arena, query }) catch |err| {
        if (!sync.canFallback(err)) return err;
        return query.filter(try Catalog.load(project));
    };
}

fn indexed(db: *sql.sqlite3, arena: mem.Allocator, query: Subjects) !Catalog {
    const statement = try sqlite.prepare(db, switch (query.scope) {
        .exact => "SELECT doc FROM records WHERE subject = ?1 ORDER BY id",
        .subtree => "SELECT doc FROM records WHERE subject = ?1 OR (subject >= ?1 || '.' AND subject < ?1 || '/') ORDER BY id",
    });
    defer _ = sql.sqlite3_finalize(statement);
    try sqlite.bind(statement, 1, query.path);
    const rows = try metadata.Rows.init(db, metadata.selects);
    defer rows.deinit();
    var found = Catalog{ .arena = arena };
    while (try sqlite.step(statement)) {
        const record = try arena.create(Record);
        record.* = try rows.read(arena, sql.sqlite3_column_int64(statement, 0), true);
        try found.records.put(arena, record.summary.id, record);
    }
    return found;
}

fn filter(query: Subjects, all: Catalog) !Catalog {
    var found = Catalog{ .arena = all.arena };
    for (all.records.values()) |record| {
        const path = record.subject orelse continue;
        const selected = switch (query.scope) {
            .exact => mem.eql(u8, path, query.path),
            .subtree => model.within(path, query.path),
        };
        if (selected) try found.records.put(all.arena, record.summary.id, record);
    }
    return found;
}

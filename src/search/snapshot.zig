const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const Checkout = @import("../storage/Checkout.zig");
const Str = []const u8;

const schema_version: c_int = 26;

pub const Cached = struct { stamp: ?Str, revision: Str, text: Str };
pub const Cache = []const ?Cached;

pub fn cached(checkout: Checkout, ids: []const Str) ?Cache {
    return readCache(checkout, ids) catch null;
}

pub fn cachePath(checkout: Checkout) ![:0]const u8 {
    const cache = try checkout.meta.openDir(checkout.io, "cache", .{ .follow_symlinks = false });
    defer cache.close(checkout.io);
    return indexPath(checkout, cache);
}

pub fn indexPath(checkout: Checkout, cache: Io.Dir) ![:0]const u8 {
    const dir = try cache.realPathFileAlloc(checkout.io, ".", checkout.arena);
    return try checkout.arena.printSentinel("{s}/index.sqlite", .{dir}, 0);
}

pub fn openSnapshot(checkout: Checkout) !*sql.sqlite3 {
    return begin(try cachePath(checkout), .read_only);
}

fn readCache(checkout: Checkout, ids: []const Str) !Cache {
    if (ids.len == 0) return &.{};
    const db = try openSnapshot(checkout);
    defer _ = sql.sqlite3_close(db);
    const arena = checkout.arena;
    const rows = try arena.alloc(?Cached, ids.len);
    @memset(rows, null);
    const stmt = try sqlite.prepare(db, "SELECT id, stamp, revision, markdown FROM records LEFT JOIN content USING(doc) WHERE id BETWEEN ?1 AND ?2");
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ ids[0], ids[ids.len - 1] });
    var cursor: usize = 0;
    while (try sqlite.step(stmt)) {
        const id = try sqlite.column(stmt, 0);
        const i = lookup(ids, id, &cursor) orelse continue;
        rows[i] = .{
            .stamp = if (try sqlite.optionalColumn(stmt, 1)) |s| try arena.dupe(u8, s) else null,
            .revision = try arena.dupe(u8, try sqlite.column(stmt, 2)),
            .text = try arena.dupe(u8, try sqlite.column(stmt, 3)),
        };
    }
    return rows;
}

pub fn begin(path: [:0]const u8, mode: sqlite.Mode) !*sql.sqlite3 {
    return (try open(path, mode)).db;
}

pub fn open(path: [:0]const u8, mode: sqlite.Mode) !struct { db: *sql.sqlite3, created: bool } {
    var db: ?*sql.sqlite3 = null;
    errdefer _ = sql.sqlite3_close(db);
    if (!try sqlite.open(&db, path, mode)) return error.IndexFailed;
    const handle = db.?;
    try sqlite.exec(handle, if (sql.sqlite3_db_readonly(handle, "main") == 1)
        "BEGIN;"
    else
        "PRAGMA synchronous = NORMAL; BEGIN IMMEDIATE;");

    const ver = try sqlite.userVersion(handle);
    if (ver == schema_version) return .{ .db = handle, .created = false };
    if (ver == 25) {
        if (sql.sqlite3_db_readonly(handle, "main") == 0) try addGeneration(handle);
        return .{ .db = handle, .created = false };
    }
    if (mode != .create) return error.IndexFailed;
    if (ver != 0 or try sqlite.hasSchema(handle)) return error.CorruptIndex;
    try sqlite.exec(handle,
        \\CREATE VIRTUAL TABLE docs USING fts5(markdown, id, parts, tokenize='porter', content='', contentless_delete=1);
        \\CREATE VIRTUAL TABLE spelling USING fts5(words, tokenize='ascii', content='', contentless_delete=1, detail='none');
        \\CREATE VIRTUAL TABLE vocabulary USING fts5vocab(spelling, 'row');
        \\CREATE TABLE records(doc INTEGER PRIMARY KEY, id TEXT UNIQUE, revision TEXT, stamp TEXT, title TEXT, kind TEXT, status TEXT, slug TEXT, verified TEXT, created TEXT NOT NULL, updated TEXT NOT NULL, subject TEXT, workflow TEXT, checked_files TEXT, disposition TEXT, statement TEXT NOT NULL);
        \\CREATE TABLE conditions(doc INTEGER, position INTEGER, name TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE TABLE metrics(doc INTEGER, position INTEGER, name TEXT NOT NULL, value REAL NOT NULL, unit TEXT, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE TABLE plans(doc INTEGER NOT NULL, position INTEGER NOT NULL, watch TEXT, prerequisite TEXT, due TEXT, PRIMARY KEY(doc,position)) WITHOUT ROWID;
        \\CREATE INDEX plans_watch ON plans(watch,doc);
        \\CREATE INDEX plans_due ON plans(due,doc) WHERE due IS NOT NULL;
        \\CREATE TABLE properties(doc INTEGER, name TEXT, value TEXT NOT NULL, PRIMARY KEY(doc, name)) WITHOUT ROWID;
        \\CREATE VIEW subjects AS SELECT DISTINCT subject AS path FROM records WHERE subject IS NOT NULL;
        \\CREATE TABLE content(doc INTEGER PRIMARY KEY, markdown TEXT, spans BLOB, updated_key INTEGER);
        \\CREATE TABLE sections(doc INTEGER, position INTEGER, heading TEXT, level INTEGER, start INTEGER, body INTEGER, end INTEGER, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE TABLE files(doc INTEGER, position INTEGER, path TEXT, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE TABLE tags(doc INTEGER, position INTEGER, tag TEXT, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE TABLE links(doc INTEGER, position INTEGER, kind TEXT, target TEXT, line INTEGER, revision TEXT, supersedes INTEGER, contradicts INTEGER, is_constraint INTEGER, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE INDEX records_subject ON records(subject, doc) WHERE subject IS NOT NULL;
        \\CREATE INDEX note_identity ON properties(name,value,doc);
        \\CREATE INDEX conditions_key ON conditions(name, value, doc);
        \\CREATE INDEX records_created ON records(created, id);
        \\CREATE INDEX records_updated ON records(updated, id);
        \\CREATE INDEX files_path ON files(path, doc);
        \\CREATE INDEX links_target ON links(target, doc);
        \\CREATE INDEX links_supersedes ON links(target, doc) WHERE supersedes;
        \\CREATE INDEX records_slug ON records(slug) WHERE slug IS NOT NULL;
        \\CREATE INDEX records_kind_status ON records(kind, status);
        \\CREATE INDEX tags_tag ON tags(tag, doc);
    );
    try addGeneration(handle);
    return .{ .db = handle, .created = true };
}

fn addGeneration(db: *sql.sqlite3) !void {
    try sqlite.exec(db, std.fmt.comptimePrint(
        \\CREATE TABLE generation(token BLOB NOT NULL);
        \\INSERT INTO generation VALUES(randomblob(16));
        \\PRAGMA user_version = {d};
    , .{schema_version}));
}

pub fn lookup(ids: []const Str, id: Str, cursor: *usize) ?usize {
    const i = if (cursor.* < ids.len and mem.eql(u8, ids[cursor.*], id))
        cursor.*
    else
        std.sort.binarySearch(Str, ids, id, orderIds) orelse return null;
    cursor.* = i + 1;
    return i;
}

fn orderIds(id: Str, item: Str) std.math.Order {
    return mem.order(u8, id, item);
}

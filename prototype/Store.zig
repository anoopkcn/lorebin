const std = @import("std");
const sql = @import("sqlite");
const db = @import("db");
const model = @import("model.zig");
const Str = model.Str;
const Store = @This();

arena: std.mem.Allocator,
io: std.Io,
conn: *sql.sqlite3,
version: i64 = 0,

const directory = ".lorebin-prototype";
const path = directory ++ "/memory.db";
const schema =
    \\CREATE TABLE writes(version INTEGER PRIMARY KEY, request TEXT UNIQUE, digest TEXT UNIQUE);
    \\CREATE TABLE items(id TEXT PRIMARY KEY, kind TEXT, version INTEGER, data TEXT);
    \\CREATE TABLE links(src TEXT, rel TEXT, dst TEXT, PRIMARY KEY(src,rel,dst));
    \\CREATE INDEX reverse ON links(dst,rel);
    \\CREATE TABLE files(id TEXT, path TEXT, hash TEXT, PRIMARY KEY(id,path));
    \\CREATE INDEX scoped ON files(path);
    \\CREATE VIRTUAL TABLE search USING fts5(id UNINDEXED,title,body,hints,tokenize='porter unicode61');
    \\CREATE VIEW replacements AS SELECT src,dst FROM links JOIN items ON items.id=src
    \\ WHERE rel='supersedes' AND (kind!='decision' OR data->>'approved'=1);
    \\CREATE VIEW active AS SELECT * FROM items
    \\ WHERE (kind!='decision' OR data->>'approved'=1)
    \\ AND NOT EXISTS(SELECT 1 FROM replacements WHERE dst=items.id);
    \\PRAGMA user_version=1;
;

pub fn open(arena: std.mem.Allocator, io: std.Io, write: bool) !?Store {
    if (write) {
        const dir = try std.Io.Dir.cwd().createDirPathOpen(io, directory, .{ .open_options = .{ .follow_symlinks = false } });
        defer dir.close(io);
        dir.writeFile(io, .{ .sub_path = ".gitignore", .flags = .{ .exclusive = true }, .data = "*\n" }) catch |err| switch (err) {
            error.PathAlreadyExists => {},
            else => return err,
        };
    } else {
        std.Io.Dir.cwd().access(io, path, .{}) catch |err| switch (err) {
            error.FileNotFound => return null,
            else => return err,
        };
    }
    var conn: ?*sql.sqlite3 = null;
    errdefer _ = sql.sqlite3_close(conn);
    if (!try db.open(&conn, path, if (write) .create else .read_only)) return error.OpenFailed;
    var store: Store = .{ .arena = arena, .io = io, .conn = conn.? };
    try db.exec(store.conn, if (write) "BEGIN IMMEDIATE" else "BEGIN");
    if (try db.userVersion(store.conn) != 1) {
        if (try db.hasSchema(store.conn)) return error.UnsupportedDatabase;
        if (!write) {
            store.close();
            return null;
        }
        try db.exec(store.conn, schema);
    }
    store.version = (try store.number("SELECT max(version) FROM writes", .{})) orelse 0;
    return store;
}

pub fn close(s: Store) void {
    _ = sql.sqlite3_close(s.conn);
}

fn query(s: Store, statement: [:0]const u8, values: anytype) !*sql.sqlite3_stmt {
    const stmt = try db.prepare(s.conn, statement);
    errdefer _ = sql.sqlite3_finalize(stmt);
    try db.bindAll(stmt, values);
    return stmt;
}

fn run(s: Store, statement: [:0]const u8, values: anytype) !void {
    const stmt = try s.query(statement, values);
    defer _ = sql.sqlite3_finalize(stmt);
    _ = try db.step(stmt);
}

pub fn number(s: Store, statement: [:0]const u8, values: anytype) !?i64 {
    const stmt = try s.query(statement, values);
    defer _ = sql.sqlite3_finalize(stmt);
    if (!try db.step(stmt) or sql.sqlite3_column_type(stmt, 0) == sql.SQLITE_NULL) return null;
    return sql.sqlite3_column_int64(stmt, 0);
}

pub fn strings(s: Store, statement: [:0]const u8, values: anytype) ![]const Str {
    const stmt = try s.query(statement, values);
    defer _ = sql.sqlite3_finalize(stmt);
    var list: std.ArrayList(Str) = .empty;
    while (try db.step(stmt)) try list.append(s.arena, try db.copyColumn(s.arena, stmt, 0));
    return list.items;
}

pub fn json(s: Store, value: anytype) !Str {
    return std.json.Stringify.valueAlloc(s.arena, value, .{ .emit_null_optional_fields = false });
}

pub const Entry = struct { version: i64, item: model.Item };

pub fn get(s: Store, id: Str) !?Entry {
    const stmt = try s.query("SELECT version,data FROM items WHERE id=?", .{id});
    defer _ = sql.sqlite3_finalize(stmt);
    if (!try db.step(stmt)) return null;
    return .{
        .version = sql.sqlite3_column_int64(stmt, 0),
        .item = try std.json.parseFromSliceLeaky(model.Item, s.arena, try db.column(stmt, 1), .{ .allocate = .alloc_always }),
    };
}

pub fn changed(s: Store, id: Str, file: Str, hash: Str) !bool {
    return try s.number("SELECT 1 FROM files WHERE id=? AND path=? AND hash=?", .{ id, file, hash }) == null;
}

fn replace(s: Store, item: model.Item, question: Str) !void {
    const kind = @tagName(item.kind);
    if (try s.number("SELECT 1 FROM items WHERE id=? AND kind!=?", .{ item.id, kind }) != null) return error.KindChanged;
    try s.run("INSERT OR REPLACE INTO items(rowid,id,kind,version,data) VALUES((SELECT rowid FROM items WHERE id=?1),?1,?2,?3,?4)", .{ item.id, kind, s.version + 1, try s.json(item) });
    try s.run("DELETE FROM links WHERE src=?", .{item.id});
    try s.run("DELETE FROM files WHERE id=?", .{item.id});
    try s.run("DELETE FROM search WHERE rowid=(SELECT rowid FROM items WHERE id=?)", .{item.id});
    for (item.links) |link| {
        if (try s.number("SELECT 1 FROM links WHERE src=? AND rel=? AND dst=?", .{ item.id, @tagName(link.kind), link.target }) != null) return error.DuplicateLink;
        try s.run("INSERT INTO links VALUES(?,?,?)", .{ item.id, @tagName(link.kind), link.target });
    }
    for (item.files) |file| {
        const hash = if (item.checkpoint != null or item.kind == .observation) try model.fingerprint(s.arena, s.io, file) else null;
        try s.run("INSERT INTO files VALUES(?,?,?)", .{ item.id, file, hash });
    }
    const hints = try std.mem.join(s.arena, " ", &.{
        item.id,                                         question,                                         item.subject orelse "", try std.mem.join(s.arena, " ", item.files),
        try std.mem.join(s.arena, " ", item.conditions), if (item.checkpoint) |cp| try s.json(cp) else "",
    });
    try s.run("INSERT INTO search(rowid,id,title,body,hints) SELECT rowid,id,?2,?3,?4 FROM items WHERE id=?1", .{ item.id, item.title, item.text, hints });
}

fn checkCycles(s: Store, relation: Str) !void {
    const Node = struct { incoming: usize = 0, targets: std.ArrayList(usize) = .empty };
    var graph: std.AutoArrayHashMapUnmanaged(i64, Node) = .empty;
    const edges = try s.query("SELECT a.rowid,b.rowid FROM links JOIN items a ON src=a.id JOIN items b ON dst=b.id WHERE rel=?", .{relation});
    defer _ = sql.sqlite3_finalize(edges);
    while (try db.step(edges)) {
        const from = (try graph.getOrPutValue(s.arena, sql.sqlite3_column_int64(edges, 0), .{})).index;
        const to = (try graph.getOrPutValue(s.arena, sql.sqlite3_column_int64(edges, 1), .{})).index;
        try graph.values()[from].targets.append(s.arena, to);
        graph.values()[to].incoming += 1;
    }
    var ready: std.ArrayList(usize) = try .initCapacity(s.arena, graph.count());
    for (graph.values(), 0..) |node, i| {
        if (node.incoming == 0) ready.appendAssumeCapacity(i);
    }
    var i: usize = 0;
    while (i < ready.items.len) : (i += 1) {
        for (graph.values()[ready.items[i]].targets.items) |next| {
            const target = &graph.values()[next];
            target.incoming -= 1;
            if (target.incoming == 0) ready.appendAssumeCapacity(next);
        }
    }
    if (i != graph.count()) return error.Cycle;
}

fn validateLinks(s: Store, batch: model.Batch) !void {
    if (try s.number(
        \\SELECT 1 FROM links JOIN items a ON src=a.id LEFT JOIN items b ON dst=b.id
        \\WHERE b.id IS NULL OR (rel='requires' AND (a.kind!='task' OR b.kind!='task'))
        \\ OR (rel='supersedes' AND a.kind!=b.kind)
        \\ OR (rel='evidence' AND (a.kind!='claim' OR b.kind!='observation')) LIMIT 1
    , .{}) != null) return error.InvalidLink;
    var requires = false;
    var supersedes = false;
    for (batch.items) |item| {
        for (item.links) |link| switch (link.kind) {
            .requires => requires = true,
            .supersedes => supersedes = true,
            else => {},
        };
    }
    if (requires) try s.checkCycles("requires");
    if (supersedes) try s.checkCycles("supersedes");
    if (try s.number(
        \\SELECT 1 FROM links JOIN items a ON src=a.id JOIN items b ON dst=b.id
        \\WHERE rel='requires' AND a.data->>'outcome'='completed' AND b.data->>'outcome'!='completed' LIMIT 1
    , .{}) != null) return error.Blocked;
}

pub fn record(s: Store, batch: model.Batch) !Str {
    if (batch.items.len == 0) return error.EmptyBatch;
    if (batch.request) |key| if (!model.validKey(key)) return error.InvalidRequest;
    const digest = try model.digest(s.arena, try s.json(batch));
    const prior = try s.number("SELECT version FROM writes WHERE digest=?", .{digest});
    if (prior == null) {
        if (try s.number("SELECT 1 FROM writes WHERE request=?", .{batch.request}) != null) return error.RequestReused;
        if (batch.base != s.version) return error.StaleBase;
    }
    var ids: std.StringArrayHashMapUnmanaged(void) = .empty;
    try ids.ensureTotalCapacity(s.arena, batch.items.len);
    for (batch.items) |item| {
        try item.validate();
        if (ids.getOrPutAssumeCapacity(item.id).found_existing) return error.DuplicateItem;
        if (prior == null) try s.replace(item, batch.question);
    }
    if (prior == null) {
        try s.validateLinks(batch);
        try s.run("INSERT INTO writes VALUES(?,?,?)", .{ s.version + 1, batch.request, digest });
    }
    const response = try s.json(.{ .version = prior orelse s.version + 1, .ids = ids.keys(), .replayed = prior != null });
    try db.exec(s.conn, "COMMIT");
    return response;
}

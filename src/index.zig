const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const sql = @import("sqlite");
const Project = @import("Project.zig");
const Catalog = @import("Catalog.zig");
const Record = @import("Record.zig");
const ContextQuery = @import("ContextQuery.zig");
const Str = []const u8;

const metadata = @import("metadata.zig");
const sqlite = @import("sqlite.zig");
const prepare = sqlite.prepare;
const check = sqlite.check;
const step = sqlite.step;
const bind = sqlite.bind;
const column = sqlite.column;
const optionalColumn = sqlite.optionalColumn;
const preview = @import("preview.zig");
const retrieval = @import("retrieval.zig");
const Result = retrieval.Result;
const schema_version: c_int = 8;
pub const max_stamp_len = 128;
const min_staged_hits = 128;

pub const Cached = struct { stamp: ?Str, revision: Str, text: Str };

pub const Cache = []const ?Cached;

const racy_ns = 2 * std.time.ns_per_s;

pub fn stamp(buf: *[max_stamp_len]u8, stat: Io.File.Stat, now: Io.Timestamp) ?Str {
    const settled = now.nanoseconds - racy_ns;
    if (stat.mtime.nanoseconds >= settled or stat.ctime.nanoseconds >= settled) return null;
    return std.fmt.bufPrint(buf, "{d}-{d}-{d}-{d}", .{
        stat.inode, stat.size, stat.mtime.nanoseconds, stat.ctime.nanoseconds,
    }) catch unreachable;
}

pub fn sameStamp(a: ?Str, b: ?Str) bool {
    if (a == null or b == null) return a == null and b == null;
    return mem.eql(u8, a.?, b.?);
}

pub fn cached(project: Project, ids: []const Str) ?Cache {
    const path = (readyPath(project) catch return null) orelse return null;
    return readCache(project.arena, path, ids) catch null;
}

pub const Writer = struct {
    project: Project,
    cache: Io.Dir,
    lock: Io.File,
    indexed: bool = false,

    fn open(project: Project) !Writer {
        const cache = try project.meta.createDirPathOpen(project.io, "cache", .{ .open_options = .{ .follow_symlinks = false } });
        errdefer cache.close(project.io);
        const lock = try Project.lockFile(project.io, cache, "index.lock");
        return .{ .project = project, .cache = cache, .lock = lock };
    }

    pub fn close(writer: Writer) void {
        writer.lock.close(writer.project.io);
        writer.cache.close(writer.project.io);
    }

    pub fn beforeSave(project: Project) !Writer {
        var writer = try open(project);
        errdefer writer.close();
        writer.cache.deleteFile(project.io, "index.ready") catch |err| switch (err) {
            error.FileNotFound => return writer,
            else => return err,
        };
        writer.indexed = true;
        return writer;
    }

    fn markReady(writer: Writer) !void {
        const file = writer.cache.createFile(writer.project.io, "index.ready", .{ .exclusive = true }) catch |err| switch (err) {
            error.PathAlreadyExists => return,
            else => return err,
        };
        file.close(writer.project.io);
    }

    fn removeIndex(writer: Writer) !void {
        for ([_]Str{ "index.sqlite", "index.sqlite-journal", "index.sqlite-wal", "index.sqlite-shm" }) |name| {
            writer.cache.deleteFile(writer.project.io, name) catch |err| if (err != error.FileNotFound) return err;
        }
    }

    pub fn update(writer: Writer, record: Record) !void {
        if (!writer.indexed) return;
        const project = writer.project;
        const path = try indexPath(project, writer.cache);
        var db: ?*sql.sqlite3 = null;
        defer _ = sql.sqlite3_close(db);
        _ = try sqlite.open(&db, path, false);
        try sqlite.exec(db.?, "BEGIN IMMEDIATE");
        if (try sqlite.userVersion(db.?) != schema_version) return;
        const lookup = try prepare(db.?, "SELECT doc FROM stamps WHERE id = ?");
        defer _ = sql.sqlite3_finalize(lookup);
        try bind(lookup, 1, record.summary.id);
        if (try step(lookup)) {
            const doc = sql.sqlite3_column_int64(lookup, 0);
            try check(sql.sqlite3_reset(lookup));
            try removeRows(db.?, &.{doc});
        }
        const inserts = try Inserts.init(db.?);
        defer inserts.deinit();
        try inserts.add(project.arena, db.?, record, null);
        try sqlite.exec(db.?, "COMMIT");
        try writer.markReady();
    }

    fn refresh(writer: Writer, rebuild: bool) !Summary {
        var project = writer.project;
        project.records = try project.openRecords();
        defer if (project.records) |dir| dir.close(project.io);
        const path = try indexPath(project, writer.cache);
        var loader = try Catalog.scan(project, .search);
        if (rebuild) try writer.removeIndex();
        const result = write(path, &loader) catch |err| switch (err) {
            error.CorruptIndex => blk: {
                try writer.removeIndex();
                break :blk try write(path, &loader);
            },
            else => return err,
        };
        try writer.markReady();
        return result;
    }
};

pub const Summary = struct { added: usize, changed: usize, removed: usize };

pub fn sync(project: Project) !Summary {
    const writer = try Writer.open(project);
    defer writer.close();
    return writer.refresh(false);
}

pub const Query = struct { text: ?Str = null, file: ?Str = null, limit: usize = 8000, refresh: bool = false };

pub fn search(project: Project, query: Query) !Result {
    return retrieval.assemble(project.arena, try collectMode(project, query, true), query.limit);
}

pub fn collect(project: Project, query: Query) !retrieval.Ranked {
    return collectMode(project, query, false);
}

fn collectMode(project: Project, query: Query, single: bool) !retrieval.Ranked {
    return execute(project, query, single) catch |err| {
        if (query.text != null or query.refresh) return err;
        switch (err) {
            error.OutOfMemory, error.InvalidRecord, error.Ambiguous => return err,
            else => {},
        }
        const catalog = try Catalog.load(project);
        var entries: retrieval.Candidates = .empty;
        for (catalog.records.values()) |*record| {
            try entries.putNoClobber(project.arena, record.summary.id, .loaded(record));
        }
        return retrieval.rank(project.arena, entries, query.file, query.limit, null, single);
    };
}

fn execute(project: Project, query: Query, single: bool) !retrieval.Ranked {
    if (!query.refresh) {
        if (tryQuery(project, query, single) catch |err| if (err == error.CorruptIndex) null else return err) |hits| return hits;
    }
    const writer = try Writer.open(project);
    defer writer.close();
    if (query.refresh) _ = try writer.refresh(false);
    const rebuild = if (tryQuery(project, query, single)) |result|
        if (result) |hits| return hits else false
    else |err| if (err == error.CorruptIndex) true else return err;
    _ = try writer.refresh(rebuild);
    return (try tryQuery(project, query, single)) orelse error.IndexFailed;
}

fn readyPath(project: Project) !?[:0]const u8 {
    const cache = project.meta.openDir(project.io, "cache", .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
    defer cache.close(project.io);
    const stat = cache.statFile(project.io, "index.ready", .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
    if (stat.kind != .file) return error.IndexFailed;
    return try indexPath(project, cache);
}

fn indexPath(project: Project, cache: Io.Dir) ![:0]const u8 {
    const dir = try cache.realPathFileAlloc(project.io, ".", project.arena);
    return try project.arena.printSentinel("{s}/index.sqlite", .{dir}, 0);
}

fn tryQuery(project: Project, query: Query, single: bool) !?retrieval.Ranked {
    const path = try readyPath(project) orelse return null;
    var db: ?*sql.sqlite3 = null;
    defer _ = sql.sqlite3_close(db);
    if (!try begin(&db, path, true)) return null;
    const hits = try matches(db.?, project, query, single);
    try sqlite.exec(db.?, "COMMIT");
    return hits;
}

fn matches(db: *sql.sqlite3, project: Project, request: Query, single: bool) !retrieval.Ranked {
    const arena = project.arena;
    const query = try ContextQuery.parse(arena, request.text orelse "");
    for (query.terms.items) |*term| {
        if (!Project.isId(term.raw)) continue;
        const lookup = try prepare(db, "SELECT 1 FROM stamps WHERE id = ?");
        defer _ = sql.sqlite3_finalize(lookup);
        try bind(lookup, 1, term.raw);
        term.reference = try step(lookup);
    }
    var api: ?*sql.fts5_api = null;
    const get_api = try prepare(db, "SELECT fts5(?)");
    defer _ = sql.sqlite3_finalize(get_api);
    try check(sql.sqlite3_bind_pointer(get_api, 1, @ptrCast(&api), "fts5_api_ptr", null));
    _ = try step(get_api);
    const fts = api orelse return error.IndexFailed;
    var scorer = try ContextQuery.Scorer.init(query, fts);
    defer scorer.deinit();

    const has_links = blk: {
        const links = try prepare(db, "SELECT 1 FROM links LIMIT 1");
        defer _ = sql.sqlite3_finalize(links);
        break :blk try step(links);
    };
    const expression = try query.expression();
    const staged = blk: {
        if (query.terms.items.len != 1 or query.terms.items[0].stem == null) break :blk false;
        const probe = try prepare(db, "SELECT 1 FROM docs WHERE docs MATCH ? LIMIT 1 OFFSET ?");
        defer _ = sql.sqlite3_finalize(probe);
        try bind(probe, 1, expression);
        try check(sql.sqlite3_bind_int(probe, 2, min_staged_hits - 1));
        break :blk try step(probe);
    };
    if (staged) try check(fts.xCreateFunction.?(fts, "preview", null, preview.rank, null));
    const hits_sql = if (staged)
        \\SELECT docs.rowid, s.id, preview(docs, r.spans, r.markdown, ?3)
        \\FROM docs CROSS JOIN stamps s ON docs.rowid = s.doc LEFT JOIN records r ON s.doc = r.doc
        \\WHERE docs MATCH ?1
    else
        "SELECT rowid, NULL, NULL FROM docs WHERE docs MATCH ?1";
    const direct =
        \\, direct(doc) AS (
        \\  SELECT doc FROM hits UNION SELECT doc FROM files WHERE path = ?2
        \\)
    ;
    const related = direct ++
        \\, replacements(doc) AS (
        \\  SELECT doc FROM direct
        \\  UNION SELECT l.doc FROM replacements r JOIN stamps s ON s.doc = r.doc
        \\    JOIN links l ON l.target = s.id WHERE l.kind = 'SUPERSEDES'
        \\), wanted(doc) AS (
        \\  SELECT doc FROM replacements
        \\  UNION SELECT l.doc FROM direct d CROSS JOIN stamps s ON s.doc = d.doc CROSS JOIN links l ON l.target = s.id
        \\  UNION SELECT s.doc FROM direct d CROSS JOIN links l ON l.doc = d.doc CROSS JOIN stamps s ON s.id = l.target
        \\  UNION SELECT s.doc FROM replacements r CROSS JOIN links l ON l.doc = r.doc
        \\    CROSS JOIN stamps s ON s.id = l.target WHERE l.kind = 'SUPERSEDES'
        \\)
        \\SELECT w.doc, h.doc IS NOT NULL, h.id, h.estimate FROM wanted w CROSS JOIN stamps s ON s.doc = w.doc
        \\LEFT JOIN hits h ON h.doc = w.doc ORDER BY s.id
    ;
    const with_file = direct ++ " SELECT d.doc, h.doc IS NOT NULL, h.id, h.estimate FROM direct d LEFT JOIN hits h ON d.doc = h.doc";
    const text_only = " SELECT doc, 1, id, estimate FROM hits";
    const selection = if (has_links) related else if (request.file != null) with_file else text_only;
    const statement = try arena.printSentinel("WITH RECURSIVE hits(doc, id, estimate) AS ({s}){s}", .{ hits_sql, selection }, 0);
    const stmt = try prepare(db, statement);
    defer _ = sql.sqlite3_finalize(stmt);
    try bind(stmt, 1, expression);
    if (request.file) |file| try bind(stmt, 2, file);
    if (staged) try bind(stmt, 3, query.terms.items[0].raw);
    const reader = try metadata.Rows.init(db, metadata.selects);
    defer reader.deinit();
    var entries: retrieval.Candidates = .empty;
    var to_score: std.ArrayList(*const Record) = .empty;
    while (try step(stmt)) {
        const doc = sql.sqlite3_column_int64(stmt, 0);
        if (sql.sqlite3_column_blob(stmt, 3)) |ptr| {
            const estimate = @as(*align(1) const preview.Estimate, @ptrCast(ptr)).*;
            const id = try arena.dupe(u8, try column(stmt, 2));
            try entries.putNoClobber(arena, id, .{
                .id = id,
                .source = .{ .pending = .{ .doc = doc, .estimate = estimate } },
                .files = try reader.strings(arena, .files, doc),
                .tags = try reader.strings(arena, .tags, doc),
                .links = try reader.links(arena, doc, has_links),
                .score = estimate.score,
                .priority = if (estimate.exact != 0) .exact else .text,
            });
        } else {
            const record = try arena.create(Record);
            record.* = try reader.read(arena, doc, has_links);
            if (sql.sqlite3_column_int(stmt, 1) != 0) try to_score.append(arena, record);
            try entries.putNoClobber(arena, record.summary.id, .loaded(record));
        }
    }
    const hits = try scorer.scoreAll(project.io, fts, to_score.items);
    for (hits) |hit| {
        const candidate = entries.getPtr(hit.id).?;
        candidate.score = hit.score;
        candidate.priority = hit.priority;
        candidate.locations = hit.locations;
        candidate.reasons = hit.reasons;
    }
    return retrieval.rank(arena, entries, request.file, request.limit, .{ .rows = reader, .scorer = &scorer }, single);
}

fn readCache(arena: mem.Allocator, path: [:0]const u8, ids: []const Str) !?Cache {
    var db: ?*sql.sqlite3 = null;
    defer _ = sql.sqlite3_close(db);
    if (!try begin(&db, path, true)) return null;
    const rows = try arena.alloc(?Cached, ids.len);
    @memset(rows, null);
    const stmt = try prepare(db.?, "SELECT id, stamp, revision, markdown FROM stamps LEFT JOIN records USING(doc)");
    defer _ = sql.sqlite3_finalize(stmt);
    var cursor: usize = 0;
    while (try step(stmt)) {
        const id = try column(stmt, 0);
        const i = if (cursor < ids.len and mem.eql(u8, ids[cursor], id))
            cursor
        else
            std.sort.binarySearch(Str, ids, id, orderIds) orelse continue;
        cursor = i + 1;
        rows[i] = .{
            .stamp = if (try optionalColumn(stmt, 1)) |s| try arena.dupe(u8, s) else null,
            .revision = try arena.dupe(u8, try column(stmt, 2)),
            .text = try arena.dupe(u8, try column(stmt, 3)),
        };
    }
    try check(sql.sqlite3_exec(db, "COMMIT", null, null, null));
    return rows;
}

fn orderIds(id: Str, item: Str) std.math.Order {
    return mem.order(u8, id, item);
}

fn write(path: [:0]const u8, loader: *Catalog.Loader) !Summary {
    var db: ?*sql.sqlite3 = null;
    defer _ = sql.sqlite3_close(db);
    _ = try begin(&db, path, false);
    const result = try reconcile(db.?, loader);
    try sqlite.exec(db.?, "COMMIT");
    return result;
}

fn begin(db: *?*sql.sqlite3, path: [:0]const u8, read_only: bool) !bool {
    if (!try sqlite.open(db, path, read_only)) return false;
    try check(sql.sqlite3_exec(db.*, if (read_only)
        "BEGIN;"
    else
        "PRAGMA synchronous = NORMAL; BEGIN IMMEDIATE;", null, null, null));

    const ver = try sqlite.userVersion(db.*.?);
    if (ver == schema_version) return true;
    if (read_only) return false;
    if (ver != 0 or blk: {
        const s = try prepare(db.*.?, "SELECT 1 FROM sqlite_master LIMIT 1");
        defer _ = sql.sqlite3_finalize(s);
        break :blk try step(s);
    }) return error.CorruptIndex;
    try check(sql.sqlite3_exec(db.*, std.fmt.comptimePrint(
        \\CREATE VIRTUAL TABLE docs USING fts5(markdown, id, parts, tokenize='porter', content='', contentless_delete=1);
        \\CREATE TABLE stamps(doc INTEGER PRIMARY KEY, id TEXT UNIQUE, revision TEXT, stamp TEXT);
        \\CREATE TABLE records(doc INTEGER PRIMARY KEY, title TEXT, kind TEXT, status TEXT, verified TEXT, markdown TEXT, spans BLOB);
        \\CREATE TABLE sections(doc INTEGER, position INTEGER, heading TEXT, level INTEGER, start INTEGER, body INTEGER, end INTEGER, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE TABLE files(doc INTEGER, position INTEGER, path TEXT, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE INDEX files_path ON files(path, doc);
        \\CREATE TABLE tags(doc INTEGER, position INTEGER, tag TEXT, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE TABLE links(doc INTEGER, position INTEGER, kind TEXT, target TEXT, line INTEGER, PRIMARY KEY(doc, position)) WITHOUT ROWID;
        \\CREATE INDEX links_target ON links(target, doc);
        \\PRAGMA user_version = {d};
    , .{schema_version}), null, null, null));
    return true;
}

const Changes = struct {
    const Previous = struct { doc: i64, i: usize, revision: Str, stamp: ?Str };
    const Restamp = struct { doc: i64, stamp: ?Str };

    arena: mem.Allocator,
    current: []bool,
    remaining: usize,
    changed: usize = 0,
    stale: std.ArrayList(i64) = .empty,
    restamp: std.ArrayList(Restamp) = .empty,

    fn keep(changes: *Changes, i: usize) void {
        changes.current[i] = true;
        changes.remaining -= 1;
    }

    fn checkRevisions(changes: *Changes, loader: *Catalog.Loader, pending: []const Previous) !void {
        try loader.loadRemaining(changes.current, changes.remaining);
        for (pending) |row| {
            const item = loader.loaded(row.i);
            if (item == null or !mem.eql(u8, item.?.revision, row.revision)) {
                if (item != null) changes.changed += 1;
                try changes.stale.append(changes.arena, row.doc);
                continue;
            }
            changes.keep(row.i);
            if (!sameStamp(row.stamp, item.?.stamp))
                try changes.restamp.append(changes.arena, .{ .doc = row.doc, .stamp = item.?.stamp });
        }
        for (changes.current, 0..) |indexed, i| {
            if (!indexed and loader.loaded(i) == null) changes.keep(i);
        }
    }
};

fn reconcile(db: *sql.sqlite3, loader: *Catalog.Loader) !Summary {
    const arena = loader.project.arena;
    const keys = loader.ids;
    var changes: Changes = .{
        .arena = arena,
        .current = try arena.alloc(bool, keys.len),
        .remaining = keys.len,
    };
    @memset(changes.current, false);
    var pending: std.ArrayList(Changes.Previous) = .empty;
    const rows = try prepare(db, "SELECT doc, id, revision, stamp FROM stamps");
    defer _ = sql.sqlite3_finalize(rows);
    var cursor: usize = 0;
    while (try step(rows)) {
        const doc = sql.sqlite3_column_int64(rows, 0);
        const id = try column(rows, 1);
        const idx = if (cursor < keys.len and mem.eql(u8, keys[cursor], id))
            cursor
        else
            std.sort.binarySearch(Str, keys, id, orderIds);
        if (idx) |i| {
            cursor = i + 1;
            const stored = try optionalColumn(rows, 3);
            if (stored != null and loader.matches(i, stored.?)) {
                changes.keep(i);
            } else {
                try pending.append(arena, .{
                    .doc = doc,
                    .i = i,
                    .revision = try arena.dupe(u8, try column(rows, 2)),
                    .stamp = if (stored) |v| try arena.dupe(u8, v) else null,
                });
            }
            continue;
        }
        try changes.stale.append(arena, doc);
    }
    if (changes.remaining != 0)
        try changes.checkRevisions(loader, pending.items);
    try applyChanges(db, loader, changes);
    return .{
        .added = changes.remaining - changes.changed,
        .changed = changes.changed,
        .removed = changes.stale.items.len - changes.changed,
    };
}

fn removeRows(db: *sql.sqlite3, docs: []const i64) !void {
    for ([_][:0]const u8{
        "DELETE FROM docs WHERE rowid = ?",
        "DELETE FROM stamps WHERE doc = ?",
        "DELETE FROM records WHERE doc = ?",
        "DELETE FROM sections WHERE doc = ?",
        "DELETE FROM files WHERE doc = ?",
        "DELETE FROM tags WHERE doc = ?",
        "DELETE FROM links WHERE doc = ?",
    }) |text| {
        const remove = try prepare(db, text);
        defer _ = sql.sqlite3_finalize(remove);
        for (docs) |doc| try sqlite.run(remove, .{doc});
    }
}

const Inserts = struct {
    fields: metadata.Rows,
    insert_stamp: *sql.sqlite3_stmt,
    insert_doc: *sql.sqlite3_stmt,

    fn init(db: *sql.sqlite3) !Inserts {
        const fields = try metadata.Rows.init(db, metadata.inserts);
        errdefer fields.deinit();
        const insert_stamp = try prepare(db, "INSERT INTO stamps(id, revision, stamp) VALUES (?, ?, ?)");
        errdefer _ = sql.sqlite3_finalize(insert_stamp);
        const insert_doc = try prepare(db, "INSERT INTO docs(rowid, markdown, id, parts) VALUES (?, ?, ?, ?)");
        return .{ .fields = fields, .insert_stamp = insert_stamp, .insert_doc = insert_doc };
    }

    fn deinit(inserts: Inserts) void {
        inserts.fields.deinit();
        _ = sql.sqlite3_finalize(inserts.insert_stamp);
        _ = sql.sqlite3_finalize(inserts.insert_doc);
    }

    fn add(inserts: Inserts, arena: mem.Allocator, db: *sql.sqlite3, record: Record, file_stamp: ?Str) !void {
        try sqlite.run(inserts.insert_stamp, .{ record.summary.id, record.summary.revision, file_stamp });
        const doc = sql.sqlite3_last_insert_rowid(db);
        const parts = try ContextQuery.identifierParts(arena, record.text);
        try sqlite.run(inserts.insert_doc, .{ doc, record.text, record.summary.id, parts });
        try inserts.fields.insert(doc, record, if (parts.len == 0) try preview.layout(arena, record) else null);
    }
};

fn applyChanges(db: *sql.sqlite3, loader: *Catalog.Loader, changes: Changes) !void {
    const arena = changes.arena;
    if (changes.stale.items.len != 0) try removeRows(db, changes.stale.items);
    if (changes.restamp.items.len != 0) {
        const update = try prepare(db, "UPDATE stamps SET stamp = ? WHERE doc = ?");
        defer _ = sql.sqlite3_finalize(update);
        for (changes.restamp.items) |r| try sqlite.run(update, .{ r.stamp, r.doc });
    }
    if (changes.remaining != 0) {
        const inserts = try Inserts.init(db);
        defer inserts.deinit();
        for (changes.current, 0..) |indexed, i| {
            if (indexed) continue;
            const item = loader.loaded(i).?;
            const record = try Record.parse(arena, loader.ids[i], item.text, item.revision);
            try inserts.add(arena, db, record, item.stamp);
        }
    }
}

test "search rebuilds incompatible schema and serves warm queries read-only" {
    const testing = std.testing;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", alloc);
    const project = try Project.open(alloc, testing.io, root, true);
    defer project.close();
    const summary = try project.createRecord("Schema rebuild check", .task, "");
    _ = try sync(project);
    const cache = cached(project, &.{summary.id}).?;
    try testing.expect(cache[0].?.stamp == null);
    try testing.expectEqualStrings((try project.read(summary.id)).text, cache[0].?.text);

    const db_path = (try readyPath(project)).?;
    for ([_][:0]const u8{ "DROP TABLE records; PRAGMA user_version = 7", "DROP TABLE records; PRAGMA user_version = 0" }) |version| {
        var db: ?*sql.sqlite3 = null;
        try check(sql.sqlite3_open_v2(db_path, &db, sql.SQLITE_OPEN_READWRITE, null));
        try check(sql.sqlite3_exec(db, version, null, null, null));
        try check(sql.sqlite3_close(db));
        const result = try search(project, .{ .text = "rebuild" });
        try testing.expectEqualStrings(summary.id, result.matches[0].record.id);
    }

    var loader = try Catalog.scan(project, .search);
    loader.now.nanoseconds += 10 * std.time.ns_per_s;
    _ = try write(db_path, &loader);
    try testing.expect(cached(project, &.{summary.id}).?[0].?.stamp != null);
}

test "sync loads only changed files" {
    const testing = std.testing;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const io = testing.io;
    const alloc = arena.allocator();
    const project = try Project.open(alloc, io, try tmp.dir.realPathFileAlloc(io, ".", alloc), true);
    defer project.close();
    const one = try project.createRecord("Alpha marker", .note, "");
    _ = try project.createRecord("Bravo marker", .note, "");
    const later: Io.Timestamp = .{ .nanoseconds = Io.Timestamp.now(io, .real).nanoseconds + 10 * std.time.ns_per_s };
    var initial = try Catalog.scan(project, .search);
    initial.now = later;
    _ = try sync(project);
    const path_db = (try readyPath(project)).?;
    _ = try write(path_db, &initial);
    var scan = try Catalog.scan(project, .search);
    scan.now = later;
    const warm = try write(path_db, &scan);
    try testing.expectEqualDeep(Summary{ .added = 0, .changed = 0, .removed = 0 }, warm);
    for (scan.slots) |slot| try testing.expect(slot == .checked);

    const path = try alloc.print("{s}/RECORD.md", .{one.id});
    try project.records.?.writeFile(io, .{ .sub_path = path, .data = "# Longer marker\n\n- TYPE: note\n" });
    scan = try Catalog.scan(project, .search);
    scan.now = later;
    try testing.expectEqualDeep(Summary{ .added = 0, .changed = 1, .removed = 0 }, try write(path_db, &scan));
    for (scan.ids, scan.slots) |id, slot|
        try testing.expect(if (mem.eql(u8, id, one.id)) slot == .loaded else slot == .checked);
    try testing.expectEqualStrings(one.id, (try search(project, .{ .text = "longer" })).matches[0].record.id);
}

test "search restores indexed fields and follows only relevant links" {
    const testing = std.testing;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const io = testing.io;
    const alloc = arena.allocator();
    const project = try Project.open(alloc, io, try tmp.dir.realPathFileAlloc(io, ".", alloc), true);
    defer project.close();
    const original = try project.createRecord("Evidence", .note, "");
    const related = try project.createRecord("Background", .note, "");
    const task = try project.createRecord("Placeholder", .task, "");
    const path = try alloc.print("{s}/RECORD.md", .{task.id});
    const markdown = try alloc.print(
        "# Checking packages\r\n\r\n- TYPE: task\r\n- STATUS: CLOSED\r\n- VERIFIED: 2026-12-12\r\n" ++
            "- FILES: src/build.zig, build.zig\r\n- TAGS: uv, cluster\r\n- SOURCE: {s}\r\n" ++
            "- ORIGIN: p-20261212-k7mx4p9q2v/{s}\r\n" ++
            "\r\nIntro.\r\n\r\n## Findings\r\n\r\nUse local wheels.\r\n\r\n### Empty\r\n",
        .{ original.id, related.id },
    );
    try project.records.?.writeFile(io, .{ .sub_path = path, .data = markdown });
    const cold = try search(project, .{ .text = "wheels" });
    try testing.expectEqual(2, cold.matches.len);
    try testing.expectEqualDeep((try project.read(task.id)).summary, cold.matches[0].record);
    try testing.expectEqualStrings("Use local wheels.", cold.matches[0].passages[1].text);
    try testing.expectEqualStrings(original.id, cold.matches[1].record.id);

    const db_path = (try readyPath(project)).?;
    var loader = try Catalog.scan(project, .search);
    loader.now.nanoseconds = 0;
    _ = try write(db_path, &loader);
    const warm = (try tryQuery(project, .{ .file = "build.zig" }, true)).?;
    for (loader.slots) |slot| try testing.expect(slot.loaded.record == null);
    try testing.expectEqualStrings(task.id, warm.order[0].id);
    try testing.expectEqualDeep((try project.read(task.id)).links, warm.order[0].links);
    try testing.expectEqualStrings(task.id, (try search(project, .{ .text = "evidence" })).matches[1].record.id);

    const edited = try alloc.print("# New title\n\n- TYPE: note\n- SOURCE: {s}\n- FILES: next.zig\n- TAGS: new\n", .{related.id});
    try project.records.?.writeFile(io, .{ .sub_path = path, .data = edited });
    try testing.expectEqual(0, (try search(project, .{ .refresh = true, .text = "wheels", .file = "build.zig" })).matches.len);
    const changed = try search(project, .{ .file = "next.zig" });
    try testing.expectEqual(2, changed.matches.len);
    try testing.expectEqualDeep((try project.read(task.id)).summary, changed.matches[0].record);
    try testing.expectEqualStrings(related.id, changed.matches[1].record.id);
    var db: ?*sql.sqlite3 = null;
    try check(sql.sqlite3_open_v2(db_path, &db, sql.SQLITE_OPEN_READWRITE, null));
    try check(sql.sqlite3_exec(db, "UPDATE sections SET end = 999999", null, null, null));
    try check(sql.sqlite3_close(db));
    try testing.expectEqualDeep(changed.matches[0].record, (try search(project, .{ .text = "title" })).matches[0].record);

    try project.records.?.deleteTree(io, task.id);
    _ = try sync(project);
    try testing.expectEqual(@as(usize, 1), (try search(project, .{ .text = "background", .file = "next.zig" })).matches.len);
}

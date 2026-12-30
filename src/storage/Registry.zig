const Registry = @This();
const std = @import("std");
const terminal = @import("../model/diagnostics.zig");
const diagnostic = terminal.diagnostic;
const builtin = @import("builtin");
const mem = std.mem;
const Io = std.Io;
const Dir = Io.Dir;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Project = @import("Project.zig");
const Connections = @import("Connections.zig");
const Record = @import("../model/Record.zig");
const Str = []const u8;

arena: mem.Allocator,
io: Io,
db: *sql.sqlite3,
access: ?Project.Access = null,

pub const Checkout = struct {
    id: Str,
    path: Str,
    slug: ?Str = null,
    available: bool = true,
    preferred: ?bool = null,
};

const schema_version: c_int = 10;
const schema = @import("State.zig").schema ++ std.fmt.comptimePrint(
    \\CREATE TABLE IF NOT EXISTS checkouts (
    \\  id TEXT, stamp TEXT PRIMARY KEY, path TEXT
    \\);
    \\CREATE INDEX IF NOT EXISTS checkouts_id ON checkouts(id);
    \\CREATE INDEX IF NOT EXISTS checkouts_path ON checkouts(path);
    \\CREATE TABLE IF NOT EXISTS connections (
    \\  stamp TEXT REFERENCES checkouts ON DELETE CASCADE, source TEXT, target TEXT, uses TEXT, PRIMARY KEY (stamp, source, target)
    \\);
    \\CREATE TABLE IF NOT EXISTS project_names (id TEXT PRIMARY KEY, slug TEXT UNIQUE NOT NULL);
    \\CREATE TABLE IF NOT EXISTS worktrees (stamp TEXT PRIMARY KEY REFERENCES checkouts ON DELETE CASCADE, admin TEXT, primary_path TEXT);
    \\CREATE TABLE IF NOT EXISTS preferences (
    \\  id TEXT PRIMARY KEY, stamp TEXT REFERENCES checkouts ON DELETE CASCADE
    \\);
    \\CREATE INDEX IF NOT EXISTS preferences_stamp ON preferences(stamp);
    \\CREATE TABLE IF NOT EXISTS search_scope (
    \\  stamp TEXT REFERENCES checkouts ON DELETE CASCADE, id TEXT, scope TEXT NOT NULL,
    \\  PRIMARY KEY (stamp, id)
    \\);
    \\CREATE TABLE IF NOT EXISTS suggestions (
    \\  id TEXT PRIMARY KEY, sender TEXT NOT NULL, recipient TEXT NOT NULL, source TEXT,
    \\  kind TEXT NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL, fingerprint TEXT NOT NULL,
    \\  status TEXT NOT NULL DEFAULT 'pending', reason TEXT, record_id TEXT, checkout TEXT,
    \\  properties TEXT NOT NULL DEFAULT '', merge_revision TEXT,
    \\  sender_name TEXT, source_is_origin INTEGER NOT NULL DEFAULT 0, edit_target TEXT, edit_base TEXT
    \\);
    \\CREATE INDEX IF NOT EXISTS suggestions_sender ON suggestions(sender);
    \\CREATE INDEX IF NOT EXISTS suggestions_recipient ON suggestions(recipient);
    \\CREATE INDEX IF NOT EXISTS suggestions_fingerprint ON suggestions(fingerprint);
    \\CREATE TABLE IF NOT EXISTS suggestion_metadata (
    \\  project TEXT NOT NULL, suggestion TEXT NOT NULL REFERENCES suggestions,
    \\  slug TEXT, tags TEXT NOT NULL,
    \\  PRIMARY KEY (project, suggestion), UNIQUE (project, slug)
    \\);
    \\CREATE TABLE IF NOT EXISTS suggestion_events (
    \\  sequence INTEGER PRIMARY KEY,
    \\  suggestion TEXT NOT NULL REFERENCES suggestions, project TEXT NOT NULL,
    \\  event TEXT NOT NULL, timestamp TEXT DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    \\  section TEXT, body TEXT, reviewer TEXT, branch TEXT, commit_id TEXT, revision TEXT
    \\);
    \\CREATE INDEX IF NOT EXISTS suggestion_history ON suggestion_events(suggestion, sequence);
    \\CREATE UNIQUE INDEX IF NOT EXISTS suggestion_event_content ON suggestion_events(
    \\  suggestion, project, event, ifnull(section, ''), ifnull(body, ''), ifnull(reviewer, '')
    \\);
    \\CREATE VIEW IF NOT EXISTS locations AS
    \\  SELECT id, path, stamp, p.id IS NOT NULL AS preferred
    \\  FROM checkouts LEFT JOIN preferences p USING(id, stamp)
    \\  UNION ALL
    \\  SELECT p.id, path, stamp, 1
    \\  FROM preferences p JOIN checkouts c USING(stamp) WHERE p.id != c.id;
    \\PRAGMA user_version = {d};
, .{schema_version});

pub fn open(init: std.process.Init, current: ?Project, writable: bool, access: ?Project.Access) !Registry {
    var result = try connect(init, current, writable);
    result.access = access;
    return result;
}

fn connect(init: std.process.Init, current: ?Project, writable: bool) !Registry {
    const arena = init.arena.allocator();
    const env = init.environ_map;
    const path = try @import("Checkout.zig").dataPath(arena, env);
    if (Project.readOnlyEnv(env) or env.contains("LOREBIN_OBSERVE") or (current != null and current.?.readOnly())) {
        if (writable) return error.ReadOnly;
        const file = try arena.printSentinel("{s}/lorebin.sqlite", .{path}, 0);
        var db: ?*sql.sqlite3 = null;
        errdefer _ = sql.sqlite3_close(db);
        if (Dir.cwd().statFile(init.io, file, .{ .follow_symlinks = false })) |_| {
            var actual: [Dir.max_path_bytes]u8 = undefined;
            const base_dir = try @import("Checkout.zig").openDirectory(init.io, path, false);
            defer base_dir.close(init.io);
            const absolute = try arena.printSentinel("{s}/lorebin.sqlite", .{actual[0..try base_dir.realPath(init.io, &actual)]}, 0);
            if (!try sqlite.open(&db, absolute, .read_only)) return error.IndexFailed;
            if (try sqlite.userVersion(db.?) != schema_version) return error.UnsupportedRegistryVersion;
        } else |err| {
            if (err != error.FileNotFound) return err;
            db = try sqlite.openMemory(schema);
        }
        return .{ .arena = arena, .io = init.io, .db = db.? };
    }
    const key = if (current) |p| try stamp(p) else null;
    const dir = try @import("Checkout.zig").openDirectory(init.io, path, true);
    defer dir.close(init.io);
    var buffer: [Dir.max_path_bytes]u8 = undefined;
    const file = try arena.printSentinel("{s}/lorebin.sqlite", .{buffer[0..try dir.realPath(init.io, &buffer)]}, 0);

    var ro: ?*sql.sqlite3 = null;
    errdefer _ = sql.sqlite3_close(ro);
    if (!writable) {
        if (try sqlite.open(&ro, file, .read_only) and try sqlite.userVersion(ro.?) == schema_version) {
            if (key == null or try isCurrent(ro.?, current.?, key.?)) return .{ .arena = arena, .io = init.io, .db = ro.? };
        } else {
            _ = sql.sqlite3_close(ro);
            ro = null;
        }
    }

    const r = openWritable(arena, init.io, file, current, key) catch |err| {
        const db = ro orelse return err;
        warnRegistration(current.?, err);
        return .{ .arena = arena, .io = init.io, .db = db };
    };
    _ = sql.sqlite3_close(ro);
    return r;
}

fn isCurrent(db: *sql.sqlite3, p: Project, key: Str) !bool {
    const stmt = try sqlite.prepare(db, "SELECT 1 FROM checkouts WHERE stamp = ? AND id = ? AND path = ?");
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ key, p.id, p.path });
    return sqlite.step(stmt);
}

fn initialize(r: Registry, version: c_int) !void {
    if (version != 0 or try sqlite.hasSchema(r.db)) return error.UnsupportedRegistryVersion;
    try sqlite.exec(r.db, schema);
}

pub fn openWritable(arena: mem.Allocator, io: Io, file: [:0]const u8, current: ?Project, key: ?Str) !Registry {
    var db: ?*sql.sqlite3 = null;
    errdefer _ = sql.sqlite3_close(db);
    _ = sqlite.open(&db, file, .create) catch |err| {
        if (builtin.os.tag != .windows and sql.sqlite3_extended_errcode(db) == sql.SQLITE_CANTOPEN) {
            switch (sql.sqlite3_system_errno(db)) {
                @backingInt(std.posix.E.PERM) => return error.PermissionDenied,
                @backingInt(std.posix.E.ACCES) => return error.AccessDenied,
                @backingInt(std.posix.E.NOENT) => try Dir.accessAbsolute(io, Dir.path.dirname(file).?, .{ .write = true }),
                else => {},
            }
        }
        return err;
    };
    try sqlite.exec(db.?, "PRAGMA foreign_keys = ON;");
    const r: Registry = .{ .arena = arena, .io = io, .db = db.? };
    if (try sqlite.userVersion(db.?) != schema_version or (key != null and !try isCurrent(db.?, current.?, key.?))) {
        try sqlite.exec(db.?, "BEGIN IMMEDIATE;");
        const ver = try sqlite.userVersion(db.?);
        if (ver != schema_version) try r.initialize(ver);
        if (key) |k| {
            try r.register(current.?.id, k, current.?.path);
        }
        try sqlite.exec(db.?, "COMMIT;");
    }
    return r;
}

pub fn close(r: Registry) void {
    _ = sql.sqlite3_close(r.db);
}

pub fn write(r: Registry, statement: [:0]const u8, values: anytype) !void {
    const stmt = try sqlite.prepare(r.db, statement);
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.run(stmt, values);
}

pub fn suggestionBySlug(r: Registry, project: Str, slug: Str, except: Str) !?Str {
    const stmt = try sqlite.prepare(r.db, "SELECT suggestion FROM suggestion_metadata WHERE project = ? AND slug = ? AND suggestion != ?");
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ project, slug, except });
    return if (try sqlite.step(stmt)) try sqlite.copyColumn(r.arena, stmt, 0) else null;
}

pub fn stamp(p: Project) !Str {
    return p.checkout().stamp();
}

pub fn usedBy(r: Registry, peer: Str, project: Str) !?Str {
    const p = r.find(peer) catch |err| return if (err == error.OutOfMemory) err else null;
    defer p.close();
    return ((try Connections.loadPeer(p)).find(project) orelse return null).uses;
}

pub const sameCheckout = @import("Checkout.zig").sameCheckout;

fn renumbered(r: Registry, id: Str, key: Str, path: Str) !?Str {
    const stmt = try sqlite.prepare(r.db, "SELECT stamp FROM checkouts WHERE id = ? AND path = ? ORDER BY stamp = ? DESC, rowid DESC");
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ id, path, key });
    while (try sqlite.step(stmt)) {
        const old = try sqlite.copyColumn(r.arena, stmt, 0);
        if (mem.eql(u8, old, key)) return null;
        if (sameCheckout(old, key)) return old;
    }
    return null;
}

fn register(r: Registry, id: Str, key: Str, path: Str) !void {
    const previous = try r.renumbered(id, key, path);
    try r.write(
        \\INSERT INTO checkouts(id, stamp, path) VALUES (?, ?, ?)
        \\ON CONFLICT(stamp) DO UPDATE SET id = excluded.id, path = excluded.path
        \\WHERE id != excluded.id OR path != excluded.path
    , .{ id, key, path });
    if (sql.sqlite3_changes(r.db) != 0) {
        if (try Project.Worktree.detect(r.arena, r.io, path)) |wt| {
            try r.write("INSERT OR REPLACE INTO worktrees VALUES(?,?,?)", .{ key, wt.admin, wt.primary });
        } else try r.write("DELETE FROM worktrees WHERE stamp=?", .{key});
    }
    const old = previous orelse return;
    try r.write("UPDATE preferences SET stamp = ?2 WHERE stamp = ?1", .{ old, key });
    try r.write("UPDATE OR IGNORE connections SET stamp = ?2 WHERE stamp = ?1", .{ old, key });
    try r.write("UPDATE OR IGNORE search_scope SET stamp = ?2 WHERE stamp = ?1", .{ old, key });
    try r.write("DELETE FROM checkouts WHERE stamp = ?", .{old});
}

fn warnRegistration(project: Project, err: anyerror) void {
    switch (err) {
        error.PermissionDenied, error.AccessDenied, error.ReadOnlyFileSystem => {},
        else => diagnostic(.plain, "Could not register {s}: {t}", .{ project.path, err }),
    }
}

pub fn openLocal(init: std.process.Init, project: Project) ?Registry {
    return open(init, project, false, project.access) catch |err| {
        warnRegistration(project, err);
        return null;
    };
}

pub const References = struct {
    init: std.process.Init,
    local: Project,
    registry: ?Registry,

    fn getRegistry(refs: *References) !Registry {
        return refs.registry orelse error.ProjectUnavailable;
    }

    pub fn external(refs: *References, id: Str) !Project {
        return (try refs.getRegistry()).resolve(id);
    }

    pub fn resolveTarget(refs: *References, value: Str) !Str {
        const target = try Project.splitReference(value);
        const name = target.project orelse return refs.local.resolve(value);
        errdefer diagnostic(.red, "Could not resolve {s}.", .{value});
        const project_id = if (Project.isProjectId(name)) name else try (try refs.getRegistry()).projectId(name);
        const here = mem.eql(u8, refs.local.id, project_id);
        const project = if (here) refs.local else try refs.external(project_id);
        defer if (!here) project.close();
        const id = try project.resolve(target.ref);
        return refs.local.arena.print("{s}/{s}", .{ project_id, id });
    }
};

pub fn prefer(r: Registry, p: Project) !void {
    try r.write("INSERT OR REPLACE INTO preferences VALUES (?, ?)", .{ p.id, try stamp(p) });
}

pub const Scope = enum { local, connected };

pub const Selection = struct {
    mode: ?enum { local, worktrees, connected, global, projects } = null,
    projects: std.StringArrayHashMapUnmanaged(usize) = .empty,

    pub fn allowsNoProject(s: Selection) bool {
        return s.mode == .global or s.mode == .projects;
    }

    pub fn resolve(s: *Selection, r: Registry) !void {
        var ids: std.StringArrayHashMapUnmanaged(usize) = .empty;
        var names: ?Slugs = null;
        for (s.projects.keys()) |key| {
            if (Project.isProjectId(key)) {
                try ids.put(r.arena, key, 0);
            } else {
                if (names == null) names = try r.slugs();
                try ids.put(r.arena, try names.?.resolve(key), 0);
            }
        }
        s.projects = ids;
    }
};

pub fn searchScope(r: Registry, p: Project, update: ?Scope) !Scope {
    const stmt = try sqlite.prepare(r.db, if (update != null)
        "INSERT OR REPLACE INTO search_scope VALUES (?, ?, ?)"
    else
        "SELECT scope FROM search_scope WHERE stamp = ? AND id = ?");
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ try stamp(p), p.id });
    if (update) |value| try sqlite.bind(stmt, 3, @tagName(value));
    if (!try sqlite.step(stmt)) return update orelse .local;
    return std.meta.stringToEnum(Scope, try sqlite.column(stmt, 0)) orelse error.CorruptIndex;
}

pub fn projectIds(r: Registry) ![]const Str {
    const stmt = try sqlite.prepare(r.db, "SELECT DISTINCT id FROM locations ORDER BY id");
    defer _ = sql.sqlite3_finalize(stmt);
    var targets: std.ArrayList(Str) = .empty;
    while (try sqlite.step(stmt)) try targets.append(r.arena, try sqlite.copyColumn(r.arena, stmt, 0));
    return targets.items;
}

pub fn forget(r: Registry, dir: Str) !Str {
    const cwd = Dir.cwd();
    const resolved = if (Dir.path.isAbsolute(dir))
        try Dir.path.resolveAlloc(r.arena, &.{dir})
    else
        try Dir.path.resolveAlloc(r.arena, &.{ try cwd.realPathFileAlloc(r.io, ".", r.arena), dir });
    var probe: Str = resolved;
    const path = while (true) {
        if (cwd.realPathFileAlloc(r.io, probe, r.arena)) |base| {
            const tail = mem.trimStart(u8, resolved[probe.len..], Dir.path.sep_str);
            break if (tail.len == 0) base else try Dir.path.join(r.arena, &.{ base, tail });
        } else |err| switch (err) {
            error.FileNotFound, error.NotDir, error.AccessDenied, error.SymLinkLoop => probe = Dir.path.dirname(probe) orelse break resolved,
            else => return err,
        }
    };
    try r.write("DELETE FROM checkouts WHERE path = ?", .{path});
    if (sql.sqlite3_changes(r.db) == 0) return error.FileNotFound;
    return path;
}

pub const Worktree = struct { path: Str, key: Str };

pub fn worktrees(r: Registry, project: Project) ![]const Worktree {
    const stmt = try sqlite.prepare(r.db, "SELECT path, stamp, max(rowid) FROM checkouts WHERE id = ? AND stamp != ? AND path != ? GROUP BY path ORDER BY path");
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ project.id, try stamp(project), project.path });
    var found: std.ArrayList(Worktree) = .empty;
    while (try sqlite.step(stmt)) try found.append(r.arena, .{
        .path = try sqlite.copyColumn(r.arena, stmt, 0),
        .key = try sqlite.copyColumn(r.arena, stmt, 1),
    });
    return found.items;
}

pub fn checkout(r: Registry, id: Str, path: Str, key: Str) !?Project {
    if (!Project.isProjectId(id)) return null;
    const p = Project.openWith(r.arena, r.io, path, false, r.access) catch |err|
        if (err == error.OutOfMemory) return err else return null;
    errdefer p.close();
    if (mem.eql(u8, p.id, id) and sameCheckout(try stamp(p), key)) return p;
    p.close();
    return null;
}

pub const Slugs = struct {
    const Entry = struct { id: Str, path: Str, short: Str };
    entries: std.ArrayList(Entry) = .empty,
    paths: std.StringHashMapUnmanaged(Str) = .empty,
    owners: std.StringHashMapUnmanaged(?Str) = .empty,

    fn normalize(arena: mem.Allocator, dir: Str) !Str {
        const buf = try arena.alloc(u8, dir.len);
        var len: usize = 0;
        var separator = false;
        for (dir) |c| {
            if (!std.ascii.isAlphanumeric(c)) {
                separator = len != 0;
                continue;
            }
            if (separator) {
                buf[len] = '-';
                len += 1;
                separator = false;
            }
            buf[len] = std.ascii.toLower(c);
            len += 1;
        }
        return buf[0..len];
    }

    pub fn checkoutName(arena: mem.Allocator, path: Str) !?Str {
        const name = try normalize(arena, Dir.path.basename(path));
        return if (Record.validSlug(name)) name else null;
    }

    fn claim(names: *Slugs, arena: mem.Allocator, name: Str, id: Str) !void {
        const owner = try names.owners.getOrPut(arena, name);
        if (!owner.found_existing) {
            owner.value_ptr.* = id;
        } else if (!mem.eql(u8, owner.value_ptr.* orelse "", id)) {
            owner.value_ptr.* = null;
        }
    }

    pub fn forCheckout(names: Slugs, id: Str, path: Str) ?Str {
        const name = names.paths.get(path) orelse return null;
        const owner = names.owners.get(name).? orelse return null;
        return if (mem.eql(u8, id, owner)) name else null;
    }

    pub fn lookup(names: Slugs, name: Str) !?Str {
        const owner = names.owners.get(name) orelse return null;
        if (owner) |id| return id;
        diagnostic(.red, "Ambiguous project slug '{s}'. Use a unique slug or the full project ID.", .{name});
        for (names.entries.items) |entry| {
            if (mem.eql(u8, entry.short, name) or mem.eql(u8, names.paths.get(entry.path).?, name)) {
                terminal.diagnosticRow(names.forCheckout(entry.id, entry.path) orelse entry.id, "project", entry.path);
            }
        }
        return error.Ambiguous;
    }

    fn resolve(names: Slugs, name: Str) !Str {
        return try names.lookup(name) orelse {
            diagnostic(.red, "Unknown project slug '{s}'.", .{name});
            return error.ProjectUnavailable;
        };
    }
};

pub fn slugs(r: Registry) !Slugs {
    var names: Slugs = .{};
    var aliases: std.StringHashMapUnmanaged(Str) = .empty;
    const custom = try sqlite.prepare(r.db, "SELECT id,slug FROM project_names");
    defer _ = sql.sqlite3_finalize(custom);
    while (try sqlite.step(custom)) {
        const id = try sqlite.copyColumn(r.arena, custom, 0);
        const slug = try sqlite.copyColumn(r.arena, custom, 1);
        try aliases.put(r.arena, id, slug);
        try names.claim(r.arena, slug, id);
    }
    const stmt = try sqlite.prepare(r.db, "SELECT id, path FROM checkouts ORDER BY path, id");
    defer _ = sql.sqlite3_finalize(stmt);
    while (try sqlite.step(stmt)) {
        const id = try sqlite.copyColumn(r.arena, stmt, 0);
        const path = try sqlite.copyColumn(r.arena, stmt, 1);
        if (aliases.get(id)) |slug| {
            try names.paths.put(r.arena, path, slug);
            continue;
        }
        const name = try Slugs.checkoutName(r.arena, path) orelse continue;
        if (names.owners.get(name)) |owner| {
            if (owner == null or !aliases.contains(owner.?)) try names.claim(r.arena, name, id);
        } else try names.claim(r.arena, name, id);
        try names.entries.append(r.arena, .{ .id = id, .path = path, .short = name });
    }
    for (names.entries.items) |entry| {
        try names.paths.put(r.arena, entry.path, entry.short);
        if (mem.eql(u8, names.owners.get(entry.short).? orelse "", entry.id)) continue;
        const parent = Dir.path.dirname(entry.path) orelse continue;
        const prefix = try Slugs.normalize(r.arena, Dir.path.basename(parent));
        if (prefix.len == 0) continue;
        const name = try r.arena.print("{s}-{s}", .{ prefix, entry.short });
        if (Record.validSlug(name)) try names.paths.put(r.arena, entry.path, name);
    }
    for (names.entries.items) |entry| {
        const slug = names.paths.get(entry.path).?;
        if (names.owners.get(slug)) |owner| if (owner != null and aliases.contains(owner.?)) continue;
        try names.claim(r.arena, slug, entry.id);
    }
    return names;
}

pub fn projectId(r: Registry, name: Str) !Str {
    if (Project.isProjectId(name)) return name;
    return (try r.slugs()).resolve(name);
}

pub fn resolve(r: Registry, id: Str) !Project {
    return r.resolveMode(id, true);
}

pub fn find(r: Registry, id: Str) !Project {
    return r.resolveMode(id, false);
}

pub fn location(r: Registry, id: Str) !Str {
    const p = r.find(id) catch |err| switch (err) {
        error.Ambiguous => return "(ambiguous)",
        error.ProjectUnavailable => return "(unavailable)",
        else => return err,
    };
    p.close();
    return p.path;
}

fn resolveMode(r: Registry, id: Str, report: bool) !Project {
    const stmt = try sqlite.prepare(r.db,
        \\SELECT path, stamp, preferred FROM locations WHERE id = ? ORDER BY preferred DESC, path
    );
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bind(stmt, 1, id);
    var selected: ?Project = null;
    errdefer if (selected) |p| p.close();
    var ambiguous = false;
    while (try sqlite.step(stmt)) {
        const path = try sqlite.column(stmt, 0);
        const candidate = try r.checkout(id, path, try sqlite.column(stmt, 1));
        if (sql.sqlite3_column_int(stmt, 2) != 0) {
            if (candidate) |p| return p;
            if (report) diagnostic(.plain, "Preferred checkout unavailable: {s}", .{path});
            return error.ProjectUnavailable;
        }
        const p = candidate orelse continue;
        if (selected) |first| {
            p.close();
            if (mem.eql(u8, first.path, p.path)) continue;
            if (!report) return error.Ambiguous;
            if (!ambiguous) {
                diagnostic(.red, "Ambiguous project {s}. Use 'lorebin project --prefer DIR'.", .{id});
                diagnostic(.plain, "{s}", .{first.path});
            }
            diagnostic(.plain, "{s}", .{p.path});
            ambiguous = true;
        } else selected = p;
    }
    if (ambiguous) return error.Ambiguous;
    return selected orelse error.ProjectUnavailable;
}

pub fn list(r: Registry) ![]Checkout {
    const stmt = try sqlite.prepare(r.db, "SELECT id, path, stamp, preferred FROM locations ORDER BY id, path, preferred DESC");
    defer _ = sql.sqlite3_finalize(stmt);
    var found: std.ArrayList(Checkout) = .empty;
    while (try sqlite.step(stmt)) {
        const id = try sqlite.copyColumn(r.arena, stmt, 0);
        const path = try sqlite.copyColumn(r.arena, stmt, 1);
        const project = try r.checkout(id, path, try sqlite.column(stmt, 2));
        if (project) |p| p.close();
        const preferred = sql.sqlite3_column_int(stmt, 3) != 0;
        if (found.items.len != 0) {
            const last = &found.items[found.items.len - 1];
            if (mem.eql(u8, last.id, id) and mem.eql(u8, last.path, path)) {
                last.available = last.available or project != null;
                last.preferred = last.preferred.? or preferred;
                continue;
            }
        }
        try found.append(r.arena, .{ .id = id, .path = path, .available = project != null, .preferred = preferred });
    }
    return found.items;
}

const Discovered = struct {
    id: Str,
    key: Str,
    path: Str,

    fn before(_: void, a: Discovered, b: Discovered) bool {
        const order = mem.order(u8, a.id, b.id);
        return order == .lt or (order == .eq and mem.lessThan(u8, a.path, b.path));
    }
};

pub fn discover(r: Registry, path: Str) ![]Checkout {
    const root = try Dir.cwd().openDir(r.io, path, .{ .iterate = true });
    defer root.close(r.io);
    var walker = try root.walkSelectively(r.arena);
    defer walker.deinit();
    var entries: std.ArrayList(Discovered) = .empty;
    while (try walker.next(r.io)) |entry| {
        if (entry.kind != .directory) continue;
        if (!mem.eql(u8, entry.basename, ".lorebin")) {
            for ([_]Str{ ".git", ".zig-cache", "zig-out", "zig-pkg", "node_modules" }) |skip| {
                if (mem.eql(u8, entry.basename, skip)) break;
            } else walker.enter(r.io, entry) catch |err| switch (err) {
                error.OutOfMemory => return err,
                else => diagnostic(.plain, "Skipping {s}: {t}", .{ entry.path, err }),
            };
            continue;
        }
        const dir = try entry.dir.realPathFileAlloc(r.io, ".", r.arena);
        const p = Project.openWith(r.arena, r.io, dir, false, r.access) catch |err| switch (err) {
            error.OutOfMemory => return err,
            else => {
                if (err != error.InvalidRecord) diagnostic(.plain, "Skipping {s}: {t}", .{ dir, err });
                continue;
            },
        };
        defer p.close();
        try entries.append(r.arena, .{ .id = p.id, .key = try stamp(p), .path = dir });
    }
    mem.sort(Discovered, entries.items, {}, Discovered.before);
    const found = try r.arena.alloc(Checkout, entries.items.len);
    if (entries.items.len == 0) return found;
    try sqlite.exec(r.db, "BEGIN IMMEDIATE;");
    errdefer sqlite.exec(r.db, "ROLLBACK;") catch {};
    for (entries.items, found) |e, *out| {
        try r.register(e.id, e.key, e.path);
        out.* = .{ .id = e.id, .path = e.path };
    }
    try sqlite.exec(r.db, "COMMIT;");
    return found;
}

test "registry initialization rejects unknown versions and unversioned data" {
    const testing = std.testing;
    var db: ?*sql.sqlite3 = null;
    defer _ = sql.sqlite3_close(db);
    _ = try sqlite.open(&db, ":memory:", .create);
    const r = Registry{ .db = db.?, .arena = testing.allocator, .io = testing.io };
    try testing.expectError(error.UnsupportedRegistryVersion, r.initialize(schema_version + 1));
    try testing.expectError(error.UnsupportedRegistryVersion, r.initialize(schema_version - 1));
    try sqlite.exec(db.?, "CREATE TABLE unrelated(id TEXT)");
    try testing.expectError(error.UnsupportedRegistryVersion, r.initialize(0));
}

pub const ShortIds = struct {
    const sync = @import("../search/sync.zig");

    blocked: std.StringHashMapUnmanaged(void) = .empty,

    pub fn load(project: Project, registry: ?Registry, displayed: ?[]const Str) !ShortIds {
        var ids: ShortIds = .{};
        try ids.includeProject(project, registry, displayed);
        return ids;
    }

    pub fn includeProject(ids: *ShortIds, project: Project, registry: ?Registry, displayed: ?[]const Str) !void {
        if (registry) |r| {
            const stmt = try sqlite.prepare(r.db,
                \\SELECT id, slug FROM suggestions
                \\LEFT JOIN suggestion_metadata ON suggestion = id AND project = ?1
                \\WHERE sender = ?1 OR recipient = ?1 ORDER BY id
            );
            defer _ = sql.sqlite3_finalize(stmt);
            try sqlite.bind(stmt, 1, project.id);
            try ids.collect(project.arena, stmt, Project.suggestion_id_len);
        }
        try sync.query(void, project, records, .{ ids, project.arena, displayed });
    }

    pub fn includeDrafts(ids: *ShortIds, state: @import("State.zig")) !void {
        const stmt = try state.prepare("SELECT id,NULL FROM drafts ORDER BY id", .{});
        defer _ = sql.sqlite3_finalize(stmt);
        try ids.collect(state.project.arena, stmt, Project.suggestion_id_len);
    }

    pub fn includeSuggestions(ids: *ShortIds, state: @import("State.zig"), author: ?Str) !void {
        const stmt = try state.prepare("SELECT id,NULL FROM proposals WHERE ?1 IS NULL OR actor=?1 ORDER BY id", .{author});
        defer _ = sql.sqlite3_finalize(stmt);
        try ids.collect(state.project.arena, stmt, Project.suggestion_id_len);
    }

    fn records(db: *sql.sqlite3, ids: *ShortIds, arena: mem.Allocator, displayed: ?[]const Str) !void {
        if (displayed) |keys| return ids.checkPrefixes(db, arena, keys);
        const stmt = try sqlite.prepare(db, "SELECT id, slug FROM records ORDER BY id");
        defer _ = sql.sqlite3_finalize(stmt);
        try ids.collect(arena, stmt, Project.id_len);
    }

    fn checkPrefixes(ids: *ShortIds, db: *sql.sqlite3, arena: mem.Allocator, keys: []const Str) !void {
        const stmt = try sqlite.prepare(db,
            \\SELECT 1 WHERE EXISTS (SELECT 1 FROM records WHERE slug = ?1)
            \\OR EXISTS (SELECT 1 FROM records WHERE id >= ?1 AND id < ?1 || char(127) AND id != ?2)
        );
        defer _ = sql.sqlite3_finalize(stmt);
        for (keys) |id| {
            if (id.len != Project.id_len and id.len != Project.suggestion_id_len) return error.CorruptIndex;
            try sqlite.bind(stmt, 2, id);
            for (minimum(id.len)..id.len) |n| {
                if (!try ids.checkPrefix(stmt, arena, id[0..n])) break;
            }
            var n = minimum(id.len) - 1;
            while (n >= shortest(id.len)) : (n -= 1) {
                if (try ids.checkPrefix(stmt, arena, id[0..n])) break;
            }
        }
    }

    fn checkPrefix(ids: *ShortIds, stmt: *sql.sqlite3_stmt, arena: mem.Allocator, prefix: Str) !bool {
        if (ids.blocked.contains(prefix)) return true;
        try sqlite.bind(stmt, 1, prefix);
        const blocked = try sqlite.step(stmt);
        try sqlite.check(sql.sqlite3_reset(stmt));
        if (blocked) try ids.blocked.put(arena, prefix, {});
        return blocked;
    }

    fn collect(ids: *ShortIds, arena: mem.Allocator, stmt: *sql.sqlite3_stmt, comptime width: usize) !void {
        var previous: [width]u8 = @splat(0);
        while (try sqlite.step(stmt)) {
            const id = try sqlite.column(stmt, 0);
            if (id.len != width) return error.CorruptIndex;
            const shared = mem.findDiff(u8, &previous, id) orelse return error.CorruptIndex;
            if (shared >= shortest(width)) {
                const prefix = try arena.dupe(u8, id[0..shared]);
                for (shortest(width)..shared + 1) |n| try ids.blocked.put(arena, prefix[0..n], {});
            }
            if (width == Project.suggestion_id_len) try ids.blocked.put(arena, "s", {});
            @memcpy(&previous, id);
            if (try sqlite.copyOptionalColumn(arena, stmt, 1)) |slug| try ids.blocked.put(arena, slug, {});
        }
    }

    fn shortest(width: usize) usize {
        return if (width == Project.suggestion_id_len) "s-".len + 1 else 1;
    }

    fn minimum(width: usize) usize {
        return shortest(width) + 3;
    }

    pub fn shorten(ids: ShortIds, id: Str) Str {
        var n = minimum(id.len);
        while (n < id.len and ids.blocked.contains(id[0..n])) n += 1;
        return id[0..@min(n, id.len)];
    }

    pub fn uniqueLen(ids: ShortIds, id: Str) usize {
        var n = ids.shorten(id).len;
        while (n > shortest(id.len) and !ids.blocked.contains(id[0 .. n - 1])) n -= 1;
        return n;
    }
};

test "a renumbered volume keeps a checkout's connections, preference and scope" {
    const testing = std.testing;
    var here_tmp: @import("../TestProject.zig") = undefined;
    const here = try here_tmp.open();
    defer here_tmp.close();
    var peer_tmp: @import("../TestProject.zig") = undefined;
    const peer = try peer_tmp.open();
    defer peer_tmp.close();
    const current = try stamp(here);
    const old = switch (builtin.os.tag) {
        .macos => try here.arena.print("9{s}", .{current}),
        .linux => try here.arena.print("9:9:{s}", .{@import("Checkout.zig").withoutDevice(current)}),
        else => return error.SkipZigTest,
    };
    try testing.expect(sameCheckout(old, current) and !sameCheckout(old, try stamp(peer)));
    const file = try here.checkout().database("lorebin", true);
    {
        const r = try openWritable(here.arena, here.io, file, null, null);
        defer r.close();
        try r.register(here.id, old, here.path);
        try r.write("INSERT INTO connections(stamp,source,target) VALUES (?, ?, ?)", .{ old, here.id, peer.id });
        try r.write("INSERT INTO preferences VALUES (?, ?)", .{ here.id, old });
        try r.write("INSERT INTO search_scope VALUES (?, ?, 'connected')", .{ old, here.id });
        const p = try r.resolve(here.id);
        p.close();
    }
    const r = try openWritable(here.arena, here.io, file, here, current);
    defer r.close();
    const moved = try Connections.load(here);
    try testing.expectEqual(1, moved.enabled.len);
    try testing.expectEqualStrings(peer.id, moved.enabled[0].project);
    try testing.expectEqual(.connected, try r.searchScope(here, null));
    const checkouts = try r.list();
    try testing.expectEqual(1, checkouts.len);
    try testing.expect(checkouts[0].available and checkouts[0].preferred.?);
    try r.write("INSERT INTO checkouts(id, stamp, path) VALUES (?, ?, ?)", .{ here.id, old, here.path });
    try testing.expectEqual(1, (try r.list()).len);
    try testing.expectEqual(0, (try r.worktrees(here)).len);
    try r.write("DELETE FROM preferences", .{});
    const p = try r.resolve(here.id);
    p.close();
}

pub fn read(p: Project) !?Registry {
    const path = p.checkout().database("lorebin", false) catch |err| if (err == error.FileNotFound or err == error.NotDir) return null else return err;
    var db: ?*sql.sqlite3 = null;
    errdefer _ = sql.sqlite3_close(db);
    if (!try sqlite.open(&db, path, .read_only)) {
        _ = Dir.cwd().statFile(p.io, path, .{ .follow_symlinks = false }) catch |err| {
            if (err != error.FileNotFound) return err;
            _ = sql.sqlite3_close(db);
            return null;
        };
        return error.AccessDenied;
    }
    const version = try sqlite.userVersion(db.?);
    if (version == 0 and !try sqlite.hasSchema(db.?)) {
        _ = sql.sqlite3_close(db);
        return null;
    }
    if (version != schema_version) return error.UnsupportedRegistryVersion;
    return .{ .arena = p.arena, .io = p.io, .db = db.?, .access = p.access };
}

pub fn forProject(p: Project) !Registry {
    if (p.readOnly()) return error.ReadOnly;
    const file = try p.checkout().database("lorebin", true);
    const r = try openWritable(p.arena, p.io, file, p, try stamp(p));
    if (p.access == null or !p.access.?.environment.contains("LOREBIN_ALLOW_WRITES")) {
        _ = r.prune(p, false) catch |err| {
            diagnostic(.plain, "Could not clean up removed worktrees ({t}). Run 'lorebin project --prune' to retry.", .{err});
        };
    }
    return r;
}

pub fn setSlug(r: Registry, id: Str, name: ?Str) !void {
    const slug = name orelse return r.write("DELETE FROM project_names WHERE id=?", .{id});
    if (!Record.validSlug(slug)) return error.InvalidInput;
    try sqlite.exec(r.db, "BEGIN IMMEDIATE");
    errdefer sqlite.exec(r.db, "ROLLBACK") catch {};
    const names = try r.slugs();
    if (names.owners.get(slug)) |owner| {
        if (owner == null or !mem.eql(u8, owner.?, id)) {
            diagnostic(.red, "Project slug '{s}' is already in use.", .{slug});
            return error.Ambiguous;
        }
    }
    try r.write("INSERT INTO project_names VALUES (?,?) ON CONFLICT(id) DO UPDATE SET slug=excluded.slug", .{ id, slug });
    try sqlite.exec(r.db, "COMMIT");
}

fn gone(io: Io, path: Str) bool {
    _ = Dir.cwd().statFile(io, path, .{ .follow_symlinks = false }) catch |err| return err == error.FileNotFound;
    return false;
}

pub const Removed = struct { id: Str, path: Str, drafts: i64 };

pub fn prune(r: Registry, primary: Project, preview: bool) ![]const Removed {
    if (!preview and primary.readOnly()) return error.ReadOnly;
    const owner = try primary.checkout().storageKey();
    if (!preview) {
        const exists = try sqlite.prepare(r.db, "SELECT 1 FROM worktrees WHERE primary_path=? LIMIT 1");
        defer _ = sql.sqlite3_finalize(exists);
        try sqlite.bind(exists, 1, primary.path);
        if (!try sqlite.step(exists)) return &.{};
    }
    const git = try Dir.path.join(r.arena, &.{ primary.path, ".git" });
    const stat = Dir.cwd().statFile(r.io, git, .{ .follow_symlinks = false }) catch return &.{};
    if (stat.kind != .directory) return &.{};
    if (!preview) try sqlite.exec(r.db, "BEGIN IMMEDIATE");
    errdefer if (!preview) sqlite.exec(r.db, "ROLLBACK") catch {};
    var removed: std.ArrayList(Removed) = .empty;
    const rows = try sqlite.prepare(r.db,
        \\SELECT c.stamp,c.path,w.admin FROM checkouts c JOIN worktrees w USING(stamp)
        \\WHERE c.id=? AND w.primary_path=? AND NOT EXISTS(SELECT 1 FROM preferences WHERE stamp=c.stamp)
        \\AND NOT EXISTS(SELECT 1 FROM suggestions WHERE checkout=c.stamp AND status='accepting')
        \\ORDER BY c.path
    );
    defer _ = sql.sqlite3_finalize(rows);
    try sqlite.bindAll(rows, .{ primary.id, primary.path });
    var stamps: std.ArrayList(Str) = .empty;
    while (try sqlite.step(rows)) {
        const path = try sqlite.copyColumn(r.arena, rows, 1);
        const admin = try sqlite.column(rows, 2);
        if (!gone(r.io, path) or !gone(r.io, admin)) continue;
        const stored = try sqlite.copyColumn(r.arena, rows, 0);
        const key = @import("Checkout.zig").owner(stored);
        if (mem.eql(u8, key, owner)) continue;
        const check = try sqlite.prepare(r.db,
            \\SELECT count(*) FROM state_drafts WHERE owner=?1
            \\HAVING NOT EXISTS (SELECT 1 FROM state_intent WHERE owner=?1)
            \\AND NOT EXISTS (SELECT 1 FROM state_settings WHERE owner=?1 AND key IN ('url','hosted'))
        );
        defer _ = sql.sqlite3_finalize(check);
        try sqlite.bind(check, 1, key);
        if (!try sqlite.step(check)) continue;
        try removed.append(r.arena, .{ .id = primary.id, .path = path, .drafts = sql.sqlite3_column_int64(check, 0) });
        try stamps.append(r.arena, stored);
    }
    if (!preview) {
        for (stamps.items) |stored| {
            const key = @import("Checkout.zig").owner(stored);
            try @import("../search/snapshot.zig").prune(primary.checkout(), key);
            try @import("State.zig").retire(r, key, owner);
            try r.write("DELETE FROM checkouts WHERE stamp=?", .{stored});
        }
        try sqlite.exec(r.db, "COMMIT");
    }
    return removed.items;
}

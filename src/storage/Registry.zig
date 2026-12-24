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
const State = @import("State.zig");
const TestProject = @import("../testing/TestProject.zig");
const Record = @import("../model/Record.zig");
const Suggestion = @import("Suggestion.zig");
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

const schema_version: c_int = 9;
const schema = std.fmt.comptimePrint(
    \\CREATE TABLE IF NOT EXISTS checkouts (
    \\  id TEXT, stamp TEXT PRIMARY KEY, path TEXT
    \\);
    \\CREATE INDEX IF NOT EXISTS checkouts_id ON checkouts(id);
    \\CREATE INDEX IF NOT EXISTS checkouts_path ON checkouts(path);
    \\CREATE TABLE IF NOT EXISTS preferences (
    \\  id TEXT PRIMARY KEY, stamp TEXT REFERENCES checkouts ON DELETE CASCADE
    \\);
    \\CREATE INDEX IF NOT EXISTS preferences_stamp ON preferences(stamp);
    \\CREATE TABLE IF NOT EXISTS connections (
    \\  stamp TEXT REFERENCES checkouts ON DELETE CASCADE, source TEXT, target TEXT,
    \\  PRIMARY KEY (stamp, source, target)
    \\);
    \\CREATE TABLE IF NOT EXISTS search_scope (
    \\  stamp TEXT REFERENCES checkouts ON DELETE CASCADE, id TEXT, scope TEXT NOT NULL,
    \\  PRIMARY KEY (stamp, id)
    \\);
    \\CREATE TABLE IF NOT EXISTS suggestions (
    \\  id TEXT PRIMARY KEY, sender TEXT NOT NULL, recipient TEXT NOT NULL, source TEXT,
    \\  kind TEXT NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL, fingerprint TEXT NOT NULL,
    \\  status TEXT NOT NULL DEFAULT 'pending', reason TEXT, record_id TEXT, checkout TEXT,
    \\  properties TEXT NOT NULL DEFAULT '', merge_revision TEXT,
    \\  sender_name TEXT, source_is_origin INTEGER NOT NULL DEFAULT 0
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
    const data = env.get("XDG_DATA_HOME") orelse "";
    const base = if (Dir.path.isAbsolute(data)) data else if (builtin.os.tag == .windows)
        env.get("LOCALAPPDATA") orelse return error.MissingHome
    else
        try Dir.path.join(arena, &.{ env.get("HOME") orelse return error.MissingHome, ".local/share" });
    if (!Dir.path.isAbsolute(base)) return error.MissingHome;
    const path = try Dir.path.join(arena, &.{ base, "lorebin" });
    const key = if (current) |p| if (p.id != null) try stamp(p) else null else null;
    const dir = try Dir.cwd().createDirPathOpen(init.io, path, .{});
    defer dir.close(init.io);
    var buffer: [Dir.max_path_bytes]u8 = undefined;
    const file = try arena.printSentinel("{s}/registry.sqlite", .{buffer[0..try dir.realPath(init.io, &buffer)]}, 0);

    var ro: ?*sql.sqlite3 = null;
    errdefer _ = sql.sqlite3_close(ro);
    if (!writable) {
        if (try sqlite.open(&ro, file, .read_only) and try sqlite.userVersion(ro.?) == schema_version) {
            if (key == null or blk: {
                const stmt = try sqlite.prepare(ro.?, "SELECT 1 FROM checkouts WHERE stamp = ? AND id = ? AND path = ?");
                defer _ = sql.sqlite3_finalize(stmt);
                try sqlite.bindAll(stmt, .{ key.?, current.?.id.?, current.?.path });
                break :blk try sqlite.step(stmt);
            }) return .{ .arena = arena, .io = init.io, .db = ro.? };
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

fn importedKind(name: Str) !Record.Kind {
    const Kind = enum { work, observation, finding, constraint, decision };
    return switch (std.meta.stringToEnum(Kind, name) orelse return error.UnsupportedRegistryVersion) {
        .work => .task,
        .observation => .note,
        .finding, .constraint => .fact,
        .decision => .rule,
    };
}

fn importedProperties(arena: mem.Allocator, text: Str) !Str {
    if (text.len == 0) return text;
    var lines = mem.splitScalar(u8, text, '\n');
    var data: std.json.ObjectMap = .empty;
    var out = std.Io.Writer.Allocating.init(arena);
    while (lines.next()) |line| {
        if (mem.startsWith(u8, line, "- METRIC: ")) {
            const pair = try Record.model.Condition.parse(line["- METRIC: ".len..]);
            const number = try std.fmt.parseFloat(f64, pair.value);
            if (!std.math.isFinite(number) or data.contains(pair.name)) return error.InvalidInput;
            const value: std.json.Value = if (std.fmt.parseInt(i64, pair.value, 10)) |int| .{ .integer = int } else |_| .{ .float = number };
            try data.putNoClobber(arena, pair.name, value);
        } else if (mem.startsWith(u8, line, "- VALUE: ")) {
            if (data.contains("value")) return error.InvalidInput;
            try data.putNoClobber(arena, "value", .{ .string = line["- VALUE: ".len..] });
        } else if (mem.startsWith(u8, line, "- WHEN: ")) {
            try out.writer.print("- CONTEXT: {s}\n", .{line["- WHEN: ".len..]});
        } else {
            try out.writer.writeAll(line);
            if (lines.index != null) try out.writer.writeByte('\n');
        }
    }
    if (data.count() != 0) {
        const json = try std.json.Stringify.valueAlloc(arena, std.json.Value{ .object = data }, .{});
        try out.writer.print("- DATA: {s}\n", .{json});
    }
    return out.written();
}

fn initialize(r: Registry, version: c_int) !void {
    switch (version) {
        0 => if (try sqlite.hasSchema(r.db)) return error.UnsupportedRegistryVersion,
        8 => {
            try r.upgradeSenderColumns();
            const rows = try sqlite.prepare(r.db, "SELECT id, sender, recipient, source, kind, title, body, properties FROM suggestions ORDER BY rowid");
            defer _ = sql.sqlite3_finalize(rows);
            const update = try sqlite.prepare(r.db, "UPDATE suggestions SET kind = ?, properties = ?, fingerprint = ? WHERE id = ?");
            defer _ = sql.sqlite3_finalize(update);
            var memory = std.heap.ArenaAllocator.init(std.heap.page_allocator);
            defer memory.deinit();
            while (try sqlite.step(rows)) {
                defer _ = memory.reset(.retain_capacity);
                const item = Suggestion{
                    .id = try sqlite.column(rows, 0),
                    .state = .{ .sender = try sqlite.column(rows, 1), .recipient = try sqlite.column(rows, 2) },
                    .source = try sqlite.optionalColumn(rows, 3),
                    .type = try importedKind(try sqlite.column(rows, 4)),
                    .title = try sqlite.column(rows, 5),
                    .body = try sqlite.column(rows, 6),
                    .properties = try importedProperties(memory.allocator(), try sqlite.column(rows, 7)),
                };
                try sqlite.run(update, .{ @tagName(item.type), item.properties, try item.digest(memory.allocator()), item.id });
            }
        },
        else => return error.UnsupportedRegistryVersion,
    }
    try sqlite.exec(r.db, schema);
}

fn openWritable(arena: mem.Allocator, io: Io, file: [:0]const u8, current: ?Project, key: ?Str) !Registry {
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
    if (try sqlite.userVersion(db.?) != schema_version or key != null) {
        try sqlite.exec(db.?, "BEGIN IMMEDIATE;");
        const ver = try sqlite.userVersion(db.?);
        if (ver != schema_version) try r.initialize(ver);
        if (key) |k| try r.write(register_sql, .{ current.?.id.?, k, current.?.path });
        try sqlite.exec(db.?, "COMMIT;");
    }
    return r;
}

pub fn close(r: Registry) void {
    _ = sql.sqlite3_close(r.db);
}

fn senderNameColumn(r: Registry) !?Str {
    const stmt = try sqlite.prepare(r.db, "SELECT name FROM pragma_table_info('suggestions') WHERE name IN ('sender_name','sender_slug') ORDER BY name LIMIT 1");
    defer _ = sql.sqlite3_finalize(stmt);
    if (!try sqlite.step(stmt)) return null;
    return if (mem.eql(u8, try sqlite.column(stmt, 0), "sender_name")) "sender_name" else "sender_slug";
}

fn upgradeSenderColumns(r: Registry) !void {
    if (try r.senderNameColumn()) |column| {
        if (mem.eql(u8, column, "sender_slug")) try sqlite.exec(r.db, "ALTER TABLE suggestions RENAME COLUMN sender_slug TO sender_name");
        return;
    }
    try sqlite.exec(r.db,
        \\ALTER TABLE suggestions ADD COLUMN sender_name TEXT;
        \\ALTER TABLE suggestions ADD COLUMN source_is_origin INTEGER NOT NULL DEFAULT 0;
    );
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
    switch (builtin.os.tag) {
        .macos => {
            var st: std.c.Stat = undefined;
            if (std.c.fstat(p.meta.handle, &st) != 0) return error.StatFailed;
            return p.arena.print("{d}:{d}:{d}:{d}", .{ st.dev, st.ino, st.birthtimespec.sec, st.birthtimespec.nsec });
        },
        .linux => {
            const linux = std.os.linux;
            var st: linux.Statx = undefined;
            if (linux.statx(p.meta.handle, "", linux.AT.EMPTY_PATH, .{ .INO = true, .BTIME = true }, &st) != 0) return error.StatFailed;
            if (!st.mask.BTIME) return p.arena.print("{d}:{d}:{d}:{d}", .{ st.dev_major, st.dev_minor, st.ino, (try p.root.stat(p.io)).inode });
            return p.arena.print("{d}:{d}:{d}:{d}:{d}", .{ st.dev_major, st.dev_minor, st.ino, st.btime.sec, st.btime.nsec });
        },
        else => return p.arena.print("{s}:{d}:{d}", .{ Dir.path.diskDesignator(p.path), (try p.root.stat(p.io)).inode, (try p.meta.stat(p.io)).inode }),
    }
}

const register_sql =
    \\INSERT INTO checkouts(id, stamp, path) VALUES (?, ?, ?)
    \\ON CONFLICT(stamp) DO UPDATE SET id = excluded.id, path = excluded.path
    \\WHERE id != excluded.id OR path != excluded.path
;

fn warnRegistration(project: Project, err: anyerror) void {
    switch (err) {
        error.PermissionDenied, error.AccessDenied, error.ReadOnlyFileSystem => {},
        else => diagnostic(.yellow, "Could not register {s}: {t}", .{ project.path, err }),
    }
}

pub fn openLocal(init: std.process.Init, project: Project) ?Registry {
    if (project.id == null) return null;
    return open(init, project, false, project.access) catch |err| {
        warnRegistration(project, err);
        return null;
    };
}

pub const References = struct {
    init: std.process.Init,
    local: Project,
    registry: ?Registry,
    tried: bool = false,

    fn getRegistry(refs: *References) !Registry {
        if (!refs.tried and refs.registry == null and refs.local.id == null) {
            refs.tried = true;
            refs.registry = open(refs.init, null, false, refs.local.access) catch |err| {
                if (err == error.OutOfMemory) return err;
                diagnostic(.yellow, "Could not open the project registry: {t}", .{err});
                return error.ProjectUnavailable;
            };
        }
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
        const here = mem.eql(u8, refs.local.id orelse "", project_id);
        const project = if (here) refs.local else try refs.external(project_id);
        defer if (!here) project.close();
        const id = try project.resolve(target.ref);
        return refs.local.arena.print("{s}/{s}", .{ project_id, id });
    }
};

pub fn prefer(r: Registry, p: Project) !void {
    try r.write("INSERT OR REPLACE INTO preferences VALUES (?, ?)", .{ p.id.?, try stamp(p) });
}

pub fn setConnection(r: Registry, p: Project, target: Str, enabled: bool) !void {
    const statement = if (enabled)
        "INSERT OR IGNORE INTO connections VALUES (?, ?, ?)"
    else
        "DELETE FROM connections WHERE stamp = ? AND source = ? AND target = ?";
    try r.write(statement, .{ try stamp(p), p.id.?, target });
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
    try sqlite.bindAll(stmt, .{ try stamp(p), p.id.? });
    if (update) |value| try sqlite.bind(stmt, 3, @tagName(value));
    if (!try sqlite.step(stmt)) return update orelse .local;
    return std.meta.stringToEnum(Scope, try sqlite.column(stmt, 0)) orelse error.CorruptIndex;
}

pub fn projectIds(r: Registry, source: ?Project) ![]const Str {
    const stmt = try sqlite.prepare(r.db, if (source != null)
        "SELECT target FROM connections WHERE stamp = ? AND source = ? ORDER BY target"
    else
        "SELECT DISTINCT id FROM locations ORDER BY id");
    defer _ = sql.sqlite3_finalize(stmt);
    if (source) |p| try sqlite.bindAll(stmt, .{ try stamp(p), p.id.? });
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
    const stmt = try sqlite.prepare(r.db, "SELECT path, stamp FROM checkouts WHERE id = ? AND stamp != ? ORDER BY path, stamp");
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ project.id.?, try stamp(project) });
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
    if (mem.eql(u8, p.id orelse "", id) and mem.eql(u8, try stamp(p), key)) return p;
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
                terminal.diagnosticCandidate(names.forCheckout(entry.id, entry.path) orelse entry.id, entry.path);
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
    const stmt = try sqlite.prepare(r.db, "SELECT id, path FROM checkouts ORDER BY path, id");
    defer _ = sql.sqlite3_finalize(stmt);
    while (try sqlite.step(stmt)) {
        const id = try sqlite.copyColumn(r.arena, stmt, 0);
        const path = try sqlite.copyColumn(r.arena, stmt, 1);
        const name = try Slugs.checkoutName(r.arena, path) orelse continue;
        try names.claim(r.arena, name, id);
        try names.entries.append(r.arena, .{ .id = id, .path = path, .short = name });
    }
    for (names.entries.items) |entry| {
        try names.paths.put(r.arena, entry.path, entry.short);
        if (names.owners.get(entry.short).? != null) continue;
        const parent = Dir.path.dirname(entry.path) orelse continue;
        const prefix = try Slugs.normalize(r.arena, Dir.path.basename(parent));
        if (prefix.len == 0) continue;
        const name = try r.arena.print("{s}-{s}", .{ prefix, entry.short });
        if (Record.validSlug(name)) try names.paths.put(r.arena, entry.path, name);
    }
    for (names.entries.items) |entry| try names.claim(r.arena, names.paths.get(entry.path).?, entry.id);
    return names;
}

pub fn projectId(r: Registry, name: Str) !Str {
    if (Project.isProjectId(name)) return name;
    return (try r.slugs()).resolve(name);
}

pub fn resolve(r: Registry, id: Str) !Project {
    return r.resolveMode(id, true);
}

pub fn location(r: Registry, id: Str) !Str {
    const p = r.resolveMode(id, false) catch |err| switch (err) {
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
            if (report) diagnostic(.yellow, "Preferred checkout unavailable: {s}", .{path});
            return error.ProjectUnavailable;
        }
        const p = candidate orelse continue;
        if (selected) |first| {
            p.close();
            if (!report) return error.Ambiguous;
            if (!ambiguous) {
                diagnostic(.red, "Ambiguous project {s}. Use 'lorebin project --prefer DIR'.", .{id});
                diagnostic(.bold, "{s}", .{first.path});
            }
            diagnostic(.bold, "{s}", .{p.path});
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
        try found.append(r.arena, .{
            .id = id,
            .path = path,
            .available = project != null,
            .preferred = sql.sqlite3_column_int(stmt, 3) != 0,
        });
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
                else => diagnostic(.yellow, "Skipping {s}: {t}", .{ entry.path, err }),
            };
            continue;
        }
        const dir = try entry.dir.realPathFileAlloc(r.io, ".", r.arena);
        const p = Project.openWith(r.arena, r.io, dir, false, r.access) catch |err| switch (err) {
            error.OutOfMemory => return err,
            else => {
                if (err != error.InvalidRecord) diagnostic(.yellow, "Skipping {s}: {t}", .{ dir, err });
                continue;
            },
        };
        defer p.close();
        const id = p.id orelse continue;
        try entries.append(r.arena, .{ .id = id, .key = try stamp(p), .path = dir });
    }
    mem.sort(Discovered, entries.items, {}, Discovered.before);
    const found = try r.arena.alloc(Checkout, entries.items.len);
    if (entries.items.len == 0) return found;
    try sqlite.exec(r.db, "BEGIN IMMEDIATE;");
    errdefer sqlite.exec(r.db, "ROLLBACK;") catch {};
    const stmt = try sqlite.prepare(r.db, register_sql);
    defer _ = sql.sqlite3_finalize(stmt);
    for (entries.items, found) |e, *out| {
        try sqlite.run(stmt, .{ e.id, e.key, e.path });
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
    try testing.expectError(error.UnsupportedRegistryVersion, r.initialize(5));
    try sqlite.exec(db.?, "CREATE TABLE unrelated(id TEXT)");
    try testing.expectError(error.UnsupportedRegistryVersion, r.initialize(0));
}

fn acceptForTest(r: Registry, p: Project, id: Str, options: Suggestion.Acceptance) !Suggestion {
    const state = try State.open(p);
    defer state.close();
    return Suggestion.accept(r, state, id, options);
}

fn setTestAcceptance(p: Project, mode: State.Acceptance) !void {
    const state = try State.open(p);
    defer state.close();
    try state.set("acceptance", @tagName(mode));
}

fn interruptBeforeWrite(r: Registry, p: Project, id: Str, target: ?Suggestion.Target) !void {
    const state = try State.open(p);
    defer state.close();
    try r.write("ATTACH DATABASE ? AS project_state", .{mem.span(sql.sqlite3_db_filename(state.db, "main"))});
    try sqlite.exec(r.db,
        \\CREATE TEMP TRIGGER stop_before_write AFTER UPDATE OF status ON suggestions WHEN new.status = 'accepting'
        \\BEGIN INSERT OR REPLACE INTO settings VALUES ('acceptance','disabled'); END;
        \\CREATE TRIGGER stop_cleanup BEFORE UPDATE OF status ON suggestions
        \\WHEN old.merge_revision IS NOT NULL AND new.status = 'pending'
        \\BEGIN SELECT RAISE(ABORT, 'interrupted before releasing the reservation'); END;
    );
    try std.testing.expectError(error.AcceptanceDisabled, Suggestion.accept(r, state, id, .{ .into = target }));
    try sqlite.exec(r.db, "DROP TRIGGER stop_before_write; DROP TRIGGER stop_cleanup; DETACH DATABASE project_state");
    try state.set("acceptance", "manual");
}

fn interruptAfterWrite(r: Registry, p: Project, id: Str, target: ?Suggestion.Target) !void {
    try sqlite.exec(r.db,
        \\CREATE TRIGGER stop_after_write BEFORE INSERT ON suggestion_events WHEN new.event = 'accepted'
        \\BEGIN SELECT RAISE(ABORT, 'failed acknowledgement'); END;
    );
    try std.testing.expectError(error.IndexFailed, acceptForTest(r, p, id, .{ .into = target }));
    try sqlite.exec(r.db, "DROP TRIGGER stop_after_write");
}

test "a pending suggestion survives the registry upgrade and interrupted acceptance" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const io = p.io;
    const arena = p.arena;
    const file = try arena.printSentinel("{s}/registry.sqlite", .{p.path}, 0);
    const id = "s-000000000001";
    {
        const old = try openWritable(arena, io, file, p, try stamp(p));
        defer old.close();
        try sqlite.exec(old.db, "PRAGMA user_version = 8");
        try old.write(
            \\INSERT INTO suggestions(id, sender, recipient, source, kind, title, body, fingerprint)
            \\VALUES (?, 'p-00000000024f8d3w', ?, '000000000003', 'work', 'Check build', 'Test it.', 'test')
        , .{ id, p.id.? });
        try sqlite.exec(old.db,
            \\INSERT INTO suggestion_events(suggestion, project, event, timestamp) SELECT id, sender, 'submitted', NULL FROM suggestions;
            \\INSERT INTO suggestion_events(suggestion, project, event, timestamp, section, body) SELECT id, recipient, 'review', NULL, 'Notes', 'Private' FROM suggestions;
            \\INSERT INTO suggestion_events(suggestion, project, event, timestamp, section, body) SELECT id, sender, 'follow_up', NULL, 'Evidence', 'Reproduced' FROM suggestions;
        );
    }
    const r = try openWritable(arena, io, file, p, try stamp(p));
    defer r.close();
    const pending = try Suggestion.get(r, p.id.?, .inbox, id);
    try testing.expectEqual(Suggestion.Counts{ .inbox = 1, .outbox = 0 }, try Suggestion.counts(r, p.id.?));
    try testing.expectEqual(Suggestion.Counts{ .inbox = 0, .outbox = 1 }, try Suggestion.counts(r, pending.state.sender));
    try testing.expectEqual(.task, pending.type);
    const digest = try sqlite.prepare(r.db, "SELECT fingerprint FROM suggestions");
    defer _ = sql.sqlite3_finalize(digest);
    try testing.expect(try sqlite.step(digest));
    try testing.expectEqualStrings(try pending.digest(arena), try sqlite.column(digest, 0));
    try testing.expect(!try sqlite.step(digest));
    try testing.expectEqualStrings("000000000003", pending.source.?);
    try testing.expectEqualStrings("", pending.properties);
    try testing.expectEqualStrings("Test it.", pending.body.?);
    const sent = try pending.history(r, pending.state.sender);
    try testing.expectEqual(2, sent.len);
    try testing.expectEqualStrings("Reproduced", sent[1].text.?);
    try r.interruptBeforeWrite(p, id, null);
    const reserved = try Suggestion.get(r, p.id.?, .inbox, id);
    const record = reserved.state.record_id.?;
    try testing.expect(reserved.state.status == .accepting and !try p.hasRecord(record));
    try testing.expectEqual(Suggestion.Counts{ .inbox = 1, .outbox = 0 }, try Suggestion.counts(r, p.id.?));
    const matches = try @import("../search/Index.zig").similar(p, r, .{ .title = "Check build" });
    try testing.expectEqual(1, matches.len);
    try testing.expectEqualStrings(id, matches[0].id);
    try testing.expectEqual(.accepting, matches[0].suggestion.?.state.status);
    try testing.expectError(error.NotPending, Suggestion.finish(r, p, id, .inbox, null));
    _ = try p.publish(r, record, "# Unrelated\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n");
    try testing.expectError(error.SuggestionConflict, acceptForTest(r, p, id, .{}));
    try testing.expectEqualStrings("Unrelated", (try p.read(record)).summary.title);
    try p.records.?.deleteTree(io, record);

    try r.interruptAfterWrite(p, id, null);
    try testing.expectEqual(.accepting, (try Suggestion.get(r, p.id.?, .inbox, id)).state.status);
    try testing.expect((try p.read(record)).taskHasStatus("OPEN"));
    const edited = try p.update(r, record, null, &.{.{ .append = .{ .section = "Progress", .text = "Reviewed." } }});
    try setTestAcceptance(p, .disabled);
    const accepted = try acceptForTest(r, p, id, .{});
    try testing.expectEqual(.accepted, accepted.state.status);
    try testing.expectEqual(0, (try Suggestion.counts(r, p.id.?)).inbox);
    try testing.expectEqualStrings(record, accepted.state.record_id.?);
    try testing.expectEqualStrings(edited.revision, (try p.read(record)).summary.revision);
    try testing.expectEqual(1, (try p.ids()).len);
    var stale = p;
    stale.records = null;
    try testing.expectEqualStrings(record, (try acceptForTest(r, stale, id, .{})).state.record_id.?);
    const events = try accepted.history(r, p.id.?);
    try testing.expectEqual(4, events.len);
    try testing.expectEqualStrings("Private", events[1].text.?);
    try testing.expect(events[2].timestamp == null and events[3].timestamp != null);
    try testing.expectEqual(.accepted, events[3].event);
    try testing.expectEqualStrings(edited.revision, events[3].revision.?);
}

fn openTestInbox(p: Project) !Registry {
    const path = try p.arena.printSentinel("{s}/registry.sqlite", .{p.path}, 0);
    return openWritable(p.arena, p.io, path, p, try stamp(p));
}

fn sendTestSuggestion(r: Registry, p: Project, source: ?Str, properties: Str) !Suggestion {
    return Suggestion.send(r, p, .{
        .id = try Project.newSuggestionId(p.arena, p.io),
        .state = .{ .sender = p.id.?, .recipient = p.id.? },
        .source = source,
        .type = .task,
        .title = "Check cache",
        .properties = properties,
        .body = "Inspect expiry.",
    }, false);
}

test "automatic acceptance rejects a suggestion edited after the policy check" {
    var tmp: TestProject = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const r = try openTestInbox(p);
    defer r.close();
    const suggested = try r.sendTestSuggestion(p, null, "");
    const reviewed = (try Suggestion.list(r, p.id.?, .{ .box = .inbox, .include_body = true }))[0];
    _ = try suggested.edit(r, p, .{ .title = suggested.title, .body = "Inspect the new cache." }, &.{});
    try std.testing.expectError(error.StaleSuggestion, acceptForTest(r, p, suggested.id, .{ .reviewed = reviewed.content() }));
    try std.testing.expectEqual(.pending, (try Suggestion.get(r, p.id.?, .inbox, suggested.id)).state.status);
}

test "a version 8 inbox stays readable and keeps the original reference across interrupted acceptance" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const r = try openTestInbox(p);
    defer r.close();
    const source = try p.createRecord(r, "Private source", .fact, "");
    const item = try r.sendTestSuggestion(p, source.id, "");
    try sqlite.exec(r.db,
        \\ALTER TABLE suggestions DROP COLUMN sender_name;
        \\ALTER TABLE suggestions DROP COLUMN source_is_origin;
    );
    try r.upgradeSenderColumns();
    const old = try Suggestion.get(r, p.id.?, .inbox, item.id);
    try testing.expect(old.sender_name == null);
    try testing.expectEqualStrings(source.id, old.source.?);
    try p.records.?.rename(source.id, p.meta, "offline", p.io);
    try r.interruptBeforeWrite(p, item.id, null);
    try testing.expectEqualStrings("sender_name", (try r.senderNameColumn()).?);
    try p.meta.rename("offline", p.records.?, source.id, p.io);
    const accepted = try acceptForTest(r, p, item.id, .{});
    const record = try p.read(accepted.state.record_id.?);
    try testing.expectEqual(1, record.links.len);
    try testing.expectEqual(Record.LinkField.ORIGIN, record.links[0].kind);
    try testing.expectEqualStrings(try p.arena.print("{s}/{s}", .{ p.id.?, source.id }), record.links[0].target);
    try testing.expectEqualStrings(source.id, accepted.source.?);
}

test "a retry needs local links only while the reserved record is missing" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const io = p.io;
    const arena = p.arena;
    const r = try openTestInbox(p);
    defer r.close();
    const source = try p.createRecord(r, "Evidence", .fact, "");
    const dependency = try p.createRecord(r, "Restore the cache", .task, "");
    const citation = try arena.print("{s}/{s}", .{ p.id.?, source.id });
    const properties = try arena.print("- DEPENDS-ON: {s}\n", .{dependency.id});
    const item = try r.sendTestSuggestion(p, citation, properties);
    try r.interruptBeforeWrite(p, item.id, null);
    const reserved = (try Suggestion.get(r, p.id.?, .inbox, item.id)).state.record_id.?;
    try p.records.?.rename(source.id, p.meta, "offline", io);
    try testing.expectError(error.MissingRecord, acceptForTest(r, p, item.id, .{}));
    try testing.expect(!try p.hasRecord(reserved));
    const waiting = try Suggestion.get(r, p.id.?, .inbox, item.id);
    try testing.expectEqual(.accepting, waiting.state.status);
    try testing.expectEqualStrings(reserved, waiting.state.record_id.?);

    try p.meta.rename("offline", p.records.?, source.id, io);
    try p.records.?.rename(dependency.id, p.meta, "offline", io);
    try testing.expectError(error.MissingRecord, acceptForTest(r, p, item.id, .{}));
    try testing.expect(!try p.hasRecord(reserved));
    try p.meta.rename("offline", p.records.?, dependency.id, io);
    try r.interruptAfterWrite(p, item.id, null);
    const saved = try p.read(reserved);
    try p.records.?.rename(source.id, p.meta, "offline", io);
    try setTestAcceptance(p, .disabled);
    const accepted = try acceptForTest(r, p, item.id, .{});
    try testing.expectEqualStrings(reserved, accepted.state.record_id.?);
    try testing.expectEqualStrings(saved.text, (try p.read(reserved)).text);
    const events = try accepted.history(r, p.id.?);
    try testing.expectEqual(2, events.len);
    try testing.expectEqual(.accepted, events[1].event);
}

test "a reserved merge still requires the reviewed target and local source" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const io = p.io;
    const arena = p.arena;
    const r = try openTestInbox(p);
    defer r.close();
    const source = try p.createRecord(r, "Evidence", .fact, "");
    const target = try p.createRecord(r, "Cache", .task, "");
    const item = try r.sendTestSuggestion(p, source.id, "");
    const original = try p.read(target.id);
    const plan = try item.preview(r, p, original);
    try r.interruptBeforeWrite(p, item.id, .{ .id = target.id, .revision = plan.revision });
    const edited = try p.update(r, target.id, null, &.{.{ .title = "Later edit" }});
    try testing.expectError(error.StaleReservation, acceptForTest(r, p, item.id, .{}));
    try testing.expectEqualStrings(edited.revision, (try p.read(target.id)).summary.revision);
    const waiting = try Suggestion.get(r, p.id.?, .inbox, item.id);
    try testing.expectEqual(.accepting, waiting.state.status);
    try testing.expectEqualStrings(target.id, waiting.state.record_id.?);

    try p.root.writeFile(io, .{ .sub_path = original.summary.path, .data = original.text });
    try p.records.?.rename(source.id, p.meta, "offline", io);
    try testing.expectError(error.MissingRecord, acceptForTest(r, p, item.id, .{}));
    try testing.expectEqualStrings(original.text, (try p.read(target.id)).text);
    try p.meta.rename("offline", p.records.?, source.id, io);
    _ = try acceptForTest(r, p, item.id, .{});
    const accepted = try acceptForTest(r, p, item.id, .{});
    try testing.expectEqualStrings(target.id, accepted.state.record_id.?);
    const merged = try p.read(target.id);
    const stamped = try original.edited(arena, .{ .field = .{ .key = "UPDATED", .value = merged.summary.updated } });
    try testing.expectEqual(2, merged.actions.len);
    const event = merged.actions[1];
    try testing.expectEqualStrings(item.id, event.get("suggestion").?);
    try testing.expectEqualStrings(source.id, event.source.?.record_id.?);
    try testing.expect(event.matches(try merged.contentRevision(arena)));
    const with_creation = try (try Record.parse(arena, target.id, stamped, null)).ensureCreation(arena);
    const expected = try with_creation.withAction(arena, event);
    try testing.expectEqualStrings(try mem.concat(arena, u8, &.{ expected.text, plan.text }), merged.text);
    const events = try accepted.history(r, p.id.?);
    try testing.expectEqual(2, events.len);
    try testing.expectEqual(.accepted, events[1].event);
}

test "a claim blocks a reserved merge only while the target still needs a write" {
    const api = @import("../Queue.zig");
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const r = try openTestInbox(p);
    defer r.close();
    const item = try r.sendTestSuggestion(p, null, "");
    const target = try p.createRecord(r, "Cache", .task, "");
    const plan = try item.preview(r, p, try p.read(target.id));
    const worker = api.Principal{ .name = "worker" };

    try r.interruptBeforeWrite(p, item.id, .{ .id = target.id, .revision = plan.revision });
    {
        const state = try State.open(p);
        defer state.close();
        const claim = try api.perform(state, r, worker, .{ .op = .claim, .id = target.id });
        try testing.expectError(error.AlreadyClaimed, Suggestion.accept(r, state, item.id, .{}));
        try testing.expectEqualStrings(target.revision, (try p.read(target.id)).summary.revision);
        try testing.expectEqual(.accepting, (try Suggestion.get(r, p.id.?, .inbox, item.id)).state.status);
        _ = try api.perform(state, r, worker, .{ .op = .release, .id = claim.id });
    }

    try r.interruptAfterWrite(p, item.id, null);
    const state = try State.open(p);
    defer state.close();
    const claim = try api.perform(state, r, worker, .{ .op = .claim, .id = target.id });
    const accepted = try Suggestion.accept(r, state, item.id, .{});
    try testing.expectEqual(.accepted, accepted.state.status);
    try testing.expectEqualStrings(target.id, accepted.state.record_id.?);
    _ = try api.perform(state, r, worker, .{ .op = .finish, .id = claim.id });
}

test "a merge retry acknowledges the existing addition without replacing later edits" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const arena = p.arena;
    const r = try openTestInbox(p);
    defer r.close();
    const item = try r.sendTestSuggestion(p, null, "");
    const example = try arena.print("\n## Example\n\n```markdown\n## Suggestion {s}\n", .{item.id});
    const target = try p.createRecord(r, "Cache", .fact, example);
    try testing.expectError(error.InvalidRecord, item.preview(r, p, try p.read(target.id)));
    _ = try p.update(r, target.id, null, &.{.{ .append = .{ .section = "Example", .text = "```" } }});
    const plan = try item.preview(r, p, try p.read(target.id));
    try r.interruptAfterWrite(p, item.id, .{ .id = target.id, .revision = plan.revision });
    try testing.expectEqual(.accepting, (try Suggestion.get(r, p.id.?, .inbox, item.id)).state.status);
    try testing.expect(mem.endsWith(u8, (try p.read(target.id)).text, plan.text));
    const edited = try p.update(r, target.id, null, &.{.{ .append = .{ .section = "Findings", .text = "Verified." } }});
    try setTestAcceptance(p, .disabled);
    const accepted = try acceptForTest(r, p, item.id, .{});
    try testing.expectEqualStrings(edited.revision, (try p.read(target.id)).summary.revision);
    const events = try accepted.history(r, p.id.?);
    try testing.expectEqual(2, events.len);
    try testing.expectEqualStrings(target.id, events[1].record_id.?);
}

test "short IDs distinguish all records and suggestions including hidden items and slugs" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const arena = p.arena;
    const r = try openTestInbox(p);
    defer r.close();
    _ = try p.publish(r, "abcd01234567", try Record.render(arena, p.io, "Visible", .fact, ""));
    _ = try p.publish(r, "abcd01234568", "# Hidden\n\n- TYPE: task\n- STATUS: CLOSED\n- CREATED: 2026-12-01T00:00:00.000Z\n");
    _ = try p.publish(r, "abcdn1234567", try Record.render(arena, p.io, "Third", .fact, "- SLUG: abcdn\n"));
    const suggestion: Suggestion = .{
        .id = "s-1234abcdefgh",
        .source = null,
        .state = .{ .sender = p.id.?, .recipient = p.id.? },
        .type = .fact,
        .title = "First",
        .body = "",
    };
    const first = try Suggestion.send(r, p, suggestion, false);
    var second = suggestion;
    second.title = "Second";
    second.id = "s-1234bcdefghj";
    _ = try Suggestion.send(r, p, second, false);
    _ = try Suggestion.finish(r, p, second.id, .inbox, null);
    try testing.expectEqual(Suggestion.Counts{ .inbox = 1, .outbox = 0 }, try Suggestion.counts(r, p.id.?));
    const ShortIds = @import("ShortIds.zig");
    const ids = try ShortIds.load(p, r, null);
    try testing.expectEqualStrings("abcd01234567", ids.shorten("abcd01234567"));
    try testing.expectEqualStrings("k7mx", ids.shorten("k7mx4p9q2v8d"));
    try testing.expectEqualStrings("abcdn1", ids.shorten("abcdn1234567"));
    try testing.expectEqualStrings("s-1234a", ids.shorten(first.id));
    const visible = [_]Str{ "abcd01234567", "k7mx4p9q2v8d", "abcdn1234567", first.id };
    const selected = try ShortIds.load(p, r, &visible);
    for (visible) |id| try testing.expectEqualStrings(ids.shorten(id), selected.shorten(id));
    try testing.expectEqualStrings(first.id, (try Suggestion.get(r, p.id.?, null, ids.shorten(first.id))).id);
    try testing.expectEqualStrings("abcdn1234567", try p.resolve("abcdn1"));
    second.title = "Retry";
    const retry = try Suggestion.send(r, p, second, false);
    try testing.expect(Project.isSuggestionId(retry.id) and !mem.eql(u8, retry.id, second.id));
}

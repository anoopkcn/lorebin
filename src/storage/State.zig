const State = @This();
const Mutation = @import("../engine/Command.zig").Mutation;
const std = @import("std");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Project = @import("Project.zig");
const Record = @import("../model/Record.zig");
const Workflow = @import("../model/Workflow.zig");
const Role = @import("../engine/Eligibility.zig").Role;
const Str = []const u8;
const Io = std.Io;
const eq = sqlite.eq;

project: Project,
db: *sql.sqlite3,
dir: Io.Dir,
lock: ?Io.File,

const schema =
    \\CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY,value TEXT NOT NULL);
    \\CREATE TABLE IF NOT EXISTS claims(id TEXT PRIMARY KEY,task TEXT NOT NULL,actor TEXT NOT NULL,number INTEGER NOT NULL,expiry INTEGER NOT NULL,status TEXT NOT NULL,revision TEXT NOT NULL,UNIQUE(task,number));
    \\CREATE UNIQUE INDEX IF NOT EXISTS running ON claims(task) WHERE status='active';
    \\CREATE VIEW IF NOT EXISTS attempts AS SELECT * FROM claims;
    \\CREATE TABLE IF NOT EXISTS releases(id TEXT PRIMARY KEY,reason TEXT);
    \\CREATE TABLE IF NOT EXISTS retired(actor TEXT,key TEXT,PRIMARY KEY(actor,key));
    \\CREATE TABLE IF NOT EXISTS reports(id TEXT PRIMARY KEY,claim TEXT NOT NULL,revision TEXT NOT NULL,passed INTEGER NOT NULL);
    \\CREATE TABLE IF NOT EXISTS receipts(actor TEXT,key TEXT,request TEXT,response TEXT,PRIMARY KEY(actor,key));
    \\CREATE TABLE IF NOT EXISTS prepared(scope TEXT,key TEXT,input TEXT,command TEXT,PRIMARY KEY(scope,key));
    \\CREATE TABLE IF NOT EXISTS intent(slot INTEGER PRIMARY KEY,body TEXT NOT NULL);
    \\CREATE TABLE IF NOT EXISTS versions(seq INTEGER PRIMARY KEY AUTOINCREMENT,id TEXT NOT NULL,revision TEXT NOT NULL,body TEXT NOT NULL);
    \\CREATE INDEX IF NOT EXISTS by_record ON versions(id,seq);
    \\CREATE TABLE IF NOT EXISTS drafts(id TEXT PRIMARY KEY,body TEXT NOT NULL,base TEXT,target TEXT,request TEXT NOT NULL);
    \\CREATE TABLE IF NOT EXISTS grants(actor TEXT PRIMARY KEY,role TEXT NOT NULL,token TEXT UNIQUE NOT NULL);
    \\CREATE TABLE IF NOT EXISTS before_join(id TEXT PRIMARY KEY,revision TEXT NOT NULL,body TEXT NOT NULL);
    \\CREATE TABLE IF NOT EXISTS mirror(id TEXT PRIMARY KEY,revision TEXT NOT NULL);
    \\CREATE TABLE IF NOT EXISTS events(proposal TEXT,actor TEXT,event TEXT,message TEXT,section TEXT,created INTEGER);
    \\CREATE INDEX IF NOT EXISTS proposal_events ON events(proposal);
    \\CREATE TABLE IF NOT EXISTS proposals(id TEXT PRIMARY KEY,actor TEXT,body TEXT,status TEXT,record TEXT,reason TEXT);
;

fn useClaimSchema(s: State) !void {
    if (try s.get("SELECT name FROM sqlite_schema WHERE type='table' AND name='attempts'", .{}) == null) return;
    if (s.project.readOnly()) return s.exec(
        \\CREATE TEMP VIEW claims AS SELECT * FROM main.attempts;
        \\CREATE TEMP VIEW reports AS SELECT rowid,id,attempt AS claim,revision,passed FROM main.reports;
    );
    errdefer s.rollback();
    try s.exec(
        \\BEGIN IMMEDIATE;
        \\ALTER TABLE attempts RENAME TO claims;
        \\ALTER TABLE reports RENAME COLUMN attempt TO claim;
        \\UPDATE receipts SET response=json_remove(json_set(response,
        \\  '$.claim',response->'$.attempt','$.claims',response->'$.attempts'),
        \\  '$.attempt','$.attempts') WHERE json_type(response,'$.attempt') IS NOT NULL;
        \\COMMIT;
    );
}

fn observe(p: Project) !State {
    const dir = p.meta.openDir(p.io, "state", .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => try p.meta.openDir(p.io, ".", .{}),
        else => return err,
    };
    errdefer dir.close(p.io);
    const lock = p.meta.openFile(p.io, "state/state.lock", .{ .lock = .shared, .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => null,
        else => return err,
    };
    errdefer if (lock) |file| file.close(p.io);
    var db: ?*sql.sqlite3 = null;
    errdefer _ = sql.sqlite3_close(db);
    if (p.meta.statFile(p.io, "state/lorebin.sqlite", .{ .follow_symlinks = false })) |_| {
        const path = try p.arena.printSentinel("{s}/.lorebin/state/lorebin.sqlite", .{p.path}, 0);
        if (!try sqlite.open(&db, path, .read_only)) return error.IndexFailed;
    } else |err| {
        if (err != error.FileNotFound) return err;
        db = try sqlite.openMemory(schema);
    }
    const state = State{ .project = p, .db = db.?, .dir = dir, .lock = lock };
    try state.useClaimSchema();
    return state;
}

pub fn open(p: Project) !State {
    if (p.readOnly()) return observe(p);
    const dir = try p.meta.createDirPathOpen(p.io, "state", .{ .open_options = .{ .follow_symlinks = false } });
    errdefer dir.close(p.io);
    dir.writeFile(p.io, .{ .sub_path = ".gitignore", .data = "*\n", .flags = .{ .exclusive = true } }) catch |err| if (err != error.PathAlreadyExists) return err;
    const lock = try Project.lockFile(p.io, dir, "state.lock");
    errdefer lock.close(p.io);
    const path = try p.arena.printSentinel("{s}/.lorebin/state/lorebin.sqlite", .{p.path}, 0);
    var db: ?*sql.sqlite3 = null;
    errdefer _ = sql.sqlite3_close(db);
    if (!try sqlite.open(&db, path, .create)) return error.IndexFailed;
    const state = State{ .project = p, .db = db.?, .dir = dir, .lock = lock };
    try state.useClaimSchema();
    try state.exec(schema);
    return state;
}

pub fn close(s: State) void {
    _ = sql.sqlite3_close(s.db);
    if (s.lock) |lock| lock.close(s.project.io);
    s.dir.close(s.project.io);
}

pub fn exec(s: State, statement: [:0]const u8) !void {
    try sqlite.exec(s.db, statement);
}

pub fn rollback(s: State) void {
    s.exec("ROLLBACK") catch {};
}

pub fn prepare(s: State, statement: [:0]const u8, values: anytype) !*sql.sqlite3_stmt {
    const q = try sqlite.prepare(s.db, statement);
    errdefer _ = sql.sqlite3_finalize(q);
    try sqlite.bindAll(q, values);
    return q;
}

pub fn write(s: State, statement: [:0]const u8, values: anytype) !void {
    const q = try s.prepare(statement, values);
    defer _ = sql.sqlite3_finalize(q);
    _ = try sqlite.step(q);
}

pub fn get(s: State, statement: [:0]const u8, values: anytype) !?Str {
    const q = try s.prepare(statement, values);
    defer _ = sql.sqlite3_finalize(q);
    if (!try sqlite.step(q)) return null;
    return sqlite.copyOptionalColumn(s.project.arena, q, 0);
}

pub fn setting(s: State, key: Str) !?Str {
    return s.get("SELECT value FROM settings WHERE key=?", .{key});
}

pub fn settingInt(s: State, key: Str) !i64 {
    return std.fmt.parseInt(i64, try s.setting(key) orelse "0", 10) catch return error.InvalidInput;
}

const results = @import("../results.zig");
pub const Acceptance = results.Acceptance;

pub fn acceptance(s: State) !Acceptance {
    const value = try s.setting("acceptance") orelse return .manual;
    return std.meta.stringToEnum(Acceptance, value) orelse error.CorruptIndex;
}

pub fn set(s: State, key: Str, value: Str) !void {
    try s.write("INSERT OR REPLACE INTO settings VALUES(?,?)", .{ key, value });
}

pub fn id(s: State, prefix: Str) !Str {
    return s.project.arena.print("{s}{s}", .{ prefix, try Project.newId(s.project.arena, s.project.io) });
}

pub fn generation(s: State) !Str {
    if (try s.setting("generation")) |value| return value;
    const value = try s.id("g-");
    try s.set("generation", value);
    return value;
}

pub fn now(s: State) i64 {
    return Io.Timestamp.now(s.project.io, .real).toSeconds();
}

pub fn encode(s: State, data: anytype) !Str {
    return std.json.Stringify.valueAlloc(s.project.arena, data, .{});
}

pub fn decode(s: State, comptime T: type, body: Str) !T {
    return std.json.parseFromSliceLeaky(T, s.project.arena, body, .{ .allocate = .alloc_always }) catch return error.InvalidInput;
}

pub const Prepared = struct {
    scope: Str,
    key: Str,
    input: Str,
    previous: ?Mutation = null,

    pub fn load(s: State, actor: Str, key: Str, input: Str) !Prepared {
        if (s.project.readOnly()) return error.ReadOnly;
        const scope = try s.encode(.{
            s.project.id,
            try s.generation(),
            try s.setting("authority"),
            try s.setting("principal") orelse actor,
            try s.setting("grant"),
        });
        var request: Prepared = .{ .scope = scope, .key = key, .input = input };
        const q = try s.prepare("SELECT input,command FROM prepared WHERE scope=? AND key=?", .{ scope, key });
        defer _ = sql.sqlite3_finalize(q);
        if (try sqlite.step(q)) {
            if (!eq(input, try sqlite.column(q, 0))) return error.KeyReused;
            request.previous = try s.decode(Mutation, try sqlite.column(q, 1));
        }
        return request;
    }

    pub fn save(r: Prepared, s: State, command: Mutation) !void {
        try s.write("INSERT INTO prepared(scope,key,input,command) VALUES(?,?,?,?)", .{ r.scope, r.key, r.input, try s.encode(command) });
    }

    pub fn discard(r: Prepared, s: State) !void {
        try s.write("DELETE FROM prepared WHERE scope=? AND key=?", .{ r.scope, r.key });
    }
};

pub fn version(s: State, record: Record) !void {
    const r = record.summary;
    const latest = try s.get("SELECT revision FROM versions WHERE id=? ORDER BY seq DESC LIMIT 1", .{r.id});
    if (latest != null and eq(latest.?, r.revision)) return;
    try s.write("INSERT INTO versions(id,revision,body) VALUES(?,?,?)", .{ r.id, r.revision, record.text });
}

const History = struct {
    items: []const Record.Summary,
    workflows: []const Workflow.TaskState,
    revisions: []const Str,
    archived: []const Str,
};

fn copyStrings(arena: std.mem.Allocator, value: anytype) std.mem.Allocator.Error!@TypeOf(value) {
    const T = @TypeOf(value);
    if (T == Str) return arena.dupe(u8, value);
    return switch (@typeInfo(T)) {
        .optional => if (value) |v| try copyStrings(arena, v) else null,
        .@"union" => switch (value) {
            inline else => |payload, tag| @unionInit(T, @tagName(tag), try copyStrings(arena, payload)),
        },
        .@"struct" => |info| blk: {
            var result: T = undefined;
            inline for (info.field_names) |name| @field(result, name) = try copyStrings(arena, @field(value, name));
            break :blk result;
        },
        else => value,
    };
}

pub fn history(s: State, record_id: Str, compact: bool) !History {
    const p = s.project;
    const current = try p.readIfPresent(record_id);
    const known: Record.ActionMap = if (current != null) try current.?.actionMap(p.arena) else .empty;
    var scratch = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer scratch.deinit();
    var list: std.ArrayList(Record.Summary) = .empty;
    var workflows: std.ArrayList(Workflow.TaskState) = .empty;
    var revisions: std.ArrayList(Str) = .empty;
    var archived: std.ArrayList(Str) = .empty;
    const q = try s.prepare("SELECT revision,body FROM versions WHERE id=? AND revision!='' ORDER BY seq DESC", .{record_id});
    defer _ = sql.sqlite3_finalize(q);
    while (try sqlite.step(q)) {
        const revision = try sqlite.column(q, 0);
        const body = try sqlite.column(q, 1);
        defer _ = scratch.reset(.retain_capacity);
        const record = Record.parseHistory(scratch.allocator(), record_id, body, revision, known) catch |err| switch (err) {
            error.InvalidRecord, error.Ambiguous => {
                try archived.append(p.arena, try p.arena.dupe(u8, revision));
                continue;
            },
            else => return err,
        };
        if (compact) {
            try revisions.append(p.arena, try p.arena.dupe(u8, revision));
            continue;
        }
        try list.append(p.arena, try copyStrings(p.arena, record.summary));
        if (record.summary.type == .task) try workflows.append(p.arena, .{ .id = record_id, .workflow = try copyStrings(p.arena, record.workflow.?) });
    }
    const latest: ?Str = if (revisions.items.len != 0) revisions.items[0] else if (list.items.len != 0) list.items[0].revision else null;
    if (current) |r| if (latest == null or !eq(latest.?, r.summary.revision)) {
        if (compact) {
            try revisions.insert(p.arena, 0, r.summary.revision);
        } else {
            try list.insert(p.arena, 0, r.summary);
            if (r.summary.type == .task) try workflows.insert(p.arena, 0, .{ .id = record_id, .workflow = r.workflow.? });
        }
    };
    if (current == null and latest == null and archived.items.len == 0) return error.MissingRecord;
    return .{ .items = list.items, .workflows = workflows.items, .revisions = revisions.items, .archived = archived.items };
}

pub fn active(s: State, task: Str) !?Str {
    return s.get("SELECT id FROM claims WHERE task=? AND status='active' AND expiry>?", .{ task, s.now() });
}

pub fn validate(s: State, token: Str) !void {
    if (!std.mem.eql(u8, try s.setting("generation") orelse return error.GenerationChanged, token)) return error.GenerationChanged;
}

pub fn workOwner(s: State, task: Str) !?Str {
    const id_value = try s.active(task) orelse return null;
    return s.get("SELECT actor FROM claims WHERE id=?", .{id_value});
}

pub fn fork(s: State) !void {
    if (try s.setting("url") != null or try s.setting("hosted") != null) return error.AccessDenied;
    try s.exec("BEGIN IMMEDIATE");
    errdefer s.rollback();
    try s.exec("DELETE FROM settings; DELETE FROM releases; DELETE FROM retired; DELETE FROM grants; DELETE FROM claims; DELETE FROM receipts; DELETE FROM prepared; DELETE FROM reports; DELETE FROM proposals; DELETE FROM events; DELETE FROM versions; DELETE FROM intent; COMMIT");
}

pub const Policy = struct {
    pub const Result = results.Policy;
    pub const Delegation = Result.Delegation;

    pub fn load(s: State) !Result {
        return .{
            .acceptance = try s.acceptance(),
            .checks = try s.setting("checks") orelse "optional",
            .offline = try s.setting("offline") orelse "0",
            .delegation = try loadDelegation(s),
        };
    }

    pub fn loadDelegation(s: State) !Delegation {
        return s.decode(Delegation, try s.setting("delegation") orelse "{}");
    }

    pub fn allows(rule: Delegation, p: Project, sender: Str, rec: Record) !bool {
        const similar = @import("../search/similar.zig");
        const kind = rec.summary.type;
        if (kind != .task and kind != .note) return false;
        if (rule.kind) |k| if (kind != k) return false;
        if (rule.from) |who| if (!eq(sender, who)) return false;
        switch (rule.require) {
            .none => {},
            .subject => if (rec.subject == null) return false,
            .command => if (kind != .note or rec.content.execution.command == null) return false,
            .metric => if (kind != .note or !rec.content.data.hasMetric()) return false,
        }
        if ((try similar.duplicates(p, null, rec.summary.title, kind, rec.files)).len != 0) return false;
        for (rec.links) |link| {
            if (!Project.isId(link.target) or !try p.hasRecord(link.target)) return false;
            if (link.properties.revision != null) {
                const target = try p.read(link.target);
                if (!link.matchesVersion(target.summary.revision, target.statement.bytes)) return false;
            }
        }
        return true;
    }

    fn requireLocal(s: State) !void {
        if (try s.setting("url") != null) return error.AccessDenied;
    }

    pub fn set(s: State, name: Str, value: Str, rule: Delegation) !void {
        try requireLocal(s);
        if (eq(name, "acceptance")) {
            _ = std.meta.stringToEnum(Acceptance, value) orelse return error.InvalidInput;
        } else if (eq(name, "checks")) {
            if (!eq(value, "required") and !eq(value, "optional")) return error.InvalidInput;
        } else if (eq(name, "offline")) {
            _ = std.fmt.parseUnsigned(u32, value, 10) catch return error.InvalidInput;
        } else return error.InvalidInput;
        try s.exec("BEGIN IMMEDIATE");
        errdefer s.rollback();
        if (eq(name, "acceptance")) try s.set("delegation", try s.encode(rule));
        try s.set(name, value);
        try s.exec("COMMIT");
    }

    pub fn validateName(actor: Str) !void {
        if (actor.len == 0 or actor.len > 128) return error.InvalidInput;
        for (actor) |c| if (!std.ascii.isAlphanumeric(c) and std.mem.findScalar(u8, "_-@.", c) == null) return error.InvalidInput;
    }

    pub const Credential = struct { agent: Str, role: Role, token: Str };
    pub const Grant = struct { agent: Str, role: Str };

    pub fn grant(s: State, name: Str, role_name: Str) !Credential {
        try requireLocal(s);
        try validateName(name);
        const role = std.meta.stringToEnum(Role, role_name) orelse return error.InvalidInput;
        var secret: [32]u8 = undefined;
        try s.project.io.randomSecure(&secret);
        const token = try s.project.arena.print("lb_{s}", .{std.fmt.bytesToHex(secret, .lower)});
        const credential = Credential{ .agent = name, .role = role, .token = token };
        try changeGrant(s, name, credential);
        return credential;
    }

    pub fn revoke(s: State, name: Str) !void {
        try requireLocal(s);
        try changeGrant(s, name, null);
    }

    fn changeGrant(s: State, actor: Str, credential: ?Credential) !void {
        try s.exec("BEGIN IMMEDIATE");
        errdefer s.rollback();
        try s.write("UPDATE claims SET status='revoked' WHERE actor=? AND status='active'", .{actor});
        if (credential) |access| {
            try s.write("INSERT OR REPLACE INTO grants VALUES(?,?,?)", .{ actor, @tagName(access.role), try Record.revision(s.project.arena, access.token) });
        } else try s.write("DELETE FROM grants WHERE actor=?", .{actor});
        try s.exec("COMMIT");
    }

    pub fn grants(s: State) ![]const Grant {
        try requireLocal(s);
        const arena = s.project.arena;
        var rows: std.ArrayList(Grant) = .empty;
        const q = try s.prepare("SELECT actor,role FROM grants ORDER BY actor", .{});
        defer _ = sql.sqlite3_finalize(q);
        while (try sqlite.step(q)) try rows.append(arena, .{ .agent = try sqlite.copyColumn(arena, q, 0), .role = try sqlite.copyColumn(arena, q, 1) });
        return rows.items;
    }
};

test "replacing access revokes the previous lease and joined checkouts cannot grant access" {
    const testing = std.testing;
    var tmp: @import("../TestProject.zig") = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const s = try State.open(p);
    defer s.close();
    _ = try Policy.grant(s, "worker", "worker");
    try s.write("INSERT INTO claims VALUES('c-1','a','worker',1,?,'active','rev')", .{s.now() + 60});
    try testing.expect(try s.active("a") != null);
    _ = try Policy.grant(s, "worker", "reader");
    try testing.expect(try s.active("a") == null);
    try testing.expectEqualStrings("reader", (try Policy.grants(s))[0].role);
    try Policy.revoke(s, "worker");
    try testing.expectEqual(0, (try Policy.grants(s)).len);
    try s.set("url", "unix:service.sock");
    try testing.expectError(error.AccessDenied, Policy.grant(s, "worker", "editor"));
    try testing.expectError(error.AccessDenied, Policy.set(s, "checks", "optional", .{}));
    try testing.expectError(error.AccessDenied, Policy.revoke(s, "worker"));
}

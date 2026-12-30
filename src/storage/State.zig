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
lock: ?Io.File,

const Registry = @import("Registry.zig");
const Table = struct {
    name: Str,
    columns: Str,
    constraint: Str = "",
    ordered: bool = false,
};

const tables = [_]Table{
    .{ .name = "settings", .columns = "key TEXT,value TEXT NOT NULL", .constraint = ",PRIMARY KEY(owner,key)" },
    .{ .name = "claims", .columns = "id TEXT,task TEXT NOT NULL,actor TEXT NOT NULL,number INTEGER NOT NULL,expiry INTEGER NOT NULL,status TEXT NOT NULL,revision TEXT NOT NULL", .constraint = ",PRIMARY KEY(owner,id),UNIQUE(owner,task,number)" },
    .{ .name = "releases", .columns = "id TEXT,reason TEXT", .constraint = ",PRIMARY KEY(owner,id)" },
    .{ .name = "retired", .columns = "actor TEXT,key TEXT", .constraint = ",PRIMARY KEY(owner,actor,key)" },
    .{ .name = "reports", .columns = "id TEXT,claim TEXT NOT NULL,revision TEXT NOT NULL,passed INTEGER NOT NULL", .constraint = ",PRIMARY KEY(owner,id)", .ordered = true },
    .{ .name = "receipts", .columns = "actor TEXT,key TEXT,request TEXT,response TEXT", .constraint = ",PRIMARY KEY(owner,actor,key)" },
    .{ .name = "prepared", .columns = "scope TEXT,key TEXT,input TEXT,command TEXT", .constraint = ",PRIMARY KEY(owner,scope,key)" },
    .{ .name = "intent", .columns = "slot INTEGER,body TEXT NOT NULL", .constraint = ",PRIMARY KEY(owner,slot)" },
    .{ .name = "versions", .columns = "seq INTEGER PRIMARY KEY AUTOINCREMENT,id TEXT NOT NULL,revision TEXT NOT NULL,body TEXT NOT NULL" },
    .{ .name = "drafts", .columns = "id TEXT,body TEXT NOT NULL,base TEXT,target TEXT,request TEXT NOT NULL", .constraint = ",PRIMARY KEY(owner,id)", .ordered = true },
    .{ .name = "grants", .columns = "actor TEXT,role TEXT NOT NULL,token TEXT NOT NULL", .constraint = ",PRIMARY KEY(owner,actor),UNIQUE(owner,token)" },
    .{ .name = "before_join", .columns = "id TEXT,revision TEXT NOT NULL,body TEXT NOT NULL", .constraint = ",PRIMARY KEY(owner,id)" },
    .{ .name = "mirror", .columns = "id TEXT,revision TEXT NOT NULL", .constraint = ",PRIMARY KEY(owner,id)" },
    .{ .name = "events", .columns = "proposal TEXT,actor TEXT,event TEXT,message TEXT,section TEXT,created INTEGER", .ordered = true },
    .{ .name = "proposals", .columns = "id TEXT,actor TEXT,body TEXT,status TEXT,record TEXT,reason TEXT", .constraint = ",PRIMARY KEY(owner,id)", .ordered = true },
};

pub const schema = blk: {
    var ddl: [:0]const u8 = "";
    for (tables) |t| ddl = ddl ++ "CREATE TABLE state_" ++ t.name ++ "(owner TEXT NOT NULL," ++ t.columns ++ t.constraint ++ ");";
    break :blk ddl ++
        "CREATE UNIQUE INDEX running ON state_claims(owner,task) WHERE status='active';" ++
        "CREATE INDEX by_record ON state_versions(owner,id,seq);" ++
        "CREATE INDEX proposal_events ON state_events(owner,proposal);";
};

fn localSchema(comptime writable: bool) [:0]const u8 {
    @setEvalBranchQuota(100000);
    comptime {
        var ddl: [:0]const u8 = "";
        for (tables) |t| {
            const name = t.name;
            var fields: Str = "";
            var values: Str = "";
            var updates: Str = "";
            var columns = std.mem.splitScalar(u8, t.columns, ',');
            while (columns.next()) |col| {
                const field = std.mem.sliceTo(col, ' ');
                const sep = if (fields.len == 0) "" else ",";
                fields = fields ++ sep ++ field;
                values = values ++ ",new." ++ field;
                updates = updates ++ sep ++ field ++ "=new." ++ field;
            }
            const owner = "(SELECT key FROM local_checkout)";
            const key = if (t.ordered) "rowid AS rowid," else "";
            ddl = ddl ++ "CREATE TEMP VIEW " ++ name ++ " AS SELECT " ++ key ++ fields ++ " FROM state_" ++ name ++ " WHERE owner=" ++ owner ++ ";";
            if (!writable) continue;
            const key_field = std.mem.sliceTo(t.columns, ' ');
            const where = " WHERE owner=" ++ owner ++ " AND " ++ if (t.ordered) "rowid=old.rowid" else key_field ++ "=old." ++ key_field;
            const qualifier = if (std.mem.eql(u8, name, "retired") or std.mem.eql(u8, name, "receipts") or std.mem.eql(u8, name, "prepared")) " AND key=old.key" else "";
            ddl = ddl ++ "CREATE TEMP TRIGGER put_" ++ name ++ " INSTEAD OF INSERT ON " ++ name ++ " BEGIN INSERT INTO state_" ++ name ++ " VALUES(" ++ owner ++ values ++ "); END;" ++
                "CREATE TEMP TRIGGER change_" ++ name ++ " INSTEAD OF UPDATE ON " ++ name ++ " BEGIN UPDATE state_" ++ name ++ " SET " ++ updates ++ where ++ qualifier ++ "; END;" ++
                "CREATE TEMP TRIGGER drop_" ++ name ++ " INSTEAD OF DELETE ON " ++ name ++ " BEGIN DELETE FROM state_" ++ name ++ where ++ qualifier ++ "; END;";
        }
        return ddl;
    }
}

pub const Flags = struct { pending: bool = false, joined: bool = false };

pub fn flags(p: Project) !Flags {
    const r = try Registry.read(p) orelse return .{};
    defer r.close();
    const q = try sqlite.prepare(r.db, "SELECT EXISTS(SELECT 1 FROM state_intent WHERE owner=?1), EXISTS(SELECT 1 FROM state_settings WHERE owner=?1 AND key='url')");
    defer _ = sql.sqlite3_finalize(q);
    try sqlite.bind(q, 1, try p.checkout().storageKey());
    if (!try sqlite.step(q)) return error.IndexFailed;
    return .{ .pending = sql.sqlite3_column_int(q, 0) != 0, .joined = sql.sqlite3_column_int(q, 1) != 0 };
}

pub fn lockState(p: Project, ro: bool, nonblocking: bool) !?Io.File {
    const options: Io.Dir.OpenFileOptions = .{ .lock = if (ro) .shared else .exclusive, .lock_nonblocking = nonblocking, .follow_symlinks = false };
    if (@import("builtin").os.tag != .windows) return try p.root.openFile(p.io, ".", options);
    const dir = p.checkout().directory(!ro) catch |err| if (ro and err == error.FileNotFound) return null else return err;
    defer dir.close(p.io);
    const name = try p.arena.print("queue-{x}.lock", .{std.hash.Wyhash.hash(0, try p.checkout().storageKey())});
    if (!ro) return try Project.lockFile(p.io, dir, name);
    return dir.openFile(p.io, name, options) catch |err| if (err == error.FileNotFound) return null else return err;
}

pub fn open(p: Project) !State {
    const ro = p.readOnly();
    const lock = try lockState(p, ro, false);
    errdefer if (lock) |file| file.close(p.io);
    const db = if (!ro) (try Registry.forProject(p)).db else if (try Registry.read(p)) |r| r.db else blk: {
        var db: ?*sql.sqlite3 = null;
        errdefer _ = sql.sqlite3_close(db);
        _ = try sqlite.open(&db, ":memory:", .create);
        try sqlite.exec(db.?, schema);
        break :blk db.?;
    };
    errdefer _ = sql.sqlite3_close(db);
    const s: State = .{ .db = db, .project = p, .lock = lock };
    try s.exec("CREATE TEMP TABLE local_checkout(key TEXT)");
    try s.write("INSERT INTO local_checkout VALUES(?)", .{try p.checkout().storageKey()});
    try s.exec(if (ro) comptime localSchema(false) else comptime localSchema(true));
    if (ro) try s.exec("PRAGMA query_only=ON");
    return s;
}

pub fn close(s: State) void {
    _ = sql.sqlite3_close(s.db);
    if (s.lock) |lock| lock.close(s.project.io);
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
    const q = try s.prepare("SELECT revision,body FROM (SELECT seq,revision,body,0 AS retired FROM versions WHERE id=?1 AND revision!='' " ++
        "UNION ALL SELECT max(seq),revision,body,1 FROM state_versions AS saved WHERE owner='archive:' || (SELECT key FROM local_checkout) AND id=?1 AND revision!='' " ++
        "AND NOT EXISTS(SELECT 1 FROM versions WHERE id=?1 AND revision=saved.revision) GROUP BY revision) ORDER BY retired,seq DESC", .{record_id});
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
    try s.exec("DELETE FROM state_versions WHERE owner='archive:' || (SELECT key FROM local_checkout)");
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

pub fn retire(r: Registry, owner: Str, primary: Str) !void {
    try r.write("UPDATE state_drafts SET owner=? WHERE owner=?", .{ primary, owner });
    try r.write("UPDATE state_versions SET owner='archive:' || ? WHERE owner=?", .{ primary, owner });
    inline for (tables) |table| {
        if (comptime !eq(table.name, "drafts") and !eq(table.name, "versions")) {
            try r.write("DELETE FROM state_" ++ table.name ++ " WHERE owner=?", .{owner});
        }
    }
}

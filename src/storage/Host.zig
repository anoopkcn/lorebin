const std = @import("std");
const mem = std.mem;
const Str = []const u8;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const State = @import("State.zig");
const Project = @import("Project.zig");
const Record = @import("../model/Record.zig");
const Catalog = @import("Catalog.zig");
const Registry = @import("Registry.zig");
const api = @import("../Queue.zig");
const Command = @import("../engine/Command.zig");
const Writer = @import("Writer.zig");

fn eq(a: Str, b: Str) bool {
    return mem.eql(u8, a, b);
}

pub fn number(s: State, name: Str) !i64 {
    return std.fmt.parseInt(i64, try s.setting(name) orelse "0", 10) catch return error.InvalidInput;
}

fn identity(s: State) !Str {
    if (try s.setting("authority")) |value| return value;
    const value = try s.id("host-");
    try s.set("authority", value);
    return value;
}

fn capture(state: State) !void {
    var scratch = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer scratch.deinit();
    var s = state;
    s.project.arena = scratch.allocator();
    const p = s.project;
    const first = try s.setting("hosted") == null;
    try s.exec("BEGIN IMMEDIATE");
    errdefer s.rollback();
    var local = try Catalog.scan(p, .search);
    try local.loadRemaining(null, local.ids.len);
    const latest = try s.prepare("SELECT revision FROM versions WHERE id=? ORDER BY seq DESC LIMIT 1", .{});
    defer _ = sql.sqlite3_finalize(latest);
    const insert = try s.prepare("INSERT INTO versions(id,revision,body) VALUES(?,?,?)", .{});
    defer _ = sql.sqlite3_finalize(insert);
    for (local.ids, 0..) |id, i| {
        const rec = local.loaded(i) orelse continue;
        try sqlite.bind(latest, 1, id);
        const unchanged = try sqlite.step(latest) and eq(try sqlite.column(latest, 0), rec.revision);
        try sqlite.check(sql.sqlite3_reset(latest));
        if (unchanged) continue;
        if (!first) return error.PendingConflict;
        try sqlite.run(insert, .{ id, rec.revision, rec.text });
    }
    var restored: std.ArrayList(Record) = .empty;
    var cursor: usize = 0;
    const q = try s.prepare("SELECT id,body FROM versions WHERE seq IN (SELECT max(seq) FROM versions GROUP BY id) AND revision != ''", .{});
    defer _ = sql.sqlite3_finalize(q);
    while (try sqlite.step(q)) {
        const id = try sqlite.column(q, 0);
        if (!Project.isId(id)) return error.PendingConflict;
        if (Catalog.lookup(local.ids, id, &cursor)) |i| if (local.loaded(i) != null) continue;
        const missing = try p.arena.dupe(u8, id);
        if (first) {
            try sqlite.run(insert, .{ missing, "", "" });
        } else {
            const doc = try sqlite.copyColumn(p.arena, q, 1);
            _ = try p.publish(null, missing, doc);
            try restored.append(p.arena, try p.read(missing));
        }
    }
    var inputs: Writer.Inputs = .{};
    for (0..local.ids.len) |i| if (local.loaded(i)) |rec| try inputs.validate(s, rec.record.?.*);
    for (restored.items) |rec| try inputs.validate(s, rec);
    try s.set("hosted", "1");
    _ = try identity(s);
    _ = try s.generation();
    try s.exec("COMMIT");
}

fn snapshot(s: State, actor: api.Principal, grant: Str, route: Command.Route, cursor: ?i64) !api.Reply {
    const p = s.project;
    const generation = try s.generation();
    if (route.project) |id| if (!eq(id, p.id.?)) return error.GenerationChanged;
    if (route.generation) |g| if (!eq(generation, g)) return error.GenerationChanged;
    const sequence = std.fmt.parseInt(i64, (try s.get("SELECT coalesce(max(seq),0) FROM versions", .{})).?, 10) catch return error.IndexFailed;
    const after = cursor orelse 0;
    if (after < 0 or after > sequence) return error.GenerationChanged;
    var docs: std.ArrayList(api.Reply.Document) = .empty;
    var removed: std.ArrayList(Str) = .empty;
    const q = try s.prepare("SELECT id,revision,body FROM versions WHERE seq IN (SELECT max(seq) FROM versions WHERE seq>? GROUP BY id) ORDER BY id", .{after});
    defer _ = sql.sqlite3_finalize(q);
    while (try sqlite.step(q)) {
        const id = try sqlite.copyColumn(p.arena, q, 0);
        const revision = try sqlite.copyColumn(p.arena, q, 1);
        if (revision.len == 0) {
            if (cursor != null) try removed.append(p.arena, id);
        } else try docs.append(p.arena, .{ .id = id, .body = try sqlite.copyColumn(p.arena, q, 2), .revision = revision });
    }
    var reply = api.Reply{ .documents = docs.items, .removed = removed.items, .actor = actor.name, .project = p.id, .generation = generation, .authority = try identity(s), .sequence = sequence, .expires = s.now() + try number(s, "offline"), .grant = grant };
    reply.digest = try Record.revision(p.arena, try s.encode(reply));
    return reply;
}

pub fn execute(init: std.process.Init, p: Project, token: Str, payload: Str) !api.Reply {
    const s = try State.open(p);
    defer s.close();
    const hash = try Record.revision(p.arena, token);
    const q = try s.prepare("SELECT actor,role FROM grants WHERE token=?", .{hash});
    const actor: api.Principal = blk: {
        defer _ = sql.sqlite3_finalize(q);
        if (!try sqlite.step(q)) return error.AccessDenied;
        break :blk .{ .name = try sqlite.copyColumn(p.arena, q, 0), .role = std.meta.stringToEnum(api.Role, try sqlite.column(q, 1)) orelse return error.AccessDenied };
    };
    const r = try s.decode(api.Request, payload);
    const reg = Registry.openLocal(init, p);
    defer if (reg) |g| g.close();
    if (r.op == .snapshot) {
        try api.recover(s, reg);
        return snapshot(s, actor, try Record.revision(p.arena, hash), .{ .project = r.project, .generation = r.generation }, r.after);
    }
    if (r.generation == null or r.project == null or r.key == null) return error.InvalidInput;
    return api.perform(s, reg, actor, r);
}

pub fn start(init: std.process.Init, p: Project, restore: bool) !void {
    const s = try State.open(p);
    defer s.close();
    if (try s.setting("url") != null) return error.AccessDenied;
    const reg = Registry.openLocal(init, p);
    defer if (reg) |g| g.close();
    try api.recover(s, reg);
    try capture(s);
    if (restore) {
        try s.exec("BEGIN IMMEDIATE");
        errdefer s.rollback();
        try s.set("generation", try s.id("g-"));
        try s.exec("UPDATE attempts SET status='expired' WHERE status='active'; INSERT OR IGNORE INTO retired SELECT actor,key FROM receipts; DELETE FROM receipts; COMMIT");
    }
}

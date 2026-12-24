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
const protocol = @import("../protocol/Host.zig");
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

fn snapshot(s: State, actor: api.Principal, grant: Str, request: protocol.Sync) !protocol.Response {
    const p = s.project;
    const generation = try s.generation();
    if (request.project) |id| if (!eq(id, p.id)) return error.GenerationChanged;
    if (request.since) |since| if (!eq(generation, since.generation)) return error.GenerationChanged;
    const sequence = std.fmt.parseInt(i64, (try s.get("SELECT coalesce(max(seq),0) FROM versions", .{})).?, 10) catch return error.IndexFailed;
    const after = if (request.since) |since| since.sequence else 0;
    if (after < 0 or after > sequence) return error.GenerationChanged;
    var docs: std.ArrayList(protocol.Snapshot.Document) = .empty;
    var removed: std.ArrayList(Str) = .empty;
    const q = try s.prepare("SELECT id,revision,body FROM versions WHERE seq IN (SELECT max(seq) FROM versions WHERE seq>? GROUP BY id) ORDER BY id", .{after});
    defer _ = sql.sqlite3_finalize(q);
    while (try sqlite.step(q)) {
        const id = try sqlite.copyColumn(p.arena, q, 0);
        const revision = try sqlite.copyColumn(p.arena, q, 1);
        if (revision.len == 0) {
            if (request.since != null) try removed.append(p.arena, id);
        } else try docs.append(p.arena, .{ .id = id, .body = try sqlite.copyColumn(p.arena, q, 2), .revision = revision });
    }
    const reply = protocol.Snapshot{ .documents = docs.items, .removed = removed.items, .actor = actor.name, .project = p.id, .generation = generation, .authority = try identity(s), .sequence = sequence, .expires = s.now() + try number(s, "offline"), .grant = grant };
    return .{ .snapshot = .{ .data = reply, .digest = try Record.revision(p.arena, try s.encode(reply)) } };
}

pub fn execute(init: std.process.Init, project: Project, token: Str, payload: Str) !protocol.Response {
    var p = project;
    const request = std.json.parseFromSliceLeaky(protocol.Request, p.arena, payload, .{ .allocate = .alloc_always }) catch return error.InvalidInput;
    if (request == .execute and request.execute.read_only) p.observing = true;
    const s = try State.open(p);
    defer s.close();
    const hash = try Record.revision(p.arena, token);
    const q = try s.prepare("SELECT actor,role FROM grants WHERE token=?", .{hash});
    const actor: api.Principal = blk: {
        defer _ = sql.sqlite3_finalize(q);
        if (!try sqlite.step(q)) return error.AccessDenied;
        break :blk .{ .name = try sqlite.copyColumn(p.arena, q, 0), .role = std.meta.stringToEnum(api.Role, try sqlite.column(q, 1)) orelse return error.AccessDenied };
    };
    const reg = Registry.openLocal(init, p);
    defer if (reg) |g| g.close();
    switch (request) {
        .snapshot => |sync| {
            try api.recover(s, reg);
            return snapshot(s, actor, try Record.revision(p.arena, hash), sync);
        },
        .execute => |call| {
            if (!eq(call.project, p.id)) return error.GenerationChanged;
            try s.validate(call.generation);
            const queue = api.init(s, reg, actor);
            return .{ .reply = try queue.execute(call.action, call.key) };
        },
    }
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

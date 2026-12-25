const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const Str = []const u8;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const State = @import("State.zig");
const Project = @import("Project.zig");
const Record = @import("../model/Record.zig");
const Catalog = @import("Catalog.zig");
const Snapshot = @import("../protocol/Host.zig").Snapshot;
const sync = @import("../search/sync.zig");

fn eq(a: Str, b: Str) bool {
    return mem.eql(u8, a, b);
}

const Change = struct {
    revision: Str,
    observed: ?Str = null,

    fn inspect(change: *Change, p: Project, mirror: *sql.sqlite3_stmt, rec: Record.Summary) !void {
        if (eq(rec.revision, change.revision)) {
            change.observed = change.revision;
            return;
        }
        try sqlite.bind(mirror, 1, rec.id);
        if (!try sqlite.step(mirror) or !eq(rec.revision, try sqlite.column(mirror, 0))) return error.PendingConflict;
        change.observed = try sqlite.copyColumn(p.arena, mirror, 0);
        try sqlite.check(sql.sqlite3_reset(mirror));
    }

    fn needsWrite(change: Change, p: Project, id: Str) !bool {
        if (change.observed) |old| if (eq(old, change.revision)) return false;
        if (!try p.hasRecord(id)) return change.revision.len != 0;
        const actual = (try p.read(id)).summary.revision;
        if (eq(actual, change.revision)) return false;
        if (!eq(actual, change.observed orelse "")) return error.PendingConflict;
        return true;
    }
};

const Changes = std.StringArrayHashMapUnmanaged(Change);

fn writeDocuments(p: Project, changes: *const Changes, documents: []const Snapshot.Document) anyerror!void {
    const records = p.records.?;
    for (documents) |doc| {
        if (!try changes.get(doc.id).?.needsWrite(p, doc.id)) continue;
        records.createDir(p.io, doc.id, .default_dir) catch |err| if (err != error.PathAlreadyExists) return err;
        const dir = try records.openDir(p.io, doc.id, .{ .follow_symlinks = false });
        defer dir.close(p.io);
        try Project.writeAtomic(p.io, dir, "RECORD.md", doc.body, .default_file);
    }
}

fn writeMirror(p: Project, changes: *const Changes, documents: []const Snapshot.Document) !void {
    const max_workers = 4;
    const count = @min(max_workers, @max(1, documents.len / 64));
    var tasks: [max_workers - 1]Io.Future(anyerror!void) = undefined;
    var started: usize = 0;
    errdefer for (tasks[0..started]) |*task| task.cancel(p.io) catch {};
    var start: usize = 0;
    while (started + 1 < count) : (started += 1) {
        const end = documents.len * (started + 1) / count;
        tasks[started] = p.io.async(writeDocuments, .{ p, changes, documents[start..end] });
        start = end;
    }
    try writeDocuments(p, changes, documents[start..]);
    for (tasks[0..started]) |*task| try task.await(p.io);
}

pub fn materialize(s: State, packet: Snapshot, full: bool) !void {
    try apply(s, packet.documents, packet.removed, full, packet);
}

fn apply(s: State, documents: []const Snapshot.Document, removed: []const Str, full: bool, remote: ?Snapshot) !void {
    const p = s.project;
    const records = p.records orelse return error.NoProject;
    var next: Changes = .empty;
    try next.ensureTotalCapacity(p.arena, documents.len + removed.len);
    for (documents) |doc| {
        if (!Project.isId(doc.id) or !eq(doc.revision, try Record.revision(p.arena, doc.body))) return error.InvalidResponse;
        _ = try Record.parseStored(p.arena, doc.id, doc.body, doc.revision);
        try next.put(p.arena, doc.id, .{ .revision = doc.revision });
    }
    for (removed) |id| {
        if (!Project.isId(id)) return error.InvalidResponse;
        try next.put(p.arena, id, .{ .revision = "" });
    }
    if (next.count() != documents.len + removed.len) return error.InvalidResponse;
    const mirror = try s.prepare("SELECT revision FROM mirror WHERE id=?", .{});
    defer _ = sql.sqlite3_finalize(mirror);
    if (full) {
        var batches = try Catalog.Batches.init(p);
        defer batches.deinit();
        while (try batches.next(.search)) |entries| {
            for (entries) |entry| {
                const rec = entry.record.summary;
                const change = try next.getOrPutValue(p.arena, rec.id, .{ .revision = "" });
                try change.value_ptr.inspect(p, mirror, rec);
            }
        }
    } else {
        for (next.keys(), next.values()) |id, *change| {
            if (try p.hasRecord(id)) try change.inspect(p, mirror, (try p.read(id)).summary);
        }
    }
    try s.set("pending_snapshot", "1");
    try s.exec("BEGIN IMMEDIATE");
    errdefer s.rollback();
    if (full) try s.exec("DELETE FROM mirror");
    var it = next.iterator();
    while (it.next()) |entry| {
        if (entry.value_ptr.revision.len != 0) continue;
        const id = entry.key_ptr.*;
        if (try entry.value_ptr.needsWrite(p, id)) {
            const dir = try records.openDir(p.io, id, .{ .follow_symlinks = false });
            {
                defer dir.close(p.io);
                try dir.deleteFile(p.io, "RECORD.md");
            }
            records.deleteDir(p.io, id) catch |err| if (err != error.DirNotEmpty) return err;
        }
        if (!full) try s.write("DELETE FROM mirror WHERE id=?", .{id});
    }
    try writeMirror(p, &next, documents);
    const put = try s.prepare("INSERT OR REPLACE INTO mirror VALUES(?,?)", .{});
    defer _ = sql.sqlite3_finalize(put);
    for (documents) |doc| try sqlite.run(put, .{ doc.id, doc.revision });
    _ = try sync.refresh(p, if (full) &.{} else next.keys());
    if (remote) |packet| {
        try s.set("generation", packet.generation);
        try s.set("authority", packet.authority);
        try s.set("principal", packet.actor);
        try s.set("grant", packet.grant);
        try s.set("sequence", try p.arena.print("{d}", .{packet.sequence}));
        try s.set("expires", try p.arena.print("{d}", .{packet.expires}));
        try s.set("fetched", try p.arena.print("{d}", .{s.now()}));
    }
    try s.exec("DELETE FROM settings WHERE key='pending_snapshot'; COMMIT");
}

pub fn leave(s: State) !void {
    const p = s.project;
    const original = try s.setting("local_id") orelse return error.InvalidInput;
    var originals: std.ArrayList(Snapshot.Document) = .empty;
    {
        const q = try s.prepare("SELECT id,revision,body FROM before_join", .{});
        defer _ = sql.sqlite3_finalize(q);
        while (try sqlite.step(q)) try originals.append(p.arena, .{ .id = try sqlite.copyColumn(p.arena, q, 0), .revision = try sqlite.copyColumn(p.arena, q, 1), .body = try sqlite.copyColumn(p.arena, q, 2) });
    }
    try apply(s, originals.items, &.{}, true, null);
    try Project.writeAtomic(p.io, p.meta, "id", try p.arena.print("{s}\n", .{original}), .default_file);
    try s.dir.deleteFile(p.io, "joined");
    try s.exec("DELETE FROM before_join; DELETE FROM mirror; DELETE FROM settings WHERE key IN ('authority','credential','generation','principal','local_id','grant','sequence','expires','url','fetched')");
}

pub fn join(s: State, local: Str, url: Str, token: Str, packet: Snapshot) !void {
    const p = s.project;
    const same = eq(local, packet.project);
    const ids = try p.ids();
    if (!same and (ids.len != 0 or try s.get("SELECT id FROM versions LIMIT 1", .{}) != null)) return error.NonemptyProject;
    if (try s.get("SELECT id FROM attempts WHERE status='active' AND expiry>? LIMIT 1", .{s.now()}) != null) return error.AlreadyClaimed;
    if (try s.get("SELECT body FROM intent", .{}) != null) return error.PendingConflict;
    var remote: std.StringHashMapUnmanaged(Str) = .empty;
    for (packet.documents) |doc| try remote.put(p.arena, doc.id, doc.revision);
    try s.exec("BEGIN IMMEDIATE");
    errdefer s.rollback();
    for (ids) |id| {
        const original = try p.read(id);
        const revision = original.summary.revision;
        try s.write("INSERT INTO before_join VALUES(?,?,?)", .{ id, revision, original.text });
        try s.write("INSERT INTO mirror VALUES(?,?)", .{ id, revision });
        const base = remote.get(id);
        if (!eq(revision, base orelse "")) {
            const target: ?Str = if (base == null) null else id;
            try s.write("INSERT INTO drafts VALUES(?,?,?,?,?)", .{ try s.id("d-"), original.text, base, target, try s.id("submit-") });
        }
    }
    try s.set("local_id", local);
    try s.set("credential", try Record.revision(p.arena, token));
    try s.set("url", url);
    try s.set("authority", packet.authority);
    try s.set("pending_snapshot", "1");
    try s.dir.writeFile(p.io, .{ .sub_path = "joined", .data = "1\n" });
    try s.exec("COMMIT");
    if (!same) try Project.writeAtomic(p.io, p.meta, "id", try p.arena.print("{s}\n", .{packet.project}), .default_file);
    try materialize(s, packet, true);
}

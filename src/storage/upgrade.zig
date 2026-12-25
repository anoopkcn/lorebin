const std = @import("std");
const Project = @import("Project.zig");
const State = @import("State.zig");
const Record = @import("../model/Record.zig");
const upgrade = @import("../model/upgrade.zig");
const sync = @import("../search/sync.zig");
const diagnostic = @import("../model/diagnostics.zig").diagnostic;
const Str = []const u8;

const Change = struct {
    id: Str,
    original: Str,
    converted: Str,
};

const Summary = struct { dry_run: bool, checked: usize, upgrades: usize, unknown_outcomes: usize };

pub fn run(s: State, preview: bool) !Summary {
    const p = s.project;
    if (!preview and p.readOnly()) return error.ReadOnly;
    if (try s.setting("url") != null or try s.setting("hosted") != null) return error.SharedUpgrade;
    if (try s.get("SELECT body FROM intent LIMIT 1", .{}) != null) return error.PendingConflict;
    if (try s.get("SELECT task FROM attempts WHERE status='active' AND expiry>? LIMIT 1", .{s.now()})) |task| {
        diagnostic(.red, "Release the active claim on {s} before upgrading.", .{task});
        return error.AlreadyClaimed;
    }
    const now = try Record.timestamp(p.arena, p.io);
    const ids = try p.ids();
    var changes: std.ArrayList(Change) = .empty;
    var scratch = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer scratch.deinit();
    var reader = s;
    reader.project.arena = scratch.allocator();
    var unknown: usize = 0;
    var count: usize = 0;
    for (ids) |id| {
        defer _ = scratch.reset(.retain_capacity);
        const original = try reader.project.readText(id);
        const record = Record.upgrade018(reader.project.arena, id, original, now) catch |err| {
            diagnostic(.red, "Cannot upgrade .lorebin/records/{s}/RECORD.md. No records changed.", .{id});
            return err;
        };
        if (std.mem.eql(u8, original, record.text)) continue;
        const converted = try updateSupport(reader, record, now);
        if (record.summary.disposition == .unavailable) unknown += 1;
        count += 1;
        if (!preview) try changes.append(p.arena, .{
            .id = id,
            .original = try p.arena.dupe(u8, original),
            .converted = try p.arena.dupe(u8, converted.text),
        });
    }
    if (!preview) {
        if (changes.items.len != 0) {
            try archive(s, changes.items);
            for (changes.items) |change| {
                defer _ = scratch.reset(.retain_capacity);
                try replace(reader.project, change);
            }
        }
        _ = try sync.refresh(p, &.{});
    }
    return .{ .dry_run = preview, .checked = ids.len, .upgrades = count, .unknown_outcomes = unknown };
}

fn updateSupport(s: State, record: Record, now: Str) !Record {
    const p = s.project;
    var text: ?[]u8 = null;
    for (record.links) |link| {
        if (link.kind != .SUPPORTS) continue;
        const pin = link.properties.revision orelse continue;
        const current = try p.readText(link.target);
        const original = if (std.mem.eql(u8, try Record.revision(p.arena, current), pin)) current else try s.get("SELECT body FROM versions WHERE id=? AND revision=?", .{ link.target, pin }) orelse {
            diagnostic(.red, "{s} cites {s}@{s}. Restore that revision before upgrading.", .{ record.summary.id, link.target, pin });
            return error.InvalidRecord;
        };
        if (!std.mem.eql(u8, try Record.revision(p.arena, original), pin)) return error.StaleRevision;
        const fact = try Record.upgrade018(p.arena, link.target, original, now);
        if (fact.summary.type != .fact or record.summary.type != .note) return error.InvalidRecord;
        if (text == null) text = try p.arena.dupe(u8, record.text);
        const offset = @intFromPtr(pin.ptr) - @intFromPtr(record.text.ptr);
        @memcpy(text.?[offset..][0..pin.len], fact.statement.bytes);
    }
    return upgrade.rebind(p.arena, record, text orelse return record);
}

fn archive(s: State, changes: []const Change) !void {
    try s.exec("BEGIN IMMEDIATE");
    errdefer s.rollback();
    for (changes) |change| {
        const revision = try Record.revision(s.project.arena, change.original);
        try s.write("INSERT INTO versions(id,revision,body) SELECT ?,?,? WHERE NOT EXISTS (SELECT 1 FROM versions WHERE id=? AND revision=?)", .{
            change.id, revision, change.original, change.id, revision,
        });
    }
    try s.exec("COMMIT");
}

fn replace(p: Project, change: Change) !void {
    const lock = try p.lockWrite(change.id);
    defer lock.close(p.io);
    const dir = try p.records.?.openDir(p.io, change.id, .{ .follow_symlinks = false });
    defer dir.close(p.io);
    const stat = try dir.statFile(p.io, "RECORD.md", .{ .follow_symlinks = false });
    if (stat.kind != .file or !std.mem.eql(u8, change.original, try p.readText(change.id))) return error.StaleRevision;
    const save = try sync.Save.begin(p);
    defer save.close();
    try Project.writeAtomic(p.io, dir, "RECORD.md", change.converted, stat.permissions);
}

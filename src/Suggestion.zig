const Suggestion = @This();
const std = @import("std");
const diagnostic = @import("terminal.zig").diagnostic;
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Registry = @import("Registry.zig");
const Str = []const u8;

pub const Status = enum { pending, accepting, accepted, dismissed, withdrawn };
pub const Box = enum {
    inbox,
    outbox,

    fn filter(box: Box) Str {
        return switch (box) {
            .inbox => "recipient = ?",
            .outbox => "sender = ? AND sender != recipient",
        };
    }
};

id: Str,
sender: Str,
recipient: Str,
source: ?Str,
type: Record.Kind,
title: Str,
status: Status = .pending,
reason: ?Str = null,
record_id: ?Str = null,
properties: Str = "",
body: ?Str = null,

const fields = "id, sender, recipient, source, kind, title, status, reason, record_id, properties";

pub fn isLocal(s: Suggestion) bool {
    return mem.eql(u8, s.sender, s.recipient);
}

fn read(r: Registry, stmt: *sql.sqlite3_stmt) !Suggestion {
    const arena = r.arena;
    return .{
        .id = try sqlite.copyColumn(arena, stmt, 0),
        .sender = try sqlite.copyColumn(arena, stmt, 1),
        .recipient = try sqlite.copyColumn(arena, stmt, 2),
        .source = try sqlite.copyOptionalColumn(arena, stmt, 3),
        .type = std.meta.stringToEnum(Record.Kind, try sqlite.column(stmt, 4)) orelse return error.CorruptIndex,
        .title = try sqlite.copyColumn(arena, stmt, 5),
        .status = std.meta.stringToEnum(Status, try sqlite.column(stmt, 6)) orelse return error.CorruptIndex,
        .reason = try sqlite.copyOptionalColumn(arena, stmt, 7),
        .record_id = try sqlite.copyOptionalColumn(arena, stmt, 8),
        .properties = try sqlite.copyColumn(arena, stmt, 9),
        .body = try sqlite.copyOptionalColumn(arena, stmt, 10),
    };
}

pub fn list(r: Registry, project: Str, box: Box, all: bool, status: ?Status) ![]const Suggestion {
    const filter: Str = if (status != null) " AND status = ?" else if (all or box == .outbox) "" else " AND status IN ('pending','accepting')";
    const query = try r.arena.printSentinel("SELECT " ++ fields ++ ", NULL FROM suggestions WHERE {s}{s} ORDER BY rowid DESC", .{ box.filter(), filter }, 0);
    const stmt = try sqlite.prepare(r.db, query);
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bind(stmt, 1, project);
    if (status) |state| try sqlite.bind(stmt, 2, @tagName(state));
    var rows: std.ArrayList(Suggestion) = .empty;
    while (try sqlite.step(stmt)) try rows.append(r.arena, try read(r, stmt));
    return rows.items;
}

pub fn get(r: Registry, project: Str, box: ?Box, ref: Str) !Suggestion {
    const match: Str = if (Project.isId(ref)) "id = ?1" else "substr(id, 10, length(?1)) = ?1";
    const scope = if (box) |b| b.filter() else "(sender = ?2 OR recipient = ?2)";
    const query = try r.arena.printSentinel("SELECT " ++ fields ++ ", body FROM suggestions WHERE {s} AND {s} LIMIT 2", .{ match, scope }, 0);
    const stmt = try sqlite.prepare(r.db, query);
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ ref, project });
    if (!try sqlite.step(stmt)) return error.NoSuggestion;
    const item = try read(r, stmt);
    if (try sqlite.step(stmt)) {
        diagnostic(.red, "Multiple suggestions match '{s}'. Use the full ID.", .{ref});
        return error.Ambiguous;
    }
    return item;
}

pub fn header(s: Suggestion, arena: mem.Allocator) !Record {
    return Record.parse(arena, s.id, try Record.render(arena, s.title, s.type, s.properties), "");
}

fn markdown(s: Suggestion, arena: mem.Allocator) !Str {
    var properties = std.Io.Writer.Allocating.init(arena);
    if (s.isLocal()) {
        if (s.source) |id| try properties.writer.print("- SOURCE: {s}\n", .{id});
    } else {
        try properties.writer.print("- ORIGIN: {s}/{s}\n", .{ s.sender, s.source orelse return error.CorruptIndex });
    }
    try properties.writer.print("- SUGGESTION: {s}\n{s}", .{ s.id, s.properties });
    if (s.body.?.len != 0) try properties.writer.print("\n{s}\n", .{mem.trimEnd(u8, s.body.?, "\r\n")});
    return Record.render(arena, s.title, s.type, properties.written());
}

pub fn send(r: Registry, p: Project, proposal: Suggestion, resubmit: bool) !Suggestion {
    _ = try Record.parse(r.arena, proposal.id, try proposal.markdown(r.arena), "");
    const parts = [_]Str{
        proposal.sender, proposal.recipient, proposal.source orelse "", @tagName(proposal.type), proposal.title, proposal.body.?, proposal.properties,
    };
    const fingerprint = try Record.revision(r.arena, try mem.join(r.arena, "\x00", if (proposal.properties.len == 0) parts[0..6] else &parts));
    try sqlite.exec(r.db, "BEGIN IMMEDIATE");
    errdefer sqlite.exec(r.db, "ROLLBACK") catch {};
    if (!proposal.isLocal()) {
        for (try r.projectIds(p)) |target| {
            if (mem.eql(u8, target, proposal.recipient)) break;
        } else return error.NotConnected;
    }

    const lookup = try sqlite.prepare(r.db, "SELECT " ++ fields ++ ", body FROM suggestions WHERE fingerprint = ? ORDER BY rowid DESC LIMIT 1");
    defer _ = sql.sqlite3_finalize(lookup);
    try sqlite.bind(lookup, 1, fingerprint);
    if (try sqlite.step(lookup)) {
        const previous = try read(r, lookup);
        if (previous.status != .withdrawn and !(previous.status == .dismissed and resubmit)) {
            try sqlite.exec(r.db, "COMMIT");
            return previous;
        }
    }

    const insert = try sqlite.prepare(r.db, "INSERT INTO suggestions(id,sender,recipient,source,kind,title,body,fingerprint,properties) VALUES (?,?,?,?,?,?,?,?,?)");
    defer _ = sql.sqlite3_finalize(insert);
    try sqlite.run(insert, .{
        proposal.id, proposal.sender, proposal.recipient, proposal.source, @tagName(proposal.type), proposal.title, proposal.body.?, fingerprint, proposal.properties,
    });
    try sqlite.exec(r.db, "COMMIT");
    return proposal;
}

pub fn finish(r: Registry, project: Str, id: Str, box: Box, reason: ?Str) !Suggestion {
    const update = try r.arena.printSentinel("UPDATE suggestions SET status = ?, reason = ? WHERE status = 'pending' AND id = ? AND {s} RETURNING " ++ fields ++ ", body", .{box.filter()}, 0);
    const stmt = try sqlite.prepare(r.db, update);
    defer _ = sql.sqlite3_finalize(stmt);
    const status: Status = if (box == .inbox) .dismissed else .withdrawn;
    try sqlite.bindAll(stmt, .{ @tagName(status), reason, id, project });
    if (try sqlite.step(stmt)) {
        const result = try read(r, stmt);
        _ = try sqlite.step(stmt);
        return result;
    }
    _ = try get(r, project, box, id);
    return error.NotPending;
}

pub fn accept(r: Registry, p: Project, id: Str) !Suggestion {
    const lock = try p.lockWrite(null);
    defer lock.close(p.io);
    if (!mem.eql(u8, p.id.?, try p.readProjectId("id") orelse "")) return error.WrongCheckout;
    var project = p;
    const opened = if (project.records == null) project.meta.openDir(project.io, "records", .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => null,
        else => return err,
    } else null;
    defer if (opened) |dir| dir.close(project.io);
    if (opened) |dir| project.records = dir;
    const checkout = try Registry.stamp(project);
    var s = blk: {
        try sqlite.exec(r.db, "BEGIN IMMEDIATE");
        errdefer sqlite.exec(r.db, "ROLLBACK") catch {};
        var row = row_blk: {
            const stmt = try sqlite.prepare(r.db, "SELECT " ++ fields ++ ", body, checkout FROM suggestions WHERE id = ? AND recipient = ?");
            defer _ = sql.sqlite3_finalize(stmt);
            try sqlite.bindAll(stmt, .{ id, project.id.? });
            if (!try sqlite.step(stmt)) return error.NoSuggestion;
            if (try sqlite.optionalColumn(stmt, 11)) |key| {
                if (!mem.eql(u8, checkout, key)) return error.WrongCheckout;
            }
            break :row_blk try read(r, stmt);
        };
        switch (row.status) {
            .dismissed, .withdrawn => return error.NotPending,
            .pending => {
                if (try r.acceptance(project, null) == .disabled) return error.AcceptanceDisabled;
                if (row.isLocal() and row.source != null and !try project.hasRecord(row.source.?)) return error.MissingRecord;
                const reserved = try Project.newId(project.arena, project.io);
                const reserve = try sqlite.prepare(r.db, "UPDATE suggestions SET status = 'accepting', record_id = ?, checkout = ? WHERE id = ?");
                defer _ = sql.sqlite3_finalize(reserve);
                try sqlite.run(reserve, .{ reserved, checkout, id });
                row.status = .accepting;
                row.record_id = reserved;
            },
            .accepting, .accepted => {},
        }
        try sqlite.exec(r.db, "COMMIT");
        break :blk row;
    };
    const record_id = s.record_id orelse return error.CorruptIndex;
    if (!Project.isId(record_id)) return error.CorruptIndex;
    if (try project.hasRecord(record_id)) {
        const existing = project.read(record_id) catch |err| if (err == error.InvalidRecord) return error.SuggestionConflict else return err;
        if (!mem.eql(u8, existing.suggestion orelse "", id)) return error.SuggestionConflict;
    } else {
        if (s.status == .accepted) return error.MissingRecord;
        if (try r.acceptance(project, null) == .disabled) return error.AcceptanceDisabled;
        _ = try project.publish(record_id, try s.markdown(project.arena));
    }
    if (s.status == .accepting) {
        errdefer diagnostic(.yellow, "Record {s} exists. Retry 'lorebin accept {s}' in this checkout to finish the registry update.", .{ record_id, id });
        const finish_stmt = try sqlite.prepare(r.db, "UPDATE suggestions SET status = 'accepted' WHERE id = ?");
        defer _ = sql.sqlite3_finalize(finish_stmt);
        try sqlite.run(finish_stmt, .{id});
        s.status = .accepted;
    }
    return s;
}

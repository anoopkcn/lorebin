const Suggestion = @This();
const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Registry = @import("Registry.zig");
const Str = []const u8;

pub const Status = enum { pending, accepting, accepted, dismissed, withdrawn };
pub const Box = enum { inbox, outbox };

id: Str,
sender: Str,
recipient: Str,
source: Str,
type: Record.Kind,
title: Str,
status: Status = .pending,
reason: ?Str = null,
record_id: ?Str = null,
body: ?Str = null,

const fields = "id, sender, recipient, source, kind, title, status, reason, record_id";

fn read(r: Registry, stmt: *sql.sqlite3_stmt) !Suggestion {
    const arena = r.arena;
    return .{
        .id = try sqlite.copyColumn(arena, stmt, 0),
        .sender = try sqlite.copyColumn(arena, stmt, 1),
        .recipient = try sqlite.copyColumn(arena, stmt, 2),
        .source = try sqlite.copyColumn(arena, stmt, 3),
        .type = std.meta.stringToEnum(Record.Kind, try sqlite.column(stmt, 4)) orelse return error.CorruptIndex,
        .title = try sqlite.copyColumn(arena, stmt, 5),
        .status = std.meta.stringToEnum(Status, try sqlite.column(stmt, 6)) orelse return error.CorruptIndex,
        .reason = try sqlite.copyOptionalColumn(arena, stmt, 7),
        .record_id = try sqlite.copyOptionalColumn(arena, stmt, 8),
        .body = try sqlite.copyOptionalColumn(arena, stmt, 9),
    };
}

pub fn list(r: Registry, project: Str, box: Box, all: bool, status: ?Status) ![]const Suggestion {
    const filter: Str = if (status != null) " AND status = ?" else if (all or box == .outbox) "" else " AND status IN ('pending','accepting')";
    const query = try r.arena.printSentinel("SELECT " ++ fields ++ ", NULL FROM suggestions WHERE {s} = ?{s} ORDER BY rowid DESC", .{
        if (box == .inbox) "recipient" else "sender", filter,
    }, 0);
    const stmt = try sqlite.prepare(r.db, query);
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bind(stmt, 1, project);
    if (status) |state| try sqlite.bind(stmt, 2, @tagName(state));
    var rows: std.ArrayList(Suggestion) = .empty;
    while (try sqlite.step(stmt)) try rows.append(r.arena, try read(r, stmt));
    return rows.items;
}

pub fn get(r: Registry, project: Str, box: Box, id: Str) !Suggestion {
    const query = "SELECT " ++ fields ++ ", body FROM suggestions WHERE id = ? AND ";
    const stmt = try sqlite.prepare(r.db, if (box == .inbox) query ++ "recipient = ?" else query ++ "sender = ?");
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bind(stmt, 1, id);
    try sqlite.bind(stmt, 2, project);
    if (!try sqlite.step(stmt)) return error.NoSuggestion;
    return read(r, stmt);
}

pub fn send(r: Registry, p: Project, proposal: Suggestion, resubmit: bool) !Suggestion {
    const fingerprint = try Record.revision(r.arena, try mem.join(r.arena, "\x00", &.{
        proposal.sender, proposal.recipient, proposal.source, @tagName(proposal.type), proposal.title, proposal.body.?,
    }));
    try sqlite.exec(r.db, "BEGIN IMMEDIATE");
    errdefer sqlite.exec(r.db, "ROLLBACK") catch {};
    for (try r.projectIds(p)) |target| {
        if (mem.eql(u8, target, proposal.recipient)) break;
    } else return error.NotConnected;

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

    const insert = try sqlite.prepare(r.db, "INSERT INTO suggestions(id,sender,recipient,source,kind,title,body,fingerprint) VALUES (?,?,?,?,?,?,?,?)");
    defer _ = sql.sqlite3_finalize(insert);
    try sqlite.run(insert, .{
        proposal.id, proposal.sender, proposal.recipient, proposal.source, @tagName(proposal.type), proposal.title, proposal.body.?, fingerprint,
    });
    try sqlite.exec(r.db, "COMMIT");
    return proposal;
}

pub fn finish(r: Registry, project: Str, id: Str, box: Box, reason: ?Str) !Suggestion {
    const update = "UPDATE suggestions SET status = ?, reason = ? WHERE status = 'pending' AND id = ? AND ";
    const stmt = try sqlite.prepare(r.db, if (box == .inbox) update ++ "recipient = ?" else update ++ "sender = ?");
    defer _ = sql.sqlite3_finalize(stmt);
    const status: Status = if (box == .inbox) .dismissed else .withdrawn;
    try sqlite.run(stmt, .{ @tagName(status), reason, id, project });
    const result = try get(r, project, box, id);
    if (sql.sqlite3_changes(r.db) == 0) return error.NotPending;
    return result;
}

const std = @import("std");
const Project = @import("Project.zig");
const index = @import("../search/Index.zig");
const Records = @import("Records.zig");
const State = @import("State.zig");
const Principal = @import("../engine/Eligibility.zig").Principal;
const Replacements = @import("../engine/Replacements.zig");
const Record = @import("../model/Record.zig");
const Standing = Record.Standing;
const Timeline = Record.Timeline;
const Str = []const u8;

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

pub fn bindBases(p: Project, rec: Record, action: *Timeline.Action) !void {
    if (rec.summary.type != .rule) return;
    for (rec.links) |link| {
        if (link.kind != .EXTENDS or link.properties.supersedes) continue;
        const base = try p.read(link.target);
        if (!rec.domain().overrides(base.domain())) continue;
        try action.put(p.arena, try p.arena.print("base.{s}", .{link.target}), try base.statementRevision(p.arena));
    }
}

fn endpoint(s: State, ref: Str) !Record {
    const name = std.mem.sliceTo(ref, '@');
    const id = try s.project.resolve(name);
    const rec = try s.project.read(id);
    try Records.authoritative(s, rec);
    if (name.len != ref.len and !eq(rec.summary.revision, ref[name.len + 1 ..])) return error.StaleRevision;
    if (Record.isUnapproved(rec.summary.status)) return error.InvalidInput;
    return rec;
}

fn fallback(s: State, replacements: Replacements, rec: Record, value: Str) !Str {
    const p = s.project;
    const name = std.mem.sliceTo(value, '@');
    const base = if (eq(value, "block")) null else try endpoint(s, name);
    for (rec.links) |link| {
        if (link.kind != .EXTENDS or link.properties.supersedes) continue;
        const binding = try rec.boundBase(p.arena, link.target) orelse continue;
        const target = base orelse return "block";
        if (!eq(link.target, target.summary.id)) continue;
        if (target.summary.disposition != null or !replacements.isLatest(link.target)) return error.NotReady;
        const rev = if (name.len == value.len) try target.statementRevision(p.arena) else value[name.len + 1 ..];
        if (!eq(binding, rev)) return error.StaleRevision;
        return p.arena.print("{s}@{s}", .{ link.target, rev });
    }
    return error.InvalidInput;
}

pub fn change(s: State, actor: Principal, rec: Record, request: Timeline.Change) !Timeline.Result {
    const p = s.project;
    const op = request.operation;
    const kind = rec.summary.type;
    if (kind == .task or Record.isUnapproved(rec.summary.status)) return error.InvalidInput;
    if (request.due != null or request.changed != null or request.closed != null or request.data != null or request.outcome != null) return error.InvalidInput;
    if ((op == .assess) != (request.note != null) or (op != .withdraw and request.assessment != null)) return error.InvalidInput;
    if (request.fallback != null and (kind != .rule or (op != .hold and op != .withdraw))) return error.InvalidInput;
    if ((op == .hold or op == .withdraw) and request.target.len != 0) return error.InvalidInput;
    if (kind == .rule and actor.role != .owner) return error.RuleOwner;
    if (kind != .rule and (op == .hold or op == .release)) return error.InvalidInput;
    if (op == .assess and kind != .fact) return error.InvalidInput;

    const replacements = try index.replacementHistory(p);
    if (request.assessment == null and (rec.summary.disposition == .withdrawn or !replacements.isLatest(rec.summary.id))) return error.ActionEnded;
    var action = Timeline.Action.event(try Project.newId(p.arena, p.io), @tagName(op), try rec.contentRevision(p.arena), .{
        .actor = actor.name,
        .at = try Record.timestamp(p.arena, p.io),
    });
    try action.put(p.arena, "statement", try rec.statementRevision(p.arena));
    try action.put(p.arena, "reason", request.reason);
    if (request.fallback) |value| try action.put(p.arena, "fallback", try fallback(s, replacements, rec, value));
    switch (op) {
        .assess => {
            if (std.meta.stringToEnum(Standing.Judgment, request.target) == null) return error.InvalidInput;
            const note = try endpoint(s, request.note.?);
            if (note.summary.type != .note) return error.InvalidInput;
            if (note.summary.disposition != null or !replacements.isLatest(note.summary.id)) return error.ActionEnded;
            try action.put(p.arena, "note", try p.arena.print("{s}@{s}", .{ note.summary.id, note.summary.revision }));
            try action.put(p.arena, "note_statement", try note.statementRevision(p.arena));
            try action.put(p.arena, "judgment", request.target);
        },
        .withdraw => {
            if (request.assessment) |id| {
                const prior = Standing.assessment(rec.actions, id) orelse return error.MissingRecord;
                if (actor.role != .owner and !eq(prior.created.actor orelse "", actor.name)) return error.AccessDenied;
                if (Standing.withdrawn(rec.actions, id)) return error.ActionEnded;
                try action.put(p.arena, "statement", prior.get("statement"));
                try action.put(p.arena, "assessment", id);
            } else if (actor.role == .worker) return error.AccessDenied;
        },
        .hold => if (rec.summary.disposition != null) return error.NotReady,
        .release => {
            const hold = Standing.decision(rec.actions) orelse return error.NotReady;
            if (!eq(hold.id, request.target) or !eq(hold.get("statement").?, action.get("statement").?)) return error.StaleRevision;
            try action.put(p.arena, "hold", hold.id);
        },
        else => return error.InvalidInput,
    }
    return .{ .id = action.id, .record = try rec.withAction(p.arena, action) };
}

pub fn assessments(p: Project, rec: Record, conditions: []const Record.model.Condition) ![]const Standing.Assessment {
    var reader: Reader = .{ .project = p };
    return reader.read(rec, conditions);
}

pub const Reader = struct {
    project: Project,
    history: ?Replacements = null,
    notes: std.StringHashMapUnmanaged(?Standing.Endpoint) = .empty,

    fn observation(reader: *Reader, id: Str) !?Standing.Endpoint {
        const p = reader.project;
        const entry = try reader.notes.getOrPut(p.arena, id);
        if (!entry.found_existing) {
            entry.value_ptr.* = null;
            const note = try p.readIfPresent(id) orelse return null;
            if (note.summary.type != .note or Record.isUnapproved(note.summary.status)) return null;
            entry.value_ptr.* = try .fromRecord(p.arena, note, reader.history.?.forId(id).len != 0);
        }
        return entry.value_ptr.*;
    }

    pub fn read(reader: *Reader, rec: Record, conditions: []const Record.model.Condition) ![]const Standing.Assessment {
        if (!rec.hasAssessments()) return &.{};
        const p = reader.project;
        if (reader.history == null) reader.history = try index.replacementHistory(p);
        const history = reader.history.?;
        const fact = try Standing.Endpoint.fromRecord(p.arena, rec, history.forId(rec.summary.id).len != 0);
        var rows: std.ArrayList(Standing.Assessment) = .empty;
        for (rec.actions) |action| {
            if (!eq(action.action, "assess")) continue;
            const ref = Standing.pin(action.get("note").?).?;
            const note = try reader.observation(ref.id);
            const conflict = history.unresolved.contains(rec.summary.id) or history.unresolved.contains(ref.id);
            try rows.append(p.arena, try Standing.inspect(p.arena, fact, action, Standing.withdrawn(rec.actions, action.id), note, conflict, conditions));
        }
        return rows.items;
    }
};

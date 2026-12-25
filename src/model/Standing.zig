const std = @import("std");
const Record = @import("Record.zig");
const Identity = @import("Identity.zig");
const Action = Record.Timeline.Action;
const Condition = Record.model.Condition;
const Str = []const u8;

pub const Disposition = enum { paused, withdrawn, cancelled, unconfirmed };
pub const Judgment = enum { consistent, contrary, inconclusive };
pub const WorkResult = enum { completed, cancelled };
pub const Scope = enum { here, elsewhere, unknown };
pub const Reason = enum { assessment_withdrawn, fact_withdrawn, fact_replaced, fact_revised, note_withdrawn, note_replaced, note_revised, note_unavailable, replacement_conflict };
pub const Assessment = struct {
    id: Str,
    reviewer: Str,
    statement: Str,
    note: Str,
    note_statement: Str,
    judgment: Judgment,
    standing: enum { current, historical, withdrawn, unavailable },
    reasons: []const Reason,
    applicability: ?Scope = null,
};

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

pub fn protected(name: Str) bool {
    return eq(name, "assess") or eq(name, "withdraw") or eq(name, "hold") or eq(name, "release");
}

pub fn pin(ref: Str) ?struct { id: Str, revision: Str } {
    const id, const revision = std.mem.cutScalar(u8, ref, '@') orelse return null;
    if (!Identity.isId(id) or !Record.validRevision(revision)) return null;
    return .{ .id = id, .revision = revision };
}

pub fn assessment(actions: []const Action, id: Str) ?Action {
    for (actions) |action| {
        if (eq(action.id, id) and eq(action.action, "assess")) return action;
    }
    return null;
}

pub fn withdrawn(actions: []const Action, id: Str) bool {
    for (actions) |action| {
        if (eq(action.action, "withdraw") and eq(action.get("assessment") orelse "", id)) return true;
    }
    return false;
}

pub fn decision(actions: []const Action) ?Action {
    var it = std.mem.reverseIterator(actions);
    while (it.next()) |action| {
        if (eq(action.action, "release")) return null;
        if (eq(action.action, "hold") or (eq(action.action, "withdraw") and action.get("assessment") == null)) return action;
    }
    return null;
}

fn taskDisposition(closed: bool, actions: []const Action) !?Disposition {
    var result: ?WorkResult = null;
    for (actions) |a| {
        if (protected(a.action)) return error.InvalidInput;
        if (eq(a.action, "reopen")) result = null;
        if (!eq(a.action, "close") and !eq(a.action, "approve") and !eq(a.action, "review_passed")) continue;
        if (a.completed == null or a.completed.?.outcome != .succeeded) return error.InvalidInput;
        if (a.data.object.get("result")) |value| {
            if (value != .string) return error.InvalidInput;
            result = std.meta.stringToEnum(WorkResult, value.string) orelse return error.InvalidInput;
            if (result == .cancelled and !eq(a.action, "close")) return error.InvalidInput;
        } else result = null;
    }
    if (!closed) return null;
    return switch (result orelse return .unconfirmed) {
        .completed => null,
        .cancelled => .cancelled,
    };
}

pub fn validate(kind: Record.Kind, status: ?Str, actions: []const Action) !?Disposition {
    if (kind == .task) return taskDisposition(eq(status orelse "", "CLOSED"), actions);
    var hold: ?Action = null;
    var state: ?Disposition = null;
    for (actions, 0..) |a, i| {
        if (state != null and eq(a.action, "edit") and a.get("metadata") == null) return error.InvalidInput;
        if (!protected(a.action)) continue;
        const end = a.completed orelse return error.InvalidInput;
        if (a.due != null or a.trigger != null or end.outcome != .succeeded or end.actor == null or !Record.validRevision(a.get("statement") orelse "")) return error.InvalidInput;
        if (end.actor.?.len == 0 or a.started == null or !eq(a.created.actor orelse "", end.actor.?) or !eq(a.created.at, end.at) or
            !eq(a.started.?.actor orelse "", end.actor.?) or !eq(a.started.?.at, end.at)) return error.InvalidInput;
        var fields = a.data.object.iterator();
        while (fields.next()) |field| {
            const key = field.key_ptr.*;
            if (field.value_ptr.* != .string) return error.InvalidInput;
            if (eq(key, "statement") or eq(key, "reason") or eq(key, "fallback") or eq(key, "assessment")) continue;
            if (eq(a.action, "assess") and (eq(key, "note") or eq(key, "note_statement") or eq(key, "judgment"))) continue;
            if (eq(a.action, "release") and eq(key, "hold")) continue;
            return error.InvalidInput;
        }
        if (a.get("fallback")) |value| {
            if (kind != .rule or eq(a.action, "release") or (!eq(value, "block") and pin(value) == null)) return error.InvalidInput;
        }
        if (a.get("assessment")) |target| {
            const prior = assessment(actions[0..i], target) orelse return error.InvalidInput;
            if (kind != .fact or !eq(a.action, "withdraw") or !eq(a.get("statement").?, prior.get("statement").?) or withdrawn(actions[0..i], target)) return error.InvalidInput;
            continue;
        }
        if (state == .withdrawn) return error.InvalidInput;
        if (hold) |active| if (!eq(active.get("statement").?, a.get("statement").?)) return error.InvalidInput;
        if (eq(a.action, "assess")) {
            if (kind != .fact or pin(a.get("note") orelse "") == null or !Record.validRevision(a.get("note_statement") orelse "") or
                std.meta.stringToEnum(Judgment, a.get("judgment") orelse "") == null) return error.InvalidInput;
        } else if (eq(a.action, "withdraw")) {
            state = .withdrawn;
            hold = null;
        } else if (eq(a.action, "hold")) {
            if (kind != .rule or hold != null) return error.InvalidInput;
            hold = a;
            state = .paused;
        } else {
            if (kind != .rule or hold == null or !eq(a.get("hold") orelse "", hold.?.id)) return error.InvalidInput;
            hold = null;
            state = null;
        }
    }
    return state;
}

pub fn scope(fact: []const Condition, note: []const Condition, query: []const Condition) Scope {
    if (Record.model.compare(fact, query) == .changed) return .elsewhere;
    const claim = Record.model.compare(fact, note);
    const question = Record.model.compare(query, note);
    if (claim == .changed or question == .changed) return .elsewhere;
    if (claim == .unknown or question == .unknown or (fact.len == 0 and query.len == 0)) return .unknown;
    return .here;
}

pub const Endpoint = struct {
    statement: Str,
    conditions: []const Condition,
    replaced: bool,
    withdrawn: bool,

    pub fn fromRecord(arena: std.mem.Allocator, rec: Record, replaced: bool) !Endpoint {
        return .{
            .statement = try rec.statementRevision(arena),
            .conditions = rec.conditions,
            .replaced = replaced,
            .withdrawn = rec.summary.disposition == .withdrawn,
        };
    }
};

pub fn inspect(arena: std.mem.Allocator, fact: Endpoint, action: Action, retracted: bool, note: ?Endpoint, conflict: bool, query: []const Condition) !Assessment {
    const statement = action.get("statement").?;
    const observation = action.get("note_statement").?;
    var reasons: std.ArrayList(Reason) = .empty;
    if (retracted) try reasons.append(arena, .assessment_withdrawn);
    if (fact.withdrawn) try reasons.append(arena, .fact_withdrawn);
    if (fact.replaced) try reasons.append(arena, .fact_replaced);
    if (!eq(statement, fact.statement)) try reasons.append(arena, .fact_revised);
    if (note) |n| {
        if (n.withdrawn) try reasons.append(arena, .note_withdrawn);
        if (n.replaced) try reasons.append(arena, .note_replaced);
        if (!eq(observation, n.statement)) try reasons.append(arena, .note_revised);
    }
    const historical = reasons.items.len != 0;
    if (note == null) try reasons.append(arena, .note_unavailable);
    if (conflict) try reasons.append(arena, .replacement_conflict);
    return .{
        .id = action.id,
        .reviewer = action.created.actor.?,
        .statement = statement,
        .note = action.get("note").?,
        .note_statement = observation,
        .judgment = std.meta.stringToEnum(Judgment, action.get("judgment").?).?,
        .standing = if (retracted) .withdrawn else if (historical) .historical else if (note == null or conflict) .unavailable else .current,
        .reasons = reasons.items,
        .applicability = if (reasons.items.len == 0) scope(fact.conditions, note.?.conditions, query) else null,
    };
}

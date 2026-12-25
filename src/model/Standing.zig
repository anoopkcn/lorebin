const std = @import("std");
const Record = @import("Record.zig");
const Identity = @import("Identity.zig");
const Action = Record.Timeline.Action;
const Condition = Record.model.Condition;
const Str = []const u8;

pub const Disposition = enum { paused, withdrawn, cancelled, unavailable };
pub const Judgment = enum { consistent, contrary, inconclusive };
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

pub fn validate(kind: Record.Kind, actions: []const Action) !?Disposition {
    var hold: ?Action = null;
    var state: ?Disposition = null;
    for (actions, 0..) |a, i| {
        if (Record.Timeline.taskAction(a.action) != null) return error.InvalidInput;
        if (state != null and a.publishes()) return error.InvalidInput;
        if (!protected(a.action)) continue;
        if (a.created.actor == null or a.created.actor.?.len == 0) return error.InvalidInput;
        var fields = a.data.object.iterator();
        while (fields.next()) |field| {
            const key = field.key_ptr.*;
            if (field.value_ptr.* != .string) return error.InvalidInput;
            if (eq(key, "reason") or eq(key, "fallback") or eq(key, "assessment")) continue;
            if (eq(a.action, "assess") and (eq(key, "note") or eq(key, "note_statement") or eq(key, "judgment"))) continue;
            if (eq(a.action, "release") and eq(key, "hold")) continue;
            return error.InvalidInput;
        }
        if (a.get("fallback")) |value| {
            if (kind != .rule or eq(a.action, "release") or (!eq(value, "block") and pin(value) == null)) return error.InvalidInput;
        }
        if (a.get("assessment")) |target| {
            const prior = assessment(actions[0..i], target) orelse return error.InvalidInput;
            if (kind != .fact or !eq(a.action, "withdraw") or !a.statement.eql(prior.statement) or withdrawn(actions[0..i], target)) return error.InvalidInput;
            continue;
        }
        if (state == .withdrawn) return error.InvalidInput;
        if (hold) |active| if (!active.statement.eql(a.statement)) return error.InvalidInput;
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

    pub fn fromRecord(rec: Record, replaced: bool) Endpoint {
        return .{
            .statement = rec.statement.bytes,
            .conditions = rec.conditions,
            .replaced = replaced,
            .withdrawn = rec.summary.disposition == .withdrawn,
        };
    }
};

pub fn inspect(arena: std.mem.Allocator, fact: Endpoint, action: Action, retracted: bool, note: ?Endpoint, conflict: bool, query: []const Condition) !Assessment {
    const statement = action.statement.bytes;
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

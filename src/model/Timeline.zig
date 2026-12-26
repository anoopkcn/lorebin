const Timeline = @This();
const std = @import("std");
const model = @import("Memory.zig");
const Record = @import("Record.zig");
const Identity = @import("Identity.zig");
const verification = @import("Check.zig");
const mem = std.mem;
const Str = []const u8;

memory_id: Str,
statement: Record.StatementId,
assessments: ?[]const Standing.Assessment = null,
actions: []const Action,
claim: ?Lease = null,

pub const Lease = struct { id: Str, actor: Str, expires: i64 };

pub const Stamp = struct {
    at: Str,
    actor: ?Str = null,

    fn matches(stamp: Stamp, other: anytype) bool {
        return mem.eql(u8, stamp.at, other.at) and mem.eql(u8, stamp.actor orelse "", other.actor orelse "");
    }
};

pub const Outcome = enum { succeeded, failed, cancelled };

pub const Completion = struct {
    at: Str,
    actor: ?Str = null,
    outcome: Outcome,
};

pub const Trigger = union(enum) {
    changed: model.Condition,
    closed: Str,
};

pub const Source = struct {
    project_id: Str,
    name: ?Str = null,
    record_id: ?Str = null,
    revision: ?Str = null,
};

pub const Action = struct {
    id: Str,
    action: Str,
    statement: Record.StatementId,
    created: Stamp,
    started: ?Stamp = null,
    completed: ?Completion = null,
    due: ?Str = null,
    trigger: ?Trigger = null,
    source: ?Source = null,
    data: std.json.Value = .{ .object = .empty },

    pub const Period = enum { past, present, future };

    pub fn period(a: Action) Period {
        if (a.completed != null) return .past;
        return if (a.started != null) .present else .future;
    }

    pub fn put(a: *Action, arena: mem.Allocator, key: Str, value: ?Str) !void {
        if (value) |v| try a.data.object.put(arena, key, .{ .string = v });
    }

    pub fn get(a: Action, key: Str) ?Str {
        const v = a.data.object.get(key) orelse return null;
        return if (v == .string) v.string else null;
    }

    pub fn publishes(a: Action) bool {
        return mem.eql(u8, a.action, "create") or mem.eql(u8, a.action, "edit");
    }

    pub fn event(id: Str, name: Str, statement: Record.StatementId, stamp: Stamp) Action {
        return .{
            .id = id,
            .action = name,
            .statement = statement,
            .created = stamp,
            .started = stamp,
            .completed = .{ .at = stamp.at, .actor = stamp.actor, .outcome = .succeeded },
        };
    }

    pub fn encode(a: Action, arena: mem.Allocator) !Str {
        var stored = a;
        if (managed(a.action) and a.completed != null and a.completed.?.outcome == .succeeded) {
            stored.started = null;
            stored.completed = null;
        }
        return std.json.Stringify.valueAlloc(arena, stored, .{ .emit_null_optional_fields = false });
    }

    pub fn parse(arena: mem.Allocator, text: Str) !Action {
        var a = std.json.parseFromSliceLeaky(Action, arena, text, .{}) catch return error.InvalidInput;
        if (!model.validName(a.action) or !model.validName(a.id) or !Record.validRevision(a.statement.bytes) or !Record.validTimestamp(a.created.at)) return error.InvalidInput;
        if (managed(a.action)) {
            if (a.due != null or a.trigger != null) return error.InvalidInput;
            if (a.completed) |end| {
                const start = a.started orelse return error.InvalidInput;
                if (!a.created.matches(start) or !a.created.matches(end)) return error.InvalidInput;
                if (end.outcome != .succeeded and !(end.outcome == .failed and mem.eql(u8, a.action, "request_changes"))) return error.InvalidInput;
            } else {
                if (a.started != null) return error.InvalidInput;
                a.started = a.created;
                a.completed = .{ .at = a.created.at, .actor = a.created.actor, .outcome = .succeeded };
            }
        }
        if (a.started) |stamp| if (!Record.validTimestamp(stamp.at) or mem.lessThan(u8, stamp.at, a.created.at)) return error.InvalidInput;
        if (a.completed) |stamp| {
            if (a.started == null and stamp.outcome != .cancelled) return error.InvalidInput;
            if (!Record.validTimestamp(stamp.at) or mem.lessThan(u8, stamp.at, (a.started orelse a.created).at)) return error.InvalidInput;
        }
        if (a.due) |due| if (!validDue(due)) return error.InvalidInput;
        if (a.trigger) |trigger| switch (trigger) {
            .changed => |c| if (!model.validName(c.name) or c.value.len == 0) return error.InvalidInput,
            .closed => |id| if (!Identity.isId(id)) return error.InvalidInput,
        };
        if (a.data != .object) return error.InvalidInput;
        try model.Data.normalize(&a.data, 0);
        return a;
    }

    pub fn readiness(a: Action, now: Str, conditions: []const model.Condition, closed: bool) Readiness {
        const overdue = if (a.due) |due| mem.order(u8, now, due) != .lt else false;
        const trigger = a.trigger orelse return .{ .ready = a.due == null or overdue, .overdue = overdue };
        switch (trigger) {
            .closed => return .{ .ready = closed, .overdue = overdue },
            .changed => |baseline| {
                for (conditions) |c| {
                    if (mem.eql(u8, c.name, baseline.name)) return .{ .ready = !mem.eql(u8, c.value, baseline.value), .overdue = overdue, .current = c.value };
                }
                return .{ .ready = false, .overdue = overdue };
            },
        }
    }
};

pub const Readiness = struct {
    ready: bool,
    overdue: bool,
    current: ?Str = null,

    pub fn reason(state: Readiness, arena: mem.Allocator, action: Action) !Str {
        if (!state.ready) return "overdue, waiting for trigger";
        if (action.trigger) |trigger| switch (trigger) {
            .changed => |c| return arena.print("{s} changed from {s} to {s}", .{ c.name, c.value, state.current.? }),
            .closed => |id| return arena.print("task {s} closed", .{id}),
        };
        return if (action.due) |due| arena.print("due {s}", .{due}) else "ready";
    }
};

pub fn validDue(value: Str) bool {
    return verification.validDate(value) or Record.validTimestamp(value);
}

pub const Change = struct {
    operation: enum { plan, start, complete, cancel, assess, withdraw, hold, release },
    target: Str = "",
    assessment: ?Str = null,
    fallback: ?Str = null,
    reason: ?Str = null,
    due: ?Str = null,
    changed: ?Str = null,
    closed: ?Str = null,
    outcome: ?Outcome = null,
    data: ?Str = null,
    note: ?Str = null,
};

pub const Result = struct { id: Str, record: Record };

pub const Start = struct {
    action: Action,
    stamp: Stamp,

    pub fn prerequisite(start: Start) ?Str {
        const trigger = start.action.trigger orelse return null;
        return if (trigger == .closed) trigger.closed else null;
    }
};

pub const Pending = union(enum) {
    plan: struct { action: Action, after: ?Str },
    start: Start,
    complete: struct { action: Action, note: ?Str },
    cancel: Action,

    pub fn resolve(pending: Pending, arena: mem.Allocator, rec: Record, linked: ?Record, conditions: []const model.Condition) !Result {
        var a = switch (pending) {
            .plan => |plan| plan.action,
            .start => |start| start.action,
            .complete => |completion| completion.action,
            .cancel => |action| action,
        };
        switch (pending) {
            .plan => |plan| if (plan.after != null) {
                const task = linked orelse return error.MissingRecord;
                if (mem.eql(u8, task.summary.id, rec.summary.id) or task.summary.type != .task) return error.InvalidInput;
                a.trigger = .{ .closed = task.summary.id };
            },
            .start => |start| {
                const closed = if (start.prerequisite()) |id| blk: {
                    const task = linked orelse return error.MissingRecord;
                    if (!mem.eql(u8, task.summary.id, id)) return error.InvalidInput;
                    break :blk task.taskHasStatus("CLOSED");
                } else false;
                const state = a.readiness(start.stamp.at, conditions, closed);
                if (!state.ready) return error.PlanWaiting;
                a.started = start.stamp;
                try a.put(arena, "observed", state.current);
            },
            .complete => |completion| if (completion.note != null) {
                const note = linked orelse return error.MissingRecord;
                if (note.summary.type != .note) return error.InvalidInput;
                try a.put(arena, "note", try arena.print("{s}@{s}", .{ note.summary.id, note.recordRevision().bytes }));
            },
            .cancel => {},
        }
        return .{ .id = a.id, .record = try rec.withAction(arena, a) };
    }
};

fn findBaseline(rec: Record, watch: Str) !model.Condition {
    if (mem.findScalar(u8, watch, '=') != null) return model.Condition.parse(watch);
    for (rec.conditions) |condition| if (mem.eql(u8, condition.name, watch)) return condition;
    return error.InvalidInput;
}

fn addData(a: *Action, arena: mem.Allocator, text: Str) !void {
    const data = try model.Data.parse(arena, text);
    var it = data.value.object.iterator();
    while (it.next()) |pair| {
        const key = pair.key_ptr.*;
        if (a.data.object.contains(key) or mem.eql(u8, key, "note") or mem.eql(u8, key, "observed")) return error.InvalidInput;
        try a.data.object.put(arena, key, pair.value_ptr.*);
    }
}

pub fn prepare(arena: mem.Allocator, rec: Record, stamp: Stamp, id: Str, request: Change) !Pending {
    if (Standing.protected(@tagName(request.operation)) or request.fallback != null or request.reason != null or request.assessment != null) return error.InvalidInput;
    const actor = stamp.actor orelse return error.InvalidInput;
    const planning = request.operation == .plan;
    const completing = request.operation == .complete;
    if (!planning and (request.due != null or request.changed != null or request.closed != null)) return error.InvalidInput;
    if (!completing and (request.outcome != null or request.note != null)) return error.InvalidInput;
    if (!planning and !completing and request.data != null) return error.InvalidInput;
    const statement = rec.statement;
    if (planning) {
        if (!model.validName(request.target) or managed(request.target)) return error.InvalidInput;
        if (request.due) |due| if (!validDue(due)) return error.InvalidInput;
        var a = Action{
            .id = id,
            .action = request.target,
            .statement = statement,
            .created = stamp,
            .due = request.due,
        };
        if (request.changed) |watch| {
            if (request.closed != null) return error.InvalidInput;
            a.trigger = .{ .changed = try findBaseline(rec, watch) };
        }
        if (request.data) |text| try addData(&a, arena, text);
        return .{ .plan = .{ .action = a, .after = request.closed } };
    }
    for (rec.actions) |existing| {
        if (!mem.eql(u8, existing.id, request.target)) continue;
        var a = existing;
        if (managed(a.action) or a.completed != null) return error.ActionEnded;
        if (request.operation == .cancel) {
            a.completed = .{ .actor = actor, .at = stamp.at, .outcome = .cancelled };
            return .{ .cancel = a };
        }
        if (!a.statement.eql(statement)) return error.StaleRevision;
        if (a.started) |start| if (!mem.eql(u8, start.actor orelse "", actor)) return error.AlreadyClaimed;
        a.data.object = try a.data.object.clone(arena);
        if (request.operation == .start) {
            if (a.started != null) return error.AlreadyClaimed;
            return .{ .start = .{ .action = a, .stamp = stamp } };
        }
        if (a.started == null) return error.PlanWaiting;
        if (request.outcome == .cancelled) return error.InvalidInput;
        if (request.data) |text| try addData(&a, arena, text);
        a.completed = .{ .actor = actor, .at = stamp.at, .outcome = request.outcome orelse .succeeded };
        return .{ .complete = .{ .action = a, .note = request.note } };
    }
    return error.MissingRecord;
}

pub const TaskAction = enum { submit, approve, review_passed, request_changes, close, reopen };

pub fn taskAction(name: Str) ?TaskAction {
    return std.meta.stringToEnum(TaskAction, name);
}

pub fn managed(name: Str) bool {
    if (Standing.protected(name) or taskAction(name) != null) return true;
    for ([_]Str{ "create", "edit", "metadata", "verified" }) |key| if (mem.eql(u8, name, key)) return true;
    return false;
}

pub fn fromRecord(rec: Record) Timeline {
    return .{ .memory_id = rec.summary.id, .statement = rec.statement, .actions = rec.actions };
}

pub fn edit(arena: mem.Allocator, rec: Record, id: Str, stamp: Stamp) !Action {
    return .event(id, "edit", try rec.statementAt(arena, id), stamp);
}

pub fn creation(arena: mem.Allocator, rec: Record, actor: ?Str) !Action {
    var a = Action.event(rec.summary.id, "create", rec.statement, .{ .at = rec.summary.created, .actor = actor });
    const execution = rec.content.execution;
    inline for (@typeInfo(model.Execution).@"struct".field_names) |key| {
        if (@field(execution, key)) |v| try a.data.object.put(arena, key, .{ .string = v });
    }
    for (rec.links) |link| if (link.kind == .ORIGIN) {
        const ref = Identity.qualified(link.target) orelse continue;
        var name: ?Str = null;
        for (rec.properties) |prop| if (mem.eql(u8, prop.key, "SENDER")) {
            name = prop.value;
        };
        a.source = .{ .project_id = ref.project, .record_id = ref.id, .revision = link.properties.revision, .name = name };
        break;
    };
    return a;
}

pub const Standing = struct {
    const Condition = model.Condition;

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
        return mem.eql(u8, a, b);
    }

    pub fn protected(name: Str) bool {
        return eq(name, "assess") or eq(name, "withdraw") or eq(name, "hold") or eq(name, "release");
    }

    pub fn pin(ref: Str) ?struct { id: Str, revision: Str } {
        const id, const revision = mem.cutScalar(u8, ref, '@') orelse return null;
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
        var it = mem.reverseIterator(actions);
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
            if (taskAction(a.action) != null) return error.InvalidInput;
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
        if (model.compare(fact, query) == .changed) return .elsewhere;
        const claim = model.compare(fact, note);
        const question = model.compare(query, note);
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

    pub fn inspect(arena: mem.Allocator, fact: Endpoint, action: Action, retracted: bool, note: ?Endpoint, conflict: bool, query: []const Condition) !Assessment {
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
};

test "a plan survives timeline activity and preserves CRLF, unknown fields and a fenced example" {
    const testing = std.testing;
    var scratch = std.heap.ArenaAllocator.init(testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const header = "# Memory\r\n\r\n- TYPE: fact\r\n- CREATED: 2026-01-01T00:00:00.000Z\r\n- CUSTOM: untouched\r\n";
    const body = "\r\nKeep this.\r\n\r\n\x60\x60\x60md\r\n- ACTION: example\r\n## Example\r\n\x60\x60\x60\r\n";
    const draft = try Record.parse(arena, "aaaaaaaaaaaa", header ++ body, null);
    const original = try draft.withAction(arena, try creation(arena, draft, "alice"));
    const content = original.statement;
    const stamp = Stamp{ .at = "2026-01-02T00:00:00.000Z", .actor = "alice" };
    const plan = try prepare(arena, original, stamp, "check", .{ .operation = .plan, .target = "verify", .changed = "tool.zig=1" });
    const planned = (try plan.resolve(arena, original, null, &.{})).record;
    try testing.expect(!planned.recordRevision().eql(original.recordRevision()));
    try testing.expect(content.eql(planned.statement));
    try testing.expect(mem.startsWith(u8, planned.text, header ++ "- ACTION: "));
    try testing.expect(mem.endsWith(u8, planned.text, "\r\n" ++ body));
    try testing.expectEqual(1, planned.unknown.len);
    try testing.expectEqual(2, planned.actions.len);
    const start = try prepare(arena, planned, stamp, "check", .{ .operation = .start, .target = "check" });
    try testing.expectError(error.PlanWaiting, start.resolve(arena, planned, null, &.{}));
    const started = (try start.resolve(arena, planned, null, &.{.{ .name = "tool.zig", .value = "2" }})).record;
    try testing.expect(content.eql(started.statement));
    try testing.expect(!started.recordRevision().eql(planned.recordRevision()));
    try testing.expectEqualStrings("2", started.actions[1].get("observed").?);
    try testing.expectEqual(null, planned.actions[1].get("observed"));
    const changed = try Record.parse(arena, started.summary.id, try started.edited(arena, .{ .title = "Changed" }), null);
    try testing.expect(!content.eql(changed.statement));
    try testing.expectError(error.StaleRevision, prepare(arena, changed, stamp, "check", .{ .operation = .complete, .target = "check" }));
    const cancel = try prepare(arena, changed, stamp, "check", .{ .operation = .cancel, .target = "check" });
    const cancelled = (try cancel.resolve(arena, changed, null, &.{})).record;
    try testing.expectEqual(Outcome.cancelled, cancelled.actions[1].completed.?.outcome);
}

test "a closed trigger accepts only the task named when the action was planned" {
    const testing = std.testing;
    var scratch = std.heap.ArenaAllocator.init(testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const header = "# Memory\n\n- TYPE: task\n- CREATED: 2026-01-01T00:00:00.000Z\n";
    const draft = try Record.parse(arena, "aaaaaaaaaaaa", header ++ "- STATUS: OPEN\n", null);
    const original = try draft.withAction(arena, try creation(arena, draft, "alice"));
    const work = try Record.parse(arena, "bbbbbbbbbbbb", header ++ "- STATUS: OPEN\n", null);
    const task = try work.withAction(arena, try creation(arena, work, "alice"));
    var finish = Action.event("done", "close", task.statement, .{ .at = task.summary.created, .actor = "alice" });
    try finish.put(arena, "result", "completed");
    const closed = try task.withAction(arena, finish);
    const other = try Record.parse(arena, "cccccccccccc", closed.text, null);
    const stamp = Stamp{ .at = "2026-01-02T00:00:00.000Z", .actor = "alice" };
    const plan = try prepare(arena, original, stamp, "check", .{ .operation = .plan, .target = "verify", .closed = task.summary.id });
    const planned = (try plan.resolve(arena, original, task, &.{})).record;
    const start = try prepare(arena, planned, stamp, "check", .{ .operation = .start, .target = "check" });
    try testing.expectError(error.MissingRecord, start.resolve(arena, planned, null, &.{}));
    try testing.expectError(error.InvalidInput, start.resolve(arena, planned, other, &.{}));
    try testing.expectError(error.PlanWaiting, start.resolve(arena, planned, task, &.{}));
    const started = (try start.resolve(arena, planned, closed, &.{})).record;
    try testing.expectEqual(Action.Period.present, started.actions[1].period());
}

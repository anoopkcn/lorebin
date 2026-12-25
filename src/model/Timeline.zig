const Timeline = @This();
const std = @import("std");
const model = @import("Memory.zig");
const Record = @import("Record.zig");
const Identity = @import("Identity.zig");
const verification = @import("Check.zig");
const mem = std.mem;
const Str = []const u8;

memory_id: Str,
statement: Str,
assessments: ?[]const Record.Standing.Assessment = null,
revision: Str,
actions: []const Action,
claim: ?Lease = null,

pub const Lease = struct { id: Str, actor: Str, expires: i64 };

pub const Stamp = struct {
    at: Str,
    actor: ?Str = null,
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
    revision: Str,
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

    pub fn matches(a: Action, revision: Record.ContentRevision) bool {
        return Record.ContentRevision.init(a.revision).eql(revision);
    }

    pub fn event(id: Str, name: Str, revision: Record.ContentRevision, stamp: Stamp) Action {
        return .{
            .id = id,
            .action = name,
            .revision = revision.bytes,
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
        if (!model.validName(a.action) or !model.validName(a.id) or !Record.validRevision(a.revision) or !Record.validTimestamp(a.created.at)) return error.InvalidInput;
        if (managed(a.action) and a.completed == null) {
            if (a.started != null or a.due != null or a.trigger != null) return error.InvalidInput;
            a.started = a.created;
            a.completed = .{ .at = a.created.at, .actor = a.created.actor, .outcome = .succeeded };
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
    if (Record.Standing.protected(@tagName(request.operation)) or request.fallback != null or request.reason != null or request.assessment != null) return error.InvalidInput;
    const actor = stamp.actor orelse return error.InvalidInput;
    const planning = request.operation == .plan;
    const completing = request.operation == .complete;
    if (!planning and (request.due != null or request.changed != null or request.closed != null)) return error.InvalidInput;
    if (!completing and (request.outcome != null or request.note != null)) return error.InvalidInput;
    if (!planning and !completing and request.data != null) return error.InvalidInput;
    const revision = try rec.contentRevision(arena);
    if (planning) {
        if (!model.validName(request.target) or managed(request.target)) return error.InvalidInput;
        if (request.due) |due| if (!validDue(due)) return error.InvalidInput;
        var a = Action{
            .id = id,
            .action = request.target,
            .revision = revision.bytes,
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
        if (!a.matches(revision)) return error.StaleRevision;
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

pub fn managed(name: Str) bool {
    if (Record.Standing.protected(name)) return true;
    for ([_]Str{ "create", "edit", "submit", "approve", "review_passed", "request_changes", "close", "reopen", "verified" }) |key| if (mem.eql(u8, name, key)) return true;
    return false;
}

pub fn fromRecord(arena: mem.Allocator, rec: Record) !Timeline {
    const rev = try rec.contentRevision(arena);
    var timeline = Timeline{ .memory_id = rec.summary.id, .statement = try rec.statementRevision(arena), .revision = rev.bytes, .actions = rec.actions };
    if (rec.actions.len > 0 and mem.eql(u8, rec.actions[0].action, "create")) return timeline;
    const actions = try arena.alloc(Action, rec.actions.len + 1);
    actions[0] = try creation(arena, rec, null);
    @memcpy(actions[1..], rec.actions);
    timeline.actions = actions;
    return timeline;
}

pub fn creation(arena: mem.Allocator, rec: Record, actor: ?Str) !Action {
    var a = Action.event("create", "create", try rec.contentRevision(arena), .{ .at = rec.summary.created, .actor = actor });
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

test "a plan survives timeline activity and preserves CRLF, unknown fields and a fenced example" {
    const testing = std.testing;
    var scratch = std.heap.ArenaAllocator.init(testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const header = "# Memory\r\n\r\n- TYPE: fact\r\n- CREATED: 2026-01-01T00:00:00.000Z\r\n- CUSTOM: untouched\r\n";
    const body = "\r\nKeep this.\r\n\r\n\x60\x60\x60md\r\n- ACTION: example\r\n## Example\r\n\x60\x60\x60\r\n";
    const original = try Record.parse(arena, "aaaaaaaaaaaa", header ++ body, null);
    const content = try original.contentRevision(arena);
    const stamp = Stamp{ .at = "2026-01-02T00:00:00.000Z", .actor = "alice" };
    const plan = try prepare(arena, original, stamp, "check", .{ .operation = .plan, .target = "verify", .changed = "tool.zig=1" });
    const planned = (try plan.resolve(arena, original, null, &.{})).record;
    try testing.expect(!planned.recordRevision().eql(original.recordRevision()));
    try testing.expect(content.eql(try planned.contentRevision(arena)));
    try testing.expect(mem.startsWith(u8, planned.text, header ++ "- ACTION: "));
    try testing.expect(mem.endsWith(u8, planned.text, "\r\n" ++ body));
    try testing.expectEqual(1, planned.unknown.len);
    try testing.expectEqual(1, planned.actions.len);
    const start = try prepare(arena, planned, stamp, "check", .{ .operation = .start, .target = "check" });
    try testing.expectError(error.PlanWaiting, start.resolve(arena, planned, null, &.{}));
    const started = (try start.resolve(arena, planned, null, &.{.{ .name = "tool.zig", .value = "2" }})).record;
    try testing.expect(content.eql(try started.contentRevision(arena)));
    try testing.expect(!started.recordRevision().eql(planned.recordRevision()));
    try testing.expectEqualStrings("2", started.actions[0].get("observed").?);
    try testing.expectEqual(null, planned.actions[0].get("observed"));
    const changed = try Record.parse(arena, started.summary.id, try started.edited(arena, .{ .title = "Changed" }), null);
    try testing.expect(!content.eql(try changed.contentRevision(arena)));
    try testing.expectError(error.StaleRevision, prepare(arena, changed, stamp, "check", .{ .operation = .complete, .target = "check" }));
    const cancel = try prepare(arena, changed, stamp, "check", .{ .operation = .cancel, .target = "check" });
    const cancelled = (try cancel.resolve(arena, changed, null, &.{})).record;
    try testing.expectEqual(Outcome.cancelled, cancelled.actions[0].completed.?.outcome);
}

test "a closed trigger accepts only the task named when the action was planned" {
    const testing = std.testing;
    var scratch = std.heap.ArenaAllocator.init(testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const header = "# Memory\n\n- TYPE: task\n- CREATED: 2026-01-01T00:00:00.000Z\n";
    const original = try Record.parse(arena, "aaaaaaaaaaaa", header ++ "- STATUS: OPEN\n", null);
    const task = try Record.parse(arena, "bbbbbbbbbbbb", header ++ "- STATUS: OPEN\n", null);
    const closed = try Record.parse(arena, task.summary.id, header ++ "- STATUS: CLOSED\n", null);
    const other = try Record.parse(arena, "cccccccccccc", closed.text, null);
    const stamp = Stamp{ .at = "2026-01-02T00:00:00.000Z", .actor = "alice" };
    const plan = try prepare(arena, original, stamp, "check", .{ .operation = .plan, .target = "verify", .closed = task.summary.id });
    const planned = (try plan.resolve(arena, original, task, &.{})).record;
    const start = try prepare(arena, planned, stamp, "check", .{ .operation = .start, .target = "check" });
    try testing.expectError(error.MissingRecord, start.resolve(arena, planned, null, &.{}));
    try testing.expectError(error.InvalidInput, start.resolve(arena, planned, other, &.{}));
    try testing.expectError(error.PlanWaiting, start.resolve(arena, planned, task, &.{}));
    const started = (try start.resolve(arena, planned, closed, &.{})).record;
    try testing.expectEqual(Action.Period.present, started.actions[0].period());
}

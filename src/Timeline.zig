const Timeline = @This();
const std = @import("std");
const model = @import("model.zig");
const Record = @import("Record.zig");
const Project = @import("Project.zig");
const verification = @import("verification.zig");
const mem = std.mem;
const Str = []const u8;

memory_id: Str,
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

    pub fn event(id: Str, name: Str, revision: Str, stamp: Stamp) Action {
        return .{
            .id = id,
            .action = name,
            .revision = revision,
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
            .closed => |id| if (!Project.isId(id)) return error.InvalidInput,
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
    operation: enum { plan, start, complete, cancel },
    target: Str,
    due: ?Str = null,
    changed: ?Str = null,
    closed: ?Str = null,
    outcome: ?Outcome = null,
    data: ?Str = null,
    note: ?Str = null,
};

pub const Result = struct { id: Str, record: Record };

pub fn change(p: Project, rec: Record, actor: Str, request: Change, conditions: []const model.Condition) !Result {
    const arena = p.arena;
    const planning = request.operation == .plan;
    const completing = request.operation == .complete;
    if (!planning and (request.due != null or request.changed != null or request.closed != null)) return error.InvalidInput;
    if (!completing and (request.outcome != null or request.note != null)) return error.InvalidInput;
    if (!planning and !completing and request.data != null) return error.InvalidInput;
    const revision = try rec.contentRevision(arena);
    const stamp = Stamp{ .at = try Record.timestamp(arena, p.io), .actor = actor };
    if (planning) {
        if (!model.validName(request.target) or managed(request.target)) return error.InvalidInput;
        if (request.due) |due| if (!validDue(due)) return error.InvalidInput;
        var a = Action{
            .id = try Project.newId(arena, p.io),
            .action = request.target,
            .revision = revision,
            .created = stamp,
            .due = request.due,
        };
        if (request.changed) |watch| {
            if (request.closed != null) return error.InvalidInput;
            if (mem.findScalar(u8, watch, '=') != null) {
                a.trigger = .{ .changed = try model.Condition.parse(watch) };
            } else {
                for (rec.conditions) |c| if (mem.eql(u8, c.name, watch)) {
                    a.trigger = .{ .changed = c };
                    break;
                } else continue;
                if (a.trigger == null) return error.InvalidInput;
            }
        }
        if (request.closed) |ref| {
            const id = try p.resolve(ref);
            if (mem.eql(u8, id, rec.summary.id) or (try p.read(id)).summary.type != .task) return error.InvalidInput;
            a.trigger = .{ .closed = id };
        }
        if (request.data) |text| {
            a.data = (try model.Data.parse(arena, text)).value;
            if (a.data.object.contains("note") or a.data.object.contains("observed")) return error.InvalidInput;
        }
        return .{ .id = a.id, .record = try rec.withAction(arena, a) };
    }
    for (rec.actions) |existing| {
        if (!mem.eql(u8, existing.id, request.target)) continue;
        var a = existing;
        if (managed(a.action) or a.completed != null) return error.ActionEnded;
        if (request.operation != .cancel and !mem.eql(u8, a.revision, revision)) return error.StaleRevision;
        if (a.started) |start| if (request.operation != .cancel and !mem.eql(u8, start.actor orelse "", actor)) return error.AlreadyClaimed;
        switch (request.operation) {
            .plan => unreachable,
            .start => {
                if (a.started != null) return error.AlreadyClaimed;
                const closed = if (a.trigger != null and a.trigger.? == .closed) (try p.read(a.trigger.?.closed)).taskHasStatus("CLOSED") else false;
                if (!a.readiness(stamp.at, conditions, closed).ready) return error.PlanWaiting;
                a.started = stamp;
                for (conditions) |condition| {
                    if (a.trigger != null and a.trigger.? == .changed and mem.eql(u8, condition.name, a.trigger.?.changed.name)) try a.data.object.put(arena, "observed", .{ .string = condition.value });
                }
            },
            .complete, .cancel => {
                if (completing and a.started == null) return error.PlanWaiting;
                if (request.outcome == .cancelled) return error.InvalidInput;
                if (request.data) |text| {
                    const data = try model.Data.parse(arena, text);
                    var it = data.value.object.iterator();
                    while (it.next()) |pair| {
                        if (a.data.object.contains(pair.key_ptr.*) or mem.eql(u8, pair.key_ptr.*, "note") or mem.eql(u8, pair.key_ptr.*, "observed")) return error.InvalidInput;
                        try a.data.object.put(arena, pair.key_ptr.*, pair.value_ptr.*);
                    }
                }
                if (request.note) |ref| {
                    const note = try p.read(try p.resolve(ref));
                    if (note.summary.type != .note) return error.InvalidInput;
                    try a.data.object.put(arena, "note", .{ .string = try arena.print("{s}@{s}", .{ note.summary.id, note.summary.revision }) });
                }
                a.completed = .{ .actor = actor, .at = stamp.at, .outcome = if (completing) request.outcome orelse .succeeded else .cancelled };
            },
        }
        return .{ .id = a.id, .record = try rec.withAction(arena, a) };
    }
    return error.MissingRecord;
}

pub fn managed(name: Str) bool {
    for ([_]Str{ "create", "edit", "submit", "approve", "review_passed", "request_changes", "close", "reopen", "verified" }) |key| if (mem.eql(u8, name, key)) return true;
    return false;
}

pub fn fromRecord(arena: mem.Allocator, rec: Record) !Timeline {
    const rev = try rec.contentRevision(arena);
    const timeline = Timeline{ .memory_id = rec.summary.id, .revision = rev, .actions = rec.actions };
    if (rec.actions.len > 0 and mem.eql(u8, rec.actions[0].action, "create")) return timeline;
    const actions = try arena.alloc(Action, rec.actions.len + 1);
    actions[0] = try creation(arena, rec, null);
    @memcpy(actions[1..], rec.actions);
    return .{ .memory_id = rec.summary.id, .revision = rev, .actions = actions };
}

pub fn creation(arena: mem.Allocator, rec: Record, actor: ?Str) !Action {
    var a = Action.event("create", "create", try rec.contentRevision(arena), .{ .at = rec.summary.created, .actor = actor });
    const execution = rec.content.execution;
    inline for (@typeInfo(model.Execution).@"struct".field_names) |key| {
        if (@field(execution, key)) |v| try a.data.object.put(arena, key, .{ .string = v });
    }
    for (rec.links) |link| if (link.kind == .ORIGIN) {
        const ref = Project.qualified(link.target) orelse continue;
        var name: ?Str = null;
        for (rec.properties) |prop| if (mem.eql(u8, prop.key, "SENDER")) {
            name = prop.value;
        };
        a.source = .{ .project_id = ref.project, .record_id = ref.id, .revision = link.properties.revision, .name = name };
        break;
    };
    return a;
}

const Eligibility = @This();
const std = @import("std");
const Record = @import("../model/Record.zig");
const Workflow = @import("../model/Workflow.zig");
const Str = []const u8;

pub const Authority = union(enum) {
    unclaimed,
    claim: Str,

    pub fn require(authority: Authority, active: ?Str) !void {
        switch (authority) {
            .unclaimed => if (active != null) return error.AlreadyClaimed,
            .claim => |id| if (!std.mem.eql(u8, active orelse return error.StaleClaim, id)) return error.StaleClaim,
        }
    }
};

pub const Recovery = enum { create, replace, remove, done };

pub fn recover(base: ?Record.RecordRevision, current: ?Record.RecordRevision, target: ?Record.RecordRevision) !Recovery {
    if (current) |actual| {
        if (target) |desired| if (desired.eql(actual)) return .done;
        if (base == null or !base.?.eql(actual)) return error.PendingConflict;
        return if (target == null) .remove else .replace;
    }
    if (target == null) return .done;
    if (base != null) return error.PendingConflict;
    return .create;
}

pub const Role = enum { reader, worker, editor, owner };
pub const Principal = struct { name: Str, role: Role = .owner };
pub const Claim = struct {
    id: Str,
    task: Str,
    actor: Str,
    number: i64,
    expires: i64,
    status: Str,
    revision: Str,
    reason: ?Str = null,
};

pub const Actions = struct {
    pub const Name = enum {
        claim,
        renew,
        add,
        release,
        finish,
        accept,
        request_changes,
        reopen,

        pub fn jsonParse(arena: std.mem.Allocator, source: anytype, options: std.json.ParseOptions) !Name {
            const text = try std.json.innerParse(Str, arena, source, options);
            if (std.mem.eql(u8, text, "report")) return .add;
            return std.meta.stringToEnum(Name, text) orelse error.InvalidEnumTag;
        }
    };
    pub const Block = struct { action: Name, reason: Str };
    available_actions: []const Name = &.{},
    blocked_actions: []const Block = &.{},

    pub fn add(a: *Actions, arena: std.mem.Allocator, name: Name, reason: ?Str) !void {
        if (reason) |why| {
            a.blocked_actions = try std.mem.concat(arena, Block, &.{ a.blocked_actions, &.{.{ .action = name, .reason = why }} });
        } else {
            a.available_actions = try std.mem.concat(arena, Name, &.{ a.available_actions, &.{name} });
        }
    }
};

pub const Operation = enum {
    ready,
    named_claim,
    implementation_poll,
    review_claim,
    approval,
    attention,

    pub fn claim(named: bool, review: bool) Operation {
        if (review) return .review_claim;
        return if (named) .named_claim else .implementation_poll;
    }
};

pub const Decision = enum {
    eligible,
    active_claim,
    blocked,
    closed,
    awaiting_approval,
    no_submission,
    wrong_queue,
    self_review,
    insufficient_role,

    pub fn require(decision: Decision) !void {
        switch (decision) {
            .eligible => {},
            .insufficient_role => return error.AccessDenied,
            else => return error.NotReady,
        }
    }
};

workflow: Workflow,
blocked: bool,
lease_expires: ?i64 = null,

pub fn decide(task: Eligibility, actor: Principal, operation: Operation, now: i64) Decision {
    if (operation != .ready and actor.role == .reader) return .insufficient_role;
    if (task.lease_expires) |expires| if (expires > now) return .active_claim;
    if (task.blocked) return .blocked;
    const phase = task.workflow.phase();
    switch (operation) {
        .approval => return approval(task.workflow, actor),
        .attention => {
            if (phase == .submitted) return approval(task.workflow, actor);
            if (phase != .review) return .no_submission;
        },
        .implementation_poll => if (phase == .review) return .wrong_queue,
        .review_claim => if (phase != .review) return .wrong_queue,
        .ready, .named_claim => {},
    }
    return work(task.workflow, actor.name);
}

fn work(flow: Workflow, actor: Str) Decision {
    return switch (flow.phase()) {
        .implementation, .changes_requested => .eligible,
        .review => if (flow.canReview(actor)) .eligible else .self_review,
        .submitted => .awaiting_approval,
        .completed, .cancelled, .unavailable => .closed,
    };
}

fn approval(flow: Workflow, actor: Principal) Decision {
    if (actor.role == .reader or actor.role == .worker) return .insufficient_role;
    return if (flow.phase() == .submitted) .eligible else .no_submission;
}

pub fn requireFinish(flow: Workflow, actor: Str, blocked: bool) !void {
    if (blocked) return error.NotReady;
    try work(flow, actor).require();
}

pub fn requireApproval(flow: Workflow, actor: Principal, blocked: bool) !void {
    if (blocked) return error.NotReady;
    try approval(flow, actor).require();
}

pub const Active = struct {
    const Lease = struct { expires: i64, claim: ?Claim = null };
    now: i64,
    leases: std.StringArrayHashMapUnmanaged(Lease) = .empty,

    pub fn claim(active: *const Active, id: Str) ?Claim {
        const lease = active.leases.get(id) orelse return null;
        return lease.claim;
    }

    pub fn decision(active: *const Active, id: Str, flow: Workflow, blocked: bool, actor: Principal, operation: Operation) Decision {
        const task: Eligibility = .{
            .workflow = flow,
            .blocked = blocked,
            .lease_expires = if (active.leases.get(id)) |lease| lease.expires else null,
        };
        return task.decide(actor, operation, active.now);
    }
};

pub const Filter = struct {
    actor: Principal,
    active: *const Active,
    operation: ?Operation = null,
    id: ?Str = null,
    blocked_only: bool = false,
    mine: bool = false,

    pub fn includes(filter: Filter, id: Str, blocked: bool, flow: Workflow) bool {
        if (filter.id) |expected| if (!std.mem.eql(u8, expected, id)) return false;
        if (filter.blocked_only and !blocked) return false;
        if (filter.mine) {
            const lease = filter.active.claim(id) orelse return false;
            if (!std.mem.eql(u8, lease.actor, filter.actor.name)) return false;
        }
        const operation = filter.operation orelse return true;
        return filter.active.decision(id, flow, blocked, filter.actor, operation) == .eligible;
    }
};

test "a review is available to a different worker at the exact lease boundary" {
    const expect = std.testing.expectEqual;
    const author: Principal = .{ .name = "alice", .role = .worker };
    const reviewer: Principal = .{ .name = "bob", .role = .worker };
    const reader: Principal = .{ .name = "reader", .role = .reader };
    const submission: Workflow.Submission = .{ .id = "submit", .statement = .init("rev"), .implementer = author.name };
    const flow: Workflow = .{ .review = .independent, .state = .{ .review = .{ .submission = submission } } };
    var task: Eligibility = .{ .workflow = flow, .blocked = false, .lease_expires = 50 };
    for ([_]Operation{ .ready, .named_claim, .review_claim, .attention }) |operation| {
        try expect(Decision.active_claim, task.decide(reviewer, operation, 49));
        try expect(Decision.eligible, task.decide(reviewer, operation, 50));
        try expect(Decision.self_review, task.decide(author, operation, 50));
    }
    try expect(Decision.wrong_queue, task.decide(reviewer, .implementation_poll, 50));
    try expect(Decision.eligible, task.decide(reader, .ready, 50));
    try expect(Decision.insufficient_role, task.decide(reader, .named_claim, 50));
    try expect(Decision.insufficient_role, task.decide(reader, .attention, 50));
    task.blocked = true;
    try expect(Decision.blocked, task.decide(reviewer, .named_claim, 50));
    try std.testing.expectError(error.NotReady, requireFinish(flow, reviewer.name, true));
    try std.testing.expectError(error.NotReady, requireFinish(flow, author.name, false));
    try requireFinish(flow, reviewer.name, false);
}

test "approval, implementation and reopening keep separate eligibility" {
    const expect = std.testing.expectEqual;
    const editor: Principal = .{ .name = "editor", .role = .editor };
    const worker: Principal = .{ .name = "worker", .role = .worker };
    const submission: Workflow.Submission = .{ .id = "submit", .statement = .init("rev"), .implementer = worker.name };
    var task: Eligibility = .{ .workflow = .{ .review = .human, .state = .{ .submitted = submission } }, .blocked = false };
    try expect(Decision.awaiting_approval, task.decide(editor, .named_claim, 10));
    try expect(Decision.eligible, task.decide(editor, .attention, 10));
    try expect(Decision.insufficient_role, task.decide(worker, .attention, 10));
    try std.testing.expectError(error.NotReady, requireApproval(task.workflow, editor, true));
    try std.testing.expectError(error.AccessDenied, requireApproval(task.workflow, worker, false));
    try requireApproval(task.workflow, editor, false);
    task.workflow = .{ .state = .cancelled, .result = .cancelled };
    try expect(Decision.closed, task.decide(worker, .ready, 10));
    for ([_]Workflow.State{ .implementation, .changes_requested }) |state| {
        task.workflow.state = state;
        try expect(Decision.eligible, task.decide(worker, .implementation_poll, 10));
        try expect(Decision.eligible, task.decide(worker, .named_claim, 10));
        try expect(Decision.wrong_queue, task.decide(worker, .review_claim, 10));
        try expect(Decision.no_submission, task.decide(editor, .attention, 10));
    }
}

test "a claimed record requires its active claim" {
    const testing = std.testing;
    const owner: Authority = .{ .claim = "a" };
    try owner.require("a");
    try testing.expectError(error.StaleClaim, owner.require("b"));
    try testing.expectError(error.StaleClaim, owner.require(null));
    try testing.expectError(error.AlreadyClaimed, Authority.require(.unclaimed, "a"));
    try Authority.require(.unclaimed, null);
}

test "recovery distinguishes prior publication, safe replay and conflicts" {
    const testing = std.testing;
    const old = Record.RecordRevision.init("old");
    const next = Record.RecordRevision.init("new");
    try testing.expectEqual(.create, try recover(null, null, next));
    try testing.expectEqual(.replace, try recover(old, old, next));
    try testing.expectEqual(.remove, try recover(old, old, null));
    try testing.expectEqual(.done, try recover(old, null, null));
    try testing.expectEqual(.done, try recover(null, next, next));
    try testing.expectEqual(.done, try recover(old, next, next));
    try testing.expectError(error.PendingConflict, recover(null, old, next));
    try testing.expectError(error.PendingConflict, recover(old, null, next));
    try testing.expectError(error.PendingConflict, recover(old, next, null));
}

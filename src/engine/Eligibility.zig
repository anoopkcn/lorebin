const Eligibility = @This();
const std = @import("std");
const Workflow = @import("../model/Workflow.zig");
const Str = []const u8;

pub const Role = enum { reader, worker, editor, owner };
pub const Principal = struct { name: Str, role: Role = .owner };
pub const Attempt = struct {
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
    pub const Name = enum { claim, renew, report, release, finish, accept, request_changes, reopen };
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

    pub fn needsReview(operation: Operation) bool {
        return switch (operation) {
            .attention, .approval, .review_claim => true,
            .ready, .named_claim, .implementation_poll => false,
        };
    }
};

pub const Decision = enum {
    eligible,
    active_claim,
    blocked,
    completed,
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
        .completed, .cancelled, .unconfirmed => .completed,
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
    const Lease = struct { expires: i64, attempt: ?Attempt = null };
    now: i64,
    leases: std.StringArrayHashMapUnmanaged(Lease) = .empty,

    pub fn attempt(active: *const Active, id: Str) ?Attempt {
        const lease = active.leases.get(id) orelse return null;
        return lease.attempt;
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
            const lease = filter.active.attempt(id) orelse return false;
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
    const submission: Workflow.Submission = .{ .id = "submit", .revision = .init("rev"), .implementer = author.name };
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
    const submission: Workflow.Submission = .{ .id = "submit", .revision = .init("rev"), .implementer = worker.name };
    var task: Eligibility = .{ .workflow = .{ .review = .human, .state = .{ .submitted = submission } }, .blocked = false };
    try expect(Decision.awaiting_approval, task.decide(editor, .named_claim, 10));
    try expect(Decision.eligible, task.decide(editor, .attention, 10));
    try expect(Decision.insufficient_role, task.decide(worker, .attention, 10));
    try std.testing.expectError(error.NotReady, requireApproval(task.workflow, editor, true));
    try std.testing.expectError(error.AccessDenied, requireApproval(task.workflow, worker, false));
    try requireApproval(task.workflow, editor, false);
    task.workflow = .fromStatus(true);
    try expect(Decision.completed, task.decide(worker, .ready, 10));
    for ([_]Workflow.State{ .implementation, .changes_requested }) |state| {
        task.workflow.state = state;
        try expect(Decision.eligible, task.decide(worker, .implementation_poll, 10));
        try expect(Decision.eligible, task.decide(worker, .named_claim, 10));
        try expect(Decision.wrong_queue, task.decide(worker, .review_claim, 10));
        try expect(Decision.no_submission, task.decide(editor, .attention, 10));
    }
}

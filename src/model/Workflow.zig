const Workflow = @This();
const std = @import("std");
const Record = @import("Record.zig");
const Identity = @import("Identity.zig");
const Action = Record.Timeline.Action;
const Str = []const u8;

pub const FinishResult = enum { completed, cancelled };
pub const Result = enum { completed, cancelled, unknown };
pub const Review = enum { none, human, independent, both };
pub const Phase = enum { implementation, submitted, review, changes_requested, completed, cancelled, unavailable };
pub const TaskState = struct { id: Str, workflow: Workflow, blocked: bool = false };

review: Review = .none,
result: ?Result = null,
state: State = .implementation,

pub const State = union(Phase) {
    implementation,
    submitted: Submission,
    review: ReviewRequest,
    changes_requested,
    completed: Completion,
    cancelled,
    unavailable,

    fn workResult(state: State) ?Result {
        return switch (state) {
            .completed => .completed,
            .cancelled => .cancelled,
            .unavailable => .unknown,
            .implementation, .changes_requested, .submitted, .review => null,
        };
    }
};

pub const ReviewRequest = struct {
    submission: Submission,
    approved_by: ?Str = null,
};

pub const Completion = union(enum) {
    direct: ?Str,
    approved: struct { submission: Submission, actor: Str },
    reviewed: struct { request: ReviewRequest, actor: Str },
};

pub const Evidence = struct {
    id: Str,
    revision: Record.RecordRevision,
};

pub const Submission = struct {
    id: Str,
    statement: Record.StatementId,
    implementer: Str,
    check: ?Str = null,
    commit: ?Str = null,

    fn validate(sub: Submission, a: Action) !void {
        if (!eq(sub.id, a.get("submission") orelse "") or !a.statement.eql(sub.statement)) return error.InvalidInput;
    }

    pub fn evidence(sub: Submission, current: Record.StatementId) !?Evidence {
        if (!sub.statement.eql(current)) return error.StaleRevision;
        const check = sub.check orelse return null;
        const id, const hash = std.mem.cutScalar(u8, check, '@') orelse return error.InvalidInput;
        if (!Identity.isId(id) or !Record.validRevision(hash)) return error.InvalidInput;
        return .{ .id = id, .revision = Record.RecordRevision.init(hash) };
    }
};

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

pub fn phase(flow: Workflow) Phase {
    return flow.state;
}

pub fn submission(flow: Workflow) ?Submission {
    return switch (flow.state) {
        .implementation, .changes_requested, .cancelled, .unavailable => null,
        .submitted => |sub| sub,
        .review => |request| request.submission,
        .completed => |end| switch (end) {
            .direct => null,
            .approved => |approved| approved.submission,
            .reviewed => |reviewed| reviewed.request.submission,
        },
    };
}

pub fn implementer(flow: Workflow) ?Str {
    return (flow.submission() orelse return null).implementer;
}

pub fn implementationCheck(flow: Workflow) ?Str {
    return (flow.submission() orelse return null).check;
}

pub fn commit(flow: Workflow) ?Str {
    if (flow.state == .completed and flow.state.completed == .direct) return flow.state.completed.direct;
    return (flow.submission() orelse return null).commit;
}

pub fn approvedBy(flow: Workflow) ?Str {
    return switch (flow.state) {
        .review => |request| request.approved_by,
        .completed => |end| switch (end) {
            .direct => null,
            .approved => |approved| approved.actor,
            .reviewed => |reviewed| reviewed.request.approved_by,
        },
        else => null,
    };
}

pub fn reviewer(flow: Workflow) ?Str {
    if (flow.state != .completed or flow.state.completed != .reviewed) return null;
    return flow.state.completed.reviewed.actor;
}

pub fn canReview(flow: Workflow, actor: Str) bool {
    return flow.state == .review and !eq(flow.state.review.submission.implementer, actor);
}

pub fn parse(rec: Record) !Workflow {
    if (rec.summary.type != .task) return error.InvalidInput;
    var flow = Workflow{};
    var review: ?Review = null;
    for (rec.properties) |prop| {
        if (!eq(prop.key, "REVIEW")) continue;
        if (review != null) return error.InvalidInput;
        review = std.meta.stringToEnum(Review, prop.value) orelse return error.InvalidInput;
    }
    flow.review = review orelse .none;
    for (rec.actions) |action| flow = try flow.advance(action);
    if (rec.taskHasStatus("CLOSED") != (flow.result != null)) return error.InvalidInput;
    return flow;
}

pub fn statusChange(flow: Workflow, a: Action) !?Str {
    const closed = (try flow.advance(a)).result != null;
    if (closed == (flow.result != null)) return null;
    return if (closed) "CLOSED" else "OPEN";
}

fn advance(flow: Workflow, a: Action) !Workflow {
    const state = try flow.nextState(a);
    return .{ .review = flow.review, .state = state, .result = state.workResult() };
}

fn nextState(flow: Workflow, a: Action) !State {
    if (Record.Standing.protected(a.action)) return error.InvalidInput;
    const operation = Record.Timeline.taskAction(a.action) orelse {
        if (a.publishes()) try flow.checkEditable();
        return flow.state;
    };
    if (operation != .close and operation != .approve and operation != .review_passed and a.data.object.contains("result")) return error.InvalidInput;
    const end = a.completed orelse return error.InvalidInput;
    if (operation == .request_changes) {
        if (flow.state != .submitted and flow.state != .review) return error.InvalidInput;
        try flow.submission().?.validate(a);
        return .changes_requested;
    }
    if (end.outcome != .succeeded) return error.InvalidInput;
    if (operation == .reopen) return if (flow.result != null) .implementation else error.InvalidInput;
    if (operation == .submit) {
        if (flow.review == .none or (flow.state != .implementation and flow.state != .changes_requested)) return error.InvalidInput;
        const sub: Submission = .{
            .id = a.id,
            .statement = a.statement,
            .implementer = end.actor orelse return error.InvalidInput,
            .check = a.get("check"),
            .commit = a.get("commit"),
        };
        return if (flow.review == .independent) .{ .review = .{ .submission = sub } } else .{ .submitted = sub };
    }
    if (operation == .approve) {
        if (flow.state != .submitted) return error.InvalidInput;
        const sub = flow.state.submitted;
        try sub.validate(a);
        const actor = end.actor orelse return error.InvalidInput;
        if (flow.review == .human) {
            if (!eq(a.get("result") orelse "", "completed")) return error.InvalidInput;
            return .{ .completed = .{ .approved = .{ .submission = sub, .actor = actor } } };
        }
        if (a.data.object.contains("result")) return error.InvalidInput;
        return .{ .review = .{ .submission = sub, .approved_by = actor } };
    }
    if (operation == .review_passed) {
        const actor = end.actor orelse return error.InvalidInput;
        if (!flow.canReview(actor) or !eq(a.get("result") orelse "", "completed")) return error.InvalidInput;
        const request = flow.state.review;
        try request.submission.validate(a);
        return .{ .completed = .{ .reviewed = .{ .request = request, .actor = actor } } };
    }
    if (operation != .close) return error.InvalidInput;
    const result = std.meta.stringToEnum(Result, a.get("result") orelse "") orelse return error.InvalidInput;
    if (flow.state != .implementation and flow.state != .changes_requested) return error.InvalidInput;
    if (result == .cancelled) return .cancelled;
    if (result == .unknown) return .unavailable;
    if (flow.review != .none) return error.InvalidInput;
    return .{ .completed = .{ .direct = a.get("commit") } };
}

pub fn checkEditable(flow: Workflow) !void {
    if (flow.state == .submitted or flow.state == .review) return error.NotReady;
}

pub fn validateWrite(prior: ?Record, rec: Record) !void {
    if (rec.summary.type != .task) return;
    const flow = rec.workflow.?;
    if (prior) |old| {
        const before = old.workflow orelse return error.InvalidInput;
        try before.checkEditable();
        if (before.review != flow.review) return error.InvalidInput;
    } else if (flow.state != .implementation) return error.InvalidInput;
}

pub const Finish = union(enum) { close, submit, review_passed: Submission };

pub fn finish(flow: Workflow, actor: Str, hash: ?Str) !Finish {
    if (hash) |value| {
        if (value.len < 7 or value.len > 64 or std.mem.findNone(u8, value, "0123456789abcdefABCDEF") != null) return error.InvalidInput;
    }
    return switch (flow.state) {
        .implementation, .changes_requested => if (flow.review == .none) .close else .submit,
        .submitted, .completed, .cancelled, .unavailable => error.NotReady,
        .review => |request| blk: {
            if (!flow.canReview(actor)) return error.NotReady;
            if (hash) |value| if (!eq(value, request.submission.commit orelse "")) return error.StaleRevision;
            break :blk .{ .review_passed = request.submission };
        },
    };
}

test "historical submissions retain their actor, approval and evidence on the wire" {
    const testing = std.testing;
    var scratch = std.heap.ArenaAllocator.init(testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const hash: [64]u8 = @splat('a');
    const report_hash: [64]u8 = @splat('b');
    const pin = "bbbbbbbbbbbb@" ++ &report_hash;
    const header =
        \\# Original task
        \\
        \\- TYPE: task
        \\- CREATED: 2026-01-01T00:00:00.000Z
        \\- STATUS: OPEN
        \\- REVIEW: both
        \\
    ;
    const doc = header ++
        "- ACTION: {\"id\":\"aaaaaaaaaaaa\",\"action\":\"create\",\"statement\":\"" ++ hash ++ "\",\"created\":{\"at\":\"2026-01-01T00:00:00.000Z\",\"actor\":\"alice\"}}\n" ++
        "- ACTION: {\"id\":\"sub\",\"action\":\"submit\",\"statement\":\"" ++ hash ++ "\",\"created\":{\"at\":\"2026-01-01T01:00:00.000Z\",\"actor\":\"alice\"},\"data\":{\"commit\":\"abcdef1\",\"check\":\"" ++ pin ++ "\"}}\n" ++
        "- ACTION: {\"id\":\"ok\",\"action\":\"approve\",\"statement\":\"" ++ hash ++ "\",\"created\":{\"at\":\"2026-01-01T02:00:00.000Z\",\"actor\":\"owner\"},\"data\":{\"submission\":\"sub\"}}\n";
    const flow = (try Record.parse(arena, "aaaaaaaaaaaa", doc, null)).workflow.?;
    const wire = try std.json.Stringify.valueAlloc(arena, flow, .{});
    const restored = try std.json.parseFromSliceLeaky(Workflow, arena, wire, .{});
    try testing.expectEqualDeep(flow, restored);
    try testing.expect(!restored.canReview("alice"));
    try testing.expectError(error.NotReady, restored.finish("alice", null));
    try testing.expectError(error.StaleRevision, restored.finish("bob", "abcdef2"));
    const decision = try restored.finish("bob", "abcdef1");
    const sub = decision.review_passed;
    const evidence = (try sub.evidence(Record.StatementId.init(&hash))).?;
    try testing.expectEqualStrings("bbbbbbbbbbbb", evidence.id);
    try testing.expect(evidence.revision.eql(Record.RecordRevision.init(&report_hash)));
    try testing.expectError(error.StaleRevision, sub.evidence(Record.StatementId.init(&report_hash)));
}

test "a review snapshot requires the submitted work" {
    const testing = std.testing;
    var scratch = std.heap.ArenaAllocator.init(testing.allocator);
    defer scratch.deinit();
    try testing.expectError(error.MissingField, std.json.parseFromSliceLeaky(Workflow, scratch.allocator(),
        \\{"review":"independent","state":{"review":{}}}
    , .{}));
}

test "workflow transitions round trip every review mode through completion and reopening" {
    const testing = std.testing;
    var scratch = std.heap.ArenaAllocator.init(testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const bytes: [64]u8 = @splat('a');
    const hash = Record.StatementId.init(&bytes);
    const stamp = Record.Timeline.Stamp{ .at = "2026-01-01T00:00:00.000Z", .actor = "alice" };
    for (std.enums.values(Review)) |mode| {
        var flow = Workflow{ .review = mode };
        const first = try flow.finish("alice", null);
        var submitted = Action.event("sub", @tagName(first), hash, stamp);
        if (mode == .none) try submitted.put(arena, "result", "completed");
        flow = try flow.advance(submitted);
        try roundTrip(arena, flow);
        if (mode == .human or mode == .both) {
            var approval = Action.event("ok", "approve", hash, stamp);
            try approval.put(arena, "submission", "sub");
            if (mode == .human) try approval.put(arena, "result", "completed");
            flow = try flow.advance(approval);
            try roundTrip(arena, flow);
        }
        if (mode == .independent or mode == .both) {
            const review = try flow.finish("bob", null);
            var passed = Action.event("done", @tagName(review), hash, .{ .at = stamp.at, .actor = "bob" });
            try passed.put(arena, "result", "completed");
            try passed.put(arena, "submission", "other");
            try testing.expectError(error.InvalidInput, flow.advance(passed));
            try passed.put(arena, "submission", "sub");
            flow = try flow.advance(passed);
            try roundTrip(arena, flow);
        }
        try testing.expectEqual(Phase.completed, flow.phase());
        try testing.expectEqual(Result.completed, flow.result.?);
        flow = try flow.advance(Action.event("again", "reopen", hash, stamp));
        try testing.expectEqualDeep(Workflow{ .review = mode }, flow);
    }
}

fn roundTrip(arena: std.mem.Allocator, flow: Workflow) !void {
    const wire = try std.json.Stringify.valueAlloc(arena, flow, .{ .emit_null_optional_fields = false });
    try std.testing.expectEqualDeep(flow, try std.json.parseFromSliceLeaky(Workflow, arena, wire, .{}));
}

const Workflow = @This();
const std = @import("std");
const Record = @import("Record.zig");
const Identity = @import("Identity.zig");
const Action = Record.Timeline.Action;
const Str = []const u8;

pub const Review = enum { none, human, independent, both };
pub const Phase = enum { implementation, submitted, review, changes_requested, completed };
pub const TaskState = struct { id: Str, workflow: Workflow, blocked: bool = false };

review: Review = .none,
state: State = .implementation,

pub const State = union(Phase) {
    implementation,
    submitted: Submission,
    review: ReviewRequest,
    changes_requested,
    completed: Completion,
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
    revision: Record.ContentRevision,
    implementer: Str,
    check: ?Str = null,
    commit: ?Str = null,

    fn validate(sub: Submission, a: Action) !void {
        if (!eq(sub.id, a.get("submission") orelse "") or !a.matches(sub.revision)) return error.InvalidInput;
    }

    pub fn evidence(sub: Submission, current: Record.ContentRevision) !?Evidence {
        if (!sub.revision.eql(current)) return error.StaleRevision;
        const check = sub.check orelse return null;
        const id, const hash = std.mem.cutScalar(u8, check, '@') orelse return error.InvalidInput;
        if (!Identity.isId(id) or !Record.validRevision(hash)) return error.InvalidInput;
        return .{ .id = id, .revision = Record.RecordRevision.init(hash) };
    }
};

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

pub fn fromStatus(closed: bool) Workflow {
    return .{ .state = if (closed) .{ .completed = .{ .direct = null } } else .implementation };
}

pub fn phase(flow: Workflow) Phase {
    return flow.state;
}

pub fn submission(flow: Workflow) ?Submission {
    return switch (flow.state) {
        .implementation, .changes_requested => null,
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
    for (rec.properties) |prop| {
        if (!eq(prop.key, "REVIEW")) continue;
        const mode = std.meta.stringToEnum(Review, prop.value) orelse continue;
        if (flow.review != .none) return error.InvalidInput;
        flow.review = mode;
    }
    for (rec.actions) |action| flow.state = try flow.advance(action);
    if (rec.taskHasStatus("CLOSED")) {
        switch (flow.state) {
            .submitted, .review => return error.InvalidInput,
            .implementation, .changes_requested => flow.state = .{ .completed = .{ .direct = null } },
            .completed => {},
        }
    } else if (flow.state == .completed) return error.InvalidInput;
    return flow;
}

fn advance(flow: Workflow, a: Action) !State {
    const end = a.completed orelse return flow.state;
    if (eq(a.action, "reopen")) return .implementation;
    if (eq(a.action, "request_changes")) return .changes_requested;
    if (end.outcome != .succeeded) return flow.state;
    if (eq(a.action, "submit")) {
        if (flow.review == .none or (flow.state != .implementation and flow.state != .changes_requested)) return error.InvalidInput;
        const sub: Submission = .{
            .id = a.id,
            .revision = Record.ContentRevision.init(a.revision),
            .implementer = end.actor orelse return error.InvalidInput,
            .check = a.get("check"),
            .commit = a.get("commit"),
        };
        return if (flow.review == .independent) .{ .review = .{ .submission = sub } } else .{ .submitted = sub };
    }
    if (eq(a.action, "approve")) {
        if (flow.state != .submitted) return error.InvalidInput;
        const sub = flow.state.submitted;
        try sub.validate(a);
        const actor = end.actor orelse return error.InvalidInput;
        if (flow.review == .human) return .{ .completed = .{ .approved = .{ .submission = sub, .actor = actor } } };
        return .{ .review = .{ .submission = sub, .approved_by = actor } };
    }
    if (eq(a.action, "review_passed")) {
        const actor = end.actor orelse return error.InvalidInput;
        if (!flow.canReview(actor)) return error.InvalidInput;
        const request = flow.state.review;
        try request.submission.validate(a);
        return .{ .completed = .{ .reviewed = .{ .request = request, .actor = actor } } };
    }
    if (eq(a.action, "close")) {
        if (flow.review != .none) return error.InvalidInput;
        return .{ .completed = .{ .direct = a.get("commit") } };
    }
    return flow.state;
}

pub fn checkEditable(flow: Workflow) !void {
    if (flow.state == .submitted or flow.state == .review) return error.NotReady;
}

pub fn validateWrite(prior: ?Record, rec: Record) !void {
    if (rec.summary.type != .task) return;
    const flow = try parse(rec);
    if (prior) |old| {
        const before = try parse(old);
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
        .submitted, .completed => error.NotReady,
        .review => |request| blk: {
            if (!flow.canReview(actor)) return error.NotReady;
            if (hash) |value| if (!eq(value, request.submission.commit orelse "")) return error.StaleRevision;
            break :blk .{ .review_passed = request.submission };
        },
    };
}

const Wire = struct {
    review: Review = .none,
    phase: Phase = .implementation,
    implementer: ?Str = null,
    implementation_check: ?Str = null,
    commit: ?Str = null,
    approved_by: ?Str = null,
    reviewer: ?Str = null,
    submission: ?Str = null,
    revision: ?Str = null,

    fn state(wire: Wire) !State {
        switch (wire.phase) {
            .implementation => return .implementation,
            .changes_requested => return .changes_requested,
            .completed => if (wire.submission == null) return .{ .completed = .{ .direct = wire.commit } },
            .submitted, .review => {},
        }
        const sub = Submission{
            .id = wire.submission orelse return error.UnexpectedToken,
            .revision = Record.ContentRevision.init(wire.revision orelse return error.UnexpectedToken),
            .implementer = wire.implementer orelse return error.UnexpectedToken,
            .check = wire.implementation_check,
            .commit = wire.commit,
        };
        if (wire.phase == .submitted) {
            if (wire.review != .human and wire.review != .both) return error.UnexpectedToken;
            return .{ .submitted = sub };
        }
        if (wire.review == .human and wire.phase == .completed) {
            return .{ .completed = .{ .approved = .{ .submission = sub, .actor = wire.approved_by orelse return error.UnexpectedToken } } };
        }
        if (wire.review != .independent and wire.review != .both) return error.UnexpectedToken;
        if (wire.review == .both and wire.approved_by == null) return error.UnexpectedToken;
        const request = ReviewRequest{ .submission = sub, .approved_by = wire.approved_by };
        if (wire.phase == .review) return .{ .review = request };
        const actor = wire.reviewer orelse return error.UnexpectedToken;
        if (eq(actor, sub.implementer)) return error.UnexpectedToken;
        return .{ .completed = .{ .reviewed = .{ .request = request, .actor = actor } } };
    }
};

pub fn jsonParse(arena: std.mem.Allocator, source: anytype, options: std.json.ParseOptions) !Workflow {
    const wire = try std.json.innerParse(Wire, arena, source, options);
    return .{ .review = wire.review, .state = try wire.state() };
}

pub fn jsonStringify(flow: Workflow, writer: *std.json.Stringify) !void {
    const sub = flow.submission();
    try writer.write(Wire{
        .review = flow.review,
        .phase = flow.phase(),
        .implementer = flow.implementer(),
        .implementation_check = flow.implementationCheck(),
        .commit = flow.commit(),
        .approved_by = flow.approvedBy(),
        .reviewer = flow.reviewer(),
        .submission = if (sub) |s| s.id else null,
        .revision = if (sub) |s| s.revision.bytes else null,
    });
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
        "- ACTION: {\"id\":\"sub\",\"action\":\"submit\",\"revision\":\"" ++ hash ++ "\",\"created\":{\"at\":\"2026-01-01T01:00:00.000Z\",\"actor\":\"alice\"},\"data\":{\"commit\":\"abcdef1\",\"check\":\"" ++ pin ++ "\"}}\n" ++
        "- ACTION: {\"id\":\"ok\",\"action\":\"approve\",\"revision\":\"" ++ hash ++ "\",\"created\":{\"at\":\"2026-01-01T02:00:00.000Z\",\"actor\":\"owner\"},\"data\":{\"submission\":\"sub\"}}\n";
    const flow = try parse(try Record.parse(arena, "aaaaaaaaaaaa", doc, null));
    const wire = "{\"review\":\"both\",\"phase\":\"review\",\"implementer\":\"alice\",\"implementation_check\":\"" ++ pin ++ "\",\"commit\":\"abcdef1\",\"approved_by\":\"owner\",\"reviewer\":null,\"submission\":\"sub\",\"revision\":\"" ++ hash ++ "\"}";
    try testing.expectEqualStrings(wire, try std.json.Stringify.valueAlloc(arena, flow, .{}));
    const restored = try std.json.parseFromSliceLeaky(Workflow, arena, wire, .{});
    try testing.expectEqualDeep(flow, restored);
    try testing.expect(!restored.canReview("alice"));
    try testing.expectError(error.NotReady, restored.finish("alice", null));
    try testing.expectError(error.StaleRevision, restored.finish("bob", "abcdef2"));
    const decision = try restored.finish("bob", "abcdef1");
    const sub = decision.review_passed;
    const evidence = (try sub.evidence(Record.ContentRevision.init(&hash))).?;
    try testing.expectEqualStrings("bbbbbbbbbbbb", evidence.id);
    try testing.expect(evidence.revision.eql(Record.RecordRevision.init(&report_hash)));
    try testing.expectError(error.StaleRevision, sub.evidence(Record.ContentRevision.init(&report_hash)));
}

test "workflow snapshots require a complete submission for review and accept older closed tasks" {
    const testing = std.testing;
    var scratch = std.heap.ArenaAllocator.init(testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const closed = try std.json.parseFromSliceLeaky(Workflow, arena, "{\"phase\":\"completed\"}", .{});
    try testing.expectEqualDeep(fromStatus(true), closed);
    try testing.expectError(error.UnexpectedToken, std.json.parseFromSliceLeaky(Workflow, arena, "{\"review\":\"independent\",\"phase\":\"review\"}", .{}));
    try testing.expectError(error.UnexpectedToken, std.json.parseFromSliceLeaky(Workflow, arena, "{\"review\":\"human\",\"phase\":\"submitted\",\"submission\":\"sub\",\"revision\":\"hash\"}", .{}));
}

test "workflow transitions round trip every review mode through completion and reopening" {
    const testing = std.testing;
    var scratch = std.heap.ArenaAllocator.init(testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const bytes: [64]u8 = @splat('a');
    const hash = Record.ContentRevision.init(&bytes);
    const stamp = Record.Timeline.Stamp{ .at = "2026-01-01T00:00:00.000Z", .actor = "alice" };
    for (std.enums.values(Review)) |mode| {
        var flow = Workflow{ .review = mode };
        const first = try flow.finish("alice", null);
        const submitted = Action.event("sub", @tagName(first), hash, stamp);
        flow.state = try flow.advance(submitted);
        try roundTrip(arena, flow);
        if (mode == .human or mode == .both) {
            var approval = Action.event("ok", "approve", hash, stamp);
            try approval.put(arena, "submission", "sub");
            flow.state = try flow.advance(approval);
            try roundTrip(arena, flow);
        }
        if (mode == .independent or mode == .both) {
            const review = try flow.finish("bob", null);
            var passed = Action.event("done", @tagName(review), hash, .{ .at = stamp.at, .actor = "bob" });
            try passed.put(arena, "submission", "other");
            try testing.expectError(error.InvalidInput, flow.advance(passed));
            try passed.put(arena, "submission", "sub");
            flow.state = try flow.advance(passed);
            try roundTrip(arena, flow);
        }
        try testing.expectEqual(Phase.completed, flow.phase());
        flow.state = try flow.advance(Action.event("again", "reopen", hash, stamp));
        try testing.expectEqualDeep(Workflow{ .review = mode }, flow);
    }
}

fn roundTrip(arena: std.mem.Allocator, flow: Workflow) !void {
    const wire = try std.json.Stringify.valueAlloc(arena, flow, .{ .emit_null_optional_fields = false });
    try std.testing.expectEqualDeep(flow, try std.json.parseFromSliceLeaky(Workflow, arena, wire, .{}));
}

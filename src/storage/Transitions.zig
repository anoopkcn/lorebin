const std = @import("std");
const Record = @import("../model/Record.zig");
const Project = @import("Project.zig");
const Workflow = @import("../model/Workflow.zig");
const Timeline = Record.Timeline;
const verification = @import("verification.zig");
const Capture = verification.Capture;
const Str = []const u8;
const Action = Timeline.Action;
const Edits = std.ArrayList(Record.Edit);

pub fn change(p: Project, rec: Record, actor: Str, request: Timeline.Change, conditions: []const Record.model.Condition) !Timeline.Result {
    const stamp: Timeline.Stamp = .{ .at = try Record.timestamp(p.arena, p.io), .actor = actor };
    const id = if (request.operation == .plan) try Project.newId(p.arena, p.io) else request.target;
    const pending = try Timeline.prepare(p.arena, rec, stamp, id, request);
    const linked: ?Record = switch (pending) {
        .plan => |plan| if (plan.after) |ref| try p.read(try p.resolve(ref)) else null,
        .start => |start| if (start.prerequisite()) |task| try p.read(task) else null,
        .complete => |completion| if (completion.note) |ref| try p.read(try p.resolve(ref)) else null,
        .cancel => null,
    };
    return pending.resolve(p.arena, rec, linked, conditions);
}

fn reviseTask(p: Project, rec: Record, actor: Str, edits: []const Record.Edit) !Record {
    const updated = try p.revised(rec, edits);
    if (updated.statement.eql(rec.statement)) return updated;
    const stamp: Timeline.Stamp = .{ .at = updated.summary.updated, .actor = actor };
    const publication = try Timeline.edit(p.arena, updated, try Project.newId(p.arena, p.io), stamp);
    return updated.withAction(p.arena, publication);
}

fn event(p: Project, rec: Record, actor: Str, name: Str) !Action {
    const stamp = Record.Timeline.Stamp{ .at = try Record.timestamp(p.arena, p.io), .actor = actor };
    return Action.event(try Project.newId(p.arena, p.io), name, rec.statement, stamp);
}

pub fn reopen(p: Project, rec: Record, actor: Str) !Record {
    if (!rec.taskHasStatus("CLOSED")) return error.InvalidInput;
    return p.revised(rec, &.{.{ .action = try event(p, rec, actor, "reopen") }});
}

pub fn requestChanges(p: Project, rec: Record, actor: Str, reason: Str, check: ?Str) !Record {
    if (std.mem.trim(u8, reason, " \t\r\n").len == 0) return error.InvalidInput;
    const flow = rec.workflow.?;
    var a = try event(p, rec, actor, "request_changes");
    const sub = flow.submission() orelse return error.NotReady;
    try a.put(p.arena, "submission", sub.id);
    try a.put(p.arena, "reason", reason);
    try a.put(p.arena, "check", check);
    if (check != null) a.completed.?.outcome = .failed;
    const message = try std.mem.replaceOwned(u8, p.arena, reason, "\n", "\n> ");
    return reviseTask(p, rec, actor, &.{
        .{ .action = a },
        .{ .replace = .{ .section = "Next step", .text = message } },
    });
}

pub fn checkEvidence(sub: Workflow.Submission, p: Project, rec: Record) !void {
    const evidence = try sub.evidence(rec.statement) orelse return;
    const report = try p.readIfPresent(evidence.id) orelse return error.StaleRevision;
    if (!report.recordRevision().eql(evidence.revision)) return error.StaleRevision;
}

pub fn approve(flow: Workflow, p: Project, rec: Record, actor: Str) !Record {
    if (flow.state != .submitted) return error.NotReady;
    const sub = flow.state.submitted;
    var a = try event(p, rec, actor, "approve");
    if (flow.review == .human) try a.put(p.arena, "result", "completed");
    try a.put(p.arena, "submission", sub.id);
    return p.revised(rec, &.{.{ .action = a }});
}

pub const Result = struct {
    result: Workflow.FinishResult,
    actor: Str,
    attempt: Str,
    message: ?Str,
    commit: ?Str,
    check: ?Str,
    capture: Capture,
};

pub fn finish(flow: Workflow, p: Project, rec: Record, result: Result) !Record {
    const decision: Workflow.Finish = if (result.result == .cancelled) .close else try flow.finish(result.actor, result.commit);
    const reviewing = decision == .review_passed;
    const submit = decision == .submit;
    var edits: Edits = .empty;
    if (!reviewing) {
        for (rec.sections) |section| {
            if (std.ascii.eqlIgnoreCase(section.baseHeading(), "Next step"))
                try edits.append(p.arena, .{ .replace = .{ .section = section.heading, .text = null } });
        }
        if (result.message) |message| try edits.append(p.arena, .{ .append = .{ .section = if (submit) "Progress" else "Resolution", .text = message } });
    }
    try result.capture.appendEdits(p.arena, &edits);
    const updated = try reviseTask(p, rec, result.actor, edits.items);
    const name = @tagName(decision);
    var a = try event(p, if (reviewing) rec else updated, result.actor, name);
    try a.put(p.arena, "attempt", result.attempt);
    if (!submit) try a.put(p.arena, "result", @tagName(result.result));
    try a.put(p.arena, "commit", result.commit orelse flow.commit());
    try a.put(p.arena, "check", result.check);
    if (reviewing) {
        try a.put(p.arena, "submission", decision.review_passed.id);
        try a.put(p.arena, "message", result.message);
    }
    const saved = try verification.moveFiles(updated, p.arena, &a);
    return p.revised(saved, &.{.{ .action = a }});
}

const Workflow = @This();
const std = @import("std");
const Record = @import("Record.zig");
const Project = @import("Project.zig");
const verification = @import("verification.zig");
const Capture = verification.Capture;
const Str = []const u8;
const Action = Record.Timeline.Action;
const Edits = std.ArrayList(Record.Edit);

pub const Review = enum { none, human, independent, both };
pub const Phase = enum { implementation, submitted, review, changes_requested, completed };
pub const TaskState = struct { id: Str, workflow: Workflow, blocked: bool = false };

review: Review = .none,
phase: Phase = .implementation,
implementer: ?Str = null,
implementation_check: ?Str = null,
commit: ?Str = null,
approved_by: ?Str = null,
reviewer: ?Str = null,

submission: ?Str = null,
revision: ?Str = null,

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

fn validCommit(commit: Str) bool {
    return commit.len >= 7 and commit.len <= 64 and std.mem.findNone(u8, commit, "0123456789abcdefABCDEF") == null;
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
    for (rec.actions) |a| {
        const end = a.completed orelse continue;
        if (eq(a.action, "reopen") or eq(a.action, "request_changes")) {
            flow = .{ .review = flow.review, .phase = if (eq(a.action, "reopen")) .implementation else .changes_requested };
            continue;
        }
        if (end.outcome != .succeeded) continue;
        if (eq(a.action, "submit")) {
            if (flow.review == .none or (flow.phase != .implementation and flow.phase != .changes_requested)) return error.InvalidInput;
            flow.phase = if (flow.review == .independent) .review else .submitted;
            flow.submission = a.id;
            flow.revision = a.revision;
            flow.implementer = end.actor orelse return error.InvalidInput;
            flow.implementation_check = a.get("check");
            flow.commit = a.get("commit");
        } else if (eq(a.action, "approve") or eq(a.action, "review_passed")) {
            const submission = flow.submission orelse return error.InvalidInput;
            if (!eq(a.get("submission") orelse "", submission) or !eq(flow.revision.?, a.revision)) return error.InvalidInput;
            const actor = end.actor orelse return error.InvalidInput;
            if (eq(a.action, "approve")) {
                if (flow.phase != .submitted) return error.InvalidInput;
                flow.approved_by = actor;
                flow.phase = if (flow.review == .human) .completed else .review;
            } else {
                if (flow.phase != .review or !flow.eligible(actor)) return error.InvalidInput;
                flow.reviewer = actor;
                flow.phase = .completed;
            }
        } else if (eq(a.action, "close")) {
            if (flow.review != .none) return error.InvalidInput;
            flow.commit = a.get("commit");
            flow.phase = .completed;
        }
    }
    if (rec.taskHasStatus("CLOSED")) {
        if (flow.phase == .submitted or flow.phase == .review) return error.InvalidInput;
        flow.phase = .completed;
    } else if (flow.phase == .completed) return error.InvalidInput;
    return flow;
}

pub fn checkEditable(flow: Workflow) !void {
    if (flow.phase == .submitted or flow.phase == .review) return error.NotReady;
}

pub fn validateWrite(prior: ?Record, rec: Record) !void {
    if (rec.summary.type != .task) return;
    const flow = try parse(rec);
    if (prior) |old| {
        const before = try parse(old);
        try before.checkEditable();
        if (before.review != flow.review) return error.InvalidInput;
    } else if (flow.phase != .implementation) return error.InvalidInput;
}

pub fn eligible(flow: Workflow, actor: Str) bool {
    return switch (flow.phase) {
        .implementation, .changes_requested => true,
        .submitted, .completed => false,
        .review => !eq(flow.implementer.?, actor),
    };
}

fn field(key: Str, value: ?Str) Record.Edit {
    return .{ .field = .{ .key = key, .value = value } };
}

fn event(p: Project, rec: Record, actor: Str, name: Str) !Action {
    const stamp = Record.Timeline.Stamp{ .at = try Record.timestamp(p.arena, p.io), .actor = actor };
    return Action.event(try Project.newId(p.arena, p.io), name, try rec.contentRevision(p.arena), stamp);
}

pub fn reopen(p: Project, rec: Record, actor: Str) !Record {
    if (!rec.taskHasStatus("CLOSED")) return error.InvalidInput;
    const updated = try p.revised(rec, &.{field("STATUS", "OPEN")});
    return updated.withAction(p.arena, try event(p, updated, actor, "reopen"));
}

pub fn requestChanges(p: Project, rec: Record, actor: Str, reason: Str, check: ?Str) !Record {
    if (std.mem.trim(u8, reason, " \t\r\n").len == 0) return error.InvalidInput;
    const flow = try parse(rec);
    var a = try event(p, rec, actor, "request_changes");
    try a.put(p.arena, "submission", flow.submission);
    try a.put(p.arena, "reason", reason);
    try a.put(p.arena, "check", check);
    if (check != null) a.completed.?.outcome = .failed;
    const message = try std.mem.replaceOwned(u8, p.arena, reason, "\n", "\n> ");
    const updated = try p.revised(rec, &.{.{ .replace = .{ .section = "Next step", .text = message } }});
    return updated.withAction(p.arena, a);
}

fn checkEvidence(flow: Workflow, p: Project, rec: Record) !void {
    if (!eq(flow.revision orelse "", try rec.contentRevision(p.arena))) return error.StaleRevision;
    const check = flow.implementation_check orelse return;
    const ref = std.mem.cut(u8, check, "@") orelse return error.InvalidInput;
    if (!Project.isId(ref[0]) or !Record.validRevision(ref[1])) return error.InvalidInput;
    const report = try p.readIfPresent(ref[0]) orelse return error.StaleRevision;
    if (!eq(report.summary.revision, ref[1])) return error.StaleRevision;
}

pub fn approve(flow: Workflow, p: Project, rec: Record, actor: Str) !Record {
    if (flow.phase != .submitted) return error.NotReady;
    try flow.checkEvidence(p, rec);
    var a = try event(p, rec, actor, "approve");
    try a.put(p.arena, "submission", flow.submission);
    const updated = if (flow.review == .human) try p.revised(rec, &.{field("STATUS", "CLOSED")}) else rec;
    return updated.withAction(p.arena, a);
}

pub const Result = struct {
    actor: Str,
    attempt: Str,
    message: ?Str,
    commit: ?Str,
    check: ?Str,
    capture: Capture,
};

pub fn finish(flow: Workflow, p: Project, rec: Record, result: Result) !Record {
    const reviewing = flow.phase == .review;
    if (reviewing) try flow.checkEvidence(p, rec);
    if (result.commit) |commit| {
        if (!validCommit(commit)) return error.InvalidInput;
        if (reviewing and !eq(commit, flow.commit orelse "")) return error.StaleRevision;
    }
    const submit = !reviewing and flow.review != .none;
    var edits: Edits = .empty;
    if (!reviewing) {
        for (rec.sections) |section| {
            if (std.ascii.eqlIgnoreCase(section.baseHeading(), "Next step"))
                try edits.append(p.arena, .{ .replace = .{ .section = section.heading, .text = null } });
        }
        if (result.message) |message| try edits.append(p.arena, .{ .append = .{ .section = if (submit) "Progress" else "Resolution", .text = message } });
    }
    if (!submit) try edits.append(p.arena, field("STATUS", "CLOSED"));
    try result.capture.appendEdits(p.arena, &edits);
    const updated = try p.revised(rec, edits.items);
    const name: Str = if (submit) "submit" else if (reviewing) "review_passed" else "close";
    var a = try event(p, if (reviewing) rec else updated, result.actor, name);
    try a.put(p.arena, "attempt", result.attempt);
    try a.put(p.arena, "commit", result.commit orelse flow.commit);
    try a.put(p.arena, "check", result.check);
    if (reviewing) {
        try a.put(p.arena, "submission", flow.submission);
        try a.put(p.arena, "message", result.message);
    }
    const saved = try verification.moveFiles(updated, p.arena, &a);
    return saved.withAction(p.arena, a);
}

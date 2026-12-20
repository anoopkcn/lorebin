const Workflow = @This();
const std = @import("std");
const Record = @import("Record.zig");
const Project = @import("Project.zig");
const Capture = @import("verification.zig").Capture;
const Str = []const u8;
const Edits = std.ArrayList(Record.Edit);

pub const Review = enum { none, human, independent, both };
pub const Phase = enum { implementation, submitted, review, changes_requested, completed };
pub const WorkState = struct { id: Str, workflow: Workflow, blocked: bool = false };

review: Review = .none,
phase: Phase = .implementation,
implementer: ?Str = null,
implementation_check: ?Str = null,
commit: ?Str = null,
approved_by: ?Str = null,
reviewer: ?Str = null,

const managed_fields = [_]Str{ "IMPLEMENTER", "IMPLEMENTATION-CHECK", "COMMIT", "APPROVED-BY", "REVIEWER", "PHASE" };

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

fn validCommit(commit: Str) bool {
    return commit.len >= 7 and commit.len <= 64 and std.mem.findNone(u8, commit, "0123456789abcdefABCDEF") == null;
}

fn property(rec: Record, name: Str) !?Str {
    var found: ?Str = null;
    for (rec.properties) |prop| {
        if (!eq(prop.key, name)) continue;
        if (found != null or prop.value.len == 0) return error.InvalidInput;
        found = prop.value;
    }
    return found;
}

pub fn parse(rec: Record) !Workflow {
    if (rec.summary.type != .work) return error.InvalidInput;
    const closed = rec.workHasStatus("CLOSED");
    var review: Review = .none;
    for (rec.properties) |prop| {
        if (!eq(prop.key, "REVIEW")) continue;
        const mode = std.meta.stringToEnum(Review, prop.value) orelse continue;
        if (review != .none) return error.InvalidInput;
        review = mode;
    }
    if (review == .none) {
        const commit = (property(rec, "COMMIT") catch null) orelse "";
        return .{
            .phase = if (closed) .completed else .implementation,
            .commit = if (closed and validCommit(commit)) commit else null,
        };
    }
    const phase = try property(rec, "PHASE") orelse "implementation";
    const flow = Workflow{
        .review = review,
        .phase = if (closed) .completed else std.meta.stringToEnum(Phase, phase) orelse return error.InvalidInput,
        .implementer = try property(rec, "IMPLEMENTER"),
        .implementation_check = try property(rec, "IMPLEMENTATION-CHECK"),
        .commit = try property(rec, "COMMIT"),
        .approved_by = try property(rec, "APPROVED-BY"),
        .reviewer = try property(rec, "REVIEWER"),
    };
    switch (flow.phase) {
        .implementation, .changes_requested => if (flow.implementer != null or flow.implementation_check != null or flow.approved_by != null or flow.reviewer != null or flow.commit != null) return error.InvalidInput,
        .submitted => if ((flow.review != .human and flow.review != .both) or flow.implementer == null or flow.approved_by != null or flow.reviewer != null) return error.InvalidInput,
        .review => if ((flow.review != .independent and flow.review != .both) or flow.implementer == null or (flow.review == .both) != (flow.approved_by != null) or flow.reviewer != null) return error.InvalidInput,
        .completed => if (!closed) return error.InvalidInput,
    }
    return flow;
}

pub fn checkEditable(flow: Workflow) !void {
    if (flow.phase == .submitted or flow.phase == .review) return error.NotReady;
}

pub fn validateWrite(prior: ?Record, rec: Record) !void {
    if (rec.summary.type != .work) return;
    const flow = try parse(rec);
    if (prior) |old| {
        const before = try parse(old);
        try before.checkEditable();
        if (before.review != flow.review) return error.InvalidInput;
        if (flow.review == .none) return;
        for (managed_fields) |key| {
            if (!eq(try property(old, key) orelse "", try property(rec, key) orelse "")) return error.InvalidInput;
        }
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

fn reset(p: Project, rec: Record, edits: *Edits) !void {
    for (managed_fields) |key| {
        if (try property(rec, key) != null) try edits.append(p.arena, field(key, null));
    }
}

pub fn reopen(p: Project, rec: Record) !Record {
    if (!rec.workHasStatus("CLOSED")) return error.InvalidInput;
    var edits: Edits = .empty;
    const flow = try parse(rec);
    if (flow.review != .none) {
        try reset(p, rec, &edits);
    } else if (flow.commit != null) try edits.append(p.arena, field("COMMIT", null));
    try edits.append(p.arena, field("STATUS", "OPEN"));
    return p.revised(rec, edits.items);
}

pub fn requestChanges(p: Project, rec: Record, actor: Str, reason: Str) !Record {
    if (std.mem.trim(u8, reason, " \t\r\n").len == 0) return error.InvalidInput;
    const message = try std.mem.replaceOwned(u8, p.arena, reason, "\n", "\n> ");
    var edits: Edits = .empty;
    try reset(p, rec, &edits);
    try edits.appendSlice(p.arena, &.{
        field("PHASE", "changes_requested"),
        .{ .append = .{ .section = "Attempts", .text = try p.arena.print("{s} requested changes. {s}", .{ actor, message }) } },
        .{ .replace = .{ .section = "Next step", .text = message } },
    });
    return p.revised(rec, edits.items);
}

fn checkEvidence(flow: Workflow, p: Project) !void {
    const check = flow.implementation_check orelse return;
    const ref = std.mem.cut(u8, check, "@") orelse return error.InvalidInput;
    if (!Project.isId(ref[0]) or !Record.validRevision(ref[1])) return error.InvalidInput;
    const report = try p.readIfPresent(ref[0]) orelse return error.StaleRevision;
    if (!eq(report.summary.revision, ref[1])) return error.StaleRevision;
}

pub fn approve(flow: Workflow, p: Project, rec: Record, actor: Str) !Record {
    if (flow.phase != .submitted) return error.NotReady;
    try flow.checkEvidence(p);
    const close = flow.review == .human;
    return p.revised(rec, &.{
        field("APPROVED-BY", actor),
        field("PHASE", if (close) null else "review"),
        if (close) field("STATUS", "CLOSED") else .{ .append = .{ .section = "Attempts", .text = try p.arena.print("{s} accepted the submission for independent review.", .{actor}) } },
    });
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
    if (flow.phase == .review) try flow.checkEvidence(p);
    var edits: Edits = .empty;
    for (rec.sections) |section| {
        if (std.ascii.eqlIgnoreCase(section.baseHeading(), "Next step"))
            try edits.append(p.arena, .{ .replace = .{ .section = section.heading, .text = null } });
    }
    if (result.commit) |commit| {
        if (!validCommit(commit)) return error.InvalidInput;
        if (flow.phase == .review and !eq(commit, flow.commit orelse "")) return error.StaleRevision;
        try edits.append(p.arena, field("COMMIT", commit));
    }
    const submit = flow.phase != .review and flow.review != .none;
    if (submit) {
        try edits.append(p.arena, field("IMPLEMENTER", result.actor));
        if (result.check) |check| try edits.append(p.arena, field("IMPLEMENTATION-CHECK", check));
        try edits.append(p.arena, field("PHASE", if (flow.review == .independent) "review" else "submitted"));
    } else {
        if (flow.phase == .review) {
            try edits.append(p.arena, field("REVIEWER", result.actor));
            try edits.append(p.arena, field("PHASE", null));
        }
        try edits.append(p.arena, field("STATUS", "CLOSED"));
    }
    if (flow.review != .none) {
        const verb = if (submit) "submitted" else "reviewed";
        const version = if (result.commit orelse flow.commit) |commit| try p.arena.print(" commit {s}", .{commit}) else "";
        const note = try p.arena.print("{s} {s}{s} in {s}.", .{ result.actor, verb, version, result.attempt });
        try edits.append(p.arena, .{ .append = .{ .section = "Attempts", .text = note } });
    }
    if (result.message) |message| try edits.append(p.arena, .{ .append = .{ .section = if (submit) "Progress" else "Resolution", .text = message } });
    try result.capture.appendEdits(p.arena, &edits);
    return p.revised(rec, edits.items);
}

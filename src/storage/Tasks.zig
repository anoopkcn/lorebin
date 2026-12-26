const std = @import("std");
const State = @import("State.zig");
const Project = @import("Project.zig");
const Record = @import("../model/Record.zig");
const index = @import("../search/Index.zig");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Registry = @import("Registry.zig");
const Eligibility = @import("../engine/Eligibility.zig");
const Principal = Eligibility.Principal;
const Claim = Eligibility.Claim;
const Workflow = @import("../model/Workflow.zig");
const TaskState = Workflow.TaskState;
const Command = @import("../engine/Command.zig");
const verification = @import("evidence.zig");
const Records = @import("Records.zig");
const Reply = @import("../protocol.zig").Reply;
const Report = Reply.Report;
const Writer = @import("Writer.zig");
const Str = []const u8;
const eq = sqlite.eq;

fn reviseTask(p: Project, rec: Record, actor: Str, edits: []const Record.Edit) !Record {
    const updated = try p.revised(rec, edits);
    if (updated.statement.eql(rec.statement)) return updated;
    const stamp: Record.Timeline.Stamp = .{ .at = updated.summary.updated, .actor = actor };
    const publication = try Record.Timeline.edit(p.arena, updated, try Project.newId(p.arena, p.io), stamp);
    return updated.withAction(p.arena, publication);
}

fn taskEvent(p: Project, rec: Record, actor: Str, name: Str) !Record.Timeline.Action {
    const stamp: Record.Timeline.Stamp = .{ .at = try Record.timestamp(p.arena, p.io), .actor = actor };
    return Record.Timeline.Action.event(try Project.newId(p.arena, p.io), name, rec.statement, stamp);
}

fn requestChanges(p: Project, rec: Record, actor: Str, reason: Str, check: ?Str) !Record {
    if (std.mem.trim(u8, reason, " \t\r\n").len == 0) return error.InvalidInput;
    const flow = rec.workflow.?;
    var a = try taskEvent(p, rec, actor, "request_changes");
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

fn checkEvidence(sub: Workflow.Submission, p: Project, rec: Record) !void {
    const item = try sub.evidence(rec.statement) orelse return;
    const saved = try p.readIfPresent(item.id) orelse return error.StaleRevision;
    if (!saved.recordRevision().eql(item.revision)) return error.StaleRevision;
}

fn approveTask(flow: Workflow, p: Project, rec: Record, actor: Str) !Record {
    if (flow.state != .submitted) return error.NotReady;
    const sub = flow.state.submitted;
    var a = try taskEvent(p, rec, actor, "approve");
    if (flow.review == .human) try a.put(p.arena, "result", "completed");
    try a.put(p.arena, "submission", sub.id);
    return p.revised(rec, &.{.{ .action = a }});
}

const FinishInput = struct {
    result: Workflow.FinishResult,
    actor: Str,
    claim: Str,
    message: ?Str,
    commit: ?Str,
    check: ?Str,
    capture: verification.Capture,
};

fn applyFinish(flow: Workflow, p: Project, rec: Record, result: FinishInput) !Record {
    const decision: Workflow.Finish = if (result.result == .cancelled) .close else try flow.finish(result.actor, result.commit);
    const reviewing = decision == .review_passed;
    const submit = decision == .submit;
    var edits: std.ArrayList(Record.Edit) = .empty;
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
    var a = try taskEvent(p, if (reviewing) rec else updated, result.actor, name);
    try a.put(p.arena, "claim", result.claim);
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

fn readClaim(s: State, q: *sql.sqlite3_stmt, now: i64) !Claim {
    const arena = s.project.arena;
    var status = try sqlite.copyColumn(arena, q, 5);
    const expiry = sql.sqlite3_column_int64(q, 4);
    if (eq(status, "active") and expiry <= now) status = "expired";
    return .{ .id = try sqlite.copyColumn(arena, q, 0), .task = try sqlite.copyColumn(arena, q, 1), .actor = try sqlite.copyColumn(arena, q, 2), .number = sql.sqlite3_column_int64(q, 3), .expires = expiry, .status = status, .revision = try sqlite.copyColumn(arena, q, 6) };
}

pub fn getClaim(s: State, id: Str) !Claim {
    const q = try s.prepare("SELECT id,task,actor,number,expiry,status,revision FROM claims WHERE id=?", .{id});
    defer _ = sql.sqlite3_finalize(q);
    if (!try sqlite.step(q)) return error.UnknownClaim;
    var a = try readClaim(s, q, s.now());
    if (eq(a.status, "released")) a.reason = try s.get("SELECT reason FROM releases WHERE id=?", .{id});
    return a;
}

pub fn taskHistory(s: State, id: Str, reply: *Reply) !void {
    const arena = s.project.arena;
    var claims: std.ArrayList(Claim) = .empty;
    const leases = try s.prepare("SELECT a.id,a.task,a.actor,a.number,a.expiry,a.status,a.revision,r.reason FROM claims a LEFT JOIN releases r ON r.id=a.id WHERE a.task=? ORDER BY a.number DESC", .{id});
    defer _ = sql.sqlite3_finalize(leases);
    const now = s.now();
    while (try sqlite.step(leases)) {
        var a = try readClaim(s, leases, now);
        a.reason = try sqlite.copyOptionalColumn(arena, leases, 7);
        try claims.append(arena, a);
    }
    reply.claims = claims.items;
    if (claims.items.len == 0) return;
    var reports: std.ArrayList(Report) = .empty;
    const rows = try s.prepare("SELECT r.id,r.claim,r.revision,r.passed FROM reports r JOIN claims a ON a.id=r.claim WHERE a.task=? ORDER BY r.rowid DESC", .{id});
    defer _ = sql.sqlite3_finalize(rows);
    while (try sqlite.step(rows)) {
        try reports.append(arena, .{
            .id = try sqlite.copyColumn(arena, rows, 0),
            .claim = try sqlite.copyColumn(arena, rows, 1),
            .revision = try sqlite.copyColumn(arena, rows, 2),
            .check = switch (sql.sqlite3_column_int(rows, 3)) {
                1 => .passed,
                0 => .failed,
                else => .recorded,
            },
        });
    }
    reply.reports = reports.items;
}

pub fn activeClaims(s: State, details: enum { expiry, full }) !Eligibility.Active {
    const p = s.project;
    var active: Eligibility.Active = .{ .now = s.now() };
    const q = try s.prepare("SELECT id,task,actor,number,expiry,status,revision FROM claims WHERE status='active' AND expiry>?", .{active.now});
    defer _ = sql.sqlite3_finalize(q);
    while (try sqlite.step(q)) {
        if (details == .expiry) {
            try active.leases.put(p.arena, try sqlite.copyColumn(p.arena, q, 1), .{ .expires = sql.sqlite3_column_int64(q, 4) });
        } else {
            const a = try readClaim(s, q, active.now);
            try active.leases.put(p.arena, a.task, .{ .expires = a.expires, .claim = a });
        }
    }
    return active;
}

const TaskView = union(enum) { list, status, poll: Eligibility.Operation };

pub fn listTasks(s: State, actor: Principal, view: TaskView, r: Command.Tasks) !Reply {
    const p = s.project;
    if (r.ready and r.needs_me) return .{};
    var states: index.ListStates = .empty;
    var flows: index.Workflows = .empty;
    const active = try activeClaims(s, if (r.ready) .expiry else .full);
    const filter: Eligibility.Filter = .{
        .actor = actor,
        .active = &active,
        .operation = switch (view) {
            .poll => |operation| operation,
            .list, .status => if (r.ready) .ready else if (r.needs_me) .approval else null,
        },
        .id = r.id,
        .blocked_only = r.blocked,
        .mine = r.mine,
    };
    const compact_status = view == .status and r.compact;
    var counts: Record.Counts = undefined;
    const rows = try index.list(p, .{
        .kind = .task,
        .task_status = if (r.all) null else "OPEN",
        .tag = r.tag,
        .file = r.file,
        .descending = r.descending,
        .sort_by = if (r.updated) .updated else .created,
        .ids = if (compact_status or r.mine) active.leases.keys() else null,
        .counts_by_kind = if (compact_status) &counts else null,
        .states = if (compact_status) null else &states,
        .workflows = if (compact_status) null else &flows,
        .tasks = if (compact_status) null else filter,
        .limit = r.limit,
    });
    var claims: std.ArrayList(Claim) = .empty;
    for (rows) |row| {
        if (active.claim(row.id)) |a| try claims.append(p.arena, a);
    }
    if (compact_status) return .{
        .overview = .{ .items = .{ .counts = .{ .tasks = counts.get(.task) } } },
        .claims = claims.items,
    };
    const workflows = try p.arena.alloc(TaskState, rows.len);
    for (rows, workflows) |row, *task| {
        task.* = .{ .id = row.id, .workflow = flows.get(row.id).?, .blocked = states.get(row.id) == .blocked };
    }
    return .{ .items = rows, .claims = claims.items, .workflows = workflows };
}

pub fn claim(s: State, registry: ?Registry, actor: Principal, r: Command.Claim) !Reply {
    const p = s.project;
    const operation = Eligibility.Operation.claim(r.id != null, r.review);
    const item = if (r.id) |id| try p.read(try Records.resolveRecord(s, registry, id)) else blk: {
        const choices = (try listTasks(s, actor, .{ .poll = operation }, r.pollFilters())).items;
        if (choices.len == 0) return .{ .empty = true };
        const rec = try p.read(choices[0].id);
        if (!eq(choices[0].revision, rec.summary.revision)) return error.StaleRevision;
        break :blk rec;
    };
    try Records.authoritative(s, item);
    if (!item.taskHasStatus("OPEN")) return error.NotReady;
    if (r.tag) |tag| if (!Record.contains(item.tags, tag)) return error.NotReady;
    const task = item.summary.id;
    const facts: Eligibility = .{
        .workflow = item.workflow.?,
        .blocked = try blockedByPrerequisites(p, item),
        .lease_expires = try leaseExpiry(s, task),
    };
    const now = s.now();
    try facts.decide(actor, operation, now).require();
    const id = try s.id(Project.claim_prefix);
    try s.write("UPDATE claims SET status='expired' WHERE status='active' AND expiry<=?", .{now});
    try s.write("INSERT INTO claims SELECT ?,?,?,coalesce(max(number),0)+1,?,'active',? FROM claims WHERE task=?", .{ id, task, actor.name, now + r.lease, item.summary.revision, task });
    const states = try p.arena.alloc(TaskState, 1);
    states[0] = .{ .id = task, .workflow = facts.workflow };
    const a = try getClaim(s, id);
    return .{ .id = id, .claim = a, .actions = try actions(s, actor, item, a), .record = item.summary, .body = item.text, .workflows = states };
}

fn leaseExpiry(s: State, task: Str) !?i64 {
    const q = try s.prepare("SELECT expiry FROM claims WHERE task=? AND status='active'", .{task});
    defer _ = sql.sqlite3_finalize(q);
    return if (try sqlite.step(q)) sql.sqlite3_column_int64(q, 0) else null;
}

fn blockedByPrerequisites(p: Project, record: Record) !bool {
    for (record.links) |link| if (link.kind == .REQUIRES) {
        const prerequisite = try p.readIfPresent(link.target) orelse return true;
        if (!prerequisite.taskCompleted()) return true;
    };
    return false;
}

const Check = struct { id: Str, revision: Str, passed: bool };

fn latestCheck(s: State, id: Str) !?Check {
    const q = try s.prepare("SELECT id,revision,passed FROM reports WHERE claim=? AND passed>=0 ORDER BY rowid DESC LIMIT 1", .{id});
    defer _ = sql.sqlite3_finalize(q);
    if (!try sqlite.step(q)) return null;
    return .{ .id = try sqlite.copyColumn(s.project.arena, q, 0), .revision = try sqlite.copyColumn(s.project.arena, q, 1), .passed = sql.sqlite3_column_int(q, 2) == 1 };
}

fn finishCheck(s: State, flow: Workflow, previous: Record, a: Claim) !?Str {
    const p = s.project;
    try Eligibility.requireFinish(flow, a.actor, try blockedByPrerequisites(p, previous));
    var required = flow.phase() == .review or eq(try s.setting("checks") orelse "optional", "required");
    for (previous.properties) |prop| if (eq(prop.key, "CHECK") and eq(prop.value, "required")) {
        required = true;
    };
    var check_ref: ?Str = null;
    if (required) {
        const check = try latestCheck(s, a.id) orelse return error.CheckRequired;
        if (!check.passed) return error.CheckRequired;
        const evidence = try p.readIfPresent(check.id) orelse return error.CheckRequired;
        if (!eq(evidence.summary.revision, check.revision)) return error.CheckRequired;
        check_ref = try p.arena.print("{s}@{s}", .{ check.id, check.revision });
    }
    if (flow.phase() == .review) try checkEvidence(flow.submission().?, p, previous);
    return check_ref;
}

fn blockReason(result: anyerror!void) !?Str {
    result catch |err| switch (err) {
        error.NotReady, error.AccessDenied, error.StaleRevision, error.CheckRequired, error.StaleClaim, error.AlreadyClaimed => return @errorName(err),
        else => return err,
    };
    return null;
}

fn canFinish(s: State, flow: Workflow, task: Record, a: Claim) !void {
    _ = try finishCheck(s, flow, task, a);
}

fn canApprove(s: State, flow: Workflow, task: Record, actor: Principal) !void {
    try Eligibility.requireApproval(flow, actor, try blockedByPrerequisites(s.project, task));
    try checkEvidence(flow.submission().?, s.project, task);
}

pub fn actions(s: State, actor: Principal, task: Record, lease: ?Claim) !Eligibility.Actions {
    var result: Eligibility.Actions = .{};
    if (task.summary.type != .task) return result;
    const p = s.project;
    const flow = task.workflow.?;
    const arena = p.arena;
    if (lease) |a| {
        const denied = try blockReason(requireOwner(actor, a));
        const stale = denied orelse try blockReason(current(task, a, null));
        try result.add(arena, .add, stale);
        try result.add(arena, .renew, stale);
        try result.add(arena, .release, denied);
        try result.add(arena, .finish, stale orelse try blockReason(canFinish(s, flow, task, a)));
        if (flow.phase() == .review) try result.add(arena, .request_changes, stale);
        return result;
    }
    const editor = @backingInt(actor.role) >= @backingInt(Command.Action.mutationRole(.accept_work));
    switch (flow.phase()) {
        .completed, .cancelled, .unavailable => try result.add(arena, .reopen, if (editor) null else "AccessDenied"),
        .submitted => {
            try result.add(arena, .accept, try blockReason(canApprove(s, flow, task, actor)));
            try result.add(arena, .request_changes, if (editor) null else "AccessDenied");
        },
        else => {
            const facts: Eligibility = .{ .workflow = flow, .blocked = try blockedByPrerequisites(p, task) };
            const d = facts.decide(actor, .named_claim, s.now());
            try result.add(arena, .claim, try blockReason(d.require()));
            if (flow.phase() == .review) try result.add(arena, .request_changes, if (editor) null else "AccessDenied");
        },
    }
    return result;
}

pub fn finish(w: Writer, actor: Principal, r: Command.Finish) !Reply {
    const s = w.state;
    const a, const previous = try work(s, actor, r.id, r.revision);
    const p = s.project;
    const flow = previous.workflow.?;
    const check_ref = if (r.result == .cancelled) blk: {
        if (flow.phase() != .implementation and flow.phase() != .changes_requested) return error.NotReady;
        if (r.commit != null or r.verified != null or r.conditions != null) return error.InvalidInput;
        if (actor.role == .worker) return error.AccessDenied;
        break :blk null;
    } else try finishCheck(s, flow, previous, a);
    const updated = try applyFinish(flow, p, previous, .{
        .actor = a.actor,
        .claim = a.id,
        .result = r.result,
        .message = r.message,
        .commit = r.commit,
        .check = check_ref,
        .capture = .{ .date = r.verified, .conditions = r.conditions },
    });
    const reply = try w.stage(previous, updated, .{ .claim = a.id });
    try s.write("UPDATE claims SET status='finished' WHERE id=?", .{a.id});
    return reply;
}

fn releaseLease(s: State, id: Str, reason: ?Str) !void {
    try s.write("UPDATE claims SET status='released' WHERE id=?", .{id});
    if (reason) |text| try s.write("INSERT INTO releases VALUES(?,?)", .{ id, text });
}

fn returnFailedReview(w: Writer, a: Claim, message: ?Str) !void {
    const s = w.state;
    const check = try latestCheck(s, a.id) orelse return;
    if (check.passed) return;
    const p = s.project;
    const task = try p.readIfPresent(a.task) orelse return;
    if (!eq(task.summary.revision, a.revision) or task.workflow.?.phase() != .review) return;
    try Records.authoritative(s, task);
    const evidence = try p.readIfPresent(check.id);
    const body = if (evidence) |rec| blk: {
        if (!eq(rec.summary.revision, check.revision)) break :blk "";
        const start = rec.bodyOffset();
        break :blk std.mem.trim(u8, rec.text[start..], " \t\n\r");
    } else "";
    const reason = try p.arena.print("Review failed in {s}. {s} {s}", .{ check.id, body, message orelse "" });
    const updated = try requestChanges(p, task, a.actor, std.mem.trimEnd(u8, reason, " "), try p.arena.print("{s}@{s}", .{ check.id, check.revision }));
    _ = try w.stage(task, updated, .{ .claim = a.id });
}

pub fn reviewTask(w: Writer, actor: Principal, target: Command.Target, changes: ?Str) !Reply {
    const s = w.state;
    const p = s.project;
    const task = try Records.loadTarget(w, target.id, target.revision);
    const flow = task.workflow orelse return error.InvalidInput;
    if (flow.phase() != .submitted and flow.phase() != .review) return error.NotReady;
    const lease = try s.active(task.summary.id);
    if (lease) |claim_id| {
        const a = try getClaim(s, claim_id);
        if (changes == null or !eq(a.actor, actor.name)) return error.AlreadyClaimed;
        if (!eq(task.summary.revision, a.revision)) return error.StaleRevision;
    } else if (actor.role == .worker) return error.AccessDenied;
    if (changes) |reason| {
        const updated = try requestChanges(p, task, actor.name, reason, null);
        const result = try w.stage(task, updated, if (lease) |id| .{ .claim = id } else .unclaimed);
        if (lease) |id| try releaseLease(s, id, reason);
        return result;
    }
    try canApprove(s, flow, task, actor);
    return w.stage(task, try approveTask(flow, p, task, actor.name), .unclaimed);
}

fn owned(s: State, actor: Principal, id: Str) !Claim {
    const a = try getClaim(s, id);
    try requireOwner(actor, a);
    return a;
}

fn requireOwner(actor: Principal, a: Claim) !void {
    if (actor.role == .reader or !eq(a.actor, actor.name)) return error.AccessDenied;
    if (!eq(a.status, "active")) return error.StaleClaim;
}

fn work(s: State, actor: Principal, id: Str, revision: ?Record.RecordRevision) !struct { Claim, Record } {
    const a = try owned(s, actor, id);
    const task = try s.project.read(a.task);
    try Records.authoritative(s, task);
    try current(task, a, revision);
    return .{ a, task };
}

fn current(task: Record, a: Claim, revision: ?Record.RecordRevision) !void {
    if (!task.taskHasStatus("OPEN") or !eq(task.summary.revision, a.revision)) return error.StaleRevision;
    if (revision) |rev| if (!rev.eql(task.recordRevision())) return error.StaleRevision;
}

pub fn create(w: Writer, actor: Principal, r: Command.Create) !Reply {
    const s = w.state;
    const p = s.project;
    const id = try Project.newId(p.arena, p.io);
    const source = r.claim orelse return Records.create(w, actor, id, r.text);
    const a, _ = try work(s, actor, source.id, source.revision);
    const rec = try Record.parse(p.arena, id, r.text, null);
    const note = rec.summary.type == .note;
    if (rec.content.execution.run != null or rec.suggestion != null or (!note and source.passed != null)) return error.InvalidInput;
    for (rec.properties) |prop| if (Record.isClaimField(prop.key) or (note and eq(prop.key, "CHECK"))) return error.InvalidInput;
    const run = if (note) try p.arena.print("- PRODUCER: {s}\n- RUN: {s}\n- EVENT: {s}\n- CHECK: {s}\n", .{ a.actor, a.id, id, if (source.passed) |ok| if (ok) "passed" else "failed" else "recorded" }) else "";
    const meta = try p.arena.print("- CLAIM: {s}\n{s}- SOURCE: {s}@{s}\n", .{ a.id, run, a.task, a.revision });
    const body = rec.bodyOffset();
    var reply = try Records.create(w, actor, id, try std.mem.concat(p.arena, u8, &.{ rec.text[0..body], meta, rec.text[body..] }));
    try s.write("INSERT INTO reports VALUES(?,?,?,?)", .{ id, a.id, reply.record.?.revision, @as(i64, if (source.passed) |ok| @intFromBool(ok) else -1) });
    reply.claim = a;
    return reply;
}

pub fn renew(s: State, actor: Principal, r: Command.Renew) !Reply {
    const a, const task = try work(s, actor, r.id, r.revision);
    try s.write("UPDATE claims SET expiry=? WHERE id=?", .{ s.now() + r.lease, a.id });
    return .{ .id = a.id, .claim = try getClaim(s, a.id), .actions = try actions(s, actor, task, a) };
}

pub fn release(w: Writer, actor: Principal, r: Command.Reason) !Reply {
    const s = w.state;
    const a = try owned(s, actor, r.id);
    try returnFailedReview(w, a, r.message);
    try releaseLease(s, a.id, r.message);
    return .{ .id = a.id, .claim = try getClaim(s, a.id) };
}

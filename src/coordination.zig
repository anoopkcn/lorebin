const std = @import("std");
const State = @import("State.zig");
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const verification = @import("verification.zig");
const Overview = @import("Overview.zig");
const index = @import("index.zig");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Registry = @import("Registry.zig");
const Str = []const u8;

pub const Delegation = struct {
    from: ?Str = null,
    kind: ?Record.Kind = null,
    require: enum { none, metric, command, subject } = .none,

    pub fn load(s: State) !Delegation {
        return s.decode(Delegation, try s.setting("delegation") orelse "{}");
    }

    pub fn allows(rule: Delegation, p: Project, sender: Str, rec: Record) !bool {
        const kind = rec.summary.type;
        if (kind != .task and kind != .note) return false;
        if (rule.kind) |k| if (kind != k) return false;
        if (rule.from) |who| if (!eq(sender, who)) return false;
        switch (rule.require) {
            .none => {},
            .subject => if (rec.subject == null) return false,
            .command => if (kind != .note or rec.content.execution.command == null) return false,
            .metric => if (kind != .note or !rec.content.data.hasMetric()) return false,
        }
        if ((try index.duplicates(p, null, rec.summary.title, kind, rec.files)).len != 0) return false;
        for (rec.links) |link| {
            if (!Project.isId(link.target) or !try p.hasRecord(link.target)) return false;
            if (link.properties.revision) |rev| if (!eq((try p.read(link.target)).summary.revision, rev)) return false;
        }
        return true;
    }
};

pub const Role = enum { reader, worker, editor, owner };
pub const Principal = struct { name: Str, role: Role = .owner };
pub const Workflow = @import("Workflow.zig");
pub const workflow = Workflow.parse;
pub const Review = Workflow.Review;
pub const Phase = Workflow.Phase;
pub const TaskState = Workflow.TaskState;
pub const Operation = enum { timeline, change_action, claim, renew, release, report, finish, create, update, reopen, accept_work, request_changes, suggest, accept, dismiss, withdraw, suggestions, review, request, reply, events, policy, process, list, overview, status, inspect, snapshot, history, remove };
pub const Request = struct {
    op: Operation,
    change: ?Record.Timeline.Change = null,
    context: []const Record.model.Condition = &.{},
    project: ?Str = null,
    generation: ?Str = null,
    key: ?Str = null,
    id: ?Str = null,
    revision: ?Str = null,
    text: ?Str = null,
    message: ?Str = null,
    passed: ?bool = null,
    lease: u32 = 900,
    ready: bool = false,
    mine: bool = false,
    all: bool = false,
    box: ?Record.model.SuggestionState.Box = null,
    limit: ?usize = null,
    tag: ?Str = null,
    file: ?Str = null,
    descending: bool = false,
    updated: bool = false,
    status: ?Str = null,
    ref: ?Str = null,
    section: ?Str = null,
    kind: ?Record.Kind = null,
    dry_run: bool = false,
    conditions: ?Record.SectionText = null,
    verified: ?Str = null,
    after: ?i64 = null,
    commit: ?Str = null,
    blocked: bool = false,
    needs_me: bool = false,
    review: bool = false,
    compact: bool = false,

    pub fn jsonStringify(request: Request, writer: *std.json.Stringify) !void {
        try writer.beginObject();
        inline for (@typeInfo(Request).@"struct".field_names) |name| {
            const value = @field(request, name);
            const omit = if (comptime eq(name, "commit"))
                value == null
            else if (comptime eq(name, "blocked") or eq(name, "needs_me") or eq(name, "review") or eq(name, "compact"))
                !value
            else
                false;
            if (!omit) {
                try writer.objectField(name);
                try writer.write(value);
            }
        }
        try writer.endObject();
    }
};
pub const Attempt = struct { id: Str, task: Str, actor: Str, number: i64, expires: i64, status: Str, revision: Str, reason: ?Str = null };
pub const Report = struct { id: Str, attempt: Str, revision: Str, check: enum { recorded, passed, failed } };
pub const Document = struct { id: Str, body: Str, revision: Str };
pub const Suggestion = struct { id: Str, actor: Str, status: Str, title: Str, kind: Record.Kind, record: ?Str, body: ?Str = null };
pub const Event = struct { actor: Str, event: Str, message: ?Str, section: ?Str, created: i64 };
pub const Policy = struct {
    acceptance: State.Acceptance,
    checks: Str,
    offline: Str,
    delegation: Delegation,

    pub fn load(s: State) !Policy {
        return .{
            .acceptance = try s.acceptance(),
            .checks = try s.setting("checks") orelse "optional",
            .offline = try s.setting("offline") orelse "0",
            .delegation = try Delegation.load(s),
        };
    }
};
pub const Reply = struct {
    overview: ?Overview = null,
    history: []const Event = &.{},
    policy: ?Policy = null,
    id: ?Str = null,
    empty: bool = false,
    attempt: ?Attempt = null,
    record: ?Record.Summary = null,
    body: ?Str = null,
    items: []const Record.Summary = &.{},
    suggestions: []const Suggestion = &.{},
    attempts: []const Attempt = &.{},
    reports: []const Report = &.{},
    workflows: []const TaskState = &.{},
    documents: []const Document = &.{},
    archived: []const Str = &.{},
    removed: []const Str = &.{},
    generation: ?Str = null,
    project: ?Str = null,
    sequence: i64 = 0,
    expires: i64 = 0,
    actor: ?Str = null,
    digest: ?Str = null,
    request_id: ?Str = null,
    authority: ?Str = null,
    grant: ?Str = null,
    removal: ?@import("remove.zig").Report = null,
};
const Intent = struct { id: Str, base: ?Str, body: ?Str, ref: ?Str = null };
fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

pub fn recover(s: State, registry: ?Registry) !void {
    try materialize(s, registry);
    s.dir.deleteFile(s.project.io, "pending") catch |err| if (err != error.FileNotFound) return err;
}

fn materialize(s: State, registry: ?Registry) !void {
    const body = try s.get("SELECT body FROM intent WHERE slot=1", .{}) orelse return;
    const pending = try s.decode(Intent, body);
    const p = s.project;
    if (!Project.isId(pending.id)) return error.PendingConflict;
    if (pending.body == null) {
        if (try p.hasRecord(pending.id)) {
            const report = try @import("remove.zig").run(p, pending.ref orelse pending.id, pending.id, pending.base, false);
            if (report.blocked()) return error.PendingConflict;
        }
        return s.exec("DELETE FROM intent WHERE slot=1");
    }
    const target = try Record.parse(p.arena, pending.id, pending.body.?, null);
    const old = try p.readIfPresent(pending.id);
    if (old == null or !eq(old.?.summary.revision, target.summary.revision)) {
        if (pending.base) |base| {
            if (old == null or !eq(old.?.summary.revision, base)) return error.PendingConflict;
            try p.replaceRecord(registry, target, base);
        } else {
            if (old != null) return error.PendingConflict;
            _ = try p.publish(registry, pending.id, target.text);
        }
    }
    try s.exec("DELETE FROM intent WHERE slot=1");
}

pub const Inputs = struct {
    checked: std.StringHashMapUnmanaged(void) = .empty,
    path: std.StringHashMapUnmanaged(void) = .empty,

    pub fn validate(inputs: *Inputs, s: State, rec: Record) anyerror!void {
        const p = s.project;
        const id = rec.summary.id;
        if (inputs.checked.contains(rec.summary.revision)) return;
        if (inputs.path.count() >= 128 or (try inputs.path.getOrPut(p.arena, id)).found_existing) return error.RestrictedEvidence;
        defer _ = inputs.path.remove(id);
        for (rec.links) |link| {
            switch (link.kind) {
                .@"BASED-ON", .@"DERIVED-FROM", .@"DEPENDS-ON", .ASSUMES => {},
                .SOURCE => if (rec.summary.type == .note) continue,
                else => continue,
            }
            const target = if (Project.qualified(link.target)) |qualified| blk: {
                if (!eq(p.id orelse "", qualified.project)) return error.RestrictedEvidence;
                break :blk qualified.id;
            } else link.target;
            if (!Project.isId(target) or !try p.hasRecord(target)) return error.RestrictedEvidence;
            var input = try p.read(target);
            if (link.properties.revision) |rev| if (!eq(input.summary.revision, rev)) {
                const body = try s.get("SELECT body FROM versions WHERE id=? AND revision=?", .{ target, rev }) orelse return error.RestrictedEvidence;
                input = try Record.parse(p.arena, target, body, null);
                if (!eq(input.summary.revision, rev)) return error.RestrictedEvidence;
            };
            try inputs.validate(s, input);
        }
        try inputs.checked.put(p.arena, rec.summary.revision, {});
    }
};

fn stage(s: State, registry: ?Registry, old: ?Record, record: Record) !Reply {
    const p = s.project;
    const id = record.summary.id;
    try p.validateLinks(record);
    if (try s.setting("hosted") != null) {
        var inputs: Inputs = .{};
        try inputs.validate(s, record);
    }
    if (record.summary.slug) |slug| {
        const guard = try p.lockSlug(registry, id, slug);
        guard.close(p.io);
    }
    if (old) |prior| {
        if (!eq(prior.summary.created, record.summary.created)) return error.InvalidRecord;
        try @import("Catalog.zig").validateEdit(p, prior, record);
        try s.version(prior);
    } else if (try p.hasRecord(id)) return error.StaleRevision;
    try s.version(record);
    const intent = Intent{ .id = id, .base = if (old) |r| r.summary.revision else null, .body = record.text };
    try s.write("INSERT INTO intent VALUES(1,?)", .{try s.encode(intent)});
    return .{ .id = id, .record = record.summary };
}

fn readAttempt(s: State, q: *sql.sqlite3_stmt) !Attempt {
    const arena = s.project.arena;
    var status = try sqlite.copyColumn(arena, q, 5);
    const expiry = sql.sqlite3_column_int64(q, 4);
    if (eq(status, "active") and expiry <= s.now()) status = "expired";
    return .{ .id = try sqlite.copyColumn(arena, q, 0), .task = try sqlite.copyColumn(arena, q, 1), .actor = try sqlite.copyColumn(arena, q, 2), .number = sql.sqlite3_column_int64(q, 3), .expires = expiry, .status = status, .revision = try sqlite.copyColumn(arena, q, 6) };
}

fn attempt(s: State, id: Str) !Attempt {
    const q = try s.prepare("SELECT id,task,actor,number,expiry,status,revision FROM attempts WHERE id=?", .{id});
    defer _ = sql.sqlite3_finalize(q);
    if (!try sqlite.step(q)) return error.UnknownAttempt;
    var a = try readAttempt(s, q);
    if (eq(a.status, "released")) a.reason = try s.get("SELECT reason FROM releases WHERE id=?", .{id});
    return a;
}

fn taskHistory(s: State, id: Str, reply: *Reply) !void {
    const arena = s.project.arena;
    var attempts: std.ArrayList(Attempt) = .empty;
    const leases = try s.prepare("SELECT a.id,a.task,a.actor,a.number,a.expiry,a.status,a.revision,r.reason FROM attempts a LEFT JOIN releases r ON r.id=a.id WHERE a.task=? ORDER BY a.number DESC", .{id});
    defer _ = sql.sqlite3_finalize(leases);
    while (try sqlite.step(leases)) {
        var a = try readAttempt(s, leases);
        a.reason = try sqlite.copyOptionalColumn(arena, leases, 7);
        try attempts.append(arena, a);
    }
    reply.attempts = attempts.items;
    if (attempts.items.len == 0) return;
    var reports: std.ArrayList(Report) = .empty;
    const rows = try s.prepare("SELECT r.id,r.attempt,r.revision,r.passed FROM reports r JOIN attempts a ON a.id=r.attempt WHERE a.task=? ORDER BY r.rowid DESC", .{id});
    defer _ = sql.sqlite3_finalize(rows);
    while (try sqlite.step(rows)) {
        try reports.append(arena, .{
            .id = try sqlite.copyColumn(arena, rows, 0),
            .attempt = try sqlite.copyColumn(arena, rows, 1),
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

const ActiveAttempts = std.StringArrayHashMapUnmanaged(?Attempt);

pub fn activeAttempts(s: State, ids_only: bool) !ActiveAttempts {
    const p = s.project;
    var active: ActiveAttempts = .empty;
    const q = try s.prepare("SELECT id,task,actor,number,expiry,status,revision FROM attempts WHERE status='active' AND expiry>?", .{s.now()});
    defer _ = sql.sqlite3_finalize(q);
    while (try sqlite.step(q)) {
        if (ids_only) {
            try active.put(p.arena, try sqlite.copyColumn(p.arena, q, 1), null);
        } else {
            const a = try readAttempt(s, q);
            try active.put(p.arena, a.task, a);
        }
    }
    return active;
}

pub const TaskFilter = struct {
    actor: Principal,
    request: *const Request,
    active: ActiveAttempts,

    pub fn includes(filter: *const TaskFilter, id: Str, blocked: bool, flow: Workflow) bool {
        const r = filter.request;
        if (r.id) |expected| if (!eq(expected, id)) return false;
        if (r.blocked and !blocked) return false;
        if (r.needs_me and (flow.phase != .submitted or blocked or @backingInt(filter.actor.role) < @backingInt(Role.editor))) return false;
        if ((r.ready or r.op == .claim) and !flow.eligible(filter.actor.name)) return false;
        if (r.op == .claim and r.review != (flow.phase == .review)) return false;
        const lease = filter.active.get(id) orelse return !r.mine;
        const a = lease orelse return false;
        return !r.mine or eq(a.actor, filter.actor.name);
    }
};

fn listTasks(s: State, actor: Principal, r: Request) !Reply {
    const p = s.project;
    const ready = r.ready or r.op == .claim;
    var states: index.ListStates = .empty;
    var flows: index.Workflows = .empty;
    const filter: TaskFilter = .{ .actor = actor, .request = &r, .active = try activeAttempts(s, ready) };
    const compact_status = r.op == .status and r.compact;
    var counts: Record.Counts = undefined;
    const rows = try index.list(p, .{
        .kind = .task,
        .task_status = if (r.all) null else "OPEN",
        .ready = ready,
        .tag = r.tag,
        .file = r.file,
        .descending = r.descending,
        .sort_by = if (r.updated) .updated else .created,
        .ids = if (compact_status or r.mine) filter.active.keys() else null,
        .counts_by_kind = if (compact_status) &counts else null,
        .states = if (compact_status) null else &states,
        .workflows = if (compact_status) null else &flows,
        .tasks = if (compact_status) null else &filter,
        .reviews_only = r.needs_me or (r.op == .claim and r.review),
        .limit = if (r.op == .claim) 1 else r.limit,
    });
    var attempts: std.ArrayList(Attempt) = .empty;
    for (rows) |row| {
        if (filter.active.get(row.id) orelse null) |a| try attempts.append(p.arena, a);
    }
    if (compact_status) return .{
        .overview = .{ .items = .{ .counts = .{ .tasks = counts.get(.task) } } },
        .attempts = attempts.items,
    };
    const workflows = try p.arena.alloc(TaskState, rows.len);
    for (rows, workflows) |row, *task| {
        task.* = .{ .id = row.id, .workflow = flows.get(row.id).?, .blocked = states.get(row.id) == .blocked };
    }
    return .{ .items = rows, .attempts = attempts.items, .workflows = workflows };
}

fn authoritative(s: State, rec: Record) !void {
    if (try s.setting("hosted") == null) return;
    const rev = try s.get("SELECT revision FROM versions WHERE id=? ORDER BY seq DESC LIMIT 1", .{rec.summary.id}) orelse return error.PendingConflict;
    if (!eq(rev, rec.summary.revision)) return error.PendingConflict;
}

fn resolveRecord(s: State, registry: ?Registry, ref: Str) !Str {
    const p = s.project;
    if (!Project.isSuggestionId(ref)) {
        return p.resolve(ref) catch |err| {
            if (err != error.MissingRecord or !std.mem.startsWith(u8, ref, "s-") or !Project.isIdPrefix(ref[2..])) return err;
            return resolveSuggestedWork(s, registry, ref);
        };
    }
    return resolveSuggestedWork(s, registry, ref);
}

fn resolveSuggestedWork(s: State, registry: ?Registry, ref: Str) !Str {
    const p = s.project;
    const suggestion, const id = if (try s.setting("hosted") != null) blk: {
        const q = try s.prepare("SELECT id,record FROM proposals WHERE substr(id,1,length(?1))=?1 LIMIT 2", .{ref});
        defer _ = sql.sqlite3_finalize(q);
        if (!try sqlite.step(q)) return error.MissingRecord;
        const suggestion_id = try sqlite.copyColumn(p.arena, q, 0);
        const target = try sqlite.copyOptionalColumn(p.arena, q, 1);
        if (try sqlite.step(q)) return error.Ambiguous;
        break :blk .{ suggestion_id, target orelse return error.NotReady };
    } else blk: {
        const item = try @import("Suggestion.zig").get(registry orelse return error.MissingRecord, p.id orelse return error.MissingRecord, .inbox, ref);
        if (item.state.status != .accepted or item.type != .task) return error.NotReady;
        break :blk .{ item.id, item.state.record_id orelse return error.MissingRecord };
    };
    const record = try p.readIfPresent(id) orelse return error.MissingRecord;
    if (record.summary.type != .task or !eq(record.suggestion orelse "", suggestion)) return error.NotReady;
    return id;
}

fn claim(s: State, registry: ?Registry, actor: Principal, r: Request) !Reply {
    const p = s.project;
    const item = if (r.id) |id| try p.read(try resolveRecord(s, registry, id)) else blk: {
        const choices = (try listTasks(s, actor, r)).items;
        if (choices.len == 0) return .{ .empty = true };
        const rec = try p.read(choices[0].id);
        if (!eq(choices[0].revision, rec.summary.revision)) return error.StaleRevision;
        break :blk rec;
    };
    try authoritative(s, item);
    if (!item.taskHasStatus("OPEN") or try s.active(item.summary.id) != null) return error.NotReady;
    const flow = try workflow(item);
    if (!flow.eligible(actor.name) or (r.review and flow.phase != .review)) return error.NotReady;
    if (r.tag) |tag| if (!index.contains(item.tags, tag)) return error.NotReady;
    try checkPrerequisites(p, item);
    const task = item.summary.id;
    const id = try s.id("a-");
    try s.write("UPDATE attempts SET status='expired' WHERE status='active' AND expiry<=?", .{s.now()});
    try s.write("INSERT INTO attempts SELECT ?,?,?,coalesce(max(number),0)+1,?,'active',? FROM attempts WHERE task=?", .{ id, task, actor.name, s.now() + r.lease, item.summary.revision, task });
    const states = try p.arena.alloc(TaskState, 1);
    states[0] = .{ .id = task, .workflow = flow };
    return .{ .id = id, .attempt = try attempt(s, id), .record = item.summary, .body = item.text, .workflows = states };
}

fn checkPrerequisites(p: Project, record: Record) !void {
    for (record.links) |link| if (link.kind == .@"DEPENDS-ON") {
        if (!(try p.read(link.target)).taskHasStatus("CLOSED")) return error.NotReady;
    };
}

const Check = struct { id: Str, revision: Str, passed: bool };

fn latestCheck(s: State, id: Str) !?Check {
    const q = try s.prepare("SELECT id,revision,passed FROM reports WHERE attempt=? AND passed>=0 ORDER BY rowid DESC LIMIT 1", .{id});
    defer _ = sql.sqlite3_finalize(q);
    if (!try sqlite.step(q)) return null;
    return .{ .id = try sqlite.copyColumn(s.project.arena, q, 0), .revision = try sqlite.copyColumn(s.project.arena, q, 1), .passed = sql.sqlite3_column_int(q, 2) == 1 };
}

fn finish(s: State, registry: ?Registry, r: Request, a: Attempt, previous: Record) !Reply {
    const p = s.project;
    try checkPrerequisites(p, previous);
    const flow = try workflow(previous);
    if (!flow.eligible(a.actor)) return error.NotReady;
    var required = flow.phase == .review or eq(try s.setting("checks") orelse "optional", "required");
    for (previous.properties) |prop| if (eq(prop.key, "CHECK") and eq(prop.value, "required")) {
        required = true;
    };
    var check_ref: ?Str = null;
    if (required) {
        const check = try latestCheck(s, a.id) orelse return error.CheckRequired;
        if (!check.passed) return error.CheckRequired;
        const report = try p.readIfPresent(check.id) orelse return error.CheckRequired;
        if (!eq(report.summary.revision, check.revision)) return error.CheckRequired;
        check_ref = try p.arena.print("{s}@{s}", .{ check.id, check.revision });
    }
    const updated = try flow.finish(p, try previous.ensureCreation(p.arena), .{
        .actor = a.actor,
        .attempt = a.id,
        .message = r.message,
        .commit = r.commit,
        .check = check_ref,
        .capture = .{ .date = r.verified, .conditions = r.conditions },
    });
    try s.write("UPDATE attempts SET status='finished' WHERE id=?", .{a.id});
    return stage(s, registry, previous, updated);
}

fn release(s: State, id: Str, reason: ?Str) !void {
    try s.write("UPDATE attempts SET status='released' WHERE id=?", .{id});
    if (reason) |text| try s.write("INSERT INTO releases VALUES(?,?)", .{ id, text });
}

fn returnFailedReview(s: State, registry: ?Registry, a: Attempt, message: ?Str) !void {
    const check = try latestCheck(s, a.id) orelse return;
    if (check.passed) return;
    const p = s.project;
    const task = try p.readIfPresent(a.task) orelse return;
    if (!eq(task.summary.revision, a.revision) or (try workflow(task)).phase != .review) return;
    try authoritative(s, task);
    const report = try p.readIfPresent(check.id);
    const body = if (report) |rec| blk: {
        if (!eq(rec.summary.revision, check.revision)) break :blk "";
        const start = @intFromPtr(rec.sections[0].text.ptr) - @intFromPtr(rec.text.ptr);
        break :blk std.mem.trim(u8, rec.text[start..], " \t\n\r");
    } else "";
    const reason = try p.arena.print("Review failed in {s}. {s} {s}", .{ check.id, body, message orelse "" });
    const updated = try Workflow.requestChanges(p, task, a.actor, std.mem.trimEnd(u8, reason, " "), try p.arena.print("{s}@{s}", .{ check.id, check.revision }));
    _ = try stage(s, registry, task, updated);
}

fn reviewTask(s: State, registry: ?Registry, actor: Principal, r: Request) !Reply {
    const p = s.project;
    const id = try resolveRecord(s, registry, r.id orelse return error.InvalidInput);
    const task = try p.read(id);
    try authoritative(s, task);
    if (r.revision) |rev| if (!eq(task.summary.revision, rev)) return error.StaleRevision;
    const flow = try workflow(task);
    if (flow.phase != .submitted and flow.phase != .review) return error.NotReady;
    if (try s.active(id)) |claim_id| {
        const a = try attempt(s, claim_id);
        if (r.op != .request_changes or !eq(a.actor, actor.name)) return error.AlreadyClaimed;
        if (!eq(task.summary.revision, a.revision)) return error.StaleRevision;
        try release(s, claim_id, r.message);
    } else if (actor.role == .worker) return error.AccessDenied;
    if (r.op == .request_changes) {
        const updated = try Workflow.requestChanges(p, task, actor.name, r.message orelse return error.InvalidInput, null);
        return stage(s, registry, task, updated);
    }
    try checkPrerequisites(p, task);
    return stage(s, registry, task, try flow.approve(p, task, actor.name));
}

fn changeAttempt(s: State, registry: ?Registry, actor: Principal, r: Request) !Reply {
    const p = s.project;
    const a = try attempt(s, r.id orelse return error.InvalidInput);
    if (!eq(a.actor, actor.name)) return error.AccessDenied;
    if (!eq(a.status, "active")) return error.StaleAttempt;
    if (r.op == .release) {
        try release(s, a.id, r.message);
        try returnFailedReview(s, registry, a, r.message);
        return .{ .id = a.id, .attempt = try attempt(s, a.id) };
    }
    const task = try p.read(a.task);
    try authoritative(s, task);
    if (!task.taskHasStatus("OPEN") or !eq(task.summary.revision, a.revision)) return error.StaleRevision;
    if (r.revision) |rev| if (!eq(rev, a.revision)) return error.StaleRevision;
    if (r.op == .renew) {
        try s.write("UPDATE attempts SET expiry=? WHERE id=?", .{ s.now() + r.lease, a.id });
        return .{ .id = a.id, .attempt = try attempt(s, a.id) };
    }
    if (r.op == .finish) return finish(s, registry, r, a, task);
    const id = try Project.newId(p.arena, p.io);
    var rec = try Record.parse(p.arena, id, r.text orelse return error.InvalidInput, null);
    if (rec.actions.len != 0 or rec.summary.type != .note or rec.content.execution.run != null or rec.suggestion != null) return error.InvalidInput;
    for (rec.properties) |prop| if (eq(prop.key, "ATTEMPT") or eq(prop.key, "CHECK")) return error.InvalidInput;
    const meta = try p.arena.print("- ATTEMPT: {s}\n- PRODUCER: {s}\n- RUN: {s}\n- EVENT: {s}\n- SOURCE: {s}@{s}\n- CHECK: {s}\n", .{ a.id, a.actor, a.id, id, a.task, a.revision, if (r.passed) |ok| if (ok) "passed" else "failed" else "recorded" });
    const body = @intFromPtr(rec.sections[0].text.ptr) - @intFromPtr(rec.text.ptr);
    const text = try std.mem.concat(p.arena, u8, &.{ rec.text[0..body], meta, rec.text[body..] });
    rec = try Record.parse(p.arena, id, text, null);
    rec = try rec.withAction(p.arena, try Record.Timeline.creation(p.arena, rec, a.actor));
    try s.write("INSERT INTO reports VALUES(?,?,?,?)", .{ id, a.id, rec.summary.revision, @as(i64, if (r.passed) |ok| @intFromBool(ok) else -1) });
    return stage(s, registry, null, rec);
}

fn authorize(actor: Principal, op: Operation) !void {
    const minimum: Role = switch (op) {
        .timeline, .list, .overview, .inspect, .history, .snapshot, .status, .policy => .reader,
        .create, .change_action, .claim, .renew, .report, .finish, .release, .request_changes, .suggest, .withdraw, .suggestions, .reply, .events => .worker,
        else => .editor,
    };
    if (@backingInt(actor.role) < @backingInt(minimum)) return error.AccessDenied;
}

pub fn readSuggestions(s: State, actor: Principal, r: Request) ![]const Suggestion {
    var rows: std.ArrayList(Suggestion) = .empty;
    const query = "SELECT id,actor,body,status,record FROM proposals ORDER BY rowid";
    const q = try s.prepare(if (r.descending) query ++ " DESC" else query, .{});
    defer _ = sql.sqlite3_finalize(q);
    const p = s.project;
    while (try sqlite.step(q)) {
        const id = try sqlite.copyColumn(p.arena, q, 0);
        const author = try sqlite.copyColumn(p.arena, q, 1);
        const status = try sqlite.copyColumn(p.arena, q, 3);
        const box: Record.model.SuggestionState.Box = if (eq(author, actor.name)) .outbox else .inbox;
        if (actor.role == .worker and box == .inbox) continue;
        if (r.box != null and r.box != box) continue;
        if (r.status) |state| {
            if (!eq(state, status)) continue;
        } else if (!r.all and !eq(status, "pending") and r.id == null) continue;
        if (r.id) |key| {
            if (std.mem.startsWith(u8, key, "s-") and Project.isIdPrefix(key[2..])) {
                if (!std.mem.startsWith(u8, id, key)) continue;
            } else if (!eq(key, id)) continue;
        }
        const body = try sqlite.copyColumn(p.arena, q, 2);
        const rec = try Record.parse(p.arena, "", body, null);
        if (r.kind) |kind| if (kind != rec.summary.type) continue;
        if (r.tag) |tag| if (!index.contains(rec.tags, tag)) continue;
        if (r.file) |file| if (!index.contains(rec.files, file)) continue;
        try rows.append(p.arena, .{ .id = id, .actor = author, .status = status, .title = rec.summary.title, .kind = rec.summary.type, .record = try sqlite.copyOptionalColumn(p.arena, q, 4), .body = if (r.id != null) body else null });
        if (rows.items.len >= (r.limit orelse std.math.maxInt(usize))) break;
    }
    return rows.items;
}

fn logEvent(s: State, actor: Principal, r: Request, id: Str) !void {
    try s.write("INSERT INTO events VALUES(?,?,?,?,?,?)", .{ id, actor.name, @tagName(r.op), r.message, r.section, s.now() });
}

fn handleSuggestion(s: State, registry: ?Registry, actor: Principal, r: Request) !Reply {
    const p = s.project;
    if (r.op == .suggest) {
        const body = r.text orelse return error.InvalidInput;
        const rec = try Record.parse(p.arena, "", body, null);
        if (rec.summary.type == .task and !rec.taskHasStatus("OPEN")) return error.InvalidInput;
        if (rec.actions.len != 0) return error.InvalidInput;
        try Workflow.validateWrite(null, rec);
        try p.validateLinks(rec);
        const id = try s.id("s-");
        try logEvent(s, actor, r, id);
        try s.write("INSERT INTO proposals VALUES(?,?,?,'pending',NULL,NULL)", .{ id, actor.name, body });
        return .{ .id = id };
    }
    var filter = r;
    if (r.op == .accept) filter.kind = null;
    const items = try readSuggestions(s, actor, filter);
    if (r.op == .suggestions) return .{ .suggestions = items };
    if (items.len > 1) return error.Ambiguous;
    const item = if (items.len == 1 and r.id != null) items[0] else return error.NoSuggestion;
    if (r.op == .events) {
        const q = try s.prepare("SELECT actor,event,message,section,created FROM events WHERE proposal=? ORDER BY rowid", .{item.id});
        defer _ = sql.sqlite3_finalize(q);
        var history: std.ArrayList(Event) = .empty;
        while (try sqlite.step(q)) {
            const action = try sqlite.copyColumn(p.arena, q, 1);
            if (eq(action, "review") and actor.role == .worker) continue;
            try history.append(p.arena, .{ .actor = try sqlite.copyColumn(p.arena, q, 0), .event = action, .message = try sqlite.copyOptionalColumn(p.arena, q, 2), .section = try sqlite.copyOptionalColumn(p.arena, q, 3), .created = sql.sqlite3_column_int64(q, 4) });
        }
        return .{ .id = item.id, .history = history.items, .suggestions = items };
    }
    if (r.kind) |kind| if (kind != item.kind) return error.SuggestionType;
    if (r.op == .accept and eq(item.status, "accepted")) return .{ .id = item.record, .record = (try p.read(item.record.?)).summary };
    if (!eq(item.status, "pending")) return error.NotPending;
    if ((r.op == .withdraw or r.op == .reply) and !eq(item.actor, actor.name)) return error.AccessDenied;
    try logEvent(s, actor, r, item.id);
    if (r.op == .review or r.op == .request or r.op == .reply) {
        if (r.message == null or r.message.?.len == 0) return error.InvalidInput;
        return .{ .id = item.id };
    }
    if (r.op != .accept) {
        try s.write("UPDATE proposals SET status=?,reason=? WHERE id=?", .{ @as(Str, if (r.op == .dismiss) "dismissed" else "withdrawn"), r.message, item.id });
        return .{ .id = item.id };
    }
    if (try s.acceptance() == .disabled) return error.AcceptanceDisabled;
    if (item.kind == .rule and r.kind != .rule) return error.RuleApproval;
    const id = try Project.newId(p.arena, p.io);
    const rec = try Record.parse(p.arena, id, item.body.?, null);
    if (actor.role != .owner and try changesRule(p, rec)) return error.RuleOwner;
    const body = @intFromPtr(rec.sections[0].text.ptr) - @intFromPtr(rec.text.ptr);
    const text = try p.arena.print("{s}- SUGGESTION: {s}\n{s}", .{ rec.text[0..body], item.id, rec.text[body..] });
    try s.write("UPDATE proposals SET status='accepted',record=? WHERE id=?", .{ id, item.id });
    const accepted = try Record.parse(p.arena, id, text, null);
    var created = try Record.Timeline.creation(p.arena, accepted, actor.name);
    try created.put(p.arena, "suggestion", item.id);
    try created.put(p.arena, "sender", item.actor);
    return stage(s, registry, null, try accepted.withAction(p.arena, created));
}

fn changesRule(p: Project, rec: Record) !bool {
    if (rec.summary.type == .rule) for (rec.links) |link| {
        if (link.properties.supersedes) return true;
        if (link.kind == .EXTENDS and rec.domain().overrides((try p.read(link.target)).domain())) return true;
    };
    return false;
}

fn apply(s: State, registry: ?Registry, actor: Principal, r: Request) !Reply {
    const p = s.project;
    switch (r.op) {
        .timeline, .change_action => {
            const id = try resolveRecord(s, registry, r.id orelse return error.InvalidInput);
            const rec = try p.read(id);
            if (r.op == .timeline) return .{
                .id = id,
                .body = rec.text,
                .record = rec.summary,
                .attempt = if (try s.active(id)) |lease| try attempt(s, lease) else null,
            };
            try authoritative(s, rec);
            if (r.revision) |rev| if (!eq(rec.summary.revision, rev)) return error.StaleRevision;
            if (try s.active(id) != null) return error.AlreadyClaimed;
            const change = r.change orelse return error.InvalidInput;
            if (actor.role == .worker and (change.operation == .plan or change.operation == .cancel)) return error.AccessDenied;
            const result = try Record.Timeline.change(p, try rec.ensureCreation(p.arena), actor.name, change, r.context);
            var reply = try stage(s, registry, rec, result.record);
            reply.id = result.id;
            return reply;
        },
        .policy => return .{ .policy = try Policy.load(s) },
        .overview => return .{ .overview = try Overview.load(s, registry, actor, r) },
        .claim => return claim(s, registry, actor, r),
        .renew, .report, .release, .finish => return changeAttempt(s, registry, actor, r),
        .accept_work, .request_changes => return reviewTask(s, registry, actor, r),
        .suggest, .withdraw, .accept, .dismiss, .suggestions, .events, .review, .request, .reply => return handleSuggestion(s, registry, actor, r),
        .create, .update, .reopen => {
            const id = if (r.op == .create) try Project.newId(p.arena, p.io) else try resolveRecord(s, registry, r.id orelse return error.InvalidInput);
            const old = if (r.op == .create) null else try p.read(id);
            if (old) |prior| {
                try authoritative(s, prior);
                if (r.revision) |rev| {
                    if (!eq(prior.summary.revision, rev)) return error.StaleRevision;
                } else if (r.op != .reopen) return error.StaleRevision;
                if (try s.active(id) != null) return error.AlreadyClaimed;
                if (r.op == .reopen) {
                    if (r.text != null) return error.InvalidInput;
                    const reopened = try Workflow.reopen(p, try prior.ensureCreation(p.arena), actor.name);
                    return stage(s, registry, prior, reopened);
                }
            }
            const text = r.text orelse return error.InvalidInput;
            const rec = try Record.parse(p.arena, id, text, null);
            try Workflow.validateWrite(old, rec);
            if (actor.role != .owner and rec.summary.type == .rule and (old != null or try changesRule(p, rec))) return error.RuleOwner;
            const prior = old orelse {
                if (rec.actions.len != 0) return error.InvalidInput;
                if (rec.summary.type == .task and !rec.taskHasStatus("OPEN")) return error.InvalidInput;
                var created = try Record.Timeline.creation(p.arena, rec, actor.name);
                const saved = try verification.moveFiles(rec, p.arena, &created);
                return stage(s, registry, null, try saved.withAction(p.arena, created));
            };
            if (prior.summary.type != rec.summary.type or !rec.sameActions(prior)) return error.InvalidInput;
            if (rec.summary.type == .task and !eq(prior.summary.status.?, rec.summary.status.?)) return error.InvalidInput;
            if (eq(prior.summary.revision, rec.summary.revision)) return .{ .id = id, .record = prior.summary };
            const revision = try rec.contentRevision(p.arena);
            if (r.verified) |date| {
                if (!eq(rec.verified orelse "", date) or !eq(revision, try prior.contentRevision(p.arena))) return error.InvalidInput;
                const check = try verification.Check.fromSection(p.arena, rec.sections[rec.sections.len - 1]) orelse return error.InvalidInput;
                if (!eq(check.at[0..10], date) or !check.matches(rec.conditions)) return error.InvalidInput;
            }
            const base = if (prior.actions.len == 0) try rec.withAction(p.arena, try Record.Timeline.creation(p.arena, prior, null)) else rec;
            const name: Str = if (r.verified != null) "verified" else "edit";
            var action = Record.Timeline.Action.event(try Project.newId(p.arena, p.io), name, revision, .{ .at = rec.summary.updated, .actor = actor.name });
            try action.put(p.arena, "date", r.verified);
            const saved = try verification.moveFiles(base, p.arena, &action);
            return stage(s, registry, prior, try saved.withAction(p.arena, action));
        },
        .status, .list => {
            var filter = r;
            if (r.id) |ref| {
                if (!Project.isId(ref)) filter.id = try resolveRecord(s, registry, ref);
            }
            var reply = try listTasks(s, actor, filter);
            reply.actor = actor.name;
            reply.project = p.id;
            reply.generation = try s.generation();
            reply.authority = try s.setting("authority");
            return reply;
        },
        .inspect => {
            const a = try attempt(s, r.id orelse return error.InvalidInput);
            return .{ .id = a.id, .attempt = a, .record = (try p.read(a.task)).summary };
        },
        .history => {
            const id = r.id orelse return error.InvalidInput;
            if (r.revision) |rev| {
                const body = try s.get("SELECT body FROM versions WHERE id=? AND revision=?", .{ id, rev }) orelse return error.MissingRecord;
                return .{ .id = id, .body = body };
            }
            const versions = try s.history(id, r.compact);
            if (r.compact) return .{
                .body = if (versions.revisions.len != 0) try std.mem.join(p.arena, "\n", versions.revisions) else null,
                .archived = versions.archived,
            };
            var reply = Reply{ .items = versions.items, .workflows = versions.workflows, .archived = versions.archived };
            if (reply.workflows.len != 0) try taskHistory(s, id, &reply);
            return reply;
        },
        .remove => {
            const id = r.id orelse return error.InvalidInput;
            if (try s.active(id) != null) return error.AlreadyClaimed;
            const old = try p.read(id);
            try authoritative(s, old);
            if (actor.role != .owner and old.summary.type == .rule) return error.AccessDenied;
            var result = try @import("remove.zig").run(p, r.ref orelse id, id, r.revision orelse return error.StaleRevision, true);
            result.dry_run = r.dry_run;
            if (result.blocked()) return .{ .id = id, .removal = result };
            if (!r.dry_run) {
                result.removed = true;
                const pending = Intent{ .id = id, .base = old.summary.revision, .body = null, .ref = r.ref };
                try s.write("INSERT INTO intent VALUES(1,?)", .{try s.encode(pending)});
                try s.version(old);
                try s.write("INSERT INTO versions(id,revision,body) VALUES(?,'','')", .{id});
            }
            return .{ .id = id, .removal = result };
        },
        .process, .snapshot => return error.InvalidInput,
    }
}

fn requestHash(s: State, r: Request) !Str {
    var normalized = r;
    if (r.text) |text| {
        if (std.mem.find(u8, text, "\n- CREATED: ")) |pos| {
            const after = std.mem.findPos(u8, text, pos + 1, "\n- UPDATED: ") orelse pos;
            const tail = std.mem.findScalarPos(u8, text, after + 1, '\n') orelse text.len;
            normalized.text = try std.mem.concat(s.project.arena, u8, &.{ text[0..pos], text[tail..] });
        }
    }
    return Record.revision(s.project.arena, try s.encode(normalized));
}

pub fn perform(s: State, registry: ?Registry, actor: Principal, r: Request) anyerror!Reply {
    try authorize(actor, r.op);
    if (r.id) |id| switch (r.op) {
        .update, .history, .remove => if (!Project.isId(id)) return error.InvalidInput,
        else => {},
    };
    if (r.lease == 0 or r.lease > 86400) return error.InvalidInput;
    if (r.limit == 0) return error.InvalidInput;
    try recover(s, registry);
    if (r.generation) |generation| try s.validate(generation);
    if (r.project) |id| if (!eq(id, s.project.id orelse "")) return error.GenerationChanged;
    if (r.op == .process) {
        if (try s.acceptance() != .automatic) return error.AcceptanceDisabled;
        const delegation = try Delegation.load(s);
        const pending = try readSuggestions(s, actor, .{ .op = .suggestions });
        var accepted: std.ArrayList(Suggestion) = .empty;
        for (pending) |item| {
            const body = try s.get("SELECT body FROM proposals WHERE id=?", .{item.id}) orelse continue;
            const rec = try Record.parse(s.project.arena, item.id, body, null);
            if (!try delegation.allows(s.project, item.actor, rec)) continue;
            var reviewed = item;
            if (!r.dry_run) {
                const result = try perform(s, registry, actor, .{ .op = .accept, .id = item.id, .key = item.id });
                reviewed.record = result.id;
                reviewed.status = "accepted";
            }
            try accepted.append(s.project.arena, reviewed);
        }
        return .{ .suggestions = accepted.items };
    }
    const read = switch (r.op) {
        .timeline, .inspect, .list, .overview, .status, .history, .suggestions, .events, .policy => true,
        else => false,
    };
    if (read) {
        const reply = try apply(s, registry, actor, r);
        if (r.compact and (r.op == .list or r.op == .suggestions)) {
            return .{ .overview = try Overview.fromList(s, registry, actor, reply) };
        }
        return reply;
    }
    var hash: Str = "";
    if (r.key) |key| {
        if (key.len == 0 or key.len > 255) return error.InvalidInput;
        if (try s.get("SELECT key FROM retired WHERE actor=? AND key=?", .{ actor.name, key }) != null) return error.KeyReused;
        hash = try requestHash(s, r);
        const q = try s.prepare("SELECT request,response FROM receipts WHERE actor=? AND key=?", .{ actor.name, key });
        defer _ = sql.sqlite3_finalize(q);
        if (try sqlite.step(q)) {
            if (!eq(try sqlite.column(q, 0), hash)) return error.KeyReused;
            return s.decode(Reply, try sqlite.column(q, 1));
        }
    }
    try s.exec("BEGIN IMMEDIATE");
    errdefer s.rollback();
    var reply = try apply(s, registry, actor, r);
    reply.project = s.project.id;
    reply.generation = try s.generation();
    reply.authority = try s.setting("authority") orelse reply.generation;
    if (r.key) |key| {
        reply.request_id = key;
        try s.write("INSERT INTO receipts VALUES(?,?,?,?)", .{ actor.name, key, hash, try s.encode(reply) });
    }
    if (try s.get("SELECT slot FROM intent", .{}) != null) try s.dir.writeFile(s.project.io, .{ .sub_path = "pending", .data = "1\n", .flags = .{ .exclusive = true } });
    try s.exec("COMMIT");
    try recover(s, registry);
    return reply;
}

test "limits follow eligibility and compact status includes every open task" {
    const testing = std.testing;
    var checkout: @import("TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const s = try State.open(p);
    defer s.close();
    const actor = Principal{ .name = "owner" };
    for (0..3) |_| _ = try p.createRecord(null, "Build", .task, "");
    const tasks = (try perform(s, null, actor, .{ .op = .list })).items;
    const first = try perform(s, null, actor, .{ .op = .claim, .id = tasks[0].id });
    const other = Principal{ .name = "worker" };
    _ = try perform(s, null, other, .{ .op = .claim, .id = tasks[1].id });
    const request = Request{ .op = .list, .ready = true, .limit = 1 };
    const ready = try perform(s, null, actor, request);
    try testing.expectEqual(1, ready.items.len);
    try testing.expectEqualStrings(tasks[2].id, ready.items[0].id);
    const mine = try perform(s, null, actor, .{ .op = .list, .mine = true, .descending = true, .limit = 1 });
    try testing.expectEqualStrings(first.id.?, mine.attempts[0].id);
    const full = try perform(s, null, actor, .{ .op = .status });
    const compact = try perform(s, null, actor, .{ .op = .status, .compact = true });
    try testing.expectEqual(3, compact.overview.?.items.counts.tasks);
    try testing.expectEqualDeep(full.attempts, compact.attempts);
    try testing.expectEqual(0, compact.items.len);
    const overview = (try perform(s, null, actor, .{ .op = .overview, .limit = 1 })).overview.?;
    try testing.expectEqual(1, overview.items.tasks.len);
    try testing.expectEqual(3, overview.items.counts.tasks);
    try p.meta.deleteTree(p.io, "cache");
    try p.meta.writeFile(p.io, .{ .sub_path = "cache", .data = "" });
    try testing.expectEqualDeep(ready.items, (try perform(s, null, actor, request)).items);
    const next = try perform(s, null, actor, .{ .op = .claim });
    try testing.expectEqualStrings(tasks[2].id, next.record.?.id);
}

test "a task retains its timeline and custom metadata through completion and reopening" {
    const testing = std.testing;
    var checkout: @import("TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const s = try State.open(p);
    defer s.close();
    const actor = Principal{ .name = "owner" };
    const headers = "- TEAM: client\n";
    const text = try Record.render(p.arena, p.io, "Example", .task, headers);
    const id = (try perform(s, null, actor, .{ .op = .create, .text = text })).id.?;
    const prior = try p.read(id);
    const update = try p.revised(prior, &.{.{ .title = "Renamed" }});
    _ = try perform(s, null, actor, .{ .op = .update, .id = id, .revision = prior.summary.revision, .text = update.text });
    const lease = (try perform(s, null, actor, .{ .op = .claim, .id = id })).id.?;
    const done = Request{ .op = .finish, .id = lease };
    try testing.expect(std.mem.endsWith(u8, try s.encode(done), "\"after\":null}"));
    _ = try perform(s, null, actor, done);
    _ = try perform(s, null, actor, .{ .op = .reopen, .id = id });
    const reopened = try p.read(id);
    try testing.expectEqualStrings("Renamed", reopened.summary.title);
    try testing.expect(std.mem.find(u8, reopened.text, headers) != null);
    try testing.expectEqual(4, reopened.actions.len);
    try testing.expectEqualStrings("reopen", reopened.actions[3].action);
    try testing.expectEqualStrings("close", reopened.actions[2].action);
    try testing.expectEqualStrings(reopened.actions[1].revision, reopened.actions[3].revision);
    try testing.expectError(error.InvalidInput, perform(s, null, actor, .{ .op = .update, .id = id, .revision = reopened.summary.revision, .text = text }));
}

test "workers and editors can add every type but only the owner changes a rule" {
    const testing = std.testing;
    var checkout: @import("TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const s = try State.open(p);
    defer s.close();
    const editor = Principal{ .name = "editor", .role = .editor };
    const alice = Principal{ .name = "alice", .role = .worker };
    for (std.enums.values(Record.Kind)) |kind| {
        const text = try Record.render(p.arena, p.io, "Added", kind, "- SUBJECT: retries\n");
        for ([_]Principal{ alice, editor }) |actor| {
            const added = try perform(s, null, actor, .{ .op = .create, .text = text });
            if (kind != .rule) continue;
            const old = try p.read(added.id.?);
            try testing.expectError(error.RuleOwner, perform(s, null, editor, .{ .op = .update, .id = old.summary.id, .revision = old.summary.revision, .text = old.text }));
            for ([_]struct { Str, Str }{
                .{ "- CONTEXT: os=macos\n", "" },
                .{ "", "+supersedes" },
            }) |entry| {
                const context, const suffix = entry;
                const link = try p.arena.print("- SUBJECT: retries\n{s}- EXTENDS: {s}{s}\n", .{ context, old.summary.id, suffix });
                const change = try Record.render(p.arena, p.io, "Changed", .rule, link);
                try testing.expectError(error.RuleOwner, perform(s, null, actor, .{ .op = .create, .text = change }));
                const suggestion = (try perform(s, null, alice, .{ .op = .suggest, .text = change })).id.?;
                try testing.expectError(error.RuleOwner, perform(s, null, editor, .{ .op = .accept, .id = suggestion, .kind = .rule }));
            }
            const link = try p.arena.print("- SUBJECT: logging\n- EXTENDS: {s}\n", .{old.summary.id});
            const extension = try Record.render(p.arena, p.io, "Extension", .rule, link);
            _ = try perform(s, null, actor, .{ .op = .create, .text = extension });
        }
        try testing.expectError(error.AccessDenied, perform(s, null, .{ .name = "reader", .role = .reader }, .{ .op = .create, .text = text }));
    }
    const rule = try Record.render(p.arena, p.io, "Suggested", .rule, "");
    const suggestion = (try perform(s, null, alice, .{ .op = .suggest, .text = rule })).id.?;
    try testing.expectError(error.AccessDenied, perform(s, null, alice, .{ .op = .accept, .id = suggestion, .kind = .rule }));
    try testing.expectError(error.RuleApproval, perform(s, null, editor, .{ .op = .accept, .id = suggestion }));
    const accepted = try perform(s, null, editor, .{ .op = .accept, .id = suggestion, .kind = .rule });
    try testing.expectEqual(Record.Kind.rule, accepted.record.?.type);
}

test "review leases and rework stay bound to the submitted task revision" {
    const testing = std.testing;
    var checkout: @import("TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const s = try State.open(p);
    defer s.close();
    const editor = Principal{ .name = "editor", .role = .editor };
    const alice = Principal{ .name = "alice", .role = .worker };
    const bob = Principal{ .name = "bob", .role = .worker };
    const text = try Record.render(p.arena, p.io, "Task", .task, "- REVIEW: both\n- SLUG: config\n");
    const id = (try perform(s, null, editor, .{ .op = .create, .text = text })).id.?;
    const impl = (try perform(s, null, alice, .{ .op = .claim, .id = "config" })).id.?;
    const submission = try perform(s, null, alice, .{ .op = .finish, .id = impl, .commit = "abcdef0" });
    const approval = Request{ .op = .accept_work, .id = id, .revision = submission.record.?.revision };
    try testing.expectError(error.AccessDenied, perform(s, null, alice, approval));
    _ = try perform(s, null, editor, approval);
    const poll = Request{ .op = .claim, .review = true };
    try testing.expect((try perform(s, null, alice, poll)).empty);
    const review = (try perform(s, null, bob, poll)).id.?;
    try s.write("UPDATE attempts SET expiry=0 WHERE id=?", .{review});
    try testing.expectError(error.StaleAttempt, perform(s, null, bob, .{ .op = .finish, .id = review }));
    try testing.expectError(error.AccessDenied, perform(s, null, bob, .{ .op = .request_changes, .id = id, .message = "Change" }));
    const next = (try perform(s, null, bob, poll)).id.?;
    const failed = try perform(s, null, bob, .{ .op = .report, .id = next, .passed = false, .text = try Record.render(p.arena, p.io, "Check failed", .note, "") });
    const change = Request{ .op = .request_changes, .id = id, .message = "Change", .key = "reject" };
    _ = try perform(s, null, bob, change);
    const fix = (try perform(s, null, alice, .{ .op = .claim })).id.?;
    _ = try perform(s, null, alice, .{ .op = .finish, .id = fix, .commit = "abcdef1" });
    _ = try perform(s, null, bob, change);
    try testing.expectError(error.StaleRevision, perform(s, null, editor, approval));
    try testing.expectError(error.StaleAttempt, perform(s, null, bob, .{ .op = .renew, .id = next }));
    const versions = try perform(s, null, editor, .{ .op = .history, .id = id });
    try testing.expectEqual(Phase.submitted, versions.workflows[0].workflow.phase);
    try testing.expectEqual(Phase.changes_requested, versions.workflows[1].workflow.phase);
    try testing.expectEqual(Phase.review, versions.workflows[2].workflow.phase);
    try testing.expectEqualStrings("abcdef1", versions.workflows[0].workflow.commit.?);
    try testing.expectEqualStrings("abcdef0", versions.workflows[2].workflow.commit.?);
    try testing.expectEqualStrings("config", versions.items[2].slug.?);
    try testing.expectEqual(4, versions.attempts.len);
    try testing.expectEqualStrings("released", versions.attempts[1].status);
    try testing.expectEqualStrings("Change", versions.attempts[1].reason.?);
    try testing.expectEqualStrings("expired", versions.attempts[2].status);
    try testing.expectEqual(1, versions.reports.len);
    try testing.expectEqualStrings(next, versions.reports[0].attempt);
    try testing.expectEqualStrings(failed.id.?, versions.reports[0].id);
    try testing.expectEqualStrings(failed.record.?.revision, versions.reports[0].revision);
    try testing.expect(versions.reports[0].check == .failed);
    const compact = try perform(s, null, editor, .{ .op = .history, .id = id, .compact = true });
    try testing.expect(compact.items.len == 0 and compact.workflows.len == 0 and compact.attempts.len == 0 and compact.reports.len == 0);
    var lines = std.mem.splitScalar(u8, compact.body.?, '\n');
    for (versions.items) |item| try testing.expectEqualStrings(item.revision, lines.next().?);
    try testing.expect(lines.next() == null);
}

test "history preserves archived revisions and shows unpublished file edits first" {
    const testing = std.testing;
    var checkout: @import("TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const s = try State.open(p);
    defer s.close();
    const actor = Principal{ .name = "owner" };
    const first = try p.publish(null, null, try Record.render(p.arena, p.io, "Original", .fact, ""));
    const id = first.id;
    try s.version(try p.read(id));
    const second = try p.update(null, id, first.revision, &.{.{ .title = "Saved" }});
    try s.version(try p.read(id));
    const old = "# Old record\n\n- TYPE: retired\n";
    const archived = try Record.revision(p.arena, old);
    try s.write("INSERT INTO versions(id,revision,body) VALUES(?,?,?),(?,'','')", .{ id, archived, old, id });
    const saved = try perform(s, null, actor, .{ .op = .history, .id = id, .compact = true });
    try testing.expectEqualStrings(try std.mem.join(p.arena, "\n", &.{ second.revision, first.revision }), saved.body.?);
    try testing.expectEqualStrings(archived, saved.archived[0]);

    const current = try p.update(null, id, second.revision, &.{.{ .title = "External" }});
    const full = try perform(s, null, actor, .{ .op = .history, .id = id });
    try testing.expectEqual(3, full.items.len);
    for (full.items, [_]Record.Summary{ current, second, first }) |item, expected| {
        try testing.expectEqualStrings(expected.revision, item.revision);
        try testing.expectEqualStrings(expected.title, item.title);
    }
    try testing.expectEqualStrings(archived, full.archived[0]);
    const compact = try perform(s, null, actor, .{ .op = .history, .id = id, .compact = true });
    try testing.expectEqualStrings(try std.mem.join(p.arena, "\n", &.{ current.revision, second.revision, first.revision }), compact.body.?);
    try testing.expectEqualStrings(archived, compact.archived[0]);
    const pinned = try perform(s, null, actor, .{ .op = .history, .id = id, .revision = archived });
    try testing.expectEqualStrings(old, pinned.body.?);
}

test "a receipt failure rolls back the claim and retrying an empty poll cannot acquire work" {
    const testing = std.testing;
    var checkout: @import("TestProject.zig") = undefined;
    const project = try checkout.open();
    defer checkout.close();
    const s = try State.open(project);
    defer s.close();
    const first = Principal{ .name = "first" };
    const second = Principal{ .name = "second" };
    const poll = Request{ .op = .claim, .key = "empty" };
    try testing.expect((try perform(s, null, first, poll)).empty);
    _ = try perform(s, null, first, .{ .op = .create, .text = try Record.render(project.arena, project.io, "Task", .task, "") });
    try testing.expect((try perform(s, null, first, poll)).empty);
    try s.exec("CREATE TRIGGER broken BEFORE INSERT ON receipts BEGIN SELECT RAISE(ABORT,'disk error'); END");
    try testing.expectError(error.IndexFailed, perform(s, null, first, .{ .op = .claim, .key = "claim" }));
    try s.exec("DROP TRIGGER broken");
    const result = try perform(s, null, second, .{ .op = .claim, .key = "claim" });
    try testing.expectEqual(1, result.attempt.?.number);
    try testing.expectEqualStrings(second.name, result.attempt.?.actor);
}

test "a committed write intent survives restart, preserves a conflicting edit and replays once" {
    const testing = std.testing;
    var checkout: @import("TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const id = try Project.newId(p.arena, p.io);
    const original = try Record.render(p.arena, p.io, "Original", .task, "");
    _ = try p.publish(null, id, original);
    const old = try p.read(id);
    const updated = try p.revised(old, &.{.{ .title = "Reviewed" }});
    {
        const s = try State.open(p);
        defer s.close();
        try s.exec("BEGIN IMMEDIATE");
        _ = try stage(s, null, old, updated);
        try s.exec("COMMIT");
    }
    _ = try p.update(null, id, old.summary.revision, &.{.{ .title = "Intervening" }});
    const s = try State.open(p);
    defer s.close();
    try testing.expectError(error.PendingConflict, perform(s, null, .{ .name = "a" }, .{ .op = .claim }));
    try testing.expectEqualStrings("Intervening", (try p.read(id)).summary.title);
    const dir = try p.records.?.openDir(p.io, id, .{});
    defer dir.close(p.io);
    try Project.writeAtomic(p.io, dir, "RECORD.md", original, .default_file);
    try recover(s, null);
    try testing.expectEqualStrings(updated.summary.revision, (try p.read(id)).summary.revision);
    try s.write("INSERT INTO intent VALUES(1,?)", .{try s.encode(Intent{ .id = id, .base = old.summary.revision, .body = updated.text })});
    try recover(s, null);
    try testing.expectEqual(2, (try s.history(id, false)).items.len);
    try testing.expect(try s.get("SELECT body FROM intent", .{}) == null);
}

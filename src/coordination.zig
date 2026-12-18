const std = @import("std");
const State = @import("State.zig");
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Overview = @import("Overview.zig");
const Capture = @import("verification.zig").Capture;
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
        if (kind != .work and kind != .observation) return false;
        if (rule.kind) |k| if (kind != k) return false;
        if (rule.from) |who| if (!eq(sender, who)) return false;
        switch (rule.require) {
            .none => {},
            .subject => if (rec.subject == null) return false,
            .command => if (kind != .observation or rec.content.observation.command == null) return false,
            .metric => if (kind != .observation or rec.content.observation.metrics.len == 0) return false,
        }
        if ((try index.duplicates(p, null, rec.summary.title, kind, rec.files)).len != 0) return false;
        for (rec.links) |link| {
            if (!Project.isId(link.target) or !try p.hasRecord(link.target)) return false;
            if (link.revision) |rev| if (!eq((try p.read(link.target)).summary.revision, rev)) return false;
        }
        return true;
    }
};

pub const Role = enum { reader, worker, editor, owner };
pub const Principal = struct { name: Str, role: Role = .owner };
pub const Operation = enum { claim, renew, release, report, finish, create, update, reopen, propose, accept, dismiss, withdraw, proposals, review, request, reply, events, policy, process, list, overview, status, inspect, snapshot, history, remove };
pub const Request = struct {
    op: Operation,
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
    sent: bool = false,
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
};
pub const Attempt = struct { id: Str, task: Str, actor: Str, number: i64, expires: i64, status: Str, revision: Str, reason: ?Str = null };
pub const Document = struct { id: Str, body: Str, revision: Str };
pub const Proposal = struct { id: Str, actor: Str, status: Str, title: Str, kind: Record.Kind, record: ?Str, body: ?Str = null };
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
    proposals: []const Proposal = &.{},
    attempts: []const Attempt = &.{},
    documents: []const Document = &.{},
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
                .@"BASED-ON", .@"DERIVED-FROM", .@"CONSTRAINED-BY", .@"DEPENDS-ON" => {},
                .SOURCE => if (rec.summary.type == .observation) continue,
                else => continue,
            }
            const target = if (Project.qualified(link.target)) |qualified| blk: {
                if (!eq(p.id orelse "", qualified.project)) return error.RestrictedEvidence;
                break :blk qualified.id;
            } else link.target;
            if (!Project.isId(target) or !try p.hasRecord(target)) return error.RestrictedEvidence;
            var input = try p.read(target);
            if (link.revision) |rev| if (!eq(input.summary.revision, rev)) {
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

pub fn activeAttempts(s: State, ids_only: bool) !std.StringHashMapUnmanaged(?Attempt) {
    const p = s.project;
    var active: std.StringHashMapUnmanaged(?Attempt) = .empty;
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

fn workList(s: State, actor: Principal, r: Request) !Reply {
    const p = s.project;
    const ready = r.ready or r.op == .claim;
    const rows = try index.list(p, .{ .kind = .work, .work_status = if (r.all) null else "OPEN", .ready = ready, .tag = r.tag, .file = r.file, .descending = r.descending, .sort_by = if (r.updated) .updated else .created, .current_only = true });
    const active = try activeAttempts(s, ready);
    var list: std.ArrayList(Record.Summary) = .empty;
    var attempts: std.ArrayList(Attempt) = .empty;
    for (rows) |row| {
        if (r.id) |id| if (!eq(id, row.id)) continue;
        if (active.get(row.id)) |entry| {
            const a = entry orelse continue;
            if (r.mine and !eq(a.actor, actor.name)) continue;
            try attempts.append(p.arena, a);
        } else if (r.mine) continue;
        try list.append(p.arena, row);
        if (r.op == .claim or list.items.len >= (r.limit orelse std.math.maxInt(usize))) break;
    }
    return .{ .items = list.items, .attempts = attempts.items };
}

fn authoritative(s: State, rec: Record) !void {
    if (try s.setting("hosted") == null) return;
    const rev = try s.get("SELECT revision FROM versions WHERE id=? ORDER BY seq DESC LIMIT 1", .{rec.summary.id}) orelse return error.PendingConflict;
    if (!eq(rev, rec.summary.revision)) return error.PendingConflict;
}

fn claim(s: State, actor: Principal, r: Request) !Reply {
    const p = s.project;
    const item = if (r.id) |id| try p.read(id) else blk: {
        const choices = (try workList(s, actor, r)).items;
        if (choices.len == 0) return .{ .empty = true };
        const rec = try p.read(choices[0].id);
        if (!eq(choices[0].revision, rec.summary.revision)) return error.StaleRevision;
        break :blk rec;
    };
    try authoritative(s, item);
    if (!item.workHasStatus("OPEN") or try s.active(item.summary.id) != null) return error.NotReady;
    if (r.tag) |tag| if (!index.contains(item.tags, tag)) return error.NotReady;
    try checkPrerequisites(p, item);
    const task = item.summary.id;
    const id = try s.id("a-");
    try s.write("UPDATE attempts SET status='expired' WHERE status='active' AND expiry<=?", .{s.now()});
    try s.write("INSERT INTO attempts SELECT ?,?,?,coalesce(max(number),0)+1,?,'active',? FROM attempts WHERE task=?", .{ id, task, actor.name, s.now() + r.lease, item.summary.revision, task });
    return .{ .id = id, .attempt = try attempt(s, id), .record = item.summary, .body = item.text };
}

fn checkPrerequisites(p: Project, record: Record) !void {
    for (record.links) |link| if (link.kind == .@"DEPENDS-ON") {
        if (!(try p.read(link.target)).workHasStatus("CLOSED")) return error.NotReady;
    };
}

fn finish(s: State, registry: ?Registry, r: Request, a: Attempt, previous: Record) !Reply {
    const p = s.project;
    try checkPrerequisites(p, previous);
    var required = eq(try s.setting("checks") orelse "optional", "required");
    for (previous.properties) |prop| if (eq(prop.key, "CHECK") and eq(prop.value, "required")) {
        required = true;
    };
    if (required) {
        const q = try s.prepare("SELECT id,revision,passed FROM reports WHERE attempt=? AND passed>=0 ORDER BY rowid DESC LIMIT 1", .{a.id});
        defer _ = sql.sqlite3_finalize(q);
        if (!try sqlite.step(q) or sql.sqlite3_column_int(q, 2) != 1) return error.CheckRequired;
        const report = try p.readIfPresent(try sqlite.column(q, 0)) orelse return error.CheckRequired;
        if (!eq(report.summary.revision, try sqlite.column(q, 1))) return error.CheckRequired;
    }
    var edits: std.ArrayList(Record.Edit) = .empty;
    for (previous.sections) |section| {
        if (std.ascii.eqlIgnoreCase(section.baseHeading(), "Next step"))
            try edits.append(p.arena, .{ .replace = .{ .section = section.heading, .text = null } });
    }
    if (r.message) |message| try edits.append(p.arena, .{ .append = .{ .section = "Resolution", .text = message } });
    const capture = Capture{ .date = r.verified, .conditions = r.conditions };
    try capture.appendEdits(p.arena, &edits);
    try edits.append(p.arena, .{ .field = .{ .key = "STATUS", .value = "CLOSED" } });
    const closed = try p.revised(previous, edits.items);
    try s.write("UPDATE attempts SET status='finished' WHERE id=?", .{a.id});
    return stage(s, registry, previous, closed);
}

fn changeAttempt(s: State, registry: ?Registry, actor: Principal, r: Request) !Reply {
    const p = s.project;
    const a = try attempt(s, r.id orelse return error.InvalidInput);
    if (!eq(a.actor, actor.name)) return error.AccessDenied;
    if (!eq(a.status, "active")) return error.StaleAttempt;
    if (r.op == .release) {
        try s.write("UPDATE attempts SET status='released' WHERE id=?", .{a.id});
        if (r.message) |reason| try s.write("INSERT INTO releases VALUES(?,?)", .{ a.id, reason });
        return .{ .id = a.id, .attempt = try attempt(s, a.id) };
    }
    const task = try p.read(a.task);
    try authoritative(s, task);
    if (!task.workHasStatus("OPEN") or !eq(task.summary.revision, a.revision)) return error.StaleRevision;
    if (r.revision) |rev| if (!eq(rev, a.revision)) return error.StaleRevision;
    if (r.op == .renew) {
        try s.write("UPDATE attempts SET expiry=? WHERE id=?", .{ s.now() + r.lease, a.id });
        return .{ .id = a.id, .attempt = try attempt(s, a.id) };
    }
    if (r.op == .finish) return finish(s, registry, r, a, task);
    const id = try Project.newId(p.arena, p.io);
    var rec = try Record.parse(p.arena, id, r.text orelse return error.InvalidInput, null);
    if (rec.summary.type != .observation or rec.content.observation.run != null or rec.suggestion != null) return error.InvalidInput;
    for (rec.properties) |prop| if (eq(prop.key, "ATTEMPT") or eq(prop.key, "CHECK")) return error.InvalidInput;
    const meta = try p.arena.print("- ATTEMPT: {s}\n- PRODUCER: {s}\n- RUN: {s}\n- EVENT: {s}\n- SOURCE: {s}@{s}\n- CHECK: {s}\n", .{ a.id, a.actor, a.id, id, a.task, a.revision, if (r.passed) |ok| if (ok) "passed" else "failed" else "recorded" });
    const body = @intFromPtr(rec.sections[0].text.ptr) - @intFromPtr(rec.text.ptr);
    const text = try std.mem.concat(p.arena, u8, &.{ rec.text[0..body], meta, rec.text[body..] });
    rec = try Record.parse(p.arena, id, text, null);
    try s.write("INSERT INTO reports VALUES(?,?,?,?)", .{ id, a.id, rec.summary.revision, @as(i64, if (r.passed) |ok| @intFromBool(ok) else -1) });
    return stage(s, registry, null, rec);
}

fn authorize(actor: Principal, op: Operation) !void {
    const minimum: Role = switch (op) {
        .list, .overview, .inspect, .history, .snapshot, .status, .policy => .reader,
        .claim, .renew, .report, .finish, .release, .propose, .withdraw, .proposals, .reply, .events => .worker,
        else => .editor,
    };
    if (@backingInt(actor.role) < @backingInt(minimum)) return error.AccessDenied;
}

pub fn readProposals(s: State, actor: Principal, r: Request) ![]const Proposal {
    var rows: std.ArrayList(Proposal) = .empty;
    const query = "SELECT id,actor,body,status,record FROM proposals ORDER BY rowid";
    const q = try s.prepare(if (r.descending) query ++ " DESC" else query, .{});
    defer _ = sql.sqlite3_finalize(q);
    const p = s.project;
    while (try sqlite.step(q)) {
        const id = try sqlite.copyColumn(p.arena, q, 0);
        const author = try sqlite.copyColumn(p.arena, q, 1);
        const status = try sqlite.copyColumn(p.arena, q, 3);
        if ((r.sent or actor.role == .worker) and !eq(author, actor.name)) continue;
        if (r.status) |state| {
            if (!eq(state, status)) continue;
        } else if (!r.all and !eq(status, "pending") and r.id == null) continue;
        if (r.id) |key| {
            if (r.op == .proposals and std.mem.startsWith(u8, key, "s-") and Project.isIdPrefix(key[2..])) {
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

fn proposal(s: State, registry: ?Registry, actor: Principal, r: Request) !Reply {
    const p = s.project;
    if (r.op == .propose) {
        const body = r.text orelse return error.InvalidInput;
        const rec = try Record.parse(p.arena, "", body, null);
        if (rec.summary.type == .work and !rec.workHasStatus("OPEN")) return error.InvalidInput;
        const id = try s.id("s-");
        try logEvent(s, actor, r, id);
        try s.write("INSERT INTO proposals VALUES(?,?,?,'pending',NULL,NULL)", .{ id, actor.name, body });
        return .{ .id = id };
    }
    var filter = r;
    if (r.op == .accept) filter.kind = null;
    const items = try readProposals(s, actor, filter);
    if (r.op == .proposals) return .{ .proposals = items };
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
        return .{ .id = item.id, .history = history.items, .proposals = items };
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
    if (item.kind == .decision and (actor.role != .owner or r.kind != .decision)) return error.DecisionApproval;
    const id = try Project.newId(p.arena, p.io);
    const rec = try Record.parse(p.arena, id, item.body.?, null);
    const body = @intFromPtr(rec.sections[0].text.ptr) - @intFromPtr(rec.text.ptr);
    const text = try p.arena.print("{s}- SUGGESTION: {s}\n{s}", .{ rec.text[0..body], item.id, rec.text[body..] });
    try s.write("UPDATE proposals SET status='accepted',record=? WHERE id=?", .{ id, item.id });
    return stage(s, registry, null, try Record.parse(p.arena, id, text, null));
}

fn apply(s: State, registry: ?Registry, actor: Principal, r: Request) !Reply {
    const p = s.project;
    switch (r.op) {
        .policy => return .{ .policy = try Policy.load(s) },
        .overview => return .{ .overview = try Overview.load(s, registry, actor, r) },
        .claim => return claim(s, actor, r),
        .renew, .report, .release, .finish => return changeAttempt(s, registry, actor, r),
        .propose, .withdraw, .accept, .dismiss, .proposals, .events, .review, .request, .reply => return proposal(s, registry, actor, r),
        .create, .update, .reopen => {
            const id = if (r.op == .create) try Project.newId(p.arena, p.io) else r.id orelse return error.InvalidInput;
            const old = if (r.op == .create) null else try p.read(id);
            if (old) |prior| {
                try authoritative(s, prior);
                if (r.revision) |rev| {
                    if (!eq(prior.summary.revision, rev)) return error.StaleRevision;
                } else if (r.op != .reopen) return error.StaleRevision;
                if (try s.active(id) != null) return error.AlreadyClaimed;
                if (r.op == .reopen) {
                    if (r.text != null) return error.InvalidInput;
                    const reopened = try p.revised(prior, &.{.{ .field = .{ .key = "STATUS", .value = "OPEN" } }});
                    return stage(s, registry, prior, reopened);
                }
            }
            const text = r.text orelse return error.InvalidInput;
            const rec = try Record.parse(p.arena, id, text, null);
            if (rec.summary.type == .decision and actor.role != .owner) return error.DecisionApproval;
            if (old) |prior| {
                if (prior.summary.type != rec.summary.type) return error.InvalidInput;
                if (rec.summary.type == .work and !eq(prior.summary.status.?, rec.summary.status.?)) return error.InvalidInput;
            } else if (rec.summary.type == .work and !rec.workHasStatus("OPEN")) return error.InvalidInput;
            return stage(s, registry, old, rec);
        },
        .status, .list => {
            var reply = try workList(s, actor, r);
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
                return .{ .id = id, .body = body, .record = (try Record.parse(p.arena, id, body, null)).summary };
            }
            return .{ .items = try s.history(id) };
        },
        .remove => {
            const id = r.id orelse return error.InvalidInput;
            if (try s.active(id) != null) return error.AlreadyClaimed;
            const old = try p.read(id);
            try authoritative(s, old);
            if (actor.role != .owner and old.summary.type == .decision) return error.AccessDenied;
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
        .update, .reopen, .history, .remove, .claim => if (!Project.isId(id)) return error.InvalidInput,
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
        const pending = try readProposals(s, actor, .{ .op = .proposals });
        var accepted: std.ArrayList(Proposal) = .empty;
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
        return .{ .proposals = accepted.items };
    }
    const read = switch (r.op) {
        .inspect, .list, .overview, .status, .history, .proposals, .events, .policy => true,
        else => false,
    };
    if (read) return apply(s, registry, actor, r);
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
    _ = try perform(s, null, first, .{ .op = .create, .text = try Record.render(project.arena, project.io, "Task", .work, "") });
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
    const original = try Record.render(p.arena, p.io, "Original", .work, "");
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
    try testing.expectEqual(2, (try s.history(id)).len);
    try testing.expect(try s.get("SELECT body FROM intent", .{}) == null);
}

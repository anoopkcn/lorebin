const std = @import("std");
const State = @import("State.zig");
const Project = @import("Project.zig");
const Registry = @import("Registry.zig");
const Record = @import("../model/Record.zig");
const Workflow = @import("../model/Workflow.zig");
const Principal = @import("../engine/Eligibility.zig").Principal;
const Command = @import("../engine/Command.zig");
const Writer = @import("Writer.zig");
const Reply = @import("../protocol/Reply.zig");
const verification = @import("verification.zig");
const Transitions = @import("Transitions.zig");
const Decisions = @import("Decisions.zig");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Str = []const u8;

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

pub fn authoritative(s: State, rec: Record) !void {
    if (try s.setting("hosted") == null) return;
    const rev = try s.get("SELECT revision FROM versions WHERE id=? ORDER BY seq DESC LIMIT 1", .{rec.summary.id}) orelse return error.PendingConflict;
    if (!eq(rev, rec.summary.revision)) return error.PendingConflict;
}

pub fn resolveRecord(s: State, registry: ?Registry, ref: Str) !Str {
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
        const item = try @import("Suggestion.zig").get(registry orelse return error.MissingRecord, p.id, .inbox, ref);
        if (item.state.status != .accepted or item.type != .task) return error.NotReady;
        break :blk .{ item.id, item.state.record_id orelse return error.MissingRecord };
    };
    const record = try p.readIfPresent(id) orelse return error.MissingRecord;
    if (record.summary.type != .task or !eq(record.suggestion orelse "", suggestion)) return error.NotReady;
    return id;
}

pub fn loadTarget(w: Writer, ref: Str, revision: ?Record.RecordRevision) !Record {
    const s = w.state;
    const rec = try s.project.read(try resolveRecord(s, w.registry, ref));
    try authoritative(s, rec);
    if (revision) |rev| if (!rec.recordRevision().eql(rev)) return error.StaleRevision;
    return rec;
}

pub fn changesRule(p: Project, rec: Record) !bool {
    if (rec.summary.type == .rule) for (rec.links) |link| {
        if (link.properties.supersedes) return true;
        if (link.kind == .EXTENDS and rec.domain().overrides((try p.read(link.target)).domain())) return true;
    };
    return false;
}

fn edit(w: Writer, actor: Principal, old: ?Record, text: Str, verified: ?Str) !Reply {
    const p = w.state.project;
    const id = if (old) |prior| prior.summary.id else try Project.newId(p.arena, p.io);
    const rec = try Record.parse(p.arena, id, text, null);
    try Workflow.validateWrite(old, rec);
    if (actor.role != .owner and rec.summary.type == .rule and (old != null or try changesRule(p, rec))) return error.RuleOwner;
    const prior = old orelse {
        if (rec.actions.len != 0) return error.InvalidInput;
        if (rec.summary.type == .task and !rec.taskHasStatus("OPEN")) return error.InvalidInput;
        var created = try Record.Timeline.creation(p.arena, rec, actor.name);
        try Decisions.bindBases(p, rec, &created);
        const saved = try verification.moveFiles(rec, p.arena, &created);
        return w.stage(null, try saved.withAction(p.arena, created), .unclaimed);
    };
    if (prior.summary.type != rec.summary.type or !rec.sameActions(prior)) return error.InvalidInput;
    if (rec.summary.type == .task and !eq(prior.summary.status.?, rec.summary.status.?)) return error.InvalidInput;
    if (eq(prior.summary.revision, rec.summary.revision)) return .{ .id = id, .record = prior.summary };
    const revision = try rec.contentRevision(p.arena);
    if (verified) |date| {
        if (!eq(rec.verified orelse "", date) or !revision.eql(try prior.contentRevision(p.arena))) return error.InvalidInput;
        const check = try verification.Check.fromSection(p.arena, rec.sections[rec.sections.len - 1]) orelse return error.InvalidInput;
        if (!eq(check.at[0..10], date) or !check.matches(rec.conditions)) return error.InvalidInput;
    }
    const base = if (prior.actions.len == 0) try rec.withAction(p.arena, try Record.Timeline.creation(p.arena, prior, null)) else rec;
    const name: Str = if (verified != null) "verified" else "edit";
    var action = Record.Timeline.Action.event(try Project.newId(p.arena, p.io), name, revision, .{ .at = rec.summary.updated, .actor = actor.name });
    try action.put(p.arena, "date", verified);
    if (verified == null and eq(try prior.statementRevision(p.arena), try rec.statementRevision(p.arena))) {
        try action.put(p.arena, "metadata", "true");
    } else if (verified == null) {
        if (prior.summary.disposition == .withdrawn or prior.summary.disposition == .paused) return error.ActionEnded;
        try Decisions.bindBases(p, rec, &action);
    }
    const saved = try verification.moveFiles(base, p.arena, &action);
    return w.stage(prior, try saved.withAction(p.arena, action), .unclaimed);
}

pub fn create(w: Writer, actor: Principal, text: Str) !Reply {
    return edit(w, actor, null, text, null);
}

pub fn update(w: Writer, actor: Principal, r: Command.Update) !Reply {
    const prior = try loadTarget(w, r.id, r.revision);
    try w.guard(r.id, .unclaimed);
    return edit(w, actor, prior, r.text, r.verified);
}

pub fn reopen(w: Writer, actor: Principal, r: Command.Target) !Reply {
    const p = w.state.project;
    const prior = try loadTarget(w, r.id, r.revision);
    const reopened = try Transitions.reopen(p, try prior.ensureCreation(p.arena), actor.name);
    return w.stage(prior, reopened, .unclaimed);
}

pub fn remove(w: Writer, actor: Principal, r: Command.Removal) !Reply {
    const s = w.state;
    const p = w.state.project;
    const old = try p.read(r.id);
    try authoritative(s, old);
    if (actor.role != .owner and old.summary.type == .rule) return error.AccessDenied;
    return .{ .id = r.id, .removal = try w.remove(old, r) };
}

pub fn change(w: Writer, actor: Principal, r: Command.Change) !Reply {
    const p = w.state.project;
    const rec = try loadTarget(w, r.id, r.revision);
    try w.guard(rec.summary.id, .unclaimed);
    if (actor.role == .worker and (r.change.operation == .plan or r.change.operation == .cancel)) return error.AccessDenied;
    const base = try rec.ensureCreation(p.arena);
    const result = if (Record.Standing.protected(@tagName(r.change.operation)))
        try Decisions.change(w.state, actor, base, r.change)
    else
        try Transitions.change(p, base, actor.name, r.change, r.context);
    var reply = try w.stage(rec, result.record, .unclaimed);
    reply.id = result.id;
    return reply;
}

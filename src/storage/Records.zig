const std = @import("std");
const State = @import("State.zig");
const Project = @import("Project.zig");
const Registry = @import("Registry.zig");
const Record = @import("../model/Record.zig");
const Workflow = @import("../model/Workflow.zig");
const Principal = @import("../engine/Eligibility.zig").Principal;
const Replacements = @import("../engine/Replacements.zig");
const Command = @import("../engine/Command.zig");
const Writer = @import("Writer.zig");
const Reply = @import("../protocol.zig").Reply;
const evidence = @import("evidence.zig");
const index = @import("../search/Index.zig");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Standing = Record.Standing;
const Timeline = Record.Timeline;
const Str = []const u8;
const eq = sqlite.eq;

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
    if (actor.role != .owner and rec.summary.type == .rule and (old != null or try changesRule(p, rec))) return error.RuleOwner;
    const saved = try prepare(p, actor.name, old, rec, verified);
    if (old) |prior| if (eq(prior.summary.revision, saved.summary.revision)) return .{ .id = id, .record = prior.summary };
    return w.stage(old, saved, .unclaimed);
}

pub fn prepare(p: Project, actor: Str, old: ?Record, rec: Record, verified: ?Str) !Record {
    try Workflow.validateWrite(old, rec);
    const prior = old orelse {
        if (rec.actions.len != 0) return error.InvalidInput;
        var created = try Timeline.creation(p.arena, rec, actor);
        try bindBases(p, rec, &created);
        const saved = try evidence.moveFiles(rec, p.arena, &created);
        return saved.withAction(p.arena, created);
    };
    if (prior.summary.type != rec.summary.type or !rec.sameActions(prior)) return error.InvalidInput;
    if (eq(prior.summary.revision, rec.summary.revision)) return prior;
    const statement = rec.statement;
    const substantive = !statement.eql(prior.statement);
    if (verified) |date| {
        if (!eq(rec.verified orelse "", date) or substantive) return error.InvalidInput;
        const check = try evidence.Check.fromSection(p.arena, rec.sections[rec.sections.len - 1]) orelse return error.InvalidInput;
        if (!eq(check.at[0..10], date) or !check.matches(rec.conditions)) return error.InvalidInput;
    }
    const action_id = try Project.newId(p.arena, p.io);
    const stamp: Timeline.Stamp = .{ .at = rec.summary.updated, .actor = actor };
    var action = if (substantive) blk: {
        if (prior.summary.disposition == .withdrawn or prior.summary.disposition == .paused) return error.ActionEnded;
        var publication = try Timeline.edit(p.arena, rec, action_id, stamp);
        try bindBases(p, rec, &publication);
        break :blk publication;
    } else Timeline.Action.event(action_id, if (verified != null) "verified" else "metadata", statement, stamp);
    try action.put(p.arena, "date", verified);
    const saved = try evidence.moveFiles(rec, p.arena, &action);
    return saved.withAction(p.arena, action);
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
    if (!prior.taskHasStatus("CLOSED")) return error.InvalidInput;
    const stamp: Timeline.Stamp = .{ .at = try Record.timestamp(p.arena, p.io), .actor = actor.name };
    const event = Timeline.Action.event(try Project.newId(p.arena, p.io), "reopen", prior.statement, stamp);
    const reopened = try p.revised(prior, &.{.{ .action = event }});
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

fn changePlan(p: Project, rec: Record, actor: Str, request: Timeline.Change, conditions: []const Record.model.Condition) !Timeline.Result {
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

pub fn change(w: Writer, actor: Principal, r: Command.Change) !Reply {
    const p = w.state.project;
    const rec = try loadTarget(w, r.id, r.revision);
    try w.guard(rec.summary.id, .unclaimed);
    if (actor.role == .worker and (r.change.operation == .plan or r.change.operation == .cancel)) return error.AccessDenied;
    const result = if (Standing.protected(@tagName(r.change.operation)))
        try changeStanding(w.state, actor, rec, r.change)
    else
        try changePlan(p, rec, actor.name, r.change, r.context);
    var reply = try w.stage(rec, result.record, .unclaimed);
    reply.id = result.id;
    return reply;
}

pub fn bindBases(p: Project, rec: Record, action: *Timeline.Action) !void {
    if (rec.summary.type != .rule) return;
    for (rec.links) |link| {
        if (link.kind != .EXTENDS or link.properties.supersedes) continue;
        const base = try p.read(link.target);
        if (!rec.domain().overrides(base.domain())) continue;
        try action.put(p.arena, try p.arena.print("base.{s}", .{link.target}), base.statement.bytes);
    }
}

fn endpoint(s: State, ref: Str) !Record {
    const name = std.mem.sliceTo(ref, '@');
    const id = try s.project.resolve(name);
    const rec = try s.project.read(id);
    try authoritative(s, rec);
    if (name.len != ref.len and !eq(rec.summary.revision, ref[name.len + 1 ..])) return error.StaleRevision;
    if (Record.isUnapproved(rec.summary.status)) return error.InvalidInput;
    return rec;
}

fn fallback(s: State, replacements: Replacements, rec: Record, value: Str) !Str {
    const p = s.project;
    const name = std.mem.sliceTo(value, '@');
    const base = if (eq(value, "block")) null else try endpoint(s, name);
    for (rec.links) |link| {
        if (link.kind != .EXTENDS or link.properties.supersedes) continue;
        const binding = try rec.boundBase(p.arena, link.target) orelse continue;
        const target = base orelse return "block";
        if (!eq(link.target, target.summary.id)) continue;
        if (target.summary.disposition != null or !replacements.isLatest(link.target)) return error.NotReady;
        const rev = if (name.len == value.len) target.statement.bytes else value[name.len + 1 ..];
        if (!eq(binding, rev)) return error.StaleRevision;
        return p.arena.print("{s}@{s}", .{ link.target, rev });
    }
    return error.InvalidInput;
}

fn changeStanding(s: State, actor: Principal, rec: Record, request: Timeline.Change) !Timeline.Result {
    const p = s.project;
    const op = request.operation;
    const kind = rec.summary.type;
    if (kind == .task or Record.isUnapproved(rec.summary.status)) return error.InvalidInput;
    if (request.due != null or request.changed != null or request.closed != null or request.data != null or request.outcome != null) return error.InvalidInput;
    if ((op == .assess) != (request.note != null) or (op != .withdraw and request.assessment != null)) return error.InvalidInput;
    if (request.fallback != null and (kind != .rule or (op != .hold and op != .withdraw))) return error.InvalidInput;
    if ((op == .hold or op == .withdraw) and request.target.len != 0) return error.InvalidInput;
    if (kind == .rule and actor.role != .owner) return error.RuleOwner;
    if (kind != .rule and (op == .hold or op == .release)) return error.InvalidInput;
    if (op == .assess and kind != .fact) return error.InvalidInput;

    const replacements = try index.replacementHistory(p);
    if (request.assessment == null and (rec.summary.disposition == .withdrawn or !replacements.isLatest(rec.summary.id))) return error.ActionEnded;
    var action = Timeline.Action.event(try Project.newId(p.arena, p.io), @tagName(op), rec.statement, .{
        .actor = actor.name,
        .at = try Record.timestamp(p.arena, p.io),
    });
    try action.put(p.arena, "reason", request.reason);
    if (request.fallback) |value| try action.put(p.arena, "fallback", try fallback(s, replacements, rec, value));
    switch (op) {
        .assess => {
            if (std.meta.stringToEnum(Standing.Judgment, request.target) == null) return error.InvalidInput;
            const note = try endpoint(s, request.note.?);
            if (note.summary.type != .note) return error.InvalidInput;
            if (note.summary.disposition != null or !replacements.isLatest(note.summary.id)) return error.ActionEnded;
            try action.put(p.arena, "note", try p.arena.print("{s}@{s}", .{ note.summary.id, note.summary.revision }));
            try action.put(p.arena, "note_statement", note.statement.bytes);
            try action.put(p.arena, "judgment", request.target);
        },
        .withdraw => {
            if (request.assessment) |id| {
                const prior = Standing.assessment(rec.actions, id) orelse return error.MissingRecord;
                if (actor.role != .owner and !eq(prior.created.actor orelse "", actor.name)) return error.AccessDenied;
                if (Standing.withdrawn(rec.actions, id)) return error.ActionEnded;
                action.statement = prior.statement;
                try action.put(p.arena, "assessment", id);
            } else if (actor.role == .worker) return error.AccessDenied;
        },
        .hold => if (rec.summary.disposition != null) return error.NotReady,
        .release => {
            const hold = Standing.decision(rec.actions) orelse return error.NotReady;
            if (!eq(hold.id, request.target) or !hold.statement.eql(action.statement)) return error.StaleRevision;
            try action.put(p.arena, "hold", hold.id);
        },
        else => return error.InvalidInput,
    }
    return .{ .id = action.id, .record = try rec.withAction(p.arena, action) };
}

pub fn assessments(p: Project, rec: Record, conditions: []const Record.model.Condition) ![]const Standing.Assessment {
    var reader: AssessmentReader = .{ .project = p };
    return reader.read(rec, conditions);
}

pub const AssessmentReader = struct {
    project: Project,
    history: ?Replacements = null,
    notes: std.StringHashMapUnmanaged(?Standing.Endpoint) = .empty,

    fn observation(reader: *AssessmentReader, id: Str) !?Standing.Endpoint {
        const p = reader.project;
        const entry = try reader.notes.getOrPut(p.arena, id);
        if (!entry.found_existing) {
            entry.value_ptr.* = null;
            const note = try p.readIfPresent(id) orelse return null;
            if (note.summary.type != .note or Record.isUnapproved(note.summary.status)) return null;
            entry.value_ptr.* = .fromRecord(note, reader.history.?.forId(id).len != 0);
        }
        return entry.value_ptr.*;
    }

    pub fn read(reader: *AssessmentReader, rec: Record, conditions: []const Record.model.Condition) ![]const Standing.Assessment {
        if (!rec.hasAssessments()) return &.{};
        const p = reader.project;
        if (reader.history == null) reader.history = try index.replacementHistory(p);
        const history = reader.history.?;
        const fact = Standing.Endpoint.fromRecord(rec, history.forId(rec.summary.id).len != 0);
        var rows: std.ArrayList(Standing.Assessment) = .empty;
        for (rec.actions) |action| {
            if (!eq(action.action, "assess")) continue;
            const ref = Standing.pin(action.get("note").?).?;
            const note = try reader.observation(ref.id);
            const conflict = history.unresolved.contains(rec.summary.id) or history.unresolved.contains(ref.id);
            try rows.append(p.arena, try Standing.inspect(p.arena, fact, action, Standing.withdrawn(rec.actions, action.id), note, conflict, conditions));
        }
        return rows.items;
    }
};

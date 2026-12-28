const std = @import("std");
const mem = std.mem;
const Record = @import("../model/Record.zig");
const Records = @import("../storage/Records.zig");
const Rules = @import("../engine/Resolution.zig");
const evidence = @import("../storage/evidence.zig");
const sync = @import("sync.zig");
const Index = @import("Index.zig");
const graph = @import("graph.zig");
const recall = @import("recall.zig");
const Str = []const u8;
const Ids = std.StringArrayHashMapUnmanaged(void);
const limit = 30;

pub const Item = struct {
    id: Str,
    type: Record.Kind,
    title: Str,
    subject: ?Str,
    summary: ?Str,
    lifecycle: Rules.Lifecycle,
    applicability: Record.model.Applicability,
    via: ?graph.Edge,

    fn from(arena: mem.Allocator, candidate: Rules.Candidate, via: ?graph.Edge) !Item {
        const rec = candidate.record;
        const body = try rec.description(arena);
        const text = if (body.len != 0) body else rec.content.rationale orelse rec.content.evidence;
        return .{
            .id = rec.summary.id,
            .type = rec.summary.type,
            .title = rec.summary.title,
            .subject = rec.subject,
            .summary = if (text) |s| try recall.excerpt(arena, s, 480, .start) else null,
            .lifecycle = candidate.lifecycle,
            .applicability = candidate.applicability,
            .via = via,
        };
    }
};

pub const Issue = struct { kind: Str, id: Str, detail: Str };
pub const Assessment = struct { fact: Str, comparisons: []const Record.Standing.Assessment };

pub const Result = struct {
    work: ?*const Record = null,
    focus: ?Item = null,
    needs: []const Item = &.{},
    effects: []const Item = &.{},
    decisions: []const graph.Choice = &.{},
    assessments: []const Assessment = &.{},
    issues: []const Issue = &.{},

    pub fn status(result: Result, search: ?recall.Result) Str {
        for (result.issues) |issue| if (mem.eql(u8, issue.kind, "blocked")) return "blocked";
        if (result.issues.len != 0) return "review";
        if (result.work) |r| {
            if (r.taskHasStatus("OPEN")) return "resume";
            return if (r.summary.type == .task) "closed" else "found";
        }
        if (result.needs.len != 0 or (search != null and search.?.matches.len != 0)) return "found";
        return "no_match";
    }
};

pub fn question(init: std.process.Init, context: graph.Context, text: Str) !recall.Result {
    var local: sync.Read = .{ .project = context.project };
    defer local.close();
    const view = context.view orelse &local;
    const options: recall.Options = .{ .comparison = context.comparison };
    const ranked = try @import("ranking.zig").readQuestion(view, .{ .text = text, .budget = .{ .recall = .{
        .limit = options.limit,
        .max_bytes = options.max_bytes,
        .reuse_ranking = true,
    } } });
    const empty = ranked.order.len == 0 and (try Index.listIn(view, .{ .limit = 1 })).len == 0;
    var result = try recall.recall(init, view.project, .{ .ranked = ranked, .empty_store = empty }, options, false);
    result.attention = try @import("queries.zig").attention.noticesIn(view, context.conditions, null, null, options.limit);
    return result;
}

const Read = struct {
    arena: mem.Allocator,
    context: graph.Context,
    root: ?*const Record,
    items: std.StringArrayHashMapUnmanaged(Item) = .empty,
    records: std.ArrayList(*const Record) = .empty,
    effects: std.ArrayList(Item) = .empty,
    decisions: std.StringArrayHashMapUnmanaged(graph.Choice) = .empty,
    overridden: Ids = .empty,
    assessments: std.ArrayList(Assessment) = .empty,
    issues: std.ArrayList(Issue) = .empty,

    fn issue(self: *Read, kind: Str, id: Str, detail: Str) !void {
        try self.issues.append(self.arena, .{ .kind = kind, .id = id, .detail = detail });
    }

    fn decision(self: *Read, record: *const Record, pending: *Ids) !void {
        const subject = record.subject orelse return;
        if (self.decisions.contains(subject)) return;
        const rules = try graph.evaluate(subject, self.context);
        const choice = graph.Choice.fromRules(rules);
        try self.decisions.put(self.arena, subject, choice);
        if (choice.status != .resolved) {
            const kind: Str = switch (choice.status) {
                .conflict => "conflict",
                .unknown => if (choice.missing.len > 0) "missing_condition" else "unknown_decision",
                else => "unavailable_decision",
            };
            try self.issue(kind, record.summary.id, subject);
        }
        for (rules.candidates.values()) |candidate| {
            if (candidate.lifecycle == .overridden) try self.overridden.put(self.arena, candidate.record.summary.id, {});
            if (candidate.record.summary.type != .rule or !candidate.relevant(rules.outcome)) continue;
            try pending.put(self.arena, candidate.record.summary.id, {});
        }
    }

    fn assess(self: *Read, reader: *Records.AssessmentReader, record: *const Record, pending: *Ids) !void {
        const rows = try reader.read(record.*, self.context.conditions);
        const id = record.summary.id;
        try self.assessments.append(self.arena, .{ .fact = id, .comparisons = rows });
        var usable = false;
        var stale = false;
        for (rows) |row| {
            if (row.standing != .current) {
                stale = true;
                continue;
            }
            if (row.applicability == .unknown) try self.issue("missing_condition", id, row.note);
            if (row.applicability != .here) continue;
            usable = true;
            if (Record.Standing.pin(row.note)) |ref| try pending.put(self.arena, ref.id, {});
            if (row.judgment != .consistent) try self.issue(@tagName(row.judgment), id, row.note);
        }
        if (stale and !usable) try self.issue("stale_evidence", id, record.summary.title);
    }

    fn inspect(self: *Read, reader: *Records.AssessmentReader, candidate: Rules.Candidate, via: ?graph.Edge, pending: *Ids) !void {
        const record = candidate.record;
        const id = record.summary.id;
        if (self.items.contains(id)) return;
        try self.items.put(self.arena, id, try .from(self.arena, candidate, via));
        if (candidate.lifecycle == .superseded) {
            if (via) |edge| if (edge.properties.supersedes) return;
            for (reader.history.?.forId(id)) |replacement| {
                try self.issue("superseded", id, replacement);
                try pending.put(self.arena, replacement, {});
            }
            return;
        }
        if (candidate.lifecycle != .current and candidate.lifecycle != .closed) {
            try self.issue(@tagName(candidate.lifecycle), id, record.summary.title);
            return;
        }
        try self.records.append(self.arena, record);
        for (record.conditions) |condition| {
            const state = Record.model.compare(&.{condition}, self.context.conditions);
            if (state != .matches) try self.issue(if (state == .unknown) "missing_condition" else "changed_condition", id, try self.arena.print("{s}={s}", .{ condition.name, condition.value }));
        }
        if (record.summary.type == .rule) try self.decision(record, pending);
        if (record.summary.type == .fact) try self.assess(reader, record, pending);
        for (record.links) |link| {
            if (link.kind == .REQUIRES and record.taskHasStatus("OPEN")) {
                if (!try self.context.project.prerequisiteCompleted(link.target)) try self.issue("blocked", id, link.target);
            } else if (link.properties.revision != null and link.kind != .ORIGIN) {
                const target = try self.context.project.readIfPresent(link.target);
                if (target == null or !link.matchesVersion(target.?.summary.revision, target.?.statement.bytes))
                    try self.issue("stale_link", id, link.target);
            }
            if (link.properties.contradicts) try self.issue("conflict", id, link.target);
        }
    }

    fn verify(self: *Read) !void {
        const bases = try self.arena.alloc(evidence.Baseline, self.records.items.len);
        for (bases, self.records.items) |*base, record| base.* = try .fromRecord(self.arena, record.*);
        const reports = try evidence.inspectAll(self.context.project, self.context.env, bases, self.context.comparison);
        for (reports, self.records.items) |report, record| {
            if (self.overridden.contains(report.id)) {
                self.items.getPtr(report.id).?.lifecycle = .overridden;
                continue;
            }
            if (self.root) |root| {
                if (root.taskHasStatus("OPEN") and record.summary.type == .rule and
                    mem.order(u8, record.summary.updated, root.summary.updated) == .gt)
                    try self.issue("new_decision", report.id, record.summary.title);
            }
            for (report.changed) |change| {
                try self.issue(if (change.kind == .input) "changed_file" else "changed_condition", report.id, try change.describe(self.arena));
            }
            for (report.unknown) |unknown| {
                try self.issue(if (unknown.kind == .input) "unknown_file" else "missing_condition", report.id, try unknown.describe(self.arena));
            }
        }
    }

    fn trace(self: *Read, seeds: []const Str, direction: graph.Follow, pending: *Ids) !void {
        var ctx = self.context;
        ctx.follow = direction;
        const paths = try graph.walk(seeds, ctx, .trace, null, std.math.maxInt(usize), seeds.len + limit);
        if (paths.omitted != 0) try self.issue("incomplete", seeds[0], try self.arena.print("{d} more {t}", .{ paths.omitted, direction }));
        var reader: Records.AssessmentReader = .{ .project = ctx.project, .history = paths.history };
        for (paths.matches) |match| {
            const record = match.record;
            const candidate = Rules.Candidate.assess(record, paths.history, ctx.conditions);
            if (direction == .effects) {
                if (match.depth != 0) try self.effects.append(self.arena, try .from(self.arena, candidate, match.via));
                continue;
            }
            if (self.root) |root| {
                if (mem.eql(u8, record.summary.id, root.summary.id) and !mem.eql(u8, record.summary.revision, root.summary.revision))
                    try self.issue("stale_index", record.summary.id, "Run lorebin sync");
            }
            try self.inspect(&reader, candidate, match.via, pending);
        }
    }
};

pub fn collect(context: graph.Context, root: ?*const Record, files: []const Str) !Result {
    const project = context.project;
    const arena = project.arena;
    var local: sync.Read = .{ .project = project };
    defer local.close();
    const view = context.view orelse &local;
    var read: Read = .{ .arena = arena, .context = context, .root = root };
    read.context.view = view;
    var pending: Ids = .empty;
    if (root) |record| {
        const id = record.summary.id;
        if (record.taskHasStatus("OPEN") and record.taskSummary().next == null)
            try read.issue("missing_checkpoint", id, "No next step recorded");
        try read.trace(&.{id}, .effects, &pending);
        try read.trace(&.{id}, .reasons, &pending);
    }
    const task_files = if (root != null and root.?.summary.type == .task) root.?.files else &.{};
    var seen: Ids = .empty;
    for ([_][]const Str{ task_files, files }) |paths| {
        for (paths) |file| {
            if ((try seen.getOrPut(arena, file)).found_existing) continue;
            const scoped = try Index.listIn(view, .{ .file = file, .kind = if (root != null) .rule else null, .current_only = true, .task_status = "OPEN", .descending = true });
            for (scoped) |s| {
                if (read.items.contains(s.id) or pending.contains(s.id) or Record.isUnapproved(s.status)) continue;
                if (s.type == .rule) {
                    const rule = try project.read(s.id);
                    if (Record.model.compare(rule.conditions, context.conditions) == .changed) continue;
                }
                try pending.put(arena, s.id, {});
            }
        }
    }
    if (root == null) {
        if (pending.count() == 0) return .{};
        try read.trace(pending.keys(), .effects, &pending);
    }
    var seeds: std.ArrayList(Str) = .empty;
    while (pending.count() != 0) {
        seeds.clearRetainingCapacity();
        for (pending.keys()) |id| if (!read.items.contains(id)) try seeds.append(arena, id);
        pending.clearRetainingCapacity();
        if (seeds.items.len != 0) try read.trace(seeds.items, .reasons, &pending);
    }
    try read.verify();
    return .{
        .work = root,
        .focus = if (root != null) read.items.values()[0] else null,
        .needs = read.items.values()[@intFromBool(root != null)..],
        .effects = read.effects.items,
        .decisions = read.decisions.values(),
        .assessments = read.assessments.items,
        .issues = read.issues.items,
    };
}

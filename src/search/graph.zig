const std = @import("std");
const mem = std.mem;
const Project = @import("../storage/Project.zig");
const Catalog = @import("../storage/Catalog.zig");
const Record = @import("../model/Record.zig");
const Replacements = @import("../engine/Replacements.zig");
const Trace = @import("Trace.zig");
const Subjects = @import("Subjects.zig");
const SubjectRecall = @import("SubjectRecall.zig");
const Rules = @import("../engine/Resolution.zig");
const model = Record.model;
const Str = []const u8;
const evidence = @import("../storage/evidence.zig");

pub const traceLeads = @import("leads.zig").forTrace;
pub const View = Trace.View;
pub const Follow = Trace.Follow;
pub const Edge = Trace.Edge;

pub const Context = struct {
    project: Project,
    env: *const std.process.Environ.Map,
    conditions: []const model.Condition,
    comparison: evidence.Options,
    follow: ?Follow = null,

    fn present(context: Context, candidates: []const Rules.Candidate, history: Replacements) ![]Node {
        const arena = context.project.arena;
        const bases = try arena.alloc(evidence.Baseline, candidates.len);
        for (bases, candidates) |*base, candidate| base.* = try .fromRecord(arena, candidate.record.*);
        const checks = try evidence.assess(context.project, context.env, bases, context.comparison);
        const nodes = try arena.alloc(Node, candidates.len);
        var reader: @import("../storage/Decisions.zig").Reader = .{ .project = context.project };
        for (nodes, candidates, checks) |*node, candidate, check| {
            node.* = Node.init(candidate, history, check);
            node.assessments = try reader.read(candidate.record.*, context.conditions);
        }
        return nodes;
    }
};

pub fn select(project: Project, subject: Str, descendants: bool) !Catalog {
    const query: Subjects = .{ .path = subject, .scope = if (descendants) .subtree else .exact };
    return query.load(project);
}

pub const Node = struct {
    record: Record.Summary,
    subject: ?Str,
    conditions: []const model.Condition,
    content: Record.Content,
    links: []const Record.Link,
    applicability: model.Applicability,
    check: evidence.Assessment,
    assessments: []const Record.Standing.Assessment = &.{},
    summary: ?Str,
    superseded_by: []const Str,
    lifecycle: Rules.Lifecycle,
    depth: usize = 0,
    via: ?Edge = null,

    fn init(candidate: Rules.Candidate, history: Replacements, check: evidence.Assessment) Node {
        const record = candidate.record;
        const summary = history.annotate(record.summary);
        const replacements = history.forId(summary.id);
        var intro = record.sections[0].paragraphs();
        const text = intro.next();
        return .{
            .summary = if (text != null and text.?.len <= 640) text else null,
            .record = summary,
            .subject = record.subject,
            .conditions = record.conditions,
            .content = record.content.preview(640),
            .links = record.links,
            .applicability = candidate.applicability,
            .check = check,
            .superseded_by = replacements,
            .lifecycle = candidate.lifecycle,
        };
    }
};

pub const Result = struct {
    attention: []const @import("attention.zig").Notice = &.{},
    resolution: ?Choice = null,
    matches: []const Node,
    omitted: usize,

    const BriefMatch = struct {
        record: Record.Summary,
        depth: usize,
        via: ?Edge,
        applicability: model.Applicability,
        superseded_by: []const Str,
    };

    pub fn briefMatches(result: Result, arena: mem.Allocator) ![]const BriefMatch {
        const matches = try arena.alloc(BriefMatch, result.matches.len);
        for (result.matches, matches) |node, *match| match.* = .{
            .record = node.record,
            .depth = node.depth,
            .via = node.via,
            .applicability = node.applicability,
            .superseded_by = node.superseded_by,
        };
        return matches;
    }
};

pub const Choice = struct {
    subject: Str,
    status: Rules.Status = .unknown,
    fallbacks: []const Rules.Fallback = &.{},
    data: ?model.Data = null,
    ids: []const Str = &.{},
    missing: []const Str = &.{},

    fn fromRules(rules: Rules) Choice {
        return switch (rules.outcome) {
            .resolved => |decision| .{ .subject = rules.subject, .status = .resolved, .data = decision.data, .ids = decision.ids, .fallbacks = decision.fallbacks },
            .unknown => |missing| .{ .subject = rules.subject, .status = .unknown, .missing = missing },
            .conflict => |missing| .{ .subject = rules.subject, .status = .conflict, .missing = missing },
            else => .{ .subject = rules.subject, .status = std.meta.activeTag(rules.outcome) },
        };
    }
};

pub fn recall(catalog: Catalog, subject: Str, context: Context, limit: usize) !Result {
    const rules = try Rules.evaluate(catalog.arena, .{ .subject = subject, .conditions = context.conditions }, catalog.records);
    const selected = try SubjectRecall.select(catalog, rules, context.conditions, limit);
    const matches = try context.present(selected, rules.history);
    return .{
        .attention = try @import("attention.zig").notices(context.project, context.conditions, subject, null, limit),
        .matches = matches,
        .omitted = catalog.records.count() - matches.len,
        .resolution = if (rules.candidates.count() != 0) .fromRules(rules) else null,
    };
}

pub const Resolution = struct {
    choice: Choice,
    candidates: []const Node,

    pub fn jsonStringify(result: Resolution, writer: *std.json.Stringify) !void {
        try writer.beginObject();
        inline for (@typeInfo(Choice).@"struct".field_names) |name| {
            try writer.objectField(name);
            try writer.write(@field(result.choice, name));
        }
        try writer.objectField("candidates");
        try writer.write(result.candidates);
        try writer.endObject();
    }
};

pub fn resolve(subject: Str, context: Context) !Resolution {
    const catalog = try select(context.project, subject, false);
    const rules = try Rules.evaluate(catalog.arena, .{ .subject = subject, .conditions = context.conditions }, catalog.records);
    var candidates: std.ArrayList(Rules.Candidate) = try .initCapacity(catalog.arena, rules.candidates.count());
    for ([_]bool{ true, false }) |relevant| {
        for (rules.candidates.values()) |candidate| {
            if (candidate.relevant(rules.outcome) == relevant) candidates.appendAssumeCapacity(candidate);
        }
    }
    return .{ .choice = .fromRules(rules), .candidates = try context.present(candidates.items, rules.history) };
}

pub fn traverse(id: Str, context: Context, view: View, relation: ?Record.LinkField, depth: usize, limit: usize) !Result {
    const query: Trace.Query = .{
        .id = id,
        .view = view,
        .follow = if (view == .trace) context.follow else null,
        .relation = relation,
        .depth = depth,
        .limit = limit,
    };
    const trace = try query.load(context.project);
    const candidates = try context.project.arena.alloc(Rules.Candidate, trace.matches.len);
    for (trace.matches, candidates) |match, *candidate| candidate.* = .assess(match.record, trace.history, context.conditions);
    const nodes = try context.present(candidates, trace.history);
    for (trace.matches, nodes) |match, *node| {
        node.depth = match.depth;
        node.via = match.via;
    }
    return .{ .matches = nodes, .omitted = trace.omitted };
}

test "limiting subject recall never hides a decision conflict, with or without the index" {
    const testing = std.testing;
    var tmp: @import("../testing/TestProject.zig") = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const arena = project.arena;
    var env: std.process.Environ.Map = .init(arena);
    defer env.deinit();
    const context: Context = .{ .project = project, .env = &env, .conditions = &.{}, .comparison = .{} };
    const subject = "mail.rate";
    const prefix = "- SUBJECT: " ++ subject ++ "\n- DATA: ";
    const first = try project.createRecord(null, "Old", .rule, prefix ++ "{\"max\":4}\n");
    _ = try project.createRecord(null, "Current", .rule, try arena.print("{s}{{\"max\":8}}\n- EXTENDS: {s}+supersedes\n", .{ prefix, first.id }));
    _ = try project.createRecord(null, "Conflict", .rule, prefix ++ "{\"max\":12}\n");
    _ = try project.createRecord(null, "Child", .rule, "- SUBJECT: mail.rate.other\n");
    _ = try project.createRecord(null, "Neighbor", .rule, "- SUBJECT: mail.rates\n");
    _ = try @import("sync.zig").refresh(project, &.{});
    var indexed: ?Str = null;
    for ([_]bool{ true, false }) |cache| {
        if (!cache) {
            try project.meta.deleteTree(project.io, "cache");
            try project.meta.writeFile(project.io, .{ .sub_path = "cache", .data = "" });
        }
        const resolved = try resolve(subject, context);
        try testing.expectEqual(.conflict, resolved.choice.status);
        try testing.expect(resolved.choice.data == null);
        try testing.expectEqual(0, resolved.choice.ids.len);
        try testing.expectEqual(3, resolved.candidates.len);
        const json = try std.json.Stringify.valueAlloc(arena, resolved, .{});
        if (indexed) |prior| try testing.expectEqualStrings(prior, json) else indexed = json;
        const all = try select(project, subject, true);
        try testing.expectEqual(4, all.records.count());
        for ([_]usize{ 0, 1, 4 }) |limit| {
            const found = try recall(all, subject, context, limit);
            try testing.expectEqual(limit, found.matches.len);
            try testing.expectEqual(4 - limit, found.omitted);
            try testing.expectEqualDeep(resolved.choice, found.resolution.?);
            if (limit > 0) try testing.expect(found.matches[0].record.conflicts_with != null);
        }
    }
}

test {
    _ = Rules;
    _ = evidence;
}

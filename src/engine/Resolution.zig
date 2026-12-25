const Resolution = @This();
const std = @import("std");
const mem = std.mem;
const Record = @import("../model/Record.zig");
const Replacements = @import("Replacements.zig");
const model = Record.model;
const Str = []const u8;

pub const Query = struct {
    subject: Str,
    conditions: []const model.Condition = &.{},
};

pub const Status = enum { resolved, unknown, conflict, paused, withdrawn, review, unavailable, blocked };
pub const Fallback = struct { rule: Str, action: Str, base: Str, approval: Str };

pub const Outcome = union(Status) {
    resolved: struct { data: model.Data, ids: []const Str, fallbacks: []const Fallback },
    unknown: []const Str,
    conflict: []const Str,
    paused,
    withdrawn,
    review,
    unavailable,
    blocked,
};

pub const Lifecycle = enum { current, superseded, unapproved, overridden, closed, paused, withdrawn, cancelled };

pub const Candidate = struct {
    record: *const Record,
    applicability: model.Applicability,
    lifecycle: Lifecycle,

    pub fn assess(record: *const Record, history: Replacements, conditions: []const model.Condition) Candidate {
        const lifecycle: Lifecycle = if (history.forId(record.summary.id).len != 0)
            .superseded
        else if (Record.isUnapproved(record.summary.status))
            .unapproved
        else if (record.summary.disposition) |state|
            switch (state) {
                .paused => .paused,
                .withdrawn => .withdrawn,
                .cancelled => .cancelled,
                .unavailable => .closed,
            }
        else if (record.taskHasStatus("CLOSED"))
            .closed
        else
            .current;
        return .{ .record = record, .applicability = model.compare(record.conditions, conditions), .lifecycle = lifecycle };
    }

    fn participates(candidate: Candidate) bool {
        return candidate.record.summary.type == .rule and switch (candidate.lifecycle) {
            .current, .paused, .withdrawn => true,
            else => false,
        };
    }

    pub fn relevant(candidate: Candidate, outcome: Outcome) bool {
        if (!candidate.participates()) return false;
        return switch (outcome) {
            .unknown => candidate.applicability == .unknown,
            .resolved => candidate.lifecycle == .current and candidate.applicability == .matches,
            else => candidate.applicability == .matches,
        };
    }
};

subject: Str,
outcome: Outcome,
history: Replacements,
candidates: std.StringArrayHashMapUnmanaged(Candidate),

fn earlier(_: void, a: *const Record, b: *const Record) bool {
    return mem.lessThan(u8, a.summary.id, b.summary.id);
}

fn ordered(arena: mem.Allocator, records: Replacements.Records) !Replacements.Records {
    if (std.sort.isSorted(*const Record, records.values(), {}, earlier)) return records;
    const entries = try arena.dupe(*const Record, records.values());
    mem.sort(*const Record, entries, {}, earlier);
    var result: Replacements.Records = .empty;
    try result.ensureTotalCapacity(arena, entries.len);
    for (entries) |entry| result.putAssumeCapacityNoClobber(entry.summary.id, entry);
    return result;
}

const Selection = struct {
    overridden: std.StringHashMapUnmanaged(void) = .empty,
    fallbacks: std.ArrayList(Fallback) = .empty,
    issues: std.EnumSet(Status) = .empty,

    fn consider(s: *Selection, arena: mem.Allocator, candidate: Candidate, records: Replacements.Records, history: Replacements) !void {
        const record = candidate.record;
        if (record.summary.type != .rule or candidate.applicability != .matches) return;
        const id = record.summary.id;
        if (history.forId(id).len > 1 or history.unresolved.contains(id)) s.issues.insert(.conflict);
        if (!candidate.participates()) return;
        const decision = if (candidate.lifecycle == .current) null else Record.Standing.decision(record.actions);
        const instruction = if (decision) |a| a.get("fallback") else null;
        if (mem.eql(u8, instruction orelse "", "block")) return s.issues.insert(.blocked);
        var exception = false;
        for (record.links) |link| {
            if (link.kind != .EXTENDS or link.properties.supersedes) continue;
            const binding = try record.boundBase(arena, link.target);
            const target = records.get(link.target) orelse {
                if (binding != null) s.issues.insert(.unavailable);
                continue;
            };
            const narrower = record.domain().overrides(target.domain());
            if (!narrower and binding == null) continue;
            exception = true;
            const approval = target.statement.bytes;
            if (!narrower or target.summary.disposition != null or Record.isUnapproved(target.summary.status) or
                !history.isLatest(link.target) or !mem.eql(u8, binding orelse "", approval))
            {
                s.issues.insert(.review);
                continue;
            }
            if (decision) |a| {
                const ref = Record.Standing.pin(instruction orelse "") orelse return s.issues.insert(.review);
                if (!mem.eql(u8, ref.id, link.target) or !mem.eql(u8, ref.revision, approval)) return s.issues.insert(.review);
                try s.fallbacks.append(arena, .{ .rule = id, .action = a.id, .base = link.target, .approval = approval });
            } else try s.overridden.put(arena, link.target, {});
        }
        if (!exception and decision != null) s.issues.insert(if (candidate.lifecycle == .paused) .paused else .withdrawn);
    }
};

pub fn evaluate(arena: mem.Allocator, query: Query, input: Replacements.Records) !Resolution {
    const records = try ordered(arena, input);
    return evaluateOrdered(arena, query, records, try Replacements.fromRecords(arena, records));
}

pub fn evaluateOrdered(arena: mem.Allocator, query: Query, records: Replacements.Records, history: Replacements) !Resolution {
    var candidates: std.StringArrayHashMapUnmanaged(Candidate) = .empty;
    var selection: Selection = .{};
    for (records.values()) |record| {
        if (record.summary.type != .rule and record.summary.type != .fact) continue;
        if (!mem.eql(u8, record.subject orelse "", query.subject)) continue;
        const candidate = Candidate.assess(record, history, query.conditions);
        try candidates.put(arena, record.summary.id, candidate);
        try selection.consider(arena, candidate, records, history);
    }
    for (candidates.values()) |*candidate| {
        if (candidate.lifecycle == .current and selection.overridden.contains(candidate.record.summary.id)) candidate.lifecycle = .overridden;
    }
    return .{
        .subject = query.subject,
        .outcome = try decide(arena, candidates.values(), query.conditions, selection),
        .history = history,
        .candidates = candidates,
    };
}

fn decide(arena: mem.Allocator, candidates: []const Candidate, conditions: []const model.Condition, selection: Selection) !Outcome {
    var ids: std.ArrayList(Str) = .empty;
    var missing: std.StringArrayHashMapUnmanaged(void) = .empty;
    var data: ?model.Data = null;
    var conflict = false;
    for (candidates) |candidate| {
        const record = candidate.record;
        if (!candidate.participates()) continue;
        switch (candidate.applicability) {
            .changed => {},
            .unknown => for (record.conditions) |condition| {
                if (model.compare(&.{condition}, conditions) == .unknown)
                    try missing.put(arena, condition.name, {});
            },
            .matches => {
                if (candidate.lifecycle != .current) continue;
                const value = record.content.data;
                if (data) |prior| {
                    if (!mem.eql(u8, prior.bytes, value.bytes)) conflict = true;
                } else data = value;
                try ids.append(arena, record.summary.id);
            },
        }
    }
    if (selection.issues.contains(.conflict)) return .{ .conflict = missing.keys() };
    const blocked = selection.issues.contains(.blocked);
    for (selection.fallbacks.items) |fallback| {
        if (selection.overridden.contains(fallback.base) or blocked) conflict = true;
    }
    if (blocked) return if (conflict) .{ .conflict = missing.keys() } else .blocked;
    if (missing.count() != 0 and !conflict) return .{ .unknown = missing.keys() };
    if (selection.issues.contains(.unavailable)) return .unavailable;
    if (selection.issues.contains(.review)) return .review;
    if (selection.issues.contains(.withdrawn)) return .withdrawn;
    if (selection.issues.contains(.paused)) return .paused;
    if (conflict) return .{ .conflict = missing.keys() };
    if (data == null) return .{ .unknown = missing.keys() };
    return .{ .resolved = .{ .data = data.?, .ids = ids.items, .fallbacks = selection.fallbacks.items } };
}

test "canonical rule decisions survive reversed input, replacements, drafts and incomplete context" {
    const testing = std.testing;
    var scratch: std.heap.ArenaAllocator = .init(testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const header = "# Limit\n\n- TYPE: rule\n- CREATED: 2026-12-01T00:00:00.000Z\n- SUBJECT: send.limit\n";
    var records = [_]Record{
        try .parse(arena, "000000000001", header ++ "- DATA: {\"max\":1}\n", null),
        try .parse(arena, "000000000002", header ++ "- DATA: {\"max\":8}\n- EXTENDS: 000000000001+supersedes\n", null),
        try .parse(arena, "000000000003", header ++ "- DATA: {\"max\":4}\n- CONTEXT: queue=fast\n- EXTENDS: 000000000002\n", null),
        try .parse(arena, "000000000004", header ++ "- DATA: {\"max\":16}\n- STATUS: DRAFT\n", null),
        try .parse(arena, "000000000005", header ++ "- DATA: {\"max\": 4}\n- CONTEXT: queue=fast\n- EXTENDS: 000000000002\n", null),
        try .parse(arena, "000000000006", header ++ "- DATA: {\"max\":2}\n- CONTEXT: queue=fast\n- CONTEXT: driver=old\n", null),
    };
    for ([_]usize{ 2, 4 }) |i| {
        var approval = try Record.Timeline.creation(arena, records[i], "owner");
        try approval.put(arena, "base.000000000002", records[1].statement.bytes);
        records[i] = try records[i].withAction(arena, approval);
    }
    for ([_]bool{ false, true }) |reverse| {
        var input: Replacements.Records = .empty;
        for (0..records.len) |i| {
            const record = &records[if (reverse) records.len - 1 - i else i];
            try input.put(arena, record.summary.id, record);
        }
        const partial = try evaluate(arena, .{ .subject = "send.limit", .conditions = &.{try .parse("queue=fast")} }, input);
        try testing.expectEqual(.unknown, std.meta.activeTag(partial.outcome));
        try testing.expectEqual(1, partial.outcome.unknown.len);
        try testing.expectEqualStrings("driver", partial.outcome.unknown[0]);
        try testing.expectEqual(.superseded, partial.candidates.get("000000000001").?.lifecycle);
        try testing.expectEqual(.overridden, partial.candidates.get("000000000002").?.lifecycle);
        try testing.expectEqual(.unapproved, partial.candidates.get("000000000004").?.lifecycle);
        const default = try evaluate(arena, .{ .subject = "send.limit", .conditions = &.{try .parse("queue=slow")} }, input);
        try testing.expectEqualStrings("{\"max\":8}", default.outcome.resolved.data.bytes);
        const agree = try evaluate(arena, .{ .subject = "send.limit", .conditions = &.{ try .parse("queue=fast"), try .parse("driver=new") } }, input);
        try testing.expectEqualStrings("{\"max\":4}", agree.outcome.resolved.data.bytes);
        try testing.expectEqual(2, agree.outcome.resolved.ids.len);
        try testing.expectEqualStrings("000000000003", agree.outcome.resolved.ids[0]);
        try testing.expectEqualStrings("000000000005", agree.outcome.resolved.ids[1]);
        const disagree = try evaluate(arena, .{ .subject = "send.limit", .conditions = &.{ try .parse("queue=fast"), try .parse("driver=old") } }, input);
        try testing.expectEqual(.conflict, std.meta.activeTag(disagree.outcome));
    }
}

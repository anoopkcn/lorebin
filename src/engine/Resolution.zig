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

pub const Outcome = union(enum) {
    resolved: struct { data: model.Data, ids: []const Str },
    unknown: []const Str,
    conflict: []const Str,
};

pub const Lifecycle = enum { current, superseded, unapproved, overridden, closed, cancelled };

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
                .cancelled => .cancelled,
                .unconfirmed => .closed,
            }
        else if (record.taskHasStatus("CLOSED"))
            .closed
        else
            .current;
        return .{ .record = record, .applicability = model.compare(record.conditions, conditions), .lifecycle = lifecycle };
    }

    pub fn relevant(candidate: Candidate, outcome: Outcome) bool {
        if (candidate.record.summary.type != .rule or candidate.lifecycle != .current) return false;
        return switch (outcome) {
            .unknown => candidate.applicability == .unknown,
            .resolved, .conflict => candidate.applicability == .matches,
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

pub fn evaluate(arena: mem.Allocator, query: Query, input: Replacements.Records) !Resolution {
    const records = try ordered(arena, input);
    const history = try Replacements.fromRecords(arena, records);
    var candidates: std.StringArrayHashMapUnmanaged(Candidate) = .empty;
    var overridden: std.StringHashMapUnmanaged(void) = .empty;
    for (records.values()) |record| {
        if (record.summary.type != .rule and record.summary.type != .fact) continue;
        if (!mem.eql(u8, record.subject orelse "", query.subject)) continue;
        const candidate = Candidate.assess(record, history, query.conditions);
        try candidates.put(arena, record.summary.id, candidate);
        if (record.summary.type != .rule or candidate.lifecycle != .current or candidate.applicability != .matches) continue;
        for (record.links) |link| {
            if (link.kind != .EXTENDS) continue;
            const target = records.get(link.target) orelse continue;
            if (record.domain().overrides(target.domain())) try overridden.put(arena, link.target, {});
        }
    }
    for (candidates.values()) |*candidate| {
        if (candidate.lifecycle == .current and overridden.contains(candidate.record.summary.id)) candidate.lifecycle = .overridden;
    }
    return .{
        .subject = query.subject,
        .outcome = try decide(arena, candidates.values(), query.conditions),
        .history = history,
        .candidates = candidates,
    };
}

fn decide(arena: mem.Allocator, candidates: []const Candidate, conditions: []const model.Condition) !Outcome {
    var ids: std.ArrayList(Str) = .empty;
    var missing: std.StringArrayHashMapUnmanaged(void) = .empty;
    var data: ?model.Data = null;
    var conflict = false;
    for (candidates) |candidate| {
        const record = candidate.record;
        if (candidate.lifecycle != .current or record.summary.type != .rule) continue;
        switch (candidate.applicability) {
            .changed => {},
            .unknown => for (record.conditions) |condition| {
                if (model.compare(&.{condition}, conditions) == .unknown)
                    try missing.put(arena, condition.name, {});
            },
            .matches => {
                const value = record.content.data;
                if (data) |prior| {
                    if (!mem.eql(u8, prior.bytes, value.bytes)) conflict = true;
                } else data = value;
                try ids.append(arena, record.summary.id);
            },
        }
    }
    if (conflict) return .{ .conflict = missing.keys() };
    if (data == null or missing.count() != 0) return .{ .unknown = missing.keys() };
    return .{ .resolved = .{ .data = data.?, .ids = ids.items } };
}

test "canonical rule decisions survive reversed input, replacements, drafts and incomplete context" {
    const testing = std.testing;
    var scratch: std.heap.ArenaAllocator = .init(testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const header = "# Limit\n\n- TYPE: rule\n- CREATED: 2026-12-01T00:00:00.000Z\n- SUBJECT: send.limit\n";
    const records = [_]Record{
        try .parse(arena, "000000000001", header ++ "- DATA: {\"max\":1}\n", null),
        try .parse(arena, "000000000002", header ++ "- DATA: {\"max\":8}\n- EXTENDS: 000000000001+supersedes\n", null),
        try .parse(arena, "000000000003", header ++ "- DATA: {\"max\":4}\n- CONTEXT: queue=fast\n- EXTENDS: 000000000002\n", null),
        try .parse(arena, "000000000004", header ++ "- DATA: {\"max\":16}\n- STATUS: DRAFT\n", null),
        try .parse(arena, "000000000005", header ++ "- DATA: {\"max\": 4}\n- CONTEXT: queue=fast\n- EXTENDS: 000000000002\n", null),
        try .parse(arena, "000000000006", header ++ "- DATA: {\"max\":2}\n- CONTEXT: queue=fast\n- CONTEXT: driver=old\n", null),
    };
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

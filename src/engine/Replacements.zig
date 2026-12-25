const Replacements = @This();
const std = @import("std");
const mem = std.mem;
const Record = @import("../model/Record.zig");
const Str = []const u8;
const Ids = std.StringArrayHashMapUnmanaged(void);

by_predecessor: std.StringHashMapUnmanaged(Ids) = .empty,
unresolved: std.StringHashMapUnmanaged(void) = .empty,
superseded_counts: Record.Counts = .initFill(0),
conflicts: std.StringHashMapUnmanaged(Str) = .empty,

pub fn annotate(result: Replacements, s: Record.Summary) Record.Summary {
    if (s.type != .rule) return s;
    return s.withConflict(result.conflicts.get(s.id));
}

pub fn forId(replacements: Replacements, id: Str) []const Str {
    const ids = replacements.by_predecessor.get(id) orelse return &.{};
    return ids.keys();
}

pub fn isLatest(history: Replacements, id: Str) bool {
    return !history.by_predecessor.contains(id) and !history.unresolved.contains(id);
}

fn conflict(result: *Replacements, arena: mem.Allocator, a: Str, b: Str) !void {
    _ = try result.conflicts.getOrPutValue(arena, a, b);
    _ = try result.conflicts.getOrPutValue(arena, b, a);
}

pub const Choices = struct {
    const Group = struct {
        domain: Record.Domain,
        value: Str,
        first: Str,
        alternate: ?Str = null,
        agreeing: std.ArrayList(Str) = .empty,
    };

    by_subject: std.StringHashMapUnmanaged(std.ArrayList(Group)) = .empty,

    pub fn add(choices: *Choices, arena: mem.Allocator, result: *Replacements, id: Str, domain: Record.Domain, value: Str) !void {
        const subject = domain.subject orelse return;
        if (result.by_predecessor.contains(id)) return;
        const groups = (try choices.by_subject.getOrPutValue(arena, subject, .empty)).value_ptr;
        for (groups.items) |*group| {
            if (!domain.same(group.domain)) continue;
            if (!mem.eql(u8, value, group.value)) {
                try result.conflict(arena, group.first, id);
                if (group.alternate == null) {
                    group.alternate = id;
                    for (group.agreeing.items) |peer| try result.conflict(arena, peer, id);
                }
            } else if (group.alternate) |other| {
                try result.conflict(arena, id, other);
            } else try group.agreeing.append(arena, id);
            return;
        }
        try groups.append(arena, .{ .domain = domain, .value = value, .first = id });
    }
};

pub const Graph = struct {
    earlier: std.StringArrayHashMapUnmanaged(std.ArrayList(Str)) = .empty,
    replaced: std.StringHashMapUnmanaged(Record.Kind) = .empty,

    pub fn consider(g: *Graph, arena: mem.Allocator, id: Str, newer: Record.Domain, link: Record.Link, older: Record.Domain) !void {
        if (!link.properties.supersedes or newer.issue(link, older) != null) return;
        try g.add(arena, id, link.target, newer.kind);
    }

    pub fn add(g: *Graph, arena: mem.Allocator, newer: Str, older: Str, kind: Record.Kind) !void {
        if (mem.eql(u8, newer, older)) return;
        const entry = try g.earlier.getOrPut(arena, newer);
        if (!entry.found_existing) entry.value_ptr.* = .empty;
        try entry.value_ptr.append(arena, older);
        try g.replaced.put(arena, older, kind);
    }

    pub fn resolve(g: Graph, arena: mem.Allocator) !Replacements {
        var result: Replacements = .{};
        var pending: std.ArrayList(Str) = .empty;
        for (g.earlier.keys()) |current| {
            if (g.replaced.contains(current)) continue;
            try pending.append(arena, current);
            while (pending.pop()) |id| {
                const earlier = g.earlier.get(id) orelse continue;
                for (earlier.items) |older| {
                    const successors = (try result.by_predecessor.getOrPutValue(arena, older, .empty)).value_ptr;
                    if ((try successors.getOrPut(arena, current)).found_existing) continue;
                    try pending.append(arena, older);
                    const kind = g.replaced.get(older).?;
                    if (successors.count() == 1) {
                        result.superseded_counts.getPtr(kind).* += 1;
                    } else if (kind == .rule) try result.conflict(arena, successors.keys()[0], current);
                }
            }
        }
        var replaced = g.replaced.keyIterator();
        while (replaced.next()) |older| {
            if (!result.by_predecessor.contains(older.*)) try result.unresolved.put(arena, older.*, {});
        }
        return result;
    }
};

pub const Records = std.StringArrayHashMapUnmanaged(*const Record);

pub fn fromRecords(arena: mem.Allocator, records: Records) !Replacements {
    var graph: Graph = .{};
    for (records.values()) |record| {
        const newer = record.summary;
        if (newer.type == .task or Record.isUnapproved(newer.status)) continue;
        for (record.links) |link| {
            if (!link.properties.supersedes) continue;
            const older = records.get(link.target) orelse continue;
            try graph.consider(arena, newer.id, record.domain(), link, older.domain());
        }
    }
    var result = try graph.resolve(arena);
    var choices: Choices = .{};
    for (records.values()) |record| {
        if (record.summary.type != .rule or record.summary.disposition != null or Record.isUnapproved(record.summary.status)) continue;
        try choices.add(arena, &result, record.summary.id, record.domain(), record.content.data.bytes);
    }
    return result;
}

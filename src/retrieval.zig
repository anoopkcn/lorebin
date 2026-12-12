const std = @import("std");
const mem = std.mem;
const Record = @import("Record.zig");
const metadata = @import("metadata.zig");
const preview = @import("preview.zig");
const ContextQuery = @import("ContextQuery.zig");
const Str = []const u8;

pub const Origin = struct { id: ?Str, root: Str, local: bool };

pub const Candidate = struct {
    id: Str,
    project: ?*const Origin = null,
    files: []const Str,
    tags: []const Str,
    links: []const Record.Link,
    source: union(enum) {
        loaded: *const Record,
        pending: struct { doc: i64, estimate: preview.Estimate },
    },
    priority: ContextQuery.MatchPriority = .none,
    score: usize = 0,
    shared_fields: usize = 0,
    locations: ContextQuery.Locations = .{},
    superseded: bool = false,
    direct: bool = false,
    matched_text: bool = false,
    reasons: std.ArrayList(Str) = .empty,

    pub fn loaded(record: *const Record) Candidate {
        return .{
            .id = record.summary.id,
            .files = record.files,
            .tags = record.tags,
            .links = record.links,
            .source = .{ .loaded = record },
        };
    }

    fn textOnly(c: Candidate) bool {
        return c.matched_text and (c.priority == .text or c.priority == .exact);
    }

    fn before(_: void, a: *const Candidate, b: *const Candidate) bool {
        if (a.priority != b.priority) return @backingInt(a.priority) < @backingInt(b.priority);
        if (a.superseded != b.superseded) return !a.superseded;
        if (a.score != b.score) return a.score > b.score;
        if (a.project != b.project and a.project.?.local != b.project.?.local) return a.project.?.local;
        if (a.shared_fields != b.shared_fields) return a.shared_fields > b.shared_fields;
        if (a.project != b.project) return mem.lessThan(u8, a.project.?.id.?, b.project.?.id.?);
        return mem.lessThan(u8, a.id, b.id);
    }
};

const Passage = struct { heading: Str, text: Str };
const Match = struct {
    project: ?*const Origin,
    record: Record.Summary,
    reasons: []const Str,
    passages: []const Passage,

    pub fn jsonStringify(m: Match, writer: *std.json.Stringify) !void {
        if (m.project) |p| return writer.write(.{ .project = p, .record = m.record, .reasons = m.reasons, .passages = m.passages });
        return writer.write(.{ .record = m.record, .reasons = m.reasons, .passages = m.passages });
    }
};
pub const Result = struct { matches: []const Match, omitted: usize };

fn shared(left: []const Str, right: []const Str, skip: ?Str) ?Str {
    for (left) |item| {
        if (skip != null and mem.eql(u8, skip.?, item)) continue;
        for (right) |other| if (mem.eql(u8, item, other)) return item;
    }
    return null;
}

pub const Candidates = std.StringArrayHashMapUnmanaged(Candidate);

pub const Reader = struct {
    rows: metadata.Rows,
    scorer: *ContextQuery.Scorer,
};

pub const Ranked = struct {
    order: []*Candidate,
    omitted: usize,
};

pub const Group = struct { project: Origin, ranked: Ranked };

pub fn merge(arena: mem.Allocator, groups: []const Group, limit: usize) !Result {
    var order: std.ArrayList(*Candidate) = .empty;
    var omitted: usize = 0;
    for (groups) |*group| {
        for (group.ranked.order) |candidate| candidate.project = &group.project;
        try order.appendSlice(arena, group.ranked.order);
        omitted += group.ranked.omitted;
    }
    if (groups.len > 1) mem.sort(*Candidate, order.items, {}, Candidate.before);
    return assemble(arena, .{ .order = order.items, .omitted = omitted }, limit);
}

pub fn rank(arena: mem.Allocator, entries: Candidates, file: ?Str, limit: usize, reader: ?Reader) !Ranked {
    const candidates = entries.values();
    var anchor: ?*Candidate = null;
    for (candidates) |*candidate| {
        candidate.matched_text = candidate.priority != .none;
        if (file) |path| {
            for (candidate.files) |item| {
                if (!mem.eql(u8, path, item)) continue;
                if (candidate.priority != .reference and candidate.priority != .id) candidate.priority = .file;
                try candidate.reasons.append(arena, try arena.print("file {s}", .{path}));
                break;
            }
        }
        candidate.direct = candidate.priority != .none;
        if (candidate.matched_text and (anchor == null or Candidate.before({}, candidate, anchor.?))) anchor = candidate;
    }
    if (anchor) |first| {
        for (candidates) |*candidate| {
            if (!candidate.direct or candidate == first) continue;
            if (shared(first.files, candidate.files, file)) |path| {
                candidate.shared_fields += 1;
                try candidate.reasons.append(arena, try arena.print("shared file {s} with {s}", .{ path, first.id }));
            }
            if (shared(first.tags, candidate.tags, null)) |tag| {
                candidate.shared_fields += 1;
                try candidate.reasons.append(arena, try arena.print("shared tag {s} with {s}", .{ tag, first.id }));
            }
        }
        first.shared_fields = 2;
    }

    var changed = true;
    while (changed) {
        changed = false;
        for (candidates) |*source| {
            for (source.links) |link| {
                if (link.kind != .SUPERSEDES) continue;
                const target = entries.getPtr(link.target) orelse continue;
                if (source == target) continue;
                if (source.priority != .none or target.priority != .none) target.superseded = true;
                const better = @backingInt(target.priority) < @backingInt(source.priority) or
                    (target.priority == source.priority and target.score > source.score);
                if (better) {
                    source.priority = target.priority;
                    source.score = target.score;
                    changed = true;
                }
            }
        }
    }
    for (candidates) |*source| {
        for (source.links) |link| {
            const target = entries.getPtr(link.target) orelse continue;
            if (source == target) continue;
            const relevant = source.direct or target.direct or
                (link.kind == .SUPERSEDES and source.priority != .none and source.priority != .linked);
            if (!relevant) continue;
            if (source.priority == .none) source.priority = .linked;
            if (target.priority == .none) target.priority = .linked;
            try source.reasons.append(arena, try arena.print("{t} {s}", .{ link.kind, target.id }));
            try target.reasons.append(arena, try arena.print("linked from {s}", .{source.id}));
        }
    }
    var order: std.ArrayList(*Candidate) = try .initCapacity(arena, candidates.len);
    for (candidates) |*candidate| {
        if (candidate.priority != .none) order.appendAssumeCapacity(candidate);
    }
    mem.sort(*Candidate, order.items, {}, Candidate.before);
    var max_remaining = limit;
    var omitted: usize = 0;
    var count: usize = 0;
    for (order.items) |candidate| {
        if (candidate.source == .pending) {
            const estimate = candidate.source.pending.estimate;
            const stats = if (candidate.textOnly()) estimate.filtered else estimate.all;
            if (stats.minimum > max_remaining) {
                omitted += stats.count;
                continue;
            }
            max_remaining = @max(max_remaining - stats.minimum, stats.minimum - 1);
            const record = try arena.create(Record);
            record.* = try reader.?.rows.read(arena, candidate.source.pending.doc, false);
            const hit = try reader.?.scorer.score(record.*);
            candidate.locations = hit.locations;
            var reasons = hit.reasons;
            try reasons.appendSlice(arena, candidate.reasons.items);
            candidate.reasons = reasons;
            candidate.source = .{ .loaded = record };
        }
        order.items[count] = candidate;
        count += 1;
    }
    return .{ .order = order.items[0..count], .omitted = omitted };
}

pub fn assemble(arena: mem.Allocator, ranked: Ranked, limit: usize) !Result {
    const Priority = ContextQuery.Locations.Priority;
    const Choice = struct { passage: Passage, priority: Priority, fits: bool = false };
    var choices: std.ArrayList(Choice) = .empty;
    var matches: std.ArrayList(Match) = .empty;
    var remaining = limit;
    var omitted = ranked.omitted;
    for (ranked.order) |candidate| {
        const text_only = candidate.textOnly();
        const record = candidate.source.loaded;
        choices.clearRetainingCapacity();
        for (record.sections) |section| {
            const heading = section.heading;
            const key = ContextQuery.keyHeading(heading);
            var paragraphs = section.paragraphs();
            while (paragraphs.next()) |text| {
                const priority = candidate.locations.priority(heading, text);
                if (text_only and !key and heading.len != 0 and priority == .other) continue;
                try choices.append(arena, .{ .passage = .{ .heading = heading, .text = text }, .priority = priority });
            }
        }
        if (choices.items.len == 0) try choices.append(arena, .{
            .passage = .{ .heading = "", .text = record.summary.title },
            .priority = .other,
        });
        for ([_]Priority{ .word, .part, .other }) |wanted| {
            for (choices.items) |*choice| {
                if (choice.priority != wanted) continue;
                const size = choice.passage.heading.len + choice.passage.text.len;
                if (size > remaining) continue;
                remaining -= size;
                choice.fits = true;
            }
        }
        var passages: std.ArrayList(Passage) = .empty;
        for (choices.items) |choice| {
            if (choice.fits) try passages.append(arena, choice.passage);
        }
        omitted += choices.items.len - passages.items.len;
        if (passages.items.len != 0) try matches.append(arena, .{
            .project = candidate.project,
            .record = record.summary,
            .reasons = candidate.reasons.items,
            .passages = passages.items,
        });
    }
    return .{ .matches = matches.items, .omitted = omitted };
}

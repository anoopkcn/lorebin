//! Rank whole records before selecting passages so related evidence stays together.
const std = @import("std");
const mem = std.mem;
const Record = @import("Record.zig");
const Catalog = @import("Catalog.zig");
const Project = @import("Project.zig");
const index = @import("index.zig");
const ContextQuery = @import("ContextQuery.zig");
const Str = []const u8;

const Candidate = struct {
    id: Str,
    priority: enum { id, reference, file, text, linked, none } = .none,
    score: usize = 0,
    shared_fields: usize = 0,
    locations: ContextQuery.Locations = .{},
    superseded: bool = false,
    direct: bool = false,
    matched_text: bool = false,
    reasons: std.ArrayList(Str) = .empty,

    fn before(_: void, a: Candidate, b: Candidate) bool {
        if (a.priority != b.priority) return @backingInt(a.priority) < @backingInt(b.priority);
        if (a.superseded != b.superseded) return !a.superseded;
        if (a.score != b.score) return a.score > b.score;
        if (a.shared_fields != b.shared_fields) return a.shared_fields > b.shared_fields;
        return mem.lessThan(u8, a.id, b.id);
    }
};

const Passage = struct { heading: Str, text: Str };
const Match = struct {
    record: Record.Summary,
    reasons: []const Str,
    passages: []const Passage,
};
const Result = struct { matches: []const Match, omitted: usize };

fn shared(left: []const Str, right: []const Str, skip: ?Str) ?Str {
    for (left) |item| {
        if (skip != null and mem.eql(u8, skip.?, item)) continue;
        for (right) |other| if (mem.eql(u8, item, other)) return item;
    }
    return null;
}

/// Returns whole passages within the byte budget and counts the passages left out.
pub fn retrieve(project: Project, query: ?Str, file: ?Str, limit: usize) !Result {
    const arena = project.arena;
    const catalog = try Catalog.load(project);
    const records = catalog.records;
    const candidates = try arena.alloc(Candidate, records.count());
    for (records.keys(), candidates) |id, *candidate| candidate.* = .{ .id = id };

    if (query) |q| {
        for (try index.context(project, catalog, q)) |hit| {
            const candidate = &candidates[records.getIndex(hit.id).?];
            candidate.score = hit.score;
            candidate.locations = hit.locations;
            candidate.priority = if (hit.own_id) .id else if (hit.reference) .reference else .text;
            candidate.direct = true;
            candidate.matched_text = true;
            candidate.reasons = hit.reasons;
        }
    }
    if (file) |path| {
        for (records.values(), candidates) |record, *candidate| {
            for (record.files) |item| {
                if (!mem.eql(u8, path, item)) continue;
                if (candidate.priority != .reference and candidate.priority != .id) candidate.priority = .file;
                candidate.direct = true;
                try candidate.reasons.append(arena, try arena.print("file {s}", .{path}));
                break;
            }
        }
    }

    // Shared metadata can break ties among hits, but cannot pull a whole tag into the results.
    var anchor: ?usize = null;
    for (candidates, 0..) |candidate, i| {
        if (candidate.matched_text and (anchor == null or Candidate.before({}, candidate, candidates[anchor.?]))) anchor = i;
    }
    if (anchor) |i| {
        const first = records.values()[i];
        for (records.values(), candidates) |record, *candidate| {
            if (!candidate.direct or candidate == &candidates[i]) continue;
            if (shared(first.files, record.files, file)) |path| {
                candidate.shared_fields += 1;
                try candidate.reasons.append(arena, try arena.print("shared file {s} with {s}", .{ path, first.summary.id }));
            }
            if (shared(first.tags, record.tags, null)) |tag| {
                candidate.shared_fields += 1;
                try candidate.reasons.append(arena, try arena.print("shared tag {s} with {s}", .{ tag, first.summary.id }));
            }
        }
        // Keep the original best match ahead of its peers.
        candidates[i].shared_fields = 2;
    }

    // Propagate relevance along SUPERSEDES chains regardless of ID order, then expand one hop.
    var changed = true;
    while (changed) {
        changed = false;
        for (records.values(), candidates) |record, *source| {
            for (record.links) |link| {
                if (link.kind != .SUPERSEDES) continue;
                const target = &candidates[records.getIndex(link.target) orelse continue];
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
    for (records.values(), candidates) |record, *source| {
        for (record.links) |link| {
            const target = &candidates[records.getIndex(link.target) orelse continue];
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
    mem.sort(Candidate, candidates, {}, Candidate.before);
    var matches: std.ArrayList(Match) = .empty;
    var remaining = limit;
    var omitted: usize = 0;
    for (candidates) |candidate| {
        if (candidate.priority == .none) break;
        const record = records.get(candidate.id).?;
        const Priority = ContextQuery.Locations.Priority;
        var passages: std.ArrayList(Passage) = .empty;
        var priorities: std.ArrayList(Priority) = .empty;
        for (record.sections) |section| {
            const heading = section.heading;
            const key = ContextQuery.keyHeading(heading);
            var lines = mem.splitScalar(u8, section.text, '\n');
            var para_start: usize = 0;
            var fence: Str = "";
            while (true) {
                const offset = lines.index orelse section.text.len;
                const raw = lines.next();
                if (raw) |r| {
                    const trimmed = mem.trim(u8, r, " \t\r");
                    if (fence.len != 0) {
                        if (mem.startsWith(u8, trimmed, fence) and mem.trim(u8, trimmed, fence[0..1]).len == 0) fence = "";
                        continue;
                    }
                    if (mem.startsWith(u8, trimmed, "```") or mem.startsWith(u8, trimmed, "~~~")) {
                        const len = trimmed.len - mem.trimStart(u8, trimmed, trimmed[0..1]).len;
                        if (trimmed[0] != '`' or mem.findScalar(u8, trimmed[len..], '`') == null) {
                            fence = trimmed[0..len];
                            continue;
                        }
                    }
                    if (trimmed.len != 0) continue;
                }
                const text = mem.trim(u8, section.text[para_start..offset], " \t\r\n");
                para_start = lines.index orelse section.text.len;
                if (text.len != 0) {
                    const passage: Passage = .{ .heading = heading, .text = text };
                    const priority = candidate.locations.priority(heading, text);
                    const keep = key or !candidate.matched_text or candidate.priority != .text or
                        heading.len == 0 or priority != .other;
                    if (keep) {
                        try passages.append(arena, passage);
                        try priorities.append(arena, priority);
                    }
                }
                if (raw == null) break;
            }
        }
        if (passages.items.len == 0) {
            try passages.append(arena, .{ .heading = "", .text = record.summary.title });
            try priorities.append(arena, .other);
        }
        // Spend the budget on passages that mention a query term first, but print in reading order.
        const fits = try arena.alloc(bool, passages.items.len);
        @memset(fits, false);
        for ([_]Priority{ .word, .part, .other }) |wanted| {
            for (passages.items, priorities.items, fits) |passage, priority, *fit| {
                if (priority != wanted) continue;
                const size = passage.heading.len + passage.text.len;
                if (size > remaining) continue;
                remaining -= size;
                fit.* = true;
            }
        }
        var kept: usize = 0;
        for (passages.items, fits) |passage, fit| {
            if (!fit) {
                omitted += 1;
                continue;
            }
            passages.items[kept] = passage;
            kept += 1;
        }
        if (kept != 0) try matches.append(arena, .{
            .record = record.summary,
            .reasons = candidate.reasons.items,
            .passages = passages.items[0..kept],
        });
    }
    return .{ .matches = matches.items, .omitted = omitted };
}

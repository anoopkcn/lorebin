//! Rank whole records before selecting passages so related evidence stays together.
const std = @import("std");
const mem = std.mem;
const Record = @import("Record.zig");
const Catalog = @import("Catalog.zig");
const Project = @import("Project.zig");
const index = @import("index.zig");
const Str = []const u8;

const Candidate = struct {
    id: Str,
    priority: enum { reference, file, text, linked, none } = .none,
    rank: usize = std.math.maxInt(usize),
    superseded: bool = false,
    direct: bool = false,
    matched_text: bool = false,
    reasons: std.ArrayList(Str) = .empty,

    fn before(_: void, a: Candidate, b: Candidate) bool {
        if (a.priority != b.priority) return @backingInt(a.priority) < @backingInt(b.priority);
        if (a.superseded != b.superseded) return !a.superseded;
        if (a.rank != b.rank) return a.rank < b.rank;
        return mem.lessThan(u8, a.id, b.id);
    }
};

const Passage = struct {
    heading: Str,
    text: Str,

    fn mentions(passage: Passage, terms: []const Str) bool {
        for (terms) |term| {
            if (std.ascii.findIgnoreCase(passage.text, term) != null or
                std.ascii.findIgnoreCase(passage.heading, term) != null) return true;
        }
        return false;
    }
};
const Match = struct {
    record: Record.Summary,
    reasons: []const Str,
    passages: []const Passage,
};
const Result = struct { matches: []const Match, omitted: usize };

/// Returns whole passages within the byte budget and counts the passages left out.
pub fn retrieve(project: Project, query: ?Str, file: ?Str, limit: usize) !Result {
    const arena = project.arena;
    const catalog = try Catalog.load(project);
    const records = catalog.records;
    const candidates = try arena.alloc(Candidate, records.count());
    for (records.keys(), candidates) |id, *candidate| candidate.* = .{ .id = id };

    var query_terms: std.ArrayList(Str) = .empty;
    if (query) |q| {
        var it = mem.tokenizeAny(u8, q, " \t");
        while (it.next()) |term| {
            for (query_terms.items) |seen| {
                if (std.ascii.eqlIgnoreCase(seen, term)) break;
            } else try query_terms.append(arena, term);
        }
        for (try index.search(project, catalog, q), 0..) |hit, rank| {
            const i = records.getIndex(hit.record.id).?;
            const candidate = &candidates[i];
            candidate.rank = rank;
            candidate.priority = .text;
            candidate.direct = true;
            candidate.matched_text = true;
            for (query_terms.items) |term| {
                if (!mem.eql(u8, candidate.id, term)) {
                    for (hit.lines) |line| {
                        if (std.ascii.findIgnoreCase(line.text, term) != null) break;
                    } else continue;
                }
                if (records.contains(term)) {
                    candidate.priority = .reference;
                    try candidate.reasons.append(arena, try arena.print("reference {s}", .{term}));
                } else {
                    try candidate.reasons.append(arena, try arena.print("term {s}", .{term}));
                }
            }
            if (candidate.reasons.items.len == 0) try candidate.reasons.append(arena, "full-text match");
        }
    }
    if (file) |path| {
        for (records.values(), candidates) |record, *candidate| {
            for (record.files) |item| {
                if (!mem.eql(u8, path, item)) continue;
                if (candidate.priority != .reference) candidate.priority = .file;
                candidate.direct = true;
                try candidate.reasons.append(arena, try arena.print("file {s}", .{path}));
                break;
            }
        }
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
                    (target.priority == source.priority and target.rank < source.rank);
                if (better) {
                    source.priority = target.priority;
                    source.rank = target.rank;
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
        var passages: std.ArrayList(Passage) = .empty;
        for (record.sections) |section| {
            const heading = section.heading;
            const key = std.ascii.startsWithIgnoreCase(heading, "Findings") or
                std.ascii.startsWithIgnoreCase(heading, "Resolution") or
                std.ascii.startsWithIgnoreCase(heading, "Attempts");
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
                    const keep = key or !candidate.matched_text or candidate.priority != .text or
                        heading.len == 0 or passage.mentions(query_terms.items);
                    if (keep) try passages.append(arena, passage);
                }
                if (raw == null) break;
            }
        }
        if (passages.items.len == 0) try passages.append(arena, .{ .heading = "", .text = record.summary.title });
        // Spend the budget on passages that mention a query term first, but print in reading order.
        const fits = try arena.alloc(bool, passages.items.len);
        @memset(fits, false);
        for ([_]bool{ true, false }) |matching| {
            for (passages.items, fits) |passage, *fit| {
                if (passage.mentions(query_terms.items) != matching) continue;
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

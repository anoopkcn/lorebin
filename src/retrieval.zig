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
    reasons: std.ArrayList(Str) = .empty,

    fn before(_: void, a: Candidate, b: Candidate) bool {
        if (a.priority != b.priority) return @backingInt(a.priority) < @backingInt(b.priority);
        if (a.superseded != b.superseded) return !a.superseded;
        if (a.rank != b.rank) return a.rank < b.rank;
        return mem.lessThan(u8, a.id, b.id);
    }

    fn direct(c: Candidate) bool {
        return c.priority != .none and c.priority != .linked;
    }
};

const Passage = struct { heading: Str, text: Str };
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

    const hits = try index.search(project, catalog, query orelse file.?);
    if (query) |q| {
        for (hits, 0..) |hit, rank| {
            const i = records.getIndex(hit.record.id).?;
            const candidate = &candidates[i];
            candidate.rank = rank;
            candidate.priority = .text;
            var terms = mem.tokenizeAny(u8, q, " \t");
            while (terms.next()) |term| {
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
            var paths = mem.splitScalar(u8, record.property("FILES") orelse continue, ',');
            while (paths.next()) |item| {
                if (!mem.eql(u8, path, mem.trim(u8, item, " \t"))) continue;
                if (candidate.priority != .reference) candidate.priority = .file;
                try candidate.reasons.append(arena, try arena.print("file {s}", .{path}));
                break;
            }
        }
    }

    // Follow one hop in either direction. A replacement inherits the old record's relevance.
    for (records.values(), candidates) |record, *source| {
        for (record.links) |link| {
            const target = &candidates[records.getIndex(link.target) orelse continue];
            if (!source.direct() and !target.direct()) continue;
            if (link.kind == .SUPERSEDES) {
                if (Candidate.before({}, target.*, source.*)) {
                    source.priority = target.priority;
                    source.rank = target.rank;
                }
                target.superseded = true;
            }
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
        for (try record.sections(arena)) |section| {
            const heading = section.heading;
            const key = std.ascii.startsWithIgnoreCase(heading, "Findings") or
                std.ascii.startsWithIgnoreCase(heading, "Resolution") or
                std.ascii.startsWithIgnoreCase(heading, "Attempts");
            var paragraphs = mem.splitSequence(u8, section.text, if (mem.find(u8, section.text, "\r\n") != null) "\r\n\r\n" else "\n\n");
            while (paragraphs.next()) |raw| {
                const text = mem.trim(u8, raw, " \t\r\n");
                if (text.len == 0) continue;
                if (!key and candidate.priority == .text and heading.len != 0) {
                    var words = mem.tokenizeAny(u8, query.?, " \t");
                    while (words.next()) |word| {
                        if (std.ascii.findIgnoreCase(text, word) != null or std.ascii.findIgnoreCase(heading, word) != null) break;
                    } else continue;
                }
                try passages.append(arena, .{ .heading = heading, .text = text });
            }
        }
        if (passages.items.len == 0) try passages.append(arena, .{ .heading = "", .text = record.summary.title });
        var kept: usize = 0;
        for (passages.items) |passage| {
            const size = passage.heading.len + passage.text.len;
            if (size > remaining) {
                omitted += 1;
                continue;
            }
            remaining -= size;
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

//! Keep the indexed words, ranking evidence and selected excerpts in agreement.
const Query = @This();
const std = @import("std");
const mem = std.mem;
const ascii = std.ascii;
const Record = @import("Record.zig");
const Str = []const u8;

const Term = struct {
    raw: Str,
    reference: bool = false,
};

arena: mem.Allocator,
terms: std.ArrayList(Term) = .empty,

/// Collects distinct words, keeping paths, IDs and versions intact.
pub fn parse(arena: mem.Allocator, text: Str) !Query {
    var q: Query = .{ .arena = arena };
    var words = mem.tokenizeAny(u8, text, " \t");
    next_word: while (words.next()) |word| {
        const raw = word;
        for (q.terms.items) |term| {
            if (ascii.eqlIgnoreCase(term.raw, raw)) continue :next_word;
        }
        try q.terms.append(arena, .{ .raw = raw });
    }
    return q;
}

/// Quotes query terms for the FTS5 MATCH expression.
pub fn expression(q: Query) !Str {
    var out = std.Io.Writer.Allocating.init(q.arena);
    for (q.terms.items) |term| {
        if (out.written().len != 0) try out.writer.writeAll(" OR ");
        try out.writer.print("\"{s}\"", .{try mem.replaceOwned(u8, q.arena, term.raw, "\"", "\"\"")});
    }
    return out.written();
}

/// Sorted byte locations let each passage find its hits without rescanning the record.
pub const Locations = struct {
    /// Order for spending the passage budget.
    pub const Priority = enum { word, other };
    words: std.ArrayList(usize) = .empty,

    /// Give matching passages the first share of the byte budget.
    pub fn priority(loc: Locations, heading: Str, text: Str) Priority {
        if (contains(loc.words.items, text) or contains(loc.words.items, heading)) return .word;
        return .other;
    }

    fn contains(addresses: []const usize, text: Str) bool {
        const start = @intFromPtr(text.ptr);
        const i = std.sort.lowerBound(usize, addresses, start, order);
        return i < addresses.len and addresses[i] < start + text.len;
    }

    fn order(a: usize, b: usize) std.math.Order {
        return std.math.order(a, b);
    }
};

/// Evidence from the original Markdown used for ranking and passage selection.
pub const Hit = struct {
    id: Str,
    score: usize = 0,
    reference: bool = false,
    own_id: bool = false,
    reasons: std.ArrayList(Str) = .empty,
    locations: Locations = .{},
};

const Evidence = struct {
    weight: usize = 0,
    field: Str = "",
    positions: std.ArrayList(usize) = .empty,
};

/// Tracks the strongest field and the locations of each matching word.
pub const Scorer = struct {
    query: Query,
    best: []Evidence,
    field: Str = "",
    weight: usize = 0,

    /// Allocates reusable storage for the evidence from one record.
    pub fn init(q: Query) !Scorer {
        const best = try q.arena.alloc(Evidence, q.terms.items.len);
        @memset(best, .{});
        return .{ .query = q, .best = best };
    }

    fn observe(s: *Scorer, i: usize, word: Str) !void {
        const weight = s.weight;
        const best = &s.best[i];
        if (weight > best.weight) {
            best.weight = weight;
            best.field = s.field;
        }
        try best.positions.append(s.query.arena, @intFromPtr(word.ptr));
    }

    fn fieldText(s: *Scorer, text: Str, field: Str, weight: usize) !void {
        if (text.len == 0) return;
        s.field = field;
        s.weight = weight;
        for (s.query.terms.items, 0..) |term, i| {
            var rest = text;
            while (ascii.findIgnoreCase(rest, term.raw)) |pos| {
                const end = pos + term.raw.len;
                if ((pos == 0 or !ascii.isAlphanumeric(rest[pos - 1])) and
                    (end == rest.len or !ascii.isAlphanumeric(rest[end])))
                    try s.observe(i, rest[pos..end]);
                rest = rest[end..];
            }
        }
    }

    /// Counts each query term once at its strongest location, regardless of repetition.
    pub fn score(s: *Scorer, record: Record) !Hit {
        const arena = s.query.arena;
        var hit = Hit{ .id = record.summary.id };
        for (s.best) |*best| {
            best.weight = 0;
            best.positions.clearRetainingCapacity();
        }

        try s.fieldText(record.summary.title, "title", 8);
        for (record.tags) |tag| try s.fieldText(tag, "tag", 7);
        const preamble = record.sections[0].text;
        const header = record.text[0 .. @intFromPtr(preamble.ptr) - @intFromPtr(record.text.ptr)];
        try s.fieldText(header, "header", 1);
        for (record.sections) |section| {
            const weight: usize = if (keyHeading(section.heading)) 4 else 2;
            try s.fieldText(section.heading, "heading", weight);
            try s.fieldText(section.text, if (weight == 4) section.heading else "body", weight);
        }
        const terms = s.query.terms.items;
        for (terms, s.best) |term, best| {
            try hit.locations.words.appendSlice(arena, best.positions.items);
            if (term.reference and (best.weight != 0 or mem.eql(u8, term.raw, hit.id))) {
                hit.reference = true;
                if (mem.eql(u8, term.raw, hit.id)) hit.own_id = true;
                try hit.reasons.append(arena, try arena.print("reference {s}", .{term.raw}));
                continue;
            }
            if (best.weight == 0) continue;
            hit.score += best.weight;
            const reason = try arena.print("term {s} ({s})", .{ term.raw, best.field });
            try hit.reasons.append(arena, reason);
        }
        if (hit.reasons.items.len == 0) try hit.reasons.append(arena, "full-text match");
        mem.sort(usize, hit.locations.words.items, {}, std.sort.asc(usize));
        return hit;
    }
};

/// These sections explain the symptom, investigation and outcome even on a title-only hit.
pub fn keyHeading(heading: Str) bool {
    for ([_]Str{ "Symptoms", "Cause", "Attempts", "Findings", "Resolution" }) |key| {
        if (ascii.startsWithIgnoreCase(heading, key)) return true;
    }
    return false;
}

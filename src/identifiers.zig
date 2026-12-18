const std = @import("std");
const mem = std.mem;
const ascii = std.ascii;
const Record = @import("Record.zig");
const Edit = @import("diff.zig").Edit;
const ContextQuery = @import("ContextQuery.zig");
const Passage = @import("retrieval.zig").Passage;
const Str = []const u8;

const max_names = 6;
const max_parts = 6;

pub const Evidence = struct {
    name: Str,
    terms: []const Str,
    via: ?struct { id: Str, line: usize } = null,
};

const Name = struct { start: usize, end: usize, edited: bool };

fn wordByte(c: u8) bool {
    return ascii.isAlphanumeric(c) or c == '_' or c == '-';
}

fn wholeWord(text: Str, word: Str) bool {
    const qualified = mem.findScalar(u8, word, '.') != null;
    var start: usize = 0;
    while (ascii.findIgnoreCasePos(text, start, word)) |i| {
        start = i + word.len;
        if (i > 0 and wordByte(text[i - 1])) continue;
        if (qualified and i >= 2 and text[i - 1] == '.' and wordByte(text[i - 2])) continue;
        if (qualified and start + 1 < text.len and text[start] == '.' and wordByte(text[start + 1])) continue;
        if (start == text.len or !wordByte(text[start])) return true;
    }
    return false;
}

fn retainNearbyWords(text: Str, words: []Str) usize {
    var keep: [max_parts]bool = @splat(false);
    var clauses = mem.tokenizeAny(u8, text, ".,;:!?/|\n");
    while (clauses.next()) |clause| {
        var tokens = mem.tokenizeAny(u8, clause, " \t\r`'\"()[]{}*");
        var previous: ?usize = null;
        var gap: usize = 0;
        while (tokens.next()) |token| {
            for (words, 0..) |word, i| {
                if (!ascii.eqlIgnoreCase(token, word)) continue;
                if (previous) |last| {
                    if (i != last and gap <= 3) {
                        keep[i] = true;
                        keep[last] = true;
                    }
                }
                previous = i;
                gap = 0;
                break;
            } else gap += 1;
        }
    }
    var count: usize = 0;
    for (words, 0..) |word, i| {
        if (!keep[i]) continue;
        words[count] = word;
        count += 1;
    }
    return count;
}

fn alternateSpelling(text: Str, parts: []const ContextQuery.Term) ?Str {
    var start: usize = 0;
    next: while (ascii.findIgnoreCasePos(text, start, parts[0].raw)) |i| {
        start = i + parts[0].raw.len;
        if (i > 0 and wordByte(text[i - 1])) continue;
        var end = start;
        for (parts[1..]) |part| {
            if (end < text.len and (text[end] == '_' or text[end] == '-')) end += 1;
            if (!ascii.startsWithIgnoreCase(text[end..], part.raw)) continue :next;
            end += part.raw.len;
        }
        if (end == text.len or !wordByte(text[end])) return text[i..end];
    }
    return null;
}

pub const Query = struct {
    context: ContextQuery,
    names: std.ArrayList(Name) = .empty,

    fn mergeDuplicate(query: *Query, raw: Str, edited: bool) bool {
        for (query.names.items) |*name| {
            if (!ascii.eqlIgnoreCase(query.context.terms.items[name.start].raw, raw)) continue;
            name.edited = name.edited or edited;
            return true;
        }
        return false;
    }

    fn addLiteral(query: *Query, raw: Str, edited: bool) !void {
        if (query.mergeDuplicate(raw, edited)) return;
        const first = query.context.terms.items.len;
        try query.context.terms.append(query.context.arena, .{ .raw = raw });
        try query.names.append(query.context.arena, .{ .start = first, .end = first + 1, .edited = edited });
    }

    pub fn identifier(arena: mem.Allocator, name: Str) !Query {
        if (mem.findScalar(u8, name, '.') == null and !mem.startsWith(u8, name, "--")) return parse(arena, name);
        var q: Query = .{ .context = .{ .arena = arena } };
        try q.addLiteral(name, false);
        return q;
    }

    pub fn forReview(arena: mem.Allocator, line: Str, limit: usize, edit: ?Edit) !Query {
        var q = try parseUpTo(arena, line, limit, edit);
        var pos: usize = 0;
        while (pos < line.len and q.names.items.len < limit) {
            const start = pos;
            if (mem.startsWith(u8, line[start..], "--")) {
                pos += 2;
                while (pos < line.len and wordByte(line[pos])) pos += 1;
                const option = line[start..pos];
                if (option.len < 5 or option.len > 96 or !ascii.isAlphabetic(option[2])) continue;
                if (start > 0 and wordByte(line[start - 1])) continue;
                try q.addLiteral(option, Edit.touches(edit, start, option.len));
                continue;
            }
            while (pos < line.len and (ascii.isAlphanumeric(line[pos]) or line[pos] == '_' or line[pos] == '.')) pos += 1;
            const raw = mem.trimEnd(u8, line[start..pos], ".");
            if (pos < line.len) pos += 1;
            if (raw.len < 5 or raw.len > 96 or !ascii.isAlphabetic(raw[0])) continue;
            if (start > 0 and (line[start - 1] == '/' or line[start - 1] == '\\')) continue;
            if (mem.findScalar(u8, raw, '.') == null) continue;
            var parts = mem.splitScalar(u8, raw, '.');
            while (parts.next()) |part| {
                if (part.len == 0 or ascii.isDigit(part[0])) break;
            } else try q.addLiteral(raw, Edit.touches(edit, start, raw.len));
        }
        return q;
    }

    pub fn parse(arena: mem.Allocator, line: Str) !Query {
        var query = try parseUpTo(arena, line, max_names, null);
        if (query.names.items.len != 0) return query;

        var pos: usize = 0;
        while (pos < line.len and query.names.items.len < max_names) {
            const start = pos;
            while (pos < line.len and (wordByte(line[pos]) or line[pos] == '.')) pos += 1;
            const raw = line[start..pos];
            const after = if (pos < line.len) line[pos] else 0;
            if (pos < line.len) pos += 1;
            if (raw.len < 5 or raw.len > 96 or !ascii.isAlphabetic(raw[0])) continue;
            const call = after == '(' and mem.findScalar(u8, raw, '.') != null;
            const quoted = (after == '"' or after == '\'') and start > 0 and line[start - 1] == after and mem.findScalar(u8, raw, '-') != null;
            if (!call and !quoted) continue;
            try query.addLiteral(raw, false);
        }
        return query;
    }

    fn parseUpTo(arena: mem.Allocator, line: Str, limit: usize, edit: ?Edit) !Query {
        var query: Query = .{ .context = .{ .arena = arena } };
        const terms = &query.context.terms;
        var pos: usize = 0;
        while (pos < line.len and query.names.items.len < limit) {
            const start = pos;
            while (pos < line.len and (ascii.isAlphanumeric(line[pos]) or line[pos] == '_')) pos += 1;
            const raw = line[start..pos];
            if (pos < line.len) pos += 1;
            if (raw.len < 3 or raw.len > 96 or ascii.isDigit(raw[0])) continue;
            const edited = Edit.touches(edit, start, raw.len);
            if (query.mergeDuplicate(raw, edited)) continue;
            var parts = try ContextQuery.splitIdentifier(arena, raw);
            const first_part = parts.next() orelse continue;
            if (first_part.len == raw.len) continue;
            const first = terms.items.len;
            try terms.append(arena, .{ .raw = raw });
            try terms.append(arena, .{ .raw = first_part, .part = true });
            while (parts.next()) |word| {
                if (terms.items.len == first + 1 + max_parts) {
                    terms.shrinkRetainingCapacity(first + 1);
                    break;
                }
                try terms.append(arena, .{ .raw = word, .part = true });
            }
            try query.names.append(arena, .{ .start = first, .end = terms.items.len, .edited = edited });
        }
        return query;
    }

    pub fn expression(query: Query) !Str {
        var out = std.Io.Writer.Allocating.init(query.context.arena);
        for (query.names.items, 0..) |name, n| {
            const terms = query.context.terms.items[name.start..name.end];
            if (n != 0) try out.writer.writeAll(" OR ");
            try out.writer.print("\"{s}\"", .{terms[0].raw});
            for (terms[1..], 1..) |left, i| {
                for (terms[i + 1 ..]) |right| {
                    try out.writer.print(" OR (\"{s}\" AND \"{s}\")", .{ left.raw, right.raw });
                }
            }
        }
        return out.written();
    }
};

pub const Candidate = struct {
    record: Record.Summary,
    passage: Passage,
    evidence: Evidence,
    fits: bool,
    kind: enum { exact, variant, words },
    same_file: bool,
    title_hits: usize,
    finding: bool,
    frequency: usize = 0,
    edited: bool = false,

    pub fn before(_: void, a: Candidate, b: Candidate) bool {
        if (a.fits != b.fits) return a.fits;
        if ((a.evidence.via == null) != (b.evidence.via == null)) return a.evidence.via == null;
        if (a.finding != b.finding) return a.finding;
        if (a.kind != b.kind) return @backingInt(a.kind) < @backingInt(b.kind);
        if (a.evidence.terms.len != b.evidence.terms.len) return a.evidence.terms.len > b.evidence.terms.len;
        if (a.same_file != b.same_file) return a.same_file;
        if (a.title_hits != b.title_hits) return a.title_hits > b.title_hits;
        const order = mem.order(u8, a.record.created, b.record.created);
        if (order != .eq) return order == .lt;
        const id_order = mem.order(u8, a.record.id, b.record.id);
        if (id_order != .eq) return id_order == .lt;
        if (a.evidence.via) |via| return mem.lessThan(u8, via.id, b.evidence.via.?.id);
        return false;
    }
};

pub fn bestPassage(query: Query, scorer: *ContextQuery.Scorer, record: Record, path: Str, budget: usize) !?Candidate {
    const arena = query.context.arena;
    const same_file = for (record.files) |file| {
        if (mem.eql(u8, file, path)) break true;
    } else false;
    var best: ?Candidate = null;
    for (record.sections) |section| {
        var paragraphs = section.paragraphs();
        while (paragraphs.next()) |text| {
            const evidence = try scorer.scorePassage(text);
            for (query.names.items) |name| {
                const terms = query.context.terms.items[name.start..name.end];
                const identifier = terms[0].raw;
                const spelling = if (wholeWord(text, identifier))
                    identifier
                else if (terms.len > 2)
                    alternateSpelling(text, terms[1..])
                else
                    null;
                var words: [max_parts]Str = undefined;
                var count: usize = 0;
                var title_hits: usize = 0;
                if (spelling) |word| {
                    words[0] = word;
                    count = 1;
                } else {
                    next: for (evidence[name.start + 1 .. name.end]) |hit| {
                        if (hit.weight == 0 or hit.word.len < 2 or ascii.isDigit(hit.word[0]) or ContextQuery.common(hit.word)) continue;
                        for (words[0..count]) |word| {
                            if (ascii.eqlIgnoreCase(word, hit.word)) continue :next;
                        }
                        words[count] = hit.word;
                        count += 1;
                    }
                    if (count < 2) continue;
                    count = retainNearbyWords(text, words[0..count]);
                    if (count == 0) continue;
                    for (words[0..count]) |word| {
                        if (wholeWord(record.summary.title, word)) title_hits += 1;
                    }
                }
                var candidate: Candidate = .{
                    .record = record.summary,
                    .passage = try Passage.fromRecord(arena, &record, section.heading, text),
                    .evidence = .{ .name = identifier, .terms = words[0..count] },
                    .fits = section.heading.len + text.len <= budget,
                    .kind = if (spelling == null) .words else if (ascii.eqlIgnoreCase(spelling.?, identifier)) .exact else .variant,
                    .same_file = same_file,
                    .title_hits = title_hits,
                    .finding = record.summary.type != .work or ContextQuery.keyHeading(section.heading),
                };
                if (best == null or Candidate.before({}, candidate, best.?)) {
                    candidate.evidence.terms = try arena.dupe(Str, candidate.evidence.terms);
                    best = candidate;
                }
            }
        }
    }
    return best;
}

test "limit the number of distinct compound names from a source line" {
    const testing = std.testing;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    const query = try Query.parse(alloc, "oneTwo oneTwo xAxis y_axis fooBar ABCTest HTTPStatus finalName");
    try testing.expectEqual(max_names, query.names.items.len);
    try testing.expectEqualStrings("xAxis", query.context.terms.items[query.names.items[1].start].raw);
    try testing.expectEqualStrings("HTTPStatus", query.context.terms.items[query.names.items[5].start].raw);
}

test "only nearby whole words contribute to a prose match" {
    var words = [_]Str{ "queue", "rows", "cache" };
    const count = retainNearbyWords("Queue. **Cache** holds too many rows.", &words);
    try std.testing.expectEqualDeep(@as([]const Str, &.{ "rows", "cache" }), words[0..count]);
    try std.testing.expectEqual(0, retainNearbyWords("Cache holds far too many rows.", words[0..count]));
    try std.testing.expectEqual(0, retainNearbyWords("cache_size and rows", words[0..count]));
}

test "review distinguishes qualified names from longer chains, paths and versions" {
    const testing = std.testing;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const query = try Query.forReview(arena.allocator(), "filter_rows +sales.rowid src/db.zig 1.2.3 v1.2 bad..word --use-index=1", 8, null);
    try testing.expectEqual(3, query.names.items.len);
    try testing.expectEqualStrings("sales.rowid", query.context.terms.items[query.names.items[1].start].raw);
    try testing.expectEqualStrings("--use-index", query.context.terms.items[query.names.items[2].start].raw);
    try testing.expect(!wholeWord("--use-indexes use-index --use-index-at-start", "--use-index"));
    try testing.expect(wholeWord("Run SALES.rowid.", "sales.rowid"));
    try testing.expect(!wholeWord("db.sales.rowid sales.rowid.old sales.rowids", "sales.rowid"));
}

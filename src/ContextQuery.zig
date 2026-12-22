const Query = @This();
const std = @import("std");
const mem = std.mem;
const ascii = std.ascii;
const sql = @import("sqlite");
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Str = []const u8;

pub const Term = struct {
    raw: Str,
    stem: ?Str = null,
    part: bool = false,
    reference: bool = false,
};

arena: mem.Allocator,
terms: std.ArrayList(Term) = .empty,

pub fn parse(arena: mem.Allocator, text: Str) !Query {
    var q: Query = .{ .arena = arena };
    var words = mem.tokenizeAny(u8, text, " \t");
    var has_keyword = false;
    while (words.next()) |word| {
        if (!common(trimWord(word))) has_keyword = true;
    }
    words.reset();
    next_word: while (words.next()) |word| {
        const raw = trimWord(word);
        if (raw.len == 0 or (has_keyword and common(raw))) continue;
        for (q.terms.items) |term| {
            if (!term.part and ascii.eqlIgnoreCase(term.raw, raw)) continue :next_word;
        }
        try q.terms.append(arena, .{ .raw = raw });
        if (raw[0] == '-' or Project.isId(raw)) continue;
        for (raw) |c| {
            if (!ascii.isAlphanumeric(c) and c != '_' and c != '-') continue :next_word;
        }
        var parts = try splitIdentifier(arena, raw);
        while (parts.next()) |part| {
            if (part.len != raw.len) try q.terms.append(arena, .{ .raw = part, .part = true });
        }
    }
    return q;
}

pub fn splitIdentifier(arena: mem.Allocator, raw: Str) !mem.TokenIterator(u8, .any) {
    const split = try identifierParts(arena, raw);
    return mem.tokenizeAny(u8, if (split.len == 0) raw else split, " _-");
}

fn trimWord(word: Str) Str {
    return mem.trimEnd(u8, mem.trim(u8, word, "`'\"()[]{},;!?"), ".:");
}

pub fn common(word: Str) bool {
    var words = mem.tokenizeScalar(u8, "a an the and or of for to from on in with is are was were am be been being do does did have has had why how what when where which who can could would should i my it this that these those", ' ');
    while (words.next()) |w| if (ascii.eqlIgnoreCase(word, w)) return true;
    return false;
}

pub fn hasSimilarTitle(q: Query, title: Str) !bool {
    const other = try parse(q.arena, title);
    var left: usize = 0;
    var right: usize = 0;
    var shared: usize = 0;
    for (q.terms.items) |term| {
        if (term.part) continue;
        left += 1;
        for (other.terms.items) |word| {
            if (!word.part and ascii.eqlIgnoreCase(term.raw, word.raw)) {
                shared += 1;
                break;
            }
        }
    }
    for (other.terms.items) |word| {
        if (!word.part) right += 1;
    }
    return shared >= 2 and shared * 3 >= 2 * @max(left, right);
}

pub fn identifierBoundary(text: Str, i: usize) bool {
    return ascii.isUpper(text[i]) and (ascii.isLower(text[i - 1]) or
        (ascii.isUpper(text[i - 1]) and i + 1 < text.len and ascii.isLower(text[i + 1])));
}

pub fn identifierParts(arena: mem.Allocator, text: Str) !Str {
    var parts: std.ArrayList(u8) = .empty;
    var i: usize = 1;
    while (i < text.len) : (i += 1) {
        if (!identifierBoundary(text, i)) continue;
        var start = i - 1;
        while (start > 0 and !ascii.isWhitespace(text[start - 1])) start -= 1;
        try parts.appendSlice(arena, text[start..i]);
        while (i < text.len and !ascii.isWhitespace(text[i])) : (i += 1) {
            if (identifierBoundary(text, i)) try parts.append(arena, ' ');
            try parts.append(arena, text[i]);
        }
        try parts.append(arena, ' ');
    }
    return parts.items;
}

pub fn expression(q: Query) !Str {
    var out = std.Io.Writer.Allocating.init(q.arena);
    for (q.terms.items, 0..) |term, i| {
        if (i != 0) {
            const same_group = term.part and q.terms.items[i - 1].part;
            try out.writer.writeAll(if (same_group) " AND " else " OR ");
        }
        if (term.stem == null) try out.writer.writeAll("{markdown id} : ");
        try out.writer.print("\"{s}\"", .{try mem.replaceOwned(u8, q.arena, term.raw, "\"", "\"\"")});
    }
    return if (out.written().len == 0) "\"\"" else out.written();
}

pub const Locations = struct {
    pub const Priority = enum { word, part, other };
    const Hits = struct { positions: []const Str, part: bool, index: usize };
    terms: std.ArrayList(Hits) = .empty,
    focus: u64 = 0,

    pub fn add(loc: *Locations, arena: mem.Allocator, positions: []const Str, part: bool, index: usize) !void {
        if (positions.len == 0) return;
        const sorted = try arena.dupe(Str, positions);
        mem.sort(Str, sorted, {}, before);
        try loc.terms.append(arena, .{ .positions = sorted, .part = part, .index = index });
    }

    pub const Words = struct {
        mask: u64 = 0,
        spread: usize = 0,
    };

    pub fn wordsIn(loc: Locations, text: Str) Words {
        var result: Words = .{};
        var first = text.len;
        var last: usize = 0;
        for (loc.terms.items) |term| {
            if (term.index >= 64 or term.part) continue;
            const offset = firstOffset(term.positions, text) orelse continue;
            result.mask |= @as(u64, 1) << @intCast(term.index);
            first = @min(first, offset);
            last = @max(last, offset);
        }
        result.spread = last -| first;
        return result;
    }

    pub const Coverage = struct {
        words: usize = 0,
        part: bool = false,
        focused: usize = 0,

        pub fn priority(c: Coverage) Priority {
            return if (c.words != 0) .word else if (c.part) .part else .other;
        }
    };

    pub const Span = struct { heading: Str, text: Str };

    pub fn coverage(loc: Locations, heading: Str, text: Str, exclude: ?Span) Coverage {
        var result: Coverage = .{};
        for (loc.terms.items) |term| {
            if (!contains(term.positions, text) and !contains(term.positions, heading)) continue;
            if (exclude) |span| {
                if (contains(term.positions, span.text) or contains(term.positions, span.heading)) continue;
            }
            if (term.part) result.part = true else result.words += 1;
            if (term.index < 64 and loc.focus & (@as(u64, 1) << @intCast(term.index)) != 0) result.focused += 1;
        }
        return result;
    }

    fn contains(positions: []const Str, text: Str) bool {
        return text.len != 0 and firstOffset(positions, text) != null;
    }

    pub fn within(positions: []const Str, text: Str) []const Str {
        const start = @intFromPtr(text.ptr);
        const from = std.sort.lowerBound(Str, positions, start, order);
        const to = std.sort.lowerBound(Str, positions[from..], start + text.len, order);
        return positions[from..][0..to];
    }

    fn firstOffset(positions: []const Str, text: Str) ?usize {
        const start = @intFromPtr(text.ptr);
        const i = std.sort.lowerBound(Str, positions, start, order);
        if (i == positions.len or @intFromPtr(positions[i].ptr) >= start + text.len) return null;
        return @intFromPtr(positions[i].ptr) - start;
    }

    fn before(_: void, a: Str, b: Str) bool {
        return @intFromPtr(a.ptr) < @intFromPtr(b.ptr);
    }

    fn order(a: usize, b: Str) std.math.Order {
        return std.math.order(a, @intFromPtr(b.ptr));
    }
};

pub const MatchPriority = enum { id, reference, file, exact, text, linked, none };

pub const Hit = struct {
    id: Str,
    score: usize = 0,
    priority: MatchPriority = .text,
    reasons: std.ArrayList(Str) = .empty,
    locations: Locations = .{},
};

const RecallCoverage = struct {
    stems: [3]Str = undefined,
    count: usize = 0,
    required: usize,

    fn add(self: *RecallCoverage, term: Term) bool {
        if (term.part) return true;
        const stem = term.stem orelse return true;
        for (self.stems[0..self.count]) |seen| if (mem.eql(u8, seen, stem)) return false;
        self.stems[self.count] = stem;
        self.count += 1;
        return self.count >= self.required;
    }
};

fn wordCount(q: Query) usize {
    var words: usize = 0;
    for (q.terms.items) |term| words += @intFromBool(!term.part);
    return words;
}

pub fn isQuestion(q: Query) bool {
    return q.wordCount() >= 4;
}

pub fn supportsRecall(q: Query, hits: []const Hit, preview_terms: u8) bool {
    const words = q.wordCount();
    if (words <= 3) return true;
    var coverage: RecallCoverage = .{ .required = if (words <= 6) 2 else 3 };
    var mask = preview_terms;
    while (mask != 0) : (mask &= mask - 1) {
        if (coverage.add(q.terms.items[@ctz(mask)])) return true;
    }
    for (hits) |hit| {
        if (hit.priority == .id or hit.priority == .reference) return true;
        for (hit.locations.terms.items) |term| {
            if (coverage.add(q.terms.items[term.index])) return true;
        }
    }
    return false;
}

pub const Weight = struct {
    pub const header = 1;
    pub const body = 2;
    pub const key = 4;
    pub const tag = 7;
    pub const title = 8;
};

pub const Evidence = struct {
    weight: usize = 0,
    word: Str = "",
    exact: bool = false,
    field: Str = "",
    positions: std.ArrayList(Str) = .empty,

    pub fn consider(best: *Evidence, term: Str, word: Str, field: Str, weight: usize) void {
        const exact = ascii.eqlIgnoreCase(term, word);
        const score = if (exact) weight * 2 else weight;
        const better = if (exact == best.exact) score > best.weight else exact;
        if (better) {
            best.weight = score;
            best.word = word;
            best.exact = exact;
            best.field = field;
        }
    }
};

pub const Scorer = struct {
    module: sql.fts5_tokenizer,
    tokenizer: ?*sql.Fts5Tokenizer = null,
    query: Query,
    best: []Evidence,
    field: Str = "",
    weight: usize = 0,
    text: Str = "",
    collecting: ?*Term = null,

    fn initWorker(q: Query, api: *sql.fts5_api) !Scorer {
        var ctx: ?*anyopaque = null;
        var scorer: Scorer = .{
            .module = undefined,
            .query = q,
            .best = try q.arena.alloc(Evidence, q.terms.items.len),
        };
        @memset(scorer.best, .{});
        if (api.xFindTokenizer.?(api, "porter", &ctx, &scorer.module) != sql.SQLITE_OK or
            scorer.module.xCreate.?(ctx, null, 0, &scorer.tokenizer) != sql.SQLITE_OK) return error.IndexFailed;
        return scorer;
    }

    pub fn init(q: Query, api: *sql.fts5_api) !Scorer {
        var scorer = try initWorker(q, api);
        errdefer scorer.deinit();
        for (q.terms.items) |*term| {
            scorer.collecting = term;
            try scorer.scan(term.raw);
        }
        scorer.collecting = null;
        return scorer;
    }

    pub fn deinit(s: *Scorer) void {
        s.module.xDelete.?(s.tokenizer);
    }

    fn scan(s: *Scorer, text: Str) !void {
        s.text = text;
        const rc = s.module.xTokenize.?(s.tokenizer, s, sql.FTS5_TOKENIZE_DOCUMENT, text.ptr, @intCast(text.len), token);
        if (rc == sql.SQLITE_NOMEM) return error.OutOfMemory;
        if (rc != sql.SQLITE_OK) return error.IndexFailed;
    }

    fn token(ctx: ?*anyopaque, _: c_int, ptr: [*c]const u8, len: c_int, begin: c_int, end: c_int) callconv(.c) c_int {
        const s: *Scorer = @ptrCast(@alignCast(ctx.?));
        const stem = ptr[0..@intCast(len)];
        const word = s.text[@intCast(begin)..@intCast(end)];
        if (s.collecting) |term| {
            if (word.len == term.raw.len)
                term.stem = s.query.arena.dupe(u8, stem) catch return sql.SQLITE_NOMEM;
        } else {
            for (s.query.terms.items, 0..) |term, i| {
                if (!mem.eql(u8, term.stem orelse continue, stem)) continue;
                s.observe(i, word) catch return sql.SQLITE_NOMEM;
            }
        }
        return sql.SQLITE_OK;
    }

    fn observe(s: *Scorer, i: usize, word: Str) !void {
        const best = &s.best[i];
        best.consider(s.query.terms.items[i].raw, word, s.field, s.weight);
        try best.positions.append(s.query.arena, word);
    }

    fn fieldText(s: *Scorer, text: Str, field: Str, weight: usize) !void {
        if (text.len == 0) return;
        s.field = field;
        s.weight = weight;
        var start: usize = 0;
        for (1..text.len) |i| {
            if (!identifierBoundary(text, i)) continue;
            try s.scan(text[start..i]);
            start = i;
        }
        try s.scan(text[start..]);
        const has_case = start != 0;
        for (s.query.terms.items, 0..) |term, i| {
            if (term.stem != null and !has_case) continue;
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

    pub fn scoreAll(s: *Scorer, io: std.Io, api: *sql.fts5_api, records: []const *const Record) ![]const Hit {
        const hits = try s.query.arena.alloc(Hit, records.len);
        const max_workers = 4;
        const count = @min(max_workers, @max(1, records.len / 64));
        var workers: [max_workers - 1]Scorer = undefined;
        var tasks: [max_workers - 1]std.Io.Future(ScoreError!void) = undefined;
        var started: usize = 0;
        defer for (workers[0..started]) |*worker| worker.deinit();
        errdefer for (tasks[0..started]) |*task| task.cancel(io) catch {};
        var start: usize = 0;
        while (started + 1 < count) : (started += 1) {
            const end = records.len * (started + 1) / count;
            workers[started] = try initWorker(s.query, api);
            tasks[started] = io.async(scoreRange, .{ &workers[started], records[start..end], hits[start..end] });
            start = end;
        }
        try s.scoreRange(records[start..], hits[start..]);
        for (tasks[0..started]) |*task| try task.await(io);
        return hits;
    }

    const ScoreError = error{ OutOfMemory, IndexFailed };

    fn scoreRange(s: *Scorer, records: []const *const Record, hits: []Hit) ScoreError!void {
        for (records, hits) |record, *hit| hit.* = try s.score(record.*);
    }

    fn beginRecord(s: *Scorer, title: Str) !void {
        for (s.best) |*best| {
            best.weight = 0;
            best.exact = false;
            best.positions.clearRetainingCapacity();
        }
        try s.fieldText(title, "title", Weight.title);
    }

    pub fn scoreTitle(s: *Scorer, id: Str, title: Str, explain: bool) !Hit {
        try s.beginRecord(title);
        return s.finish(id, if (explain) .title else .rank);
    }

    pub fn explainTitle(s: *Scorer, id: Str) !Hit {
        return s.finish(id, .title);
    }

    pub fn scorePassage(s: *Scorer, text: Str) ![]const Evidence {
        try s.beginRecord("");
        try s.fieldText(text, "body", Weight.body);
        return s.best;
    }

    pub fn score(s: *Scorer, record: Record) !Hit {
        try s.beginRecord(record.summary.title);
        for (record.tags) |tag| try s.fieldText(tag, "tag", Weight.tag);
        const preamble = record.sections[0].text;
        var header = record.text[0 .. @intFromPtr(preamble.ptr) - @intFromPtr(record.text.ptr)];
        if (record.updated_key != 0) {
            try s.fieldText(header[0..record.updated_key], "header", Weight.header);
            header = header[record.updated_key + "UPDATED".len ..];
        }
        try s.fieldText(header, "header", Weight.header);
        for (record.sections) |section| {
            const weight: usize = if (keyHeading(section.heading)) Weight.key else Weight.body;
            try s.fieldText(section.heading, "heading", weight);
            try s.fieldText(section.text, if (weight == Weight.key) section.heading else "body", weight);
        }
        var hit = try s.finish(record.summary.id, .record);
        if (hit.reasons.items.len == 0) try hit.reasons.append(s.query.arena, "full-text match");
        return hit;
    }

    fn finish(s: *Scorer, id: Str, mode: enum { record, title, rank }) !Hit {
        const arena = s.query.arena;
        var hit = Hit{ .id = id };
        const terms = s.query.terms.items;
        var complete = false;
        for (terms, s.best, 0..) |term, best, i| {
            if (term.part) {
                if (!terms[i - 1].part) {
                    complete = true;
                    for (terms[i..], s.best[i..]) |part, evidence| {
                        if (!part.part) break;
                        if (evidence.weight == 0) complete = false;
                    }
                }
                if (!complete) continue;
            }
            if (mode == .record) try hit.locations.add(arena, best.positions.items, term.part, i);
            const own_id = term.reference and mem.eql(u8, term.raw, hit.id);
            if (best.weight == 0 and !own_id) continue;
            if (term.reference) {
                if (hit.priority != .id) hit.priority = if (own_id) .id else .reference;
                if (mode != .rank) try hit.reasons.append(arena, try arena.print("reference {s}", .{term.raw}));
                continue;
            }
            if (!term.part and best.exact and hit.priority == .text) hit.priority = .exact;
            hit.score += if (term.part) best.weight / 2 else best.weight;
            if (mode == .rank) continue;
            const reason = if (term.part and best.exact)
                try arena.print("identifier part {s} ({s})", .{ term.raw, best.field })
            else if (best.exact)
                try arena.print("term {s} ({s})", .{ term.raw, best.field })
            else
                try arena.print("stem {s} -> {s} ({s})", .{ term.raw, best.word, best.field });
            try hit.reasons.append(arena, reason);
        }
        return hit;
    }
};

pub fn keyHeading(heading: Str) bool {
    for ([_]Str{ "Symptoms", "Cause", "Attempts", "Findings", "Resolution" }) |key| {
        if (ascii.startsWithIgnoreCase(heading, key)) return true;
    }
    return false;
}

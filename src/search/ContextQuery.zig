const Query = @This();
const std = @import("std");
const mem = std.mem;
const ascii = std.ascii;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const Project = @import("../storage/Project.zig");
const Record = @import("../model/Record.zig");
const Str = []const u8;

pub const Correction = struct { from: Str, to: Str };
pub const max_spelling_word = 40;

pub fn ftsApi(db: *sql.sqlite3) !*sql.fts5_api {
    var api: ?*sql.fts5_api = null;
    const get_api = try sqlite.prepare(db, "SELECT fts5(?)");
    defer _ = sql.sqlite3_finalize(get_api);
    try sqlite.check(sql.sqlite3_bind_pointer(get_api, 1, @ptrCast(&api), "fts5_api_ptr", null));
    _ = try sqlite.step(get_api);
    return api orelse error.IndexFailed;
}

pub fn plainWord(word: Str) bool {
    if (word.len < 4 or word.len > max_spelling_word or Project.isId(word)) return false;
    for (word, 0..) |c, i| {
        if (!ascii.isAlphabetic(c) or (i != 0 and ascii.isUpper(c))) return false;
    }
    return true;
}

pub fn reverseWord(buffer: []u8, word: Str) Str {
    const bytes = buffer[0..word.len];
    for (word, 0..) |c, i| bytes[word.len - 1 - i] = c;
    return bytes;
}

pub fn collectSpellingWords(arena: mem.Allocator, buffer: *std.ArrayList(u8), record: Record) !void {
    buffer.clearRetainingCapacity();
    const body = record.bodyOffset();
    for ([_]Str{ record.summary.title, record.text[body..] }) |text| {
        var words = mem.tokenizeAny(u8, text, " \t\r\n,;:!?(){}[]'\"`");
        while (words.next()) |raw| {
            const word = mem.trimEnd(u8, raw, ".");
            if (!plainWord(word)) continue;
            try buffer.appendSlice(arena, word);
            try buffer.appendSlice(arena, " 0");
            _ = reverseWord(try buffer.addManyAsSlice(arena, word.len), word);
            try buffer.append(arena, ' ');
        }
    }
}

pub const preview = struct {
    const Span = extern struct {
        end: u32,
        tokens: u32 = 0,
        size: u32 = 0,
        weight: u16,
        always: u16 = 0,
    };

    pub fn layout(arena: mem.Allocator, record: Record, searchable: Str) !?Str {
        var spans: std.ArrayList(Span) = .empty;
        const base = @intFromPtr(record.text.ptr);
        const title = record.summary.title;
        const start = @intFromPtr(title.ptr) - base;
        try spans.append(arena, .{ .end = @intCast(start), .weight = Weight.header });
        try spans.append(arena, .{ .end = @intCast(start + title.len), .weight = Weight.title });
        for (record.tags) |tag| {
            const offset = @intFromPtr(tag.ptr) - base;
            try spans.append(arena, .{ .end = @intCast(offset), .weight = Weight.header });
            try spans.append(arena, .{ .end = @intCast(offset + tag.len), .weight = Weight.tag });
        }
        if (record.updated_key != 0) {
            var index = spans.items.len;
            while (index > 0 and spans.items[index - 1].end > record.updated_key) index -= 1;
            try spans.insert(arena, index, .{ .end = @intCast(record.updated_key + "UPDATED".len), .weight = Weight.header });
        }
        for (record.sections) |section| {
            const body = @intFromPtr(section.text.ptr) - base;
            if (section.level != 0 and !mem.startsWith(u8, mem.trimStart(u8, record.text[section.start..body], " \t\r"), "#")) return null;
            const key = keyHeading(section.heading);
            const weight: u16 = if (key) Weight.key else Weight.body;
            try spans.append(arena, .{
                .end = @intCast(body),
                .weight = if (section.level == 0) Weight.header else weight,
            });
            var paragraphs = section.paragraphs();
            while (paragraphs.next()) |text| {
                try spans.append(arena, .{
                    .end = @intCast(@intFromPtr(text.ptr) - base + text.len),
                    .size = @intCast(section.heading.len + text.len),
                    .weight = weight,
                    .always = @intFromBool(key or section.level == 0),
                });
            }
        }
        var previous: usize = 0;
        var tokens: u32 = 0;
        for (spans.items) |*span| {
            var inside = false;
            for (searchable[previous..span.end]) |c| {
                if (!ascii.isAscii(c)) return null;
                const word = ascii.isAlphanumeric(c);
                tokens += @intFromBool(word and !inside);
                inside = word;
            }
            span.tokens = tokens;
            previous = span.end;
        }
        return mem.sliceAsBytes(spans.items);
    }

    const Stats = extern struct {
        count: u32 = 0,
        minimum: u32 = std.math.maxInt(u32),

        fn add(stats: *Stats, size: u32) void {
            stats.count += 1;
            stats.minimum = @min(stats.minimum, size);
        }
    };

    pub const Estimate = extern struct {
        dedup_key: u64 = 0,
        all: Stats = .{},
        filtered: Stats = .{},
        score: u32 = 0,
        exact: u8 = 0,
        matched: u8 = 0,
    };

    fn bytes(value: ?*sql.sqlite3_value) ?Str {
        const ptr: [*]const u8 = @ptrCast(sql.sqlite3_value_blob(value) orelse return null);
        return ptr[0..@intCast(sql.sqlite3_value_bytes(value))];
    }

    const max_terms = @bitSizeOf(@FieldType(Estimate, "matched"));

    pub fn supports(query: Query) bool {
        if (query.terms.items.len == 0 or query.terms.items.len > max_terms) return false;
        for (query.terms.items) |term| {
            if (term.stem == null or term.part or term.reference) return false;
        }
        return true;
    }

    const Phrase = struct {
        iter: sql.Fts5PhraseIter = undefined,
        col: c_int = undefined,
        position: c_int = undefined,
        best: Evidence = .{},
    };

    pub fn rank(api: [*c]const sql.Fts5ExtensionApi, fts: ?*sql.Fts5Context, ctx: ?*sql.sqlite3_context, n: c_int, args: [*c]?*sql.sqlite3_value) callconv(.c) void {
        if (n != 2 and n != 3) return;
        const data = bytes(args[0]) orelse return;
        if (data.len % @sizeOf(Span) != 0) return;
        const spans = mem.bytesAsSlice(Span, data);
        const text = bytes(args[1]) orelse return;
        const query: *const Query = @ptrCast(@alignCast(api.*.xUserData.?(fts) orelse return));
        const terms = query.terms.items;
        if (api.*.xPhraseCount.?(fts) != terms.len) return;
        var storage: [max_terms]Phrase = undefined;
        const phrases = storage[0..terms.len];
        for (phrases, 0..) |*phrase, i| {
            phrase.* = .{};
            if (api.*.xPhraseFirst.?(fts, @intCast(i), &phrase.iter, &phrase.col, &phrase.position) != sql.SQLITE_OK) return;
        }
        var result: Estimate = .{};
        var heading_hit = false;
        var title_size: u32 = 0;
        var body: u32 = 0;
        var previous: u32 = 0;
        var ordinal: u32 = 0;
        for (spans) |span| {
            if (span.end < previous or span.end > text.len) return;
            if (span.weight == Weight.header) body = span.end;
            if (span.weight == Weight.title) title_size = span.end - previous;
            var hit = false;
            for (phrases, terms) |*phrase, term| {
                var current = ordinal;
                var cursor = previous;
                const best = &phrase.best;
                while (phrase.col == 0 and phrase.position < span.tokens) : (api.*.xPhraseNext.?(fts, &phrase.iter, &phrase.col, &phrase.position)) {
                    hit = true;
                    if (best.exact and best.weight >= 2 * @as(usize, span.weight)) continue;
                    while (current <= phrase.position) : (current += 1) {
                        while (cursor < span.end and !ascii.isAlphanumeric(text[cursor])) cursor += 1;
                        const start = cursor;
                        while (cursor < span.end and ascii.isAlphanumeric(text[cursor])) cursor += 1;
                        if (start == cursor) return;
                        if (current == phrase.position) {
                            const word = text[start..cursor];
                            for (1..word.len) |i| if (identifierBoundary(word, i)) return;
                            best.consider(term.raw, word, "", span.weight);
                        }
                    }
                }
            }
            if (span.size == 0) {
                heading_hit = hit;
            } else {
                result.all.add(span.size);
                if (hit or heading_hit or span.always != 0) result.filtered.add(span.size);
            }
            ordinal = span.tokens;
            previous = span.end;
        }
        if (title_size == 0) return;
        if (n == 3 and mem.eql(u8, bytes(args[2]) orelse return, "note"))
            result.dedup_key = Record.dedupHash(text, body);
        for (phrases, 0..) |*phrase, i| {
            if (phrase.col >= 0) return;
            result.score += @intCast(phrase.best.weight);
            result.exact |= @intFromBool(phrase.best.exact);
            if (phrase.best.weight != 0) result.matched |= @as(u8, 1) << @intCast(i);
        }
        if (result.all.count == 0) result.all.add(title_size);
        if (result.filtered.count == 0) result.filtered.add(title_size);
        const ptr = sql.sqlite3_malloc(@sizeOf(Estimate)) orelse return sql.sqlite3_result_error_nomem(ctx);
        @as(*Estimate, @ptrCast(@alignCast(ptr))).* = result;
        sql.sqlite3_result_blob(ctx, ptr, @sizeOf(Estimate), sql.sqlite3_free);
    }
};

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
    const longest = "should".len;
    if (word.len > longest) return false;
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

fn identifierBoundary(text: Str, i: usize) bool {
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

pub fn wordCount(q: Query) usize {
    var words: usize = 0;
    for (q.terms.items) |term| words += @intFromBool(!term.part);
    return words;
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

const ByteClass = enum { separator, word, upper, non_ascii };

const byte_classes = blk: {
    var classes: [256]ByteClass = @splat(.separator);
    for (&classes, 0..) |*class, c| {
        class.* = if (!ascii.isAscii(c)) .non_ascii else if (ascii.isUpper(c)) .upper else if (ascii.isAlphanumeric(c)) .word else .separator;
    }
    break :blk classes;
};

fn isWord(text: Str) bool {
    for (text) |c| if (!ascii.isAlphanumeric(c)) return false;
    return true;
}

fn findWord(text: Str, word: Str) ?usize {
    if (word.len == 0) return 0;
    if (word.len > text.len) return null;
    const lanes = std.simd.suggestVectorLength(u8) orelse 16;
    const Block = @Vector(lanes, u8);
    const last = word.len - 1;
    var i: usize = 0;
    while (i + last + lanes <= text.len) : (i += lanes) {
        const left: Block = text[i..][0..lanes].*;
        const right: Block = text[i + last ..][0..lanes].*;
        const hits = eitherCase(lanes, left, word[0]) & eitherCase(lanes, right, word[last]);
        if (!@reduce(.Or, hits)) continue;
        const starts: [lanes]bool = hits;
        for (starts, 0..) |hit, lane| {
            if (hit and ascii.eqlIgnoreCase(text[i + lane ..][0..word.len], word)) return i + lane;
        }
    }
    return i + (ascii.findIgnoreCase(text[i..], word) orelse return null);
}

fn eitherCase(comptime lanes: comptime_int, block: @Vector(lanes, u8), c: u8) @Vector(lanes, bool) {
    return (block == @as(@Vector(lanes, u8), @splat(ascii.toLower(c)))) |
        (block == @as(@Vector(lanes, u8), @splat(ascii.toUpper(c))));
}

pub const Scorer = struct {
    const TermMask = u64;
    const max_masked_terms = @bitSizeOf(TermMask);
    const max_known_word = 64;

    module: sql.fts5_tokenizer,
    tokenizer: ?*sql.Fts5Tokenizer = null,
    query: Query,
    best: []Evidence,
    field: Str = "",
    weight: usize = 0,
    text: Str = "",
    collecting: ?*Term = null,
    matching: ?*TermMask = null,
    explain: bool = true,
    initials: std.StaticBitSet(256) = .empty,
    edges: std.StaticBitSet(256) = .empty,
    runs: std.ArrayList(Str) = .empty,
    known: std.StringHashMapUnmanaged(TermMask) = .empty,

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
        scorer.markInitials();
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
        scorer.markInitials();
        return scorer;
    }

    fn markInitials(s: *Scorer) void {
        for (s.query.terms.items) |term| {
            const stem = term.stem orelse continue;
            if (stem.len != 0) s.initials.set(stem[0]);
            s.edges.set(ascii.toLower(term.raw[0]));
            s.edges.set(ascii.toLower(term.raw[term.raw.len - 1]));
        }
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
                if (s.matching) |mask| {
                    mask.* |= @as(TermMask, 1) << @intCast(i);
                } else s.observe(i, word) catch return sql.SQLITE_NOMEM;
            }
        }
        return sql.SQLITE_OK;
    }

    fn observe(s: *Scorer, i: usize, word: Str) !void {
        const best = &s.best[i];
        best.consider(s.query.terms.items[i].raw, word, s.field, s.weight);
        try best.positions.append(s.query.arena, word);
    }

    fn scanWord(s: *Scorer, text: Str, plain: bool) !void {
        if (!plain or text.len > max_known_word or s.query.terms.items.len > max_masked_terms) return s.scan(text);
        if (!s.initials.isSet(ascii.toLower(text[0]))) return;
        var mask = s.known.get(text) orelse blk: {
            var found: TermMask = 0;
            s.matching = &found;
            defer s.matching = null;
            try s.scan(text);
            const arena = s.query.arena;
            try s.known.put(arena, try arena.dupe(u8, text), found);
            break :blk found;
        };
        while (mask != 0) : (mask &= mask - 1) try s.observe(@ctz(mask), text);
    }

    fn fieldText(s: *Scorer, text: Str, field: Str, weight: usize) !void {
        if (text.len == 0) return;
        s.field = field;
        s.weight = weight;
        s.runs.clearRetainingCapacity();
        var has_case = false;
        var pos: usize = 0;
        while (pos < text.len) : (pos += 1) {
            if (byte_classes[text[pos]] == .separator) continue;
            var start = pos;
            var run_start = pos;
            var plain = true;
            while (pos < text.len) : (pos += 1) switch (byte_classes[text[pos]]) {
                .separator => break,
                .word => {},
                .upper => if (pos > start and identifierBoundary(text, pos)) {
                    has_case = true;
                    try s.scanWord(text[start..pos], plain);
                    start = pos;
                    plain = true;
                },
                .non_ascii => {
                    plain = false;
                    try s.keepRun(text[run_start..pos]);
                    run_start = pos + 1;
                },
            };
            try s.keepRun(text[run_start..pos]);
            try s.scanWord(text[start..pos], plain);
        }
        for (s.query.terms.items, 0..) |term, i| {
            if (term.stem == null) {
                try s.observeText(i, text);
            } else if (has_case) {
                if (!isWord(term.raw)) {
                    try s.observeText(i, text);
                } else for (s.runs.items) |run| {
                    if (run.len == term.raw.len) {
                        if (ascii.eqlIgnoreCase(run, term.raw)) try s.observe(i, run);
                    } else if (run.len >= 2 * term.raw.len) try s.observeText(i, run);
                }
            }
        }
    }

    fn observeText(s: *Scorer, i: usize, text: Str) !void {
        const raw = s.query.terms.items[i].raw;
        var rest = text;
        while (findWord(rest, raw)) |pos| {
            const end = pos + raw.len;
            if ((pos == 0 or !ascii.isAlphanumeric(rest[pos - 1])) and
                (end == rest.len or !ascii.isAlphanumeric(rest[end])))
                try s.observe(i, rest[pos..end]);
            rest = rest[end..];
        }
    }

    fn keepRun(s: *Scorer, run: Str) !void {
        if (run.len == 0) return;
        if (s.edges.isSet(ascii.toLower(run[0])) or s.edges.isSet(ascii.toLower(run[run.len - 1])))
            try s.runs.append(s.query.arena, run);
    }

    pub fn scoreAll(s: *Scorer, io: std.Io, api: *sql.fts5_api, records: []const *const Record) ![]const Hit {
        const hits = try s.query.arena.alloc(Hit, records.len);
        const max_workers = 8;
        const cores = std.Thread.getCpuCount() catch 1;
        const count = @min(max_workers, cores, @max(1, records.len / 64));
        var workers: [max_workers - 1]Scorer = undefined;
        var tasks: [max_workers - 1]std.Io.Future(ScoreError!void) = undefined;
        var started: usize = 0;
        defer for (workers[0..started]) |*worker| worker.deinit();
        errdefer for (tasks[0..started]) |*task| task.cancel(io) catch {};
        var start: usize = 0;
        while (started + 1 < count) : (started += 1) {
            const end = records.len * (started + 1) / count;
            workers[started] = try initWorker(s.query, api);
            workers[started].explain = s.explain;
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
        var header = record.text[0..record.bodyOffset()];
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
        if (s.explain and hit.reasons.items.len == 0) try hit.reasons.append(s.query.arena, "full-text match");
        return hit;
    }

    fn finish(s: *Scorer, id: Str, mode: enum { record, title, rank }) !Hit {
        const arena = s.query.arena;
        const explain = s.explain and mode != .rank;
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
                if (explain) try hit.reasons.append(arena, try arena.print("reference {s}", .{term.raw}));
                continue;
            }
            if (!term.part and best.exact and hit.priority == .text) hit.priority = .exact;
            hit.score += if (term.part) best.weight / 2 else best.weight;
            if (!explain) continue;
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

test "term search and word reuse agree with a full tokenizer scan" {
    const testing = std.testing;
    var arena_state = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var db: ?*sql.sqlite3 = null;
    defer _ = sql.sqlite3_close(db);
    try testing.expectEqual(sql.SQLITE_OK, sql.sqlite3_open(":memory:", &db));
    const api = try ftsApi(db.?);
    const query = try parse(arena, "caches readCache relational cafe skies zürich dying v2 anan foo-bar");
    var scorer = try Scorer.init(query, api);
    defer scorer.deinit();
    const pieces = [_]Str{ "Cache", "caching", "readCache", "READCache", "relate", "relational", "café", "CAFÉ", "sky", "skies", "Zürich", "zurich", "die", "dying", "v2", "V2x", "foo-bar", "FOO-BAR", "foo_bar", "—", "\xc3", "\x00", " ", ".", "\n", &@as([70]u8, @splat('a')), "anan", "Anan", "éCache", "cacheé" };
    var random = std.Random.DefaultPrng.init(1);
    for (0..2000) |_| {
        var text: std.ArrayList(u8) = .empty;
        for (0..random.random().uintLessThan(usize, 24)) |_| {
            try text.appendSlice(arena, pieces[random.random().uintLessThan(usize, pieces.len)]);
            if (random.random().boolean()) try text.append(arena, ' ');
        }
        for (query.terms.items) |term|
            try testing.expectEqual(ascii.findIgnoreCase(text.items, term.raw), findWord(text.items, term.raw));
        try scorer.beginRecord("");
        scorer.field = "body";
        scorer.weight = Weight.body;
        var start: usize = 0;
        for (1..@max(1, text.items.len)) |i| {
            if (!identifierBoundary(text.items, i)) continue;
            try scorer.scan(text.items[start..i]);
            start = i;
        }
        try scorer.scan(text.items[start..]);
        for (query.terms.items, 0..) |term, i| {
            if (term.stem == null or start != 0) try scorer.observeText(i, text.items);
        }
        const expected = try arena.dupe(Evidence, scorer.best);
        for (expected) |*best| best.positions.items = try arena.dupe(Str, best.positions.items);
        const actual = try scorer.scorePassage(text.items);
        for (actual, expected) |got, want| {
            try testing.expectEqual(want.weight, got.weight);
            try testing.expectEqual(want.exact, got.exact);
            if (want.weight != 0) try testing.expectEqual(want.word.ptr, got.word.ptr);
            try testing.expectEqual(want.positions.items.len, got.positions.items.len);
            for (want.positions.items, got.positions.items) |a, b| {
                try testing.expectEqual(a.ptr, b.ptr);
                try testing.expectEqual(a.len, b.len);
            }
        }
    }
}

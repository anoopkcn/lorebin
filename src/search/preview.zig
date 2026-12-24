const std = @import("std");
const mem = std.mem;
const ascii = std.ascii;
const sql = @import("sqlite");
const Record = @import("../model/Record.zig");
const ContextQuery = @import("ContextQuery.zig");
const Weight = ContextQuery.Weight;
const Str = []const u8;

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
        const key = ContextQuery.keyHeading(section.heading);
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

pub fn supports(query: ContextQuery) bool {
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
    best: ContextQuery.Evidence = .{},
};

pub fn rank(api: [*c]const sql.Fts5ExtensionApi, fts: ?*sql.Fts5Context, ctx: ?*sql.sqlite3_context, n: c_int, args: [*c]?*sql.sqlite3_value) callconv(.c) void {
    if (n != 2 and n != 3) return;
    const data = bytes(args[0]) orelse return;
    if (data.len % @sizeOf(Span) != 0) return;
    const spans = mem.bytesAsSlice(Span, data);
    const text = bytes(args[1]) orelse return;
    const query: *const ContextQuery = @ptrCast(@alignCast(api.*.xUserData.?(fts) orelse return));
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
                        for (1..word.len) |i| if (ContextQuery.identifierBoundary(word, i)) return;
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

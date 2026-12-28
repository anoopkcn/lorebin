const std = @import("std");
const Store = @import("Store.zig");
const model = @import("model.zig");
const Str = model.Str;
const eq = @import("db").eq;

pub const Hit = struct {
    id: Str,
    kind: model.Kind,
    title: Str,
    text: Str,
    partial: bool,
    approved: ?bool,
    outcome: ?model.Outcome,
    via: ?Str,
    replaced_by: []const Str,
};

const delimiters = " \t\r\n.,;:!?'/\"\\|[]{}()<>-=+_*&~@#%^$" ++ "\x00" ++ "\x60";

fn terms(store: Store, question: Str) ![]const Str {
    const stop = "a about after all an and any are as at be before by can could did do does for from has have how i if in is it its my of on or our should so that the their there these this to was we were what when where which who why will with would you";
    var tokens = std.mem.tokenizeAny(u8, question, delimiters);
    var words: std.ArrayList(Str) = .empty;
    next: while (tokens.next()) |word| {
        var common = std.mem.tokenizeScalar(u8, stop, ' ');
        while (common.next()) |w| if (std.ascii.eqlIgnoreCase(word, w)) continue :next;
        if (word.len == 1 and !std.ascii.isDigit(word[0])) continue;
        for (words.items) |other| if (std.ascii.eqlIgnoreCase(word, other)) continue :next;
        try words.append(store.arena, word);
        if (words.items.len == 48) break;
    }
    return words.items;
}

fn includes(text: Str, word: Str) bool {
    var tokens = std.mem.tokenizeAny(u8, text, delimiters);
    while (tokens.next()) |token| if (std.ascii.eqlIgnoreCase(token, word)) return true;
    return false;
}

pub const Results = struct {
    items: []const Hit = &.{},
    weak: bool = false,
};

fn weak(words: []const Str, matches: []const Hit) bool {
    for (matches) |m| {
        if (m.via != null) continue;
        var count: usize = 0;
        for (words) |word| {
            if (includes(m.title, word) or includes(m.text, word)) count += 1;
        }
        if (count >= @min(2, words.len) and count * 2 >= words.len) return false;
    }
    return matches.len != 0;
}

fn hit(store: Store, id: Str, via: ?Str, query: Str, budget: usize) !Hit {
    const item = (try store.get(id)).?.item;
    var excerpt = item.text;
    if (excerpt.len > budget) {
        const parts = try store.strings(
            \\SELECT snippet(search,2,char(2),char(2),char(1),64) FROM search
            \\WHERE search MATCH ? AND rowid=(SELECT rowid FROM items WHERE id=?)
        , .{ query, id });
        const best = if (parts.len > 0) std.mem.trim(u8, parts[0], "\x01") else "";
        const center = if (std.mem.findScalar(u8, best, 2)) |first| blk: {
            const last = std.mem.findScalarLast(u8, best, 2).?;
            const plain = try std.mem.replaceOwned(u8, store.arena, best, "\x02", "");
            const start = std.mem.find(u8, excerpt, plain) orelse 0;
            break :blk start + (first + last + 1 - (best.len - plain.len)) / 2;
        } else 0;
        var start = @min(center -| budget / 2, excerpt.len - budget);
        var end = start + budget;
        while (start < end and excerpt[start] & 0xc0 == 0x80) start += 1;
        while (end > start and end < excerpt.len and excerpt[end] & 0xc0 == 0x80) end -= 1;
        excerpt = excerpt[start..end];
    }
    return .{
        .id = id,
        .kind = item.kind,
        .title = item.title,
        .text = excerpt,
        .partial = excerpt.len != item.text.len,
        .approved = if (item.kind == .decision) item.approved else null,
        .outcome = if (item.kind == .task) item.outcome else null,
        .via = via,
        .replaced_by = try store.strings("SELECT src FROM replacements WHERE dst=? ORDER BY src", .{id}),
    };
}

const Lead = struct { id: Str, via: Str, score: f64 };

fn earlier(_: void, a: Lead, b: Lead) bool {
    if (a.score != b.score) return a.score > b.score;
    return std.mem.lessThan(u8, a.id, b.id);
}

fn contains(ids: []const Str, key: Str) bool {
    for (ids) |id| if (eq(id, key)) return true;
    return false;
}

pub fn find(store: Store, question: Str) !Results {
    const words = try terms(store, question);
    if (words.len == 0) return .{};
    const query = try std.fmt.allocPrint(store.arena, "\"{s}\"", .{try std.mem.join(store.arena, "\" OR \"", words)});
    const ranked = try store.strings(
        \\SELECT id FROM search WHERE search MATCH ? ORDER BY bm25(search,0,3,1,2),id LIMIT 18
    , .{query});
    const direct = ranked[0..@min(ranked.len, 3)];
    var hits: std.ArrayList(Hit) = .empty;
    var leads: std.ArrayList(Lead) = .empty;
    var left: usize = 2400;
    for (direct, 0..) |seed, pos| {
        const match = try hit(store, seed, null, query, left / (direct.len - pos));
        left -= match.text.len;
        try hits.append(store.arena, match);
        const neighbors = try store.strings(
            \\WITH near(id) AS (SELECT dst FROM links WHERE src=?1 UNION SELECT src FROM links WHERE dst=?1)
            \\SELECT id FROM near UNION SELECT dst FROM links JOIN near ON src=id AND rel='evidence'
            \\UNION SELECT src FROM links JOIN near ON dst=id AND rel='depends_on'
        , .{seed});
        for (neighbors) |id| {
            if (contains(direct, id)) continue;
            const weight = 1.0 / @as(f64, @floatFromInt(pos + 1));
            for (leads.items) |*candidate| {
                if (eq(candidate.id, id)) {
                    candidate.score += weight;
                    break;
                }
            } else {
                var score = weight;
                for (ranked, 0..) |key, rank| {
                    if (eq(id, key)) score += 1.0 / @as(f64, @floatFromInt(rank + 1));
                }
                try leads.append(store.arena, .{ .id = id, .via = seed, .score = score });
            }
        }
    }
    std.mem.sort(Lead, leads.items, {}, earlier);
    const linked = leads.items[0..@min(leads.items.len, 3)];
    for (linked, 0..) |lead, pos| {
        const match = try hit(store, lead.id, lead.via, query, left / (linked.len - pos));
        left -= match.text.len;
        try hits.append(store.arena, match);
    }
    return .{ .items = hits.items, .weak = weak(words, hits.items) };
}

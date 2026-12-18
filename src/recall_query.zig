const std = @import("std");
const mem = std.mem;
const ascii = std.ascii;
const Query = @import("ContextQuery.zig");
const Record = @import("Record.zig");
const retrieval = @import("retrieval.zig");
const Str = []const u8;

fn oneOf(word: Str, list: Str) bool {
    var words = mem.tokenizeScalar(u8, list, ' ');
    while (words.next()) |item| if (ascii.eqlIgnoreCase(item, word)) return true;
    return false;
}

fn instruction(sentence: Str) bool {
    var tokens = mem.tokenizeAny(u8, mem.trimEnd(u8, sentence, ". \t\r\n"), " \t\r\n,;!?");
    const first = tokens.peek() orelse return true;
    const format = oneOf(first, "return respond reply output answer");
    while (tokens.next()) |word| {
        if (Query.common(word)) continue;
        if (format and oneOf(word, "return respond reply output just single valid exactly object json yaml csv bullets")) continue;
        if (!oneOf(word, "please help need want make change changes repository repo project code existing check run review tests test regression regressions explain result results give provide include show only answer supporting evidence")) return false;
    }
    return true;
}

fn clean(arena: mem.Allocator, token: Str) !Str {
    const punctuation = "`'\"()[]{},;!?";
    const raw = mem.trimEnd(u8, mem.trimStart(u8, token, punctuation), punctuation ++ ".:");
    if (mem.findAny(u8, token, "/\\") == null and
        !(mem.findScalar(u8, raw, '.') != null and mem.findScalar(u8, raw, ':') != null)) return raw;
    var path = raw;
    if (mem.startsWith(u8, path, "./") or mem.startsWith(u8, path, ".\\")) path = path[2..];
    for (0..2) |_| {
        const colon = mem.findScalarLast(u8, path, ':') orelse break;
        if (colon + 1 == path.len or mem.findNone(u8, path[colon + 1 ..], "0123456789") != null) break;
        path = path[0..colon];
    }
    path = mem.trim(u8, path, "`'\"()[]{}");
    if (mem.findScalar(u8, path, '\\') != null) return mem.replaceOwned(u8, arena, path, "\\", "/");
    return path;
}

pub fn normalize(arena: mem.Allocator, text: Str) !Str {
    var words: std.ArrayList(Str) = .empty;
    var start: usize = 0;
    for (text, 0..) |c, i| {
        if (i + 1 != text.len and c != '\n' and !(mem.findScalar(u8, ".!?", c) != null and ascii.isWhitespace(text[i + 1]))) continue;
        const sentence = text[start .. i + 1];
        start = i + 1;
        if (instruction(sentence)) continue;
        var tokens = mem.tokenizeAny(u8, sentence, " \t\r\n");
        while (tokens.next()) |token| {
            const word = try clean(arena, token);
            if (word.len != 0) try words.append(arena, word);
        }
    }
    if (words.items.len == 0) {
        var fallback = mem.tokenizeAny(u8, text, " \t\r\n");
        while (fallback.next()) |word| try words.append(arena, word);
    }
    return mem.join(arena, " ", words.items);
}

fn mask(candidate: *const retrieval.Candidate) u64 {
    if (candidate.source == .pending) return candidate.source.pending.estimate.matched;
    var bits: u64 = 0;
    for (candidate.locations.terms.items) |term| {
        if (!term.part and term.index < 64) bits |= @as(u64, 1) << @intCast(term.index);
    }
    return bits;
}

fn phrases(query: Query, locations: Query.Locations, distinctive: u64) u64 {
    const hits = locations.terms.items;
    var matched: u64 = 0;
    for (hits, 0..) |right, i| {
        if (right.index >= 64) break;
        if (i == 0 or right.part) continue;
        const left = hits[i - 1];
        if (left.part or left.index + 1 != right.index) continue;
        const pair = @as(u64, 3) << @intCast(left.index);
        if (pair & distinctive == 0) continue;
        const length = query.terms.items[left.index].raw.len;
        var next: usize = 0;
        for (left.positions) |start| {
            while (next < right.positions.len and right.positions[next] <= start) next += 1;
            if (next == right.positions.len) break;
            if (right.positions[next] - start <= length + 5) {
                matched |= pair;
                break;
            }
        }
    }
    return matched;
}

pub fn weigh(query: Query, candidates: []retrieval.Candidate) bool {
    const terms = query.terms.items;
    if (terms.len < 2) return true;
    var names: u64 = 0;
    var words: usize = 0;
    for (terms[0..@min(terms.len, 64)], 0..) |term, i| {
        if (term.reference) return true;
        if (term.part) continue;
        words += 1;
        if (term.raw.len >= 5 and (mem.startsWith(u8, term.raw, "--") or mem.findAny(u8, term.raw, "._/") != null or
            (i + 1 < terms.len and terms[i + 1].part and mem.findScalar(u8, term.raw, '-') == null)))
            names |= @as(u64, 1) << @intCast(i);
    }
    if (words < 4 and names == 0) return true;
    var counts: [64]usize = @splat(0);
    var total: usize = 0;
    for (candidates) |*candidate| {
        var bits = mask(candidate);
        if (@popCount(bits) >= 2) total += 1;
        while (bits != 0) : (bits &= bits - 1) counts[@ctz(bits)] += 1;
    }
    if (total < 16 and names == 0) return true;
    var seen: u64 = 0;
    var rare: u64 = 0;
    var distinctive: u64 = 0;
    for (counts, 0..) |count, i| {
        if (count == 0) continue;
        const bit = @as(u64, 1) << @intCast(i);
        seen |= bit;
        if (total >= 16 and count * 8 <= total) rare |= bit;
        if (total >= 16 and count * 4 <= total) distinctive |= bit;
    }
    const focus = (names & seen) | rare;
    if (focus == 0 and total >= 16 and words >= 4 and @popCount(seen) + 2 <= words and terms.len <= 64) return false;
    var supported = false;
    for (candidates) |*candidate| {
        const matched = mask(candidate);
        if (matched == 0) continue;
        const pairs = if (words >= 9 and distinctive != 0) phrases(query, candidate.locations, distinctive) else 0;
        candidate.locations.focus = focus | pairs;
        const specific: usize = @popCount(matched & rare);
        const symbols: usize = @popCount(matched & names);
        const paired: usize = @popCount(pairs);
        if (paired != 0 or symbols != 0 or @as(usize, @popCount(matched)) * 2 >= words) supported = true;
        candidate.score += Query.Weight.title * (2 * specific + 4 * symbols + paired);
        if (candidate.kind() != .work and matched & focus != 0)
            candidate.score += Query.Weight.title * 2;
    }
    return supported or total < 16 or words < 12 or terms.len > 64 or @as(usize, @popCount(seen)) * 3 > words * 2;
}

fn duplicate(left: *const Record, right: *const Record) bool {
    if (left.summary.type != .finding or right.summary.type != .finding) return false;
    if (!mem.eql(u8, left.summary.title, right.summary.title)) return false;
    var a = mem.splitScalar(u8, left.text, '\n');
    var b = mem.splitScalar(u8, right.text, '\n');
    while (a.next()) |line| {
        const other = b.next() orelse return false;
        if (mem.eql(u8, line, other)) continue;
        if (@intFromPtr(line.ptr) >= @intFromPtr(left.sections[0].text.ptr) or
            @intFromPtr(other.ptr) >= @intFromPtr(right.sections[0].text.ptr)) return false;
        for ([_]Str{ "- CREATED: ", "- UPDATED: " }) |key| {
            if (mem.startsWith(u8, line, key) and mem.startsWith(u8, other, key)) break;
        } else return false;
    }
    return b.next() == null;
}

pub fn refine(ranked: *retrieval.Ranked) void {
    const order = ranked.order;
    if (order.len < 2) return;
    const first = order[0];
    if (first.priority != .exact and first.priority != .text) return;
    const focused = first.locations.focus & mask(first) != 0;
    var kept: usize = 1;
    next: for (order[1..]) |candidate| {
        const record = candidate.source.loaded;
        if (candidate.matched_text and !candidate.referenced and candidate.conflicts_with == null and candidate.superseded_by.len == 0 and
            candidate.links.len == 0 and record.verified == null and (candidate.kind() == .finding or record.workHasStatus("CLOSED")))
        {
            const matched = mask(candidate);
            if (focused and @popCount(matched) == 1 and matched & first.locations.focus == 0 and
                candidate.score * 3 < first.score) continue;
            for (order[0..@min(kept, 16)]) |prior| {
                if (duplicate(record, prior.source.loaded)) continue :next;
            }
        }
        order[kept] = candidate;
        kept += 1;
    }
    ranked.order = order[0..kept];
}

test "keep substantive sentences, code names and paths in a coding request" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const text = "Please review the changes. Why does `sendPacket()` fail in `./src/net.zig:24:3`?\nCheck the timeout. Return only JSON.";
    try std.testing.expectEqualStrings("Why does sendPacket fail in src/net.zig Check the timeout", try normalize(arena.allocator(), text));
    try std.testing.expectEqualStrings("Check the tests.", try normalize(arena.allocator(), "Check the tests."));
    try std.testing.expectEqualStrings("src/net.zig", try normalize(arena.allocator(), ".\\src\\net.zig:5"));
    try std.testing.expectEqualStrings("net.zig", try normalize(arena.allocator(), "net.zig:5"));
    try std.testing.expectEqualStrings("src/net.zig", try normalize(arena.allocator(), "`./src/net.zig:24:3`."));
    try std.testing.expectEqualStrings(".config/file.ini", try normalize(arena.allocator(), "\".config/file.ini:7\"."));
    try std.testing.expectEqualStrings("Check tests", try normalize(arena.allocator(), "Check\r\ntests"));
    try std.testing.expectEqualStrings("Audit delivery Answer in JSON using abcdef123456", try normalize(arena.allocator(), "Audit delivery. Answer in JSON using abcdef123456."));
    try std.testing.expectEqualStrings("Audit delivery Check project.tests", try normalize(arena.allocator(), "Audit delivery. Check project.tests. Return a single JSON object."));
}

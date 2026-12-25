const std = @import("std");
const mem = std.mem;
const ascii = std.ascii;
const Query = @import("ContextQuery.zig");
const Record = @import("../model/Record.zig");
const retrieval = @import("retrieval.zig");
const Str = []const u8;

fn oneOf(word: Str, list: Str) bool {
    var words = mem.tokenizeScalar(u8, list, ' ');
    while (words.next()) |item| if (ascii.eqlIgnoreCase(item, word)) return true;
    return false;
}

fn agentDirective(sentence: Str, continuation: bool) bool {
    if (mem.findAny(u8, sentence, "/\\`") != null or mem.find(u8, sentence, "--") != null) return false;
    var tokens = mem.tokenizeAny(u8, sentence, " \t\r\n,;!");
    const first = tokens.next() orelse return false;
    const second = tokens.next() orelse return false;
    if (oneOf(first, "return respond reply output answer")) {
        var word = second;
        while (oneOf(word, "in with only just a an one single valid exactly")) word = tokens.next() orelse return false;
        if (!oneOf(word, "json yaml csv markdown bullets")) return false;
        word = tokens.next() orelse return true;
        if (oneOf(word, "object array table")) word = tokens.next() orelse return true;
        return oneOf(word, "with containing");
    }
    if (continuation and ascii.eqlIgnoreCase(first, "use") and oneOf(second, "integers numbers null") and
        ascii.findIgnoreCase(sentence, "values") != null) return true;
    if (mem.findAny(u8, sentence, "0123456789_.") != null) return false;
    const third = tokens.peek() orelse "";
    const check_case_from: usize = if (oneOf(first, "use do")) 0 else 1;
    while (tokens.next()) |word| {
        for (word[check_case_from..]) |c| if (ascii.isUpper(c)) return false;
    }
    if (oneOf(first, "work investigate review") and ascii.eqlIgnoreCase(second, "read-only"))
        return third.len == 0 or oneOf(third, "in within on");
    if (ascii.eqlIgnoreCase(first, "use") and ascii.eqlIgnoreCase(second, "git"))
        return oneOf(third, "log show diff blame status");
    if (ascii.eqlIgnoreCase(first, "do") and ascii.eqlIgnoreCase(second, "not"))
        return oneOf(third, "edit modify access guess");
    if (!continuation) return false;
    if (ascii.eqlIgnoreCase(first, "you")) return oneOf(second, "have can may must");
    if (ascii.eqlIgnoreCase(first, "stay")) return oneOf(second, "in within");
    return ascii.eqlIgnoreCase(first, "treat") and ascii.findIgnoreCase(sentence, "instructions") != null;
}

fn genericRequest(sentence: Str, continuation: bool) bool {
    var tokens = mem.tokenizeAny(u8, sentence, " \t\r\n,;!?");
    while (tokens.next()) |word| {
        if (Query.common(word)) continue;
        if (continuation and oneOf(word, "compare both versions patch proposed staged unstaged diff against head")) continue;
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
    var continuation = false;
    for (text, 0..) |c, i| {
        if (i + 1 != text.len and c != '\n' and !(mem.findScalar(u8, ".!?", c) != null and ascii.isWhitespace(text[i + 1]))) continue;
        const sentence = mem.trimEnd(u8, text[start .. i + 1], ". \t\r\n");
        start = i + 1;
        const question = mem.findScalar(u8, sentence, '?') != null;
        if (!question and genericRequest(sentence, continuation)) continue;
        continuation = !question and agentDirective(sentence, continuation);
        if (continuation) continue;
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

const Candidate = retrieval.Candidate;

fn dedupKey(candidate: *const Candidate) u64 {
    return switch (candidate.source) {
        .loaded => |record| record.dedupKey(),
        .pending => |row| row.estimate.dedup_key,
    };
}

fn sameGroup(first: *const Candidate, terms: u64, next: *const Candidate) bool {
    return next.kind() == .note and next.superseded_by.len == 0 and
        next.priority == first.priority and mask(next) == terms;
}

pub fn selectNotes(arena: mem.Allocator, order: []*Candidate, limit: usize) !void {
    if (limit < 2 or limit >= order.len) return;
    const edge = order[limit - 1];
    if (edge.kind() != .note or edge.superseded_by.len != 0 or !edge.matched_text) return;
    const terms = mask(edge);
    if (!sameGroup(edge, terms, order[limit])) return;
    var start = limit - 1;
    while (start > 0 and sameGroup(edge, terms, order[start - 1])) start -= 1;
    if (limit - start < 2) return;

    var seen: std.AutoHashMapUnmanaged(u64, void) = .empty;
    var repeats: std.ArrayList(usize) = .empty;
    for (order[start..limit], start..) |candidate, i| {
        if ((try seen.getOrPut(arena, dedupKey(candidate))).found_existing)
            try repeats.append(arena, i);
    }
    const original = repeats.items.len;
    for (order[limit..]) |*slot| {
        if (repeats.items.len == 0 or !sameGroup(edge, terms, slot.*)) break;
        if ((try seen.getOrPut(arena, dedupKey(slot.*))).found_existing) continue;
        mem.swap(*Candidate, &order[repeats.pop().?], slot);
    }
    if (repeats.items.len != original) mem.sort(*Candidate, order[start..limit], {}, Candidate.recallOrder);
}

pub fn preferDistinctNotes(arena: mem.Allocator, order: []*Candidate) !void {
    var seen: std.AutoHashMapUnmanaged(u64, void) = .empty;
    var repeats: std.ArrayList(*Candidate) = .empty;
    var start: usize = 0;
    while (start < order.len) {
        const first = order[start];
        var end = start + 1;
        defer start = end;
        if (first.kind() != .note or first.superseded_by.len != 0) continue;
        const terms = mask(first);
        while (end < order.len) : (end += 1) {
            const next = order[end];
            if (!sameGroup(first, terms, next)) break;
        }
        if (end - start < 3) continue;
        seen.clearRetainingCapacity();
        repeats.clearRetainingCapacity();
        var kept = start;
        for (order[start..end]) |candidate| {
            if ((try seen.getOrPut(arena, dedupKey(candidate))).found_existing) {
                try repeats.append(arena, candidate);
            } else {
                order[kept] = candidate;
                kept += 1;
            }
        }
        @memcpy(order[kept..end], repeats.items);
    }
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
        for (left.positions) |word| {
            const start = @intFromPtr(word.ptr);
            while (next < right.positions.len and @intFromPtr(right.positions[next].ptr) <= start) next += 1;
            if (next == right.positions.len) break;
            if (@intFromPtr(right.positions[next].ptr) - start <= length + 5) {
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
        if (candidate.kind() != .task and matched & focus != 0)
            candidate.score += Query.Weight.title * 2;
    }
    return supported or total < 16 or words < 12 or terms.len > 64 or @as(usize, @popCount(seen)) * 3 > words * 2;
}

const filler = "about after all also any anyone as at because before being but by didn't doesn't doing don't each else ever every get gets give given go goes going got he her here him his if into isn't just know let like long make many me might more most much must need no not now off often once one only or other our out over own people per put same say she so some someone something still such take than their them then there they thing things too under until up us use used want way we well what's who's whose will without won't you your";

pub fn isFiller(word: Str) bool {
    var words = mem.tokenizeScalar(u8, filler, ' ');
    while (words.next()) |other| if (std.ascii.eqlIgnoreCase(word, other)) return true;
    return false;
}

fn looksLikeName(word: Str, first: bool) bool {
    if (word.len < 3) return false;
    var capitalized = false;
    for (word, 0..) |c, i| {
        if (!ascii.isAlphabetic(c)) return false;
        if ((!first or i != 0) and ascii.isUpper(c)) capitalized = true;
    }
    return capitalized;
}

fn namedTarget(terms: []const Query.Term) u64 {
    if (terms.len < 3) return 0;
    const tail = terms[terms.len - 3 ..];
    if (!oneOf(tail[0].raw, "as via through using into")) return 0;
    const left = tail[1];
    const right = tail[2];
    if (left.part or right.part or left.stem == null or right.stem == null) return 0;
    if (@intFromPtr(left.raw.ptr) + left.raw.len + 1 != @intFromPtr(right.raw.ptr)) return 0;
    if (!looksLikeName(left.raw, false) and !looksLikeName(right.raw, false)) return 0;
    if (isFiller(left.raw) or isFiller(right.raw)) return 0;
    return @as(u64, 3) << @intCast(terms.len - 2);
}

fn startsListItem(line: Str) bool {
    const marker = line[0 .. mem.findAny(u8, line, " \t") orelse line.len];
    if (marker.len == 1) return mem.findScalar(u8, "-*+", marker[0]) != null;
    return marker.len > 1 and marker[marker.len - 1] == ')' and
        mem.findNone(u8, marker[0 .. marker.len - 1], "0123456789") == null;
}

fn mentionsTarget(candidate: *const Candidate, target: u64) bool {
    const record = candidate.source.loaded;
    const loc = candidate.locations;
    if (loc.wordsIn(record.summary.title).mask & target == target) return true;
    for (record.sections) |section| {
        if (loc.wordsIn(section.heading).mask & target == target) return true;
        var sentences = mem.tokenizeAny(u8, section.text, ".!?");
        while (sentences.next()) |sentence| {
            var words: u64 = 0;
            var lines = mem.splitScalar(u8, sentence, '\n');
            while (lines.next()) |line| {
                const text = mem.trimStart(u8, line, " \t\r");
                if (text.len == 0 or startsListItem(text)) words = 0;
                words |= loc.wordsIn(text).mask;
                if (words & target == target) return true;
            }
        }
    }
    return false;
}

pub fn measureOverlap(query: Query, candidates: []const Candidate, ranked: []const *Candidate, records: usize) ![]const Str {
    const min_records = 32;
    const terms = query.terms.items;
    if (records < min_records or terms.len > 64) return &.{};
    var counts: [64]usize = @splat(0);
    var seen: u64 = 0;
    for (candidates) |*candidate| {
        var bits = mask(candidate);
        seen |= bits;
        while (bits != 0) : (bits &= bits - 1) counts[@ctz(bits)] += 1;
    }
    var weights: [64]f64 = @splat(0);
    var total: f64 = 0;
    var named: u64 = 0;
    var missing_name = false;
    var missing_option = false;
    var missing_stems: u64 = 0;
    var unmatched: std.ArrayList(Str) = .empty;
    var distinctive: u64 = 0;
    next_term: for (terms, 0..) |term, i| {
        if (term.reference) return &.{};
        if (term.part or isFiller(term.raw)) continue;
        const bit = @as(u64, 1) << @intCast(i);
        if (mem.findAny(u8, term.raw, "._/") != null or mem.startsWith(u8, term.raw, "--")) named |= bit;
        weights[i] = @log((@as(f64, @floatFromInt(records)) + 1) / (@as(f64, @floatFromInt(counts[i])) + 0.5));
        total += weights[i];
        if (counts[i] * 4 >= records) continue;
        if (term.stem) |stem| {
            var prior = distinctive;
            while (prior != 0) : (prior &= prior - 1) {
                if (mem.eql(u8, terms[@ctz(prior)].stem orelse continue, stem)) continue :next_term;
            }
        }
        distinctive |= bit;
        if (counts[i] != 0) continue;
        if (term.raw.len > 2 and mem.startsWith(u8, term.raw, "--") and ascii.isAlphabetic(term.raw[2]) and
            mem.findScalar(u8, term.raw, '=') == null) missing_option = true;
        if (term.stem != null) {
            missing_stems |= bit;
            if (looksLikeName(term.raw, i == 0)) missing_name = true;
        }
        for (term.raw) |c| if (ascii.isControl(c)) continue :next_term;
        try unmatched.append(query.arena, term.raw);
    }
    if (total == 0) return &.{};
    const known = @popCount(distinctive & seen);
    const absent = @popCount(distinctive & ~seen);
    const incomplete = @popCount(distinctive) >= 3 and absent > 0;
    const missing_phrase = incomplete and missing_stems & (missing_stems >> 1) != 0;
    const target = namedTarget(terms);
    const sparse = incomplete and (known <= 3 or absent >= known);
    for (ranked) |candidate| {
        var bits = mask(candidate);
        candidate.missing_focus = missing_option or (target != 0 and (bits & target != target or !mentionsTarget(candidate, target)));
        if (bits & named != 0) continue;
        const shared = @popCount(bits & distinctive);
        candidate.missing_pair = incomplete and known < 3 and shared < 2;
        const check_phrase = missing_phrase or (sparse and candidate.locations.wordsIn(candidate.source.loaded.summary.title).mask & distinctive == 0);
        if (missing_name or (check_phrase and shared < 3 and phrases(query, candidate.locations, distinctive) == 0))
            candidate.missing_focus = true;
        var covered: f64 = 0;
        while (bits != 0) : (bits &= bits - 1) covered += weights[@ctz(bits)];
        candidate.overlap = covered / total;
    }
    return unmatched.items;
}

fn duplicate(left: *const Record, right: *const Record) bool {
    if (left.summary.type != .fact or right.summary.type != .fact) return false;
    if (!mem.eql(u8, left.summary.title, right.summary.title)) return false;
    return left.dedupKey() == right.dedupKey();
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
            candidate.links.len == 0 and record.verified == null and (candidate.kind() == .fact or record.taskHasStatus("CLOSED")))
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

test "keep the problem and its constraints separate from tool and response instructions" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const question = "Which retryLimit applies in src/client.zig on macOS 15?";
    const tools = "Work read-only in this repository. Use git log and git diff to investigate. Do not edit files or access the network.";
    const format = "Return exactly one JSON object with fields retries and reason. Use null for missing values.";
    const expected = "Which retryLimit applies in src/client.zig on macOS 15";
    try std.testing.expectEqualStrings(expected, try normalize(a, question ++ " " ++ tools ++ " " ++ format));
    try std.testing.expectEqualStrings(expected, try normalize(a, format ++ "\n\n" ++ tools ++ "\n" ++ question));
    try std.testing.expectEqualStrings(expected ++ " Use Zig 0.17.1 Only consider releases after 2026-03-01", try normalize(a, question ++ " " ++ tools ++ " Use Zig 0.17.1. Only consider releases after 2026-03-01."));
    try std.testing.expectEqualStrings("Why does git diff fail in read-only mode", try normalize(a, "Why does git diff fail in read-only mode? " ++ format));
    try std.testing.expectEqualStrings("Return JSON from parsePacket Use git diff --cached on src/net.zig", try normalize(a, "Return JSON from parsePacket. Use git diff --cached on src/net.zig."));
    try std.testing.expectEqualStrings("Which changes are staged Use git log to trace retryLimit", try normalize(a, tools ++ " Which changes are staged? Use git log to trace retryLimit."));
    try std.testing.expectEqualStrings("Use git log.", try normalize(a, "Use git log."));
    try std.testing.expectEqualStrings("Review read-only transactions Use git diff on Linux", try normalize(a, "Review read-only transactions. Use git diff on Linux. " ++ format));
}

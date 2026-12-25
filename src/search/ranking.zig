const std = @import("std");
const mem = std.mem;
const Record = @import("../model/Record.zig");
const Project = @import("../storage/Project.zig");
const index = @import("Index.zig");
const sql = @import("sqlite");
const sync = @import("sync.zig");
const retrieval = @import("retrieval.zig");
const recall_query = @import("recall_query.zig");
const Query = @import("ContextQuery.zig");
const Locations = Query.Locations;
const verification = @import("../storage/verification.zig");
const Str = []const u8;
const Passage = retrieval.Passage;

fn headingWeight(name: Str) usize {
    for ([_]Str{ "Rule", "Findings", "Note", "Resolution", "Cause" }) |key| {
        if (std.ascii.eqlIgnoreCase(key, name)) return 3;
    }
    if (std.ascii.eqlIgnoreCase(name, "Attempts") or std.ascii.eqlIgnoreCase(name, "Progress")) return 2;
    return if (name.len == 0) 1 else 0;
}

pub const context_headings = [_]Str{ "Applicability", "Recheck", "Next step", "Evidence", "Why", "Rationale" };

fn workStage(name: Str) enum { attempt, resolution, other } {
    if (std.ascii.eqlIgnoreCase(name, "Resolution")) return .resolution;
    if (name.len == 0 or std.ascii.eqlIgnoreCase(name, "Attempts") or std.ascii.eqlIgnoreCase(name, "Progress")) return .attempt;
    return .other;
}

pub fn selectPassage(arena: mem.Allocator, candidate: *const retrieval.Candidate, budget: usize, previous: ?Passage) !?Passage {
    const record = candidate.source.loaded;
    const stage = if (previous != null and record.taskHasStatus("CLOSED")) workStage(Record.headingName(previous.?.heading)) else .other;
    const covered: ?Locations.Span = if (previous) |p| .{ .heading = p.heading, .text = p.text } else null;
    var primary: ?Passage = null;
    var best: usize = 0;
    var has_body = false;
    for (record.sections) |section| {
        if (mem.startsWith(u8, section.heading, verification.heading_prefix)) continue;
        const name = section.baseHeading();
        const extra = for (context_headings) |heading| {
            if (std.ascii.eqlIgnoreCase(name, heading)) break true;
        } else false;
        if (extra) continue;
        const other_stage = switch (stage) {
            .attempt => workStage(name) == .resolution,
            .resolution => workStage(name) == .attempt,
            .other => false,
        };
        const heading = if (previous == null) section.heading else "";
        var paragraphs = section.paragraphs();
        while (paragraphs.next()) |text| {
            has_body = true;
            if (section.heading.len + text.len > budget) continue;
            if (previous) |first| if (mem.eql(u8, text, first.text)) continue;
            const coverage = candidate.locations.coverage(heading, text, if (other_stage) null else covered);
            if (previous != null and coverage.words == 0) continue;
            const weight: usize = switch (coverage.priority()) {
                .word => 4 + 4 * coverage.words + 8 * coverage.focused,
                .part => 4,
                .other => 0,
            };
            const score = weight + headingWeight(name);
            if (primary != null and score <= best) continue;
            primary = try .fromRecord(arena, record, section.heading, text);
            best = score;
        }
    }
    if (!has_body and previous == null and record.summary.title.len <= budget)
        return try Passage.fromRecord(arena, record, "", record.summary.title);
    return primary;
}

const SupportMask = u16;
const support_limit = @bitSizeOf(SupportMask);
const SupportWord = struct {
    hits: SupportMask = 0,
    capitalized: SupportMask = 0,
    inside: bool = false,
};
const SupportWords = std.StringArrayHashMapUnmanaged(SupportWord);
const word_score = 2 * Query.Weight.body;

const separators = " \t\r\n.,;:!?(){}[]'\"`/\\";

fn containsWord(text: Str, words: []const Str) bool {
    var tokens = mem.tokenizeAny(u8, text, separators);
    while (tokens.next()) |token| {
        for (words) |word| if (std.ascii.eqlIgnoreCase(token, word)) return true;
    }
    return false;
}

const Change = enum { none, revision, withdrawal };

fn reportedChange(title: Str, text: Str) Change {
    const sample = text[0..@min(text.len, 4096)];
    const withdrawals = &[_]Str{ "withdrew", "retracted", "revoked", "retired" };
    const revisions = &[_]Str{ "replaced", "supersedes", "superseding", "corrected" };
    const uncertain = &[_]Str{ "not", "never", "neither", "if", "would", "could", "suggested", "suggestion", "proposed", "proposal", "pending", "draft", "declined" };
    const change: Change = if (containsWord(sample, withdrawals) or containsWord(title, withdrawals))
        .withdrawal
    else if (containsWord(sample, revisions) or containsWord(title, revisions))
        .revision
    else
        return .none;
    if (containsWord(sample, uncertain) or containsWord(title, uncertain)) return .none;
    return change;
}

fn indexSupportWords(arena: mem.Allocator, postings: *SupportWords, locations: Locations, text: Str, bit: SupportMask) !u64 {
    var tokens = mem.tokenizeAny(u8, text[0..@min(text.len, 4096)], separators);
    var phrases: u64 = 0;
    var previous: u64 = 0;
    while (tokens.next()) |token| {
        const mask = locations.wordsIn(token).mask;
        const pair = (previous << 1) & mask;
        phrases |= pair | (pair >> 1);
        previous = mask;
        var buf: [64]u8 = undefined;
        if (mask != 0 or token.len < 4 or token.len > buf.len or Query.common(token)) continue;
        if (std.ascii.isDigit(token[0]) and !isIdentifier(token)) continue;
        const key = std.ascii.lowerString(&buf, token);
        const entry = try postings.getOrPut(arena, key);
        if (!entry.found_existing) {
            entry.key_ptr.* = try arena.dupe(u8, key);
            entry.value_ptr.* = .{};
        }
        entry.value_ptr.hits |= bit;
        if (std.ascii.isUpper(token[0])) {
            entry.value_ptr.capitalized |= bit;
            if (token.ptr != text.ptr) entry.value_ptr.inside = true;
        }
    }
    return phrases;
}

const Measurement = struct {
    value: Str,
    unit: Str,
    clock: bool,
};

fn measurement(text: Str) ?Measurement {
    var tokens = mem.tokenizeAny(u8, text[0..@min(text.len, 4096)], " \t\n\r,;!?()[]");
    var found: ?Measurement = null;
    while (tokens.next()) |value| {
        if (!std.ascii.isDigit(value[0])) continue;
        if (found != null) return null;
        const clock = mem.findScalar(u8, value, ':') != null;
        if (clock) {
            if (value.len != 5 or value[2] != ':') return null;
            if ((std.fmt.parseUnsigned(u8, value[0..2], 10) catch return null) >= 24) return null;
            if ((std.fmt.parseUnsigned(u8, value[3..], 10) catch return null) >= 60) return null;
        } else {
            if (value[value.len - 1] == '.' or mem.findNone(u8, value, "0123456789.") != null or mem.countScalar(u8, value, '.') > 1) return null;
        }
        const unit = mem.trimEnd(u8, tokens.next() orelse return null, ".");
        if (unit.len == 0 or Query.common(unit)) return null;
        for (unit) |letter| if (!std.ascii.isAlphabetic(letter)) return null;
        found = .{ .value = value, .unit = unit, .clock = clock };
    }
    return found;
}

const Hit = struct {
    candidate: *retrieval.Candidate,
    words: u64 = 0,
    phrases: u64 = 0,
    named_support: bool = false,
    text: Str = "",
    change: Change = .none,
    passage: Locations.Words = .{},
    score: usize,

    fn complementaryValues(a: Hit, b: Hit) bool {
        const av = measurement(a.text) orelse return false;
        const bv = measurement(b.text) orelse return false;
        return av.clock == bv.clock and mem.eql(u8, av.unit, bv.unit) and !mem.eql(u8, av.value, bv.value);
    }

    fn boostPhraseOrChange(self: *Hit, leader: Hit) void {
        if (self.candidate.kind() != leader.candidate.kind()) return;
        if (self.score + word_score >= leader.score and self.words & ~leader.words != 0 and
            leader.phrases & ~self.phrases == 0 and @popCount(self.phrases & ~leader.phrases) >= 2)
            self.score = leader.score + 1;
        if (leader.change != .none or self.change == .none) return;
        const shared: usize = @popCount(self.words & leader.words);
        const total = @popCount(leader.words);
        if (shared >= 2 and shared * 2 >= total and self.candidate.score + 3 * word_score >= leader.score) {
            self.score = leader.score + 1;
        } else if (self.change == .withdrawal and shared >= 3 and shared * 3 >= total) {
            self.score = @max(self.score, leader.score);
        }
    }

    fn support(self: *Hit, other: Hit, leader: Hit, named: bool) void {
        const extra: usize = @min(3, @popCount(other.words & ~self.words));
        if (extra == 0) return;
        const complementary = self.words & ~other.words != 0;
        var boosted = self.candidate.score + word_score * extra;
        if (named and complementary) {
            self.named_support = true;
            const coverage: usize = @popCount(self.words | other.words);
            boosted = @max(boosted, word_score * (coverage + 1));
        }
        boosted += @intFromBool(complementary);
        if ((self.words | other.words) & ~leader.words == 0) boosted = @min(boosted, leader.candidate.score);
        self.score = @max(self.score, boosted);
    }

    fn before(_: void, a: Hit, b: Hit) bool {
        if (a.score != b.score) return a.score > b.score;
        const direct = a.candidate.score == a.score;
        if (direct != (b.candidate.score == b.score)) return direct;
        return a.named_support and !b.named_support;
    }
};

fn isIdentifier(token: Str) bool {
    var letter = false;
    var digit = false;
    for (token) |c| {
        if (!std.ascii.isAlphanumeric(c)) return false;
        letter = letter or std.ascii.isAlphabetic(c);
        digit = digit or std.ascii.isDigit(c);
    }
    return letter and digit;
}

const IdentifierMask = u8;

fn identifierMask(text: Str, ids: []const Str) IdentifierMask {
    var tokens = mem.tokenizeAny(u8, text, separators);
    var mask: IdentifierMask = 0;
    while (tokens.next()) |token| {
        for (ids, 0..) |id, i| {
            if (std.ascii.eqlIgnoreCase(token, id)) mask |= @as(IdentifierMask, 1) << @intCast(i);
        }
    }
    return mask;
}

fn endpoint(mask: SupportMask, bridge: Str, hits: []const Hit) ?Hit {
    var found: ?Hit = null;
    var remaining = mask;
    while (remaining != 0) : (remaining &= remaining - 1) {
        const hit = hits[@ctz(remaining)];
        if (mem.eql(u8, hit.candidate.id, bridge)) continue;
        if (found != null or !Record.isEvidence(hit.candidate.kind())) return null;
        found = hit;
    }
    return found;
}

const EvidencePath = [3]*retrieval.Candidate;

fn findEvidencePath(db: *sql.sqlite3, project: Project, hits: []const Hit, postings: SupportWords, request: index.Query) !?EvidencePath {
    const arena = project.arena;
    var ids: [@bitSizeOf(IdentifierMask)]Str = undefined;
    var masks: [ids.len]SupportMask = undefined;
    var count: usize = 0;
    for (postings.keys(), postings.values()) |key, word| {
        if (@popCount(word.hits) > 2 or !isIdentifier(key)) continue;
        if (count == ids.len) return null;
        ids[count] = key;
        masks[count] = word.hits;
        count += 1;
    }
    if (count < 2) return null;
    var bridge_query = request;
    bridge_query.text = try mem.join(arena, " ", ids[0..count]);
    bridge_query.budget = .{ .recall = .{ .limit = support_limit } };
    bridge_query.max_hits = support_limit;
    const candidates = try index.matches(db, project, bridge_query, false);
    if (candidates.omitted != 0) return null;
    var best: ?EvidencePath = null;
    var strength: usize = 0;
    for (candidates.order) |bridge| {
        if (bridge.superseded_by.len != 0 or !Record.isEvidence(bridge.kind())) continue;
        const passage = try selectPassage(arena, bridge, request.budget.recall.max_bytes, null) orelse continue;
        const pair = identifierMask(passage.text, ids[0..count]);
        if (@popCount(pair) != 2) continue;
        const a = endpoint(masks[@ctz(pair)], bridge.id, hits) orelse continue;
        const b = endpoint(masks[@ctz(pair & (pair - 1))], bridge.id, hits) orelse continue;
        if (@popCount(a.words) < 2 or @popCount(b.words) < 2 or a.words & ~b.words == 0 or b.words & ~a.words == 0) continue;
        const union_words = a.words | b.words;
        const coverage: usize = @popCount(union_words);
        if (union_words & ~hits[0].words == 0 or coverage < @popCount(hits[0].words) or
            a.score + b.score < hits[0].score or coverage < strength) continue;
        if (coverage == strength) {
            best = null;
            continue;
        }
        strength = coverage;
        const a_first = if (a.score != b.score) a.score > b.score else @ctz(a.words) <= @ctz(b.words);
        best = if (a_first) .{ a.candidate, bridge, b.candidate } else .{ b.candidate, bridge, a.candidate };
    }
    return best;
}

fn promote(arena: mem.Allocator, ranked: *retrieval.Ranked, path: EvidencePath) !void {
    var order: std.ArrayList(*retrieval.Candidate) = try .initCapacity(arena, ranked.order.len + path.len);
    order.appendSliceAssumeCapacity(&path);
    outer: for (ranked.order) |candidate| {
        for (path) |chosen| if (mem.eql(u8, candidate.id, chosen.id)) continue :outer;
        order.appendAssumeCapacity(candidate);
    }
    for (ranked.deferred) |candidate| {
        if (mem.eql(u8, candidate.id, path[1].id)) {
            ranked.omitted -= 1;
            break;
        }
    }
    ranked.order = order.items;
}

const past = &[_]Str{ "before", "previous", "previously", "original", "historical", "formerly", "earlier", "old" };

fn allocation(hits: []const Hit) ?EvidencePath {
    var match: ?EvidencePath = null;
    for (hits) |rule| {
        if (!containsWord(rule.text, &.{ "equally", "evenly" }) or containsWord(rule.text, past)) continue;
        if (containsWord(rule.text, &.{ "not", "never", "no", "if", "would", "proposed" }) or mem.findAny(u8, rule.text, "0123456789") != null) continue;
        const scope = rule.passage.mask;
        if (@popCount(scope) < @popCount(hits[0].passage.mask)) continue;
        for (hits) |total| {
            if (!containsWord(total.text, &.{"total"}) or containsWord(total.text, past)) continue;
            const amount = measurement(total.text) orelse continue;
            if (amount.clock) continue;
            const numerator = total.passage.mask;
            if (numerator & ~scope != 0 or numerator == scope) continue;
            for (hits) |count| {
                const denominator = count.passage.mask;
                if (numerator | denominator != scope or numerator & ~denominator == 0 or @popCount(numerator & denominator) < 3) continue;
                const quantity = measurement(count.text) orelse continue;
                if (quantity.clock or containsWord(count.text, past)) continue;
                if (match != null) return null;
                match = .{ total.candidate, rule.candidate, count.candidate };
            }
        }
    }
    return match;
}

fn rankSupport(db: *sql.sqlite3, project: Project, order: []*retrieval.Candidate, request: index.Query) !?EvidencePath {
    const query = request.text.?;
    const arena = project.arena;
    var n: usize = 0;
    for (order[0..@min(order.len, support_limit)]) |candidate| {
        if (candidate.priority != .exact or !candidate.matched_text or candidate.superseded_by.len != 0) break;
        n += 1;
    }
    if (n < 2) return null;
    var hits: [support_limit]Hit = undefined;
    var postings: SupportWords = .empty;
    const historical = containsWord(query, past);
    const leader = order[0];
    for (order[0..n], hits[0..n], 0..) |candidate, *hit, i| {
        hit.* = .{ .candidate = candidate, .score = candidate.score };
        const passage = try selectPassage(arena, candidate, request.budget.recall.max_bytes, null) orelse continue;
        const title = candidate.source.loaded.summary.title;
        hit.text = passage.text;
        hit.passage = candidate.locations.wordsIn(passage.text);
        hit.words = candidate.locations.wordsIn(title).mask | hit.passage.mask;
        if (hit.words == 0) continue;
        const bit = @as(SupportMask, 1) << @intCast(i);
        hit.phrases = try indexSupportWords(arena, &postings, candidate.locations, title, bit);
        if (title.ptr != passage.text.ptr)
            hit.phrases |= try indexSupportWords(arena, &postings, candidate.locations, passage.text, bit);
        if (!historical and Record.isEvidence(candidate.kind())) hit.change = reportedChange(title, passage.text);
        if (i != 0) hit.boostPhraseOrChange(hits[0]);
    }
    if (hits[0].words == 0) return null;
    if (Record.isEvidence(leader.kind())) {
        if (try findEvidencePath(db, project, hits[0..n], postings, request)) |path| return path;
    }
    const measurements = !historical and containsWord(query, &.{ "many", "much", "long" }) and for (hits[0..n]) |hit| {
        const c = hit.candidate;
        if (hit.change != .none or !Record.isEvidence(c.kind()) or c.links.len != 0 or c.referenced or c.conflicts_with != null) break false;
    } else true;
    if (measurements and containsWord(query, &.{ "each", "per" }))
        if (allocation(hits[0..n])) |path| return path;
    var pair: ?EvidencePath = null;
    var ambiguous = false;
    var shared = mem.zeroes([support_limit][support_limit]u8);
    for (postings.values()) |word| {
        if (n < 3) break;
        const named = word.inside and word.capitalized == word.hits;
        if (@popCount(word.hits) > @as(usize, if (named) 3 else 2)) continue;
        var left = word.hits;
        while (left != 0) {
            const a = &hits[@ctz(left)];
            left &= left - 1;
            var right = left;
            while (right != 0) : (right &= right - 1) {
                const b = &hits[@ctz(right)];
                if (measurements and a.candidate != leader and @popCount(word.hits) == 2 and a.passage.mask == b.passage.mask and @popCount(a.passage.mask & hits[0].words) >= 3) {
                    const count = &shared[@ctz(word.hits)][@ctz(right)];
                    count.* +|= 1;
                    if (count.* == 2 and a.complementaryValues(b.*)) {
                        if (pair != null) ambiguous = true;
                        pair = .{ leader, a.candidate, b.candidate };
                    }
                }
                if (@popCount(a.words ^ b.words) < 2 or (!named and a.candidate.score == b.candidate.score)) continue;
                a.support(b.*, hits[0], named);
                b.support(a.*, hits[0], named);
            }
        }
    }
    if (!ambiguous and pair != null) return pair;
    mem.sort(Hit, hits[0..n], {}, Hit.before);
    for (hits[0..n], order[0..n]) |hit, *candidate| candidate.* = hit.candidate;

    const first = hits[0];
    if (@popCount(first.passage.mask) < 2) return null;
    var best: usize = 0;
    for (hits[1..n], 1..) |hit, i| {
        if (hit.score != first.score) break;
        if (hit.candidate.score != first.candidate.score or hit.candidate.kind() != first.candidate.kind()) continue;
        if (hit.words != first.words or hit.passage.mask != first.passage.mask) continue;
        if (hit.passage.spread < hits[best].passage.spread) best = i;
    }
    if (best != 0) mem.rotate(*retrieval.Candidate, order[0 .. best + 1], best);
    return null;
}

fn expanded(db: *sql.sqlite3, project: Project, request: index.Query) !retrieval.Ranked {
    var query = request;
    query.text = try recall_query.normalize(project.arena, request.text.?);
    const cache = @import("RankingCache.zig").init(db, project, query) catch null;
    if (cache) |c| if (c.load() catch null) |result| return result;
    query.budget.recall.limit = @max(query.budget.recall.limit, support_limit);
    var ranked = try index.matches(db, project, query, false);
    const path = if (mem.findAny(u8, query.text.?, " \t") != null) try rankSupport(db, project, ranked.order, query) else null;
    if (path) |evidence| try promote(project.arena, &ranked, evidence);
    recall_query.refine(&ranked);
    const budget = request.budget.recall;
    if (request.kind == null and request.tag == null and request.status == null and !budget.connected) {
        ranked.linked = try @import("linked.zig").find(db, project.arena, ranked, budget.limit);
        if (budget.expand and budget.max_bytes != 0 and ranked.hasOverlap(budget.limit))
            ranked.leads = try @import("leads.zig").find(db, project.arena, ranked, budget);
    }
    if (cache) |c| if (path == null) c.save(ranked) catch {};
    return ranked;
}

pub fn collect(project: Project, query: index.Query) !retrieval.Ranked {
    if (query.budget == .recall and query.file == null and query.text != null)
        return sync.query(retrieval.Ranked, project, expanded, .{ project, query });
    return index.collect(project, query);
}

fn expectEvidence(question: Str, notes: []const Str, required: []const usize) !void {
    var tmp: @import("../testing/TestProject.zig") = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const ids = try project.arena.alloc(Str, notes.len);
    for (notes, ids) |text, *id| {
        id.* = (try project.createRecord(null, "Report", .fact, try project.arena.print("\n{s}\n", .{text}))).id;
    }
    _ = try sync.refresh(project, &.{});
    const ranked = try collect(project, .{ .text = question, .budget = .{ .recall = .{ .limit = 3 } } });
    for (required) |i| {
        for (ranked.order[0..@min(3, ranked.order.len)]) |candidate| {
            if (mem.eql(u8, ids[i], candidate.id)) break;
        } else return error.MissingEvidence;
    }
}

test "a quantity question keeps compatible observations together" {
    const question = "How many minutes elapsed during the Orion warehouse restart in March?";
    try expectEvidence(question, &.{
        "The March Orion warehouse restart has a five minute target.",
        "The February Orion warehouse restart lasted 23 minutes.",
        "The March Orion warehouse migration took 48 minutes.",
        "At 14:02 UTC the March Orion warehouse failover rehearsal began.",
        "At 14:16 UTC the March Vega warehouse restart ended.",
        "The March Orion warehouse failover rehearsal finished at 14:19 UTC.",
    }, &.{ 3, 5 });
    try expectEvidence(question, &.{
        "The March Orion warehouse restart has a five minute target.",
        "The March Orion warehouse restart began at 11:20.",
        "The Orion warehouse restart ended at 11:41 in March.",
        "The March Orion warehouse field manual includes 14 illustrations.",
        "The March Orion warehouse field manual includes 19 definitions.",
    }, &.{ 1, 2 });
}

test "equal shares need a total, a rule and a current count for the same scope" {
    try expectEvidence("How much bandwidth does each North data center in the Atlas cluster receive?", &.{
        "The Atlas cluster has 6 North data centers.",
        "The Atlas cluster divides its North bandwidth evenly among North data centers.",
        "Each South data center has 20 units of bandwidth in the Atlas cluster.",
        "The Atlas cluster has 90 units of North bandwidth in total.",
        "The Atlas cluster previously had 5 North data centers.",
        "Each North data center in the Titan cluster gets 12 units of bandwidth.",
    }, &.{ 0, 1, 3 });
}

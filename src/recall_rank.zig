const std = @import("std");
const mem = std.mem;
const Record = @import("Record.zig");
const Project = @import("Project.zig");
const index = @import("index.zig");
const sql = @import("sqlite");
const sync = @import("sync.zig");
const retrieval = @import("retrieval.zig");
const recall_query = @import("recall_query.zig");
const Query = @import("ContextQuery.zig");
const Locations = Query.Locations;
const verification = @import("verification.zig");
const Str = []const u8;
const Passage = retrieval.Passage;

fn headingWeight(name: Str) usize {
    for ([_]Str{ "Decision", "Findings", "Observation", "Resolution", "Cause" }) |key| {
        if (std.ascii.eqlIgnoreCase(key, name)) return 3;
    }
    if (std.ascii.eqlIgnoreCase(name, "Attempts") or std.ascii.eqlIgnoreCase(name, "Progress")) return 2;
    return if (name.len == 0) 1 else 0;
}

pub const context_headings = [_]Str{ "Applicability", "Recheck when", "Next step", "Evidence", "Why", "Rationale" };

fn workStage(name: Str) enum { attempt, resolution, other } {
    if (std.ascii.eqlIgnoreCase(name, "Resolution")) return .resolution;
    if (name.len == 0 or std.ascii.eqlIgnoreCase(name, "Attempts") or std.ascii.eqlIgnoreCase(name, "Progress")) return .attempt;
    return .other;
}

pub fn selectPassage(arena: mem.Allocator, candidate: *const retrieval.Candidate, budget: usize, previous: ?Passage) !?Passage {
    const record = candidate.source.loaded;
    const stage = if (previous != null and record.workHasStatus("CLOSED")) workStage(Record.headingName(previous.?.heading)) else .other;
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

const Hit = struct {
    candidate: *retrieval.Candidate,
    words: u64 = 0,
    phrases: u64 = 0,
    named_support: bool = false,
    change: Change = .none,
    passage: Locations.Words = .{},
    score: usize,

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

fn findEvidencePath(db: *sql.sqlite3, project: Project, hits: []const Hit, postings: SupportWords, budget: usize) !?EvidencePath {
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
    const candidates = try index.matches(db, project, .{
        .text = try mem.join(arena, " ", ids[0..count]),
        .budget = .{ .recall = .{ .limit = support_limit } },
        .max_hits = support_limit,
    }, false);
    if (candidates.omitted != 0) return null;
    var best: ?EvidencePath = null;
    var strength: usize = 0;
    for (candidates.order) |bridge| {
        if (bridge.superseded_by.len != 0 or !Record.isEvidence(bridge.kind())) continue;
        const passage = try selectPassage(arena, bridge, budget, null) orelse continue;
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

fn rankSupport(db: *sql.sqlite3, project: Project, ranked: *retrieval.Ranked, budget: usize, query: Str) !void {
    const arena = project.arena;
    const order = ranked.order;
    var n: usize = 0;
    for (order[0..@min(order.len, support_limit)]) |candidate| {
        if (candidate.priority != .exact or !candidate.matched_text or candidate.superseded_by.len != 0) break;
        n += 1;
    }
    if (n < 2) return;
    var hits: [support_limit]Hit = undefined;
    var postings: SupportWords = .empty;
    const historical = containsWord(query, &.{ "before", "previous", "original", "historical", "formerly", "earlier", "old" });
    const leader = order[0];
    for (order[0..n], hits[0..n], 0..) |candidate, *hit, i| {
        hit.* = .{ .candidate = candidate, .score = candidate.score };
        const passage = try selectPassage(arena, candidate, budget, null) orelse continue;
        const title = candidate.source.loaded.summary.title;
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
    if (hits[0].words == 0) return;
    if (Record.isEvidence(leader.kind())) {
        if (try findEvidencePath(db, project, hits[0..n], postings, budget)) |path| return promote(arena, ranked, path);
    }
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
                if (@popCount(a.words ^ b.words) < 2 or (!named and a.candidate.score == b.candidate.score)) continue;
                a.support(b.*, hits[0], named);
                b.support(a.*, hits[0], named);
            }
        }
    }
    mem.sort(Hit, hits[0..n], {}, Hit.before);
    for (hits[0..n], order[0..n]) |hit, *candidate| candidate.* = hit.candidate;

    const first = hits[0];
    if (@popCount(first.passage.mask) < 2) return;
    var best: usize = 0;
    for (hits[1..n], 1..) |hit, i| {
        if (hit.score != first.score) break;
        if (hit.candidate.score != first.candidate.score or hit.candidate.kind() != first.candidate.kind()) continue;
        if (hit.words != first.words or hit.passage.mask != first.passage.mask) continue;
        if (hit.passage.spread < hits[best].passage.spread) best = i;
    }
    if (best != 0) mem.rotate(*retrieval.Candidate, order[0 .. best + 1], best);
}

fn expanded(db: *sql.sqlite3, project: Project, text: Str, window: retrieval.RecallBudget, budget: usize) !retrieval.Ranked {
    const normalized = try recall_query.normalize(project.arena, text);
    var ranked = try index.matches(db, project, .{
        .text = normalized,
        .budget = .{ .recall = .{ .limit = @max(window.limit, support_limit), .connected = window.connected } },
    }, false);
    if (mem.findAny(u8, normalized, " \t") != null) try rankSupport(db, project, &ranked, budget, normalized);
    recall_query.refine(&ranked);
    return ranked;
}

pub fn collect(project: Project, text: ?Str, file: ?Str, window: retrieval.RecallBudget, budget: usize) !retrieval.Ranked {
    if (file == null) {
        if (text) |prompt| return sync.query(retrieval.Ranked, project, expanded, .{ project, prompt, window, budget });
    }
    return index.collect(project, .{ .text = text, .file = file, .budget = .{ .recall = window } });
}

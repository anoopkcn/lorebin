const std = @import("std");
const mem = std.mem;
const Record = @import("Record.zig");
const Project = @import("Project.zig");
const index = @import("index.zig");
const retrieval = @import("retrieval.zig");
const Query = @import("ContextQuery.zig");
const Locations = Query.Locations;
const verification = @import("verification.zig");
const evidence = @import("evidence.zig");
const List = @import("List.zig");
const Str = []const u8;
const Passage = retrieval.Passage;

const Kind = Record.Kind;

pub const Options = struct {
    max_bytes: usize = 2400,
    limit: usize = 3,
    comparison: evidence.Options = .{},
};

const Sources = struct {
    links: []const Record.Link,

    pub fn jsonStringify(sources: Sources, writer: *std.json.Stringify) !void {
        try writer.beginArray();
        for (sources.links) |link| try writer.write(link.target);
        try writer.endArray();
    }
};

const Match = struct {
    record: Record.Summary,
    kind: Kind,
    subject: ?Str,
    conditions: []const Record.model.Condition,
    content: Record.Content,
    superseded_by: []const Str,
    sources: Sources,
    passages: []const Passage,
    omitted_context: bool,
    check: evidence.Assessment,
};

pub const Result = struct {
    empty_store: bool,
    matches: []const Match,
    omitted: usize,
    correction: ?retrieval.Correction = null,

    pub fn print(result: Result, arena: mem.Allocator, list: *List) !void {
        const w = list.term.writer;
        if (result.correction) |fix| try list.correction(fix);
        if (result.empty_store) return w.writeAll("No recorded engineering memory in this checkout.\n");
        if (result.matches.len == 0 and result.omitted == 0) return w.writeAll("No relevant engineering memory found.\n");
        list.spaced = true;
        list.shared_paths = result.matches.len > 1;
        var all_unverified = true;
        for (result.matches) |match| {
            if (match.record.conflicts_with != null or match.superseded_by.len != 0) list.shared_paths = false;
            if (match.check.status != .unverified) all_unverified = false;
        }
        const shared_verification = list.shared_paths and all_unverified;
        for (result.matches) |match| {
            const record = match.record;
            try list.details(arena, record, match);
            try list.replacements(match.superseded_by);
            try list.passages(record, match.passages, match.omitted_context);
            if (!shared_verification) try list.assessment(arena, match.check);
            try list.links(match.sources.links);
            if (!list.shared_paths) try list.field("Path", try arena.print("{s}:{d}", .{ record.path, match.passages[0].line }));
        }
        if (list.shared_paths) try list.pathTemplate();
        if (shared_verification) try list.field("Verification", "All results unverified");
        try list.omitted(result.omitted, .record, true);
    }
};

fn headingWeight(name: Str) usize {
    for ([_]Str{ "Decision", "Findings", "Observation", "Resolution", "Cause" }) |key| {
        if (std.ascii.eqlIgnoreCase(key, name)) return 3;
    }
    if (std.ascii.eqlIgnoreCase(name, "Attempts") or std.ascii.eqlIgnoreCase(name, "Progress")) return 2;
    return if (name.len == 0) 1 else 0;
}

const context_headings = [_]Str{ "Applicability", "Recheck when", "Next step", "Evidence", "Why", "Rationale" };

pub const Context = struct {
    passages: []const Passage,
    omitted: bool,

    pub fn collect(arena: mem.Allocator, record: Record, primary: Passage, remaining: *usize, mode: enum { recall, review }) !Context {
        var passages: std.ArrayList(Passage) = .empty;
        try passages.append(arena, primary);
        var omitted = false;
        for (context_headings) |heading| {
            if (mode == .recall and record.content == .decision and mem.eql(u8, heading, "Recheck when")) continue;
            if (record.workHasStatus("CLOSED") and mem.eql(u8, heading, "Next step")) continue;
            for (record.sections) |section| {
                if (!std.ascii.eqlIgnoreCase(section.baseHeading(), heading)) continue;
                var paragraphs = section.paragraphs();
                const text = paragraphs.next() orelse continue;
                const passage = try Passage.fromRecord(arena, &record, section.heading, text);
                if (passage.line == primary.line) continue;
                if (passage.size() > remaining.*) {
                    omitted = true;
                    continue;
                }
                remaining.* -= passage.size();
                try passages.append(arena, passage);
            }
        }
        return .{ .passages = passages.items, .omitted = omitted };
    }
};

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
                .word => 4 + 4 * coverage.words,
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

pub fn excerpt(arena: mem.Allocator, text: Str, bytes: usize, keep: enum { start, end }) !Str {
    if (text.len <= bytes) return text;
    const whitespace = " \t\r\n";
    if (keep == .start) {
        var end = bytes;
        while (end > bytes / 2 and !std.ascii.isWhitespace(text[end])) end -= 1;
        if (end == bytes / 2) end = bytes;
        while (end > 0 and text[end] & 0xc0 == 0x80) end -= 1;
        return arena.print("{s} ...", .{mem.trimEnd(u8, text[0..end], whitespace)});
    }
    var start = text.len - bytes;
    while (start < text.len - bytes / 2 and !std.ascii.isWhitespace(text[start - 1])) start += 1;
    if (start == text.len - bytes / 2) start = text.len - bytes;
    while (start < text.len and text[start] & 0xc0 == 0x80) start += 1;
    return arena.print("... {s}", .{mem.trimStart(u8, text[start..], whitespace)});
}

pub fn isEmpty(project: Project) !bool {
    return (try index.list(project, .{ .limit = 1 })).len == 0;
}

const SupportMask = u16;
const support_limit = @bitSizeOf(SupportMask);
const SupportWord = struct {
    hits: SupportMask = 0,
    capitalized: SupportMask = 0,
    inside: bool = false,
};
const SupportWords = std.StringHashMapUnmanaged(SupportWord);

fn indexSupportWords(arena: mem.Allocator, postings: *SupportWords, locations: Locations, text: Str, bit: SupportMask) !void {
    var tokens = mem.tokenizeAny(u8, text[0..@min(text.len, 4096)], " \t\r\n.,;:!?(){}[]'\"`/\\");
    while (tokens.next()) |token| {
        var buf: [64]u8 = undefined;
        if (token.len < 4 or token.len > buf.len or std.ascii.isDigit(token[0]) or
            locations.wordsIn(token).mask != 0 or Query.common(token)) continue;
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
}

fn rankSupport(arena: mem.Allocator, order: []*retrieval.Candidate, budget: usize) !void {
    var n: usize = 0;
    for (order[0..@min(order.len, support_limit)]) |candidate| {
        if (candidate.priority != .exact or !candidate.matched_text or candidate.superseded_by.len != 0) break;
        n += 1;
    }
    if (n < 2) return;
    const Hit = struct {
        candidate: *retrieval.Candidate,
        words: u64 = 0,
        passage: Locations.Words = .{},
        score: usize,

        fn support(self: *@This(), other: @This(), leader: @This(), named: bool) void {
            const extra: usize = @min(3, @popCount(other.words & ~self.words));
            if (extra == 0) return;
            const complementary = self.words & ~other.words != 0;
            var boosted = self.candidate.score + 2 * Query.Weight.body * extra;
            if (named and complementary) {
                const coverage: usize = @popCount(self.words | other.words);
                boosted = @max(boosted, 2 * Query.Weight.body * (coverage + 1));
            }
            boosted += @intFromBool(complementary);
            if ((self.words | other.words) & ~leader.words == 0) boosted = @min(boosted, leader.candidate.score);
            self.score = @max(self.score, boosted);
        }

        fn before(_: void, a: @This(), b: @This()) bool {
            return a.score > b.score;
        }
    };
    var hits: [support_limit]Hit = undefined;
    var postings: SupportWords = .empty;
    for (order[0..n], hits[0..n], 0..) |candidate, *hit, i| {
        hit.* = .{ .candidate = candidate, .score = candidate.score };
        const passage = try selectPassage(arena, candidate, budget, null) orelse continue;
        const title = candidate.source.loaded.summary.title;
        hit.passage = candidate.locations.wordsIn(passage.text);
        hit.words = candidate.locations.wordsIn(title).mask | hit.passage.mask;
        if (hit.words == 0 or n < 3) continue;
        const bit = @as(SupportMask, 1) << @intCast(i);
        try indexSupportWords(arena, &postings, candidate.locations, title, bit);
        try indexSupportWords(arena, &postings, candidate.locations, passage.text, bit);
    }
    if (hits[0].words == 0) return;
    var iter = postings.valueIterator();
    while (iter.next()) |word| {
        if (@popCount(word.hits) != 2) continue;
        const a = &hits[@ctz(word.hits)];
        const b = &hits[support_limit - 1 - @clz(word.hits)];
        const named = word.inside and word.capitalized == word.hits;
        if (@popCount(a.words ^ b.words) < 2 or (!named and a.candidate.score == b.candidate.score)) continue;
        a.support(b.*, hits[0], named);
        b.support(a.*, hits[0], named);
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

pub fn recall(project: Project, env: *const std.process.Environ.Map, text: ?Str, file: ?Str, options: Options, brief: bool) !Result {
    const arena = project.arena;
    const expand = file == null and text != null and mem.findAny(u8, text.?, " \t") != null;
    const limit = if (expand) @max(options.limit, support_limit) else options.limit;
    const ranked = try index.collect(project, .{ .text = text, .file = file, .budget = .{ .recall = limit } });
    if (expand) try rankSupport(arena, ranked.order, options.max_bytes);
    var remaining = options.max_bytes;
    const Selection = struct { candidate: *const retrieval.Candidate, primary: Passage, omit_recheck: bool };
    var selected: std.ArrayList(Selection) = .empty;
    var bases: std.ArrayList(evidence.Baseline) = .empty;
    for (ranked.order[0..@min(ranked.order.len, options.limit)]) |candidate| {
        const record = candidate.source.loaded;
        const summarize = brief and record.content == .observation and record.content.observation.metrics.len != 0;
        var primary = try selectPassage(arena, candidate, if (summarize) std.math.maxInt(usize) else remaining, null) orelse continue;
        if (summarize and primary.text.ptr != record.summary.title.ptr) primary.text = try excerpt(arena, primary.text, 96, .start);
        if (primary.size() > remaining) continue;
        remaining -= primary.size();
        const recheck = if (record.content == .decision) record.content.decision.recheck orelse "" else "";
        const omit_recheck = recheck.len > remaining;
        if (!omit_recheck) remaining -= recheck.len;
        try selected.append(arena, .{ .candidate = candidate, .primary = primary, .omit_recheck = omit_recheck });
        try bases.append(arena, try .fromRecord(arena, record.*));
    }
    const checks = try evidence.assess(project, env, bases.items, options.comparison);
    const matches = try arena.alloc(Match, selected.items.len);
    for (matches, selected.items, checks) |*match, item, check| {
        const candidate = item.candidate;
        const record = candidate.source.loaded;
        const context = try Context.collect(arena, record.*, item.primary, &remaining, .recall);
        var sources: std.ArrayList(Record.Link) = .empty;
        for (candidate.links) |link| {
            if (link.kind == .SOURCE or link.kind == .@"BASED-ON" or link.kind == .@"DERIVED-FROM") try sources.append(arena, link);
        }
        match.* = .{
            .record = record.summary.withConflict(candidate.conflicts_with),
            .kind = record.summary.type,
            .subject = record.subject,
            .conditions = record.conditions,
            .content = record.content.preview(0),
            .superseded_by = candidate.superseded_by,
            .sources = .{ .links = sources.items },
            .passages = context.passages,
            .omitted_context = context.omitted or item.omit_recheck,
            .check = check,
        };
        if (item.omit_recheck) match.content.decision.recheck = null;
    }
    if (!brief) for (matches, selected.items) |*match, item| {
        if (item.candidate.locations.terms.items.len == 0) continue;
        const extra = try selectPassage(arena, item.candidate, std.math.maxInt(usize), item.primary) orelse continue;
        if (extra.size() > remaining) {
            match.omitted_context = true;
            continue;
        }
        remaining -= extra.size();
        match.passages = try mem.concat(arena, Passage, &.{ &.{ item.primary, extra }, match.passages[1..] });
    };
    return .{
        .empty_store = ranked.order.len == 0 and try isEmpty(project),
        .matches = matches,
        .omitted = ranked.omitted + ranked.order.len - matches.len,
        .correction = ranked.correction,
    };
}

const std = @import("std");
const mem = std.mem;
const ascii = std.ascii;
const Record = @import("../model/Record.zig");
const Replacements = @import("../engine/Replacements.zig");
const sync = @import("sync.zig");
const ContextQuery = @import("ContextQuery.zig");
const Str = []const u8;

pub const Origin = struct { id: Str, root: Str, local: bool };

pub const Edge = struct {
    source: Str,
    relation: Str,
    target: Str,
    properties: Record.LinkProperties = .{},

    pub fn jsonStringify(edge: Edge, writer: *std.json.Stringify) !void {
        if (edge.properties.hasFlags() or edge.properties.revision != null) {
            try writer.write(.{ .source = edge.source, .relation = edge.relation, .target = edge.target, .properties = edge.properties });
        } else try writer.write(.{ .source = edge.source, .relation = edge.relation, .target = edge.target });
    }

    pub fn describe(edge: Edge, arena: mem.Allocator) !Str {
        const target = try edge.properties.describe(arena, edge.target);
        return arena.print("{s} {s} {s}", .{ edge.source, edge.relation, target });
    }
};

pub const LinkedMatch = struct {
    record: Record.Summary,
    via: Edge,
    superseded_by: []const Str,
    summary: ?Str,
};

pub const Lead = struct {
    record: Record.Summary,
    seed: Str,
    terms: []const Str,
    passage: ?Passage,
};

pub const Candidate = struct {
    id: Str,
    revision: Str,
    statement: Str,
    created: Str,
    project: ?*const Origin = null,
    files: []const Str,
    tags: []const Str,
    links: []const Record.Link,
    source: union(enum) {
        loaded: *const Record,
        pending: struct { doc: i64, estimate: ContextQuery.preview.Estimate, kind: Record.Kind },
    },
    without_content: ?struct { doc: i64, record: *Record } = null,
    priority: ContextQuery.MatchPriority = .none,
    score: usize = 0,
    overlap: f64 = 1,
    shared_fields: usize = 0,
    locations: ContextQuery.Locations = .{},
    direct: bool = false,
    matched_text: bool = false,
    missing_pair: bool = false,
    missing_focus: bool = false,
    referenced: bool = false,
    conflicts_with: ?Str = null,
    superseded_by: []const Str = &.{},
    reasons: std.ArrayList(Str) = .empty,

    pub fn loaded(record: *const Record) Candidate {
        return .{
            .id = record.summary.id,
            .revision = record.summary.revision,
            .statement = record.statement.bytes,
            .created = record.summary.created,
            .files = record.files,
            .tags = record.tags,
            .links = record.links,
            .source = .{ .loaded = record },
        };
    }

    fn loadContent(c: *Candidate, arena: mem.Allocator, reader: ?Reader) !void {
        const missing = c.without_content orelse return;
        try reader.?.rows.readContent(arena, missing.doc, missing.record);
        c.without_content = null;
    }

    fn textOnly(c: Candidate) bool {
        return c.matched_text and (c.priority == .text or c.priority == .exact);
    }

    pub fn kind(c: Candidate) Record.Kind {
        return switch (c.source) {
            .loaded => |record| record.summary.type,
            .pending => |row| row.kind,
        };
    }

    pub fn recallOrder(_: void, a: *const Candidate, b: *const Candidate) bool {
        if (a.priority != b.priority or a.score != b.score) return before({}, a, b);
        if ((a.superseded_by.len == 0) != (b.superseded_by.len == 0)) return a.superseded_by.len == 0;
        if ((a.kind() == .task) != (b.kind() == .task)) return b.kind() == .task;
        if (a.shared_fields != b.shared_fields) return a.shared_fields > b.shared_fields;
        if (!mem.eql(u8, a.created, b.created)) return mem.lessThan(u8, b.created, a.created);
        if (a.project != b.project) return before({}, a, b);
        return mem.lessThan(u8, a.id, b.id);
    }

    fn before(_: void, a: *const Candidate, b: *const Candidate) bool {
        if (a.priority != b.priority) return @backingInt(a.priority) < @backingInt(b.priority);
        if (a.score != b.score) return a.score > b.score;
        if (a.project != b.project and a.project.?.local != b.project.?.local) return a.project.?.local;
        if (a.shared_fields != b.shared_fields) return a.shared_fields > b.shared_fields;
        if (a.project != b.project) return mem.lessThan(u8, a.project.?.id, b.project.?.id);
        const order = mem.order(u8, a.created, b.created);
        if (order != .eq) return order == .lt;
        return mem.lessThan(u8, a.id, b.id);
    }
};

pub const Passage = struct {
    heading: Str,
    text: Str,
    line: usize,

    pub fn fromRecord(arena: mem.Allocator, record: *const Record, heading: Str, text: Str) !Passage {
        const start = try passageStart(arena, record, text);
        return .{ .heading = heading, .text = text, .line = 1 + mem.countScalar(u8, record.text[0..start], '\n') };
    }

    pub fn size(passage: Passage) usize {
        return passage.heading.len + passage.text.len;
    }
};

const Choice = struct {
    heading: Str,
    text: Str,
    priority: ContextQuery.Locations.Priority,
    fits: bool = false,
};

pub const Match = struct {
    project: ?*const Origin,
    record: Record.Summary,
    locations: ContextQuery.Locations = .{},
    reasons: []const Str,
    passages: []const Passage,

    pub fn jsonStringify(m: Match, writer: *std.json.Stringify) !void {
        if (m.project) |p| return writer.write(.{ .project = p, .record = m.record, .reasons = m.reasons, .passages = m.passages });
        return writer.write(.{ .record = m.record, .reasons = m.reasons, .passages = m.passages });
    }
};

pub const default_recall_bytes = 2400;
pub const RecallBudget = struct {
    limit: usize,
    max_bytes: usize = default_recall_bytes,
    connected: bool = false,
    expand: bool = false,
    reuse_ranking: bool = false,
};
pub const Budget = union(enum) { passage_bytes: usize, titles: usize, recall: RecallBudget };
pub const Correction = ContextQuery.Correction;
pub const Result = struct { matches: []Match, omitted: usize, correction: ?Correction = null };

fn shared(left: []const Str, right: []const Str, skip: ?Str) ?Str {
    for (left) |item| {
        if (skip != null and mem.eql(u8, skip.?, item)) continue;
        for (right) |other| if (mem.eql(u8, item, other)) return item;
    }
    return null;
}

pub const Candidates = std.StringArrayHashMapUnmanaged(Candidate);

pub const Reader = struct {
    has_links: bool = true,
    rows: sync.metadata.Reader,
    scorer: *ContextQuery.Scorer,
};

pub const Ranked = struct {
    order: []*Candidate,
    omitted: usize,
    deferred: []const *Candidate = &.{},
    correction: ?Correction = null,
    linked: []const LinkedMatch = &.{},
    leads: []const Lead = &.{},
    unmatched: []const Str = &.{},

    pub fn hasOverlap(ranked: Ranked, limit: usize) bool {
        const min_overlap = 0.18;
        for (ranked.order[0..@min(ranked.order.len, limit)]) |candidate| {
            if (candidate.overlap >= min_overlap and !candidate.missing_pair) return true;
        }
        return false;
    }

    pub fn weak(ranked: Ranked, limit: usize) bool {
        if (ranked.order.len == 0) return false;
        if (!ranked.hasOverlap(limit)) return true;
        for (ranked.order[0..@min(ranked.order.len, limit)]) |candidate| {
            if (!candidate.missing_focus) return false;
        }
        return true;
    }
};

pub const Group = struct { project: Origin, ranked: Ranked };

fn commonCorrection(groups: []const Group) ?Correction {
    var correction: ?Correction = null;
    for (groups) |group| {
        if (group.ranked.order.len == 0 and group.ranked.omitted == 0) continue;
        const next = group.ranked.correction orelse return null;
        if (correction) |first| if (!mem.eql(u8, first.to, next.to)) return null;
        correction = next;
    }
    return correction;
}

pub fn merge(arena: mem.Allocator, groups: []const Group, budget: Budget) !Result {
    const correction = commonCorrection(groups);
    var order: std.ArrayList(*Candidate) = .empty;
    var omitted: usize = 0;
    for (groups) |*group| {
        if (correction == null and group.ranked.correction != null) continue;
        for (group.ranked.order) |candidate| candidate.project = &group.project;
        try order.appendSlice(arena, group.ranked.order);
        omitted += group.ranked.omitted;
    }
    if (groups.len > 1) mem.sort(*Candidate, order.items, {}, Candidate.before);
    return assemble(arena, .{ .order = order.items, .omitted = omitted, .correction = correction }, budget);
}

fn bestPrefix(order: []*Candidate, limit: usize, comptime before: fn (void, *const Candidate, *const Candidate) bool) void {
    if (limit == 0) return;
    if (limit >= order.len or limit > 32 or order.len < 128) return mem.sort(*Candidate, order, {}, before);
    const top = order[0..limit];
    mem.sort(*Candidate, top, {}, before);
    for (order[limit..]) |*slot| {
        if (!before({}, slot.*, top[limit - 1])) continue;
        const candidate = slot.*;
        slot.* = top[limit - 1];
        var i = limit - 1;
        while (i > 0 and before({}, candidate, top[i - 1])) : (i -= 1) top[i] = top[i - 1];
        top[i] = candidate;
    }
}

pub fn rank(arena: mem.Allocator, entries: Candidates, replacements: Replacements, file: ?Str, budget: Budget, reader: ?Reader, single: bool) !Ranked {
    const candidates = entries.values();
    var anchor: ?*Candidate = null;
    for (candidates) |*candidate| {
        candidate.matched_text = candidate.priority != .none;
        if (replacements.conflicts.count() != 0) candidate.conflicts_with = replacements.conflicts.get(candidate.id);
        if (file) |path| {
            for (candidate.files) |item| {
                if (!mem.eql(u8, path, item)) continue;
                if (candidate.priority != .reference and candidate.priority != .id) candidate.priority = .file;
                if (budget == .passage_bytes) try candidate.reasons.append(arena, try arena.print("file {s}", .{path}));
                break;
            }
        }
        candidate.direct = candidate.priority != .none;
        if (candidate.matched_text and (anchor == null or Candidate.before({}, candidate, anchor.?))) anchor = candidate;
    }
    if (anchor) |first| {
        if (first.source == .pending) {
            const doc = first.source.pending.doc;
            if (file == null) first.files = try reader.?.rows.strings(arena, .files, doc);
            if (first.tags.len == 0) first.tags = try reader.?.rows.strings(arena, .tags, doc);
        }
        for (candidates) |*candidate| {
            if (!candidate.direct or candidate == first) continue;
            if (candidate.source == .pending) {
                const doc = candidate.source.pending.doc;
                if (first.files.len != 0 and file == null) candidate.files = try reader.?.rows.strings(arena, .files, doc);
                if (first.tags.len != 0 and candidate.tags.len == 0) candidate.tags = try reader.?.rows.strings(arena, .tags, doc);
            }
            if (shared(first.files, candidate.files, file)) |path| {
                candidate.shared_fields += 1;
                if (budget == .passage_bytes) try candidate.reasons.append(arena, try arena.print("shared file {s} with {s}", .{ path, first.id }));
            }
            if (shared(first.tags, candidate.tags, null)) |tag| {
                candidate.shared_fields += 1;
                if (budget == .passage_bytes) try candidate.reasons.append(arena, try arena.print("shared tag {s} with {s}", .{ tag, first.id }));
            }
        }
        first.shared_fields = 2;
    }

    for (candidates) |*source| {
        for (source.links) |link| {
            const target = entries.getPtr(link.target) orelse continue;
            if (source == target) continue;
            if (!link.matchesVersion(target.revision, target.statement)) continue;
            target.referenced = true;
            if (!source.direct and !target.direct) continue;
            if (source.priority == .none) source.priority = .linked;
            if (target.priority == .none) target.priority = .linked;
            if (budget != .passage_bytes) continue;
            try source.reasons.append(arena, try arena.print("{t} {s}", .{ link.kind, target.id }));
            try target.reasons.append(arena, try arena.print("linked from {s}", .{source.id}));
        }
    }
    for (candidates) |*older| {
        if (older.priority == .none) continue;
        const current = replacements.forId(older.id);
        if (current.len == 0) continue;
        for (current) |id| {
            const newer = entries.getPtr(id) orelse continue;
            if (@backingInt(older.priority) < @backingInt(newer.priority) or
                (older.priority == newer.priority and older.score > newer.score))
            {
                newer.priority = older.priority;
                newer.score = older.score;
                if (budget != .passage_bytes) continue;
                const reason = try arena.print("SUPERSEDES {s}", .{older.id});
                for (newer.reasons.items) |existing| {
                    if (mem.eql(u8, existing, reason)) break;
                } else try newer.reasons.append(arena, reason);
            }
        }
        if (budget == .recall and older.matched_text) {
            older.superseded_by = current;
        } else older.priority = .none;
    }
    var order: std.ArrayList(*Candidate) = try .initCapacity(arena, candidates.len);
    for (candidates) |*candidate| {
        if (candidate.priority != .none) order.appendAssumeCapacity(candidate);
    }
    switch (budget) {
        .titles => |n| bestPrefix(order.items, n, Candidate.before),
        .recall => |options| {
            if (!options.connected and reader != null and !reader.?.has_links)
                bestPrefix(order.items, options.limit, Candidate.recallOrder)
            else
                mem.sort(*Candidate, order.items, {}, Candidate.recallOrder);
        },
        .passage_bytes => mem.sort(*Candidate, order.items, {}, Candidate.before),
    }
    if (budget == .titles or budget == .recall) {
        const limit = if (budget == .titles) budget.titles else budget.recall.limit;
        if (budget == .recall and budget.recall.connected and order.items.len > limit)
            try recall_query.selectNotes(arena, order.items, limit);
        const selected = order.items[0..@min(order.items.len, limit)];
        for (selected) |candidate| {
            if (candidate.source == .pending) {
                const record = try arena.create(Record);
                record.* = try reader.?.rows.read(arena, candidate.source.pending.doc, false);
                if (budget == .recall and candidate.matched_text) {
                    const focus = candidate.locations.focus;
                    candidate.locations = (try reader.?.scorer.score(record.*)).locations;
                    candidate.locations.focus = focus;
                }
                candidate.source = .{ .loaded = record };
            }
            try candidate.loadContent(arena, reader);
        }
        const deferred = if (budget == .recall) order.items[selected.len..] else &.{};
        return .{ .order = selected, .omitted = deferred.len, .deferred = deferred };
    }
    var choices: std.ArrayList(Choice) = .empty;
    var max_remaining = budget.passage_bytes;
    var omitted: usize = 0;
    var count: usize = 0;
    for (order.items) |candidate| {
        if (candidate.source == .pending) {
            const estimate = candidate.source.pending.estimate;
            const stats = if (candidate.textOnly()) estimate.filtered else estimate.all;
            if (stats.minimum > max_remaining) {
                omitted += stats.count;
                continue;
            }
            const record = try arena.create(Record);
            record.* = try reader.?.rows.read(arena, candidate.source.pending.doc, false);
            const hit = try reader.?.scorer.score(record.*);
            candidate.locations = hit.locations;
            var reasons = hit.reasons;
            try reasons.appendSlice(arena, candidate.reasons.items);
            candidate.reasons = reasons;
            candidate.source = .{ .loaded = record };
        }
        if (!try fitChoices(arena, candidate, &choices, &max_remaining, single)) {
            omitted += choices.items.len;
            continue;
        }
        try candidate.loadContent(arena, reader);
        order.items[count] = candidate;
        count += 1;
    }
    return .{ .order = order.items[0..count], .omitted = omitted };
}

fn fitChoices(arena: mem.Allocator, candidate: *const Candidate, choices: *std.ArrayList(Choice), remaining: *usize, exact: bool) !bool {
    const text_only = candidate.textOnly();
    const record = candidate.source.loaded;
    choices.clearRetainingCapacity();
    for (record.sections) |section| {
        const heading = section.heading;
        const key = ContextQuery.keyHeading(heading);
        var paragraphs = section.paragraphs();
        while (paragraphs.next()) |text| {
            const priority = candidate.locations.coverage(heading, text, null).priority();
            if (text_only and !key and heading.len != 0 and priority == .other) continue;
            try choices.append(arena, .{ .heading = heading, .text = text, .priority = priority });
        }
    }
    if (choices.items.len == 0) try choices.append(arena, .{
        .heading = "",
        .text = record.summary.title,
        .priority = .other,
    });
    var any = false;
    for ([_]ContextQuery.Locations.Priority{ .word, .part, .other }) |wanted| {
        for (choices.items) |*choice| {
            if (choice.priority != wanted) continue;
            const size = choice.heading.len + choice.text.len;
            if (size > remaining.*) continue;
            remaining.* = if (exact) remaining.* - size else @max(remaining.* - size, size -| 1);
            choice.fits = true;
            any = true;
        }
    }
    return any;
}

fn passageStart(arena: mem.Allocator, record: *const Record, text: Str) !usize {
    if (text.ptr != record.summary.title.ptr) return @intFromPtr(text.ptr) - @intFromPtr(record.text.ptr);
    if (mem.startsWith(u8, record.text, "# ") and mem.startsWith(u8, record.text[2..], text)) return 0;
    const header = try Record.parse(arena, record.summary.id, record.text[0..record.bodyOffset()], record.summary.revision);
    return @intFromPtr(header.summary.title.ptr) - @intFromPtr(record.text.ptr);
}

pub fn assemble(arena: mem.Allocator, ranked: Ranked, budget: Budget) !Result {
    if (budget == .titles) {
        const matches = try arena.alloc(Match, @min(budget.titles, ranked.order.len));
        for (matches, ranked.order[0..matches.len]) |*match, candidate| {
            match.* = .{
                .project = candidate.project,
                .record = candidate.source.loaded.summary.withConflict(candidate.conflicts_with),
                .reasons = &.{},
                .passages = &.{},
            };
        }
        return .{ .matches = matches, .omitted = 0, .correction = ranked.correction };
    }
    var choices: std.ArrayList(Choice) = .empty;
    var matches: std.ArrayList(Match) = .empty;
    var remaining = budget.passage_bytes;
    var omitted = ranked.omitted;
    for (ranked.order) |candidate| {
        const record = candidate.source.loaded;
        _ = try fitChoices(arena, candidate, &choices, &remaining, true);
        var passages: std.ArrayList(Passage) = .empty;
        var previous: usize = 0;
        var line: usize = 1;
        for (choices.items) |choice| {
            if (!choice.fits) continue;
            const start = try passageStart(arena, record, choice.text);
            if (start < previous) return error.CorruptIndex;
            line += mem.countScalar(u8, record.text[previous..start], '\n');
            previous = start;
            try passages.append(arena, .{ .heading = choice.heading, .text = choice.text, .line = line });
        }
        omitted += choices.items.len - passages.items.len;
        if (passages.items.len != 0) try matches.append(arena, .{
            .locations = candidate.locations,
            .project = candidate.project,
            .record = record.summary.withConflict(candidate.conflicts_with),
            .reasons = candidate.reasons.items,
            .passages = passages.items,
        });
    }
    return .{ .matches = matches.items, .omitted = omitted, .correction = ranked.correction };
}

pub const recall_query = struct {
    const Query = ContextQuery;

    pub const TermStats = struct {
        counts: [64]usize = @splat(0),
        seen: u64 = 0,
        multi_hit: usize = 0,
        ready: bool = false,

        fn collect(candidates: []const Candidate) TermStats {
            var stats: TermStats = .{ .ready = true };
            for (candidates) |*candidate| {
                var bits = mask(candidate);
                stats.seen |= bits;
                if (@popCount(bits) >= 2) stats.multi_hit += 1;
                while (bits != 0) : (bits &= bits - 1) stats.counts[@ctz(bits)] += 1;
            }
            return stats;
        }
    };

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

    fn mask(candidate: *const Candidate) u64 {
        if (candidate.source == .pending) return candidate.source.pending.estimate.matched;
        var bits: u64 = 0;
        for (candidate.locations.terms.items) |term| {
            if (!term.part and term.index < 64) bits |= @as(u64, 1) << @intCast(term.index);
        }
        return bits;
    }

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

    pub fn weigh(query: Query, candidates: []Candidate, out_stats: *TermStats) bool {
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
        out_stats.* = TermStats.collect(candidates);
        const total = out_stats.multi_hit;
        if (total < 16 and names == 0) return true;
        const seen = out_stats.seen;
        var rare: u64 = 0;
        var distinctive: u64 = 0;
        for (out_stats.counts, 0..) |count, i| {
            if (count == 0) continue;
            const bit = @as(u64, 1) << @intCast(i);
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
        while (words.next()) |other| if (ascii.eqlIgnoreCase(word, other)) return true;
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

    pub fn measureOverlap(query: Query, candidates: []const Candidate, ranked: []const *Candidate, records: usize, cached_stats: TermStats) ![]const Str {
        const min_records = 32;
        const terms = query.terms.items;
        if (records < min_records or terms.len > 64) return &.{};
        const stats = if (cached_stats.ready) cached_stats else TermStats.collect(candidates);
        const counts = stats.counts;
        const seen = stats.seen;
        var weights: [64]f64 = @splat(0);
        var total: f64 = 0;
        var named: u64 = 0;
        var missing_name = false;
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
        const sparse = incomplete and (known <= 3 or absent >= known);
        for (ranked) |candidate| {
            var bits = mask(candidate);
            if (bits & named != 0) continue;
            const shared_hits = @popCount(bits & distinctive);
            candidate.missing_pair = incomplete and known < 3 and shared_hits < 2;
            const check_phrase = missing_phrase or (sparse and candidate.locations.wordsIn(candidate.source.loaded.summary.title).mask & distinctive == 0);
            candidate.missing_focus = missing_name or (check_phrase and shared_hits < 3 and phrases(query, candidate.locations, distinctive) == 0);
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

    pub fn refine(ranked: *Ranked) void {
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
};

test "per-passage budget bounds match unpruned ranking across limits" {
    const testing = std.testing;
    var arena_state = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena_state.deinit();
    const alloc = arena_state.allocator();

    const docs = [_]struct { id: Str, text: Str }{
        .{ .id = "000000000001", .text = "# Alpha\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n\n## Findings\n\nOk.\n\nA much longer passage about cache behavior.\n\n## Resolution\n\nFixed cache invalidation.\n" },
        .{ .id = "000000000002", .text = "# Beta\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n\n## Findings\n\nMedium length note.\n\nShort.\n" },
        .{ .id = "000000000003", .text = "# Gamma\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n\n## Findings\n\nTiny.\n\nAnother medium paragraph here.\n" },
        .{ .id = "000000000004", .text = "# Delta\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n\n## Findings\n\nOne.\n" },
    };
    var records: [docs.len]Record = undefined;
    for (docs, &records) |doc, *out| out.* = try Record.parse(alloc, doc.id, doc.text, null);

    const build = struct {
        fn entries(a: mem.Allocator, recs: []const Record, scores: []const usize) !Candidates {
            var map: Candidates = .empty;
            for (recs, scores) |*rec, score| {
                var c = Candidate.loaded(rec);
                c.priority = .exact;
                c.score = score;
                if (mem.find(u8, rec.text, "longer")) |pos|
                    try c.locations.add(a, &.{rec.text[pos..][0.."longer".len]}, false, 0);
                try map.putNoClobber(a, rec.summary.id, c);
            }
            return map;
        }
    }.entries;

    const scores_a = [_]usize{ 16, 16, 8, 4 };
    const scores_b = [_]usize{ 16, 12, 8, 2 };
    const origin_a: Origin = .{ .id = "p-aaaaaaaaaa4f8d3w", .root = "/a", .local = true };
    const origin_b: Origin = .{ .id = "p-bbbbbbbbbb4f8d3w", .root = "/b", .local = false };

    const unlimited: Budget = .{ .passage_bytes = std.math.maxInt(usize) };
    for (0..180) |bytes| {
        const limit: Budget = .{ .passage_bytes = bytes };
        const single_pruned = try assemble(alloc, try rank(alloc, try build(alloc, &records, &scores_a), .{}, null, limit, null, true), limit);
        const single_full = try assemble(alloc, try rank(alloc, try build(alloc, &records, &scores_a), .{}, null, unlimited, null, true), limit);
        try testing.expectEqualDeep(single_full, single_pruned);

        const groups_pruned = [_]Group{
            .{ .project = origin_a, .ranked = try rank(alloc, try build(alloc, &records, &scores_a), .{}, null, limit, null, false) },
            .{ .project = origin_b, .ranked = try rank(alloc, try build(alloc, &records, &scores_b), .{}, null, limit, null, false) },
        };
        const groups_full = [_]Group{
            .{ .project = origin_a, .ranked = try rank(alloc, try build(alloc, &records, &scores_a), .{}, null, unlimited, null, false) },
            .{ .project = origin_b, .ranked = try rank(alloc, try build(alloc, &records, &scores_b), .{}, null, unlimited, null, false) },
        };
        try testing.expectEqualDeep(try merge(alloc, &groups_full, limit), try merge(alloc, &groups_pruned, limit));
    }
}

test "keep substantive sentences, code names and paths in a coding request" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const text = "Please review the changes. Why does `sendPacket()` fail in `./src/net.zig:24:3`?\nCheck the timeout. Return only JSON.";
    try std.testing.expectEqualStrings("Why does sendPacket fail in src/net.zig Check the timeout", try recall_query.normalize(arena.allocator(), text));
    try std.testing.expectEqualStrings("Check the tests.", try recall_query.normalize(arena.allocator(), "Check the tests."));
    try std.testing.expectEqualStrings("src/net.zig", try recall_query.normalize(arena.allocator(), ".\\src\\net.zig:5"));
    try std.testing.expectEqualStrings("net.zig", try recall_query.normalize(arena.allocator(), "net.zig:5"));
    try std.testing.expectEqualStrings("src/net.zig", try recall_query.normalize(arena.allocator(), "`./src/net.zig:24:3`."));
    try std.testing.expectEqualStrings(".config/file.ini", try recall_query.normalize(arena.allocator(), "\".config/file.ini:7\"."));
    try std.testing.expectEqualStrings("Check tests", try recall_query.normalize(arena.allocator(), "Check\r\ntests"));
    try std.testing.expectEqualStrings("Audit delivery Answer in JSON using abcdef123456", try recall_query.normalize(arena.allocator(), "Audit delivery. Answer in JSON using abcdef123456."));
    try std.testing.expectEqualStrings("Audit delivery Check project.tests", try recall_query.normalize(arena.allocator(), "Audit delivery. Check project.tests. Return a single JSON object."));
}

test "keep the problem and its constraints separate from tool and response instructions" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const question = "Which retryLimit applies in src/client.zig on macOS 15?";
    const tools = "Work read-only in this repository. Use git log and git diff to investigate. Do not edit files or access the network.";
    const format = "Return exactly one JSON object with fields retries and reason. Use null for missing values.";
    const expected = "Which retryLimit applies in src/client.zig on macOS 15";
    try std.testing.expectEqualStrings(expected, try recall_query.normalize(a, question ++ " " ++ tools ++ " " ++ format));
    try std.testing.expectEqualStrings(expected, try recall_query.normalize(a, format ++ "\n\n" ++ tools ++ "\n" ++ question));
    try std.testing.expectEqualStrings(expected ++ " Use Zig 0.17.1 Only consider releases after 2026-03-01", try recall_query.normalize(a, question ++ " " ++ tools ++ " Use Zig 0.17.1. Only consider releases after 2026-03-01."));
    try std.testing.expectEqualStrings("Why does git diff fail in read-only mode", try recall_query.normalize(a, "Why does git diff fail in read-only mode? " ++ format));
    try std.testing.expectEqualStrings("Return JSON from parsePacket Use git diff --cached on src/net.zig", try recall_query.normalize(a, "Return JSON from parsePacket. Use git diff --cached on src/net.zig."));
    try std.testing.expectEqualStrings("Which changes are staged Use git log to trace retryLimit", try recall_query.normalize(a, tools ++ " Which changes are staged? Use git log to trace retryLimit."));
    try std.testing.expectEqualStrings("Use git log.", try recall_query.normalize(a, "Use git log."));
    try std.testing.expectEqualStrings("Review read-only transactions Use git diff on Linux", try recall_query.normalize(a, "Review read-only transactions. Use git diff on Linux. " ++ format));
}

test "bounded ranking selects the same prefix as a full sort with ties" {
    const testing = std.testing;
    var candidates: [257]Candidate = undefined;
    var ids: [257][4]u8 = undefined;
    var order: [257]*Candidate = undefined;
    for (&candidates, &ids, &order, 0..) |*candidate, *id, *slot, i| {
        candidate.* = .{
            .id = try std.fmt.bufPrint(id, "{d}", .{i}),
            .revision = "",
            .statement = "",
            .created = "",
            .files = &.{},
            .tags = &.{},
            .links = &.{},
            .score = (i * 43) % 31,
            .source = .{ .pending = .{ .doc = @intCast(i), .estimate = .{}, .kind = if (i % 5 == 0) .task else .note } },
        };
        slot.* = candidate;
    }
    inline for (.{ Candidate.before, Candidate.recallOrder }) |before| {
        var expected = order;
        mem.sort(*Candidate, &expected, {}, before);
        for ([_]usize{ 0, 1, 3, 16, 32, 33, 257 }) |limit| {
            var actual = order;
            bestPrefix(&actual, limit, before);
            try testing.expectEqualSlices(*Candidate, expected[0..limit], actual[0..limit]);
        }
    }
}

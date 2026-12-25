const std = @import("std");
const mem = std.mem;
const Record = @import("../model/Record.zig");
const Replacements = @import("../engine/Replacements.zig");
const metadata = @import("metadata.zig");
const preview = @import("preview.zig");
const ContextQuery = @import("ContextQuery.zig");
const Str = []const u8;

pub const Origin = struct { id: Str, root: Str, local: bool };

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
        pending: struct { doc: i64, estimate: preview.Estimate, kind: Record.Kind },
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
pub const Correction = @import("spelling.zig").Correction;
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
    rows: metadata.Rows,
    scorer: *ContextQuery.Scorer,
};

pub const Ranked = struct {
    order: []*Candidate,
    omitted: usize,
    deferred: []const *Candidate = &.{},
    correction: ?Correction = null,
    linked: []const @import("linked.zig").Match = &.{},
    leads: []const @import("leads.zig").Lead = &.{},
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
    if (budget == .recall) {
        mem.sort(*Candidate, order.items, {}, Candidate.recallOrder);
    } else mem.sort(*Candidate, order.items, {}, Candidate.before);
    if (budget == .titles or budget == .recall) {
        const limit = if (budget == .titles) budget.titles else budget.recall.limit;
        if (budget == .recall and budget.recall.connected and order.items.len > limit)
            try @import("recall_query.zig").selectNotes(arena, order.items, limit);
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
    const header_end = @intFromPtr(record.sections[0].text.ptr) - @intFromPtr(record.text.ptr);
    const header = try Record.parse(arena, record.summary.id, record.text[0..header_end], record.summary.revision);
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

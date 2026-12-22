const std = @import("std");
const mem = std.mem;
const Record = @import("Record.zig");
const Project = @import("Project.zig");
const connected = @import("connected_recall.zig");
const index = @import("index.zig");
const ranking = @import("recall_rank.zig");
const retrieval = @import("retrieval.zig");
const evidence = @import("evidence.zig");
const List = @import("List.zig");
const linked = @import("linked.zig");
const Str = []const u8;
const Passage = retrieval.Passage;
pub const selectPassage = ranking.selectPassage;

const Kind = Record.Kind;

pub const Options = struct {
    max_bytes: usize = retrieval.default_recall_bytes,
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
    project: ?*const retrieval.Origin,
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

    pub fn jsonStringify(match: Match, writer: *std.json.Stringify) !void {
        try writer.beginObject();
        if (match.project) |p| {
            try writer.objectField("role");
            try writer.write(if (p.local) "local" else "lead");
            try writer.objectField("project");
            try writer.write(p);
            for (match.sources.links) |link| {
                if (link.kind != .ORIGIN) continue;
                try writer.objectField("origin");
                try writer.write(link.target);
                break;
            }
        }
        inline for (@typeInfo(Match).@"struct".field_names) |key| {
            if (comptime !mem.eql(u8, key, "project")) {
                try writer.objectField(key);
                try writer.write(@field(match, key));
            }
        }
        try writer.endObject();
    }
};

pub const Result = struct {
    empty_store: bool,
    attention: []const @import("attention.zig").Notice = &.{},
    matches: []const Match,
    linked: []const linked.Match = &.{},
    weak: bool = false,
    omitted: usize,
    correction: ?retrieval.Correction = null,
    coverage: ?connected.Coverage = null,

    pub fn jsonStringify(result: Result, writer: *std.json.Stringify) !void {
        try writer.beginObject();
        inline for (@typeInfo(Result).@"struct".field_names) |key| {
            if ((!mem.eql(u8, key, "attention") or result.attention.len > 0) and (!mem.eql(u8, key, "linked") or result.linked.len > 0) and (!mem.eql(u8, key, "coverage") or result.coverage != null)) {
                try writer.objectField(key);
                try writer.write(@field(result, key));
            }
        }
        try writer.endObject();
    }

    pub fn print(result: Result, arena: mem.Allocator, list: *List) !void {
        const w = list.term.writer;
        for (result.attention) |notice| try notice.print(arena, list);
        if (result.coverage) |coverage| {
            for (coverage.skipped) |skip| try list.warningField("Skipped", try arena.print("{s} ({t})", .{ skip.project, skip.reason }), null);
            for (coverage.corrections) |fix| try list.field("Spelling", try arena.print("{s} in {s} -> {s}", .{ fix.spelling.from, fix.project, fix.spelling.to }));
        }
        if (result.correction) |fix| try list.correction(fix);
        if (result.empty_store) return w.writeAll(if (result.coverage == null) "No recorded engineering memory in this checkout.\n" else "No recorded engineering memory in the searched projects.\n");
        if (result.matches.len == 0 and result.omitted == 0) return w.writeAll("No relevant engineering memory found.\n");
        if (result.weak) try list.weak();
        list.spaced = true;
        list.shared_paths = result.coverage == null and result.matches.len > 1;
        var all_unverified = true;
        for (result.matches) |match| {
            if (match.record.conflicts_with != null or match.superseded_by.len != 0) list.shared_paths = false;
            if (match.check.status != .unverified) all_unverified = false;
        }
        const shared_verification = list.shared_paths and all_unverified;
        for (result.matches) |match| {
            const record = match.record;
            try list.details(arena, record, match);
            if (match.project) |p| {
                try list.idField(if (p.local) "Local" else "Outside lead", if (p.id) |id| try arena.print("{s}/{s}", .{ id, record.id }) else record.id);
                if (!p.local) try list.field("Checkout", p.root);
            }
            try list.replacements(match.superseded_by);
            try list.passages(record, match.passages, match.omitted_context);
            if (!shared_verification) try list.assessment(arena, match.check);
            try list.links(arena, match.sources.links);
            if (!list.shared_paths) try list.field("Path", try arena.print("{s}:{d}", .{ record.path, match.passages[0].line }));
        }
        for (result.linked) |match| try match.print(arena, list);
        if (list.shared_paths) try list.pathTemplate();
        if (shared_verification) try list.field("Verification", "All results unverified");
        try list.omitted(result.omitted, .record, true);
    }
};

pub const Context = struct {
    passages: []const Passage,
    omitted: bool,

    fn retest(arena: mem.Allocator, record: *const Record, primary: Passage) !?Passage {
        for (record.sections) |section| {
            var paragraphs = section.paragraphs();
            while (paragraphs.next()) |text| {
                if (!mem.eql(u8, text, primary.text)) continue;
                if ((try Passage.fromRecord(arena, record, section.heading, text)).line != primary.line) continue;
                const next = paragraphs.next() orelse return null;
                if (!std.ascii.startsWithIgnoreCase(next, "Recheck ") and !std.ascii.startsWithIgnoreCase(next, "Retest ")) return null;
                return try Passage.fromRecord(arena, record, section.heading, next);
            }
        }
        return null;
    }

    pub fn collect(arena: mem.Allocator, record: Record, primary: Passage, remaining: *usize, mode: enum { recall, review, edited }) !Context {
        var passages: std.ArrayList(Passage) = .empty;
        try passages.append(arena, primary);
        var omitted = false;
        for (ranking.context_headings) |heading| {
            if (mode == .recall and record.summary.type == .rule and mem.eql(u8, heading, "Recheck")) continue;
            if (record.taskHasStatus("CLOSED") and mem.eql(u8, heading, "Next step")) continue;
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
        if (mode == .edited) if (try retest(arena, &record, primary)) |passage| {
            if (passage.size() > remaining.*) {
                omitted = true;
            } else {
                remaining.* -= passage.size();
                try passages.append(arena, passage);
            }
        };
        return .{ .passages = passages.items, .omitted = omitted };
    }
};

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

pub fn recall(init: std.process.Init, project: ?Project, results: connected.Result, options: Options, brief: bool) !Result {
    const arena = init.arena.allocator();
    const ranked = results.ranked;
    var coverage = results.coverage;
    var remaining = options.max_bytes;
    const Selection = struct { candidate: *const retrieval.Candidate, primary: Passage, omit_recheck: bool, baseline: ?usize };
    var selected: std.ArrayList(Selection) = .empty;
    var bases: std.ArrayList(evidence.Baseline) = .empty;
    const candidates = if (coverage != null) ranked.order else ranked.order[0..@min(ranked.order.len, options.limit)];
    for (candidates) |candidate| {
        if (selected.items.len == options.limit) {
            coverage.?.record_limit_reached = true;
            break;
        }
        const record = candidate.source.loaded;
        const summarize = brief and record.summary.type == .note and record.content.data.hasMetric();
        var primary = try selectPassage(arena, candidate, if (summarize) std.math.maxInt(usize) else remaining, null) orelse {
            if (coverage) |*c| c.byte_limit_reached = true;
            continue;
        };
        if (summarize and primary.text.ptr != record.summary.title.ptr) primary.text = try excerpt(arena, primary.text, 96, .start);
        if (primary.size() > remaining) {
            if (coverage) |*c| c.byte_limit_reached = true;
            continue;
        }
        remaining -= primary.size();
        const recheck = if (record.summary.type == .rule) record.content.recheck orelse "" else "";
        const omit_recheck = recheck.len > remaining;
        if (!omit_recheck) remaining -= recheck.len;
        const local = candidate.project == null or candidate.project.?.local;
        try selected.append(arena, .{ .candidate = candidate, .primary = primary, .omit_recheck = omit_recheck, .baseline = if (local) bases.items.len else null });
        if (local) try bases.append(arena, try .fromRecord(arena, record.*));
    }
    const checks = if (project) |p| try evidence.assess(p, init.environ_map, bases.items, options.comparison) else &.{};
    const matches = try arena.alloc(Match, selected.items.len);
    const shown = try arena.alloc(*const retrieval.Candidate, selected.items.len);
    for (shown, selected.items) |*candidate, item| candidate.* = item.candidate;
    for (matches, selected.items) |*match, item| {
        const candidate = item.candidate;
        const record = candidate.source.loaded;
        const context = try Context.collect(arena, record.*, item.primary, &remaining, .recall);
        var sources: std.ArrayList(Record.Link) = .empty;
        for (candidate.links) |link| {
            if (link.kind.isBasis() or (coverage != null and link.kind == .ORIGIN)) try sources.append(arena, link);
        }
        match.* = .{
            .project = candidate.project,
            .record = record.summary.withConflict(candidate.conflicts_with),
            .kind = record.summary.type,
            .subject = record.subject,
            .conditions = record.conditions,
            .content = record.content.preview(0),
            .superseded_by = candidate.superseded_by,
            .sources = .{ .links = sources.items },
            .passages = context.passages,
            .omitted_context = context.omitted or item.omit_recheck,
            .check = if (item.baseline) |i| checks[i] else .{
                .id = candidate.id,
                .status = if (record.verified == null) .unverified else .recorded,
                .verified = record.verified,
            },
        };
        if (item.omit_recheck or record.summary.type != .rule) match.content.recheck = null;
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
    const related = try arena.dupe(linked.Match, if (matches.len == 0) &.{} else ranked.linked);
    for (related) |*match| {
        const text = match.summary orelse continue;
        match.summary = if (brief) null else try excerpt(arena, text, 240, .start);
        const size = if (match.summary) |kept| kept.len else 0;
        if (size > remaining) match.summary = null else remaining -= size;
    }
    if (coverage) |*c| {
        if (matches.len == options.limit and c.deferred != 0) c.record_limit_reached = true;
        for (matches) |match| if (match.omitted_context) {
            c.byte_limit_reached = true;
        };
    }
    return .{
        .empty_store = results.empty_store,
        .matches = matches,
        .linked = related,
        .weak = retrieval.weak(shown),
        .omitted = ranked.omitted + ranked.order.len - matches.len,
        .correction = ranked.correction,
        .coverage = coverage,
    };
}

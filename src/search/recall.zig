const std = @import("std");
const mem = std.mem;
const Record = @import("../model/Record.zig");
const Project = @import("../storage/Project.zig");
const connected = @import("connected_recall.zig");
const index = @import("Index.zig");
const ranking = @import("ranking.zig");
const retrieval = @import("retrieval.zig");
const evidence = @import("../storage/evidence.zig");
const linked = @import("linked.zig");
const Str = []const u8;
const Passage = retrieval.Passage;
pub const Lead = @import("leads.zig").Lead;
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
    leads: []const Lead = &.{},
    weak: bool = false,
    unmatched: []const Str = &.{},
    omitted: usize,
    correction: ?retrieval.Correction = null,
    coverage: ?connected.Coverage = null,

    pub fn jsonStringify(result: Result, writer: *std.json.Stringify) !void {
        try writer.beginObject();
        inline for (@typeInfo(Result).@"struct".field_names) |key| {
            const include = if (comptime mem.eql(u8, key, "attention") or mem.eql(u8, key, "linked") or mem.eql(u8, key, "leads") or mem.eql(u8, key, "unmatched"))
                @field(result, key).len != 0
            else if (comptime mem.eql(u8, key, "coverage"))
                result.coverage != null
            else
                true;
            if (include) {
                try writer.objectField(key);
                try writer.write(@field(result, key));
            }
        }
        try writer.endObject();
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
        const kept = try excerpt(arena, text, 240, .start);
        match.summary = if (brief or kept.len > remaining) null else kept;
        if (match.summary != null) remaining -= kept.len;
    }
    var leads: std.ArrayList(Lead) = .empty;
    for (ranked.leads) |lead| {
        for (matches) |match| {
            if (mem.eql(u8, match.record.id, lead.seed)) break;
        } else continue;
        var item = lead;
        if (item.passage) |p| {
            if (brief or p.size() > remaining) item.passage = null else remaining -= p.size();
        }
        try leads.append(arena, item);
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
        .leads = leads.items,
        .weak = ranked.weak(options.limit),
        .unmatched = if (matches.len == 0) &.{} else ranked.unmatched,
        .omitted = ranked.omitted + ranked.order.len - matches.len,
        .correction = ranked.correction,
        .coverage = coverage,
    };
}

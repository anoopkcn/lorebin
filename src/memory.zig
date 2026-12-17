const std = @import("std");
const mem = std.mem;
const Record = @import("Record.zig");
const Project = @import("Project.zig");
const index = @import("index.zig");
const retrieval = @import("retrieval.zig");
const verification = @import("verification.zig");
const evidence = @import("evidence.zig");
const List = @import("List.zig");
const Str = []const u8;
const Passage = retrieval.Passage;

const Kind = Record.Kind;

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

    pub fn print(result: Result, arena: mem.Allocator, list: *List) !void {
        const w = list.term.writer;
        if (result.empty_store) return w.writeAll("No recorded engineering memory in this checkout.\n");
        if (result.matches.len == 0 and result.omitted == 0) return w.writeAll("No relevant engineering memory found.\n");
        list.spaced = true;
        for (result.matches) |match| {
            const record = match.record;
            try list.details(arena, record, match);
            try list.replacements(match.superseded_by);
            try list.passages(record, match.passages, match.omitted_context);
            try list.assessment(arena, match.check);
            try list.links(match.sources.links);
            try list.field("Path", try arena.print("{s}:{d}", .{ record.path, match.passages[0].line }));
        }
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

    pub fn collect(arena: mem.Allocator, record: Record, primary: Passage, remaining: *usize) !Context {
        var passages: std.ArrayList(Passage) = .empty;
        try passages.append(arena, primary);
        var omitted = false;
        for (context_headings) |heading| {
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

pub fn selectPassage(arena: mem.Allocator, candidate: *const retrieval.Candidate, budget: usize) !?Passage {
    const record = candidate.source.loaded;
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
        var paragraphs = section.paragraphs();
        while (paragraphs.next()) |text| {
            has_body = true;
            if (section.heading.len + text.len > budget) continue;
            const weight: usize = switch (candidate.locations.priority(section.heading, text)) {
                .word => 8,
                .part => 4,
                .other => 0,
            };
            const score = weight + headingWeight(name);
            if (primary != null and score <= best) continue;
            primary = try .fromRecord(arena, record, section.heading, text);
            best = score;
        }
    }
    if (!has_body and record.summary.title.len <= budget)
        return try Passage.fromRecord(arena, record, "", record.summary.title);
    return primary;
}

pub fn isEmpty(project: Project) !bool {
    return (try index.list(project, .{ .limit = 1 })).len == 0;
}

pub fn recall(project: Project, env: *const std.process.Environ.Map, text: ?Str, file: ?Str, limit: usize, bytes: usize, options: evidence.Options) !Result {
    const arena = project.arena;
    const ranked = try index.collect(project, .{ .text = text, .file = file, .budget = .{ .recall = limit } });
    var remaining = bytes;
    const Selection = struct { candidate: *const retrieval.Candidate, primary: Passage };
    var selected: std.ArrayList(Selection) = .empty;
    var bases: std.ArrayList(evidence.Baseline) = .empty;
    for (ranked.order) |candidate| {
        const primary = try selectPassage(arena, candidate, remaining) orelse continue;
        remaining -= primary.size();
        try selected.append(arena, .{ .candidate = candidate, .primary = primary });
        try bases.append(arena, try .fromRecord(arena, candidate.source.loaded.*));
    }
    const checks = try evidence.assess(project, env, bases.items, options);
    const matches = try arena.alloc(Match, selected.items.len);
    for (matches, selected.items, checks) |*match, item, check| {
        const candidate = item.candidate;
        const record = candidate.source.loaded;
        const context = try Context.collect(arena, record.*, item.primary, &remaining);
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
            .omitted_context = context.omitted,
            .check = check,
        };
    }
    return .{
        .empty_store = ranked.order.len == 0 and try isEmpty(project),
        .matches = matches,
        .omitted = ranked.omitted + ranked.order.len - matches.len,
    };
}

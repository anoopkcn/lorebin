const std = @import("std");
const mem = std.mem;
const Record = @import("../model/Record.zig");
const Project = @import("../storage/Project.zig");
const Registry = @import("../storage/Registry.zig");
const Connections = @import("../storage/Connections.zig");
const index = @import("Index.zig");
const ranking = @import("ranking.zig");
const retrieval = @import("retrieval.zig");
const queries = @import("queries.zig");
const evidence = @import("../storage/evidence.zig");
const diagnostic = @import("../model/diagnostics.zig").diagnostic;
const Str = []const u8;
const Passage = retrieval.Passage;
pub const Lead = ranking.leads.Lead;
pub const selectPassage = ranking.selectPassage;

const Kind = Record.Kind;

pub const connected = struct {
    const Candidate = retrieval.Candidate;
    const Skipped = struct { project: Str, reason: enum { ambiguous, unavailable, index_error } };
    const Correction = struct { project: Str, spelling: retrieval.Correction };

    pub const Coverage = struct {
        searched: []const Str,
        skipped: []const Skipped,
        corrections: []const Correction,
        deferred: usize,
        record_limit_reached: bool = false,
        byte_limit_reached: bool = false,
    };

    pub const Result = struct {
        ranked: retrieval.Ranked,
        coverage: ?Coverage = null,
        empty_store: bool,
    };

    const Queue = std.PriorityQueue([]*Candidate, void, compare);

    fn compare(_: void, a: []*Candidate, b: []*Candidate) std.math.Order {
        if (Candidate.recallOrder({}, a[0], b[0])) return .lt;
        if (Candidate.recallOrder({}, b[0], a[0])) return .gt;
        return .eq;
    }

    pub const Projects = struct {
        groups: []const retrieval.Group,
        skipped: []const Skipped,
        empty: bool,

        pub fn evidence(projects: Projects, arena: mem.Allocator) !connected.Result {
            var queue: Queue = .empty;
            var order: std.ArrayList(*Candidate) = .empty;
            var corrections: std.ArrayList(Correction) = .empty;
            const searched = try arena.alloc(Str, projects.groups.len);
            var correction: ?retrieval.Correction = null;
            var omitted: usize = 0;
            for (projects.groups, searched) |*group, *id| {
                id.* = group.project.id;
                const ranked = group.ranked;
                omitted += ranked.omitted;
                if (ranked.correction) |fix| {
                    if (group.project.local) {
                        correction = fix;
                    } else try corrections.append(arena, .{ .project = id.*, .spelling = fix });
                }
                if (ranked.order.len == 0) continue;
                for (ranked.order) |candidate| candidate.project = &group.project;
                if (group.project.local) {
                    try order.append(arena, ranked.order[0]);
                    if (ranked.order.len > 1) try queue.push(arena, ranked.order[1..]);
                } else try queue.push(arena, ranked.order);
            }
            while (queue.pop()) |items| {
                if (items.len > 1) try queue.push(arena, items[1..]);
                try order.append(arena, items[0]);
            }
            if (order.items.len > 1) try retrieval.recall_query.preferDistinctNotes(arena, order.items);
            return .{
                .ranked = .{ .order = order.items, .omitted = omitted, .correction = correction },
                .empty_store = projects.empty and projects.skipped.len == 0,
                .coverage = .{
                    .searched = searched,
                    .skipped = projects.skipped,
                    .corrections = corrections.items,
                    .deferred = omitted,
                },
            };
        }
    };

    fn read(project: Project, query: index.Query, empty: *bool) !retrieval.Ranked {
        const matches = try ranking.collect(project, query);
        if (empty.*) empty.* = matches.order.len == 0 and (try index.list(project, .{ .limit = 1 })).len == 0;
        return matches;
    }

    pub fn local(project: Project, query: index.Query) !connected.Result {
        var empty = true;
        const ranked = try read(project, query, &empty);
        return .{ .ranked = ranked, .empty_store = empty };
    }

    pub fn collect(current: ?Project, registry: Registry, selection: Registry.Selection, depth: usize, request: index.Query) !Projects {
        const arena = registry.arena;
        var selected = selection.projects;
        if (selection.mode == .connected) {
            try selected.put(arena, current.?.id, depth);
        } else if (selection.mode == .global) {
            if (current) |p| try selected.put(arena, p.id, 0);
            for (try registry.projectIds()) |id| try selected.put(arena, id, 0);
        }
        var groups: std.ArrayList(retrieval.Group) = .empty;
        var skipped: std.ArrayList(Skipped) = .empty;
        var empty = request.budget == .recall;
        var failed: ?anyerror = null;
        var i: usize = 0;
        while (i < selected.count()) : (i += 1) {
            const id = selected.keys()[i];
            const here = current != null and mem.eql(u8, current.?.id, id);
            const project = if (here) current.? else registry.resolve(id) catch |err| {
                const reason: @FieldType(Skipped, "reason") = switch (err) {
                    error.Ambiguous => .ambiguous,
                    error.ProjectUnavailable => .unavailable,
                    else => return err,
                };
                if (request.budget != .recall and err == error.ProjectUnavailable)
                    diagnostic(.yellow, "Skipping unavailable project {s}.", .{id});
                try skipped.append(arena, .{ .project = id, .reason = reason });
                failed = err;
                continue;
            };
            defer if (!here) project.close();
            const remaining = selected.values()[i];
            if (remaining > 0) {
                const connections = if (here) try Connections.load(project) else try Connections.loadPeer(project);
                for (connections.enabled) |connection| {
                    const entry = try selected.getOrPut(arena, connection.project);
                    if (!entry.found_existing) entry.value_ptr.* = remaining - 1;
                }
            }
            var query = request;
            query.multi_project = request.budget != .recall and selected.count() > 1;
            const ranked = read(project, query, &empty) catch |err| {
                if (here or err == error.OutOfMemory) return err;
                if (request.budget != .recall) diagnostic(.yellow, "Skipping {s} ({s}): {t}", .{ id, project.path, err });
                try skipped.append(arena, .{ .project = id, .reason = .index_error });
                failed = err;
                continue;
            };
            try groups.append(arena, .{
                .project = .{ .id = project.id, .root = project.path, .local = here },
                .ranked = ranked,
            });
        }
        if (groups.items.len == 0) if (failed) |err| return err;
        return .{ .groups = groups.items, .skipped = skipped.items, .empty = empty };
    }
};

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
    attention: []const queries.attention.Notice = &.{},
    matches: []const Match,
    linked: []const ranking.linked.Match = &.{},
    leads: []const Lead = &.{},
    weak: bool = false,
    unmatched: []const Str = &.{},
    omitted: usize,
    correction: ?retrieval.Correction = null,
    coverage: ?connected.Coverage = null,

    pub fn jsonStringify(result: Result, writer: *std.json.Stringify) !void {
        try writer.beginObject();
        try result.writeFields(writer);
        try writer.endObject();
    }

    pub fn writeFields(result: Result, writer: *std.json.Stringify) !void {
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

    fn hasWholeRule(arena: mem.Allocator, record: *const Record, passages: []const Passage) !bool {
        for (record.sections) |section| {
            const heading = section.baseHeading();
            for ([_]Str{ "Rationale", "Why", "Evidence", "Recheck" }) |name| {
                if (std.ascii.eqlIgnoreCase(heading, name)) break;
            } else {
                if (try evidence.Check.fromSection(arena, section) != null) continue;
                var paragraphs = section.paragraphs();
                while (paragraphs.next()) |text| {
                    for (passages) |passage| {
                        if (passage.text.ptr == text.ptr) break;
                    } else return false;
                }
            }
        }
        return true;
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
    const related = try arena.dupe(ranking.linked.Match, if (matches.len == 0) &.{} else ranked.linked);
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
    for (matches, selected.items) |*match, item| {
        const record = item.candidate.source.loaded;
        if (record.summary.type == .rule and !try Context.hasWholeRule(arena, record, match.passages)) match.omitted_context = true;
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

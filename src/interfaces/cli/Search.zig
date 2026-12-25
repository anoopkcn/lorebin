const lorebin = @import("lorebin");
const Search = @This();
const std = @import("std");
const mem = std.mem;
const terminal = @import("terminal.zig");
const List = @import("List.zig");
const Output = @import("Output.zig");
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const retrieval = lorebin.search.retrieval;
const Coverage = lorebin.search.connected_recall.Coverage;
const Locations = lorebin.search.ContextQuery.Locations;
const Color = std.Io.Terminal.Color;
const Str = []const u8;

pub const default_limit = 5;
pub const View = enum { normal, brief, titles, full };

arena: mem.Allocator,
term: std.Io.Terminal,
columns: usize,
now: u64,

pub fn render(init: std.process.Init, current: ?Project, registry: ?Registry, matches: retrieval.Result, view: View, limit: ?usize, out: Output) !void {
    const arena = init.arena.allocator();
    if (view == .titles) return titles(arena, matches, null, false, &.{}, out);
    var result = matches;
    const cap = if (view == .full or out.json) limit else limit orelse default_limit;
    if (cap) |n| if (n < result.matches.len) {
        for (result.matches[n..]) |m| result.omitted += m.passages.len;
        result.matches = result.matches[0..n];
    };
    if (out.json) {
        if (view == .brief) for (result.matches) |*match| {
            if (match.passages.len < 2) continue;
            const best = bestIndex(match.*) orelse 0;
            result.omitted += match.passages.len - 1;
            match.passages = match.passages[best..][0..1];
        };
        return out.result(result);
    }
    if (view == .full) return full(arena, result, current, registry, out);
    return print(init, result, current, registry, out);
}

pub fn titles(arena: mem.Allocator, result: retrieval.Result, coverage: ?Coverage, weak: bool, unmatched: []const Str, out: Output) !void {
    const Entry = struct { id: Str, title: Str, project: ?Str };
    if (!out.json) if (result.correction) |fix| terminal.diagnostic(.yellow, "Spelling: {s} -> {s}", .{ fix.from, fix.to });
    if (!out.json) if (coverage) |c| {
        for (c.skipped) |skip| terminal.diagnostic(.yellow, "Skipped {s} ({t}).", .{ skip.project, skip.reason });
        for (c.corrections) |fix| terminal.diagnostic(.yellow, "Spelling in {s}: {s} -> {s}", .{ fix.project, fix.spelling.from, fix.spelling.to });
    };
    if (unmatched.len != 0 and !out.json) terminal.diagnostic(.dim, "Unmatched words: {s}", .{try List.unmatchedWords(arena, unmatched)});
    if (weak and !out.json) terminal.diagnostic(.yellow, List.weak_notice, .{});
    var matches: std.ArrayList(Entry) = .empty;
    for (result.matches) |match| {
        const project = if (match.project != null and !match.project.?.local) match.project.?.id else null;
        if (out.json) {
            try matches.append(arena, .{ .id = match.record.id, .title = match.record.title, .project = project });
        } else {
            try out.titleMatch(project, match.record.id, match.record.title);
        }
    }
    if (out.json) {
        if (coverage) |c| return out.result(.{ .matches = matches.items, .weak = weak, .correction = result.correction, .coverage = c });
        if (unmatched.len != 0) return out.result(.{ .matches = matches.items, .weak = weak, .correction = result.correction, .unmatched = unmatched });
        try out.result(.{ .matches = matches.items, .weak = weak, .correction = result.correction });
    }
}

fn full(arena: mem.Allocator, result: retrieval.Result, current: ?Project, opened: ?Registry, out: Output) !void {
    var list = out.list();
    if (result.correction) |fix| try list.correction(fix);
    list.spaced = true;
    if (out.tty and result.matches.len > 0 and result.matches[0].project == null) list.abbreviate(current.?, opened, result.matches);
    for (result.matches) |match| {
        try list.record(match.record);
        if (match.project) |p| {
            try list.idField("Project", p.id);
            try list.field("Checkout", p.root);
        }
        try list.field("Matched", try mem.join(arena, ", ", match.reasons));
        try list.field("Path", match.record.path);
        try list.passages(match.record, match.passages, false);
    }
    try list.omitted(result.omitted, .passage, false);
}

fn print(init: std.process.Init, result: retrieval.Result, current: ?Project, registry: ?Registry, out: Output) !void {
    const matches = result.matches;
    var list = out.list();
    if (result.correction) |fix| try list.correction(fix);
    if (matches.len == 0) {
        if (result.omitted > 0) {
            try list.omitted(result.omitted, .passage, false);
            if (out.tty) try terminal.line(out.term, .dim, "Use --full to show matching passages.", .{});
            return;
        }
        if (out.tty) try terminal.line(out.term, .dim, "No matching records.", .{});
        return;
    }
    const s: Search = .{
        .arena = init.arena.allocator(),
        .term = out.term,
        .columns = if (out.columns == 0) 80 else out.columns,
        .now = @intCast(std.Io.Timestamp.now(init.io, .real).toMilliseconds()),
    };
    if (out.tty and current != null) {
        for (matches) |match| {
            if (match.project != null and !match.project.?.local) continue;
            list.abbreviate(current.?, registry, matches);
            break;
        }
    }
    var names: ?Registry.Slugs = null;
    for (matches, 0..) |match, i| {
        if (i != 0 or result.correction != null) try s.term.writer.writeByte('\n');
        const record = match.record;
        var id = list.displayKey(record.id);
        var project: ?Str = null;
        var qualifier: ?Str = null;
        if (match.project) |p| if (!p.local) {
            if (names == null) names = try registry.?.slugs();
            const slug = names.?.forCheckout(p.id, p.root);
            qualifier = if (out.tty) slug orelse p.id else p.id;
            if (!out.tty or slug == null) project = slug orelse std.Io.Dir.path.basename(p.root);
            id = try s.arena.print("{s}/{s}", .{ qualifier.?, record.id });
        };
        const label = List.recordLabel(record.type, record.status);
        const status = if (record.type == .task) null else record.status;
        const age = try terminal.age(s.arena, s.now, record.updated);
        try terminal.metadata(s.term, s.columns, .spaced, &.{ id, label, status, age, record.slug, project });
        try s.title(record.title, match.locations);
        if (record.conflicts_with) |other| {
            const ref = if (qualifier) |q| try s.arena.print("{s}/{s}", .{ q, other }) else other;
            try terminal.wrapped(s.term, s.columns, 0, try s.arena.print("Conflicts with {s}", .{ref}), .yellow);
        }
        if (bestPassage(match)) |text| try s.excerpt(text, match.locations);
    }
    try s.term.writer.writeByte('\n');
    try terminal.line(s.term, .dim, "{d} result{s} shown", .{ matches.len, if (matches.len == 1) "" else "s" });
}

fn score(locations: Locations, text: Str) usize {
    const coverage = locations.coverage("", text, null);
    return 2 * coverage.words + @as(usize, @intFromBool(coverage.part));
}

fn bestPassage(match: retrieval.Match) ?Str {
    return match.passages[bestIndex(match) orelse return null].text;
}

fn bestIndex(match: retrieval.Match) ?usize {
    var best: ?usize = null;
    var words: usize = 0;
    var heading: usize = 0;
    for (match.passages, 0..) |p, i| {
        if (mem.eql(u8, p.text, match.record.title)) continue;
        const body_score = score(match.locations, p.text);
        const heading_score = score(match.locations, p.heading);
        if (best == null or body_score > words or (body_score == words and heading_score > heading)) {
            best = i;
            words = body_score;
            heading = heading_score;
        }
    }
    return best;
}

const Span = struct {
    start: usize,
    end: usize,

    fn before(_: void, a: Span, b: Span) bool {
        return a.start < b.start;
    }
};

fn highlights(s: Search, text: Str, locations: Locations) ![]const Span {
    if (s.term.mode == .no_color) return &.{};
    var spans: std.ArrayList(Span) = .empty;
    for (locations.terms.items) |term| {
        for (Locations.within(term.positions, text)) |token| {
            const offset = @intFromPtr(token.ptr) - @intFromPtr(text.ptr);
            try spans.append(s.arena, .{ .start = offset, .end = offset + token.len });
        }
    }
    mem.sort(Span, spans.items, {}, Span.before);
    return spans.items;
}

fn row(s: Search, text: Str, line: Span, spans: []const Span, color: ?Color) !void {
    var pos = line.start;
    for (spans) |hit| {
        if (pos == line.end or hit.start >= line.end) break;
        if (hit.end <= pos) continue;
        if (hit.start > pos) try terminal.write(s.term, color, text[pos..hit.start]);
        const end = @min(hit.end, line.end);
        try terminal.write(s.term, .yellow, text[@max(pos, hit.start)..end]);
        pos = end;
    }
    if (pos < line.end) try terminal.write(s.term, color, text[pos..line.end]);
}

fn nextLine(text: Str, pos: *usize, width: usize) Span {
    const start = pos.*;
    const end = start + terminal.lineEnd(text[start..], 0, width);
    pos.* = end;
    while (pos.* < text.len and std.ascii.isWhitespace(text[pos.*])) pos.* += 1;
    return .{ .start = start, .end = end };
}

fn title(s: Search, text: Str, locations: Locations) !void {
    const spans = try s.highlights(text, locations);
    const width = terminal.titleWidth(text, s.columns);
    var pos: usize = 0;
    while (pos < text.len) {
        try s.row(text, nextLine(text, &pos, width), spans, terminal.title_color);
        try s.term.writer.writeByte('\n');
    }
}

fn excerpt(s: Search, text: Str, locations: Locations) !void {
    const flat = try s.arena.dupe(u8, text);
    for (flat) |*ch| {
        if (std.ascii.isWhitespace(ch.*)) ch.* = ' ';
    }
    const show_ellipsis = s.columns > 12;
    const margin: usize = if (show_ellipsis) "  ... ".len else "  ".len;
    const width = @max(1, @min(100, s.columns) -| margin);
    var lines: [3]Span = undefined;
    var count: usize = 0;
    var pos: usize = 0;
    while (pos < flat.len and count < lines.len) : (count += 1) {
        lines[count] = nextLine(flat, &pos, width);
    }
    if (count == 0) return;
    var best = lines;
    var most: usize = 0;
    var center: usize = 0;
    if (pos < flat.len) {
        while (true) {
            const words = score(locations, text[lines[0].start..lines[2].end]);
            const middle = score(locations, text[lines[1].start..lines[1].end]);
            if (words > most or (words == most and middle > center)) {
                best = lines;
                most = words;
                center = middle;
            }
            if (pos == flat.len) break;
            lines = .{ lines[1], lines[2], nextLine(flat, &pos, width) };
        }
    }
    const spans = try s.highlights(text, locations);
    const w = s.term.writer;
    try w.writeByte('\n');
    for (best[0..count], 0..) |line, i| {
        try w.writeAll("  ");
        if (show_ellipsis and i == 0 and line.start > 0) try w.writeAll("... ");
        try s.row(flat, line, spans, null);
        if (show_ellipsis and i + 1 == count and line.end < text.len) try w.writeAll(" ...");
        try w.writeByte('\n');
    }
}

test "the excerpt centers the matching line and marks both cuts" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var buf: [512]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    const search: Search = .{ .arena = a, .term = .{ .writer = &w, .mode = .no_color }, .columns = 20, .now = 0 };
    const text = "First sentence\nBefore the fix\nCache restored\nAfter the fix.\nFinal sentence";
    const start = mem.find(u8, text, "Cache").?;
    var locations: Locations = .{};
    try locations.add(a, &.{text[start..][0..5]}, false, 0);
    try search.excerpt(text, locations);
    try std.testing.expectEqualStrings("\n  ... Before the fix\n  Cache restored\n  After the fix. ...\n", w.buffered());
}

test "highlights cover the original spelling, including overlapping hits and wrapped words" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var buf: [512]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    const search: Search = .{ .arena = a, .term = .{ .writer = &w, .mode = .escape_codes }, .columns = 8, .now = 0 };
    const text = "Reinstalls café";
    var locations: Locations = .{};
    try locations.add(a, &.{text[0..10]}, false, 0);
    try locations.add(a, &.{text[2..9]}, true, 1);
    try search.title(text, locations);
    try std.testing.expectEqualStrings("\x1b[33mReinstal\x1b[0m\n\x1b[33mls\x1b[0m\x1b[1m café\x1b[0m\n", w.buffered());
}

test "a passage matching both words wins over a title or a single repeated word" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const first = "Cache cache";
    const second = "Restore the cache";
    var locations: Locations = .{};
    try locations.add(a, &.{ first[0..5], first[6..], second[12..] }, false, 0);
    try locations.add(a, &.{second[0..7]}, false, 1);
    var match: retrieval.Match = .{
        .project = null,
        .record = mem.zeroInit(lorebin.Record.Summary, .{ .type = .fact, .title = "Cache restore" }),
        .reasons = &.{},
        .locations = locations,
        .passages = &.{
            .{ .text = "Cache restore", .line = 1, .heading = "" },
            .{ .text = first, .line = 7, .heading = "" },
            .{ .text = second, .line = 9, .heading = "" },
        },
    };
    try std.testing.expectEqualStrings(second, bestPassage(match).?);
    match.locations = .{};
    try std.testing.expectEqualStrings(first, bestPassage(match).?);
    match.passages = match.passages[0..1];
    try std.testing.expect(bestPassage(match) == null);
}

const lorebin = @import("lorebin");
const std = @import("std");
const mem = std.mem;
const Output = @import("Output.zig");
const List = Output.List;
const terminal = Output.terminal;
const Project = lorebin.storage.Project;
const review = lorebin.search.review;
const Trace = lorebin.search.history.Trace;
const diff = lorebin.search.diff;
const Registry = lorebin.storage.Registry;
const Record = lorebin.Record;
const index = lorebin.search.Index;
const retrieval = lorebin.search.retrieval;
const source = lorebin.search.source;
const evidence = lorebin.storage.evidence;
const graph = lorebin.search.graph;
const model = Record.model;
const memory = lorebin.search.recall;
const connected = memory.connected;
const Locations = lorebin.search.ContextQuery.Locations;
const Color = std.Io.Terminal.Color;
const Str = []const u8;
const arguments = @import("arguments.zig");
const checkout = arguments.checkout;
const browse = @import("browse.zig");
const listing = @import("listing.zig");
const invalid = arguments.invalid;
const Args = arguments.Args;

const Search = struct {
    const default_limit = 5;
    const View = arguments.SearchView;

    arena: mem.Allocator,
    term: std.Io.Terminal,
    columns: usize,
    now: u64,

    fn render(init: std.process.Init, current: ?Project, registry: ?Registry, matches: retrieval.Result, view: View, limit: ?usize, out: Output) !void {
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

    fn titles(arena: mem.Allocator, result: retrieval.Result, coverage: ?connected.Coverage, weak: bool, unmatched: []const Str, out: Output) !void {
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
                id = .{ .text = try s.arena.print("{s}/{s}", .{ qualifier.?, record.id }) };
            };
            const label = List.recordLabel(record.type, record.status);
            const status = if (record.type == .task) null else record.status;
            const age = try terminal.age(s.arena, s.now, record.updated);
            try terminal.metadata(s.term, s.columns, .spaced, id, &.{ label, status, age, record.slug, project });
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
};

pub fn printRecall(result: memory.Result, arena: mem.Allocator, list: *List) !void {
    const w = list.term.writer;
    for (result.attention) |item| try list.notice(arena, item);
    if (result.coverage) |coverage| {
        for (coverage.skipped) |skip| try list.warningField("Skipped", try arena.print("{s} ({t})", .{ skip.project, skip.reason }), null);
        for (coverage.corrections) |fix| try list.field("Spelling", try arena.print("{s} in {s} -> {s}", .{ fix.spelling.from, fix.project, fix.spelling.to }));
    }
    if (result.correction) |fix| try list.correction(fix);
    if (result.empty_store) return w.writeAll(if (result.coverage == null) "No recorded engineering memory in this checkout.\n" else "No recorded engineering memory in the searched projects.\n");
    if (result.matches.len == 0 and result.omitted == 0) return w.writeAll("No relevant engineering memory found.\n");
    if (result.unmatched.len != 0)
        try terminal.line(list.term, .dim, "Unmatched words: {s}", .{try List.unmatchedWords(arena, result.unmatched)});
    if (result.weak) try list.weak();
    list.spaced = true;
    list.shared_paths = result.coverage == null and result.matches.len > 1;
    var all_unverified = true;
    for (result.matches) |match| {
        if (match.record.conflicts_with != null or match.superseded_by.len != 0) list.shared_paths = false;
        if (match.check.status != .unverified) all_unverified = false;
    }
    const shared_verification = list.shared_paths and all_unverified and result.leads.len == 0;
    for (result.matches) |match| {
        const record = match.record;
        try list.details(arena, record, match);
        if (match.project) |p| {
            try list.idField(if (p.local) "Local" else "Outside lead", try arena.print("{s}/{s}", .{ p.id, record.id }));
            if (!p.local) try list.field("Checkout", p.root);
        }
        try list.replacements(match.superseded_by);
        try list.passages(record, match.passages, match.omitted_context);
        if (!shared_verification) try list.assessment(arena, match.check);
        try list.links(arena, match.sources.links);
        if (!list.shared_paths) try list.field("Path", try arena.print("{s}:{d}", .{ record.path, match.passages[0].line }));
    }
    for (result.linked) |match| {
        try list.record(match.record);
        try list.field("Via", try match.via.describe(arena));
        try list.replacements(match.superseded_by);
        if (match.summary) |text| try list.field("Summary", text);
    }
    try list.textLeads(arena, result.leads, false);
    if (list.shared_paths) try list.pathTemplate();
    if (shared_verification) try list.field("Verification", "All results unverified");
    try list.omitted(result.omitted, .record, true);
}

fn lookupOptions(comparison: evidence.Options, limit: ?usize, bytes: ?usize) memory.Options {
    var options: memory.Options = .{ .comparison = comparison };
    if (limit) |n| options.limit = n;
    if (bytes) |n| options.max_bytes = n;
    return options;
}

fn runSimilar(init: std.process.Init, args: *Args, root: ?Str, out: Output, selection: Registry.Selection, limit: ?usize) !void {
    const arena = init.arena.allocator();
    if (try args.once("--id")) |ref| {
        if (args.values.items.len != 0) return invalid("Use either --id ID or a title with optional --file and --type filters.", .{});
        return browse.runItem(init, root, out, ref, .{ .similar = .{ .selection = selection, .limit = limit } }, .{});
    }
    var files: std.ArrayList(Str) = .empty;
    while (try args.option("--file")) |path| try files.append(arena, try arguments.recordPath(arena, path));
    const query: lorebin.search.similar.SimilarQuery = .{ .kind = try args.recordType(), .files = files.items, .title = try args.one() };
    const current = try arguments.openCheckout(init, root, selection.allowsNoProject());
    defer if (current) |p| p.close();
    const registry = if (selection.allowsNoProject()) try checkout.registry(init, current, false) else Registry.openLocal(init, current.?);
    defer if (registry) |r| r.close();
    return listing.printSimilar(init, current, registry, .{ .selection = selection, .query = query, .limit = limit }, out);
}

fn runExactRecall(init: std.process.Init, args: *Args, project: Project, out: Output, limit: ?usize) !void {
    const subject = try args.once("--subject");
    const context = try arguments.readContext(init, project, args);
    if (try args.once("--run")) |run_id| {
        if (limit != null) return error.InvalidInput;
        const q = lorebin.search.measurements.Query{ .run = run_id, .producer = try args.once("--producer") orelse return error.InvalidInput, .subject = subject orelse return error.InvalidInput, .metric = try args.once("--metric") orelse return error.InvalidInput, .event = try args.once("--event"), .from = try args.once("--from"), .to = try args.once("--to"), .conditions = context.conditions };
        try args.done();
        const result = try lorebin.search.measurements.read(project, q);
        if (out.json) return out.result(result);
        if (result.value) |value| try out.term.writer.print("{d}{s}{s}\n", .{ value, if (result.unit == null) "" else " ", result.unit orelse "" }) else try out.term.writer.print("{t}\n", .{result.status});
        for (result.sources) |item| try out.term.writer.print("{s}  {s}  {d} {s}\n", .{ item.id, item.event, item.value, item.unit orelse "" });
        return;
    }
    if (try args.once("--line")) |location| {
        if (subject != null or context.conditions.len != 0) return invalid("Use --line without --subject or --context.", .{});
        const options = lookupOptions(context.comparison, limit, try args.count("--max-bytes", 0));
        try args.done();
        const path, const digits = mem.cutScalarLast(u8, location, ':') orelse return error.InvalidLocation;
        return recallLine(init, project, out, path, digits, options);
    }
    const candidate = subject orelse try args.one();
    if (subject != null) try args.done();
    const catalog = try graph.select(project, candidate, true);
    return browse.printGraph(out, project.arena, try graph.recall(catalog, candidate, try arguments.versionContext(context), limit orelse 10));
}

pub fn runRecall(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const arena = init.arena.allocator();
    var selection = try args.selection(arena);
    const limit = try args.limit();
    if (args.remove("--similar") != null) return runSimilar(init, args, root, out, selection, limit);
    if (selection.mode == .worktrees) return invalid("Use --worktrees with recall --similar. Use --local for this checkout.", .{});
    const steps = try args.count("--depth", 1);
    if (steps != null and selection.mode != .connected) return invalid("Use --depth with --connected.", .{});
    const current = try arguments.openCheckout(init, root, selection.allowsNoProject());
    defer if (current) |p| p.close();
    if (args.flagIndex("--run") != null or args.flagIndex("--subject") != null or args.flagIndex("--context") != null or args.flagIndex("--line") != null) {
        if (selection.mode != null and selection.mode != .local) return invalid("Line, subject and run lookups are local.", .{});
        return runExactRecall(init, args, current.?, out, limit);
    }

    const view = try args.action(Search.View, .normal);
    const broad = args.remove("--broad") != null or view == .full;
    const expand = args.remove("--expand") != null;
    const bytes = try args.count("--max-bytes", 0);
    if (view == .titles and bytes != null) return invalid("Use --limit to cap titles and omit --max-bytes.", .{});
    const comparison = if (broad or view == .titles) evidence.Options{} else try arguments.comparisonOptions(arena, args);
    const kind = try args.recordType();
    var query: index.Query = .{
        .kind = kind,
        .status = try args.statusFilter(kind),
        .tag = try args.once("--tag"),
    };
    const file = try args.once("--file");
    const unfiltered = !broad and view != .titles and query.kind == null and query.status == null and query.tag == null;
    if (expand and (!unfiltered or file != null))
        return invalid("Use --expand with an unfiltered local text search.", .{});
    const local_context = if (unfiltered and (selection.mode == null or selection.mode == .local))
        try arguments.versionContext(.{ .project = current.?, .env = init.environ_map, .conditions = &.{}, .comparison = comparison })
    else
        null;
    if (file) |value| {
        query.file = evidence.relativePath(try arguments.recordPath(arena, value)) orelse return error.InvalidInput;
        if (args.values.items.len != 0) query.text = try args.one();
    } else {
        const text = mem.trim(u8, try args.raw(), " \t\r\n");
        if (text.len == 0) return error.InvalidInput;
        query.text = text;
        if (local_context != null and model.validName(text) and mem.findScalar(u8, text, '.') != null) {
            const catalog = try graph.select(local_context.?.project, text, true);
            if (catalog.records.count() != 0) {
                if (expand) return invalid("Use --expand with a text search.", .{});
                if (view == .brief or bytes != null) return invalid("Use --brief and --max-bytes with text or file lookups.", .{});
                return browse.printGraph(out, arena, try graph.recall(catalog, text, local_context.?, limit orelse 10));
            }
        }
    }

    const registry = if (selection.mode == null or selection.mode == .local)
        Registry.openLocal(init, current.?)
    else
        try checkout.registry(init, current, false);
    defer if (registry) |r| r.close();
    if (selection.mode == null)
        selection.mode = if (registry != null and (registry.?.searchScope(current.?, null) catch .local) == .connected) .connected else .local;
    if (selection.mode == .projects) try selection.resolve(registry.?);

    if (expand and selection.mode != .local) return invalid("Use --local with --expand.", .{});
    const options = lookupOptions(comparison, limit, bytes);
    if (!broad) {
        query.budget = recallBudget(options, selection.mode != .local, expand);
    } else if (view == .titles) {
        query.budget = .{ .titles = limit orelse Search.default_limit };
    } else if (bytes) |n| {
        query.budget = .{ .passage_bytes = n };
    } else if (view == .full) {
        query.budget = .{ .passage_bytes = std.math.maxInt(usize) };
    }
    const projects = if (selection.mode != .local)
        try connected.collect(current, registry.?, selection, steps orelse 1, query)
    else
        null;
    if (broad) {
        const result = if (projects) |p| try retrieval.merge(arena, p.groups, query.budget) else try index.search(current.?, query);
        return Search.render(init, current, registry, result, view, limit, out);
    }
    const results = if (projects) |p| try p.evidence(arena) else try connected.local(current.?, query);
    if (view == .titles) {
        const titles = try retrieval.assemble(arena, results.ranked, .{ .titles = options.limit });
        var coverage = results.coverage;
        if (coverage) |*c| c.record_limit_reached = titles.matches.len < results.ranked.order.len + c.deferred;
        return Search.titles(arena, titles, coverage, results.ranked.weak(options.limit), results.ranked.unmatched, out);
    }
    const result = if (projects == null and local_context != null)
        try localResult(init, local_context.?, results, query.file, options, view == .brief)
    else
        try memory.recall(init, current, results, options, view == .brief);
    if (out.json) return out.result(result);
    var list = out.list();
    return printRecall(result, arena, &list);
}

fn recallBudget(options: memory.Options, outside: bool, expand: bool) retrieval.Budget {
    return .{ .recall = .{
        .limit = options.limit,
        .max_bytes = options.max_bytes,
        .connected = outside,
        .expand = expand,
        .reuse_ranking = true,
    } };
}

pub fn question(init: std.process.Init, context: graph.Context, text: Str) !memory.Result {
    const options: memory.Options = .{ .comparison = context.comparison };
    const results = try connected.local(context.project, .{ .text = text, .budget = recallBudget(options, false, false) });
    return localResult(init, context, results, null, options, false);
}

fn localResult(init: std.process.Init, context: graph.Context, results: connected.Result, file: ?Str, options: memory.Options, brief: bool) !memory.Result {
    var result = try memory.recall(init, context.project, results, options, brief);
    if (options.max_bytes != 0)
        result.attention = try lorebin.search.attention.notices(context.project, context.conditions, null, file, options.limit);
    return result;
}

fn recallLine(init: std.process.Init, project: Project, out: Output, path: Str, digits: Str, options: memory.Options) !void {
    if (path.len == 0 or mem.findNone(u8, digits, "0123456789") != null) return error.InvalidLocation;
    const n = std.fmt.parseUnsigned(usize, digits, 10) catch return error.InvalidLocation;
    const line = source.readLine(project, path, n) catch |err| switch (err) {
        error.InvalidInput, error.SymLinkLoop, error.NotDir, error.IsDir, error.StreamTooLong => return error.InvalidLocation,
        else => return err,
    };
    var result = try review.recallLine(project, init.environ_map, line, options);
    result.empty_store = result.matches.len == 0 and result.omitted == 0 and try memory.isEmpty(project);
    if (out.json) return out.result(result);
    try terminal.line(out.term, .bold, "{s}:{d}", .{ result.path, result.line });
    try writeTrace(out, result.history);
    if (result.empty_store) return out.term.writer.writeAll("No recorded engineering memory in this checkout.\n");
    try writeEvidenceMatches(project, out, result);
}

pub fn runReview(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    const commit_id = try args.once("--commit");
    const staged = args.remove("--staged") != null;
    const unstaged = args.remove("--diff") != null;
    if (@as(u8, @intFromBool(staged)) + @intFromBool(unstaged) + @intFromBool(commit_id != null) != 1)
        return invalid("Choose one of --diff, --staged or --commit COMMIT.", .{});
    const comparison = try arguments.comparisonOptions(project.arena, args);
    if (commit_id != null and (comparison.tools.count() != 0 or comparison.dependencies.count() != 0))
        return invalid("Use --tool and --dependency only with --diff or --staged.", .{});
    const options = lookupOptions(comparison, try args.limit(), try args.count("--max-bytes", 0));
    try args.done();
    const target: diff.Target = if (commit_id) |id| .{ .commit = id } else if (staged) .staged else .diff;
    var result = try review.changes(project, init.environ_map, target, options);
    result.empty_store = result.matches.len == 0 and result.omitted == 0 and try memory.isEmpty(project);
    if (out.json) return out.result(result);
    const w = out.term.writer;
    switch (result.mode) {
        .diff => try terminal.line(out.term, .bold, "Memories for unstaged changes (inspect the patch with 'git diff')", .{}),
        .staged => try terminal.line(out.term, .bold, "Memories for staged changes (inspect the patch with 'git diff --staged')", .{}),
        .commit => {
            const commit = result.commit.?;
            try terminal.line(out.term, .bold, "Commit {s}", .{commit.hash});
            try w.print("{s}\n", .{commit.subject});
            if (commit.body.len > 0) try w.print("\n{s}\n", .{commit.body});
            if (commit.truncated) try w.writeAll("Commit message truncated.\n");
            if (commit.parent) |parent| try w.print("Compared with first parent {s}.\n", .{parent});
            const trace = result.history.?;
            switch (trace.status) {
                .no_reference => try w.writeAll("No task ID in the commit subject.\n"),
                .unknown_task => try w.print("The subject names {s}, which is not a local task.\n", .{trace.reference.?}),
                .found => try w.print("Linked task {s}.\n", .{trace.reference.?}),
                else => unreachable,
            }
        },
    }
    const skipped = result.skipped;
    if (skipped.patch) |reason| {
        try w.writeAll(switch (reason) {
            .too_large => "Skipped the patch because Git output exceeded the size limit.\n",
            .shallow => "Skipped the patch at the shallow history boundary.\n",
            .unmerged => "Skipped the patch because the index contains unmerged paths.\n",
        });
    } else if (result.files.len == 0) {
        if (result.mode != .commit) return w.writeAll("No changes to tracked project files.\n");
        try w.writeAll("No changes to project files.\n");
    } else {
        var total = skipped.files;
        for (result.files) |file| total += @intFromBool(file.skipped == null);
        try w.print("{d} changed {s} in this project.\n", .{ total, if (total == 1) "file" else "files" });
        for (result.files) |file| {
            if (file.skipped) |reason| {
                try w.print("Skipped {s} ({t}).\n", .{ try arguments.displayPath(project.arena, file.new_path orelse file.old_path orelse "(invalid path)"), reason });
            } else if (file.old_path != null and file.new_path != null and !mem.eql(u8, file.old_path.?, file.new_path.?)) {
                try w.print("Renamed {s} to {s}.\n", .{ try arguments.displayPath(project.arena, file.old_path.?), try arguments.displayPath(project.arena, file.new_path.?) });
            }
        }
    }
    if (skipped.files != 0 or skipped.lines != 0)
        try w.print("Skipped files: {d}. Skipped lines: {d}.\n", .{ skipped.files, skipped.lines });
    if (skipped.identifiers) try w.print("Only the first {d} distinct identifiers were searched.\n", .{review.max_review_names});
    if (skipped.candidates) try w.writeAll("Some candidate records were skipped at the search limit.\n");
    if (skipped.patch != null and result.matches.len == 0 and result.omitted == 0) return;
    if (result.empty_store) return w.writeAll("No recorded engineering memory in this checkout.\n");
    try writeEvidenceMatches(project, out, result);
}

fn writeTrace(out: Output, trace: Trace) !void {
    const w = out.term.writer;
    switch (trace.status) {
        .unavailable => try w.writeAll("Git history is unavailable for this line.\n"),
        .shallow => try w.writeAll("Git history is incomplete at the shallow clone boundary.\n"),
        .uncommitted => try w.writeAll("This line has uncommitted changes.\n"),
        .no_reference => try w.print("Commit {s} has no task ID prefix.\n", .{trace.commit.?}),
        .unknown_task => try w.print("Commit {s} names {s}, which is not a local task.\n", .{ trace.commit.?, trace.reference.? }),
        .found => try w.print("Commit {s} names task {s}.\n", .{ trace.commit.?, trace.reference.? }),
    }
}

fn writeEvidenceMatches(project: Project, out: Output, result: anytype) !void {
    var list = out.list();
    list.spaced = true;
    const arena = project.arena;
    const w = out.term.writer;
    const reviewing = @TypeOf(result) == review.Review;
    const trace = if (reviewing) result.history orelse Trace{} else result.history;
    if (result.matches.len == 0) {
        if (result.omitted > 0) return w.writeAll("No matching passage fits the byte budget.\n");
        return w.writeAll("No matching evidence in local records.\n");
    }
    try w.writeByte('\n');
    for (result.matches) |match| {
        try list.record(match.record);
        if (match.check) |check| try list.assessment(arena, check);
        if (match.file) |file| try list.field("Related file", file);
        if (match.locations) |locations| {
            const count = @min(4, locations.len);
            for (locations[0..count]) |location| {
                const text = try arena.print("{s}:{d} ({s})", .{ try arguments.displayPath(arena, location.path), location.line, location.name });
                try list.field(if (location.side == .old) "Removed" else "Added", text);
            }
            if (locations.len > count) try list.field("Other lines", try arena.print("{d} more in --json", .{locations.len - count}));
            if (match.omitted_locations != 0) try list.field("Omitted lines", try arena.print("{d}", .{match.omitted_locations}));
        }
        if (match.git) |link| {
            const reason = switch (link.relation) {
                .subject => "Named in the commit subject",
                .cites_task => try arena.print("{s}:{d} cites task {s}", .{ link.id, link.line.?, trace.reference.? }),
                .cited_by_task => try arena.print("Task {s}:{d} cites {s}", .{ trace.reference.?, link.line.?, link.id }),
            };
            try list.field("Git link", reason);
        }
        if (match.identifier) |identifier| {
            const terms = try mem.join(arena, ", ", identifier.terms);
            const reason = if (mem.eql(u8, identifier.name, terms)) terms else try arena.print("{s} matched {s}", .{ identifier.name, terms });
            try list.field(if (match.edited_identifier) "Check change" else if (match.git == null) "Text only" else "Text match", reason);
            if (identifier.via) |via| try list.field("Earlier record", try arena.print("{s}:{d}", .{ via.id, via.line }));
        }
        try list.field("Path", try arena.print("{s}:{d}", .{ match.record.path, match.passage.line }));
        try list.passages(match.record, match.context.passages, match.context.omitted);
        if (match.findings) |extra| {
            try list.field("Path", try arena.print("{s}:{d}", .{ match.record.path, extra.line }));
            try list.passage(extra.heading, extra.text);
        }
    }
    try list.omitted(result.omitted, .match, true);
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
    try std.testing.expectEqualStrings("\x1b[33mReinstal\x1b[0m\n\x1b[33mls\x1b[0m café\n", w.buffered());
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
        .record = mem.zeroInit(Record.Summary, .{ .type = .fact, .title = "Cache restore" }),
        .reasons = &.{},
        .locations = locations,
        .passages = &.{
            .{ .text = "Cache restore", .line = 1, .heading = "" },
            .{ .text = first, .line = 7, .heading = "" },
            .{ .text = second, .line = 9, .heading = "" },
        },
    };
    try std.testing.expectEqualStrings(second, Search.bestPassage(match).?);
    match.locations = .{};
    try std.testing.expectEqualStrings(first, Search.bestPassage(match).?);
    match.passages = match.passages[0..1];
    try std.testing.expect(Search.bestPassage(match) == null);
}

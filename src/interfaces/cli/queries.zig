const checkout = @import("checkout.zig");
const lorebin = @import("lorebin");
const std = @import("std");
const mem = std.mem;
const terminal = @import("terminal.zig");
const Project = lorebin.storage.Project;
const review = lorebin.search.review;
const Trace = lorebin.search.history.Trace;
const diff = lorebin.search.diff;
const Registry = lorebin.storage.Registry;
const Record = lorebin.Record;
const Search = @import("Search.zig");
const Output = @import("Output.zig");
const index = lorebin.search.Index;
const retrieval = lorebin.search.retrieval;
const source = lorebin.search.source;
const verification_history = lorebin.storage.verification;
const evidence = lorebin.storage.evidence;
const graph = lorebin.search.graph;
const GraphOutput = @import("Graph.zig");
const model = Record.model;
const memory = lorebin.search.recall;
const connected = lorebin.search.connected_recall;
const Str = []const u8;
const arguments = @import("arguments.zig");
const browse = @import("browse.zig");
const context_query = @import("context.zig");
const listing = @import("listing.zig");
const invalid = arguments.invalid;
const Args = arguments.Args;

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
    const context = try context_query.readContext(init, project, args);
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
    return GraphOutput.print(out, project.arena, try graph.recall(catalog, candidate, try context_query.versionContext(context), limit orelse 10));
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
    const comparison = if (broad or view == .titles) evidence.Options{} else try context_query.comparisonOptions(arena, args);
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
        try context_query.versionContext(.{ .project = current.?, .env = init.environ_map, .conditions = &.{}, .comparison = comparison })
    else
        null;
    if (file) |value| {
        query.file = verification_history.relativePath(try arguments.recordPath(arena, value)) orelse return error.InvalidInput;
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
                return GraphOutput.print(out, arena, try graph.recall(catalog, text, local_context.?, limit orelse 10));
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
        query.budget = .{ .recall = .{
            .limit = options.limit,
            .max_bytes = options.max_bytes,
            .connected = selection.mode != .local,
            .expand = expand,
            .reuse_ranking = true,
        } };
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
    var result = try memory.recall(init, current, results, options, view == .brief);
    if (local_context) |context| {
        if (projects == null and options.max_bytes != 0)
            result.attention = try lorebin.search.attention.notices(context.project, context.conditions, null, query.file, options.limit);
    }
    if (out.json) return out.result(result);
    var list = out.list();
    return @import("RecallOutput.zig").recall(result, arena, &list);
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
    const comparison = try context_query.comparisonOptions(project.arena, args);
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

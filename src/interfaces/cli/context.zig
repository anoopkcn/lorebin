const lorebin = @import("lorebin");
const std = @import("std");
const mem = std.mem;
const Project = lorebin.storage.Project;
const Record = lorebin.Record;
const Output = @import("Output.zig");
const evidence = lorebin.storage.evidence;
const graph = lorebin.search.graph;
const GraphOutput = @import("Graph.zig");
const model = Record.model;
const arguments = @import("arguments.zig");
const invalid = arguments.invalid;
const Args = arguments.Args;
const eq = arguments.eq;

pub fn comparisonOptions(arena: mem.Allocator, args: *Args) !evidence.Options {
    var options: evidence.Options = .{};
    inline for (.{ "tool", "dependency" }) |kind| {
        const values = if (comptime mem.eql(u8, kind, "tool")) &options.tools else &options.dependencies;
        while (try args.option("--" ++ kind)) |pair| {
            const name, const value = evidence.version(pair) catch return invalid("Use --{s} NAME=VERSION.", .{kind});
            if (try values.fetchPut(arena, name, value) != null) return invalid("Supply only one --{s} version for {s}.", .{ kind, name });
        }
    }
    return options;
}

pub fn showStale(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    var options = try comparisonOptions(project.arena, args);
    options.since = try args.once("--since");
    const limit = try args.limit();
    if (args.values.items.len != 0) return invalid("Remove {s} from 'doctor --stale'. Use 'show ID --evidence' for a single record.", .{args.values.items[0]});
    const reports = try evidence.stale(project, init.environ_map, options);
    const shown = reports[0..@min(limit orelse reports.len, reports.len)];
    if (out.json) return out.result(shown);
    if (shown.len == 0) return out.term.writer.writeAll("No changed verification conditions found.\n");
    var list = out.list();
    for (shown) |report| {
        try list.header(report.id, "stale", .yellow, report.title, null);
        try list.field("Last check", report.at orelse report.verified orelse "Not recorded");
        try list.warningField("Recheck", try report.warning(project.arena), null);
    }
    try list.omitted(reports.len - shown.len, .record, false);
}

pub fn showEvidence(init: std.process.Init, project: Project, record: Record, options: evidence.Options, out: Output) !void {
    const arena = project.arena;
    const report = try evidence.inspect(project, init.environ_map, try .fromRecord(arena, record), options);
    if (out.json) return out.result(report);
    var list = out.list();
    try list.record(record.summary);
    try list.field("Last check", report.at orelse report.verified orelse "Not recorded");
    if (report.at != null) {
        try list.field("Commit", report.commit orelse "Unavailable");
        try list.field("Local edits", if (report.local_edits) |dirty| if (dirty) "Yes" else "No" else "Unknown");
    }
    for (report.changed) |condition| try list.warningField("Changed", try condition.describe(arena), null);
    for (report.unknown) |condition| try list.field("Unknown", try condition.describe(arena));
    for (report.unchanged) |condition| try list.field("Unchanged", try condition.describe(arena));
    try list.field("Path", report.path);
}

pub fn readContext(init: std.process.Init, project: Project, args: *Args) !graph.Context {
    const arena = project.arena;
    const comparison = try comparisonOptions(arena, args);
    var context: std.ArrayList(model.Condition) = .empty;
    while (try args.option("--context")) |value| try model.Condition.add(&context, arena, value);
    return .{ .project = project, .env = init.environ_map, .conditions = context.items, .comparison = comparison };
}

pub fn versionContext(context: graph.Context) !graph.Context {
    const arena = context.project.arena;
    var conditions: std.ArrayList(model.Condition) = .empty;
    try conditions.appendSlice(arena, context.conditions);
    inline for (.{ "tools", "dependencies" }, .{ "tool.", "dependency." }) |field, prefix| {
        var it = @field(context.comparison, field).iterator();
        while (it.next()) |pair| {
            const name = try mem.concat(arena, u8, &.{ prefix, pair.key_ptr.* });
            if (!model.validName(name)) continue;
            for (conditions.items) |c| if (eq(c.name, name)) return error.InvalidInput;
            try conditions.append(arena, .{ .name = name, .value = pair.value_ptr.* });
        }
    }
    var result = context;
    result.conditions = conditions.items;
    return result;
}

pub fn runGraph(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    const arena = project.arena;
    const context = try versionContext(try readContext(init, project, args));
    if (args.topic == .resolve) {
        const result = try graph.resolve(try args.one(), context);
        return GraphOutput.printResolution(out, arena, result);
    }
    const relation = if (try args.once("--relation")) |name| try arguments.parseLinkField(name) else null;
    const view: graph.View = if (args.topic.show == .trace) .trace else .direct;
    const brief = view == .trace and args.remove("--brief") != null;
    const depth = if (view == .direct) 1 else try args.count("--depth", 0) orelse 2;
    const limit = try args.limit() orelse 30;
    const id = try project.resolve(try args.one());
    const result = try graph.traverse(id, context, view, relation, depth, limit);
    if (view == .trace) return GraphOutput.printTrace(out, arena, result, brief);
    return GraphOutput.print(out, arena, result);
}

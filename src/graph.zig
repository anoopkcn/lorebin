const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const sync = @import("sync.zig");
const metadata = @import("metadata.zig");
const Project = @import("Project.zig");
const Catalog = @import("Catalog.zig");
const Record = @import("Record.zig");
const Replacements = @import("Replacements.zig");
const List = @import("List.zig");
const terminal = @import("terminal.zig");
const model = Record.model;
const Str = []const u8;
const evidence = @import("evidence.zig");

pub const Context = struct {
    project: Project,
    env: *const std.process.Environ.Map,
    conditions: []const model.Condition,
    comparison: evidence.Options,

    fn assess(context: Context, nodes: []Node, bases: []const evidence.Baseline) !void {
        const checks = try evidence.assess(context.project, context.env, bases, context.comparison);
        for (nodes, checks) |*node, check| node.check = check;
    }

    fn assessCatalog(context: Context, catalog: Catalog, nodes: []Node) !void {
        const bases = try catalog.arena.alloc(evidence.Baseline, nodes.len);
        for (nodes, bases) |node, *base| base.* = try .fromRecord(catalog.arena, catalog.records.get(node.record.id).?.*);
        try context.assess(nodes, bases);
    }
};

fn fromIndex(db: *sql.sqlite3, arena: mem.Allocator, subject: Str, descendants: bool) !Catalog {
    const statement = try sqlite.prepare(db, if (descendants)
        "SELECT doc FROM records WHERE subject = ?1 OR (subject >= ?1 || '.' AND subject < ?1 || '/') ORDER BY id"
    else
        "SELECT doc FROM records WHERE subject = ?1 ORDER BY id");
    defer _ = sql.sqlite3_finalize(statement);
    try sqlite.bind(statement, 1, subject);
    const rows = try metadata.Rows.init(db, metadata.selects);
    defer rows.deinit();
    var found = Catalog{ .arena = arena };
    while (try sqlite.step(statement)) {
        const record = try arena.create(Record);
        record.* = try rows.read(arena, sql.sqlite3_column_int64(statement, 0), true);
        try found.records.put(arena, record.summary.id, record);
    }
    return found;
}

pub fn select(project: Project, subject: Str, descendants: bool) !Catalog {
    if (!model.validName(subject)) return error.InvalidInput;
    return sync.query(Catalog, project, fromIndex, .{ project.arena, subject, descendants }) catch |err| {
        if (!sync.canFallback(err)) return err;
        const all = try Catalog.load(project);
        var found = Catalog{ .arena = project.arena };
        for (all.records.values()) |record| {
            const path = record.subject orelse continue;
            if (if (descendants) model.within(path, subject) else mem.eql(u8, path, subject))
                try found.records.put(project.arena, record.summary.id, record);
        }
        return found;
    };
}

const Node = struct {
    record: Record.Summary,
    subject: ?Str,
    conditions: []const model.Condition,
    content: Record.Content,
    links: []const Record.Link,
    applicability: model.Applicability,
    check: evidence.Assessment,
    summary: ?Str,
    superseded_by: []const Str,
    lifecycle: enum { current, superseded, unapproved, overridden, closed },
    depth: usize = 0,
    via: ?Edge = null,

    fn init(record: *const Record, history: Replacements, applicability: model.Applicability) Node {
        const summary = history.annotate(record.summary);
        const replacements = history.forId(summary.id);
        var intro = record.sections[0].paragraphs();
        const text = intro.next();
        return .{
            .summary = if (text != null and text.?.len <= 640) text else null,
            .record = summary,
            .subject = record.subject,
            .conditions = record.conditions,
            .content = record.content.preview(640),
            .links = record.links,
            .applicability = applicability,
            .check = .{ .id = record.summary.id, .status = .unverified, .verified = record.verified },
            .superseded_by = replacements,
            .lifecycle = if (replacements.len != 0) .superseded else if (Record.isUnapproved(summary.status)) .unapproved else if (record.taskHasStatus("CLOSED")) .closed else .current,
        };
    }

    fn print(node: Node, arena: mem.Allocator, list: *List) !void {
        try list.details(arena, node.record, node);
        if (node.via) |via| try list.field("Via", try via.describe(arena));
        if (node.summary) |text| try list.field("Summary", text);
        if (node.content.evidence) |text| try list.field("Evidence", text);
        if (node.lifecycle != .closed) {
            if (node.content.next) |text| try list.field("Next step", text);
        }
        try list.field("State", try arena.print("{t}, {t}", .{ node.lifecycle, node.applicability }));
        try list.assessment(arena, node.check);
        try list.replacements(node.superseded_by);
        try list.links(arena, node.links);
    }
};

pub const Result = struct {
    attention: []const @import("attention.zig").Notice = &.{},
    resolution: ?Choice = null,
    matches: []const Node,
    omitted: usize,

    const BriefMatch = struct {
        record: Record.Summary,
        depth: usize,
        via: ?Edge,
        applicability: model.Applicability,
        superseded_by: []const Str,
    };

    pub fn briefMatches(result: Result, arena: mem.Allocator) ![]const BriefMatch {
        const matches = try arena.alloc(BriefMatch, result.matches.len);
        for (result.matches, matches) |node, *match| match.* = .{
            .record = node.record,
            .depth = node.depth,
            .via = node.via,
            .applicability = node.applicability,
            .superseded_by = node.superseded_by,
        };
        return matches;
    }

    pub fn printTrace(result: Result, arena: mem.Allocator, list: *List, brief: bool) !void {
        if (result.matches.len == 0) return;
        var children: std.StringHashMapUnmanaged(std.ArrayList(usize)) = .empty;
        var tree = TraceTree{ .arena = arena, .term = list.term, .columns = list.columns, .brief = brief };
        for (result.matches, 0..) |node, i| {
            tree.id_width = @max(tree.id_width, node.depth * 4 + node.record.id.len);
            tree.label_width = @max(tree.label_width, tree.label(node.record).len);
            const edge = node.via orelse continue;
            const parent = if (mem.eql(u8, edge.source, node.record.id)) edge.target else edge.source;
            const group = try children.getOrPutValue(arena, parent, .empty);
            try group.value_ptr.append(arena, i);
        }

        const remaining = try arena.alloc([]const usize, result.matches[result.matches.len - 1].depth + 1);
        remaining[0] = &.{0};
        var depth: usize = 0;
        while (true) {
            const siblings = remaining[depth];
            if (siblings.len == 0) {
                if (depth == 0) break;
                depth -= 1;
                continue;
            }
            remaining[depth] = siblings[1..];
            const node = &result.matches[siblings[0]];
            try tree.row(node, remaining[1 .. depth + 1]);
            if (children.get(node.record.id)) |group| {
                depth += 1;
                remaining[depth] = group.items;
            }
        }
        list.started = true;
        try list.omitted(result.omitted, .record, false);
    }

    pub fn print(result: Result, arena: mem.Allocator, list: *List) !void {
        for (result.attention) |notice| try notice.print(arena, list);
        if (result.resolution) |choice| try choice.print(arena, list);
        list.spaced = true;
        for (result.matches) |node| try node.print(arena, list);
        try list.omitted(result.omitted, .record, false);
        if (result.matches.len == 0) try list.term.writer.writeAll("No matching records.\n");
    }
};

const TraceTree = struct {
    arena: mem.Allocator,
    term: std.Io.Terminal,
    columns: usize,
    brief: bool,
    id_width: usize = 0,
    label_width: usize = 7,

    const Path = []const []const usize;

    fn label(tree: TraceTree, record: Record.Summary) Str {
        return if (tree.brief) @tagName(record.type) else List.recordLabel(record.type, record.status);
    }

    fn indent(tree: TraceTree, path: Path) !void {
        for (path) |others| try terminal.write(tree.term, .dim, if (others.len == 0) "    " else "│   ");
    }

    fn line(tree: TraceTree, path: Path, color: ?std.Io.Terminal.Color, text: Str) !void {
        const margin = path.len * 4;
        const available = tree.columns -| margin;
        const width = if (color == null) terminal.titleWidth(text, available) else available;
        var rest = text;
        while (rest.len > 0) {
            try tree.indent(path);
            const end = if (width > 0) terminal.lineEnd(rest, margin, margin + width) else rest.len;
            try terminal.write(tree.term, color, rest[0..end]);
            try tree.term.writer.writeByte('\n');
            rest = mem.trimStart(u8, rest[end..], " \t");
        }
    }

    fn heading(tree: TraceTree, node: *const Node, path: Path) !void {
        const record = node.record;
        const depth = path.len;
        if (depth > 0) {
            const ancestors = path[0 .. depth - 1];
            if (depth == 1 or !tree.brief) {
                try tree.indent(ancestors);
                try terminal.line(tree.term, .dim, "│", .{});
            }
            try tree.indent(ancestors);
            try terminal.write(tree.term, .dim, if (path[depth - 1].len == 0) "└── " else "├── ");
        }
        const term = tree.term;
        const used = depth * 4 + record.id.len;
        const name = tree.label(record);
        const narrow = tree.columns != 0 and tree.id_width + tree.label_width + "  []  Starting memory".len > tree.columns;
        const width = if (narrow) used else tree.id_width;
        const gap = if (narrow) 2 else tree.label_width - name.len + 2;
        try terminal.write(term, terminal.id_color, record.id);
        try term.writer.splatByteAll(' ', width - used + 2);
        try term.writer.print("[{s}]", .{name});
        const steps = if (depth == 0) "Starting memory" else try tree.arena.print("{d} step{s}", .{ depth, if (depth == 1) "" else "s" });
        const end = width + name.len + 4 + gap + steps.len;
        if (tree.columns != 0 and end > tree.columns) {
            try term.writer.writeByte('\n');
            try tree.indent(path);
        } else try term.writer.splatByteAll(' ', gap);
        try terminal.write(term, if (depth == 0) .bold else .dim, steps);
        if (tree.brief) return term.writer.writeByte('\n');
        const edge = node.via orelse return term.writer.writeByte('\n');
        const arrow: Str = if (mem.eql(u8, edge.source, record.id)) "←" else "→";
        const relation = try edge.properties.describe(tree.arena, edge.relation);
        const link = try tree.arena.print("{s} {s}", .{ arrow, relation });
        const space: usize = if (depth == 1) 4 else 3;
        if (tree.columns != 0 and terminal.endColumn(link, end + space) > tree.columns) {
            try term.writer.writeByte('\n');
            return tree.line(path, .green, link);
        }
        try term.writer.splatByteAll(' ', space);
        try terminal.line(term, .green, "{s}", .{link});
    }

    fn row(tree: TraceTree, node: *const Node, path: Path) !void {
        try tree.heading(node, path);
        if (tree.brief) return;
        const record = node.record;
        const title = if (record.slug) |slug| try tree.arena.print("{s} · {s}", .{ record.title, slug }) else record.title;
        try tree.line(path, null, title);
        if (record.type != .task) {
            if (record.status) |status| try tree.line(path, .yellow, status);
        }
        if (record.conflicts_with) |id| try tree.line(path, .yellow, try tree.arena.print("Conflicts with: {s}", .{id}));
        if (node.applicability != .matches) try tree.line(path, .yellow, try tree.arena.print("Context: {t}", .{node.applicability}));
        for (node.superseded_by) |id| try tree.line(path, .yellow, try tree.arena.print("Superseded by: {s}", .{id}));
    }
};

const Choice = struct {
    subject: Str,
    status: enum { resolved, unknown, conflict } = .unknown,
    data: ?model.Data = null,
    ids: []const Str = &.{},
    missing: []const Str = &.{},

    fn relevant(choice: Choice, node: Node) bool {
        if (node.record.type != .rule or node.lifecycle != .current) return false;
        return switch (choice.status) {
            .unknown => node.applicability == .unknown,
            .resolved, .conflict => node.applicability == .matches,
        };
    }

    fn before(choice: Choice, a: Node, b: Node) bool {
        return choice.relevant(a) and !choice.relevant(b);
    }

    fn print(result: Choice, arena: mem.Allocator, list: *List) !void {
        var heading: List = .{ .term = list.term, .columns = list.columns, .key_width = 0 };
        try heading.item(result.subject, @tagName(result.status), switch (result.status) {
            .resolved => .green,
            .unknown => .dim,
            .conflict => .yellow,
        }, if (result.data) |d| d.bytes else null);
        if (result.missing.len != 0) try list.warningField("Missing context", try mem.join(arena, ", ", result.missing), null);
        switch (result.status) {
            .resolved => {},
            .unknown => if (result.missing.len == 0) try list.field("Reason", "No approved rule applies."),
            .conflict => try list.warningField("Reason", "Applicable rules disagree. No value selected.", null),
        }
        list.started = true;
        list.spaced = true;
    }
};

const Rules = struct {
    choice: Choice,
    candidates: std.StringArrayHashMapUnmanaged(Node) = .empty,

    fn evaluate(subject: Str, catalog: Catalog, history: Replacements, context: Context) !Rules {
        const arena = catalog.arena;
        var rules = Rules{ .choice = .{ .subject = subject } };
        var overridden: std.StringHashMapUnmanaged(void) = .empty;
        for (catalog.records.values()) |record| {
            if (record.summary.type != .rule and record.summary.type != .fact) continue;
            if (!mem.eql(u8, record.subject orelse "", subject)) continue;
            const node = Node.init(record, history, model.compare(record.conditions, context.conditions));
            try rules.candidates.put(arena, record.summary.id, node);
            if (node.lifecycle != .current or node.applicability != .matches or record.summary.type != .rule) continue;
            for (record.links) |link| {
                if (link.kind != .EXTENDS) continue;
                const target = catalog.records.get(link.target) orelse continue;
                if (record.domain().overrides(target.domain())) try overridden.put(arena, link.target, {});
            }
        }
        const result = &rules.choice;
        var chosen: std.ArrayList(Str) = .empty;
        var missing: std.StringArrayHashMapUnmanaged(void) = .empty;
        var conflict = false;
        for (rules.candidates.values()) |*node| {
            if (node.lifecycle != .current or node.record.type != .rule) continue;
            if (overridden.contains(node.record.id)) {
                node.lifecycle = .overridden;
                continue;
            }
            switch (node.applicability) {
                .changed => continue,
                .unknown => {
                    for (node.conditions) |condition| {
                        if (model.compare(&.{condition}, context.conditions) == .unknown)
                            try missing.put(arena, condition.name, {});
                    }
                    continue;
                },
                .matches => {},
            }
            const value = node.content.data;
            if (result.data) |previous| {
                if (!mem.eql(u8, previous.bytes, value.bytes)) conflict = true;
            }
            result.data = value;
            try chosen.append(arena, node.record.id);
        }
        result.missing = missing.keys();
        if (conflict or result.missing.len != 0) result.data = null;
        result.status = if (conflict) .conflict else if (result.data == null) .unknown else .resolved;
        if (result.status == .resolved) result.ids = chosen.items;
        return rules;
    }
};

pub fn recall(catalog: Catalog, subject: Str, context: Context, limit: usize) !Result {
    const history = try Replacements.fromCatalog(catalog);
    const rules = try Rules.evaluate(subject, catalog, history, context);
    const records = catalog.records.values();
    const capacity = @min(limit, records.len);
    var selected: std.StringArrayHashMapUnmanaged(Node) = .empty;
    for (rules.candidates.values()) |node| {
        if (selected.count() == capacity) break;
        if (rules.choice.relevant(node)) try selected.put(catalog.arena, node.record.id, node);
    }
    if (rules.choice.status == .resolved) {
        var start: usize = 0;
        sources: for (0..2) |_| {
            const end = selected.count();
            for (start..end) |i| {
                for (selected.values()[i].links) |link| {
                    if (selected.count() == capacity) break :sources;
                    if (!link.kind.isBasis() or selected.contains(link.target)) continue;
                    const source = catalog.records.get(link.target) orelse continue;
                    if (link.properties.revision) |rev| if (!mem.eql(u8, rev, source.summary.revision)) continue;
                    if (!Record.isEvidence(source.summary.type)) continue;
                    const node = Node.init(source, history, model.compare(source.conditions, context.conditions));
                    if (node.lifecycle == .current and node.applicability == .matches)
                        try selected.put(catalog.arena, link.target, node);
                }
            }
            start = end;
        }
    }
    outer: for ([_]model.Applicability{ .matches, .unknown, .changed }) |state| {
        for ([_]bool{ true, false }) |current| {
            for (records) |record| {
                if (selected.count() == capacity) break :outer;
                if (selected.contains(record.summary.id)) continue;
                if (model.compare(record.conditions, context.conditions) != state) continue;
                const node = rules.candidates.get(record.summary.id) orelse Node.init(record, history, state);
                if ((node.lifecycle == .current) != current) continue;
                try selected.put(catalog.arena, record.summary.id, node);
            }
        }
    }
    const matches = selected.values();
    try context.assessCatalog(catalog, matches);
    return .{
        .attention = try @import("attention.zig").notices(context.project, context.conditions, subject, null, limit),
        .matches = matches,
        .omitted = records.len - matches.len,
        .resolution = if (rules.candidates.count() != 0) rules.choice else null,
    };
}

pub const Resolution = struct {
    choice: Choice,
    candidates: []const Node,

    pub fn jsonStringify(result: Resolution, writer: *std.json.Stringify) !void {
        try writer.beginObject();
        inline for (@typeInfo(Choice).@"struct".field_names) |name| {
            try writer.objectField(name);
            try writer.write(@field(result.choice, name));
        }
        try writer.objectField("candidates");
        try writer.write(result.candidates);
        try writer.endObject();
    }

    pub fn print(result: Resolution, arena: mem.Allocator, list: *List) !void {
        try result.choice.print(arena, list);
        for (result.candidates) |node| try node.print(arena, list);
    }
};

pub fn resolve(subject: Str, context: Context) !Resolution {
    const project = context.project;
    const catalog = try select(project, subject, false);
    const rules = try Rules.evaluate(subject, catalog, try Replacements.fromCatalog(catalog), context);
    const nodes = rules.candidates.values();
    mem.sort(Node, nodes, rules.choice, Choice.before);
    try context.assessCatalog(catalog, nodes);
    return .{ .choice = rules.choice, .candidates = nodes };
}

pub const View = enum { direct, trace };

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

const Step = struct {
    depth: usize,
    via: ?Edge = null,
};

fn follows(link: Record.Link, relation: ?Record.LinkField) bool {
    return if (relation) |only| link.kind == only else link.kind.typed() != null;
}

const Queue = struct {
    arena: mem.Allocator,
    found: std.StringArrayHashMapUnmanaged(Step) = .empty,

    fn add(queue: *Queue, id: Str, next: Str, link: Record.Link, outgoing: bool, depth: usize) !void {
        if (queue.found.contains(next)) return;
        const neighbor = try queue.arena.dupe(u8, next);
        const via = Edge{ .source = if (outgoing) id else neighbor, .relation = link.kind.verb(), .target = if (outgoing) neighbor else id, .properties = link.properties };
        try queue.found.put(queue.arena, neighbor, .{ .depth = depth, .via = via });
    }
};

pub const neighbor_query =
    \\SELECT r.id, l.kind, l.target, l.position, 1, l.supersedes, l.contradicts, l.is_constraint, l.revision FROM records r JOIN links l USING(doc)
    \\JOIN records t ON t.id = l.target WHERE r.id = ?1 AND (l.revision IS NULL OR l.revision = t.revision)
    \\UNION ALL
    \\SELECT r.id, l.kind, l.target, l.position, 0, l.supersedes, l.contradicts, l.is_constraint, l.revision FROM links l JOIN records r USING(doc)
    \\JOIN records t ON t.id = l.target WHERE l.target = ?1 AND (l.revision IS NULL OR l.revision = t.revision) ORDER BY 1, 4
;

pub fn readEdge(arena: mem.Allocator, edges: *sql.sqlite3_stmt) !Record.Link {
    return .{
        .kind = std.meta.stringToEnum(Record.LinkField, try sqlite.column(edges, 1)) orelse return error.CorruptIndex,
        .target = try sqlite.column(edges, 2),
        .properties = try metadata.readLinkProperties(arena, edges, 5),
        .line = 0,
    };
}

const Indexed = struct {
    edges: *sql.sqlite3_stmt,
    lookup: *sql.sqlite3_stmt,
    rows: metadata.Rows,
    relation: ?Record.LinkField,

    fn expand(store: Indexed, queue: *Queue, id: Str, level: usize) !void {
        try sqlite.check(sql.sqlite3_reset(store.edges));
        try sqlite.bind(store.edges, 1, id);
        while (try sqlite.step(store.edges)) {
            const outgoing = sql.sqlite3_column_int(store.edges, 4) != 0;
            const link = try readEdge(queue.arena, store.edges);
            if (!follows(link, store.relation)) continue;
            const next = if (outgoing) link.target else try sqlite.column(store.edges, 0);
            try queue.add(id, next, link, outgoing, level);
        }
    }

    fn read(store: Indexed, arena: mem.Allocator, id: Str) !Record {
        try sqlite.check(sql.sqlite3_reset(store.lookup));
        try sqlite.bind(store.lookup, 1, id);
        if (!try sqlite.step(store.lookup)) return error.MissingRecord;
        return store.rows.read(arena, sql.sqlite3_column_int64(store.lookup, 0), true);
    }
};

const InMemory = struct {
    const Neighbor = struct { id: Str, link: Record.Link, outgoing: bool };
    catalog: Catalog,
    edges: std.StringHashMapUnmanaged(std.ArrayList(Neighbor)) = .empty,

    fn expand(store: InMemory, queue: *Queue, id: Str, level: usize) !void {
        const neighbors = store.edges.get(id) orelse return;
        for (neighbors.items) |next| try queue.add(id, next.id, next.link, next.outgoing, level);
    }

    fn read(store: InMemory, _: mem.Allocator, id: Str) !Record {
        const record = store.catalog.records.get(id) orelse return error.MissingRecord;
        return record.*;
    }
};

const Trace = struct {
    arena: mem.Allocator,
    id: Str,
    context: Context,
    view: View,
    relation: ?Record.LinkField,
    depth: usize,
    limit: usize,

    fn walk(trace: Trace, store: anytype, history: Replacements) !Result {
        var queue: Queue = .{ .arena = trace.arena };
        const found = &queue.found;
        try found.put(trace.arena, trace.id, .{ .depth = 0 });
        var i: usize = 0;
        while (i < found.count()) : (i += 1) {
            const depth = found.values()[i].depth;
            if (depth >= trace.depth) break;
            try store.expand(&queue, found.keys()[i], depth + 1);
        }
        const skip = @intFromBool(trace.view == .direct);
        const matches = try trace.arena.alloc(Node, @min(trace.limit, found.count() - skip));
        const bases = try trace.arena.alloc(evidence.Baseline, matches.len);
        for (matches, 0..) |*node, j| {
            const record = try store.read(trace.arena, found.keys()[j + skip]);
            node.* = Node.init(&record, history, model.compare(record.conditions, trace.context.conditions));
            const step = found.values()[j + skip];
            node.depth = step.depth;
            node.via = step.via;
            bases[j] = try .fromRecord(trace.arena, record);
        }
        try trace.context.assess(matches, bases);
        return .{ .matches = matches, .omitted = found.count() - skip - matches.len };
    }

    fn indexed(db: *sql.sqlite3, trace: Trace) !Result {
        const edges = try sqlite.prepare(db, neighbor_query);
        defer _ = sql.sqlite3_finalize(edges);
        const lookup = try sqlite.prepare(db, "SELECT doc FROM records WHERE id = ?");
        defer _ = sql.sqlite3_finalize(lookup);
        const rows = try metadata.Rows.init(db, metadata.selects);
        defer rows.deinit();
        const store = Indexed{ .edges = edges, .lookup = lookup, .rows = rows, .relation = trace.relation };
        return trace.walk(store, try Replacements.read(db, trace.arena));
    }
};

pub fn traverse(id: Str, context: Context, view: View, relation: ?Record.LinkField, depth: usize, limit: usize) !Result {
    const project = context.project;
    const arena = project.arena;
    const trace = Trace{ .arena = arena, .id = id, .context = context, .view = view, .relation = relation, .depth = depth, .limit = limit };
    return sync.query(Result, project, Trace.indexed, .{trace}) catch |err| {
        if (!sync.canFallback(err)) return err;
        const catalog = try Catalog.load(project);
        var store = InMemory{ .catalog = catalog };
        for (catalog.records.values()) |record| {
            for (record.links) |link| {
                const linked = catalog.records.get(link.target) orelse continue;
                if (link.properties.revision) |rev| if (!mem.eql(u8, rev, linked.summary.revision)) continue;
                if (!follows(link, relation)) continue;
                for ([_]bool{ true, false }) |outgoing| {
                    const start, const end = if (outgoing) .{ record.summary.id, link.target } else .{ link.target, record.summary.id };
                    const list = try store.edges.getOrPutValue(arena, start, .empty);
                    try list.value_ptr.append(arena, .{ .id = end, .link = link, .outgoing = outgoing });
                }
            }
        }
        return trace.walk(store, try Replacements.fromCatalog(catalog));
    };
}

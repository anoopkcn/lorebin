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
        if (node.via) |via| try list.field("Via", try arena.print("{s} {s} {s}", .{ via.source, via.relation, via.target }));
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

    pub fn print(result: Result, arena: mem.Allocator, list: *List) !void {
        for (result.attention) |notice| try notice.print(arena, list);
        if (result.resolution) |choice| try choice.print(arena, list);
        list.spaced = true;
        for (result.matches) |node| try node.print(arena, list);
        try list.omitted(result.omitted, .record, false);
        if (result.matches.len == 0) try list.term.writer.writeAll("No matching records.\n");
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
        var chosen: std.StringArrayHashMapUnmanaged(void) = .empty;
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
            try chosen.put(arena, node.record.id, {});
        }
        for (chosen.keys()) |id| {
            for (rules.candidates.get(id).?.links) |link| {
                if (link.kind == .CONTRADICTS and chosen.contains(link.target)) conflict = true;
            }
        }
        result.missing = missing.keys();
        if (conflict or result.missing.len != 0) result.data = null;
        result.status = if (conflict) .conflict else if (result.data == null) .unknown else .resolved;
        if (result.status == .resolved) result.ids = chosen.keys();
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
                    if (link.revision) |rev| if (!mem.eql(u8, rev, source.summary.revision)) continue;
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

pub const Direction = enum { explain, impact, direct };

const Edge = struct {
    source: Str,
    relation: Str,
    target: Str,
};

const Step = struct {
    depth: usize,
    via: ?Edge = null,
    ends: bool = false,
};

const Filter = struct {
    direction: Direction,
    relation: ?Record.Relation,

    fn follows(filter: Filter, kind: Record.Relation, outgoing: bool) bool {
        if (filter.relation) |only| if (kind != only) return false;
        return filter.direction == .direct or kind.follows(filter.direction == .impact, outgoing);
    }
};

const Queue = struct {
    const Visit = struct { id: Str, depth: usize };
    arena: mem.Allocator,
    any_source: bool,
    found: std.StringArrayHashMapUnmanaged(Step) = .empty,
    pending: std.ArrayList(Visit) = .empty,

    fn add(queue: *Queue, id: Str, next: Str, kind: Record.Relation, outgoing: bool, depth: usize) !void {
        const ends = kind == .SOURCE and !queue.any_source;
        if (ends and depth > 1) return;
        if (queue.found.getPtr(next)) |step| {
            if (!step.ends or ends) return;
            step.ends = false;
            return queue.pending.append(queue.arena, .{ .id = queue.found.getKey(next).?, .depth = depth });
        }
        const neighbor = try queue.arena.dupe(u8, next);
        const via = Edge{ .source = if (outgoing) id else neighbor, .relation = kind.verb(), .target = if (outgoing) neighbor else id };
        try queue.found.put(queue.arena, neighbor, .{ .depth = depth, .via = via, .ends = ends });
        if (!ends) try queue.pending.append(queue.arena, .{ .id = neighbor, .depth = depth });
    }
};

const Indexed = struct {
    edges: *sql.sqlite3_stmt,
    lookup: *sql.sqlite3_stmt,
    rows: metadata.Rows,
    filter: Filter,

    fn expand(store: Indexed, queue: *Queue, id: Str, level: usize) !void {
        try sqlite.check(sql.sqlite3_reset(store.edges));
        try sqlite.bind(store.edges, 1, id);
        while (try sqlite.step(store.edges)) {
            const outgoing = sql.sqlite3_column_int(store.edges, 4) != 0;
            const kind = std.meta.stringToEnum(Record.Relation, try sqlite.column(store.edges, 1)) orelse return error.CorruptIndex;
            if (!store.filter.follows(kind, outgoing)) continue;
            const next = try sqlite.column(store.edges, if (outgoing) 2 else 0);
            try queue.add(id, next, kind, outgoing, level);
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
    const Neighbor = struct { id: Str, kind: Record.Relation, outgoing: bool };
    catalog: Catalog,
    edges: std.StringHashMapUnmanaged(std.ArrayList(Neighbor)) = .empty,

    fn expand(store: InMemory, queue: *Queue, id: Str, level: usize) !void {
        const neighbors = store.edges.get(id) orelse return;
        for (neighbors.items) |next| try queue.add(id, next.id, next.kind, next.outgoing, level);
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
    filter: Filter,
    depth: usize,
    limit: usize,

    fn walk(trace: Trace, store: anytype, history: Replacements) !Result {
        var queue: Queue = .{ .arena = trace.arena, .any_source = trace.filter.relation == .SOURCE };
        try queue.found.put(trace.arena, trace.id, .{ .depth = 0 });
        try queue.pending.append(trace.arena, .{ .id = trace.id, .depth = 0 });
        var i: usize = 0;
        while (i < queue.pending.items.len) : (i += 1) {
            const visit = queue.pending.items[i];
            if (visit.depth >= trace.depth) break;
            try store.expand(&queue, visit.id, visit.depth + 1);
        }
        const found = queue.found;
        const skip = @intFromBool(trace.filter.direction == .direct);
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
        const edges = try sqlite.prepare(db,
            \\SELECT r.id, l.kind, l.target, l.position, 1 FROM records r JOIN links l USING(doc)
            \\JOIN records t ON t.id = l.target WHERE r.id = ?1 AND (l.revision IS NULL OR l.revision = t.revision)
            \\UNION ALL
            \\SELECT r.id, l.kind, l.target, l.position, 0 FROM links l JOIN records r USING(doc)
            \\JOIN records t ON t.id = l.target WHERE l.target = ?1 AND (l.revision IS NULL OR l.revision = t.revision) ORDER BY 1, 4
        );
        defer _ = sql.sqlite3_finalize(edges);
        const lookup = try sqlite.prepare(db, "SELECT doc FROM records WHERE id = ?");
        defer _ = sql.sqlite3_finalize(lookup);
        const rows = try metadata.Rows.init(db, metadata.selects);
        defer rows.deinit();
        const store = Indexed{ .edges = edges, .lookup = lookup, .rows = rows, .filter = trace.filter };
        return trace.walk(store, try Replacements.read(db, trace.arena));
    }
};

pub fn explain(id: Str, context: Context, direction: Direction, relation: ?Record.Relation, depth: usize, limit: usize) !Result {
    const project = context.project;
    const arena = project.arena;
    const trace = Trace{ .arena = arena, .id = id, .context = context, .filter = .{ .direction = direction, .relation = relation }, .depth = depth, .limit = limit };
    return sync.query(Result, project, Trace.indexed, .{trace}) catch |err| {
        if (!sync.canFallback(err)) return err;
        const catalog = try Catalog.load(project);
        var store = InMemory{ .catalog = catalog };
        for (catalog.records.values()) |record| {
            for (record.links) |link| {
                const linked = catalog.records.get(link.target) orelse continue;
                if (link.revision) |rev| if (!mem.eql(u8, rev, linked.summary.revision)) continue;
                for ([_]bool{ true, false }) |outgoing| {
                    if (!trace.filter.follows(link.kind, outgoing)) continue;
                    const start, const end = if (outgoing) .{ record.summary.id, link.target } else .{ link.target, record.summary.id };
                    const list = try store.edges.getOrPutValue(arena, start, .empty);
                    try list.value_ptr.append(arena, .{ .id = end, .kind = link.kind, .outgoing = outgoing });
                }
            }
        }
        return trace.walk(store, try Replacements.fromCatalog(catalog));
    };
}

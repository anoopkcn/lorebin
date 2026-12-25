const Catalog = @This();
const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const Record = @import("../model/Record.zig");
const Project = @import("Project.zig");
const TestProject = @import("../testing/TestProject.zig");
const Registry = @import("Registry.zig");
const index = @import("../search/Index.zig");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Str = []const u8;

arena: mem.Allocator,
records: std.StringArrayHashMapUnmanaged(*const Record) = .empty,

pub fn load(project: Project) !Catalog {
    var loader = try scan(project, .catalog);
    try loader.loadRemaining(null, loader.ids.len);
    var catalog: Catalog = .{ .arena = project.arena };
    try catalog.records.ensureTotalCapacity(project.arena, loader.ids.len);
    for (loader.ids, loader.slots) |id, slot| switch (slot) {
        .loaded => |item| catalog.records.putAssumeCapacityNoClobber(id, item.record.?),
        .missing => {},
        .checked, .failed => unreachable,
    };
    return catalog;
}

const Mode = enum { catalog, search, links };

pub const Entry = struct { record: *const Record, stamp: ?Str = null };

pub const Batches = struct {
    const size = 1024;

    project: Project,
    ids: []const Str,
    scratch: std.heap.ArenaAllocator = .init(std.heap.page_allocator),

    pub fn init(project: Project) !Batches {
        return .{ .project = project, .ids = try project.ids() };
    }

    pub fn deinit(batches: *Batches) void {
        batches.scratch.deinit();
    }

    pub fn next(batches: *Batches, mode: Mode) !?[]const Entry {
        if (batches.ids.len == 0) return null;
        _ = batches.scratch.reset(.retain_capacity);
        var project = batches.project;
        project.arena = batches.scratch.allocator();
        const ids = batches.ids[0..@min(size, batches.ids.len)];
        batches.ids = batches.ids[ids.len..];
        var loader = try scanIds(project, mode, ids);
        try loader.loadRemaining(null, ids.len);
        var entries: std.ArrayList(Entry) = try .initCapacity(project.arena, ids.len);
        for (0..ids.len) |i| {
            const item = loader.loaded(i) orelse continue;
            entries.appendAssumeCapacity(item.entry());
        }
        return entries.items;
    }
};

pub fn scan(project: Project, mode: Mode) !Loader {
    return scanIds(project, mode, try project.ids());
}

fn scanIds(project: Project, mode: Mode, ids: []const Str) !Loader {
    const arena = project.arena;
    const io = project.io;
    const now = Io.Timestamp.now(io, .real);
    const slots = try arena.alloc(Slot, ids.len);
    @memset(slots, .missing);
    var loader: Loader = .{ .project = project, .ids = ids, .now = now, .slots = slots };
    var checking: Io.Group = .init;
    for (1..taskCount(ids.len)) |_| checking.concurrent(io, Loader.check, .{ &loader, mode }) catch break;
    if (mode == .catalog and ids.len >= min_cached)
        loader.cache = index.cached(project, ids);
    loader.check(mode);
    try checking.await(io);
    try loader.checkError();
    return loader;
}

pub fn lookup(ids: []const Str, id: Str, cursor: *usize) ?usize {
    const i = if (cursor.* < ids.len and mem.eql(u8, ids[cursor.*], id))
        cursor.*
    else
        std.sort.binarySearch(Str, ids, id, orderIds) orelse return null;
    cursor.* = i + 1;
    return i;
}

fn orderIds(id: Str, item: Str) std.math.Order {
    return mem.order(u8, id, item);
}

const max_stamp_len = 128;
const racy_ns = 2 * std.time.ns_per_s;

fn fileStamp(buf: *[max_stamp_len]u8, stat: Io.File.Stat, now: Io.Timestamp) ?Str {
    const settled = now.nanoseconds - racy_ns;
    if (stat.mtime.nanoseconds >= settled or stat.ctime.nanoseconds >= settled) return null;
    return std.fmt.bufPrint(buf, "{d}-{d}-{d}-{d}", .{
        stat.inode, stat.size, stat.mtime.nanoseconds, stat.ctime.nanoseconds,
    }) catch unreachable;
}

pub fn sameStamp(a: ?Str, b: ?Str) bool {
    if (a == null or b == null) return a == null and b == null;
    return mem.eql(u8, a.?, b.?);
}

const min_cached = 256;
const max_tasks = 4;
const records_per_task = 64;

fn taskCount(count: usize) usize {
    return @min(max_tasks, @max(1, (count + records_per_task - 1) / records_per_task));
}

const Loaded = struct {
    text: Str,
    revision: Str,
    stamp: ?Str,
    record: ?*const Record = null,

    pub fn parse(item: *Loaded, arena: mem.Allocator, id: Str) !void {
        const record = try arena.create(Record);
        record.* = try Record.parseStored(arena, id, item.text, item.revision);
        item.record = record;
    }

    pub fn entry(item: *const Loaded) Entry {
        return .{ .record = item.record.?, .stamp = item.stamp };
    }
};

const Slot = union(enum) { missing, checked: Io.File.Stat, loaded: Loaded, failed: anyerror };

fn loadRecord(project: Project, id: Str, stat: Io.File.Stat, now: Io.Timestamp, row: ?index.Cached, parse: bool, buffer: *[Project.read_buffer_len]u8) !?Loaded {
    var stamp_buf: [max_stamp_len]u8 = undefined;
    const raw_stamp = fileStamp(&stamp_buf, stat, now);
    const hit = row != null and raw_stamp != null and sameStamp(row.?.stamp, raw_stamp);
    const text = if (hit)
        row.?.text
    else
        project.readListed(id, buffer) catch |err| switch (err) {
            error.FileNotFound, error.NotDir, error.SymLinkLoop, error.IsDir => return null,
            else => |e| return e,
        };
    const revision = if (hit) row.?.revision else try Record.revision(project.arena, text);
    const stamp = if (hit) row.?.stamp else if (raw_stamp) |s| try project.arena.dupe(u8, s) else null;
    var item: Loaded = .{ .text = text, .revision = revision, .stamp = stamp };
    if (parse) try item.parse(project.arena, id);
    return item;
}

pub const Loader = struct {
    project: Project,
    ids: []const Str,
    now: Io.Timestamp,
    cache: ?index.Cache = null,
    slots: []Slot,
    next: std.atomic.Value(usize) = .init(0),
    failed: std.atomic.Value(bool) = .init(false),

    pub fn matches(loader: *const Loader, i: usize, cached_stamp: Str) bool {
        var buf: [max_stamp_len]u8 = undefined;
        const actual = switch (loader.slots[i]) {
            .checked => |stat| fileStamp(&buf, stat, loader.now),
            .missing => null,
            .loaded, .failed => unreachable,
        };
        return mem.eql(u8, actual orelse return false, cached_stamp);
    }

    pub fn loaded(loader: *Loader, i: usize) ?*Loaded {
        return switch (loader.slots[i]) {
            .loaded => |*item| item,
            .missing => null,
            else => unreachable,
        };
    }

    pub fn loadRemaining(loader: *Loader, skip: ?[]const bool, count: usize) !void {
        const io = loader.project.io;
        loader.next = .init(0);
        var loading: Io.Group = .init;
        for (1..taskCount(count)) |_| loading.concurrent(io, Loader.load, .{ loader, skip }) catch break;
        loader.load(skip);
        try loading.await(io);
        try loader.checkError();
    }

    fn check(loader: *Loader, mode: Mode) void {
        while (loader.claim()) |i| {
            const id = loader.ids[i];
            const result = if (mode == .links) loader.project.statRecord(id) else loader.project.statListed(id);
            loader.slots[i] = if (result) |checked|
                if (checked) |stat| .{ .checked = stat } else .missing
            else |err|
                loader.fail(err);
        }
    }

    fn load(loader: *Loader, skip: ?[]const bool) void {
        var buffer: [Project.read_buffer_len]u8 = undefined;
        while (loader.claim()) |i| {
            if (skip) |current| if (current[i]) continue;
            const stat = switch (loader.slots[i]) {
                .checked => |stat| stat,
                else => continue,
            };
            const row = if (loader.cache) |cache| cache[i] else null;
            loader.slots[i] = if (loadRecord(loader.project, loader.ids[i], stat, loader.now, row, skip == null, &buffer)) |item|
                if (item) |l| .{ .loaded = l } else .missing
            else |err|
                loader.fail(err);
        }
    }

    fn claim(loader: *Loader) ?usize {
        if (loader.failed.load(.monotonic)) return null;
        const i = loader.next.fetchAdd(1, .monotonic);
        return if (i < loader.ids.len) i else null;
    }

    fn fail(loader: *Loader, err: anyerror) Slot {
        loader.failed.store(true, .monotonic);
        return .{ .failed = err };
    }

    fn checkError(loader: *const Loader) !void {
        if (loader.failed.load(.monotonic)) for (loader.slots) |slot| if (slot == .failed) return slot.failed;
    }
};

const Node = struct {
    path: Str,
    statement: Str,
    domain: Record.Domain,
    choice: ?Str,
    unapproved: bool,
    inactive: bool,
    assessed: bool,
    from_suggestion: bool,
    slug: ?Str,
    slug_line: usize,
    stale_lines: []const usize,
    links: []const Record.Link,
    invalid_status_line: ?usize,
    completed: bool,
    evidence: bool,
    rationale: bool,
    verified: bool,
    has_result: bool,
    report: bool,
    violation: bool,
    unknown: []const Record.UnknownField,
    created: Str,

    fn precedes(node: Node, other: Node) bool {
        const a = node.domain.conditions.len;
        const b = other.domain.conditions.len;
        return a < b or a == b and mem.lessThan(u8, node.created, other.created);
    }

    fn extends(node: Node, target: Str) bool {
        for (node.links) |link| if (link.kind == .EXTENDS and mem.eql(u8, link.target, target)) return true;
        return false;
    }

    fn fromRecord(arena: mem.Allocator, record: *const Record) !Node {
        var stale_lines: std.ArrayList(usize) = .empty;
        const closed = record.taskHasStatus("CLOSED");
        if (closed) {
            for (record.sections, 0..) |section, i| {
                if (!std.ascii.eqlIgnoreCase(section.baseHeading(), "Next step") or record.sectionBody(i).len == 0) continue;
                try stale_lines.append(arena, mem.countScalar(u8, record.text[0..section.start], '\n') + 1);
            }
        }
        const links = try arena.dupe(Record.Link, record.links);
        for (links) |*link| {
            link.target = try arena.dupe(u8, link.target);
            if (link.properties.revision) |rev| link.properties.revision = try arena.dupe(u8, rev);
        }
        const unknown = try arena.dupe(Record.UnknownField, record.unknown);
        for (unknown) |*field| {
            field.key = try arena.dupe(u8, field.key);
            field.value = try arena.dupe(u8, field.value);
        }
        const has_result = for (record.actions) |action| {
            const end = action.completed orelse continue;
            if (end.outcome != .cancelled and action.get("note") != null) break true;
        } else false;
        const report = for (record.properties) |prop| {
            if (mem.eql(u8, prop.key, "ATTEMPT")) break true;
        } else false;
        const compliance = record.content.data.value.object.get("compliance");
        return .{
            .invalid_status_line = if (record.invalidTaskStatus()) record.status_line else null,
            .completed = record.taskCompleted(),
            .evidence = if (record.content.evidence) |s| s.len != 0 else false,
            .rationale = if (record.content.rationale) |s| s.len != 0 else false,
            .verified = record.verified != null,
            .has_result = has_result,
            .report = report,
            .violation = if (compliance) |v| v == .string and mem.eql(u8, v.string, "violation") else false,
            .path = try arena.dupe(u8, record.summary.path),
            .statement = try arena.dupe(u8, record.statement.bytes),
            .domain = try record.domain().copy(arena),
            .choice = if (record.summary.type == .rule and record.subject != null) try arena.dupe(u8, record.content.data.bytes) else null,
            .unapproved = Record.isUnapproved(record.summary.status),
            .inactive = record.summary.disposition == .withdrawn or record.summary.disposition == .paused,
            .assessed = record.hasAssessments(),
            .from_suggestion = record.suggestion != null,
            .slug = if (record.summary.slug) |slug| try arena.dupe(u8, slug) else null,
            .slug_line = record.slug_line,
            .stale_lines = stale_lines.items,
            .links = links,
            .unknown = unknown,
            .created = try arena.dupe(u8, record.summary.created),
        };
    }
};

const model = Record.model;
const Graph = std.StringArrayHashMapUnmanaged(Node);
const Replacements = @import("../engine/Replacements.zig");

fn graph(project: Project) !Graph {
    var batches = try Batches.init(project);
    defer batches.deinit();
    var records: Graph = .empty;
    try records.ensureTotalCapacity(project.arena, batches.ids.len);
    while (try batches.next(.catalog)) |batch| {
        for (batch) |item| {
            records.putAssumeCapacityNoClobber(item.record.summary.id, try .fromRecord(project.arena, item.record));
        }
    }
    return records;
}

pub fn validateEdit(project: Project, previous: Record, current: Record) !void {
    const id = current.summary.id;
    const domain_changed = previous.summary.type != current.summary.type or !previous.domain().same(current.domain());
    if (domain_changed) {
        const records = try graph(project);
        for (records.keys(), records.values()) |other, record| {
            for (record.links) |link| {
                if (!mem.eql(u8, link.target, id)) continue;
                if (record.domain.issue(link, current.domain())) |reason| {
                    @import("../model/diagnostics.zig").diagnostic(.red, "Change would invalidate {s} ({s}).", .{ other, reason });
                    return error.InvalidInput;
                }
            }
        }
    }
    try validateAcyclic(project, previous, current.links);
}

fn validateAcyclic(project: Project, previous: Record, links: []const Record.Link) !void {
    for (std.enums.values(Cycle)) |kind| {
        var seen: std.StringArrayHashMapUnmanaged(void) = .empty;
        for (links) |link| {
            if (!kind.matches(link)) continue;
            for (previous.links) |old| {
                if (kind.matches(old) and mem.eql(u8, old.target, link.target)) break;
            } else try seen.put(project.arena, link.target, {});
        }
        if (seen.count() == 1 and (cachedAcyclic(project, previous.summary.id, seen.keys()[0], kind) catch false)) continue;
        var i: usize = 0;
        while (i < seen.count()) : (i += 1) {
            const next = seen.keys()[i];
            if (mem.eql(u8, previous.summary.id, next)) {
                @import("../model/diagnostics.zig").diagnostic(.red, "The '{s}' link would create a cycle.", .{kind.verb()});
                return error.InvalidInput;
            }
            const record = try project.readIfPresent(next) orelse continue;
            for (record.links) |link| {
                if (kind.matches(link)) try seen.put(project.arena, link.target, {});
            }
        }
    }
}

fn cachedAcyclic(project: Project, source: Str, target: Str, kind: Cycle) !bool {
    const db = try index.openSnapshot(project);
    defer _ = sql.sqlite3_close(db);
    const rows = try sqlite.prepare(db,
        \\WITH RECURSIVE reachable(id) AS (
        \\  VALUES(?1)
        \\  UNION SELECT links.target FROM reachable
        \\  JOIN records USING(id) JOIN links USING(doc)
        \\  WHERE links.kind=?2 OR (?2='SUPERSEDES' AND links.supersedes AND links.kind!='EXTENDS')
        \\)
        \\SELECT id, stamp FROM reachable LEFT JOIN records USING(id)
    );
    defer _ = sql.sqlite3_finalize(rows);
    try sqlite.bindAll(rows, .{ target, @tagName(kind) });
    var ids: std.ArrayList(Str) = .empty;
    var stamps: std.ArrayList(Str) = .empty;
    while (try sqlite.step(rows)) {
        const id = try sqlite.column(rows, 0);
        if (!Project.isId(id) or mem.eql(u8, source, id)) return false;
        const stamp = try sqlite.optionalColumn(rows, 1) orelse return false;
        try ids.append(project.arena, try project.arena.dupe(u8, id));
        try stamps.append(project.arena, try project.arena.dupe(u8, stamp));
    }
    const checked = try scanIds(project, .links, ids.items);
    for (stamps.items, 0..) |stamp, i| if (!checked.matches(i, stamp)) return false;
    return true;
}

const Cycle = enum {
    REQUIRES,
    EXTENDS,
    SUPERSEDES,

    fn matches(cycle: Cycle, link: Record.Link) bool {
        return switch (cycle) {
            .REQUIRES => link.kind == .REQUIRES,
            .EXTENDS => link.kind == .EXTENDS,
            .SUPERSEDES => link.properties.supersedes and link.kind != .EXTENDS,
        };
    }

    fn verb(cycle: Cycle) Str {
        return switch (cycle) {
            .REQUIRES => "requires",
            .EXTENDS => "extends",
            .SUPERSEDES => "supersedes",
        };
    }
};

const Problem = struct {
    path: Str,
    line: usize,
    reason: Str,
    target: ?Str = null,

    fn at(record: *const Node, link: Record.Link, reason: Str) Problem {
        return .{ .path = record.path, .line = link.line, .reason = reason, .target = link.target };
    }
};

const Visit = enum { unseen, visiting, finished };

const Advice = struct {
    id: Str,
    kind: enum { missing_evidence, untested_fact, contrary, unavailable, missing_rationale, superseded_assumption, missing_result, contradiction, violation, unknown_field, different_data },
    reason: Str,
    target: ?Str = null,
};

fn review(project: Project, records: Graph, history: Replacements) ![]const Advice {
    const arena = project.arena;
    var reader: @import("Decisions.zig").Reader = .{ .project = project, .history = history };
    var advice: std.ArrayList(Advice) = .empty;
    const Flags = struct {
        has_evidence: bool = false,
        tested: bool = false,
        is_test_task: bool = false,
        has_result_note: bool = false,
    };
    const flags = try arena.alloc(Flags, records.count());
    @memset(flags, .{});
    for (records.keys(), records.values(), 0..) |id, record, i| {
        if (record.unapproved or record.inactive or history.forId(id).len != 0) continue;
        if (record.assessed) for (try reader.read(try project.read(id), &.{})) |row| {
            const note = mem.sliceTo(row.note, '@');
            if (row.standing == .unavailable) try advice.append(arena, .{ .id = id, .kind = .unavailable, .target = note, .reason = "Cannot establish whether the assessment is current" });
            if (row.standing != .current or row.judgment == .inconclusive or row.applicability == .elsewhere) continue;
            if (row.applicability == .here or record.domain.conditions.len == 0) flags[i].tested = true;
            flags[i].has_evidence = true;
            if (row.judgment == .contrary) try advice.append(arena, .{ .id = id, .kind = .contrary, .target = note, .reason = "A reviewer recorded a contrary observation. Check its scope." });
        };
        for (record.links) |link| {
            if (link.kind.isSource()) flags[i].has_evidence = true;
            const j = records.getIndex(link.target) orelse continue;
            const other = &records.values()[j];
            if (other.unapproved or other.inactive or i == j or record.domain.issue(link, other.domain) != null) continue;
            if (link.kind == .SUPPORTS) {
                if (link.properties.revision) |rev| if (!mem.eql(u8, rev, other.statement)) continue;
            }
            if (link.kind == .TESTS) flags[i].is_test_task = true;
            if (history.forId(link.target).len != 0) {
                if (link.kind == .ASSUMES) try advice.append(arena, .{ .id = id, .kind = .superseded_assumption, .reason = "Rule assumes a superseded fact", .target = link.target });
                continue;
            }
            if (link.properties.contradicts) {
                const listed = j < i and for (other.links) |back| {
                    if (back.properties.contradicts and mem.eql(u8, back.target, id)) break true;
                } else false;
                if (!listed) try advice.append(arena, .{ .id = id, .kind = .contradiction, .reason = "Contradicts another current memory", .target = link.target });
            }
            switch (link.kind) {
                .SUPPORTS => flags[j].has_evidence = true,
                .TESTS => {
                    if (record.completed) flags[j].tested = true;
                },
                .PRODUCES => flags[i].has_result_note = true,
                .SOURCE => if (record.report and record.domain.kind == .note and other.domain.kind == .task) {
                    flags[j].has_result_note = true;
                },
                .ASSESSES => if (record.violation) {
                    try advice.append(arena, .{ .id = id, .kind = .violation, .reason = "Note reports a violation of the rule", .target = link.target });
                },
                else => {},
            }
        }
    }
    for (records.keys(), records.values(), flags) |id, record, flag| {
        if (record.unapproved or record.inactive or history.forId(id).len != 0) continue;
        switch (record.domain.kind) {
            .fact => {
                if (!record.evidence and !flag.has_evidence) try advice.append(arena, .{ .id = id, .kind = .missing_evidence, .reason = "Fact has no evidence section, supporting link or current comparison" });
                if (!record.verified and !flag.tested) try advice.append(arena, .{ .id = id, .kind = .untested_fact, .reason = "Fact has no recorded verification, completed test task or comparison in scope" });
            },
            .rule => if (!record.rationale) try advice.append(arena, .{ .id = id, .kind = .missing_rationale, .reason = "Rule has no rationale section" }),
            .task => if (record.completed and flag.is_test_task and !record.has_result and !flag.has_result_note) try advice.append(arena, .{ .id = id, .kind = .missing_result, .reason = "Completed test task has no linked result note" }),
            .note => {},
        }
    }
    for (records.keys(), records.values()) |id, record| {
        for (record.unknown) |field| {
            if (try fieldIssue(arena, records, record.path, field) == null)
                try advice.append(arena, .{ .id = id, .kind = .unknown_field, .reason = try arena.print("Lorebin does not use the field '{s}'", .{field.key}) });
        }
    }
    var defaults: std.StringHashMapUnmanaged(Str) = .empty;
    for (records.keys(), records.values()) |id, record| {
        if (record.unapproved or record.inactive or history.forId(id).len != 0 or record.choice == null) continue;
        const entry = try defaults.getOrPutValue(arena, record.domain.subject.?, id);
        if (record.precedes(records.get(entry.value_ptr.*).?)) entry.value_ptr.* = id;
    }
    for (records.keys(), records.values()) |id, record| {
        if (record.unapproved or record.inactive or history.forId(id).len != 0 or record.choice == null) continue;
        const target = defaults.get(record.domain.subject.?).?;
        const default = records.get(target).?;
        if (record.domain.same(default.domain) or record.extends(target) and record.domain.overrides(default.domain)) continue;
        const data = try model.Data.parse(arena, record.choice.?);
        if (data.empty() or try data.difference(try model.Data.parse(arena, default.choice.?), arena) == null) continue;
        try advice.append(arena, .{ .id = id, .kind = .different_data, .reason = "Rule data has different fields or types from another rule on this subject", .target = target });
    }
    return advice.items;
}

fn fieldIssue(arena: mem.Allocator, records: Graph, path: Str, field: Record.UnknownField) !?Problem {
    if (field.retiredLink()) |reason| return .{ .path = path, .line = field.line, .reason = reason };
    if (field.correction()) |name|
        return .{ .path = path, .line = field.line, .reason = try arena.print("unknown field '{s}', did you mean '{s}'?", .{ field.key, name }) };
    var values = mem.tokenizeAny(u8, field.value, ", \t");
    while (values.next()) |value| {
        const target = mem.sliceTo(value, '@');
        if (records.contains(target))
            return .{ .path = path, .line = field.line, .reason = try arena.print("unknown link '{s}' to", .{field.key}), .target = target };
    }
    return null;
}

pub const Report = struct { issues: []const Problem, advice: []const Advice };

pub fn diagnose(refs: *Registry.References, include_advice: bool) !Report {
    const arena = refs.local.arena;
    const records = try graph(refs.local);
    const Check = struct { record: *const Node, link: Record.Link, id: Str };
    var projects: std.StringArrayHashMapUnmanaged(std.ArrayList(Check)) = .empty;
    var issues: std.ArrayList(Problem) = .empty;
    var slugs: std.StringHashMapUnmanaged(void) = .empty;
    var history: Replacements.Graph = .{};
    for (records.keys(), records.values()) |id, *record| {
        if (record.invalid_status_line) |line| try issues.append(arena, .{ .path = record.path, .line = line, .reason = "only a task can be OPEN or CLOSED" });
        if (record.slug) |slug| {
            if ((try slugs.getOrPut(arena, slug)).found_existing) {
                try issues.append(arena, .{ .path = record.path, .line = record.slug_line, .reason = "duplicate slug", .target = slug });
            }
        }
        for (record.unknown) |field| {
            if (try fieldIssue(arena, records, record.path, field)) |problem| try issues.append(arena, problem);
        }
        for (record.stale_lines) |line| {
            try issues.append(arena, .{ .path = record.path, .line = line, .reason = "closed task has a nonempty Next step" });
        }
        for (record.links) |link| {
            if (link.kind == .ORIGIN and record.from_suggestion) continue;
            const target = records.getPtr(link.target);
            if (target) |other| {
                if (link.kind.typed() != null and mem.eql(u8, id, link.target) and !link.properties.supersedes and link.kind != .REQUIRES) {
                    try issues.append(arena, .at(record, link, "A link requires two different memories"));
                } else if (record.domain.issue(link, other.domain)) |reason| {
                    try issues.append(arena, .at(record, link, reason));
                } else if (link.properties.supersedes and !record.unapproved)
                    try history.add(arena, id, link.target, record.domain.kind);
            }
            if (link.properties.supersedes and record.unapproved)
                try issues.append(arena, .at(record, link, "unapproved record cannot supersede"));
            if (target != null) continue;
            const ref = Project.qualified(link.target) orelse {
                const malformed = mem.findScalar(u8, link.target, '/') != null or mem.startsWith(u8, link.target, "p-");
                try issues.append(arena, .at(record, link, if (malformed) "invalid qualified reference" else "missing target"));
                continue;
            };
            if (link.kind != .SOURCE and link.kind != .ORIGIN) {
                const reason = try arena.print("The '{s}' link must be local", .{link.kind.verb()});
                try issues.append(arena, .at(record, link, reason));
            } else if (mem.eql(u8, refs.local.id, ref.project)) {
                if (!records.contains(ref.id)) try issues.append(arena, .at(record, link, "missing target"));
            } else {
                const group = try projects.getOrPut(arena, ref.project);
                if (!group.found_existing) group.value_ptr.* = .empty;
                try group.value_ptr.append(arena, .{ .record = record, .link = link, .id = ref.id });
            }
        }
    }
    var replacements = try history.resolve(arena);
    var choices: Replacements.Choices = .{};
    for (records.keys(), records.values()) |id, *record| {
        if (record.unapproved) continue;
        if (replacements.forId(id).len == 0) for (record.links) |link| {
            if (link.kind != .EXTENDS or replacements.forId(link.target).len != 0) continue;
            const base = records.get(link.target) orelse continue;
            if (base.unapproved or record.choice == null or base.choice == null) continue;
            const reason = try record.domain.exceptionIssue(try model.Data.parse(arena, record.choice.?), base.domain, try model.Data.parse(arena, base.choice.?), arena) orelse continue;
            try issues.append(arena, .at(record, link, reason));
        };
        if (!record.inactive) try choices.add(arena, &replacements, id, record.domain, record.choice orelse continue);
    }
    for (records.keys()) |id| {
        const other = replacements.conflicts.get(id) orelse continue;
        if (mem.lessThan(u8, id, other) and mem.eql(u8, replacements.conflicts.get(other).?, id)) continue;
        const path = records.get(id).?.path;
        try issues.append(arena, .{ .path = path, .line = 1, .reason = "competing current rule", .target = other });
    }
    for (projects.keys(), projects.values()) |id, checks| {
        const project = refs.external(id) catch |err| {
            const reason: Str = switch (err) {
                error.Ambiguous => "ambiguous project",
                error.ProjectUnavailable => "project unavailable",
                else => return err,
            };
            for (checks.items) |check| try issues.append(arena, .at(check.record, check.link, reason));
            continue;
        };
        defer project.close();
        for (checks.items) |check| {
            if (!try project.hasRecord(check.id)) try issues.append(arena, .at(check.record, check.link, "missing target"));
        }
    }
    const marks = try arena.alloc(Visit, records.count());
    for (std.enums.values(Cycle)) |kind| {
        @memset(marks, .unseen);
        for (marks, 0..) |mark, i| {
            if (mark == .unseen) try visit(arena, records, i, kind, marks, &issues);
        }
    }
    return .{ .issues = issues.items, .advice = if (include_advice) try review(refs.local, records, replacements) else &.{} };
}

fn visit(arena: mem.Allocator, records: Graph, i: usize, kind: Cycle, marks: []Visit, issues: *std.ArrayList(Problem)) !void {
    marks[i] = .visiting;
    const record = &records.values()[i];
    for (record.links) |link| {
        if (!kind.matches(link)) continue;
        const j = records.getIndex(link.target) orelse continue;
        if (kind == .REQUIRES and records.values()[j].domain.kind != .task) continue;
        switch (marks[j]) {
            .visiting => try issues.append(arena, .at(record, link, try arena.print("cycle in {s} links", .{kind.verb()}))),
            .unseen => try visit(arena, records, j, kind, marks, issues),
            .finished => {},
        }
    }
    marks[i] = .finished;
}

test "a failed last batch rolls back the index and cross-batch references survive a retry" {
    const testing = std.testing;
    const sync = @import("../search/sync.zig");
    const source = @import("../search/source.zig");
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    const arena = project.arena;
    const records = project.records.?;
    const first = "000000000000";
    const last = "zzzzzzzzzzzz";
    const header = "# Check\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n";
    for (0..Batches.size) |i| {
        const id = try arena.print("{d:0>12}", .{i});
        try records.createDir(io, id, .default_dir);
        try records.writeFile(io, .{
            .sub_path = try arena.print("{s}/RECORD.md", .{id}),
            .data = try TestProject.published(arena, id, if (i == 0) header ++ "- REQUIRES: " ++ last ++ "\n- SLUG: check\n" else header),
        });
    }
    try records.createDir(io, last, .default_dir);
    try records.writeFile(io, .{ .sub_path = last ++ "/RECORD.md", .data = "# Broken\n" });
    try testing.expectError(error.InvalidRecord, sync.refresh(project, &.{}));
    try testing.expect(index.cached(project, &.{first}) == null);
    try records.writeFile(io, .{
        .sub_path = last ++ "/RECORD.md",
        .data = try TestProject.published(arena, last, header ++ "- REQUIRES: " ++ first ++ "\n- SLUG: check\n"),
    });
    try testing.expectEqual(Batches.size + 1, (try sync.refresh(project, &.{last})).added);
    var refs: Registry.References = .{ .init = undefined, .local = project, .registry = null };
    const issues = (try diagnose(&refs, false)).issues;
    try testing.expectEqual(2, issues.len);
    try testing.expectEqualStrings("duplicate slug", issues[0].reason);
    try testing.expectEqualStrings("cycle in requires links", issues[1].reason);
    try testing.expectEqualStrings(first, issues[1].target.?);
    const hits = try source.scan(project, .{ .id = last });
    try testing.expectEqual(1, hits.len);
    try testing.expectEqualStrings(first, hits[0].id.?);
    try testing.expectEqualStrings("- REQUIRES: " ++ last, hits[0].text);
    try testing.expectEqualStrings((try project.read(first)).summary.revision, hits[0].revision);
}

test "cached dependency paths reject cycles and recheck every file before accepting an edit" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const arena = project.arena;
    const records = project.records.?;
    const leaf = try project.createRecord(null, "Leaf", .task, "");
    const target = try project.createRecord(null, "Target", .task, try arena.print("- REQUIRES: {s}\n", .{leaf.id}));
    const source = try project.createRecord(null, "Source", .task, "");
    const current = try project.read(source.id);
    const proposed = try project.prepareUpdate(current, &.{.{ .field = .{ .key = "REQUIRES", .value = target.id } }});

    var later = project;
    var table = project.io.vtable.*;
    table.now = struct {
        fn now(_: ?*anyopaque, clock: Io.Clock) Io.Timestamp {
            const time = Io.Timestamp.now(std.testing.io, clock);
            return .{ .nanoseconds = time.nanoseconds + 10 * std.time.ns_per_s };
        }
    }.now;
    later.io.vtable = &table;
    _ = try @import("../search/sync.zig").refresh(later, &.{});
    const kind = Cycle.REQUIRES;
    try testing.expect(try cachedAcyclic(later, source.id, target.id, kind));
    try testing.expect(!try cachedAcyclic(later, leaf.id, target.id, kind));
    try validateEdit(later, current, proposed);
    if (@import("builtin").os.tag != .windows) {
        try records.rename(leaf.id, records, "other", project.io);
        try records.symLink(project.io, "other", leaf.id, .{});
        try testing.expect(!try cachedAcyclic(later, source.id, target.id, kind));
        try records.deleteFile(project.io, leaf.id);
        try records.rename("other", records, leaf.id, project.io);
    }

    try records.writeFile(project.io, .{
        .sub_path = try arena.print("{s}/RECORD.md", .{leaf.id}),
        .data = try arena.print("{s}- REQUIRES: {s}\n", .{ (try project.read(leaf.id)).text, source.id }),
    });
    try testing.expect(!try cachedAcyclic(later, source.id, target.id, kind));
    try testing.expectError(error.InvalidInput, validateEdit(later, current, proposed));
}

test "a record comes from the cache only while its file keeps the cached stamp" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    const arena = project.arena;
    const id = (try project.createRecord(null, "On disk", .fact, "")).id;
    var buffer: [Project.read_buffer_len]u8 = undefined;
    const later: Io.Timestamp = .{ .nanoseconds = Io.Timestamp.now(io, .real).nanoseconds + 10 * std.time.ns_per_s };

    const initial = (try project.statListed(id)).?;
    const first = (try loadRecord(project, id, initial, later, null, true, &buffer)).?;
    try testing.expect(first.stamp != null);
    const row: index.Cached = .{ .stamp = first.stamp, .revision = "old", .text = try TestProject.published(arena, id, "# From the cache\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n") };
    const cached = (try loadRecord(project, id, initial, later, row, true, &buffer)).?;
    try testing.expectEqualStrings("From the cache", cached.record.?.summary.title);
    try testing.expectEqualStrings("old", cached.record.?.summary.revision);

    const path = try arena.print("{s}/RECORD.md", .{id});
    try project.records.?.writeFile(io, .{ .sub_path = path, .data = try TestProject.published(arena, id, "# Edited on disk\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n") });
    const updated = (try project.statListed(id)).?;
    const edited = (try loadRecord(project, id, updated, later, row, true, &buffer)).?;
    try testing.expectEqualStrings("Edited on disk", edited.record.?.summary.title);

    const racy = (try loadRecord(project, id, updated, Io.Timestamp.now(io, .real), .{ .stamp = null, .revision = "old", .text = row.text }, true, &buffer)).?;
    try testing.expect(racy.stamp == null);
    try testing.expectEqualStrings("Edited on disk", racy.record.?.summary.title);
}

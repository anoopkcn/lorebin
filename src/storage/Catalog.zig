const Catalog = @This();
const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const Record = @import("../model/Record.zig");
const Project = @import("Project.zig");
const index = @import("../search/snapshot.zig");
pub const lookup = index.lookup;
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
pub const ParseIssue = struct { id: Str, conflict: bool, reason: Str, line: usize };

pub const Batches = struct {
    pub const size = 1024;

    project: Project,
    ids: []const Str,
    batch_size: usize = size,
    reference: ?Str = null,
    scratch: std.heap.ArenaAllocator = .init(std.heap.page_allocator),
    problems: ?*std.ArrayList(ParseIssue) = null,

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
        const ids = batches.ids[0..@min(batches.batch_size, batches.ids.len)];
        batches.ids = batches.ids[ids.len..];
        var loader = try scanIds(project, mode, ids);
        loader.diagnosing = batches.problems != null;
        if (batches.reference) |target| {
            if (loader.cache) |cache| for (cache, ids, 0..) |row, id, i| {
                const cached = row orelse continue;
                if (mem.eql(u8, id, target) or mem.find(u8, cached.text, target) != null) continue;
                if (loader.matches(i, cached.stamp orelse continue)) loader.slots[i] = .missing;
            };
        }
        try loader.loadRemaining(null, ids.len);
        var entries: std.ArrayList(Entry) = try .initCapacity(project.arena, ids.len);
        for (0..ids.len) |i| {
            const item = loader.loaded(i) orelse continue;
            if (item.problem) |problem| {
                const arena = batches.project.arena;
                try batches.problems.?.append(arena, .{
                    .id = ids[i],
                    .conflict = problem.conflict,
                    .reason = problem.reason,
                    .line = problem.line,
                });
                continue;
            }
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
        loader.cache = index.cached(project.checkout(), ids);
    loader.check(mode);
    try checking.await(io);
    try loader.checkError();
    return loader;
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
    problem: ?Record.ParseProblem = null,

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

const Parse = enum { stored, lazy, inspect };

fn loadRecord(project: Project, id: Str, stat: Io.File.Stat, now: Io.Timestamp, row: ?index.Cached, parse: Parse, buffer: *[Project.read_buffer_len]u8) !?Loaded {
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
    switch (parse) {
        .stored => try item.parse(project.arena, id),
        .lazy => {},
        .inspect => {
            const record = try project.arena.create(Record);
            var problem: Record.ParseProblem = .{ .line = 1, .reason = "Invalid record" };
            record.* = Record.inspect(project.arena, id, text, revision, &problem) catch |err| switch (err) {
                error.Ambiguous, error.InvalidRecord => {
                    item.problem = problem;
                    return item;
                },
                else => return err,
            };
            item.record = record;
        },
    }
    return item;
}

pub const Loader = struct {
    project: Project,
    ids: []const Str,
    now: Io.Timestamp,
    cache: ?index.Cache = null,
    diagnosing: bool = false,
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
        const mode: Parse = if (loader.diagnosing) .inspect else if (skip == null) .stored else .lazy;
        var buffer: [Project.read_buffer_len]u8 = undefined;
        while (loader.claim()) |i| {
            if (skip) |current| if (current[i]) continue;
            const stat = switch (loader.slots[i]) {
                .checked => |stat| stat,
                else => continue,
            };
            const row = if (loader.cache) |cache| cache[i] else null;
            loader.slots[i] = if (loadRecord(loader.project, loader.ids[i], stat, loader.now, row, mode, &buffer)) |item|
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

pub const Cycle = enum {
    REQUIRES,
    EXTENDS,
    SUPERSEDES,

    pub fn matches(cycle: Cycle, link: Record.Link) bool {
        return switch (cycle) {
            .REQUIRES => link.kind == .REQUIRES,
            .EXTENDS => link.kind == .EXTENDS,
            .SUPERSEDES => link.properties.supersedes and link.kind != .EXTENDS,
        };
    }

    pub fn verb(cycle: Cycle) Str {
        return switch (cycle) {
            .REQUIRES => "requires",
            .EXTENDS => "extends",
            .SUPERSEDES => "supersedes",
        };
    }
};

pub fn validateEdit(project: Project, previous: Record, current: Record) !void {
    const id = current.summary.id;
    if (current.summary.slug) |slug| {
        if (!mem.eql(u8, previous.summary.slug orelse "", slug) and !Record.validSlug(slug)) return error.InvalidSlug;
    }
    const domain_changed = previous.summary.type != current.summary.type or !previous.domain().same(current.domain());
    if (domain_changed) {
        var batches = try Batches.init(project);
        defer batches.deinit();
        while (try batches.next(.catalog)) |batch| {
            for (batch) |item| {
                const record = item.record;
                for (record.links) |link| {
                    if (!mem.eql(u8, link.target, id)) continue;
                    if (record.domain().issue(link, current.domain())) |reason| {
                        @import("../model/diagnostics.zig").diagnostic(.red, "Change would invalidate {s} ({s}).", .{ record.summary.id, reason });
                        return error.InvalidInput;
                    }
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
    const db = try index.openSnapshot(project.checkout());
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

test "cached dependency paths reject cycles and recheck every file before accepting an edit" {
    const testing = std.testing;
    var tmp: @import("../TestProject.zig") = undefined;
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
    const TestProject = @import("../TestProject.zig");
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    const arena = project.arena;
    const id = (try project.createRecord(null, "On disk", .fact, "")).id;
    var buffer: [Project.read_buffer_len]u8 = undefined;
    const later: Io.Timestamp = .{ .nanoseconds = Io.Timestamp.now(io, .real).nanoseconds + 10 * std.time.ns_per_s };

    const initial = (try project.statListed(id)).?;
    const first = (try loadRecord(project, id, initial, later, null, .stored, &buffer)).?;
    try testing.expect(first.stamp != null);
    const row: index.Cached = .{ .stamp = first.stamp, .revision = "old", .text = try TestProject.published(arena, id, "# From the cache\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n") };
    const cached = (try loadRecord(project, id, initial, later, row, .stored, &buffer)).?;
    try testing.expectEqualStrings("From the cache", cached.record.?.summary.title);
    try testing.expectEqualStrings("old", cached.record.?.summary.revision);

    const path = try arena.print("{s}/RECORD.md", .{id});
    try project.records.?.writeFile(io, .{ .sub_path = path, .data = try TestProject.published(arena, id, "# Edited on disk\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n") });
    const updated = (try project.statListed(id)).?;
    const edited = (try loadRecord(project, id, updated, later, row, .stored, &buffer)).?;
    try testing.expectEqualStrings("Edited on disk", edited.record.?.summary.title);

    const racy = (try loadRecord(project, id, updated, Io.Timestamp.now(io, .real), .{ .stamp = null, .revision = "old", .text = row.text }, .stored, &buffer)).?;
    try testing.expect(racy.stamp == null);
    try testing.expectEqualStrings("Edited on disk", racy.record.?.summary.title);
}

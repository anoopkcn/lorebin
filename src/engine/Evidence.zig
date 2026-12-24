const Evidence = @This();
const std = @import("std");
const mem = std.mem;
const Record = @import("../model/Record.zig");
const checks = @import("../model/Check.zig");
const Str = []const u8;

options: Options = .{},
platform: Str,
worktree: Paths = .empty,
trees: Trees = .empty,
dates: checks.Files = .empty,
history: bool = false,
contents: std.StringHashMapUnmanaged(checks.Content) = .empty,
modified: std.StringHashMapUnmanaged(u64) = .empty,

const Versions = std.StringHashMapUnmanaged(Str);

pub const Options = struct {
    tools: Versions = .empty,
    dependencies: Versions = .empty,
    since: ?Str = null,
    staged: bool = false,
};

pub fn version(value: Str) !struct { Str, Str } {
    const name, const number = mem.cutScalar(u8, value, '=') orelse return error.InvalidInput;
    if (name.len == 0 or number.len == 0 or mem.findAny(u8, name, " \t") != null or mem.find(u8, value, "<!--") != null) return error.InvalidInput;
    return .{ name, number };
}

pub const Baseline = struct {
    id: Str,
    path: Str,
    title: Str,
    verified: ?Str,
    check: ?checks.Check,
    inputs: []const Str,

    pub fn source(base: Baseline, path: Str, options: Options) Source {
        if (checks.relativePath(path) == null) return .invalid_path;
        if (base.check) |check| {
            const observed = check.observed;
            if (!options.staged and options.since == null) {
                if (observed.fileAt(path)) |file| return .{ .content = file.hash };
            }
            if (observed.local_edits == true) return .local_edits;
            if (observed.commit) |hash| {
                if (observed.local_edits == null) return .unknown_edits;
                return .{ .revision = hash };
            }
            return .{ .timestamp = checks.checkMillis(check) };
        }
        const date = base.verified orelse return .unverified;
        return .{ .day_end = checks.nextMidnight(date) orelse return .invalid_date };
    }

    pub fn fromRecord(arena: mem.Allocator, record: Record) !Baseline {
        var sections = mem.reverseIterator(record.sections);
        const latest = while (sections.next()) |section| {
            if (section.level != 2 or !mem.startsWith(u8, section.heading, checks.heading_prefix)) continue;
            var saved = section;
            saved.heading = try arena.dupe(u8, section.heading);
            saved.text = try arena.dupe(u8, section.text);
            const check = try checks.Check.fromSection(arena, saved) orelse continue;
            if (record.verified) |date| if (!mem.eql(u8, date, check.at[0..10])) break null;
            break try checks.withSavedFiles(check, arena, record);
        } else null;
        const inputs = if (latest) |check| check.supplied.inputs else &.{};
        var paths: std.StringArrayHashMapUnmanaged(void) = .empty;
        for (if (inputs.len > 0) inputs else record.files) |file| {
            try paths.put(arena, try arena.dupe(u8, checks.relativePath(file) orelse file), {});
        }
        return .{
            .id = try arena.dupe(u8, record.summary.id),
            .path = try arena.dupe(u8, record.summary.path),
            .title = try arena.dupe(u8, record.summary.title),
            .verified = if (record.verified) |date| try arena.dupe(u8, date) else null,
            .check = latest,
            .inputs = paths.keys(),
        };
    }
};

const Kind = enum { input, tool, dependency, platform, revision };
pub const Condition = struct {
    kind: Kind,
    name: Str,
    recorded: ?Str = null,
    current: ?Str = null,
    reason: Str,
    approximate: bool = false,

    pub fn describe(c: Condition, arena: mem.Allocator) !Str {
        if (c.recorded) |before| {
            if (c.current) |now| {
                if (mem.eql(u8, before, now)) return arena.print("{s} {s}", .{ c.name, before });
                return arena.print("{s} {s} -> {s}", .{ c.name, before, now });
            }
            return arena.print("{s} {s} ({s})", .{ c.name, before, c.reason });
        }
        return arena.print("{s} ({s}{s})", .{ c.name, c.reason, if (c.approximate) ", approximate" else "" });
    }
};

pub const Report = struct {
    id: Str,
    path: Str,
    title: Str,
    verified: ?Str,
    at: ?Str,
    commit: ?Str,
    local_edits: ?bool,
    changed: []Condition,
    unchanged: []const Condition,
    unknown: []const Condition,

    pub fn warning(result: Report, arena: mem.Allocator) !Str {
        const first = try result.changed[0].describe(arena);
        for (first) |byte| if (byte < 32 or byte == 127) return "verification conditions changed";
        if (first.len > 160) {
            var end: usize = 157;
            while (first[end] & 0xc0 == 0x80) end -= 1;
            return arena.print("{s}...", .{first[0..end]});
        }
        if (result.changed.len == 1) return first;
        return arena.print("{s} (+{d} more)", .{ first, result.changed.len - 1 });
    }
};

const Conditions = struct {
    arena: mem.Allocator,
    changed: std.ArrayList(Condition) = .empty,
    unchanged: std.ArrayList(Condition) = .empty,
    unknown: std.ArrayList(Condition) = .empty,

    fn compareValue(c: *Conditions, kind: Kind, name: Str, before: Str, now: ?Str) !void {
        const equal = if (now) |value| mem.eql(u8, value, before) else false;
        const list = if (now == null) &c.unknown else if (equal) &c.unchanged else &c.changed;
        try list.append(c.arena, .{
            .kind = kind,
            .name = name,
            .recorded = before,
            .current = now,
            .reason = if (now == null) "current version not supplied" else if (equal) "same value" else "different value",
        });
    }

    fn versions(c: *Conditions, kind: Kind, saved: []const Str, current: Versions) !void {
        for (saved) |pair| {
            const name, const before = version(pair) catch {
                try c.unknown.append(c.arena, .{ .kind = kind, .name = pair, .reason = "invalid recorded version" });
                continue;
            };
            try c.compareValue(kind, name, before, current.get(name));
        }
    }

    fn input(c: *Conditions, status: enum { changed, unchanged, unknown }, path: Str, reason: Str, approximate: bool) !void {
        const list = switch (status) {
            .changed => &c.changed,
            .unchanged => &c.unchanged,
            .unknown => &c.unknown,
        };
        try list.append(c.arena, .{ .kind = .input, .name = path, .reason = reason, .approximate = approximate });
    }
};

pub const State = enum { same, changed, removed, unknown };
pub const Paths = std.StringHashMapUnmanaged(State);
const Trees = std.StringArrayHashMapUnmanaged(Paths);

pub const Source = union(enum) {
    unverified,
    invalid_path,
    invalid_date,
    local_edits,
    unknown_edits,
    content: ?Str,
    revision: Str,
    timestamp: u64,
    day_end: u64,
};

fn state(facts: *const Evidence, hash: Str, path: Str) ?State {
    const index = (facts.trees.get(hash) orelse return null).get(path) orelse return null;
    const local = facts.worktree.get(path) orelse return null;
    if (local == .removed or index == .removed) return .removed;
    if (local == .changed or index == .changed) return .changed;
    if (local == .unknown or index == .unknown) return .unknown;
    return .same;
}

fn compareFile(facts: *const Evidence, c: *Conditions, path: Str, source: Source) !void {
    switch (source) {
        .unverified => {},
        .invalid_path => try c.input(.unknown, path, "invalid input path", false),
        .invalid_date => try c.input(.unknown, path, "invalid verification date", false),
        .local_edits => try c.input(.unknown, path, "check included local edits", false),
        .unknown_edits => try c.input(.unknown, path, "local edits at check unknown", false),
        .content => |saved| switch (facts.contents.get(path) orelse .unreadable) {
            .hash => |hash| if (saved == null)
                try c.input(.changed, path, "added since check", false)
            else if (mem.eql(u8, hash, saved.?))
                try c.input(.unchanged, path, "matches checked content", false)
            else
                try c.input(.changed, path, "changed since check", false),
            .missing => if (saved == null)
                try c.input(.unknown, path, "missing when checked", false)
            else
                try c.input(.changed, path, "removed", false),
            .unsupported => try c.input(.changed, path, "changed since check", false),
            .unreadable => try c.input(.unknown, path, "unavailable", false),
        },
        .revision => |hash| {
            const delta = facts.state(hash, path) orelse return c.input(.unknown, path, "recorded revision unavailable", false);
            switch (delta) {
                .changed => try c.input(.changed, path, "changed since check", false),
                .removed => try c.input(.changed, path, "removed", false),
                .same => try c.input(.unchanged, path, "matches recorded revision", false),
                .unknown => try c.input(.unknown, path, "untracked or unavailable", false),
            }
        },
        .timestamp => |at| {
            if (facts.options.staged) return c.input(.unknown, path, "no recorded revision", false);
            const modified = facts.modified.get(path) orelse return c.input(.unknown, path, "no revision or file time", false);
            if (modified > at) return c.input(.changed, path, "modified after check", true);
            return c.input(.unknown, path, "no recorded revision", false);
        },
        .day_end => |cutoff| {
            if (facts.history) {
                const file = facts.dates.get(path) orelse return c.input(.unknown, path, "no history", false);
                if (file.latest >= cutoff) return c.input(.changed, path, "committed after check day", true);
                return c.input(.unchanged, path, "no later commit by date", true);
            }
            if (facts.options.staged) return c.input(.unknown, path, "no history", false);
            const modified = facts.modified.get(path) orelse return c.input(.unknown, path, "no history or file time", false);
            if (modified / std.time.ms_per_s >= cutoff) return c.input(.changed, path, "modified after check day", true);
            return c.input(.unknown, path, "only file time available", true);
        },
    }
}

pub fn report(facts: *const Evidence, arena: mem.Allocator, base: Baseline) !Report {
    var c: Conditions = .{ .arena = arena };
    if (base.check != null or base.verified != null) {
        for (base.inputs) |path| try facts.compareFile(&c, path, base.source(path, facts.options));
    }
    if (base.check) |check| {
        if (check.observed.platform) |platform| try c.compareValue(.platform, "platform", platform, facts.platform);
        try c.versions(.tool, check.supplied.tools, facts.options.tools);
        try c.versions(.dependency, check.supplied.dependencies, facts.options.dependencies);
        if (base.inputs.len == 0 and check.observed.commit == null)
            try c.unknown.append(c.arena, .{ .kind = .revision, .name = "Git", .reason = "no recorded revision" });
    }
    return .{
        .id = base.id,
        .path = base.path,
        .title = base.title,
        .verified = base.verified,
        .at = if (base.check) |check| check.at else null,
        .commit = if (base.check) |check| check.observed.commit else null,
        .local_edits = if (base.check) |check| check.observed.local_edits else null,
        .changed = c.changed.items,
        .unchanged = c.unchanged.items,
        .unknown = c.unknown.items,
    };
}

pub const Assessment = struct {
    id: Str,
    status: enum { unverified, recorded, unknown, changed, unchanged },
    verified: ?Str,
    changed: ?Str = null,
    unknown: ?Str = null,

    pub fn describe(a: Assessment, arena: mem.Allocator) !Str {
        const label: Str = switch (a.status) {
            .unverified => return "Unverified",
            .recorded => "Check recorded",
            .unknown => "Comparison incomplete",
            .changed => "Conditions changed",
            .unchanged => "Recorded conditions match",
        };
        return arena.print("{s} (checked {s})", .{ label, a.verified orelse "date unknown" });
    }
};

pub fn assess(facts: *const Evidence, arena: mem.Allocator, base: Baseline) !Assessment {
    const result = try facts.report(arena, base);
    const date = if (result.at) |at| at[0..10] else result.verified;
    return .{
        .id = base.id,
        .verified = date,
        .status = if (result.changed.len > 0)
            .changed
        else if (result.unknown.len > 0)
            .unknown
        else if (date == null)
            .unverified
        else if (base.check == null or base.inputs.len == 0)
            .recorded
        else
            .unchanged,
        .changed = if (result.changed.len > 0) try result.warning(arena) else null,
        .unknown = if (result.unknown.len > 0) try result.unknown[0].describe(arena) else null,
    };
}

pub fn firstChangedInput(facts: *const Evidence, result: Report, hash: Str) ?usize {
    for (result.changed, 0..) |condition, i| {
        if (condition.kind != .input) continue;
        const delta = facts.state(hash, condition.name) orelse continue;
        if (delta == .changed or delta == .removed) return i;
    }
    return null;
}

test "saved input content outranks local edits except in a staged comparison" {
    const testing = std.testing;
    var scratch: std.heap.ArenaAllocator = .init(testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const path = "service.conf";
    const base = Baseline{
        .id = "000000000001",
        .path = "RECORD.md",
        .title = "Size",
        .verified = "2026-12-01",
        .inputs = &.{path},
        .check = .{
            .at = "2026-12-01T10:00:00.000Z",
            .observed = .{ .local_edits = true, .files = &.{.{ .path = path, .hash = "before" }} },
            .supplied = .{ .tools = &.{}, .dependencies = &.{"driver=3"}, .inputs = &.{path} },
        },
    };
    var facts: Evidence = .{ .platform = "test" };
    try facts.contents.put(arena, path, .{ .hash = "after" });
    const changed = try facts.assess(arena, base);
    try testing.expectEqual(.changed, changed.status);
    try testing.expect(changed.unknown != null);
    try facts.contents.put(arena, path, .{ .hash = "before" });
    try testing.expectEqual(.unknown, (try facts.assess(arena, base)).status);
    try facts.options.dependencies.put(arena, "driver", "3");
    try testing.expectEqual(.unchanged, (try facts.assess(arena, base)).status);
    facts.options.staged = true;
    try testing.expectEqual(.unknown, (try facts.assess(arena, base)).status);
    try testing.expectEqual(.local_edits, std.meta.activeTag(base.source(path, facts.options)));
}

test "a day-only check changes at midnight and a missing history stays unknown" {
    const testing = std.testing;
    var scratch: std.heap.ArenaAllocator = .init(testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const path = "service.conf";
    const base = Baseline{
        .id = "000000000001",
        .path = "RECORD.md",
        .title = "Size",
        .verified = "2026-12-01",
        .inputs = &.{path},
        .check = null,
    };
    var facts: Evidence = .{ .platform = "test" };
    const midnight = checks.nextMidnight(base.verified.?).?;
    try testing.expectEqual(.unknown, (try facts.assess(arena, base)).status);
    try facts.dates.put(arena, path, .{ .latest = midnight - 1 });
    facts.history = true;
    try testing.expectEqual(.recorded, (try facts.assess(arena, base)).status);
    try facts.dates.put(arena, path, .{ .latest = midnight });
    const comparison = try facts.report(arena, base);
    try testing.expectEqual(1, comparison.changed.len);
    try testing.expect(comparison.changed[0].approximate);
}

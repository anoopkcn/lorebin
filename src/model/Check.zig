const std = @import("std");
const mem = std.mem;
const epoch = std.time.epoch;
const Record = @import("Record.zig");
const Str = []const u8;

const Date = struct { year: u16, month: u4, day: u8 };

pub fn parseDate(value: Str) ?Date {
    if (value.len != 10 or value[4] != '-' or value[7] != '-') return null;
    const year = std.fmt.parseUnsigned(u16, value[0..4], 10) catch return null;
    const month = std.fmt.parseUnsigned(u4, value[5..7], 10) catch return null;
    const day = std.fmt.parseUnsigned(u8, value[8..], 10) catch return null;
    if (year < epoch.epoch_year or month < 1 or month > 12) return null;
    if (day == 0 or day > epoch.getDaysInMonth(year, @fromBackingInt(month))) return null;
    return .{ .year = year, .month = month, .day = day };
}

pub fn validDate(value: Str) bool {
    return parseDate(value) != null;
}

pub const heading_prefix = "Verification conditions (";

pub const CheckedFile = struct { path: Str, hash: ?Str };

pub const Observed = struct {
    platform: ?Str = null,
    commit: ?Str = null,
    local_edits: ?bool = null,
    files: []const CheckedFile = &.{},

    pub fn fileAt(observed: Observed, path: Str) ?CheckedFile {
        for (observed.files) |file| if (mem.eql(u8, file.path, path)) return file;
        return null;
    }
};

pub const Check = struct {
    at: Str,
    observed: Observed,
    supplied: struct {
        tools: []const Str,
        dependencies: []const Str,
        inputs: []const Str,
    },

    pub fn matches(check: Check, context: []const Record.model.Condition) bool {
        for (context) |condition| {
            const values = if (mem.startsWith(u8, condition.name, "tool."))
                check.supplied.tools
            else if (mem.startsWith(u8, condition.name, "dependency."))
                check.supplied.dependencies
            else
                continue;
            const key = condition.name[std.mem.findScalar(u8, condition.name, '.').? + 1 ..];
            var found = false;
            for (values) |item| {
                const pair = mem.cutScalar(u8, item, '=') orelse continue;
                if (!mem.eql(u8, key, pair[0])) continue;
                if (!mem.eql(u8, condition.value, pair[1])) return false;
                found = true;
            }
            if (!found) return false;
        }
        return true;
    }

    pub fn fromSection(arena: mem.Allocator, section: Record.Section) !?Check {
        if (section.level != 2) return null;
        const suffix = mem.cutPrefix(u8, section.heading, heading_prefix) orelse return null;
        const at = mem.cutSuffix(u8, suffix, ")") orelse return null;
        if (!Record.validTimestamp(at)) return null;

        var observed: Observed = .{};
        var tools: std.ArrayList(Str) = .empty;
        var dependencies: std.ArrayList(Str) = .empty;
        var inputs: std.ArrayList(Str) = .empty;
        var files: std.ArrayList(CheckedFile) = .empty;
        var found = false;
        var lines = mem.splitScalar(u8, mem.trimStart(u8, section.text, " \t\r\n"), '\n');
        while (lines.next()) |raw| {
            const field = mem.cutPrefix(u8, mem.trim(u8, raw, " \t\r"), "- ") orelse break;
            if (mem.cutPrefix(u8, field, "Observed platform: ")) |platform| {
                observed.platform = platform;
            } else if (mem.cutPrefix(u8, field, "Observed commit: ")) |hash| {
                observed.commit = commitHash(hash);
            } else if (mem.cutPrefix(u8, field, "Observed local edits: ")) |edits| {
                observed.local_edits = if (mem.eql(u8, edits, "yes")) true else if (mem.eql(u8, edits, "no")) false else null;
            } else if (mem.cutPrefix(u8, field, observed_file)) |file| {
                const hash, const path = mem.cutScalar(u8, file, ' ') orelse continue;
                const missing = mem.eql(u8, hash, missing_file);
                if (!missing and !validContentHash(hash)) continue;
                try files.append(arena, .{ .path = path, .hash = if (missing) null else hash });
            } else if (mem.cutPrefix(u8, field, "Supplied tool: ")) |tool| {
                try tools.append(arena, tool);
            } else if (mem.cutPrefix(u8, field, "Supplied dependency: ")) |dependency| {
                try dependencies.append(arena, dependency);
            } else if (mem.cutPrefix(u8, field, "Supplied input: ")) |input| {
                try inputs.append(arena, input);
            } else continue;
            found = true;
        }
        if (!found) return null;
        observed.files = files.items;
        return .{
            .at = at,
            .observed = observed,
            .supplied = .{ .tools = tools.items, .dependencies = dependencies.items, .inputs = inputs.items },
        };
    }
};

pub fn commitHash(value: Str) ?Str {
    if (value.len != 40 and value.len != 64) return null;
    return if (mem.findNone(u8, value, "0123456789abcdef") == null) value else null;
}

pub const observed_file = "Observed file: ";
pub const missing_file = "missing";
pub const content_hash_bytes = 8;

fn validContentHash(value: Str) bool {
    return value.len == 2 * content_hash_bytes and mem.findNone(u8, value, "0123456789abcdef") == null;
}

pub const History = struct { count: usize = 0, latest: u64 = 0, settled_at: ?u64 = null };
pub const Files = std.StringArrayHashMapUnmanaged(History);

pub const Content = union(enum) { hash: Str, missing, unsupported, unreadable };

pub fn moveFiles(record: Record, arena: mem.Allocator, action: *Record.Timeline.Action) !Record {
    var sections = mem.reverseIterator(record.sections);
    const section, const check = while (sections.next()) |section| {
        if (try Check.fromSection(arena, section)) |check| break .{ section, check };
    } else return record;
    if (check.observed.files.len == 0) return record;
    var files: std.json.ObjectMap = .empty;
    for (check.observed.files) |file|
        try files.put(arena, file.path, if (file.hash) |hash| .{ .string = hash } else .null);
    try action.put(arena, "checked_at", check.at);
    try action.data.object.put(arena, "files", .{ .object = files });
    var kept: std.ArrayList(u8) = .empty;
    var lines = mem.splitScalar(u8, section.text, '\n');
    while (lines.next()) |line| {
        if (mem.startsWith(u8, line, "- " ++ observed_file)) continue;
        try kept.appendSlice(arena, line);
        if (lines.index != null) try kept.append(arena, '\n');
    }
    return Record.parse(arena, record.summary.id, try record.splice(arena, section.text, kept.items), null);
}

pub fn withSavedFiles(check: Check, arena: mem.Allocator, record: Record) !Check {
    if (check.observed.files.len != 0) return check;
    var result = check;
    if (record.checked_files) |text| {
        const data = try Record.model.Data.parse(arena, text);
        result.observed.files = try savedFiles(arena, data.value.object, check.at) orelse &.{};
    } else for (record.actions) |action| {
        result.observed.files = try savedFiles(arena, action.data.object, check.at) orelse continue;
        break;
    }
    return result;
}

fn savedFiles(arena: mem.Allocator, data: std.json.ObjectMap, at: Str) !?[]const CheckedFile {
    const checked_at = data.get("checked_at") orelse return null;
    const saved = data.get("files") orelse return null;
    if (checked_at != .string or saved != .object or !mem.eql(u8, checked_at.string, at)) return null;
    var files: std.ArrayList(CheckedFile) = .empty;
    for (saved.object.keys(), saved.object.values()) |path, value| {
        const hash = switch (value) {
            .null => null,
            .string => |s| if (validContentHash(s)) try arena.dupe(u8, s) else continue,
            else => continue,
        };
        try files.append(arena, .{ .path = try arena.dupe(u8, path), .hash = hash });
    }
    return files.items;
}

test "saved file paths and hashes survive reuse of the record buffer" {
    var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    var buffer: [4096]u8 = undefined;
    var record = std.heap.FixedBufferAllocator.init(&buffer);
    const data = try Record.model.Data.parse(record.allocator(), "{\"checked_at\":\"now\",\"files\":{\"a\":\"0123456789abcdef\",\"b\":null}}");
    const files = (try savedFiles(arena, data.value.object, "now")).?;
    @memset(&buffer, 0);
    try std.testing.expectEqualStrings("a", files[0].path);
    try std.testing.expectEqualStrings("0123456789abcdef", files[0].hash.?);
    try std.testing.expectEqualStrings("b", files[1].path);
    try std.testing.expect(files[1].hash == null);
}

pub fn checks(arena: mem.Allocator, record: Record) ![]const Check {
    var result: std.ArrayList(Check) = .empty;
    for (record.sections) |section| {
        if (try Check.fromSection(arena, section)) |check| try result.append(arena, try withSavedFiles(check, arena, record));
    }
    return result.items;
}

pub fn nextMidnight(value: Str) ?u64 {
    const date = parseDate(value) orelse return null;
    const year = date.year;
    const month = date.month;
    var days: u64 = date.day;
    for (epoch.epoch_year..year) |y| days += epoch.getDaysInYear(@intCast(y));
    for (1..month) |m| days += epoch.getDaysInMonth(year, @fromBackingInt(@as(u4, @intCast(m))));
    return days * std.time.s_per_day;
}

pub fn checkMillis(check: Check) u64 {
    return timestampMillis(check.at);
}

pub fn timestampMillis(at: Str) u64 {
    const day = nextMidnight(at[0..10]).? - std.time.s_per_day;
    const hours = std.fmt.parseUnsigned(u64, at[11..13], 10) catch unreachable;
    const minutes = std.fmt.parseUnsigned(u64, at[14..16], 10) catch unreachable;
    const seconds = std.fmt.parseUnsigned(u64, at[17..19], 10) catch unreachable;
    const millis = std.fmt.parseUnsigned(u64, at[20..23], 10) catch unreachable;
    return (day + hours * std.time.s_per_hour + minutes * std.time.s_per_min + seconds) * std.time.ms_per_s + millis;
}

pub fn relativePath(path: Str) ?Str {
    var name = path;
    while (mem.startsWith(u8, name, "./")) name = name[2..];
    if (mem.findAny(u8, name, "\\:") != null) return null;
    var parts = mem.splitScalar(u8, name, '/');
    while (parts.next()) |part| {
        if (part.len == 0 or mem.eql(u8, part, "..") or mem.eql(u8, part, ".")) return null;
    }
    return name;
}

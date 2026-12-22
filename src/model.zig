const std = @import("std");
const mem = std.mem;
const Str = []const u8;

pub const Metric = struct { name: Str, value: f64, unit: ?Str = null };

pub const SuggestionState = struct {
    pub const Status = enum { pending, accepting, accepted, dismissed, withdrawn };
    pub const Box = enum { inbox, outbox };

    sender: Str,
    recipient: Str,
    status: Status = .pending,
    record_id: ?Str = null,

    pub fn isLocal(s: SuggestionState) bool {
        return mem.eql(u8, s.sender, s.recipient);
    }

    pub fn boxFor(s: SuggestionState, project: Str) Box {
        return if (mem.eql(u8, s.recipient, project)) .inbox else .outbox;
    }
};

pub const State = union(enum) {
    recorded,
    suggested: SuggestionState,

    pub fn jsonParse(allocator: mem.Allocator, source: anytype, options: std.json.ParseOptions) !State {
        const value = try std.json.innerParse(Str, allocator, source, options);
        if (!mem.eql(u8, value, "recorded")) return error.UnexpectedToken;
        return .recorded;
    }

    pub fn jsonStringify(state: State, writer: *std.json.Stringify) !void {
        try writer.write(@tagName(state));
    }
};

pub const Kind = enum { task, note, fact, rule };

pub const Data = struct {
    value: std.json.Value = .{ .object = .empty },
    bytes: Str = "{}",

    const Order = struct {
        keys: []const Str,

        pub fn lessThan(order: Order, a: usize, b: usize) bool {
            return mem.lessThan(u8, order.keys[a], order.keys[b]);
        }
    };

    pub fn normalize(value: *std.json.Value, depth: usize) !void {
        if (depth > 32) return error.InvalidInput;
        switch (value.*) {
            .object => |*obj| {
                obj.sortUnstable(Order{ .keys = obj.keys() });
                for (obj.values()) |*child| try normalize(child, depth + 1);
            },
            .array => |a| for (a.items) |*child| try normalize(child, depth + 1),
            .number_string => |v| if (mem.findAny(u8, v, "eE.") != null) return error.InvalidInput,
            else => {},
        }
    }

    pub fn parse(arena: mem.Allocator, text: Str) !Data {
        var value = std.json.parseFromSliceLeaky(std.json.Value, arena, text, .{}) catch return error.InvalidInput;
        if (value != .object) return error.InvalidInput;
        try normalize(&value, 0);
        const bytes = try std.json.Stringify.valueAlloc(arena, value, .{});
        return .{ .value = value, .bytes = bytes };
    }

    pub fn jsonStringify(data: Data, writer: *std.json.Stringify) !void {
        try writer.write(data.value);
    }

    pub fn empty(data: Data) bool {
        return data.value.object.count() == 0;
    }

    pub fn metric(name: Str, entry: std.json.Value) ?Metric {
        const amount = if (entry == .object) entry.object.get("value") orelse return null else entry;
        const unit = if (entry == .object) entry.object.get("unit") orelse return null else null;
        return .{
            .name = name,
            .value = switch (amount) {
                .integer => |n| @floatFromInt(n),
                .float => |n| n,
                else => return null,
            },
            .unit = if (unit) |v| if (v == .string) v.string else return null else null,
        };
    }

    pub fn displayMetrics(data: Data, arena: mem.Allocator, kind: Kind) ![]const Metric {
        if (kind != .note or data.empty()) return &.{};
        const obj = data.value.object;
        const values = try arena.alloc(Metric, obj.count());
        for (obj.keys(), obj.values(), values) |name, entry, *item| {
            if (entry == .object and entry.object.count() != 2) return &.{};
            item.* = metric(name, entry) orelse return &.{};
        }
        return values;
    }

    pub const Difference = union(enum) {
        missing: Str,
        added: Str,
        type: struct { name: Str, expected: Str, received: Str },
    };

    fn typeName(value: std.json.Value) Str {
        return switch (value) {
            .null => "null",
            .bool => "true or false",
            .integer, .float, .number_string => "a number",
            .string => "text",
            .array => "a list",
            .object => "an object",
        };
    }

    pub fn difference(data: Data, base: Data) ?Difference {
        if (base.empty()) return null;
        const fields = data.value.object;
        const expected = base.value.object;
        for (expected.keys(), expected.values()) |name, value| {
            const other = fields.get(name) orelse return .{ .missing = name };
            if (value == .null or other == .null) continue;
            const want = typeName(value);
            const got = typeName(other);
            if (!mem.eql(u8, want, got)) return .{ .type = .{ .name = name, .expected = want, .received = got } };
        }
        for (fields.keys()) |name| if (!expected.contains(name)) return .{ .added = name };
        return null;
    }

    pub fn hasMetric(data: Data) bool {
        var entries = data.value.object.iterator();
        while (entries.next()) |pair| if (metric(pair.key_ptr.*, pair.value_ptr.*) != null) return true;
        return false;
    }
};

pub const Execution = struct {
    command: ?Str = null,
    producer: ?Str = null,
    run: ?Str = null,
    event: ?Str = null,
};

pub const Content = struct {
    data: Data = .{},
    execution: Execution = .{},
    evidence: ?Str = null,
    rationale: ?Str = null,
    recheck: ?Str = null,
    next: ?Str = null,

    pub fn preview(content: Content, max_bytes: usize) Content {
        var result = content;
        inline for (.{ "evidence", "rationale", "next" }) |key| {
            if (@field(result, key)) |text| if (text.len > max_bytes) {
                @field(result, key) = null;
            };
        }
        return result;
    }
};

pub const Applicability = enum { matches, changed, unknown };

pub fn validName(name: Str) bool {
    if (name.len == 0 or name.len > 255) return false;
    var parts = mem.splitScalar(u8, name, '.');
    while (parts.next()) |part| {
        if (part.len == 0 or mem.findNone(u8, part, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-") != null) return false;
    }
    return true;
}

pub fn within(subject: Str, parent: Str) bool {
    return mem.startsWith(u8, subject, parent) and (subject.len == parent.len or subject[parent.len] == '.');
}

pub const Condition = struct {
    name: Str,
    value: Str,

    pub fn parse(text: Str) !Condition {
        const name, const value = mem.cutScalar(u8, text, '=') orelse return error.InvalidInput;
        if (!validName(name) or value.len == 0 or value.len != mem.trim(u8, value, " \t").len or mem.findAny(u8, value, "\n\r\x00") != null or mem.find(u8, value, "<!--") != null) return error.InvalidInput;
        return .{ .name = name, .value = value };
    }

    pub fn add(items: *std.ArrayList(Condition), arena: mem.Allocator, text: Str) !void {
        const entry = try parse(text);
        for (items.items) |other| if (mem.eql(u8, entry.name, other.name)) return error.InvalidInput;
        try items.append(arena, entry);
    }
};

pub fn compare(conditions: []const Condition, context: []const Condition) Applicability {
    var missing = false;
    for (conditions) |condition| {
        for (context) |actual| {
            if (!mem.eql(u8, condition.name, actual.name)) continue;
            if (!mem.eql(u8, condition.value, actual.value)) return .changed;
            break;
        } else missing = true;
    }
    return if (missing) .unknown else .matches;
}

pub const Fields = struct {
    subject: ?Str = null,
    conditions: std.ArrayList(Condition) = .empty,
    data: ?Data = null,
    execution: Execution = .{},

    pub fn property(fields: *Fields, arena: mem.Allocator, key: Str, value: Str) !bool {
        inline for (@typeInfo(Execution).@"struct".field_names) |name| {
            const label = comptime blk: {
                var buf: [name.len]u8 = undefined;
                _ = std.ascii.upperString(&buf, name);
                break :blk buf;
            };
            if (mem.eql(u8, key, &label)) {
                if (@field(fields.execution, name) != null or value.len == 0) return error.InvalidInput;
                @field(fields.execution, name) = value;
                return true;
            }
        }
        if (mem.eql(u8, key, "SUBJECT")) {
            if (fields.subject != null or !validName(value)) return error.InvalidInput;
            fields.subject = value;
        } else if (mem.eql(u8, key, "CONTEXT")) {
            try Condition.add(&fields.conditions, arena, value);
        } else if (mem.eql(u8, key, "DATA")) {
            if (fields.data != null) return error.InvalidInput;
            fields.data = try Data.parse(arena, value);
        } else return false;
        return true;
    }

    pub fn content(fields: Fields, sections: anytype) !Content {
        const run = fields.execution;
        if ((run.producer == null) != (run.run == null) or (run.event != null and run.run == null)) return error.InvalidIdentity;
        return .{
            .data = fields.data orelse .{},
            .execution = run,
            .evidence = section(sections, "Evidence"),
            .rationale = section(sections, "Rationale"),
            .recheck = section(sections, "Recheck"),
            .next = section(sections, "Next step"),
        };
    }

    fn section(sections: anytype, name: Str) ?Str {
        var it = mem.reverseIterator(sections);
        while (it.next()) |part| {
            if (!std.ascii.eqlIgnoreCase(part.baseHeading(), name)) continue;
            const text = mem.trim(u8, part.text, " \t\r\n");
            if (text.len != 0) return text;
        }
        return null;
    }
};

test "rule data differs by missing fields, types and added fields" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const base = try Data.parse(arena.allocator(), "{\"rows\":1000,\"note\":null}");
    const cases = [_]struct { Str, ?std.meta.Tag(Data.Difference) }{
        .{ "{\"rows\":0.5,\"note\":\"any\"}", null },
        .{ "{\"row\":5,\"note\":null}", .missing },
        .{ "{}", .missing },
        .{ "{\"rows\":\"lots\",\"note\":null}", .type },
        .{ "{\"rows\":5,\"note\":null,\"extra\":1}", .added },
    };
    for (cases) |case| {
        const text, const expected = case;
        const actual = (try Data.parse(arena.allocator(), text)).difference(base);
        try std.testing.expectEqual(expected, if (actual) |d| std.meta.activeTag(d) else null);
    }
    try std.testing.expect(base.difference(.{}) == null);
}

test "a known mismatch wins over a missing key" {
    const conditions = [_]Condition{ try .parse("lane=priority"), try .parse("driver=2") };
    try std.testing.expectEqual(.unknown, compare(&conditions, &.{}));
    try std.testing.expectEqual(.changed, compare(&conditions, &.{try .parse("driver=1")}));
    try std.testing.expectEqual(.matches, compare(&conditions, &conditions));
    try std.testing.expect(!within("sender2", "sender"));
    try std.testing.expect(within("sender.batch", "sender"));
}

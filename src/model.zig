const std = @import("std");
const mem = std.mem;
const Str = []const u8;

pub const Metric = struct { name: Str, value: f64 };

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

pub const Content = union(enum) {
    observation: struct { command: ?Str, metrics: []const Metric, producer: ?Str = null, run: ?Str = null, event: ?Str = null, unit: ?Str = null },
    finding: struct { claim: Str, evidence: ?Str },
    decision: struct { value: Str, rationale: ?Str, recheck: ?Str },
    constraint: struct { rule: Str },
    work: struct { objective: Str, closed: bool, next: ?Str },

    pub fn preview(content: Content, max_bytes: usize) Content {
        var result = content;
        const text: *?Str = switch (result) {
            .decision => |*v| &v.rationale,
            .finding => |*v| &v.evidence,
            .work => |*v| &v.next,
            .observation, .constraint => return result,
        };
        if (text.*) |body| {
            if (body.len > max_bytes) text.* = null;
        }
        return result;
    }
};

pub const Kind = std.meta.Tag(Content);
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
        if (!validName(name) or value.len == 0 or value.len != mem.trim(u8, value, " \t").len or mem.find(u8, value, "<!--") != null) return error.InvalidInput;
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
    value: ?Str = null,
    command: ?Str = null,
    producer: ?Str = null,
    run: ?Str = null,
    event: ?Str = null,
    unit: ?Str = null,
    metrics: std.ArrayList(Metric) = .empty,

    pub fn property(fields: *Fields, arena: mem.Allocator, key: Str, value: Str) !bool {
        inline for (.{ "producer", "run", "event", "unit" }, .{ "PRODUCER", "RUN", "EVENT", "UNIT" }) |field, label| {
            if (mem.eql(u8, key, label)) {
                if (@field(fields, field) != null or value.len == 0) return error.InvalidInput;
                @field(fields, field) = value;
                return true;
            }
        }
        if (mem.eql(u8, key, "SUBJECT")) {
            if (fields.subject != null or !validName(value)) return error.InvalidInput;
            fields.subject = value;
        } else if (mem.eql(u8, key, "WHEN")) {
            try Condition.add(&fields.conditions, arena, value);
        } else if (mem.eql(u8, key, "VALUE")) {
            if (fields.value != null or value.len == 0) return error.InvalidInput;
            fields.value = value;
        } else if (mem.eql(u8, key, "COMMAND")) {
            if (fields.command != null or value.len == 0) return error.InvalidInput;
            fields.command = value;
        } else if (mem.eql(u8, key, "METRIC")) {
            const pair = Condition.parse(value) catch return error.InvalidMetric;
            for (fields.metrics.items) |other| if (mem.eql(u8, pair.name, other.name)) return error.DuplicateMetric;
            const number = std.fmt.parseFloat(f64, pair.value) catch return error.InvalidMetric;
            if (!std.math.isFinite(number)) return error.InvalidMetric;
            try fields.metrics.append(arena, .{ .name = pair.name, .value = number });
        } else return false;
        return true;
    }

    pub fn content(fields: Fields, kind: Kind, title: Str, status: ?Str, sections: anytype) !Content {
        if ((fields.producer == null) != (fields.run == null) or (fields.event != null and fields.run == null) or (kind != .observation and (fields.run != null or fields.unit != null))) return error.InvalidIdentity;
        if (kind != .observation and fields.metrics.items.len != 0) return error.MetricRequiresObservation;
        if (kind != .observation and fields.command != null) return error.CommandRequiresObservation;
        if (kind != .decision and kind != .constraint and fields.value != null) return error.InvalidValueType;
        return switch (kind) {
            .observation => .{ .observation = .{ .command = fields.command, .metrics = fields.metrics.items, .producer = fields.producer, .run = fields.run, .event = fields.event, .unit = fields.unit } },
            .finding => .{ .finding = .{ .claim = title, .evidence = section(sections, "Evidence") } },
            .decision => .{ .decision = .{
                .value = fields.value orelse title,
                .rationale = section(sections, "Rationale"),
                .recheck = section(sections, "Recheck when"),
            } },
            .constraint => .{ .constraint = .{ .rule = fields.value orelse title } },
            .work => .{ .work = .{ .objective = title, .closed = mem.eql(u8, status orelse "", "CLOSED"), .next = section(sections, "Next step") } },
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

test "a known mismatch wins over a missing key" {
    const conditions = [_]Condition{ try .parse("lane=priority"), try .parse("driver=2") };
    try std.testing.expectEqual(.unknown, compare(&conditions, &.{}));
    try std.testing.expectEqual(.changed, compare(&conditions, &.{try .parse("driver=1")}));
    try std.testing.expectEqual(.matches, compare(&conditions, &conditions));
    try std.testing.expect(!within("sender2", "sender"));
    try std.testing.expect(within("sender.batch", "sender"));
}

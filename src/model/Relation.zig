const std = @import("std");
const mem = std.mem;
const Record = @import("Record.zig");
const Kind = Record.Kind;
const Edit = Record.Edit;
const Str = []const u8;

pub const Relation = enum {
    REQUIRES,
    EXTENDS,
    SUPPORTS,
    INFORMS,
    PRODUCES,
    MANDATES,
    ASSUMES,
    GOVERNS,
    IMPLEMENTS,
    TESTS,
    GUIDES,
    EXPLAINS,
    ASSESSES,
    PROMPTS,
    QUALIFIES,
    REVISITS,

    pub const Signature = struct {
        source: Kind,
        target: Kind,
    };

    pub fn signature(relation: Relation) Signature {
        return switch (relation) {
            .EXTENDS => .{ .source = .rule, .target = .rule },
            .MANDATES => .{ .source = .rule, .target = .task },
            .ASSUMES => .{ .source = .rule, .target = .fact },
            .GOVERNS => .{ .source = .rule, .target = .note },
            .IMPLEMENTS => .{ .source = .task, .target = .rule },
            .REQUIRES => .{ .source = .task, .target = .task },
            .TESTS => .{ .source = .task, .target = .fact },
            .PRODUCES => .{ .source = .task, .target = .note },
            .INFORMS => .{ .source = .fact, .target = .rule },
            .GUIDES => .{ .source = .fact, .target = .task },
            .EXPLAINS => .{ .source = .fact, .target = .note },
            .ASSESSES => .{ .source = .note, .target = .rule },
            .PROMPTS => .{ .source = .note, .target = .task },
            .SUPPORTS => .{ .source = .note, .target = .fact },
            .REVISITS => .{ .source = .note, .target = .note },
            .QUALIFIES => .{ .source = .fact, .target = .fact },
        };
    }

    const verbs = blk: {
        @setEvalBranchQuota(10000);
        const Row = std.EnumArray(Kind, Relation);
        var table: std.EnumArray(Kind, Row) = undefined;
        for (std.enums.values(Kind)) |source| {
            var row: Row = undefined;
            var seen: std.EnumSet(Kind) = .empty;
            for (std.enums.values(Relation)) |relation| {
                const sig = relation.signature();
                if (sig.source != source) continue;
                if (seen.contains(sig.target)) @compileError("Duplicate link from " ++ @tagName(source) ++ " to " ++ @tagName(sig.target));
                seen.insert(sig.target);
                row.set(sig.target, relation);
            }
            if (seen.count() != std.enums.values(Kind).len) @compileError("Incomplete links from " ++ @tagName(source));
            table.set(source, row);
        }
        break :blk table;
    };

    pub fn suggest(source: Kind, target: Kind) Relation {
        return verbs.get(source).get(target);
    }

    pub fn field(relation: Relation) LinkField {
        return switch (relation) {
            inline else => |kind| @field(LinkField, @tagName(kind)),
        };
    }

    pub fn verb(relation: Relation) Str {
        return relation.field().verb();
    }

    pub fn propertyIssue(relation: Relation, props: LinkProperties) ?Str {
        if (props.contradicts and relation != .QUALIFIES) return "--contradicts requires fact -> fact";
        if (props.supersedes and relation != .EXTENDS and relation != .QUALIFIES and relation != .REVISITS)
            return "--supersedes requires two rules, two facts or two notes";
        if (props.constraint and relation != .ASSUMES) return "--constraint requires rule -> fact";
        if (props.revision != null and relation != .SUPPORTS) return "Only note -> fact supports a pinned target among typed relations";
        return null;
    }
};

pub const LinkField = enum {
    REQUIRES,
    SOURCE,
    ORIGIN,
    EXTENDS,
    @"BASED-ON",
    SUPPORTS,
    INFORMS,
    PRODUCES,
    @"DERIVED-FROM",
    MANDATES,
    ASSUMES,
    GOVERNS,
    IMPLEMENTS,
    TESTS,
    GUIDES,
    EXPLAINS,
    ASSESSES,
    PROMPTS,
    QUALIFIES,
    REVISITS,

    pub fn typed(kind: LinkField) ?Relation {
        return switch (kind) {
            .SOURCE, .@"BASED-ON", .@"DERIVED-FROM", .ORIGIN => null,
            inline else => |field| @field(Relation, @tagName(field)),
        };
    }

    pub fn verb(relation: LinkField) Str {
        return switch (relation) {
            inline else => |kind| kind.name(.option),
        };
    }

    pub fn parseVerb(value: Str) ?LinkField {
        for (std.enums.values(LinkField)) |relation| {
            if (std.ascii.eqlIgnoreCase(value, relation.verb())) return relation;
        }
        return null;
    }

    pub fn typeIssue(relation: LinkField, source: Kind, target: Kind) ?Str {
        switch (relation) {
            inline else => |kind| if (comptime kind.typed()) |rel| {
                const sig = comptime rel.signature();
                if (source != sig.source or target != sig.target) {
                    const expected = comptime "The '" ++ kind.verb() ++ "' link expects " ++ @tagName(sig.source) ++ " -> " ++ @tagName(sig.target);
                    if (kind == .REQUIRES and target != .task) return expected ++ ". Use 'based-on' to cite evidence";
                    return expected;
                }
            },
        }
        return null;
    }

    pub fn isSource(kind: LinkField) bool {
        return kind == .SOURCE or kind == .@"BASED-ON" or kind == .@"DERIVED-FROM";
    }

    pub fn isBasis(kind: LinkField) bool {
        return kind.isSource() or kind == .ASSUMES;
    }

    pub fn name(comptime relation: LinkField, comptime format: enum { option, label }) Str {
        return comptime blk: {
            const key = @tagName(relation);
            var buf: [key.len]u8 = undefined;
            _ = std.ascii.lowerString(&buf, key);
            if (format == .label) {
                buf[0] = key[0];
                mem.replaceScalar(u8, &buf, '-', ' ');
            }
            break :blk std.fmt.comptimePrint("{s}", .{buf});
        };
    }
};

pub const LinkProperties = struct {
    contradicts: bool = false,
    supersedes: bool = false,
    constraint: bool = false,
    revision: ?Str = null,

    pub const flag_names = .{ "constraint", "contradicts", "supersedes" };

    pub fn hasFlags(props: LinkProperties) bool {
        return props.contradicts or props.supersedes or props.constraint;
    }

    pub fn includesFlags(props: LinkProperties, flags: LinkProperties) bool {
        inline for (flag_names) |key| {
            if (@field(flags, key) and !@field(props, key)) return false;
        }
        return true;
    }

    pub fn setFlags(props: *LinkProperties, flags: LinkProperties, enabled: bool) void {
        inline for (flag_names) |key| {
            if (@field(flags, key)) @field(props, key) = enabled;
        }
    }

    fn suffix(props: LinkProperties) Str {
        if (props.contradicts) return if (props.supersedes) "+contradicts+supersedes" else "+contradicts";
        if (props.supersedes) return "+supersedes";
        if (props.constraint) return "+constraint";
        return "";
    }

    pub fn describe(props: LinkProperties, arena: mem.Allocator, target: Str) !Str {
        if (props.revision) |rev| return arena.print("{s}@{s}", .{ target, rev });
        if (!props.hasFlags()) return target;
        const flags = if (props.contradicts and props.supersedes) "contradicts, supersedes" else props.suffix()[1..];
        return arena.print("{s} ({s})", .{ target, flags });
    }

    pub fn jsonStringify(props: LinkProperties, writer: *std.json.Stringify) !void {
        try writer.beginObject();
        inline for (flag_names) |key| {
            if (@field(props, key)) {
                try writer.objectField(key);
                try writer.write(true);
            }
        }
        if (props.revision) |rev| {
            try writer.objectField("revision");
            try writer.write(rev);
        }
        try writer.endObject();
    }
};

pub const Link = struct {
    kind: LinkField,
    target: Str,
    properties: LinkProperties = .{},
    line: usize,

    pub fn jsonStringify(link: Link, writer: *std.json.Stringify) !void {
        try writer.write(.{ .kind = link.kind, .target = link.target, .revision = link.properties.revision, .properties = link.properties, .line = link.line });
    }

    pub fn matchesVersion(link: Link, revision: Str, statement: Str) bool {
        const pin = link.properties.revision orelse return true;
        return mem.eql(u8, pin, if (link.kind == .SUPPORTS) statement else revision);
    }

    pub fn fromReference(kind: LinkField, value: Str, line: usize) !Link {
        const target = mem.sliceTo(value, '@');
        const pin = if (target.len < value.len) value[target.len + 1 ..] else null;
        if (pin) |rev| if ((!kind.isSource() and kind != .SUPPORTS) or !Record.validRevision(rev)) return error.InvalidInput;
        return .{ .kind = kind, .target = target, .properties = .{ .revision = pin }, .line = line };
    }

    pub fn parse(kind: LinkField, value: Str, line: usize) !Link {
        const base, const flags = mem.cutScalar(u8, value, '+') orelse return fromReference(kind, value, line);
        const relation = kind.typed() orelse return error.InvalidInput;
        var link = try fromReference(kind, base, line);
        const props = &link.properties;
        var parts = mem.splitScalar(u8, flags, '+');
        while (parts.next()) |flag| {
            inline for (LinkProperties.flag_names) |key| {
                if (mem.eql(u8, flag, key)) {
                    @field(props, key) = true;
                    break;
                }
            } else return error.InvalidInput;
        }
        if (relation.propertyIssue(props.*) != null or !mem.eql(u8, flags, props.suffix()[1..])) return error.InvalidInput;
        return link;
    }

    pub fn reference(link: Link, arena: mem.Allocator) !Str {
        if (link.properties.revision) |rev| return arena.print("{s}@{s}", .{ link.target, rev });
        if (link.properties.hasFlags()) return arena.print("{s}{s}", .{ link.target, link.properties.suffix() });
        return link.target;
    }

    pub fn display(link: Link, arena: mem.Allocator) !Str {
        return link.properties.describe(arena, link.target);
    }

    pub fn sameEdge(link: Link, other: Link) bool {
        return link.kind == other.kind and mem.eql(u8, link.target, other.target) and
            mem.eql(u8, link.properties.revision orelse "", other.properties.revision orelse "");
    }

    pub fn edit(link: Link, arena: mem.Allocator, action: Edit.Action) !Edit {
        return .{ .field = .{ .key = @tagName(link.kind), .value = try link.reference(arena), .action = action } };
    }
};

test "typed links round trip only with properties permitted by their relation" {
    const testing = std.testing;
    const pin: [64]u8 = @splat('a');
    for ([_]struct { LinkField, Str }{
        .{ .QUALIFIES, "aaaaaaaaaaaa+contradicts" },
        .{ .QUALIFIES, "aaaaaaaaaaaa+contradicts+supersedes" },
        .{ .EXTENDS, "aaaaaaaaaaaa+supersedes" },
        .{ .REVISITS, "aaaaaaaaaaaa+supersedes" },
        .{ .ASSUMES, "aaaaaaaaaaaa+constraint" },
        .{ .SUPPORTS, "aaaaaaaaaaaa@" ++ pin },
    }) |example| {
        const field, const value = example;
        const link = try Link.parse(field, value, 1);
        const saved = try link.reference(testing.allocator);
        defer testing.allocator.free(saved);
        try testing.expectEqualStrings(value, saved);
    }
    try testing.expectError(error.InvalidInput, Link.parse(.QUALIFIES, "aaaaaaaaaaaa+constraint", 1));
    try testing.expectError(error.InvalidInput, Link.parse(.EXTENDS, "aaaaaaaaaaaa+contradicts", 1));
    try testing.expectError(error.InvalidInput, Link.parse(.SUPPORTS, "aaaaaaaaaaaa+unknown", 1));
    try testing.expectError(error.InvalidInput, Link.parse(.SOURCE, "aaaaaaaaaaaa+supersedes", 1));
    try testing.expectError(error.InvalidInput, Link.parse(.SUPPORTS, "aaaaaaaaaaaa@short", 1));
}

test "each pair of memory types suggests exactly one verb and checks its direction" {
    try std.testing.expectEqual(16, std.enums.values(Relation).len);
    const kinds = [_]Kind{ .rule, .task, .fact, .note };
    const matrix = [_][4]Str{
        .{ "extends", "mandates", "assumes", "governs" },
        .{ "implements", "requires", "tests", "produces" },
        .{ "informs", "guides", "qualifies", "explains" },
        .{ "assesses", "prompts", "supports", "revisits" },
    };
    for (kinds, matrix) |from, row| {
        for (kinds, row) |to, verb| {
            const suggested = Relation.suggest(from, to);
            try std.testing.expectEqualStrings(verb, suggested.verb());
            try std.testing.expectEqual(suggested.field(), LinkField.parseVerb(verb).?);
            for (std.enums.values(Relation)) |other| {
                const sig = other.signature();
                try std.testing.expectEqual(other == suggested, sig.source == from and sig.target == to);
                try std.testing.expectEqual(other == suggested, other.field().typeIssue(from, to) == null);
            }
        }
    }
}

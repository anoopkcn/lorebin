const Record = @This();
const std = @import("std");
const diagnostic = @import("terminal.zig").diagnostic;
const Project = @import("Project.zig");
const mem = std.mem;
const Str = []const u8;

pub const Timeline = @import("Timeline.zig");
pub const model = @import("model.zig");
pub const Kind = model.Kind;
pub const Content = model.Content;
pub const State = model.State;

pub const Counts = std.EnumArray(Kind, usize);

pub fn isEvidence(kind: Kind) bool {
    return kind == .fact or kind == .note;
}

pub fn isUnapproved(status: ?Str) bool {
    const value = status orelse return false;
    for ([_]Str{
        "DRAFT",      "SUGGESTED",    "PROPOSED", "PENDING",  "IN REVIEW", "PENDING APPROVAL",
        "UNAPPROVED", "NOT APPROVED", "DEFERRED", "REJECTED", "WITHDRAWN",
    }) |label| if (std.ascii.eqlIgnoreCase(value, label)) return true;
    return false;
}

pub const Summary = struct {
    id: Str,
    path: Str,
    revision: Str,
    created: Str,
    updated: Str,
    title: Str,
    type: Kind,
    state: State = .recorded,
    status: ?Str,
    slug: ?Str = null,
    conflicts_with: ?Str = null,

    pub fn withConflict(s: Summary, other: ?Str) Summary {
        var result = s;
        result.conflicts_with = other;
        return result;
    }

    pub fn jsonStringify(s: Summary, writer: *std.json.Stringify) !void {
        try writeSummary(s, writer);
    }
};

pub fn writeSummary(s: anytype, writer: *std.json.Stringify) !void {
    try writer.beginObject();
    inline for (@typeInfo(@TypeOf(s)).@"struct".field_names) |name| {
        if (!mem.eql(u8, name, "conflicts_with") or s.conflicts_with != null) {
            try writer.objectField(name);
            try writer.write(@field(s, name));
        }
    }
    try writer.endObject();
}

pub fn headingName(heading: Str) Str {
    return heading[0 .. mem.find(u8, heading, " (") orelse heading.len];
}

pub const Section = struct {
    heading: Str,
    level: usize,
    start: usize,
    text: Str = "",

    pub fn baseHeading(section: Section) Str {
        return headingName(section.heading);
    }

    pub fn paragraphs(section: Section) Paragraphs {
        return .{ .lines = mem.splitScalar(u8, section.text, '\n') };
    }
};

const Paragraphs = struct {
    lines: mem.SplitIterator(u8, .scalar),

    pub fn next(it: *Paragraphs) ?Str {
        var start = it.lines.index orelse return null;
        var fence: Str = "";
        while (true) {
            const end = it.lines.index orelse it.lines.buffer.len;
            if (it.lines.next()) |line| {
                const trimmed = mem.trim(u8, line, " \t\r");
                if (fenceLine(&fence, trimmed) or trimmed.len != 0) continue;
            }
            const text = mem.trim(u8, it.lines.buffer[start..end], " \t\r\n");
            if (text.len != 0) return text;
            start = it.lines.index orelse return null;
        }
    }
};

pub const Relation = enum {
    @"DEPENDS-ON",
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
            .@"DEPENDS-ON" => .{ .source = .task, .target = .task },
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

    pub fn suggest(source: Kind, target: Kind) Relation {
        for (std.enums.values(Relation)) |relation| {
            const sig = relation.signature();
            if (sig.source == source and sig.target == target) return relation;
        }
        unreachable;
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
    @"DEPENDS-ON",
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

    fn typeIssue(relation: LinkField, source: Kind, target: Kind) ?Str {
        switch (relation) {
            inline else => |kind| if (comptime kind.typed()) |rel| {
                const sig = comptime rel.signature();
                if (source != sig.source or target != sig.target) {
                    const expected = comptime "The '" ++ kind.verb() ++ "' link expects " ++ @tagName(sig.source) ++ " -> " ++ @tagName(sig.target);
                    if (kind == .@"DEPENDS-ON" and target != .task) return expected ++ ". Use 'based-on' to cite evidence";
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
        if (relation == .@"DEPENDS-ON") return if (format == .label) "Requires" else "requires";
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

pub const UnknownField = struct {
    key: Str,
    value: Str,
    line: usize,

    const system = [_]Str{ "CHECK", "REVIEW", "ATTEMPT", "SENDER" };
    const readable = [_]Str{ "ACTION", "SLUG", "TYPE", "STATUS", "CREATED", "UPDATED", "VERIFIED", "SUGGESTION", "FILES", "TAGS", "SUBJECT", "CONTEXT", "DATA", "COMMAND", "PRODUCER", "RUN", "EVENT", "REQUIRES" };
    const min_similar = 5;

    fn isSystem(key: Str) bool {
        for (system) |name| if (mem.eql(u8, key, name)) return true;
        return false;
    }

    pub fn retiredLink(field: UnknownField) ?Str {
        if (mem.eql(u8, field.key, "CONTRADICTS")) return "CONTRADICTS is not a relation. Use QUALIFIES: FACT+contradicts between facts";
        if (mem.eql(u8, field.key, "CONSTRAINED-BY")) return "CONSTRAINED-BY is not a relation. Use ASSUMES: FACT+constraint on a rule";
        if (mem.eql(u8, field.key, "SUPERSEDES")) return "SUPERSEDES is not a relation. Add +supersedes to the target of an EXTENDS, QUALIFIES or REVISITS link";
        return null;
    }

    pub fn correction(field: UnknownField) ?Str {
        const near = @import("spelling.zig").near;
        for (system ++ readable) |name| if (name.len >= min_similar and near(field.key, name)) return name;
        for (std.enums.values(LinkField)) |relation| {
            const name = @tagName(relation);
            if (name.len >= min_similar and near(field.key, name)) return name;
        }
        return null;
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

    pub fn fromReference(kind: LinkField, value: Str, line: usize) !Link {
        const target = mem.sliceTo(value, '@');
        const pin = if (target.len < value.len) value[target.len + 1 ..] else null;
        if (pin) |rev| if ((!kind.isSource() and kind != .SUPPORTS) or !validRevision(rev)) return error.InvalidInput;
        return .{ .kind = kind, .target = target, .properties = .{ .revision = pin }, .line = line };
    }

    fn parse(kind: LinkField, value: Str, line: usize) !Link {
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

const Property = struct { key: Str, value: Str, span: Str };

pub fn validListItem(value: Str) bool {
    return value.len != 0 and mem.trim(u8, value, " \t").len == value.len and
        mem.findAny(u8, value, ",\r\n\x00") == null and mem.find(u8, value, "<!--") == null and
        std.unicode.utf8ValidateSlice(value);
}

pub fn validSlug(name: Str) bool {
    if ((mem.startsWith(u8, name, "d-") or mem.startsWith(u8, name, "a-")) and Project.isId(name[2..])) return false;
    return name.len != 0 and name[0] != '-' and name[name.len - 1] != '-' and
        mem.findNone(u8, name, "abcdefghijklmnopqrstuvwxyz0123456789-") == null and
        !Project.isId(name) and !Project.isProjectId(name) and !Project.isSuggestionId(name);
}

summary: Summary,
subject: ?Str = null,
conditions: []const model.Condition = &.{},
content: Content,
actions: []const Timeline.Action = &.{},
properties: []const Property = &.{},
updated_key: usize = 0,
slug_line: usize = 1,
status_line: usize = 1,
text: Str,
files: []const Str,
tags: []const Str,
verified: ?Str,
checked_files: ?Str = null,
suggestion: ?Str = null,
sections: []const Section,
unclosed_block: bool = false,
links: []const Link,
unknown: []const UnknownField = &.{},

pub const Memory = struct {
    id: Str,
    revision: Str,
    type: Kind,
    slug: ?Str,
    title: Str,
    body: Str,
    data: model.Data,
    subject: ?Str,
    context: []const model.Condition,
    evidence: ?Str,
    tags: []const Str,
    files: []const Str,
    links: []const Link,
};

pub fn memory(rec: Record, arena: mem.Allocator) !Memory {
    return .{
        .id = rec.summary.id,
        .revision = try rec.contentRevision(arena),
        .type = rec.summary.type,
        .slug = rec.summary.slug,
        .title = rec.summary.title,
        .body = try rec.memoryBody(arena),
        .data = rec.content.data,
        .subject = rec.subject,
        .context = rec.conditions,
        .evidence = rec.content.evidence,
        .tags = rec.tags,
        .files = rec.files,
        .links = rec.links,
    };
}

fn memoryBody(rec: Record, arena: mem.Allocator) !Str {
    const verification = @import("verification.zig");
    var start = rec.positionOf(rec.sections[0].text);
    var parts: std.ArrayList(Str) = .empty;
    for (rec.sections) |section| {
        if (try verification.Check.fromSection(arena, section) == null) continue;
        const part = mem.trim(u8, rec.text[start..section.start], " \t\r\n");
        if (part.len != 0) try parts.append(arena, part);
        start = rec.positionOf(section.text) + section.text.len;
    }
    const last = mem.trim(u8, rec.text[start..], " \t\r\n");
    if (parts.items.len == 0) return last;
    if (last.len != 0) try parts.append(arena, last);
    return mem.join(arena, "\n\n", parts.items);
}

pub fn contentRevision(rec: Record, arena: mem.Allocator) !Str {
    var hash = std.crypto.hash.Blake3.init(.{});
    var offset: usize = 0;
    for (rec.properties) |prop| {
        if (!mem.eql(u8, prop.key, "ACTION") and !mem.eql(u8, prop.key, "UPDATED") and !mem.eql(u8, prop.key, "STATUS") and !mem.eql(u8, prop.key, "VERIFIED")) continue;
        const pos = rec.positionOf(prop.span);
        hash.update(rec.text[offset..pos]);
        offset = pos + prop.span.len;
    }
    hash.update(rec.text[offset..rec.positionOf(rec.sections[0].text)]);
    hash.update(try rec.memoryBody(arena));
    var bytes: [32]u8 = undefined;
    hash.final(&bytes);
    return arena.dupe(u8, &std.fmt.bytesToHex(bytes, .lower));
}

pub fn ensureCreation(rec: Record, arena: mem.Allocator) !Record {
    if (rec.actions.len > 0) return rec;
    return rec.withAction(arena, try Timeline.creation(arena, rec, null));
}

pub fn withAction(rec: Record, arena: mem.Allocator, action: Timeline.Action) !Record {
    const json = try action.encode(arena);
    var i: usize = 0;
    for (rec.properties) |prop| {
        if (!mem.eql(u8, prop.key, "ACTION")) continue;
        if (mem.eql(u8, rec.actions[i].id, action.id)) {
            const text = try rec.splice(arena, prop.value, json);
            return parse(arena, rec.summary.id, text, null);
        }
        i += 1;
    }
    const at = rec.positionOf(rec.sections[0].text);
    const nl: Str = if (mem.find(u8, rec.text, "\r\n") != null) "\r\n" else "\n";
    const line = try arena.print("{s}- ACTION: {s}{s}", .{ if (at > 0 and rec.text[at - 1] != '\n') nl else "", json, nl });
    const text = try mem.concat(arena, u8, &.{ rec.text[0..at], line, rec.text[at..] });
    return parse(arena, rec.summary.id, text, null);
}

pub fn sameActions(rec: Record, other: Record) bool {
    if (rec.actions.len != other.actions.len) return false;
    var index: usize = 0;
    for (rec.properties) |prop| {
        if (!mem.eql(u8, prop.key, "ACTION")) continue;
        while (index < other.properties.len and !mem.eql(u8, other.properties[index].key, "ACTION")) index += 1;
        if (index == other.properties.len or !mem.eql(u8, prop.value, other.properties[index].value)) return false;
        index += 1;
    }
    return true;
}

pub const TaskSummary = struct {
    objective: ?Str = null,
    progress: ?Str = null,
    verification: ?Str = null,
    next: ?Str = null,
    attempts: ?Str = null,
};

pub fn taskSummary(record: Record) TaskSummary {
    var preamble = record.sections[0].paragraphs();
    var work: TaskSummary = .{ .objective = preamble.next() };
    for (record.sections, 0..) |section, i| {
        const heading = section.baseHeading();
        const slot: *?Str = if (std.ascii.eqlIgnoreCase(heading, "Objective"))
            &work.objective
        else if (std.ascii.eqlIgnoreCase(heading, "Next step"))
            &work.next
        else if (std.ascii.eqlIgnoreCase(heading, "Verification"))
            &work.verification
        else if (std.ascii.eqlIgnoreCase(heading, "Progress") or
            std.ascii.eqlIgnoreCase(heading, "Attempts") or
            std.ascii.eqlIgnoreCase(heading, "Findings") or
            std.ascii.eqlIgnoreCase(heading, "Resolution"))
            &work.progress
        else
            continue;
        const text = record.sectionBody(i);
        if (text.len == 0) continue;
        slot.* = text;
        if (std.ascii.eqlIgnoreCase(heading, "Attempts")) work.attempts = text;
    }
    return work;
}

pub fn validTimestamp(value: Str) bool {
    const format = "0000-00-00T00:00:00.000Z";
    if (value.len != format.len) return false;
    for (value, format) |c, expected| {
        if (expected == '0') {
            if (!std.ascii.isDigit(c)) return false;
        } else if (c != expected) return false;
    }
    return @import("verification.zig").validDate(value[0..10]) and
        mem.order(u8, value[11..13], "24") == .lt and value[14] < '6' and value[17] < '6';
}

pub fn timestamp(arena: mem.Allocator, io: std.Io) !Str {
    const ms: u64 = @intCast(std.Io.Timestamp.now(io, .real).toMilliseconds());
    const time: std.time.epoch.EpochSeconds = .{ .secs = ms / 1000 };
    const year = time.getEpochDay().calculateYearDay();
    const day = year.calculateMonthDay();
    const clock = time.getDaySeconds();
    return arena.print("{d:0>4}-{d:0>2}-{d:0>2}T{d:0>2}:{d:0>2}:{d:0>2}.{d:0>3}Z", .{
        year.year,
        day.month.numeric(),
        day.day_index + 1,
        clock.getHoursIntoDay(),
        clock.getMinutesIntoHour(),
        clock.getSecondsIntoMinute(),
        ms % 1000,
    });
}

pub fn render(arena: mem.Allocator, io: std.Io, title: Str, kind: Kind, properties: Str) !Str {
    const now = try timestamp(arena, io);
    const status: Str = if (kind == .task) "- STATUS: OPEN\n" else "";
    return arena.print("# {s}\n\n- TYPE: {t}\n{s}- CREATED: {s}\n- UPDATED: {s}\n{s}", .{ title, kind, status, now, now, properties });
}

pub fn parse(arena: mem.Allocator, id: Str, text: Str, known_revision: ?Str) !Record {
    return parseInState(arena, id, text, known_revision, .recorded);
}

pub fn parseInState(arena: mem.Allocator, id: Str, text: Str, known_revision: ?Str, state: State) !Record {
    return parseWithActions(arena, id, text, known_revision, state, .empty);
}

pub const ActionMap = std.StringHashMapUnmanaged(*const Timeline.Action);

pub fn actionMap(record: Record, arena: mem.Allocator) !ActionMap {
    var map: ActionMap = .empty;
    try map.ensureTotalCapacity(arena, @intCast(record.actions.len));
    for (record.properties) |prop| {
        if (mem.eql(u8, prop.key, "ACTION")) map.putAssumeCapacityNoClobber(prop.value, &record.actions[map.count()]);
    }
    return map;
}

pub fn parseWithActions(arena: mem.Allocator, id: Str, text: Str, known_revision: ?Str, state: State, known: ActionMap) !Record {
    const path = if (id.len == 0) "the new record" else if (state == .suggested) id else try mem.concat(arena, u8, &.{ ".lorebin/records/", id, "/RECORD.md" });
    if (mem.findScalar(u8, text, 0) != null) return invalid(path, 1, "NUL byte in record");
    var title: ?Str = null;
    var kind: ?Kind = null;
    var type_line: usize = 1;
    var fields: model.Fields = .{};
    var actions: std.ArrayList(Timeline.Action) = .empty;
    var action_ids: std.StringHashMapUnmanaged(void) = .empty;
    var status: ?Str = null;
    var created: ?Str = null;
    var updated: ?Str = null;
    var updated_key: usize = 0;
    var status_line: usize = 1;
    var files: std.ArrayList(Str) = .empty;
    var tags: std.ArrayList(Str) = .empty;
    var slug: ?Str = null;
    var slug_line: usize = 1;
    var properties: std.ArrayList(Property) = .empty;
    var verified: ?Str = null;
    var suggestion: ?Str = null;
    var sections: std.ArrayList(Section) = .empty;
    var current: Section = .{ .heading = "", .level = 0, .start = 0 };
    var content_start: usize = 0;
    var links: std.ArrayList(Link) = .empty;
    var unknown: std.ArrayList(UnknownField) = .empty;
    var saw_origin = false;
    var lines = mem.splitScalar(u8, text, '\n');
    var line_no: usize = 0;
    var comment = false;
    var fence: Str = "";
    var header = true;
    var saw_property = false;
    var header_line: usize = 1;
    while (lines.index) |offset| {
        const raw = lines.next().?;
        line_no += 1;
        const original = mem.trim(u8, raw, " \t\r");
        var line = original;
        if (fence.len != 0) {
            _ = fenceLine(&fence, line);
            continue;
        }
        if (comment) {
            const close = mem.find(u8, line, "-->") orelse continue;
            comment = false;
            line = mem.trimStart(u8, line[close + 3 ..], " \t");
            if (line.len == 0) continue;
        } else if (line.len == 0) {
            if (saw_property) header = false;
            continue;
        }
        while (mem.startsWith(u8, line, "<!--")) {
            const close = mem.findPos(u8, line, 4, "-->") orelse {
                comment = true;
                line = "";
                break;
            };
            line = mem.trimStart(u8, line[close + 3 ..], " \t");
        }
        if (line.len == 0) continue;
        if (fenceLine(&fence, line)) {
            if (title != null) header = false;
            continue;
        }
        if (mem.startsWith(u8, raw, "<<<<<<< ")) {
            diagnostic(.red, "{s}:{d}: unresolved merge, possible duplicate ID {s}", .{ path, line_no, id });
            return error.Ambiguous;
        }
        if (title == null) {
            if (mem.startsWith(u8, line, "# ")) {
                title = mem.trimStart(u8, line[2..], " \t");
                header_line = line_no;
            }
            continue;
        }
        const colon = if (header) mem.findScalar(u8, line, ':') else null;
        if (colon == null or !mem.startsWith(u8, line, "- ")) {
            header = false;
            const rest = mem.trimStart(u8, line, "#");
            const level = line.len - rest.len;
            if (level == 0 or level > 6 or !mem.startsWith(u8, rest, " ")) continue;
            current.text = text[content_start..offset];
            try sections.append(arena, current);
            current = .{
                .heading = mem.trimStart(u8, rest, " \t"),
                .level = level,
                .start = offset,
            };
            content_start = lines.index orelse text.len;
            continue;
        }
        const name = mem.trim(u8, line[2..colon.?], " \t");
        const key = if (mem.eql(u8, name, "REQUIRES")) "DEPENDS-ON" else name;
        const end = if (mem.eql(u8, key, "DATA") or mem.eql(u8, key, "ACTION")) line.len else mem.findPos(u8, line, colon.? + 1, "<!--") orelse line.len;
        if (end < line.len and mem.findPos(u8, line, end + 4, "-->") == null) comment = true;
        const value = mem.trim(u8, line[colon.? + 1 .. end], " \t");
        const span = if (end == line.len and line.len == original.len)
            text[offset .. lines.index orelse text.len]
        else
            mem.trimEnd(u8, line[0..end], " \t");
        try properties.append(arena, .{ .key = key, .value = value, .span = span });
        if (mem.eql(u8, key, "WHEN") or mem.eql(u8, key, "VALUE") or mem.eql(u8, key, "METRIC") or mem.eql(u8, key, "UNIT"))
            return invalid(path, line_no, "use CONTEXT for conditions and DATA for structured values");
        if (mem.eql(u8, key, "ACTION")) {
            const action = if (known.get(value)) |saved| saved.* else Timeline.Action.parse(arena, value) catch return invalid(path, line_no, "invalid timeline action");
            if ((try action_ids.getOrPut(arena, action.id)).found_existing) return invalid(path, line_no, "duplicate action ID");
            try actions.append(arena, action);
        } else if (fields.property(arena, key, value) catch |err| switch (err) {
            error.InvalidInput => return invalid(path, line_no, "invalid or duplicate memory property"),
            else => return err,
        }) {} else if (mem.eql(u8, key, "SLUG")) {
            if (slug != null) return invalid(path, line_no, "duplicate SLUG");
            if (!validSlug(value)) return invalid(path, line_no, "invalid SLUG. Use lowercase letters, digits and internal hyphens. IDs are reserved.");
            slug = value;
            slug_line = line_no;
        } else if (mem.eql(u8, key, "TYPE")) {
            if (kind != null) return invalid(path, line_no, "duplicate TYPE");
            kind = std.meta.stringToEnum(Kind, value) orelse return invalid(path, line_no, "invalid TYPE");
            type_line = line_no;
        } else if (mem.eql(u8, key, "STATUS")) {
            if (status != null) return invalid(path, line_no, "duplicate STATUS");
            if (value.len == 0) return invalid(path, line_no, "empty STATUS");
            status = value;
            status_line = line_no;
        } else if (mem.eql(u8, key, "CREATED")) {
            if (created != null) return invalid(path, line_no, "duplicate CREATED");
            if (!validTimestamp(value)) return invalid(path, line_no, "invalid CREATED. Use YYYY-MM-DDTHH:MM:SS.sssZ");
            created = value;
        } else if (mem.eql(u8, key, "UPDATED")) {
            if (updated != null) return invalid(path, line_no, "duplicate UPDATED");
            if (!validTimestamp(value)) return invalid(path, line_no, "invalid UPDATED. Use YYYY-MM-DDTHH:MM:SS.sssZ");
            updated = value;
            updated_key = @intFromPtr(key.ptr) - @intFromPtr(text.ptr);
        } else if (mem.eql(u8, key, "VERIFIED")) {
            if (value.len != 0) verified = value;
        } else if (mem.eql(u8, key, "SUGGESTION")) {
            if (suggestion != null or !Project.isSuggestionId(value)) return invalid(path, line_no, "invalid SUGGESTION");
            suggestion = value;
        } else if (mem.eql(u8, key, "FILES") or mem.eql(u8, key, "TAGS")) {
            const list = if (mem.eql(u8, key, "FILES")) &files else &tags;
            var items = mem.splitScalar(u8, value, ',');
            while (items.next()) |item| {
                const trimmed = mem.trim(u8, item, " \t");
                if (trimmed.len != 0) try list.append(arena, trimmed);
            }
        } else if (std.meta.stringToEnum(LinkField, key)) |relation| {
            if (relation == .ORIGIN) {
                if (saw_origin) return invalid(path, line_no, "duplicate ORIGIN");
                if (Project.qualified(value) == null) return invalid(path, line_no, "ORIGIN requires one qualified record ID");
                saw_origin = true;
            }
            var targets = mem.tokenizeAny(u8, value, ", \t");
            while (targets.next()) |target| {
                const link = Link.parse(relation, target, line_no) catch return invalid(path, line_no, "invalid link property or pinned revision");
                try links.append(arena, link);
            }
        } else if (!UnknownField.isSystem(key)) try unknown.append(arena, .{ .key = key, .value = value, .line = line_no });
        saw_property = true;
        header_line = line_no;
        content_start = lines.index orelse text.len;
    }
    current.text = text[content_start..];
    try sections.append(arena, current);
    if (title == null) return invalid(path, 1, "missing title");
    if (kind == null) return invalid(path, header_line, "missing TYPE");
    if (kind == .task and state == .recorded) {
        const value = status orelse return invalid(path, header_line, "missing STATUS");
        if (!mem.eql(u8, value, "OPEN") and !mem.eql(u8, value, "CLOSED"))
            return invalid(path, status_line, "invalid STATUS");
    }

    const content = fields.content(sections.items) catch return invalid(path, type_line, "A run requires a producer and run ID. An event requires a run.");
    const creation = created orelse if (state == .suggested) "" else return invalid(path, header_line, "missing CREATED");
    const last_change = updated orelse creation;
    if (mem.lessThan(u8, last_change, creation))
        return invalid(path, mem.countScalar(u8, text[0..updated_key], '\n') + 1, "UPDATED cannot precede CREATED");
    return .{
        .content = content,
        .actions = actions.items,
        .subject = fields.subject,
        .conditions = fields.conditions.items,
        .summary = .{
            .id = id,
            .path = path,
            .revision = known_revision orelse try revision(arena, text),
            .created = creation,
            .updated = last_change,
            .title = title.?,
            .type = kind.?,
            .state = state,
            .status = status,
            .slug = slug,
        },
        .text = text,
        .updated_key = updated_key,
        .verified = verified,
        .properties = properties.items,
        .slug_line = slug_line,
        .status_line = status_line,
        .suggestion = suggestion,
        .files = files.items,
        .tags = tags.items,
        .sections = sections.items,
        .unclosed_block = fence.len != 0 or comment,
        .links = links.items,
        .unknown = unknown.items,
    };
}

fn fenceLine(fence: *Str, line: Str) bool {
    if (fence.len != 0) {
        if (mem.startsWith(u8, line, fence.*) and mem.trim(u8, line, fence.*[0..1]).len == 0) fence.* = "";
        return true;
    }
    if (!mem.startsWith(u8, line, "```") and !mem.startsWith(u8, line, "~~~")) return false;
    const len = line.len - mem.trimStart(u8, line, line[0..1]).len;
    if (line[0] == '`' and mem.findScalar(u8, line[len..], '`') != null) return false;
    fence.* = line[0..len];
    return true;
}

pub const Domain = struct {
    kind: Kind,
    subject: ?Str,
    conditions: []const model.Condition,

    pub fn copy(self: Domain, arena: mem.Allocator) !Domain {
        const conditions = try arena.dupe(model.Condition, self.conditions);
        for (conditions) |*c| {
            c.name = try arena.dupe(u8, c.name);
            c.value = try arena.dupe(u8, c.value);
        }
        return .{ .kind = self.kind, .subject = if (self.subject) |path| try arena.dupe(u8, path) else null, .conditions = conditions };
    }

    pub fn same(self: Domain, other: Domain) bool {
        return mem.eql(u8, self.subject orelse "", other.subject orelse "") and self.conditions.len == other.conditions.len and model.compare(self.conditions, other.conditions) == .matches;
    }

    pub fn overrides(self: Domain, target: Domain) bool {
        const subject = self.subject orelse return false;
        return self.kind == .rule and target.kind == .rule and mem.eql(u8, subject, target.subject orelse "") and
            self.conditions.len > target.conditions.len and model.compare(target.conditions, self.conditions) == .matches;
    }

    pub fn exceptionIssue(self: Domain, data: model.Data, target: Domain, base: model.Data, arena: mem.Allocator) !?Str {
        if (!self.overrides(target)) return null;
        const difference = try data.difference(base, arena) orelse return null;
        return switch (difference) {
            .missing => |name| try arena.print("The exception's data needs '{s}', which the rule it extends sets", .{name}),
            .added => |name| try arena.print("The exception's data adds '{s}', which the rule it extends does not set", .{name}),
            .type => |t| try arena.print("The exception sets '{s}' to {s}, but the rule it extends uses {s}", .{ t.name, t.received, t.expected }),
        };
    }

    pub fn issue(self: Domain, link: Link, target: Domain) ?Str {
        const relation = link.kind;
        if (relation.typeIssue(self.kind, target.kind)) |reason| return reason;
        if (relation.typed()) |kind| if (kind.propertyIssue(link.properties)) |reason| return reason;
        if (link.properties.supersedes and !self.same(target)) return "The supersedes property requires the same subject and conditions";
        return null;
    }
};

pub fn domain(record: *const Record) Domain {
    return .{ .kind = record.summary.type, .subject = record.subject, .conditions = record.conditions };
}

pub fn taskHasStatus(record: Record, status: Str) bool {
    return record.summary.state == .recorded and record.summary.type == .task and mem.eql(u8, record.summary.status.?, status);
}

pub fn invalidTaskStatus(record: Record) bool {
    const status = record.summary.status orelse return false;
    return record.summary.type != .task and (mem.eql(u8, status, "OPEN") or mem.eql(u8, status, "CLOSED"));
}

fn sectionEnd(record: *const Record, i: usize) usize {
    for (record.sections[i + 1 ..]) |later| {
        if (later.level <= record.sections[i].level) return later.start;
    }
    return record.text.len;
}

pub fn sectionBody(record: *const Record, i: usize) Str {
    const start = record.positionOf(record.sections[i].text);
    return mem.trim(u8, record.text[start..record.sectionEnd(i)], " \n\t\r");
}

pub fn validRevision(value: Str) bool {
    return value.len == 64 and mem.findNone(u8, value, "0123456789abcdef") == null;
}

pub fn revision(arena: mem.Allocator, text: Str) !Str {
    var hash: [32]u8 = undefined;
    std.crypto.hash.Blake3.hash(text, &hash, .{});
    return arena.dupe(u8, &std.fmt.bytesToHex(hash, .lower));
}

pub const SectionText = struct { section: Str, text: Str };

pub const Edit = union(enum) {
    rewrite: Str,
    title: Str,
    field: struct { key: Str, value: ?Str, action: Action = .set },
    append: SectionText,
    new_section: SectionText,
    replace: struct { section: Str, text: ?Str },

    pub const Action = enum { set, add, remove };
};

fn positionOf(record: Record, value: Str) usize {
    return @intFromPtr(value.ptr) - @intFromPtr(record.text.ptr);
}

pub fn dedupHash(text: Str, body: usize) u64 {
    var lines = mem.splitScalar(u8, text[0..body], '\n');
    var hash = std.hash.Wyhash.init(0);
    while (lines.next()) |line| {
        if (mem.startsWith(u8, line, "- CREATED:") or mem.startsWith(u8, line, "- UPDATED:") or mem.startsWith(u8, line, "- ACTION:") or mem.startsWith(u8, line, "- ORIGIN:")) continue;
        hash.update(line);
        hash.update("\n");
    }
    hash.update(text[body..]);
    return hash.final();
}

pub fn dedupKey(record: *const Record) u64 {
    return dedupHash(record.text, record.positionOf(record.sections[0].text));
}

pub fn splice(record: Record, arena: mem.Allocator, old: Str, new: Str) !Str {
    const start = record.positionOf(old);
    return mem.concat(arena, u8, &.{ record.text[0..start], new, record.text[start + old.len ..] });
}

fn changeField(record: Record, arena: mem.Allocator, field: @FieldType(Edit, "field")) !Str {
    const key = field.key;
    if (mem.eql(u8, key, "STATUS") and record.summary.type != .task) {
        diagnostic(.red, "Only tasks can be opened or closed.", .{});
        return error.InvalidInput;
    }
    const separators: Str = if (mem.eql(u8, key, "TAGS") or mem.eql(u8, key, "FILES")) "," else ", \t";
    var result = std.Io.Writer.Allocating.init(arena);
    var cursor: usize = 0;
    for (record.properties) |prop| {
        if (!mem.eql(u8, prop.key, key)) continue;
        var replacement = field.value;
        if (mem.eql(u8, key, "CONTEXT")) {
            const name = mem.sliceTo(field.value.?, '=');
            if (!mem.eql(u8, mem.sliceTo(prop.value, '='), name)) continue;
            if (field.action == .remove) replacement = null;
        } else if (field.action != .set) {
            var matched = false;
            var values: std.ArrayList(Str) = .empty;
            var parts = mem.tokenizeAny(u8, prop.value, separators);
            while (parts.next()) |part| {
                const item = mem.trim(u8, part, " \t");
                if (mem.eql(u8, item, field.value.?)) {
                    if (field.action == .add) return record.text;
                    matched = true;
                } else try values.append(arena, item);
            }
            if (!matched) continue;
            replacement = if (values.items.len == 0) null else try mem.join(arena, ", ", values.items);
        }
        const old = if (replacement != null) prop.value else prop.span;
        const start = record.positionOf(old);
        try result.writer.writeAll(record.text[cursor..start]);
        if (replacement) |value| try result.writer.writeAll(value);
        cursor = start + old.len;
    }
    if (cursor == 0) {
        if (field.action == .remove or field.value == null) return record.text;
        const nl: Str = if (mem.find(u8, record.text, "\r\n") != null) "\r\n" else "\n";
        const last = record.properties[record.properties.len - 1].span;
        const end = record.positionOf(record.sections[0].text);
        const tail = record.text[record.positionOf(last) + last.len .. end];
        const at = if (mem.startsWith(u8, mem.trimStart(u8, tail, " \t"), "<!--")) record.positionOf(last) else end;
        try result.writer.writeAll(record.text[0..at]);
        if (at > 0 and record.text[at - 1] != '\n') try result.writer.writeAll(nl);
        try result.writer.print("- {s}: {s}{s}", .{ key, field.value.?, nl });
        cursor = at;
    }
    try result.writer.writeAll(record.text[cursor..]);
    return result.written();
}

pub fn checkNewSection(record: Record) !void {
    if (record.unclosed_block) {
        diagnostic(.red, "Close the code fence or HTML comment in {s} before adding a section.", .{record.summary.path});
        return error.InvalidRecord;
    }
}

fn changeSection(record: Record, arena: mem.Allocator, heading: Str, body: ?Str, mode: enum { append, replace, create }) !Str {
    const text = record.text;
    const newline: Str = if (mem.find(u8, text, "\r\n") != null) "\r\n" else "\n";
    var end = text.len;
    var start = end;
    var i = if (mode == .create) 0 else record.sections.len - 1;
    while (i > 0) : (i -= 1) {
        const section = record.sections[i];
        if (!std.ascii.eqlIgnoreCase(section.heading, heading)) continue;
        end = record.sectionEnd(i);
        if (body == null) return record.splice(arena, text[section.start..end], "");
        start = if (mode == .append) end else record.positionOf(section.text);
        break;
    }
    var content = mem.trimEnd(u8, body orelse return text, "\r\n");
    if (i == 0) try record.checkNewSection();
    content = try mem.replaceOwned(u8, arena, content, "\r\n", "\n");
    if (newline.len == 2) content = try mem.replaceOwned(u8, arena, content, "\n", "\r\n");
    const header = if (i > 0) "" else try mem.concat(arena, u8, &.{ "## ", heading, newline, newline });
    const prefix = mem.trimEnd(u8, text[0..start], "\r\n");
    const suffix = if (end < text.len) try mem.concat(arena, u8, &.{ newline, newline, text[end..] }) else newline;
    return mem.concat(arena, u8, &.{ prefix, newline, newline, header, content, suffix });
}

pub fn edited(record: Record, arena: mem.Allocator, edit: Edit) !Str {
    return switch (edit) {
        .rewrite => |updated| updated,
        .title => |value| record.splice(arena, record.summary.title, value),
        .field => |field| record.changeField(arena, field),
        .replace => |change| record.changeSection(arena, change.section, change.text, .replace),
        .append => |change| record.changeSection(arena, change.section, change.text, .append),
        .new_section => |change| record.changeSection(arena, change.section, change.text, .create),
    };
}

fn invalid(path: Str, line: usize, reason: Str) error{InvalidRecord} {
    diagnostic(.red, "{s}:{d}: {s}", .{ path, line, reason });
    return error.InvalidRecord;
}

test "parse keeps preamble bullets, multi-line header comments, inline backticks and strict status" {
    const testing = std.testing;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    const doc =
        "# Title\n\n" ++
        "- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n" ++
        "- STATUS: OPEN <!-- multi\n" ++
        "line -->\n" ++
        "- VERIFIED:   \n" ++
        "- FILES: a.zig\n" ++
        "- FILES: b.zig, c.zig\n\n" ++
        "- Symptom: crash\n" ++
        "- FILES: body.zig\n\n" ++
        "## Findings\n\n" ++
        "```foo``` is inline.\n\n" ++
        "## Next step\n\n" ++
        "Ship it.\n";
    const rec = try parse(alloc, "aaaaaaaaaaaa", doc, null);
    try testing.expect(rec.verified == null);
    try testing.expectEqual(@as(usize, 3), rec.files.len);
    try testing.expectEqualStrings("a.zig", rec.files[0]);
    try testing.expectEqualStrings("c.zig", rec.files[2]);
    try testing.expect(mem.find(u8, rec.sections[0].text, "- Symptom: crash") != null);
    try testing.expectEqual(@as(usize, 3), rec.sections.len);
    try testing.expectEqualStrings("Next step", rec.sections[2].heading);

    const prefix = mem.cut(u8, doc, "- VERIFIED:").?[0];
    const legacy = try parse(alloc, rec.summary.id, prefix, null);
    const stamp = "2026-12-02T00:00:00.000Z";
    const stamped = try legacy.edited(alloc, .{ .field = .{ .key = "UPDATED", .value = stamp } });
    try testing.expectEqualStrings(stamp, (try parse(alloc, rec.summary.id, stamped, null)).summary.updated);

    try testing.expectError(error.InvalidRecord, parse(alloc, "aaaaaaaaaaaa", "# T\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: open\n", null));
    try testing.expectError(error.InvalidRecord, parse(alloc, "aaaaaaaaaaaa", "# T\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n\x00", null));

    const crlf = try parse(alloc, "aaaaaaaaaaaa", "# T\r\n\r\n- TYPE: task\r\n- CREATED: 2026-12-01T00:00:00.000Z\r\n- STATUS: OPEN\r\n\r\n## Findings\r\n\r\nOne.\r\n", null);
    const updated = try crlf.edited(alloc, .{ .append = .{ .section = "findings", .text = "Two.\n\nThree.\n" } });
    try testing.expectEqualStrings("# T\r\n\r\n- TYPE: task\r\n- CREATED: 2026-12-01T00:00:00.000Z\r\n- STATUS: OPEN\r\n\r\n## Findings\r\n\r\nOne.\r\n\r\nTwo.\r\n\r\nThree.\r\n", updated);

    const lf = try parse(alloc, "aaaaaaaaaaaa", "# T\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n\n## Findings\n\nOne.\n", null);
    const lf_updated = try lf.edited(alloc, .{ .append = .{ .section = "findings", .text = "Two.\r\nThree.\r\n" } });
    try testing.expectEqualStrings("# T\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n\n## Findings\n\nOne.\n\nTwo.\nThree.\n", lf_updated);
}

test "section and property edits preserve surrounding Markdown and CRLF" {
    const testing = std.testing;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    const header = "# T\r\n\r\n- TYPE: task\r\n- CREATED: 2026-12-01T00:00:00.000Z\r\n- STATUS: OPEN <!-- reviewed -->\r\n- TAGS: one, two\r\n- CUSTOM: keep\r\n\r\n";
    const first = "## Findings\r\n\r\nFirst.\r\n\r\n## Findings\r\n\r\n";
    const last = "## Next step\r\n\r\nShip.\r\n";
    const record = try parse(alloc, "aaaaaaaaaaaa", header ++ first ++ "Old.\r\n\r\n### Details\r\n\r\nOld too.\r\n\r\n" ++ last, null);
    const replaced = try record.edited(alloc, .{ .replace = .{ .section = "findings", .text = "One.\n\nTwo.\n" } });
    try testing.expectEqualStrings(header ++ first ++ "One.\r\n\r\nTwo.\r\n\r\n" ++ last, replaced);
    const modified = try parse(alloc, record.summary.id, replaced, null);
    const without = try modified.edited(alloc, .{ .field = .{ .key = "TAGS", .value = "one", .action = .remove } });
    try testing.expectEqualStrings("# T\r\n\r\n- TYPE: task\r\n- CREATED: 2026-12-01T00:00:00.000Z\r\n- STATUS: OPEN <!-- reviewed -->\r\n- TAGS: two\r\n- CUSTOM: keep\r\n\r\n" ++ first ++ "One.\r\n\r\nTwo.\r\n\r\n" ++ last, without);
}

test "record timestamps require UTC milliseconds and updates cannot precede creation" {
    const testing = std.testing;
    try testing.expect(validTimestamp("2024-02-29T23:59:59.999Z"));
    for ([_]Str{
        "2025-02-29T00:00:00.000Z",
        "2024-02-29T24:00:00.000Z",
        "2024-02-29T00:60:00.000Z",
        "2024-02-29T00:00:60.000Z",
        "2024-02-29T00:00:00.00Z",
        "2024-02-29T00:00:00.000+01:00",
    }) |value| try testing.expect(!validTimestamp(value));
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const header = "# Title\n\n- TYPE: fact\n";
    const field = "- CREATED: 2026-12-01T00:00:00.000Z\n";
    try testing.expectError(error.InvalidRecord, parse(arena.allocator(), "aaaaaaaaaaaa", header, null));
    try testing.expectError(error.InvalidRecord, parse(arena.allocator(), "aaaaaaaaaaaa", header ++ field ++ field, null));
    const later = "- UPDATED: 2026-12-01T00:00:00.001Z\n";
    const legacy = try parse(arena.allocator(), "aaaaaaaaaaaa", header ++ field, null);
    try testing.expectEqualStrings(legacy.summary.created, legacy.summary.updated);
    const changed = try parse(arena.allocator(), "aaaaaaaaaaaa", header ++ later ++ field, null);
    try testing.expectEqualStrings("2026-12-01T00:00:00.001Z", changed.summary.updated);
    try testing.expectError(error.InvalidRecord, parse(arena.allocator(), "aaaaaaaaaaaa", header ++ field ++ later ++ later, null));
    try testing.expectError(error.InvalidRecord, parse(arena.allocator(), "aaaaaaaaaaaa", header ++ field ++ "- UPDATED: today\n", null));
    try testing.expectError(error.InvalidRecord, parse(arena.allocator(), "aaaaaaaaaaaa", header ++ field ++ "- UPDATED: 2026-11-30T00:00:00.000Z\n", null));
}

const Record = @This();
const std = @import("std");
const Project = @import("Project.zig");
const mem = std.mem;
const Str = []const u8;

pub const Kind = enum { task, note, decision };

pub fn isUnapproved(status: ?Str) bool {
    const value = status orelse return false;
    for ([_]Str{
        "DRAFT",      "PROPOSED",     "PENDING",  "IN REVIEW", "PENDING APPROVAL",
        "UNAPPROVED", "NOT APPROVED", "DEFERRED", "REJECTED",  "WITHDRAWN",
    }) |label| if (std.ascii.eqlIgnoreCase(value, label)) return true;
    return false;
}

pub const Summary = struct {
    id: Str,
    path: Str,
    revision: Str,
    title: Str,
    type: Kind,
    status: ?Str,
    slug: ?Str = null,
};

pub const Section = struct {
    heading: Str,
    level: usize,
    start: usize,
    text: Str = "",

    pub fn baseHeading(section: Section) Str {
        return section.heading[0 .. mem.find(u8, section.heading, " (") orelse section.heading.len];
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

pub const Link = struct {
    kind: enum { @"DEPENDS-ON", SOURCE, SUPERSEDES, ORIGIN },
    target: Str,
    line: usize,
};

pub fn validSlug(name: Str) bool {
    return name.len != 0 and name[0] != '-' and name[name.len - 1] != '-' and
        mem.findNone(u8, name, "abcdefghijklmnopqrstuvwxyz0123456789-") == null and
        !Project.isId(name) and !Project.isProjectId(name);
}

summary: Summary,
slug_line: usize = 1,
text: Str,
files: []const Str,
tags: []const Str,
verified: ?Str,
suggestion: ?Str = null,
sections: []const Section,
links: []const Link,

pub fn render(arena: mem.Allocator, title: Str, kind: Kind, properties: Str) !Str {
    const status: Str = if (kind == .task) "- STATUS: OPEN\n" else "";
    return arena.print("# {s}\n\n- TYPE: {t}\n{s}{s}", .{ title, kind, status, properties });
}

pub fn parse(arena: mem.Allocator, id: Str, text: Str, known_revision: ?Str) !Record {
    const path = try mem.concat(arena, u8, &.{ ".lorebin/records/", id, "/RECORD.md" });
    if (mem.findScalar(u8, text, 0) != null) return invalid(path, 1, "NUL byte in record");
    var title: ?Str = null;
    var kind: ?Kind = null;
    var status: ?Str = null;
    var status_line: usize = 1;
    var files: std.ArrayList(Str) = .empty;
    var tags: std.ArrayList(Str) = .empty;
    var slug: ?Str = null;
    var slug_line: usize = 1;
    var verified: ?Str = null;
    var suggestion: ?Str = null;
    var sections: std.ArrayList(Section) = .empty;
    var current: Section = .{ .heading = "", .level = 0, .start = 0 };
    var content_start: usize = 0;
    var links: std.ArrayList(Link) = .empty;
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
        var line = mem.trim(u8, raw, " \t\r");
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
            std.debug.print("{s}:{d}: unresolved merge, possible duplicate ID {s}\n", .{ path, line_no, id });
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
        const key = mem.trim(u8, line[2..colon.?], " \t");
        const end = mem.findPos(u8, line, colon.? + 1, "<!--") orelse line.len;
        if (end < line.len and mem.findPos(u8, line, end + 4, "-->") == null) comment = true;
        const value = mem.trim(u8, line[colon.? + 1 .. end], " \t");
        if (mem.eql(u8, key, "SLUG")) {
            if (slug != null) return invalid(path, line_no, "duplicate SLUG");
            if (!validSlug(value)) return invalid(path, line_no, "invalid SLUG. Use lowercase letters, digits and internal hyphens. IDs are reserved.");
            slug = value;
            slug_line = line_no;
        } else if (mem.eql(u8, key, "TYPE")) {
            if (kind != null) return invalid(path, line_no, "duplicate TYPE");
            kind = std.meta.stringToEnum(Kind, value) orelse return invalid(path, line_no, "invalid TYPE");
        } else if (mem.eql(u8, key, "STATUS")) {
            if (status != null) return invalid(path, line_no, "duplicate STATUS");
            if (value.len == 0) return invalid(path, line_no, "empty STATUS");
            status = value;
            status_line = line_no;
        } else if (mem.eql(u8, key, "VERIFIED")) {
            if (value.len != 0) verified = value;
        } else if (mem.eql(u8, key, "SUGGESTION")) {
            if (suggestion != null or !Project.isId(value)) return invalid(path, line_no, "invalid SUGGESTION");
            suggestion = value;
        } else if (mem.eql(u8, key, "FILES") or mem.eql(u8, key, "TAGS")) {
            const list = if (mem.eql(u8, key, "FILES")) &files else &tags;
            var items = mem.splitScalar(u8, value, ',');
            while (items.next()) |item| {
                const trimmed = mem.trim(u8, item, " \t");
                if (trimmed.len != 0) try list.append(arena, trimmed);
            }
        } else if (std.meta.stringToEnum(@FieldType(Link, "kind"), key)) |relation| {
            if (relation == .ORIGIN) {
                if (saw_origin) return invalid(path, line_no, "duplicate ORIGIN");
                if (Project.qualified(value) == null) return invalid(path, line_no, "ORIGIN requires one qualified record ID");
                saw_origin = true;
            }
            var targets = mem.tokenizeAny(u8, value, ", \t");
            while (targets.next()) |target| {
                try links.append(arena, .{ .kind = relation, .target = target, .line = line_no });
            }
        }
        saw_property = true;
        header_line = line_no;
        content_start = lines.index orelse text.len;
    }
    current.text = text[content_start..];
    try sections.append(arena, current);
    if (title == null) return invalid(path, 1, "missing title");
    if (kind == null) return invalid(path, header_line, "missing TYPE");
    if (kind == .task) {
        const value = status orelse return invalid(path, header_line, "missing STATUS");
        if (!mem.eql(u8, value, "OPEN") and !mem.eql(u8, value, "CLOSED"))
            return invalid(path, status_line, "invalid STATUS");
    }

    return .{
        .summary = .{
            .id = id,
            .path = path,
            .revision = known_revision orelse try revision(arena, text),
            .title = title.?,
            .type = kind.?,
            .status = status,
            .slug = slug,
        },
        .text = text,
        .verified = verified,
        .slug_line = slug_line,
        .suggestion = suggestion,
        .files = files.items,
        .tags = tags.items,
        .sections = sections.items,
        .links = links.items,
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

pub fn taskHasStatus(record: Record, status: Str) bool {
    return record.summary.type == .task and mem.eql(u8, record.summary.status.?, status);
}

pub fn sectionBody(record: *const Record, i: usize) Str {
    const section = record.sections[i];
    const start = @intFromPtr(section.text.ptr) - @intFromPtr(record.text.ptr);
    const end = for (record.sections[i + 1 ..]) |later| {
        if (later.level <= section.level) break later.start;
    } else record.text.len;
    return mem.trim(u8, record.text[start..end], " \n\t\r");
}

pub fn revision(arena: mem.Allocator, text: Str) !Str {
    var hash: [32]u8 = undefined;
    std.crypto.hash.Blake3.hash(text, &hash, .{});
    return arena.dupe(u8, &std.fmt.bytesToHex(hash, .lower));
}

pub const Edit = union(enum) {
    close,
    append: struct { section: Str, text: Str },
};

pub fn edited(record: Record, arena: mem.Allocator, edit: Edit) !Str {
    const text = record.text;
    switch (edit) {
        .close => {
            if (record.summary.type != .task) {
                std.debug.print("{s}: only tasks can be closed\n", .{record.summary.path});
                return error.InvalidRecord;
            }
            const status = record.summary.status.?;
            const start = @intFromPtr(status.ptr) - @intFromPtr(text.ptr);
            return mem.concat(arena, u8, &.{ text[0..start], "CLOSED", text[start + status.len ..] });
        },
        .append => |addition| {
            const newline: Str = if (mem.find(u8, text, "\r\n") != null) "\r\n" else "\n";
            var at = text.len;
            var level: ?usize = null;
            for (record.sections) |section| {
                if (std.ascii.eqlIgnoreCase(section.heading, addition.section)) {
                    level = section.level;
                    at = text.len;
                } else if (level != null and section.level <= level.? and at == text.len) {
                    at = section.start;
                }
            }
            const header = if (level == null) try mem.concat(arena, u8, &.{ "## ", addition.section, newline, newline }) else "";
            const prefix = mem.trimEnd(u8, text[0..at], "\r\n");
            var content = mem.trimEnd(u8, addition.text, "\r\n");
            if (content.len == 0) return error.InvalidInput;
            content = try mem.replaceOwned(u8, arena, content, "\r\n", "\n");
            if (newline.len == 2) content = try mem.replaceOwned(u8, arena, content, "\n", "\r\n");
            const tail = if (prefix.len == text.len) newline else text[prefix.len..];
            return mem.concat(arena, u8, &.{ prefix, newline, newline, header, content, tail });
        },
    }
}

fn invalid(path: Str, line: usize, reason: Str) error{InvalidRecord} {
    std.debug.print("{s}:{d}: {s}\n", .{ path, line, reason });
    return error.InvalidRecord;
}

test "parse keeps preamble bullets, multi-line header comments, inline backticks and strict status" {
    const testing = std.testing;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    const doc =
        "# Title\n\n" ++
        "- TYPE: task\n" ++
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
    const rec = try parse(alloc, "20261212-aaaaaaaaaa", doc, null);
    try testing.expect(rec.verified == null);
    try testing.expectEqual(@as(usize, 3), rec.files.len);
    try testing.expectEqualStrings("a.zig", rec.files[0]);
    try testing.expectEqualStrings("c.zig", rec.files[2]);
    try testing.expect(mem.find(u8, rec.sections[0].text, "- Symptom: crash") != null);
    try testing.expectEqual(@as(usize, 3), rec.sections.len);
    try testing.expectEqualStrings("Next step", rec.sections[2].heading);

    try testing.expectError(error.InvalidRecord, parse(alloc, "20261212-aaaaaaaaaa", "# T\n\n- TYPE: task\n- STATUS: open\n", null));
    try testing.expectError(error.InvalidRecord, parse(alloc, "20261212-aaaaaaaaaa", "# T\n\n- TYPE: task\n- STATUS: OPEN\n\x00", null));

    const crlf = try parse(alloc, "20261212-aaaaaaaaaa", "# T\r\n\r\n- TYPE: task\r\n- STATUS: OPEN\r\n\r\n## Findings\r\n\r\nOne.\r\n", null);
    const updated = try crlf.edited(alloc, .{ .append = .{ .section = "findings", .text = "Two.\n\nThree.\n" } });
    try testing.expectEqualStrings("# T\r\n\r\n- TYPE: task\r\n- STATUS: OPEN\r\n\r\n## Findings\r\n\r\nOne.\r\n\r\nTwo.\r\n\r\nThree.\r\n", updated);

    const lf = try parse(alloc, "20261212-aaaaaaaaaa", "# T\n\n- TYPE: task\n- STATUS: OPEN\n\n## Findings\n\nOne.\n", null);
    const lf_updated = try lf.edited(alloc, .{ .append = .{ .section = "findings", .text = "Two.\r\nThree.\r\n" } });
    try testing.expectEqualStrings("# T\n\n- TYPE: task\n- STATUS: OPEN\n\n## Findings\n\nOne.\n\nTwo.\nThree.\n", lf_updated);
}

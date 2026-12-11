//! A record borrows its title and properties from the original Markdown.
const Record = @This();
const std = @import("std");
const mem = std.mem;
const Str = []const u8;

/// The three kinds of records supported by the CLI.
pub const Kind = enum { task, note, decision };

/// Identifies the file and revision behind a result.
pub const Summary = struct {
    id: Str,
    path: Str,
    revision: Str,
    title: Str,
    type: Kind,
    status: ?Str,
};

const Property = struct { key: Str, value: Str, line: usize };

/// A durable reference to another record, with its source line for diagnostics.
pub const Link = struct {
    kind: enum { @"DEPENDS-ON", SOURCE, SUPERSEDES },
    target: Str,
    line: usize,
};

summary: Summary,
text: Str,
properties: []const Property,
links: []const Link,
body_start: usize,

/// Reports malformed headers at the offending line. All slices live in the command arena.
pub fn parse(arena: mem.Allocator, id: Str, text: Str) !Record {
    const path = try std.fmt.allocPrint(arena, ".lorebin/records/{s}/RECORD.md", .{id});
    var title: ?Str = null;
    var kind: ?Kind = null;
    var status: ?Str = null;
    var properties: std.ArrayList(Property) = .empty;
    var links: std.ArrayList(Link) = .empty;
    var lines = mem.splitScalar(u8, text, '\n');
    var line_no: usize = 0;
    var comment = false;
    var body_start: usize = 0;
    while (lines.next()) |raw| {
        line_no += 1;
        const line = mem.trim(u8, raw, " \t\r");
        if (comment or mem.startsWith(u8, line, "<!--")) {
            comment = mem.find(u8, line, "-->") == null;
            continue;
        }
        if (line.len == 0) continue;
        if (title == null) {
            if (!mem.startsWith(u8, line, "# ")) continue;
            title = mem.trimStart(u8, line[2..], " \t");
            continue;
        }
        if (!mem.startsWith(u8, line, "- ")) break;
        const colon = mem.findScalar(u8, line, ':') orelse break;
        const key = mem.trim(u8, line[2..colon], " \t");
        const end = mem.findPos(u8, line, colon + 1, "<!--") orelse line.len;
        const value = mem.trim(u8, line[colon + 1 .. end], " \t");
        if (mem.eql(u8, key, "TYPE")) {
            if (kind != null) return invalid(path, line_no, "duplicate TYPE");
            kind = std.meta.stringToEnum(Kind, value) orelse return invalid(path, line_no, "invalid TYPE");
        } else if (mem.eql(u8, key, "STATUS")) {
            if (status != null) return invalid(path, line_no, "duplicate STATUS");
            if (value.len == 0) return invalid(path, line_no, "empty STATUS");
            status = value;
        } else if (std.meta.stringToEnum(@FieldType(Link, "kind"), key)) |relation| {
            var targets = mem.tokenizeAny(u8, value, ", \t");
            while (targets.next()) |target| {
                try links.append(arena, .{ .kind = relation, .target = target, .line = line_no });
            }
        }
        try properties.append(arena, .{ .key = key, .value = value, .line = line_no });
        body_start = lines.index orelse text.len;
    }
    if (title == null) return invalid(path, 1, "missing title");
    if (kind == null) return invalid(path, line_no, "missing TYPE");
    if (kind == .task and status == null) return invalid(path, line_no, "missing STATUS");

    return .{
        .summary = .{
            .id = id,
            .path = path,
            .revision = try revision(arena, text),
            .title = title.?,
            .type = kind.?,
            .status = status,
        },
        .text = text,
        .properties = properties.items,
        .links = links.items,
        .body_start = body_start,
    };
}

/// Hashes the exact bytes read from a record or source file.
pub fn revision(arena: mem.Allocator, text: Str) !Str {
    var hash: [32]u8 = undefined;
    std.crypto.hash.Blake3.hash(text, &hash, .{});
    return arena.dupe(u8, &std.fmt.bytesToHex(hash, .lower));
}

/// Returns the first property with the given name, or null when absent.
pub fn property(record: Record, key: Str) ?Str {
    for (record.properties) |prop| {
        if (mem.eql(u8, prop.key, key)) return prop.value;
    }
    return null;
}

/// A heading and the original bytes up to the next heading. The preamble has level zero.
pub const Section = struct { heading: Str, level: usize, start: usize, text: Str };

/// Splits the body at Markdown headings outside fenced code blocks and comments.
pub fn sections(record: Record, arena: mem.Allocator) ![]const Section {
    var list: std.ArrayList(Section) = .empty;
    const body = record.text[record.body_start..];
    var current: Section = .{ .heading = "", .level = 0, .start = record.body_start, .text = body };
    var lines = mem.splitScalar(u8, body, '\n');
    var fence: Str = "";
    var comment = false;
    while (lines.next()) |raw| {
        const line = mem.trim(u8, raw, " \t\r");
        if (fence.len != 0) {
            if (mem.startsWith(u8, line, fence) and mem.trim(u8, line, fence[0..1]).len == 0) fence = "";
            continue;
        }
        if (comment or mem.startsWith(u8, line, "<!--")) {
            comment = mem.find(u8, line, "-->") == null;
            continue;
        }
        if (mem.startsWith(u8, line, "```") or mem.startsWith(u8, line, "~~~")) {
            fence = line[0 .. line.len - mem.trimStart(u8, line, line[0..1]).len];
            continue;
        }
        const rest = mem.trimStart(u8, line, "#");
        const level = line.len - rest.len;
        if (level == 0 or level > 6 or !mem.startsWith(u8, rest, " ")) continue;
        const start = @intFromPtr(raw.ptr) - @intFromPtr(record.text.ptr);
        current.text = current.text[0 .. @intFromPtr(raw.ptr) - @intFromPtr(current.text.ptr)];
        try list.append(arena, current);
        current = .{
            .heading = mem.trimStart(u8, rest, " \t"),
            .level = level,
            .start = start,
            .text = body[lines.index orelse body.len ..],
        };
    }
    try list.append(arena, current);
    return list.items;
}

/// A targeted change to a task status or a named section.
pub const Edit = union(enum) {
    close,
    append: struct { section: Str, text: Str },
};

/// Splices the edit into the original bytes, rejecting close on non-tasks.
pub fn edited(record: Record, arena: mem.Allocator, edit: Edit) !Str {
    const text = record.text;
    switch (edit) {
        .close => {
            if (record.summary.type != .task) return error.InvalidInput;
            const status = record.summary.status.?;
            const start = @intFromPtr(status.ptr) - @intFromPtr(text.ptr);
            return mem.concat(arena, u8, &.{ text[0..start], "CLOSED", text[start + status.len ..] });
        },
        .append => |addition| {
            const newline: Str = if (mem.find(u8, text, "\r\n") != null) "\r\n" else "\n";
            var at = text.len;
            var level: ?usize = null;
            for (try record.sections(arena)) |section| {
                if (mem.eql(u8, section.heading, addition.section)) {
                    level = section.level;
                    at = text.len;
                } else if (level != null and section.level <= level.? and at == text.len) {
                    at = section.start;
                }
            }
            const header = if (level == null) try mem.concat(arena, u8, &.{ "## ", addition.section, newline, newline }) else "";
            const prefix = mem.trimEnd(u8, text[0..at], "\r\n");
            const content = mem.trimEnd(u8, addition.text, "\r\n");
            if (content.len == 0) return error.InvalidInput;
            const tail = if (prefix.len == text.len) newline else text[prefix.len..];
            return mem.concat(arena, u8, &.{ prefix, newline, newline, header, content, tail });
        },
    }
}

fn invalid(path: Str, line: usize, reason: Str) error{InvalidRecord} {
    std.debug.print("{s}:{d}: {s}\n", .{ path, line, reason });
    return error.InvalidRecord;
}

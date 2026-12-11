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

summary: Summary,
text: Str,
properties: []const Property,

/// Reports malformed headers at the offending line. All slices live in the command arena.
pub fn parse(arena: mem.Allocator, id: Str, text: Str) !Record {
    const path = try std.fmt.allocPrint(arena, ".lorebin/records/{s}/RECORD.md", .{id});
    var title: ?Str = null;
    var kind: ?Kind = null;
    var status: ?Str = null;
    var properties: std.ArrayList(Property) = .empty;
    var lines = mem.splitScalar(u8, text, '\n');
    var line_no: usize = 0;
    var comment = false;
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
        }
        try properties.append(arena, .{ .key = key, .value = value, .line = line_no });
    }
    if (title == null) return invalid(path, 1, "missing title");
    if (kind == null) return invalid(path, line_no, "missing TYPE");
    if (kind == .task and status == null) return invalid(path, line_no, "missing STATUS");

    var hash: [32]u8 = undefined;
    std.crypto.hash.Blake3.hash(text, &hash, .{});
    return .{
        .summary = .{
            .id = id,
            .path = path,
            .revision = try arena.dupe(u8, &std.fmt.bytesToHex(hash, .lower)),
            .title = title.?,
            .type = kind.?,
            .status = status,
        },
        .text = text,
        .properties = properties.items,
    };
}

fn invalid(path: Str, line: usize, reason: Str) error{InvalidRecord} {
    std.debug.print("{s}:{d}: {s}\n", .{ path, line, reason });
    return error.InvalidRecord;
}

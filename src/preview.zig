const std = @import("std");
const mem = std.mem;
const ascii = std.ascii;
const Record = @import("Record.zig");
const ContextQuery = @import("ContextQuery.zig");
const Weight = ContextQuery.Weight;
const Str = []const u8;

const Span = extern struct {
    end: u32,
    tokens: u32 = 0,
    size: u32 = 0,
    weight: u16,
    always: u16 = 0,
};

pub fn layout(arena: mem.Allocator, record: Record) !?Str {
    var spans: std.ArrayList(Span) = .empty;
    const base = @intFromPtr(record.text.ptr);
    const title = record.summary.title;
    const start = @intFromPtr(title.ptr) - base;
    try spans.append(arena, .{ .end = @intCast(start), .weight = Weight.header });
    try spans.append(arena, .{ .end = @intCast(start + title.len), .weight = Weight.title });
    for (record.tags) |tag| {
        const offset = @intFromPtr(tag.ptr) - base;
        try spans.append(arena, .{ .end = @intCast(offset), .weight = Weight.header });
        try spans.append(arena, .{ .end = @intCast(offset + tag.len), .weight = Weight.tag });
    }
    for (record.sections) |section| {
        const body = @intFromPtr(section.text.ptr) - base;
        if (section.level != 0 and !mem.startsWith(u8, mem.trimStart(u8, record.text[section.start..body], " \t\r"), "#")) return null;
        const key = ContextQuery.keyHeading(section.heading);
        const weight: u16 = if (key) Weight.key else Weight.body;
        try spans.append(arena, .{
            .end = @intCast(body),
            .weight = if (section.level == 0) Weight.header else weight,
        });
        var paragraphs = section.paragraphs();
        while (paragraphs.next()) |text| {
            try spans.append(arena, .{
                .end = @intCast(@intFromPtr(text.ptr) - base + text.len),
                .size = @intCast(section.heading.len + text.len),
                .weight = weight,
                .always = @intFromBool(key or section.level == 0),
            });
        }
    }
    var previous: usize = 0;
    var tokens: u32 = 0;
    for (spans.items) |*span| {
        var inside = false;
        for (record.text[previous..span.end]) |c| {
            if (!ascii.isAscii(c)) return null;
            const word = ascii.isAlphanumeric(c);
            tokens += @intFromBool(word and !inside);
            inside = word;
        }
        span.tokens = tokens;
        previous = span.end;
    }
    return mem.sliceAsBytes(spans.items);
}

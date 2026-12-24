const std = @import("std");
const Str = []const u8;

pub const ContentRevision = Revision(.content);
pub const RecordRevision = Revision(.record);

fn Revision(comptime kind: enum { content, record }) type {
    return struct {
        const Self = @This();
        pub const scope = kind;

        bytes: Str,

        pub fn init(bytes: Str) Self {
            return .{ .bytes = bytes };
        }

        pub fn eql(rev: Self, other: Self) bool {
            return std.mem.eql(u8, rev.bytes, other.bytes);
        }

        pub fn jsonParse(arena: std.mem.Allocator, source: anytype, options: std.json.ParseOptions) !Self {
            return init(try std.json.innerParse(Str, arena, source, options));
        }

        pub fn jsonStringify(rev: Self, writer: *std.json.Stringify) !void {
            try writer.write(rev.bytes);
        }
    };
}

test "content and record revisions are distinct types on the same wire format" {
    const testing = std.testing;
    try testing.expect(ContentRevision != RecordRevision);
    inline for (.{ ContentRevision, RecordRevision }) |T| {
        const wire = try std.json.Stringify.valueAlloc(testing.allocator, T.init("abc"), .{});
        defer testing.allocator.free(wire);
        try testing.expectEqualStrings("\"abc\"", wire);
        const parsed = try std.json.parseFromSlice(T, testing.allocator, wire, .{});
        defer parsed.deinit();
        try testing.expect(T.init("abc").eql(parsed.value));
    }
}

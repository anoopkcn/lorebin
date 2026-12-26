const std = @import("std");
const mem = std.mem;
const Str = []const u8;

pub const StatementId = Revision(.statement);
pub const RecordRevision = Revision(.record);

fn Revision(comptime kind: enum { statement, record }) type {
    return struct {
        const Self = @This();
        pub const scope = kind;

        bytes: Str,

        pub fn init(bytes: Str) Self {
            return .{ .bytes = bytes };
        }

        pub fn eql(rev: Self, other: Self) bool {
            return mem.eql(u8, rev.bytes, other.bytes);
        }

        pub fn jsonParse(arena: mem.Allocator, source: anytype, options: std.json.ParseOptions) !Self {
            return init(try std.json.innerParse(Str, arena, source, options));
        }

        pub fn jsonStringify(rev: Self, writer: *std.json.Stringify) !void {
            try writer.write(rev.bytes);
        }
    };
}

pub const id_len = 12;
pub const project_id_len = "p-".len + 16;
pub const suggestion_id_len = "s-".len + id_len;
pub const claim_prefix = "c-";
pub const qualified_len = project_id_len + 1 + id_len;
pub const alphabet = "0123456789abcdefghjkmnpqrstvwxyz";

pub fn isProjectId(id: Str) bool {
    return id.len == project_id_len and mem.startsWith(u8, id, "p-") and validDigits(id[2..]);
}

pub fn isSuggestionId(id: Str) bool {
    return mem.startsWith(u8, id, "s-") and isId(id[2..]);
}

pub fn isClaimId(id: Str) bool {
    return isCurrentClaimId(id) or (mem.startsWith(u8, id, "a-") and isId(id[2..]));
}

pub fn isCurrentClaimId(id: Str) bool {
    return mem.startsWith(u8, id, claim_prefix) and isId(id[claim_prefix.len..]);
}

pub fn qualified(value: Str) ?struct { project: Str, id: Str } {
    if (value.len != qualified_len or value[project_id_len] != '/') return null;
    const project = value[0..project_id_len];
    const id = value[project_id_len + 1 ..];
    if (!isProjectId(project) or !isId(id)) return null;
    return .{ .project = project, .id = id };
}

pub fn validDigits(value: Str) bool {
    return mem.findNone(u8, value, alphabet) == null;
}

pub fn isId(name: Str) bool {
    return name.len == id_len and validDigits(name);
}

pub fn isIdPrefix(name: Str) bool {
    return name.len >= 4 and name.len < id_len and validDigits(name);
}

test "statement IDs and record revisions are distinct types on the same wire format" {
    const testing = std.testing;
    try testing.expect(StatementId != RecordRevision);
    inline for (.{ StatementId, RecordRevision }) |T| {
        const wire = try std.json.Stringify.valueAlloc(testing.allocator, T.init("abc"), .{});
        defer testing.allocator.free(wire);
        try testing.expectEqualStrings("\"abc\"", wire);
        const parsed = try std.json.parseFromSlice(T, testing.allocator, wire, .{});
        defer parsed.deinit();
        try testing.expect(T.init("abc").eql(parsed.value));
    }
}

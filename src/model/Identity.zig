const mem = @import("std").mem;
const Str = []const u8;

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

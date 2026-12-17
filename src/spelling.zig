const std = @import("std");
const mem = std.mem;
const ascii = std.ascii;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Query = @import("ContextQuery.zig");
const Str = []const u8;

pub const Correction = struct { from: Str, to: Str };

fn plain(word: Str) bool {
    if (word.len < 4 or word.len > 40 or Project.isId(word)) return false;
    for (word, 0..) |c, i| {
        if (!ascii.isAlphabetic(c) or (i != 0 and ascii.isUpper(c))) return false;
    }
    return true;
}

fn oneEdit(a: Str, b: Str) bool {
    if (a.len > b.len) return oneEdit(b, a);
    if (b.len - a.len > 1) return false;
    var i: usize = 0;
    while (i < a.len and ascii.toLower(a[i]) == ascii.toLower(b[i])) i += 1;
    if (a.len != b.len) return ascii.eqlIgnoreCase(a[i..], b[i + 1 ..]);
    if (i == a.len) return false;
    if (ascii.eqlIgnoreCase(a[i + 1 ..], b[i + 1 ..])) return true;
    return i + 1 < a.len and ascii.toLower(a[i]) == ascii.toLower(b[i + 1]) and
        ascii.toLower(a[i + 1]) == ascii.toLower(b[i]) and ascii.eqlIgnoreCase(a[i + 2 ..], b[i + 2 ..]);
}

pub fn correct(db: *sql.sqlite3, query: *Query, request: @import("index.zig").Query) !?Correction {
    var missing: [16]*Query.Term = undefined;
    const terms = query.terms.items;
    if (request.file != null or terms.len == 0 or terms.len > missing.len) return null;
    if (request.multi_project and terms.len != 1) return null;
    const probe = try sqlite.prepare(db, "SELECT 1 FROM docs WHERE docs MATCH ? LIMIT 1");
    defer _ = sql.sqlite3_finalize(probe);
    var count: usize = 0;
    for (terms) |*term| {
        if (term.part or term.raw.len < 5 or !plain(term.raw) or Query.common(term.raw)) continue;
        try sqlite.bind(probe, 1, try query.arena.print("\"{s}\"", .{term.raw}));
        if (!try sqlite.step(probe)) {
            missing[count] = term;
            count += 1;
        }
        try sqlite.check(sql.sqlite3_reset(probe));
    }
    if (count == 0) return null;

    const rows = try sqlite.prepare(db,
        \\SELECT r.title, c.markdown, s.body, r.status
        \\FROM records r JOIN content c USING(doc) JOIN sections s USING(doc)
        \\WHERE s.position = 0 AND (?1 IS NULL OR r.kind = ?1) AND (?2 IS NULL OR r.status = ?2)
        \\AND (?3 IS NULL OR EXISTS (SELECT 1 FROM tags WHERE doc = r.doc AND tag = ?3))
    );
    defer _ = sql.sqlite3_finalize(rows);
    const kind: ?Str = if (request.kind) |kind| @tagName(kind) else null;
    try sqlite.bindAll(rows, .{ kind, request.status, request.tag });
    var remaining: usize = 2 * 1024 * 1024;
    var found: ?*Query.Term = null;
    var replacement: Str = "";
    while (try sqlite.step(rows)) {
        if (request.budget == .recall and Record.isUnapproved(try sqlite.optionalColumn(rows, 3))) continue;
        const markdown = try sqlite.column(rows, 1);
        if (markdown.len > remaining) return null;
        remaining -= markdown.len;
        const start = std.math.cast(usize, sql.sqlite3_column_int64(rows, 2)) orelse return error.CorruptIndex;
        if (start > markdown.len) return error.CorruptIndex;
        for ([_]Str{ try sqlite.column(rows, 0), markdown[start..] }) |text| {
            var words = mem.tokenizeAny(u8, text, " \t\r\n,;:!?(){}[]'\"`");
            while (words.next()) |raw| {
                const word = mem.trimEnd(u8, raw, ".");
                if (!plain(word)) continue;
                for (missing[0..count]) |term| {
                    if (!oneEdit(term.raw, word) or Query.common(word)) continue;
                    if (found) |previous| {
                        if (previous != term or !ascii.eqlIgnoreCase(replacement, word)) return null;
                    } else {
                        found = term;
                        replacement = try ascii.allocLowerString(query.arena, word);
                    }
                }
            }
        }
    }
    const term = found orelse return null;
    for (terms) |other| if (ascii.eqlIgnoreCase(other.raw, replacement)) return null;
    const original = term.raw;
    term.raw = replacement;
    return .{ .from = original, .to = replacement };
}

test "one edit includes a dropped letter, an extra letter, a substitution or a transposition" {
    for ([_]Str{ "etrieval", "retrievall", "retrievel", "retreival" }) |word|
        try std.testing.expect(oneEdit(word, "Retrieval"));
    for ([_]Str{ "retrieval", "Reteival", "retriev", "retrevial" }) |word|
        try std.testing.expect(!oneEdit(word, "Retrieval"));
}

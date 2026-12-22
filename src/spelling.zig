const std = @import("std");
const mem = std.mem;
const ascii = std.ascii;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const sync = @import("sync.zig");
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Query = @import("ContextQuery.zig");
const Request = @import("index.zig").Query;
const Str = []const u8;
const max_word = 40;

pub const Correction = struct { from: Str, to: Str };

fn plain(word: Str) bool {
    if (word.len < 4 or word.len > max_word or Project.isId(word)) return false;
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

pub fn near(a: Str, b: Str) bool {
    if (mem.eql(u8, a, b)) return false;
    var i: usize = 0;
    for (a) |c| if (ascii.isDigit(c)) {
        while (i < b.len and !ascii.isDigit(b[i])) i += 1;
        if (i == b.len or b[i] != c) return false;
        i += 1;
    };
    for (b[i..]) |c| if (ascii.isDigit(c)) return false;
    return ascii.eqlIgnoreCase(a, b) or oneEdit(a, b);
}

fn similar(arena: mem.Allocator, db: *sql.sqlite3, statement: [:0]const u8, id: Str, name: Str) !?Str {
    if (name.len < 4) return null;
    const rows = try sqlite.prepare(db, statement);
    defer _ = sql.sqlite3_finalize(rows);
    try sqlite.bindAll(rows, .{id});
    var found: ?Str = null;
    while (try sqlite.step(rows)) {
        const known = try sqlite.column(rows, 0);
        if (mem.eql(u8, known, name)) return null;
        if (found == null and near(name, known)) found = try arena.dupe(u8, known);
    }
    return found;
}

const subject_names = "SELECT DISTINCT subject FROM records WHERE subject IS NOT NULL AND id != ?1 ORDER BY subject";
const condition_names = "SELECT DISTINCT name FROM conditions JOIN records USING(doc) WHERE id != ?1 ORDER BY name";

fn suggest(label: Str, name: Str, known: Str) void {
    @import("terminal.zig").diagnostic(.yellow, "{s} '{s}' is new. Did you mean '{s}'?", .{ label, name, known });
}

pub fn checkNames(project: Project, prior: ?Record, record: Record) !void {
    if (record.subject == null and record.conditions.len == 0) return;
    return sync.query(void, project, suggestNames, .{ project.arena, prior, record });
}

fn suggestNames(db: *sql.sqlite3, arena: mem.Allocator, prior: ?Record, record: Record) !void {
    const id = record.summary.id;
    if (record.subject) |name| {
        const known = if (prior) |old| mem.eql(u8, old.subject orelse "", name) else false;
        if (!known) if (try similar(arena, db, subject_names, id, name)) |other| suggest("Subject", name, other);
    }
    for (record.conditions) |condition| {
        const known = if (prior) |old| for (old.conditions) |c| {
            if (mem.eql(u8, c.name, condition.name)) break true;
        } else false else false;
        if (!known) if (try similar(arena, db, condition_names, id, condition.name)) |other| suggest("Context key", condition.name, other);
    }
}

pub fn checkPlan(project: Project, action: Str, changed: ?Str) !void {
    if (near(action, "verify")) suggest("Action", action, "verify");
    const name = mem.sliceTo(changed orelse return, '=');
    return sync.query(void, project, suggestCondition, .{ project.arena, name });
}

fn suggestCondition(db: *sql.sqlite3, arena: mem.Allocator, name: Str) !void {
    if (try similar(arena, db, condition_names, "", name)) |other| suggest("Context key", name, other);
}

fn reversed(buffer: []u8, word: Str) Str {
    const bytes = buffer[0..word.len];
    for (word, 0..) |c, i| bytes[word.len - 1 - i] = c;
    return bytes;
}

pub fn collect(arena: mem.Allocator, buffer: *std.ArrayList(u8), record: Record) !void {
    buffer.clearRetainingCapacity();
    const body = @intFromPtr(record.sections[0].text.ptr) - @intFromPtr(record.text.ptr);
    for ([_]Str{ record.summary.title, record.text[body..] }) |text| {
        var words = mem.tokenizeAny(u8, text, " \t\r\n,;:!?(){}[]'\"`");
        while (words.next()) |raw| {
            const word = mem.trimEnd(u8, raw, ".");
            if (!plain(word)) continue;
            try buffer.appendSlice(arena, word);
            try buffer.appendSlice(arena, " 0");
            _ = reversed(try buffer.addManyAsSlice(arena, word.len), word);
            try buffer.append(arena, ' ');
        }
    }
}

fn eligible(stmt: *sql.sqlite3_stmt, key: Str, request: Request) !bool {
    if (request.budget != .recall and request.kind == null and request.status == null and request.tag == null) return true;
    const kind: ?Str = if (request.kind) |k| @tagName(k) else null;
    try sqlite.bindAll(stmt, .{ key, kind, request.status, request.tag });
    defer _ = sql.sqlite3_clear_bindings(stmt);
    defer _ = sql.sqlite3_reset(stmt);
    while (try sqlite.step(stmt)) {
        if (request.budget != .recall or !Record.isUnapproved(try sqlite.optionalColumn(stmt, 0))) return true;
    }
    return false;
}

pub fn correct(db: *sql.sqlite3, query: *Query, request: Request) !?Correction {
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

    const rows = try sqlite.prepare(db, "SELECT term FROM vocabulary WHERE term >= ?1 AND term < ?1 || '{'");
    defer _ = sql.sqlite3_finalize(rows);
    const filter = try sqlite.prepare(db,
        \\SELECT r.status FROM spelling CROSS JOIN records r ON r.doc = spelling.rowid
        \\WHERE spelling MATCH ?1 AND (?2 IS NULL OR r.kind = ?2) AND (?3 IS NULL OR r.status = ?3)
        \\AND (?4 IS NULL OR EXISTS (SELECT 1 FROM tags WHERE doc = r.doc AND tag = ?4))
    );
    defer _ = sql.sqlite3_finalize(filter);
    var found: ?*Query.Term = null;
    var replacement: Str = "";
    for (missing[0..count]) |term| {
        var forward: [max_word]u8 = undefined;
        const lower = ascii.lowerString(&forward, term.raw);
        const half = (lower.len - 1) / 2;
        var reverse: [max_word + 1]u8 = undefined;
        reverse[0] = '0';
        _ = reversed(reverse[1..], lower[half + 1 ..]);
        for ([_]Str{ lower[0..half], reverse[0 .. lower.len - half] }) |prefix| {
            try sqlite.bind(rows, 1, prefix);
            defer _ = sql.sqlite3_clear_bindings(rows);
            defer _ = sql.sqlite3_reset(rows);
            while (try sqlite.step(rows)) {
                const key = try sqlite.column(rows, 0);
                if (key.len == 0 or key.len > max_word + 1) return error.CorruptIndex;
                var scratch: [max_word]u8 = undefined;
                const word = if (key[0] == '0') reversed(&scratch, key[1..]) else key;
                if (!oneEdit(lower, word) or Query.common(word)) continue;
                if (found == term and mem.eql(u8, replacement, word)) continue;
                if (!try eligible(filter, key, request)) continue;
                if (found != null) return null;
                found = term;
                replacement = try query.arena.dupe(u8, word);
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

test "near names differ by one letter or by case, never by a digit" {
    for ([_][2]Str{ .{ "csv.row", "csv.rows" }, .{ "worker.memroy", "worker.memory" }, .{ "CSV.rows", "csv.rows" }, .{ "v2.row", "v2.rows" } }) |pair|
        try std.testing.expect(near(pair[0], pair[1]));
    for ([_][2]Str{ .{ "csv.rows", "csv.rows" }, .{ "node1", "node2" }, .{ "node", "node2" }, .{ "node2", "node" }, .{ "csv.rows", "csv.bytes" } }) |pair|
        try std.testing.expect(!near(pair[0], pair[1]));
}

test "correction works across the former two MiB limit and rejects an ambiguous word" {
    const index = @import("index.zig");
    const testing = std.testing;
    var tmp: @import("TestProject.zig") = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const limit = 2 * 1024 * 1024;
    const text = try project.arena.alloc(u8, limit + 1);
    const record = try Record.render(project.arena, project.io, "Report", .fact, "\n(Silverfin.)\n");
    @memcpy(text[0..record.len], record);
    @memset(text[record.len..], ' ');
    const first = try project.publish(null, null, text[0..limit]);
    const search = try index.search(project, .{ .text = "silverfn" });
    try testing.expectEqualStrings("silverfin", search.correction.?.to);
    try testing.expectEqualStrings(first.id, search.matches[0].record.id);

    const path = try project.arena.print("{s}/RECORD.md", .{first.id});
    try project.records.?.writeFile(project.io, .{ .sub_path = path, .data = text });
    _ = try @import("sync.zig").refresh(project, &.{first.id});
    const request: Request = .{ .text = "silverfn", .budget = .{ .recall = .{ .limit = 3 } } };
    try testing.expectEqualStrings("silverfin", (try index.collect(project, request)).correction.?.to);
    _ = try project.createRecord(null, "Silverfan", .fact, "");
    try testing.expect((try index.collect(project, request)).correction == null);
}

test "correction keeps only eligible words from matching records as they change" {
    const index = @import("index.zig");
    const testing = std.testing;
    var tmp: @import("TestProject.zig") = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const first = try project.createRecord(null, "Silverfin", .fact, "- TAGS: alpha\n\nsilverFin, silverfun.zig\n");
    const second = try project.createRecord(null, "Silverfan", .note, "- STATUS: DRAFT\n");
    try testing.expect((try index.search(project, .{ .text = "silverfn" })).correction == null);
    for ([_]Request{
        .{ .text = "silverfn", .kind = .fact },
        .{ .text = "silverfn", .tag = "alpha" },
        .{ .text = "silverfn", .budget = .{ .recall = .{ .limit = 3 } } },
        .{ .text = "tilverfin", .multi_project = true },
        .{ .text = "silverfix" },
    }) |request| try testing.expectEqualStrings("silverfin", (try index.collect(project, request)).correction.?.to);
    try testing.expectEqualStrings("silverfan", (try index.search(project, .{ .text = "silverfn", .status = "DRAFT" })).correction.?.to);
    for ([_]Request{
        .{ .text = "silverfix", .file = "main.zig" },
        .{ .text = "silverfix alpha", .multi_project = true },
        .{ .text = "silverfix silverfin" },
        .{ .text = "alpah" },
    }) |request| try testing.expect((try index.collect(project, request)).correction == null);
    _ = try project.update(null, first.id, null, &.{.{ .title = "Renamed" }});
    try testing.expectEqualStrings("silverfan", (try index.search(project, .{ .text = "silverfn" })).correction.?.to);
    try project.records.?.deleteTree(project.io, second.id);
    _ = try @import("sync.zig").refresh(project, &.{second.id});
    try testing.expect((try index.search(project, .{ .text = "silverfn" })).correction == null);
}

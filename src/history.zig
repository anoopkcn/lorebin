const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const source = @import("source.zig");
const verification = @import("verification.zig");
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Str = []const u8;

pub const Source = struct {
    id: Str,
    relation: enum { subject, cited_by_task, cites_task },
    line: ?usize = null,
};

pub const Trace = struct {
    status: enum { unavailable, shallow, uncommitted, no_reference, unknown_task, found } = .unavailable,
    commit: ?Str = null,
    reference: ?Str = null,
    sources: []const Source = &.{},
};

const Blame = struct {
    commit: Str,
    subject: Str = "",
    boundary: bool = false,
};

fn taskReference(subject: Str) ?Str {
    const id = (mem.cutScalar(u8, subject, ':') orelse return null)[0];
    return if (Project.isId(id)) id else null;
}

pub fn fromSubject(commit: Str, subject: Str) Trace {
    const id = taskReference(subject) orelse return .{ .status = .no_reference, .commit = commit };
    return .{ .status = .unknown_task, .commit = commit, .reference = id };
}

fn parseBlame(output: Str, number: usize, text: Str) ?Blame {
    var lines = mem.splitScalar(u8, output, '\n');
    var header = mem.tokenizeScalar(u8, lines.next() orelse return null, ' ');
    const commit = header.next() orelse return null;
    if (commit.len != 40 and commit.len != 64) return null;
    if (mem.findNone(u8, commit, "0123456789abcdef") != null) return null;
    const original = std.fmt.parseUnsigned(usize, header.next() orelse return null, 10) catch return null;
    const final = std.fmt.parseUnsigned(usize, header.next() orelse return null, 10) catch return null;
    if (original == 0 or final != number or !mem.eql(u8, header.next() orelse return null, "1") or header.next() != null) return null;
    var result: Blame = .{ .commit = commit };
    while (lines.next()) |field| {
        if (mem.cutPrefix(u8, field, "\t")) |content| {
            if (!mem.eql(u8, mem.trimEnd(u8, content, "\r"), text)) return null;
            return result;
        }
        if (mem.eql(u8, field, "boundary")) result.boundary = true;
        if (mem.cutPrefix(u8, field, "summary ")) |subject| result.subject = subject;
    }
    return null;
}

test "blame accepts only a full subject prefix and the requested source line" {
    const testing = std.testing;
    const hash = "1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef";
    const header = hash ++ " 44 3 1\nsummary ";
    const suffix = "\nboundary\nfilename old name\n\tvalue\r\n";
    const valid = header ++ "8z90c28yemj8: Use the cache" ++ suffix;
    const blame = parseBlame(valid, 3, "value").?;
    try testing.expectEqualStrings(hash, blame.commit);
    try testing.expectEqualStrings("8z90c28yemj8", taskReference(blame.subject).?);
    try testing.expect(blame.boundary);
    try testing.expect(parseBlame(valid, 4, "value") == null);
    try testing.expect(parseBlame(valid, 3, "changed") == null);
    try testing.expect(parseBlame(header, 3, "value") == null);
    try testing.expect(parseBlame("123abc 44 3 1" ++ suffix, 3, "value") == null);
    inline for (.{ "8z90: Short", "8z90c28yemj8", "8z90c28yemj8x: Long", "s-8z90c28yemj8: Suggestion", "See 8z90c28yemj8: Other" }) |subject| {
        try testing.expect(taskReference(parseBlame(header ++ subject ++ suffix, 3, "value").?.subject) == null);
    }
}

pub fn trace(project: Project, env: *const std.process.Environ.Map, line: source.Line) !Trace {
    if (line.file_size > source.scan_limit) return .{};
    const range = try project.arena.print("{d},{d}", .{ line.number, line.number });
    const output = try verification.runGit(project, env, &.{
        "git", "--literal-pathspecs",   "-c",    "core.fsmonitor=false", "-c",            "blame.showRoot=false",
        "-c",  "blame.ignoreRevsFile=", "blame", "--no-textconv",        "--no-ext-diff", "--line-porcelain",
        "-L",  range,                   "--",    line.path,
    }, 64 * 1024) orelse return .{};
    const blame = parseBlame(output, line.number, line.text) orelse return .{};
    if (mem.findNone(u8, blame.commit, "0") == null) return .{ .status = .uncommitted };
    if (blame.boundary) {
        const shallow = try verification.runGit(project, env, &.{ "git", "rev-parse", "--is-shallow-repository" }, 32) orelse return .{};
        if (!mem.eql(u8, mem.trimEnd(u8, shallow, "\r\n"), "false")) return .{ .status = .shallow };
    }
    return fromSubject(blame.commit, blame.subject);
}

pub fn follow(db: *sql.sqlite3, arena: mem.Allocator, trace_result: Trace) !Trace {
    const id = trace_result.reference orelse return trace_result;
    var result = trace_result;
    const task = try sqlite.prepare(db, "SELECT doc FROM records WHERE id = ? AND kind = 'work'");
    defer _ = sql.sqlite3_finalize(task);
    try sqlite.bind(task, 1, id);
    if (!try sqlite.step(task)) return result;
    result.status = .found;

    const stmt = try sqlite.prepare(db,
        \\SELECT r.id, r.status, l.line, 0 AS incoming FROM links l JOIN records r ON r.id = l.target
        \\WHERE l.doc = ?1 AND l.kind IN ('SOURCE', 'BASED-ON', 'DERIVED-FROM', 'PRODUCES') AND r.id != ?2
        \\UNION ALL
        \\SELECT r.id, r.status, l.line, 1 FROM links l JOIN records r ON r.doc = l.doc
        \\WHERE l.target = ?2 AND l.kind IN ('SOURCE', 'BASED-ON', 'DERIVED-FROM', 'PRODUCES') AND r.kind != 'work'
        \\ORDER BY incoming, 1, 3 LIMIT 16
    );
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ sql.sqlite3_column_int64(task, 0), id });
    var sources: std.StringArrayHashMapUnmanaged(Source) = .empty;
    while (try sqlite.step(stmt)) {
        if (Record.isUnapproved(try sqlite.optionalColumn(stmt, 1))) continue;
        const target = try sqlite.copyColumn(arena, stmt, 0);
        const entry = try sources.getOrPut(arena, target);
        if (entry.found_existing) continue;
        entry.value_ptr.* = .{
            .id = target,
            .relation = if (sql.sqlite3_column_int(stmt, 3) == 0) .cited_by_task else .cites_task,
            .line = std.math.cast(usize, sql.sqlite3_column_int64(stmt, 2)) orelse return error.CorruptIndex,
        };
    }
    result.sources = sources.values();
    return result;
}

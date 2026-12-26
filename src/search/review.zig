const std = @import("std");
const mem = std.mem;
const ascii = std.ascii;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const sync = @import("sync.zig");
const metadata = sync.metadata;
const source = @import("source.zig");
const Project = @import("../storage/Project.zig");
const TestProject = @import("../TestProject.zig");
const Record = @import("../model/Record.zig");
const ContextQuery = @import("ContextQuery.zig");
const Replacements = @import("../engine/Replacements.zig");
const ReplacementRows = sync.ReplacementRows;
const Passage = @import("retrieval.zig").Passage;
const evidence = @import("../storage/evidence.zig");
const memory = @import("recall.zig");
const Str = []const u8;

pub const diff = struct {
    const Env = *const std.process.Environ.Map;
    const max_files = 128;
    const max_hunks = 512;
    const max_lines = 2048;

    pub const Mode = enum { commit, diff, staged };
    pub const Target = union(Mode) { commit: Str, diff, staged };

    pub const Commit = struct {
        hash: Str,
        parent: ?Str,
        subject: Str,
        body: Str,
        truncated: bool,
    };

    pub const Side = enum { old, new };
    pub const Range = struct {
        start: usize,
        count: usize,

        fn parse(value: Str, sign: u8) !Range {
            if (value.len < 2 or value[0] != sign) return error.InvalidPatch;
            var fields = mem.splitScalar(u8, value[1..], ',');
            const start = std.fmt.parseUnsigned(usize, fields.first(), 10) catch return error.InvalidPatch;
            const count = if (fields.next()) |n| std.fmt.parseUnsigned(usize, n, 10) catch return error.InvalidPatch else 1;
            if (fields.next() != null or (start == 0 and count != 0) or count > std.math.maxInt(usize) - start) return error.InvalidPatch;
            return .{ .start = start, .count = count };
        }
    };

    pub const Hunk = struct {
        old: Range,
        new: Range,

        fn parse(header: Str) !Hunk {
            var fields = mem.tokenizeScalar(u8, header, ' ');
            if (!mem.eql(u8, fields.next() orelse return error.InvalidPatch, "@@")) return error.InvalidPatch;
            const old = try Range.parse(fields.next() orelse return error.InvalidPatch, '-');
            const new = try Range.parse(fields.next() orelse return error.InvalidPatch, '+');
            if (!mem.eql(u8, fields.next() orelse return error.InvalidPatch, "@@")) return error.InvalidPatch;
            return .{ .old = old, .new = new };
        }
    };

    pub const File = struct {
        old_path: ?Str,
        new_path: ?Str,
        hunks: []const Hunk = &.{},
        skipped: ?enum { binary, type_change, unsupported, limit } = null,
    };

    pub const Location = struct {
        path: Str,
        line: usize,
        side: Side,
        edited: bool = false,

        pub fn associated(at: Location, files: []const Str) bool {
            for (files) |file| if (mem.eql(u8, file, at.path)) return true;
            return false;
        }
    };

    pub const Edit = struct {
        start: usize,
        end: usize,

        pub fn touches(edit: ?Edit, offset: usize, len: usize) bool {
            const change = edit orelse return false;
            return offset <= change.end and offset + len >= change.start;
        }
    };

    pub const Line = struct {
        at: Location,
        text: Str,
        edit: ?Edit = null,

        fn markEdit(old: *Line, new: *Line) void {
            const start = mem.findDiff(u8, old.text, new.text) orelse return;
            var a = old.text.len;
            var b = new.text.len;
            while (a > start and b > start and old.text[a - 1] == new.text[b - 1]) {
                a -= 1;
                b -= 1;
            }
            old.edit = .{ .start = start, .end = a };
            new.edit = .{ .start = start, .end = b };
        }
    };

    pub const Skipped = struct {
        patch: ?enum { too_large, shallow, unmerged } = null,
        files: usize = 0,
        lines: usize = 0,
        identifiers: bool = false,
        candidates: bool = false,
    };

    pub const Snapshot = struct {
        mode: Mode,
        commit: ?Commit = null,
        files: []const File = &.{},
        lines: []const Line = &.{},
        skipped: Skipped = .{},
    };

    fn isCommit(value: Str) bool {
        return mem.eql(u8, value, "HEAD") or (value.len >= 4 and value.len <= 64 and mem.findNone(u8, value, "0123456789abcdefABCDEF") == null);
    }

    fn safeText(arena: mem.Allocator, text: Str, limit: usize) !Str {
        var end = @min(text.len, limit);
        while (end > 0 and end < text.len and text[end] & 0xc0 == 0x80) end -= 1;
        const copy = try arena.dupe(u8, text[0..end]);
        for (copy) |*c| {
            if ((c.* < 32 and c.* != '\n' and c.* != '\t') or c.* == 127) c.* = ' ';
        }
        if (!std.unicode.utf8ValidateSlice(copy)) return error.InvalidPatch;
        return copy;
    }

    fn readCommit(project: Project, env: Env, value: Str) !Commit {
        const arena = project.arena;
        const revision = try arena.print("{s}^{{commit}}", .{value});
        const message = try evidence.boundedGit(project, env, &.{
            "git",                           "show",             "-s",     "--no-show-signature", "--no-notes", "--no-ext-diff", "--no-textconv",
            "--format=%H%x00%P%x00%s%x00%b", "--end-of-options", revision, "--",
        }, 1024 * 1024) orelse return error.UnknownCommit;
        var fields = mem.splitScalar(u8, message, 0);
        const hash = evidence.commitHash(fields.first()) orelse return error.UnknownCommit;
        if (!mem.eql(u8, value, "HEAD") and !ascii.startsWithIgnoreCase(hash, value)) return error.UnknownCommit;
        var parents = mem.tokenizeScalar(u8, fields.next() orelse return error.InvalidPatch, ' ');
        const parent = parents.next();
        if (parent) |id| if (id.len != hash.len or evidence.commitHash(id) == null) return error.InvalidPatch;
        const subject = fields.next() orelse return error.InvalidPatch;
        const body = mem.trimEnd(u8, fields.next() orelse return error.InvalidPatch, "\r\n");
        return .{
            .hash = hash,
            .parent = parent,
            .subject = try safeText(arena, subject, 1024),
            .body = try safeText(arena, body, 4096),
            .truncated = subject.len > 1024 or body.len > 4096,
        };
    }

    pub fn read(project: Project, env: Env, target: Target) !Snapshot {
        const arena = project.arena;
        if (target == .commit and !isCommit(target.commit)) return error.InvalidInput;
        const inside = try evidence.runGit(project, env, &.{ "git", "rev-parse", "--is-inside-work-tree" }, 32) orelse return error.NoGitWorkTree;
        if (!mem.eql(u8, mem.trimEnd(u8, inside, "\r\n"), "true")) return error.NoGitWorkTree;
        var snapshot: Snapshot = .{ .mode = target };
        var args: std.ArrayList(Str) = .empty;
        try args.appendSlice(arena, &.{ "git", "-c", "core.fsmonitor=false", "-c", "diff.autoRefreshIndex=false" });
        if (target == .commit) {
            const commit = try readCommit(project, env, target.commit);
            snapshot.commit = commit;
            if (commit.parent == null) {
                const shallow = try evidence.runGit(project, env, &.{ "git", "rev-parse", "--is-shallow-repository" }, 32) orelse return error.GitDiffFailed;
                if (!mem.eql(u8, mem.trimEnd(u8, shallow, "\r\n"), "false")) {
                    snapshot.skipped.patch = .shallow;
                    return snapshot;
                }
                try args.appendSlice(arena, &.{ "diff-tree", "--root", "--no-commit-id", "-r" });
            } else try args.append(arena, "diff");
        } else {
            try args.append(arena, "diff");
            try args.append(arena, if (target == .staged) "--cached" else "--numstat");
        }
        try args.appendSlice(arena, &.{
            "--relative",               "--raw",                    "-z",                           "--patch",        "--unified=0", "--inter-hunk-context=0",
            "--no-color",               "--no-ext-diff",            "--no-textconv",                "--find-renames", "-l128",       "--submodule=short",
            "--output-indicator-new=+", "--output-indicator-old=-", "--output-indicator-context= ",
        });
        if (snapshot.commit) |commit| {
            if (commit.parent) |parent| try args.append(arena, parent);
            try args.append(arena, commit.hash);
        }
        try args.appendSlice(arena, &.{ "--", ".", ":(exclude).lorebin" });
        const output = evidence.boundedGit(project, env, args.items, 8 * 1024 * 1024) catch |err| switch (err) {
            error.GitOutputTooLong => {
                snapshot.skipped.patch = .too_large;
                return snapshot;
            },
            else => return err,
        };
        parse(arena, &snapshot, output orelse return error.GitDiffFailed) catch |err| switch (err) {
            error.Unmerged => snapshot.skipped.patch = .unmerged,
            else => return err,
        };
        return snapshot;
    }

    fn validPath(path: Str) bool {
        return path.len != 0 and path.len <= 4096 and std.unicode.utf8ValidateSlice(path);
    }

    const Fields = mem.SplitIterator(u8, .scalar);

    fn rawEntry(entries: *Fields) !?struct { Str, u8, Str, Str } {
        const header = entries.peek() orelse return null;
        if (header.len == 0 or header[0] != ':') return null;
        _ = entries.next();
        const status = (mem.cutScalarLast(u8, header, ' ') orelse return error.InvalidPatch)[1];
        if (status.len == 0) return error.InvalidPatch;
        const code = status[0];
        if (code == 'U' or mem.startsWith(u8, header, "::")) return error.Unmerged;
        const path = entries.next() orelse return error.InvalidPatch;
        const dest = if (code == 'R' or code == 'C') entries.next() orelse return error.InvalidPatch else path;
        return .{ header, code, path, dest };
    }

    fn numstatPath(stats: *Fields) !?Str {
        const row = stats.next() orelse return null;
        const rest = (mem.cutScalar(u8, row, '\t') orelse return error.InvalidPatch)[1];
        const path = (mem.cutScalar(u8, rest, '\t') orelse return error.InvalidPatch)[1];
        if (path.len != 0) return path;
        _ = stats.next() orelse return error.InvalidPatch;
        return stats.next() orelse return error.InvalidPatch;
    }

    fn parse(arena: mem.Allocator, snapshot: *Snapshot, output: Str) !void {
        if (output.len == 0) return;
        const raw, const patch = mem.cut(u8, output, "\x00\x00") orelse .{ output, "" };
        var entries = mem.splitScalar(u8, raw, 0);
        var stats = entries;
        var changed: ?Str = null;
        if (snapshot.mode == .diff) {
            while (try rawEntry(&stats)) |_| {}
            changed = try numstatPath(&stats);
        }
        var files: std.ArrayList(File) = .empty;
        while (try rawEntry(&entries)) |item| {
            const entry, const code, const path, const dest = item;
            if (snapshot.mode == .diff) {
                if (changed == null or !mem.eql(u8, changed.?, dest)) {
                    if (code == 'M') continue;
                    return error.InvalidPatch;
                }
                changed = try numstatPath(&stats);
            }
            if (files.items.len == max_files) {
                snapshot.skipped.files += 1;
                continue;
            }
            const valid_old = validPath(path);
            const valid_new = validPath(dest);
            var file: File = .{
                .old_path = if (code == 'A' or !valid_old) null else path,
                .new_path = if (code == 'D' or !valid_new) null else dest,
            };
            if (code == 'T') {
                file.skipped = .type_change;
            } else if (!valid_old or !valid_new or mem.findScalar(u8, "ACDMR", code) == null or
                mem.find(u8, entry[0..@min(15, entry.len)], "160000") != null) file.skipped = .unsupported;
            try files.append(arena, file);
        }
        if (changed != null or (snapshot.mode != .diff and entries.peek() != null)) return error.InvalidPatch;
        if (files.items.len == 0 and patch.len == 0) return;
        var lines: std.ArrayList(Line) = .empty;
        var hunks_left: usize = max_hunks;
        var parts = mem.splitSequence(u8, mem.cutPrefix(u8, patch, "diff --git ") orelse return error.InvalidPatch, "\ndiff --git ");
        for (files.items) |*file| {
            const section = parts.next() orelse return error.InvalidPatch;
            if (file.skipped == .type_change) _ = parts.next() orelse return error.InvalidPatch;
            if (file.skipped == null) try readFile(arena, file, section, &lines, &hunks_left, &snapshot.skipped);
            if (file.skipped != null) snapshot.skipped.files += 1;
        }
        if (files.items.len < max_files and parts.next() != null) return error.InvalidPatch;
        snapshot.files = files.items;
        snapshot.lines = lines.items;
    }

    fn readFile(arena: mem.Allocator, file: *File, section: Str, lines: *std.ArrayList(Line), hunks_left: *usize, skipped: *Skipped) !void {
        var hunks: std.ArrayList(Hunk) = .empty;
        var rows = mem.splitScalar(u8, section, '\n');
        var old: Range = .{ .start = 0, .count = 0 };
        var new = old;
        var first: usize = 0;
        while (rows.next()) |line| {
            if (mem.startsWith(u8, line, "@@ ")) {
                if (old.count != 0 or new.count != 0) return error.InvalidPatch;
                if (hunks_left.* == 0) {
                    file.skipped = .limit;
                    break;
                }
                hunks_left.* -= 1;
                const hunk = try Hunk.parse(line);
                try hunks.append(arena, hunk);
                first = lines.items.len;
                old = hunk.old;
                new = hunk.new;
                continue;
            }
            if (hunks.items.len == 0) {
                if (mem.startsWith(u8, line, "Binary files ") or mem.eql(u8, line, "GIT binary patch")) file.skipped = .binary;
                continue;
            }
            if (line.len == 0 or line[0] == '\\') continue;
            const side: Side = switch (line[0]) {
                '-' => .old,
                '+' => .new,
                ' ' => {
                    if (old.count == 0 or new.count == 0) return error.InvalidPatch;
                    old.count -= 1;
                    old.start += 1;
                    new.count -= 1;
                    new.start += 1;
                    continue;
                },
                else => return error.InvalidPatch,
            };
            const range = if (side == .old) &old else &new;
            if (range.count == 0) return error.InvalidPatch;
            const path = (if (side == .old) file.old_path else file.new_path) orelse return error.InvalidPatch;
            const text = mem.trimEnd(u8, line[1..], "\r");
            if (lines.items.len >= max_lines or text.len > 16384 or !std.unicode.utf8ValidateSlice(text)) {
                skipped.lines += 1;
            } else {
                try lines.append(arena, .{ .at = .{ .path = path, .line = range.start, .side = side }, .text = text });
            }
            range.count -= 1;
            range.start += 1;
            if (old.count == 0 and new.count == 0) {
                const hunk = hunks.items[hunks.items.len - 1];
                const before = hunk.old.count;
                const changed = lines.items[first..];
                if (before == hunk.new.count and before == changed.len / 2 and changed.len % 2 == 0) {
                    var whitespace_only = true;
                    for (changed[0..before], changed[before..]) |*a, *b| {
                        Line.markEdit(a, b);
                        whitespace_only = whitespace_only and mem.eql(u8, mem.trim(u8, a.text, " \t"), mem.trim(u8, b.text, " \t"));
                    }
                    if (whitespace_only) lines.shrinkRetainingCapacity(first);
                }
            }
        }
        if (old.count != 0 or new.count != 0) return error.InvalidPatch;
        file.hunks = hunks.items;
    }
};

pub const history = struct {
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
        const commit = evidence.commitHash(header.next() orelse return null) orelse return null;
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

    pub fn trace(project: Project, env: *const std.process.Environ.Map, line: source.Line) !Trace {
        if (line.file_size > source.scan_limit) return .{};
        const range = try project.arena.print("{d},{d}", .{ line.number, line.number });
        const output = try evidence.runGit(project, env, &.{
            "git", "--literal-pathspecs",   "-c",    "core.fsmonitor=false", "-c",            "blame.showRoot=false",
            "-c",  "blame.ignoreRevsFile=", "blame", "--no-textconv",        "--no-ext-diff", "--line-porcelain",
            "-L",  range,                   "--",    line.path,
        }, 64 * 1024) orelse return .{};
        const blame = parseBlame(output, line.number, line.text) orelse return .{};
        if (mem.findNone(u8, blame.commit, "0") == null) return .{ .status = .uncommitted };
        if (blame.boundary) {
            const shallow = try evidence.runGit(project, env, &.{ "git", "rev-parse", "--is-shallow-repository" }, 32) orelse return .{};
            if (!mem.eql(u8, mem.trimEnd(u8, shallow, "\r\n"), "false")) return .{ .status = .shallow };
        }
        return fromSubject(blame.commit, blame.subject);
    }

    pub fn follow(db: *sql.sqlite3, arena: mem.Allocator, trace_result: Trace) !Trace {
        const id = trace_result.reference orelse return trace_result;
        var result = trace_result;
        const task = try sqlite.prepare(db, "SELECT doc FROM records WHERE id = ? AND kind = 'task'");
        defer _ = sql.sqlite3_finalize(task);
        try sqlite.bind(task, 1, id);
        if (!try sqlite.step(task)) return result;
        result.status = .found;

        const stmt = try sqlite.prepare(db,
            \\SELECT r.id, r.status, l.line, 0 AS incoming FROM links l JOIN records r ON r.id = l.target
            \\WHERE l.doc = ?1 AND l.kind IN ('SOURCE', 'BASED-ON', 'DERIVED-FROM', 'PRODUCES') AND r.id != ?2
            \\UNION ALL
            \\SELECT r.id, r.status, l.line, 1 FROM links l JOIN records r ON r.doc = l.doc
            \\WHERE l.target = ?2 AND l.kind IN ('SOURCE', 'BASED-ON', 'DERIVED-FROM', 'PRODUCES') AND r.kind != 'task'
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
};

const identifiers = struct {
    const Edit = diff.Edit;
    const max_names = 6;
    const max_parts = 6;

    const Evidence = struct {
        name: Str,
        terms: []const Str,
        via: ?struct { id: Str, line: usize } = null,
    };

    const Name = struct { start: usize, end: usize, edited: bool };

    fn wordByte(c: u8) bool {
        return ascii.isAlphanumeric(c) or c == '_' or c == '-';
    }

    fn wholeWord(text: Str, word: Str) bool {
        const qualified = mem.findScalar(u8, word, '.') != null;
        var start: usize = 0;
        while (ascii.findIgnoreCasePos(text, start, word)) |i| {
            start = i + word.len;
            if (i > 0 and wordByte(text[i - 1])) continue;
            if (qualified and i >= 2 and text[i - 1] == '.' and wordByte(text[i - 2])) continue;
            if (qualified and start + 1 < text.len and text[start] == '.' and wordByte(text[start + 1])) continue;
            if (start == text.len or !wordByte(text[start])) return true;
        }
        return false;
    }

    fn retainNearbyWords(text: Str, words: []Str) usize {
        var keep: [max_parts]bool = @splat(false);
        var clauses = mem.tokenizeAny(u8, text, ".,;:!?/|\n");
        while (clauses.next()) |clause| {
            var tokens = mem.tokenizeAny(u8, clause, " \t\r`'\"()[]{}*");
            var previous: ?usize = null;
            var gap: usize = 0;
            while (tokens.next()) |token| {
                for (words, 0..) |word, i| {
                    if (!ascii.eqlIgnoreCase(token, word)) continue;
                    if (previous) |last| {
                        if (i != last and gap <= 3) {
                            keep[i] = true;
                            keep[last] = true;
                        }
                    }
                    previous = i;
                    gap = 0;
                    break;
                } else gap += 1;
            }
        }
        var count: usize = 0;
        for (words, 0..) |word, i| {
            if (!keep[i]) continue;
            words[count] = word;
            count += 1;
        }
        return count;
    }

    fn alternateSpelling(text: Str, parts: []const ContextQuery.Term) ?Str {
        var start: usize = 0;
        next: while (ascii.findIgnoreCasePos(text, start, parts[0].raw)) |i| {
            start = i + parts[0].raw.len;
            if (i > 0 and wordByte(text[i - 1])) continue;
            var end = start;
            for (parts[1..]) |part| {
                if (end < text.len and (text[end] == '_' or text[end] == '-')) end += 1;
                if (!ascii.startsWithIgnoreCase(text[end..], part.raw)) continue :next;
                end += part.raw.len;
            }
            if (end == text.len or !wordByte(text[end])) return text[i..end];
        }
        return null;
    }

    const Query = struct {
        context: ContextQuery,
        names: std.ArrayList(Name) = .empty,

        fn mergeDuplicate(query: *Query, raw: Str, edited: bool) bool {
            for (query.names.items) |*name| {
                if (!ascii.eqlIgnoreCase(query.context.terms.items[name.start].raw, raw)) continue;
                name.edited = name.edited or edited;
                return true;
            }
            return false;
        }

        fn addLiteral(query: *Query, raw: Str, edited: bool) !void {
            if (query.mergeDuplicate(raw, edited)) return;
            const first = query.context.terms.items.len;
            try query.context.terms.append(query.context.arena, .{ .raw = raw });
            try query.names.append(query.context.arena, .{ .start = first, .end = first + 1, .edited = edited });
        }

        fn identifier(arena: mem.Allocator, name: Str) !Query {
            if (mem.findScalar(u8, name, '.') == null and !mem.startsWith(u8, name, "--")) return parse(arena, name);
            var q: Query = .{ .context = .{ .arena = arena } };
            try q.addLiteral(name, false);
            return q;
        }

        fn forReview(arena: mem.Allocator, line: Str, limit: usize, edit: ?Edit) !Query {
            var q = try parseUpTo(arena, line, limit, edit);
            var pos: usize = 0;
            while (pos < line.len and q.names.items.len < limit) {
                const start = pos;
                if (mem.startsWith(u8, line[start..], "--")) {
                    pos += 2;
                    while (pos < line.len and wordByte(line[pos])) pos += 1;
                    const option = line[start..pos];
                    if (option.len < 5 or option.len > 96 or !ascii.isAlphabetic(option[2])) continue;
                    if (start > 0 and wordByte(line[start - 1])) continue;
                    try q.addLiteral(option, Edit.touches(edit, start, option.len));
                    continue;
                }
                while (pos < line.len and (ascii.isAlphanumeric(line[pos]) or line[pos] == '_' or line[pos] == '.')) pos += 1;
                const raw = mem.trimEnd(u8, line[start..pos], ".");
                if (pos < line.len) pos += 1;
                if (raw.len < 5 or raw.len > 96 or !ascii.isAlphabetic(raw[0])) continue;
                if (start > 0 and (line[start - 1] == '/' or line[start - 1] == '\\')) continue;
                if (mem.findScalar(u8, raw, '.') == null) continue;
                var parts = mem.splitScalar(u8, raw, '.');
                while (parts.next()) |part| {
                    if (part.len == 0 or ascii.isDigit(part[0])) break;
                } else try q.addLiteral(raw, Edit.touches(edit, start, raw.len));
            }
            return q;
        }

        fn parse(arena: mem.Allocator, line: Str) !Query {
            var query = try parseUpTo(arena, line, max_names, null);
            if (query.names.items.len != 0) return query;

            var pos: usize = 0;
            while (pos < line.len and query.names.items.len < max_names) {
                const start = pos;
                while (pos < line.len and (wordByte(line[pos]) or line[pos] == '.')) pos += 1;
                const raw = line[start..pos];
                const after = if (pos < line.len) line[pos] else 0;
                if (pos < line.len) pos += 1;
                if (raw.len < 5 or raw.len > 96 or !ascii.isAlphabetic(raw[0])) continue;
                const call = after == '(' and mem.findScalar(u8, raw, '.') != null;
                const quoted = (after == '"' or after == '\'') and start > 0 and line[start - 1] == after and mem.findScalar(u8, raw, '-') != null;
                if (!call and !quoted) continue;
                try query.addLiteral(raw, false);
            }
            return query;
        }

        fn parseUpTo(arena: mem.Allocator, line: Str, limit: usize, edit: ?Edit) !Query {
            var query: Query = .{ .context = .{ .arena = arena } };
            const terms = &query.context.terms;
            var pos: usize = 0;
            while (pos < line.len and query.names.items.len < limit) {
                const start = pos;
                while (pos < line.len and (ascii.isAlphanumeric(line[pos]) or line[pos] == '_')) pos += 1;
                const raw = line[start..pos];
                if (pos < line.len) pos += 1;
                if (raw.len < 3 or raw.len > 96 or ascii.isDigit(raw[0])) continue;
                const edited = Edit.touches(edit, start, raw.len);
                if (query.mergeDuplicate(raw, edited)) continue;
                var parts = try ContextQuery.splitIdentifier(arena, raw);
                const first_part = parts.next() orelse continue;
                if (first_part.len == raw.len) continue;
                const first = terms.items.len;
                try terms.append(arena, .{ .raw = raw });
                try terms.append(arena, .{ .raw = first_part, .part = true });
                while (parts.next()) |word| {
                    if (terms.items.len == first + 1 + max_parts) {
                        terms.shrinkRetainingCapacity(first + 1);
                        break;
                    }
                    try terms.append(arena, .{ .raw = word, .part = true });
                }
                try query.names.append(arena, .{ .start = first, .end = terms.items.len, .edited = edited });
            }
            return query;
        }

        fn expression(query: Query) !Str {
            var out = std.Io.Writer.Allocating.init(query.context.arena);
            for (query.names.items, 0..) |name, n| {
                const terms = query.context.terms.items[name.start..name.end];
                if (n != 0) try out.writer.writeAll(" OR ");
                try out.writer.print("\"{s}\"", .{terms[0].raw});
                for (terms[1..], 1..) |left, i| {
                    for (terms[i + 1 ..]) |right| {
                        try out.writer.print(" OR (\"{s}\" AND \"{s}\")", .{ left.raw, right.raw });
                    }
                }
            }
            return out.written();
        }
    };

    const Candidate = struct {
        record: Record.Summary,
        passage: Passage,
        evidence: Evidence,
        fits: bool,
        kind: enum { exact, variant, words },
        same_file: bool,
        title_hits: usize,
        fact: bool,
        frequency: usize = 0,
        edited: bool = false,

        fn before(_: void, a: Candidate, b: Candidate) bool {
            if (a.fits != b.fits) return a.fits;
            if ((a.evidence.via == null) != (b.evidence.via == null)) return a.evidence.via == null;
            if (a.fact != b.fact) return a.fact;
            if (a.kind != b.kind) return @backingInt(a.kind) < @backingInt(b.kind);
            if (a.evidence.terms.len != b.evidence.terms.len) return a.evidence.terms.len > b.evidence.terms.len;
            if (a.same_file != b.same_file) return a.same_file;
            if (a.title_hits != b.title_hits) return a.title_hits > b.title_hits;
            const order = mem.order(u8, a.record.created, b.record.created);
            if (order != .eq) return order == .lt;
            const id_order = mem.order(u8, a.record.id, b.record.id);
            if (id_order != .eq) return id_order == .lt;
            if (a.evidence.via) |via| return mem.lessThan(u8, via.id, b.evidence.via.?.id);
            return false;
        }
    };

    fn bestPassage(query: Query, scorer: *ContextQuery.Scorer, record: Record, path: Str, budget: usize) !?Candidate {
        const arena = query.context.arena;
        const same_file = Record.contains(record.files, path);
        var best: ?Candidate = null;
        for (record.sections) |section| {
            var paragraphs = section.paragraphs();
            while (paragraphs.next()) |text| {
                const hits = try scorer.scorePassage(text);
                for (query.names.items) |name| {
                    const terms = query.context.terms.items[name.start..name.end];
                    const identifier = terms[0].raw;
                    const spelling = if (wholeWord(text, identifier))
                        identifier
                    else if (terms.len > 2)
                        alternateSpelling(text, terms[1..])
                    else
                        null;
                    var words: [max_parts]Str = undefined;
                    var count: usize = 0;
                    var title_hits: usize = 0;
                    if (spelling) |word| {
                        words[0] = word;
                        count = 1;
                    } else {
                        next: for (hits[name.start + 1 .. name.end]) |hit| {
                            if (hit.weight == 0 or hit.word.len < 2 or ascii.isDigit(hit.word[0]) or ContextQuery.common(hit.word)) continue;
                            for (words[0..count]) |word| {
                                if (ascii.eqlIgnoreCase(word, hit.word)) continue :next;
                            }
                            words[count] = hit.word;
                            count += 1;
                        }
                        if (count < 2) continue;
                        count = retainNearbyWords(text, words[0..count]);
                        if (count == 0) continue;
                        for (words[0..count]) |word| {
                            if (wholeWord(record.summary.title, word)) title_hits += 1;
                        }
                    }
                    var candidate: Candidate = .{
                        .record = record.summary,
                        .passage = try Passage.fromRecord(arena, &record, section.heading, text),
                        .evidence = .{ .name = identifier, .terms = words[0..count] },
                        .fits = section.heading.len + text.len <= budget,
                        .kind = if (spelling == null) .words else if (ascii.eqlIgnoreCase(spelling.?, identifier)) .exact else .variant,
                        .same_file = same_file,
                        .title_hits = title_hits,
                        .fact = record.summary.type != .task or ContextQuery.keyHeading(section.heading),
                    };
                    if (best == null or Candidate.before({}, candidate, best.?)) {
                        candidate.evidence.terms = try arena.dupe(Str, candidate.evidence.terms);
                        best = candidate;
                    }
                }
            }
        }
        return best;
    }
};

const Match = struct {
    record: Record.Summary,
    passage: Passage,
    identifier: ?identifiers.Evidence = null,
    edited_identifier: bool = false,
    git: ?history.Source = null,
    file: ?Str = null,
    check: ?evidence.Assessment = null,
    context: memory.Context = .{ .passages = &.{}, .omitted = false },

    locations: ?[]const Citation = null,
    omitted_locations: usize = 0,
    findings: ?Passage = null,

    fn cite(match: *Match, arena: mem.Allocator, names: Occurrences, candidates: Candidates, files: []const Str) !void {
        var citations: std.ArrayList(Citation) = .empty;
        var seen: std.StringHashMapUnmanaged(void) = .empty;
        for (candidates.items) |candidate| {
            if (!mem.eql(u8, candidate.record.id, match.record.id)) continue;
            const name = candidate.evidence.name;
            if ((try seen.getOrPut(arena, name)).found_existing) continue;
            const via = candidate.evidence.via;
            const locations = names.get(name).?.items;
            const start = citations.items.len;
            const prioritize = candidate.edited and via == null;
            for ([_]bool{ true, false }) |edited| {
                if (edited and !prioritize) continue;
                for (locations) |at| {
                    if (citations.items.len == 64) break;
                    if ((prioritize and at.edited and at.associated(files)) != edited) continue;
                    try citations.append(arena, .{
                        .path = at.path,
                        .line = at.line,
                        .side = at.side,
                        .name = name,
                        .record_id = if (via) |original| original.id else candidate.record.id,
                        .record_line = if (via) |original| original.line else candidate.passage.line,
                    });
                }
            }
            match.omitted_locations += locations.len - (citations.items.len - start);
        }
        match.locations = citations.items;
    }

    pub fn jsonStringify(match: Match, writer: *std.json.Stringify) !void {
        try writer.beginObject();
        try writeFields(writer, .{
            .record = match.record,
            .kind = match.record.type,
            .passages = match.context.passages,
            .omitted_context = match.context.omitted,
            .check = match.check,
            .file = match.file,
            .identifier = match.identifier,
            .git = match.git,
        });
        if (match.locations) |locations| try writeFields(writer, .{
            .locations = locations,
            .edited_identifier = match.edited_identifier,
            .omitted_locations = match.omitted_locations,
            .findings = match.findings,
        });
        try writer.endObject();
    }
};

fn writeFields(writer: *std.json.Stringify, fields: anytype) !void {
    inline for (@typeInfo(@TypeOf(fields)).@"struct".field_names) |key| {
        try writer.objectField(key);
        try writer.write(@field(fields, key));
    }
}

const Matches = std.StringArrayHashMapUnmanaged(Match);

pub const Result = struct {
    empty_store: bool = false,
    path: Str,
    line: usize,
    history: history.Trace,
    matches: []Match,
    omitted: usize,
};

const Options = memory.Options;

pub fn recallLine(project: Project, env: *const std.process.Environ.Map, line: source.Line, options: Options) !Result {
    const trace = try history.trace(project, env, line);
    var bases: std.ArrayList(evidence.Baseline) = .empty;
    const result = try sync.query(Result, project, searchRows, .{ project.arena, line, trace, options, &bases });
    const checks = try evidence.assess(project, env, bases.items, options.comparison);
    for (result.matches, checks) |*match, check| match.check = check;
    return result;
}

const Records = struct {
    arena: mem.Allocator,
    rows: metadata.Reader,
    lookup: *sql.sqlite3_stmt,
    replacements: Replacements,
    budget: usize,

    fn init(db: *sql.sqlite3, arena: mem.Allocator, budget: usize) !Records {
        const rows = try metadata.Reader.init(db);
        errdefer rows.deinit();
        const replacements = try ReplacementRows.read(db, arena);
        return .{
            .arena = arena,
            .rows = rows,
            .lookup = try sqlite.prepare(db, "SELECT doc FROM records WHERE id = ?"),
            .replacements = replacements,
            .budget = budget,
        };
    }

    fn deinit(records: Records) void {
        records.rows.deinit();
        _ = sql.sqlite3_finalize(records.lookup);
    }

    fn read(records: Records, id: Str) !Record {
        return records.rows.read(records.arena, try metadata.lookupDoc(records.lookup, id), false);
    }

    fn passage(records: Records, record: Record) !Passage {
        var fallback: ?Passage = null;
        for (record.sections) |section| {
            const fact = ascii.eqlIgnoreCase(section.baseHeading(), "Resolution") or
                ascii.eqlIgnoreCase(section.baseHeading(), "Findings");
            var paragraphs = section.paragraphs();
            while (paragraphs.next()) |text| {
                const fits = section.heading.len + text.len <= records.budget;
                if (fallback == null or (fits and fallback.?.size() > records.budget))
                    fallback = try Passage.fromRecord(records.arena, &record, section.heading, text);
                if (!fits) continue;
                if (fact) return Passage.fromRecord(records.arena, &record, section.heading, text);
                break;
            }
        }
        return fallback orelse Passage.fromRecord(records.arena, &record, "", record.summary.title);
    }

    fn addLink(records: Records, matches: *Matches, link: history.Source) !void {
        const current = records.replacements.forId(link.id);
        for (if (current.len == 0) &[_]Str{link.id} else current) |id| {
            const entry = try matches.getOrPut(records.arena, id);
            if (!entry.found_existing or entry.value_ptr.passage.size() > records.budget) {
                const record = try records.read(id);
                entry.value_ptr.* = .{ .record = record.summary, .passage = try records.passage(record) };
            }
            if (entry.value_ptr.git == null) entry.value_ptr.git = link;
        }
    }

    fn collect(records: Records, db: *sql.sqlite3, query: identifiers.Query, path: Str, candidates: *Candidates, scan: ?*Scan) !void {
        const arena = records.arena;
        var scorer = try ContextQuery.Scorer.init(query.context, try ContextQuery.ftsApi(db));
        defer scorer.deinit();
        const stmt = try sqlite.prepare(db, "SELECT rowid FROM docs WHERE docs MATCH ?");
        defer _ = sql.sqlite3_finalize(stmt);
        try sqlite.bind(stmt, 1, try query.expression());
        const start = candidates.items.len;
        var scanned: usize = 0;
        while (try sqlite.step(stmt)) {
            if (scan) |work| {
                if (scanned == 32) {
                    work.truncated = true;
                    break;
                }
                scanned += 1;
            }
            const doc = sql.sqlite3_column_int64(stmt, 0);
            const record = if (scan) |work| try work.read(records, doc) orelse break else try records.rows.read(arena, doc, false);
            if (Record.isUnapproved(record.summary.status)) continue;
            const current = records.replacements.forId(record.summary.id);
            const budget = if (current.len == 0) records.budget else std.math.maxInt(usize);
            var best = try identifiers.bestPassage(query, &scorer, record, path, budget) orelse continue;
            if (scan) |work| for (work.locations) |at| {
                if (!at.associated(record.files)) continue;
                best.same_file = true;
                if (at.edited and best.kind == .exact) best.edited = true;
                if (best.edited or best.kind != .exact) break;
            };
            if (current.len == 0) try candidates.append(arena, best);
            for (current) |id| {
                const newer = try records.read(id);
                var candidate = best;
                candidate.evidence.via = .{ .id = record.summary.id, .line = best.passage.line };
                candidate.record = newer.summary;
                candidate.passage = try records.passage(newer);
                candidate.fits = candidate.passage.size() <= records.budget;
                try candidates.append(arena, candidate);
            }
        }
        if (scan != null) {
            const hits = candidates.items[start..];
            for (hits) |*candidate| candidate.frequency = hits.len;
        }
    }

    fn addFiles(records: Records, db: *sql.sqlite3, matches: *Matches, paths: []const Str, limit: usize) !usize {
        const arena = records.arena;
        const stmt = try sqlite.prepare(db,
            \\SELECT r.id, r.status, f.path FROM files f JOIN records r ON r.doc = f.doc
            \\WHERE f.path IN (SELECT value FROM json_each(?))
            \\ORDER BY r.kind = 'task', r.updated DESC, r.id, f.path
        );
        defer _ = sql.sqlite3_finalize(stmt);
        try sqlite.bind(stmt, 1, try std.json.Stringify.valueAlloc(arena, paths, .{}));
        var seen: std.StringHashMapUnmanaged(void) = .empty;
        var added: usize = 0;
        while (try sqlite.step(stmt)) {
            if (Record.isUnapproved(try sqlite.optionalColumn(stmt, 1))) continue;
            const original = try sqlite.copyColumn(arena, stmt, 0);
            const current = records.replacements.forId(original);
            for (if (current.len == 0) &[_]Str{original} else current) |id| {
                if (matches.contains(id) or (try seen.getOrPut(arena, id)).found_existing) continue;
                if (seen.count() > limit) continue;
                const record = try records.read(id);
                const primary = try memory.selectPassage(arena, &.loaded(&record), records.budget, null) orelse continue;
                try matches.put(arena, id, .{
                    .record = record.summary,
                    .passage = primary,
                    .file = try sqlite.copyColumn(arena, stmt, 2),
                });
                added += 1;
            }
        }
        return seen.count() - added;
    }

    fn select(records: Records, db: *sql.sqlite3, candidates: Candidates, resolved: history.Trace, options: Options, paths: []const Str, comptime before: anytype) !Selection {
        const arena = records.arena;
        mem.sort(identifiers.Candidate, candidates.items, {}, before);
        var matches: Matches = .empty;
        for (candidates.items) |candidate| {
            const entry = try matches.getOrPut(arena, candidate.record.id);
            if (entry.found_existing) continue;
            entry.value_ptr.* = .{
                .record = candidate.record,
                .passage = candidate.passage,
                .identifier = candidate.evidence,
                .edited_identifier = candidate.edited and candidate.evidence.via == null,
            };
        }
        if (resolved.status == .found) {
            try records.addLink(&matches, .{ .id = resolved.reference.?, .relation = .subject });
            for (resolved.sources) |link| try records.addLink(&matches, link);
        }
        const omitted = if (paths.len > 0) try records.addFiles(db, &matches, paths, options.limit) else 0;
        var remaining = options.max_bytes;
        var selected: std.ArrayList(Match) = .empty;
        for ([_]bool{ true, false }) |linked| {
            for (matches.values()) |*match| {
                if (selected.items.len == options.limit) break;
                if ((match.git != null) != linked or match.passage.size() > remaining) continue;
                match.record = records.replacements.annotate(match.record);
                try selected.append(arena, match.*);
                remaining -= match.passage.size();
            }
        }
        return .{ .matches = selected.items, .omitted = omitted + matches.count() - selected.items.len, .remaining = remaining };
    }
};

const Candidates = std.ArrayList(identifiers.Candidate);
const Selection = struct { matches: []Match, omitted: usize, remaining: usize };

fn searchRows(db: *sql.sqlite3, arena: mem.Allocator, line: source.Line, trace: history.Trace, options: Options, bases: *std.ArrayList(evidence.Baseline)) !Result {
    bases.clearRetainingCapacity();
    const resolved = try history.follow(db, arena, trace);
    const query = try identifiers.Query.parse(arena, line.text);
    var result: Result = .{ .path = line.path, .line = line.number, .history = resolved, .matches = &.{}, .omitted = 0 };
    if (query.names.items.len == 0 and resolved.status != .found) return result;
    const records = try Records.init(db, arena, options.max_bytes);
    defer records.deinit();
    var candidates: Candidates = .empty;
    if (query.names.items.len > 0) try records.collect(db, query, line.path, &candidates, null);
    var selection = try records.select(db, candidates, resolved, options, &.{}, identifiers.Candidate.before);
    result.matches = selection.matches;
    result.omitted = selection.omitted;
    for (result.matches) |*match| {
        const record = try records.read(match.record.id);
        match.context = try .collect(arena, record, match.passage, &selection.remaining, .review);
        try bases.append(arena, try .fromRecord(arena, record));
    }
    return result;
}

const Scan = struct {
    cached: std.AutoHashMapUnmanaged(i64, Record) = .empty,
    remaining: usize = 512,
    bytes: usize = 8 * 1024 * 1024,
    truncated: bool = false,
    locations: []const diff.Location = &.{},

    fn read(scan: *Scan, records: Records, doc: i64) !?Record {
        if (scan.remaining == 0 or scan.bytes == 0) {
            scan.truncated = true;
            return null;
        }
        scan.remaining -= 1;
        const entry = try scan.cached.getOrPut(records.arena, doc);
        if (!entry.found_existing) entry.value_ptr.* = try records.rows.read(records.arena, doc, false);
        scan.bytes -|= entry.value_ptr.text.len;
        return entry.value_ptr.*;
    }
};

const Citation = struct {
    path: Str,
    line: usize,
    side: diff.Side,
    name: Str,
    record_id: Str,
    record_line: usize,
};

const Warning = struct { id: Str, reason: Str };

pub const Review = struct {
    empty_store: bool = false,
    mode: diff.Mode,
    commit: ?diff.Commit,
    history: ?history.Trace,
    files: []const diff.File,
    skipped: diff.Skipped,
    matches: []Match = &.{},
    warnings: []const Warning = &.{},
    omitted: usize = 0,
};

pub fn changes(project: Project, env: *const std.process.Environ.Map, target: diff.Target, options: Options) !Review {
    const snapshot = try diff.read(project, env, target);
    const result: Review = .{
        .mode = snapshot.mode,
        .commit = snapshot.commit,
        .history = if (snapshot.commit) |commit| history.fromSubject(commit.hash, commit.subject) else null,
        .files = snapshot.files,
        .skipped = snapshot.skipped,
    };
    if (snapshot.lines.len == 0 and result.history == null and snapshot.files.len == 0) return result;
    var bases: std.ArrayList(evidence.Baseline) = .empty;
    var review_result = try sync.query(Review, project, reviewRows, .{ project.arena, result, snapshot.lines, options, &bases });
    if (bases.items.len == 0) return review_result;
    var comparison = options.comparison;
    comparison.staged = target == .staged;
    const checks = try evidence.assess(project, env, bases.items, comparison);
    var warnings: std.ArrayList(Warning) = .empty;
    for (review_result.matches, checks) |*match, check| {
        match.check = check;
        if (check.changed) |reason| try warnings.append(project.arena, .{ .id = check.id, .reason = reason });
    }
    review_result.warnings = warnings.items;
    return review_result;
}

const Occurrences = std.StringArrayHashMapUnmanaged(std.ArrayList(diff.Location));
pub const max_review_names = 64;

fn reviewOrder(_: void, a: identifiers.Candidate, b: identifiers.Candidate) bool {
    if (a.fits != b.fits) return a.fits;
    if (a.same_file != b.same_file) return a.same_file;
    if (a.edited != b.edited) return a.edited;
    if (a.kind != b.kind) return @backingInt(a.kind) < @backingInt(b.kind);
    if (a.frequency != b.frequency) return a.frequency < b.frequency;
    if (a.fact != b.fact) return a.fact;
    return identifiers.Candidate.before({}, a, b);
}

fn occurrences(arena: mem.Allocator, lines: []const diff.Line, skipped: *diff.Skipped) !Occurrences {
    var names: Occurrences = .empty;
    var scratch = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer scratch.deinit();
    for (lines) |line| {
        _ = scratch.reset(.retain_capacity);
        const query = try identifiers.Query.forReview(scratch.allocator(), line.text, max_review_names + 1, line.edit);
        for (query.names.items) |name| {
            const raw = query.context.terms.items[name.start].raw;
            if (names.count() >= max_review_names and !names.contains(raw)) {
                skipped.identifiers = true;
                continue;
            }
            const entry = try names.getOrPut(arena, raw);
            if (!entry.found_existing) entry.value_ptr.* = .empty;
            var at = line.at;
            at.edited = name.edited;
            try entry.value_ptr.append(arena, at);
        }
    }
    return names;
}

fn reviewRows(db: *sql.sqlite3, arena: mem.Allocator, initial: Review, lines: []const diff.Line, options: Options, bases: *std.ArrayList(evidence.Baseline)) !Review {
    bases.clearRetainingCapacity();
    var result = initial;
    const names = try occurrences(arena, lines, &result.skipped);
    if (result.history) |trace| result.history = try history.follow(db, arena, trace);
    const resolved = result.history orelse history.Trace{};
    var paths: std.StringArrayHashMapUnmanaged(void) = .empty;
    if (initial.mode != .commit) {
        for (result.files) |file| {
            if (file.skipped != null) continue;
            if (file.old_path) |path| try paths.put(arena, path, {});
            if (file.new_path) |path| try paths.put(arena, path, {});
        }
    }
    if (paths.count() == 0 and names.count() == 0 and resolved.status != .found) return result;
    const records = try Records.init(db, arena, options.max_bytes);
    defer records.deinit();
    var scan: Scan = .{};
    var candidates: Candidates = .empty;
    for (names.keys(), names.values()) |name, locations| {
        const query = try identifiers.Query.identifier(arena, name);
        scan.locations = locations.items;
        try records.collect(db, query, locations.items[0].path, &candidates, &scan);
    }
    result.skipped.candidates = scan.truncated;
    var selection = try records.select(db, candidates, resolved, options, paths.keys(), reviewOrder);
    for (selection.matches) |*match| {
        const record = try records.read(match.record.id);
        try match.cite(arena, names, candidates, record.files);
        match.context = try .collect(arena, record, match.passage, &selection.remaining, if (match.edited_identifier) .edited else .review);
        if (initial.mode != .commit) try bases.append(arena, try .fromRecord(arena, record));
        if (match.record.type != .task or selection.remaining == 0) continue;
        var best: usize = 0;
        for (record.sections) |section| {
            if (!ascii.eqlIgnoreCase(section.baseHeading(), "Findings") or mem.eql(u8, section.heading, match.passage.heading)) continue;
            var paragraphs = section.paragraphs();
            while (paragraphs.next()) |text| {
                if (section.heading.len + text.len > selection.remaining) continue;
                var score: usize = 0;
                var words = mem.tokenizeAny(u8, record.summary.title, " \t.,:()");
                while (words.next()) |word| {
                    if (word.len >= 4 and !ContextQuery.common(word) and ascii.findIgnoreCase(text, word) != null) score += 1;
                }
                if (score > best) {
                    best = score;
                    match.findings = try Passage.fromRecord(arena, &record, section.heading, text);
                }
            }
            if (match.findings) |extra| {
                selection.remaining -= extra.size();
                break;
            }
        }
    }
    result.matches = selection.matches;
    result.omitted = selection.omitted;
    return result;
}

fn search(project: Project, file: Str, number: usize, max_bytes: usize) ![]const Match {
    const line = try source.readLine(project, file, number);
    const options: Options = .{ .max_bytes = max_bytes, .limit = std.math.maxInt(usize) };
    var bases: std.ArrayList(evidence.Baseline) = .empty;
    return (try sync.query(Result, project, searchRows, .{ project.arena, line, history.Trace{}, options, &bases })).matches;
}

test "blame accepts only a full subject prefix and the requested source line" {
    const testing = std.testing;
    const hash = "1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef";
    const header = hash ++ " 44 3 1\nsummary ";
    const suffix = "\nboundary\nfilename old name\n\tvalue\r\n";
    const valid = header ++ "8z90c28yemj8: Use the cache" ++ suffix;
    const blame = history.parseBlame(valid, 3, "value").?;
    try testing.expectEqualStrings(hash, blame.commit);
    try testing.expectEqualStrings("8z90c28yemj8", history.taskReference(blame.subject).?);
    try testing.expect(blame.boundary);
    try testing.expect(history.parseBlame(valid, 4, "value") == null);
    try testing.expect(history.parseBlame(valid, 3, "changed") == null);
    try testing.expect(history.parseBlame(header, 3, "value") == null);
    try testing.expect(history.parseBlame("123abc 44 3 1" ++ suffix, 3, "value") == null);
    inline for (.{ "8z90: Short", "8z90c28yemj8", "8z90c28yemj8x: Long", "s-8z90c28yemj8: Suggestion", "See 8z90c28yemj8: Other" }) |subject| {
        try testing.expect(history.taskReference(history.parseBlame(header ++ subject ++ suffix, 3, "value").?.subject) == null);
    }
}

test "limit the number of distinct compound names from a source line" {
    const testing = std.testing;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    const query = try identifiers.Query.parse(alloc, "oneTwo oneTwo xAxis y_axis fooBar ABCTest HTTPStatus finalName");
    try testing.expectEqual(identifiers.max_names, query.names.items.len);
    try testing.expectEqualStrings("xAxis", query.context.terms.items[query.names.items[1].start].raw);
    try testing.expectEqualStrings("HTTPStatus", query.context.terms.items[query.names.items[5].start].raw);
}

test "only nearby whole words contribute to a prose match" {
    var words = [_]Str{ "queue", "rows", "cache" };
    const count = identifiers.retainNearbyWords("Queue. **Cache** holds too many rows.", &words);
    try std.testing.expectEqualDeep(@as([]const Str, &.{ "rows", "cache" }), words[0..count]);
    try std.testing.expectEqual(0, identifiers.retainNearbyWords("Cache holds far too many rows.", words[0..count]));
    try std.testing.expectEqual(0, identifiers.retainNearbyWords("cache_size and rows", words[0..count]));
}

test "review distinguishes qualified names from longer chains, paths and versions" {
    const testing = std.testing;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const query = try identifiers.Query.forReview(arena.allocator(), "filter_rows +sales.rowid src/db.zig 1.2.3 v1.2 bad..word --use-index=1", 8, null);
    try testing.expectEqual(3, query.names.items.len);
    try testing.expectEqualStrings("sales.rowid", query.context.terms.items[query.names.items[1].start].raw);
    try testing.expectEqualStrings("--use-index", query.context.terms.items[query.names.items[2].start].raw);
    try testing.expect(!identifiers.wholeWord("--use-indexes use-index --use-index-at-start", "--use-index"));
    try testing.expect(identifiers.wholeWord("Run SALES.rowid.", "sales.rowid"));
    try testing.expect(!identifiers.wholeWord("db.sales.rowid sales.rowid.old sales.rowids", "sales.rowid"));
}

test "rank exact names, spelling variants and pairs of whole words in a single passage" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    try project.root.writeFile(io, .{ .sub_path = "code.zig", .data = "const HTTPServerLimit = 3;\r\nconst max_cache_rows = 5;\nconst invoice_rows = 7;" });
    const file = "- FILES: code.zig\n\n";
    _ = try project.createRecord(null, "Common terms", .fact, file ++ "HTTP is sufficient.\n\nThe server is ready.\n\nThe limit changed.\n");
    _ = try project.createRecord(null, "Other code", .fact, file ++ "The max_bytes option controls cache_size and rows.\n");
    const words = try project.createRecord(null, "Keep memory bounded", .fact, file ++ "Earlier attempts failed.\n\n## Findings\n\nThe cache holds too many rows.\n");
    const plan = try project.createRecord(null, "Collect examples", .task, "\n## Next step\n\nMeasure max_cache_rows.\n");
    const variant = try project.createRecord(null, "Related code", .fact, file ++ "Use http_server_limit to cap concurrency.\n");
    const exact = try project.createRecord(null, "Thread count", .fact, "\nThe HTTPServerLimit setting prevents saturation.\n");
    const hits = try search(project, "code.zig", 1, 8000);
    try testing.expectEqual(2, hits.len);
    try testing.expectEqualStrings(exact.id, hits[0].record.id);
    try testing.expectEqualStrings("HTTPServerLimit", hits[0].identifier.?.terms[0]);
    try testing.expectEqualStrings(variant.id, hits[1].record.id);
    try testing.expectEqualStrings("http_server_limit", hits[1].identifier.?.terms[0]);
    const split = try search(project, "code.zig", 2, 8000);
    try testing.expectEqual(2, split.len);
    try testing.expectEqualStrings(words.id, split[0].record.id);
    try testing.expectEqualStrings(plan.id, split[1].record.id);
    try testing.expectEqualStrings("max_cache_rows", split[0].identifier.?.name);
    try testing.expectEqualDeep(@as([]const Str, &.{ "cache", "rows" }), split[0].identifier.?.terms);
    try testing.expectEqualStrings("Findings", split[0].passage.heading);
    try testing.expectEqualStrings("The cache holds too many rows.", split[0].passage.text);
    try testing.expectEqual(13, split[0].passage.line);
    try testing.expectEqual(0, (try search(project, "code.zig", 3, 8000)).len);
}

test "lines without compound identifiers match whole dotted calls and quoted commands" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    try project.root.writeFile(io, .{ .sub_path = "code", .data = "let data = store.read(key);\nrun(\"list-files\");\nstore.count(key);\nlist-files\nstore.read(max_rows);" });
    const note = try project.createRecord(null, "Call and command", .fact, "\nUse Store.read with list-files.\n");
    _ = try project.createRecord(null, "Unrelated", .fact, "\nRestore.read and list-files-all differ. Store count and list files.\n");
    for ([_]Str{ "store.read", "list-files" }, 1..) |name, line| {
        const hits = try search(project, "code", line, 8000);
        try testing.expectEqual(1, hits.len);
        try testing.expectEqualStrings(note.id, hits[0].record.id);
        try testing.expectEqualStrings(name, hits[0].identifier.?.name);
    }
    for (3..6) |line| try testing.expectEqual(0, (try search(project, "code", line, 8000)).len);
}

test "line evidence follows current replacements, orders ties and shares one byte budget" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    const alloc = project.arena;
    try project.root.writeFile(io, .{ .sub_path = "code", .data = "flushCache();" });
    const old = try project.createRecord(null, "Original", .fact, "\nUse flushCache before every write.\n");
    const middle = try project.createRecord(null, "Intermediate", .fact, try alloc.print("- QUALIFIES: {s}+supersedes\n\nAnother plan.\n", .{old.id}));
    const current = try project.createRecord(null, "Latest", .fact, try alloc.print("- QUALIFIES: {s}+supersedes\n\nWait until shutdown.\n", .{middle.id}));
    const body = "Call flushCache on exit.";
    const record = "# Stable\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n\n## Findings\n\n" ++ body ++ "\n";
    for ([_]Str{ "bbbbbbbbbbbb", "aaaaaaaaaaaa" }) |id| _ = try project.publish(null, id, try TestProject.published(project.arena, id, record));
    const hits = try search(project, "code", 1, 8000);
    try testing.expectEqual(3, hits.len);
    try testing.expectEqualStrings("aaaaaaaaaaaa", hits[0].record.id);
    try testing.expectEqualStrings("bbbbbbbbbbbb", hits[1].record.id);
    try testing.expectEqualStrings(current.id, hits[2].record.id);
    try testing.expectEqualStrings(old.id, hits[2].identifier.?.via.?.id);
    try testing.expectEqualStrings("Wait until shutdown.", hits[2].passage.text);
    try testing.expectEqualDeep(hits, try search(project, "code", 1, 8000));
    const size = "Findings".len + body.len;
    const one = try search(project, "code", 1, size);
    try testing.expectEqual(1, one.len);
    try testing.expectEqualStrings(hits[0].record.id, one[0].record.id);
    try testing.expectEqual(0, (try search(project, "code", 1, 1)).len);
    try testing.expectEqual(0, (try search(project, "code", 1, 0)).len);
}

test "retain exact names with short or repeated parts" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    try project.root.writeFile(io, .{ .sub_path = "code", .data = "xAxis\nrow_row\nrows_in\nloading" });
    _ = try project.createRecord(null, "Generic", .fact, "\nA row appears in multiple rows. The axis has no label.\n");
    _ = try project.createRecord(null, "Precise", .fact, "\nReverse xAxis to change direction.\n");
    try testing.expectEqual(1, (try search(project, "./code", 1, 8000)).len);
    for (2..5) |line| try testing.expectEqual(0, (try search(project, "code", line, 8000)).len);
}

const std = @import("std");
const mem = std.mem;
const Project = @import("../storage/Project.zig");
const git = @import("../storage/verification.zig");
const Str = []const u8;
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
    const message = try git.boundedGit(project, env, &.{
        "git",                           "show",             "-s",     "--no-show-signature", "--no-notes", "--no-ext-diff", "--no-textconv",
        "--format=%H%x00%P%x00%s%x00%b", "--end-of-options", revision, "--",
    }, 1024 * 1024) orelse return error.UnknownCommit;
    var fields = mem.splitScalar(u8, message, 0);
    const hash = git.commitHash(fields.first()) orelse return error.UnknownCommit;
    if (!mem.eql(u8, value, "HEAD") and !std.ascii.startsWithIgnoreCase(hash, value)) return error.UnknownCommit;
    var parents = mem.tokenizeScalar(u8, fields.next() orelse return error.InvalidPatch, ' ');
    const parent = parents.next();
    if (parent) |id| if (id.len != hash.len or git.commitHash(id) == null) return error.InvalidPatch;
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
    const inside = try git.runGit(project, env, &.{ "git", "rev-parse", "--is-inside-work-tree" }, 32) orelse return error.NoGitWorkTree;
    if (!mem.eql(u8, mem.trimEnd(u8, inside, "\r\n"), "true")) return error.NoGitWorkTree;
    var snapshot: Snapshot = .{ .mode = target };
    var args: std.ArrayList(Str) = .empty;
    try args.appendSlice(arena, &.{ "git", "-c", "core.fsmonitor=false", "-c", "diff.autoRefreshIndex=false" });
    if (target == .commit) {
        const commit = try readCommit(project, env, target.commit);
        snapshot.commit = commit;
        if (commit.parent == null) {
            const shallow = try git.runGit(project, env, &.{ "git", "rev-parse", "--is-shallow-repository" }, 32) orelse return error.GitDiffFailed;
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
    const output = git.boundedGit(project, env, args.items, 8 * 1024 * 1024) catch |err| switch (err) {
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

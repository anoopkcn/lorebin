const std = @import("std");
const mem = std.mem;
const Record = @import("../model/Record.zig");
const Standing = Record.Standing;
const Replacements = @import("../engine/Replacements.zig");
const Doctor = @import("Doctor.zig");
const Project = @import("Project.zig");
const git = @import("verification.zig");
const Str = []const u8;
const Env = *const std.process.Environ.Map;
const Files = std.StringArrayHashMapUnmanaged(Str);

pub const Status = enum { current, pending, committed, unavailable };

pub fn check(d: *Doctor, env: Env) !Status {
    var scratch = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer scratch.deinit();
    var p = d.project;
    p.arena = scratch.allocator();
    const before = d.issues.items.len;
    return compare(p, env, d) catch |err| {
        d.issues.shrinkRetainingCapacity(before);
        return switch (err) {
            error.OutOfMemory, error.Canceled => return err,
            else => .unavailable,
        };
    };
}

fn compare(p: Project, env: Env, d: *Doctor) !Status {
    const output = try git.runGit(p, env, &.{ "git", "rev-parse", "--git-path", "MERGE_HEAD", "--revs-only", "HEAD", "HEAD^1", "HEAD^2", "HEAD^3" }, 8192) orelse return .current;
    var lines = mem.tokenizeAny(u8, output, "\r\n");
    const path = lines.next() orelse return .current;
    const head = git.commitHash(lines.next() orelse return .current) orelse return .unavailable;
    const pending = p.root.readFileAlloc(p.io, path, p.arena, .limited(512)) catch |err| switch (err) {
        error.FileNotFound => null,
        else => return err,
    };
    const left = if (pending != null) head else lines.next() orelse return .current;
    const right = if (pending) |text| git.commitHash(mem.trimEnd(u8, text, "\r\n")) orelse return .unavailable else lines.next() orelse return .current;
    if (pending == null and lines.next() != null) return .unavailable;
    if (pending == null) {
        const changes = try git.runGit(p, env, &.{ "git", "-c", "core.fsmonitor=false", "status", "--porcelain=v1", "--no-renames", "-z", "--", ".lorebin/id", ".lorebin/records" }, 8192) orelse return .unavailable;
        if (changes.len != 0) return .current;
    }
    const bases = try git.runGit(p, env, &.{ "git", "merge-base", "--all", left, right }, 256) orelse return .unavailable;
    const base = git.commitHash(mem.trimEnd(u8, bases, "\r\n")) orelse return .unavailable;
    var trees: [3]Files = @splat(.empty);
    var blobs: Files = .empty;
    for ([_]Str{ base, left, right }, &trees) |commit, *tree| {
        const listing = try git.runGit(p, env, &.{ "git", "ls-tree", "-rz", commit, "--", ".lorebin/id", ".lorebin/records" }, 8 * 1024 * 1024) orelse return .unavailable;
        var entries = mem.tokenizeScalar(u8, listing, 0);
        while (entries.next()) |entry| {
            const meta, const name = mem.cutScalar(u8, entry, '\t') orelse return .unavailable;
            const key = if (mem.eql(u8, name, ".lorebin/id")) "id" else blk: {
                const relative = mem.cutPrefix(u8, name, ".lorebin/records/") orelse continue;
                const id = mem.cutSuffix(u8, relative, "/RECORD.md") orelse continue;
                if (!Project.isId(id)) return .unavailable;
                break :blk id;
            };
            const hash = git.commitHash(mem.cutPrefix(u8, meta, "100644 blob ") orelse return .unavailable) orelse return .unavailable;
            try tree.put(p.arena, key, hash);
            try blobs.put(p.arena, hash, "");
        }
        if (!tree.contains("id")) return .unavailable;
    }
    try readBlobs(p, env, &blobs);
    var views: [3]View = undefined;
    var parsed: std.StringHashMapUnmanaged(*const Record) = .empty;
    for (&views, trees) |*view, tree| {
        const project_id = blobs.get(tree.get("id").?).?;
        if (!mem.eql(u8, mem.trimEnd(u8, project_id, "\r\n"), p.id)) return .unavailable;
        view.* = .{};
        for (tree.keys(), tree.values()) |id, hash| {
            if (!Project.isId(id)) continue;
            const slot = try parsed.getOrPut(p.arena, hash);
            if (!slot.found_existing or !mem.eql(u8, slot.value_ptr.*.summary.id, id)) {
                const bytes = blobs.get(hash).?;
                const rec = try p.arena.create(Record);
                rec.* = try Record.parseHistory(p.arena, id, bytes, try Record.revision(p.arena, bytes), .empty);
                slot.value_ptr.* = rec;
            }
            try view.records.put(p.arena, id, slot.value_ptr.*);
        }
        view.history = try Replacements.fromRecords(p.arena, view.records);
    }
    try checkChanges(d, p.arena, views);
    return if (pending != null) .pending else .committed;
}

fn readBlobs(p: Project, env: Env, blobs: *Files) !void {
    const io = p.io;
    const local = try git.gitEnvironment(p, env);
    var child = try std.process.spawn(io, .{
        .argv = &.{ "git", "cat-file", "--batch" },
        .cwd = .{ .dir = p.root },
        .environ_map = &local,
        .stdin = .pipe,
        .stdout = .pipe,
        .stderr = .ignore,
    });
    defer child.kill(io);
    var buffers: std.Io.File.MultiReader.Buffer(1) = undefined;
    var stream: std.Io.File.MultiReader = undefined;
    stream.init(p.arena, io, buffers.toStreams(), &.{child.stdout.?});
    defer stream.deinit();
    const reader = stream.reader(0);
    const timeout: std.Io.Timeout = .{ .duration = .{ .clock = .awake, .raw = .fromSeconds(3) } };
    var remaining: usize = 16 * 1024 * 1024;
    for (blobs.keys(), blobs.values()) |hash, *data| {
        var request: [65]u8 = undefined;
        try child.stdin.?.writeStreamingAll(io, try std.fmt.bufPrint(&request, "{s}\n", .{hash}));
        const end = while (true) {
            if (mem.findScalar(u8, reader.buffered(), '\n')) |end| break end;
            if (reader.bufferedLen() > 128) return error.InvalidObject;
            try stream.fill(4096, timeout);
        };
        const line = mem.cutPrefix(u8, reader.buffered()[0..end], hash) orelse return error.InvalidObject;
        const len = try std.fmt.parseUnsigned(usize, mem.cutPrefix(u8, line, " blob ") orelse return error.InvalidObject, 10);
        if (len > remaining) return error.GitOutputTooLong;
        remaining -= len;
        reader.toss(end + 1);
        while (reader.bufferedLen() <= len) try stream.fill(4096, timeout);
        if (reader.buffered()[len] != '\n') return error.InvalidObject;
        data.* = try p.arena.dupe(u8, reader.buffered()[0..len]);
        reader.toss(len + 1);
    }
    child.stdin.?.close(io);
    child.stdin = null;
    if (!(try child.wait(io)).success()) return error.InvalidObject;
}

const View = struct {
    records: Replacements.Records = .empty,
    history: Replacements = .{},

    fn current(v: View, id: Str) ?*const Record {
        const rec = v.records.get(id) orelse return null;
        if (!v.history.isLatest(id) or rec.summary.disposition != null or Record.isUnapproved(rec.summary.status)) return null;
        return rec;
    }

    fn contrary(v: View, arena: mem.Allocator, id: Str) !bool {
        const fact = v.current(id) orelse return false;
        if (fact.summary.type != .fact) return false;
        for (fact.actions) |action| {
            if (!mem.eql(u8, action.action, "assess") or Standing.withdrawn(fact.actions, action.id)) continue;
            const note = v.current(Standing.pin(action.get("note").?).?.id) orelse continue;
            if (note.summary.type != .note) continue;
            const result = try Standing.inspect(arena, .fromRecord(fact.*, false), action, false, .fromRecord(note.*, false), false, &.{});
            if (result.judgment == .contrary and result.standing == .current and result.applicability == .here) return true;
        }
        return false;
    }
};

fn checkChanges(d: *Doctor, arena: mem.Allocator, views: [3]View) !void {
    const original, const left, const right = views;
    var groups: std.StringArrayHashMapUnmanaged(std.ArrayList(Str)) = .empty;
    for (left.records.keys(), left.records.values()) |id, a| {
        if (original.records.contains(id)) continue;
        const b = right.records.get(id) orelse continue;
        if (!mem.eql(u8, a.summary.revision, b.summary.revision)) {
            try d.add(.{ .id = try d.project.arena.dupe(u8, id), .kind = .divergent_edit, .reason = "Both branches introduced different records under the same ID" });
        }
    }
    for (original.records.keys(), original.records.values()) |id, rec| {
        if (rec.summary.type == .fact and original.current(id) != null) {
            const key = try Doctor.comparisonKey(arena, rec.domain(), rec.summary.title);
            const group = try groups.getOrPutValue(arena, key, .empty);
            try group.value_ptr.append(arena, id);
        }
        const a = left.records.get(id);
        const b = right.records.get(id);
        if (changed(rec, a) and changed(rec, b) and (a != null or b != null)) {
            var p = d.project;
            p.arena = arena;
            const reason: ?Str = if (a == null or b == null)
                "One branch edited a record that the other branch deleted"
            else if (!d.records.contains(id))
                "The merge removed a record that both branches edited"
            else if (changed(a.?, b))
                try compareTimelines(arena, rec, a.?, b.?, try p.read(id))
            else
                null;
            if (reason) |text| try d.add(.{ .id = try d.project.arena.dupe(u8, id), .kind = .divergent_edit, .reason = text });
        }
        const current = d.records.get(id) orelse continue;
        if (current.domain.kind != .fact or current.inactive or !d.history.isLatest(id) or !rec.hasAssessments()) continue;
        for (d.assessments.get(id) orelse &.{}) |row| {
            if (row.judgment == .contrary and row.standing == .current and row.applicability == .here) break;
        } else {
            if (try original.contrary(arena, id) and try left.contrary(arena, id) and try right.contrary(arena, id)) {
                try d.add(.{ .id = try d.project.arena.dupe(u8, id), .kind = .lost_evidence, .reason = "Both branches retained contrary evidence. No contrary assessment still applies here." });
            }
        }
    }
    for (groups.values()) |group| {
        if (group.items.len < 2) continue;
        var a = false;
        var b = false;
        for (group.items) |id| {
            a = a or left.current(id) != null;
            b = b or right.current(id) != null;
            if (d.records.get(id)) |rec| if (!rec.unapproved and !rec.inactive and d.history.isLatest(id)) break;
        } else {
            if (!a or !b) continue;
            const ids = try d.project.arena.alloc(Str, group.items.len);
            for (ids, group.items) |*dest, id| dest.* = try d.project.arena.dupe(u8, id);
            try d.add(.{ .id = ids[0], .related = ids[1..], .kind = .lost_claim, .reason = "Each branch kept a matching fact. The merge leaves none of those facts current." });
        }
    }
}

fn changed(original: *const Record, other: ?*const Record) bool {
    return !mem.eql(u8, original.summary.revision, (other orelse return true).summary.revision);
}

fn compareTimelines(arena: mem.Allocator, base: *const Record, left: *const Record, right: *const Record, combined: Record) !?Str {
    var original: std.StringHashMapUnmanaged(Str) = .empty;
    var merged: std.StringHashMapUnmanaged(Str) = .empty;
    for (base.actions) |action| try original.put(arena, action.id, try action.encode(arena));
    for (combined.actions) |action| try merged.put(arena, action.id, try action.encode(arena));
    for ([_]*const Record{ left, right }) |parent| {
        for (parent.actions) |action| {
            const saved = merged.get(action.id) orelse return "A timeline action from one branch is missing after the merge";
            const proposed = try action.encode(arena);
            if (mem.eql(u8, saved, proposed) or mem.eql(u8, original.get(action.id) orelse "", proposed)) continue;
            return "The merged timeline differs from an action changed on one branch";
        }
    }
    return null;
}

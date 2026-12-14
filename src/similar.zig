const std = @import("std");
const mem = std.mem;
const Io = std.Io;
const Project = @import("Project.zig");
const Registry = @import("Registry.zig");
const index = @import("index.zig");
const List = @import("List.zig");
const diagnostic = @import("terminal.zig").diagnostic;
const Str = []const u8;

pub const Request = struct {
    query: index.SimilarQuery,
    limit: ?usize,
    external: ?Project = null,
};

const Location = struct {
    root: Str,
    branch: ?Str = null,
    checked: bool = false,

    fn checkBranch(loc: *Location, arena: mem.Allocator, io: Io) void {
        if (loc.checked) return;
        loc.checked = true;
        const result = std.process.run(arena, io, .{
            .argv = &.{ "git", "-C", loc.root, "symbolic-ref", "--quiet", "HEAD" },
            .stdout_limit = .limited(4096),
            .timeout = .{ .duration = .{ .clock = .awake, .raw = .fromSeconds(3) } },
        }) catch return;
        if (result.term.success()) loc.branch = mem.cutPrefix(u8, mem.trimEnd(u8, result.stdout, "\r\n"), "refs/heads/");
    }

    pub fn jsonStringify(loc: Location, writer: *std.json.Stringify) !void {
        try writer.write(.{ .root = loc.root, .branch = loc.branch });
    }
};

const Revision = struct {
    hit: index.SimilarMatch,
    locations: std.ArrayList(*Location) = .empty,

    pub fn jsonStringify(rev: Revision, writer: *std.json.Stringify) !void {
        const h = rev.hit;
        try writer.write(.{
            .revision = h.revision.?,
            .title = h.title,
            .type = h.type,
            .status = h.status,
            .reasons = h.reasons,
            .locations = rev.locations.items,
        });
    }
};

const Match = struct {
    project: struct { id: ?Str, local: bool },
    best: index.SimilarMatch,
    revisions: std.ArrayList(Revision) = .empty,

    fn stronger(a: index.SimilarMatch, b: index.SimilarMatch) bool {
        if (a.priority != b.priority) return @backingInt(a.priority) < @backingInt(b.priority);
        return a.score > b.score;
    }

    fn before(_: void, a: Match, b: Match) bool {
        if (stronger(a.best, b.best)) return true;
        if (stronger(b.best, a.best)) return false;
        return mem.lessThan(u8, a.best.id, b.best.id);
    }

    pub fn jsonStringify(m: Match, writer: *std.json.Stringify) !void {
        const h = m.best;
        try writer.write(.{
            .id = h.id,
            .title = h.title,
            .type = h.type,
            .status = h.status,
            .scope = if (h.suggestion != null) @as(Str, "inbox") else "record",
            .reasons = h.reasons,
            .project = m.project,
            .revisions = m.revisions.items,
        });
    }

    pub fn print(m: Match, arena: mem.Allocator, list: *List) !void {
        const h = m.best;
        if (h.suggestion) |s| {
            try list.suggestion(s.*, .inbox, .brief);
        } else {
            try list.recordTitle(h.id, h.type, h.status, h.title);
        }
        if (m.project.id) |id| try list.idField("Project", id);
        try list.field("Matched", try mem.join(arena, ", ", h.reasons));
        if (h.suggestion == null and h.type != .task) {
            if (h.status) |status| try list.field("Status", status);
        }
        for (m.revisions.items) |rev| {
            for (rev.locations.items) |loc| {
                const label = if (loc.branch) |branch| try arena.print("{s} ({s})", .{ loc.root, branch }) else loc.root;
                try list.field("Checkout", label);
            }
        }
    }
};

const Skipped = struct { project: ?Str, root: ?Str, reason: Str };
pub const Result = struct { matches: []const Match, skipped: []const Skipped };

const Collector = struct {
    arena: mem.Allocator,
    query: index.SimilarQuery,
    matches: std.ArrayList(Match) = .empty,
    skipped: std.ArrayList(Skipped) = .empty,

    fn skip(c: *Collector, id: ?Str, root: ?Str, err: anyerror) !void {
        if (err == error.OutOfMemory) return err;
        try c.skipped.append(c.arena, .{ .project = id, .root = root, .reason = @errorName(err) });
        const reason = switch (err) {
            error.RegistryUnavailable => "registry unavailable",
            else => @errorName(err),
        };
        diagnostic(.yellow, "Incomplete results for {s} ({s}).", .{ root orelse id orelse "local project", reason });
    }

    fn collect(c: *Collector, p: Project, inbox: ?Registry, local: bool) !void {
        const hits = index.similar(p, inbox, c.query) catch |err| {
            if (local) return err;
            return c.skip(p.id, p.path, err);
        };
        const loc = try c.arena.create(Location);
        loc.* = .{ .root = p.path };
        for (hits) |hit| {
            const m = try c.matches.addOne(c.arena);
            m.* = .{ .project = .{ .id = p.id, .local = local }, .best = hit };
            if (hit.suggestion == null) {
                var rev: Revision = .{ .hit = hit };
                try rev.locations.append(c.arena, loc);
                try m.revisions.append(c.arena, rev);
            }
        }
    }
};

pub fn find(init: std.process.Init, current: ?Project, registry: ?Registry, request: Request) !Result {
    const arena = init.arena.allocator();
    var c: Collector = .{ .arena = arena, .query = request.query };
    if (request.external) |p| {
        try c.collect(p, null, false);
    } else {
        const p = current.?;
        try c.collect(p, registry, true);
        if (p.id != null and registry == null) try c.skip(p.id, p.path, error.RegistryUnavailable);
    }
    mem.sort(Match, c.matches.items, {}, Match.before);
    const matches = c.matches.items[0..@min(request.limit orelse 10, c.matches.items.len)];
    for (matches) |m| {
        for (m.revisions.items) |rev| {
            for (rev.locations.items) |loc| loc.checkBranch(arena, init.io);
        }
    }
    return .{ .matches = matches, .skipped = c.skipped.items };
}

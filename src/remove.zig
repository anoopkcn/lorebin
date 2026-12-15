const std = @import("std");
const mem = std.mem;
const Catalog = @import("Catalog.zig");
const Project = @import("Project.zig");
const source = @import("source.zig");
const sync = @import("sync.zig");
const diagnostic = @import("terminal.zig").diagnostic;
const Str = []const u8;

const Reference = struct { id: ?Str, path: Str, line: usize };

pub const Report = struct {
    id: Str,
    title: Str,
    revision: Str,
    dry_run: bool,
    removed: bool = false,
    references: []const Reference,
    attachments: []const Str = &.{},

    pub fn blocked(report: Report) bool {
        return report.references.len != 0 or report.attachments.len != 0;
    }
};

pub fn run(project: Project, ref: Str, id: Str, revision: ?Str, dry_run: bool) !Report {
    const io = project.io;
    const arena = project.arena;
    const records = project.records orelse return error.MissingRecord;
    const guard = try project.lockWrite(null);
    defer guard.close(io);
    if (!try project.hasRecord(id)) return error.MissingRecord;
    const lock = try project.lockWrite(id);
    defer lock.close(io);
    const writer = if (dry_run) null else try sync.Save.begin(project);
    defer if (writer) |w| w.close();
    errdefer if (writer) |w| w.clearMarker() catch {};

    const catalog = try Catalog.load(project);
    const summary = (catalog.records.getPtr(id) orelse return error.MissingRecord).summary;
    if (revision) |expected| {
        if (!mem.eql(u8, summary.revision, expected)) return error.StaleRevision;
    }
    if (!Project.isId(ref)) {
        for (catalog.records.values()) |item| {
            const s = item.summary;
            const matches = mem.startsWith(u8, s.id, ref) or mem.eql(u8, s.slug orelse "", ref);
            if (matches != mem.eql(u8, s.id, id)) {
                diagnostic(.red, "Reference '{s}' changed or is ambiguous. Run 'lorebin sync' and check the full ID.", .{ref});
                return error.Ambiguous;
            }
        }
    }
    const qualified = if (project.id) |key| try arena.print("{s}/{s}", .{ key, id }) else null;
    const hits = try source.scan(project, .{ .ref = .{ .id = id, .qualified = qualified, .catalog = catalog } });
    var references: std.ArrayList(Reference) = .empty;
    for (hits) |hit| {
        if (mem.eql(u8, hit.id orelse "", id)) continue;
        try references.append(arena, .{ .id = hit.id, .path = hit.path, .line = hit.line });
    }
    var report: Report = .{
        .id = id,
        .title = summary.title,
        .revision = summary.revision,
        .dry_run = dry_run,
        .references = references.items,
    };
    {
        const dir = try records.openDir(io, id, .{ .iterate = true, .follow_symlinks = false });
        defer dir.close(io);
        var attachments: std.ArrayList(Str) = .empty;
        var iter = dir.iterate();
        while (try iter.next(io)) |entry| {
            if (!mem.eql(u8, entry.name, "RECORD.md"))
                try attachments.append(arena, try arena.dupe(u8, entry.name));
        }
        report.attachments = attachments.items;
        if (dry_run or report.blocked()) {
            if (writer) |w| try w.clearMarker();
            return report;
        }
        if (!mem.eql(u8, (try project.read(id)).summary.revision, summary.revision)) return error.StaleRevision;
        try dir.deleteFile(io, "RECORD.md");
    }
    report.removed = true;
    records.deleteDir(io, id) catch |err| {
        diagnostic(.yellow, "Removed {s}, but could not delete its directory ({t}).", .{ id, err });
    };
    writer.?.finish(.{ .remove = id }) catch |err| {
        diagnostic(.yellow, "Removed {s}, but the index update failed ({t}). Run 'lorebin sync' to retry.", .{ id, err });
    };
    return report;
}

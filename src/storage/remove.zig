const std = @import("std");
const mem = std.mem;
const Catalog = @import("Catalog.zig");
const Project = @import("Project.zig");
const source = @import("../search/source.zig");
const sync = @import("../search/sync.zig");
const diagnostic = @import("../model/diagnostics.zig").diagnostic;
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
    const guard = if (dry_run and project.readOnly()) null else try project.lockWrite(null);
    defer if (guard) |file| file.close(io);
    if (!try project.hasRecord(id)) return error.MissingRecord;
    const lock = if (dry_run and project.readOnly()) null else try project.lockWrite(id);
    defer if (lock) |file| file.close(io);
    const writer = if (dry_run) null else try sync.Save.begin(project);
    defer if (writer) |w| w.close();
    errdefer if (writer) |w| w.clearMarker() catch {};

    var scan: source.Scan = .{
        .id = id,
        .qualified = try arena.print("{s}/{s}", .{ project.id, id }),
        .locations_only = true,
    };
    var found: ?struct { title: Str, revision: Str } = null;
    const alias = !Project.isId(ref);
    var ambiguous = false;
    {
        var batches = try Catalog.Batches.init(project);
        defer batches.deinit();
        while (try batches.next(.catalog)) |batch| {
            for (batch) |item| {
                const s = item.record.summary;
                const target = mem.eql(u8, s.id, id);
                if (alias) {
                    const matches = mem.startsWith(u8, s.id, ref) or mem.eql(u8, s.slug orelse "", ref);
                    if (matches != target) ambiguous = true;
                }
                if (target) {
                    found = .{ .title = try arena.dupe(u8, s.title), .revision = try arena.dupe(u8, s.revision) };
                } else try scan.record(arena, item.record);
            }
        }
    }
    const summary = found orelse return error.MissingRecord;
    if (revision) |expected| {
        if (!mem.eql(u8, summary.revision, expected)) return error.StaleRevision;
    }
    if (ambiguous) {
        diagnostic(.red, "Reference '{s}' changed or is ambiguous. Run 'lorebin sync' and check the full ID.", .{ref});
        return error.Ambiguous;
    }
    const hits = try scan.finish(project);
    const references = try arena.alloc(Reference, hits.len);
    for (hits, references) |hit, *reference| {
        reference.* = .{ .id = hit.id, .path = hit.path, .line = hit.line };
    }
    var report: Report = .{
        .id = id,
        .title = summary.title,
        .revision = summary.revision,
        .dry_run = dry_run,
        .references = references,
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

test "removal rechecks the target, alias, references and attachments after preview" {
    const testing = std.testing;
    var tmp: @import("../testing/TestProject.zig") = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const records = project.records.?;
    const io = project.io;
    const git = try std.process.run(project.arena, io, .{ .argv = &.{ "git", "init", "-q" }, .cwd = .{ .dir = project.root } });
    try testing.expect(git.term.success());
    const id = "000000000001";
    const TestProject = @import("../testing/TestProject.zig");
    const record = try project.publish(null, id, try TestProject.published(project.arena, id, "# First\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n- SLUG: first\n\n" ++ id ++ "\n"));
    const preview = try run(project, "first", id, record.revision, true);
    try testing.expect(!preview.blocked());
    const other = "zzzzzzzzzzzz";
    const path = other ++ "/RECORD.md";
    const header = "# Other\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n";
    try records.createDir(io, other, .default_dir);
    try records.writeFile(io, .{ .sub_path = path, .data = "# Broken\n" });
    try testing.expectError(error.InvalidRecord, run(project, "first", id, preview.revision, false));
    try records.writeFile(io, .{ .sub_path = path, .data = try TestProject.published(project.arena, other, header ++ "- SLUG: first\n") });
    try testing.expectError(error.Ambiguous, run(project, "first", id, preview.revision, false));
    try records.writeFile(io, .{ .sub_path = path, .data = try TestProject.published(project.arena, other, header ++ "\nSee " ++ id ++ "\n") });
    try records.writeFile(io, .{ .sub_path = id ++ "/attachment", .data = "keep" });
    const padding: [8188]u8 = @splat(' ');
    try project.root.writeFile(io, .{ .sub_path = "new file", .data = &padding ++ id });
    const blocked = try run(project, "first", id, preview.revision, false);
    try testing.expect(!blocked.removed);
    try testing.expectEqual(2, blocked.references.len);
    try testing.expectEqualStrings(other, blocked.references[0].id.?);
    try testing.expectEqualStrings("new file", blocked.references[1].path);
    try testing.expectEqualStrings("attachment", blocked.attachments[0]);
    _ = try project.update(null, id, null, &.{.{ .title = "Later" }});
    try testing.expectError(error.StaleRevision, run(project, "first", id, preview.revision, false));
    try testing.expect(try project.hasRecord(id));
}

test "a pending removal survives a new reference and can be replayed once it clears" {
    const testing = std.testing;
    const State = @import("State.zig");
    const recover = @import("../Queue.zig").recover;
    var tmp: @import("../testing/TestProject.zig") = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const record = try project.createRecord(null, "Target", .fact, "");
    const preview = try run(project, record.id, record.id, record.revision, true);
    try testing.expect(!preview.blocked());
    {
        const state = try State.open(project);
        defer state.close();
        const intent = try state.encode(.{ .id = preview.id, .base = preview.revision, .body = null });
        try state.write("INSERT INTO intent VALUES(1,?)", .{intent});
    }
    const other = try project.createRecord(null, record.id, .note, "");
    const state = try State.open(project);
    defer state.close();
    try testing.expectError(error.PendingConflict, recover(state, null));
    try testing.expect(try project.hasRecord(record.id));
    _ = try project.update(null, other.id, null, &.{.{ .title = "No reference" }});
    try recover(state, null);
    try recover(state, null);
    try testing.expect(!try project.hasRecord(record.id));
    try testing.expect(try state.get("SELECT body FROM intent", .{}) == null);
}

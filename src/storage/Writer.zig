const Writer = @This();
const std = @import("std");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const State = @import("State.zig");
const Project = @import("Project.zig");
const Record = @import("../model/Record.zig");
const Registry = @import("Registry.zig");
const Reply = @import("../protocol.zig").Reply;
const Decision = @import("../engine/Eligibility.zig");
const Catalog = @import("Catalog.zig");
const source = @import("../search/source.zig");
const sync = @import("../search/sync.zig");
const diagnostic = @import("../model/diagnostics.zig").diagnostic;
const Command = @import("../engine/Command.zig");
const Str = []const u8;
const Revision = Record.RecordRevision;
const eq = sqlite.eq;
pub const Authority = Decision.Authority;
pub const Intent = struct { id: Str, base: ?Revision, body: ?Str, ref: ?Str = null };

pub const Removal = struct {
    const Reference = struct { id: ?Str, path: Str, line: usize };

    pub const Report = struct {
        id: Str,
        title: Str,
        revision: Str,
        dry_run: bool,
        removed: bool = false,
        references: []const Reference,
        attachments: []const Str = &.{},
        replaces: []const Str = &.{},

        pub fn blocked(report: Report) bool {
            return report.references.len != 0 or report.replaces.len != 0;
        }
    };

    pub fn run(project: Project, ref: Str, id: Str, revision: ?Str, dry_run: bool) !Report {
        const io = project.io;
        const arena = project.arena;
        const records = project.records orelse return error.MissingRecord;
        const guard_lock = if (dry_run and project.readOnly()) null else try project.lockWrite(null);
        defer if (guard_lock) |file| file.close(io);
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
                    const target = eq(s.id, id);
                    if (alias) {
                        const matches = std.mem.startsWith(u8, s.id, ref) or eq(s.slug orelse "", ref);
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
            if (!eq(summary.revision, expected)) return error.StaleRevision;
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
                if (!eq(entry.name, "RECORD.md"))
                    try attachments.append(arena, try arena.dupe(u8, entry.name));
            }
            report.attachments = attachments.items;
            if (dry_run or report.blocked()) {
                if (writer) |w| try w.clearMarker();
                return report;
            }
            if (!eq((try project.read(id)).summary.revision, summary.revision)) return error.StaleRevision;
            try dir.deleteFile(io, "RECORD.md");
        }
        report.removed = true;
        deleteFiles(project, id);
        writer.?.finish(.{ .remove = id }) catch |err| {
            diagnostic(.yellow, "Removed {s}, but the index update failed ({t}). Run 'lorebin sync' to retry.", .{ id, err });
        };
        return report;
    }

    fn deleteFiles(project: Project, id: Str) void {
        const records = project.records orelse return;
        records.deleteTree(project.io, id) catch |err| {
            diagnostic(.yellow, "Removed {s}, but could not delete everything in .lorebin/records/{s} ({t}).", .{ id, id, err });
        };
    }
};

state: State,
registry: ?Registry,

pub fn init(state: State, registry: ?Registry) Writer {
    return .{ .state = state, .registry = registry };
}

pub fn guard(w: Writer, id: Str, authority: Authority) !void {
    try authority.require(try w.state.active(id));
}

pub const Reservation = union(enum) {
    create: Record,
    append: struct { record: Record, base: Revision },
    acknowledge: Revision,

    pub fn check(effect: Reservation, writer: Writer) !void {
        const id = switch (effect) {
            .create => |rec| rec.summary.id,
            .append => |change| change.record.summary.id,
            .acknowledge => return,
        };
        try writer.guard(id, .unclaimed);
    }
};

pub fn stageReserved(w: Writer, effect: Reservation) !Reply {
    const p = w.state.project;
    return switch (effect) {
        .acknowledge => unreachable,
        .create => |rec| w.stage(null, rec, .unclaimed),
        .append => |change| blk: {
            const prior = try p.read(change.record.summary.id);
            if (!prior.recordRevision().eql(change.base)) return error.StaleRevision;
            const updated = try p.prepareUpdate(prior, &.{.{ .rewrite = change.record.text }});
            break :blk w.stage(prior, updated, .unclaimed);
        },
    };
}

pub fn recover(s: State, registry: ?Registry) !void {
    if (try s.get("SELECT body FROM intent WHERE slot=1", .{})) |body| {
        if (s.project.readOnly()) return error.PendingConflict;
        const pending = try s.decode(Intent, body);
        try materialize(s.project, registry, pending);
        try s.exec("DELETE FROM intent WHERE slot=1");
    }
    if (s.project.readOnly()) return;
    s.dir.deleteFile(s.project.io, "pending") catch |err| if (err != error.FileNotFound) return err;
}

fn materialize(p: Project, registry: ?Registry, pending: Intent) !void {
    const id = pending.id;
    if (!Project.isId(id)) return error.PendingConflict;
    const target = if (pending.body) |text| try Record.parseStored(p.arena, id, text, null) else null;
    const old = try p.readIfPresent(id);
    const effect = try Decision.recover(pending.base, if (old) |r| r.recordRevision() else null, if (target) |r| r.recordRevision() else null);
    switch (effect) {
        .done => if (pending.body == null) Removal.deleteFiles(p, id),
        .create => _ = try p.publish(registry, id, target.?.text),
        .replace => try p.replaceRecord(registry, target.?, pending.base.?.bytes),
        .remove => {
            const report = try Removal.run(p, pending.ref orelse id, id, pending.base.?.bytes, false);
            if (report.blocked()) return error.PendingConflict;
        },
    }
}

const RequestKey = struct { actor: Str, key: Str, hash: Str };

pub const Receipt = union(enum) {
    replay: Reply,
    fresh: ?RequestKey,
};

fn stableText(arena: std.mem.Allocator, text: Str) !Str {
    var lines = std.mem.splitScalar(u8, text, '\n');
    var header = false;
    var result = std.Io.Writer.Allocating.init(arena);
    var start: usize = 0;
    while (lines.index) |offset| {
        const line = lines.next().?;
        if (!std.mem.startsWith(u8, line, "- ")) {
            if (header) break;
            continue;
        }
        header = true;
        if (!std.mem.startsWith(u8, line, "- CREATED:") and !std.mem.startsWith(u8, line, "- UPDATED:")) continue;
        try result.writer.writeAll(text[start..offset]);
        start = lines.index orelse text.len;
    }
    if (start == 0) return text;
    try result.writer.writeAll(text[start..]);
    return result.written();
}

test "request identity ignores only timestamps in the record header" {
    var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer scratch.deinit();
    const first = "# Title\n\n- TYPE: fact\n- CREATED: then\n- TAGS: code\n- UPDATED: now\n";
    const body = "\n## Notes\n\n- UPDATED: in the example\n";
    try std.testing.expectEqualStrings("# Title\n\n- TYPE: fact\n- TAGS: code\n" ++ body, try stableText(scratch.allocator(), first ++ body));
}

fn commandDigest(s: State, command: Command.Mutation) !Str {
    var stable = command;
    switch (stable) {
        inline .create, .suggest, .update => |*payload| payload.text = try stableText(s.project.arena, payload.text),
        else => {},
    }
    return Record.revision(s.project.arena, try s.encode(stable));
}

pub fn receipt(w: Writer, actor: Str, request_id: ?Str, command: Command.Mutation) !Receipt {
    const s = w.state;
    const key = request_id orelse return .{ .fresh = null };
    if (key.len == 0 or key.len > 255) return error.InvalidInput;
    if (try s.get("SELECT key FROM retired WHERE actor=? AND key=?", .{ actor, key }) != null) return error.KeyReused;
    const hash = try commandDigest(s, command);
    const q = try s.prepare("SELECT request,response FROM receipts WHERE actor=? AND key=?", .{ actor, key });
    defer _ = sql.sqlite3_finalize(q);
    if (try sqlite.step(q)) {
        if (!eq(try sqlite.column(q, 0), hash)) return error.KeyReused;
        return .{ .replay = try s.decode(Reply, try sqlite.column(q, 1)) };
    }
    return .{ .fresh = .{ .actor = actor, .key = key, .hash = hash } };
}

pub fn commit(w: Writer, reply: *Reply, request: ?RequestKey) !void {
    const s = w.state;
    reply.project = s.project.id;
    reply.generation = try s.generation();
    reply.authority = try s.setting("authority") orelse reply.generation;
    if (request) |item| {
        reply.request_id = item.key;
        try s.write("INSERT INTO receipts VALUES(?,?,?,?)", .{ item.actor, item.key, item.hash, try s.encode(reply.*) });
    }
    if (try s.get("SELECT slot FROM intent", .{}) != null) try s.dir.writeFile(s.project.io, .{ .sub_path = "pending", .data = "1\n", .flags = .{ .exclusive = true } });
    try s.exec("COMMIT");
    try recover(s, w.registry);
}

pub fn remove(w: Writer, old: Record, r: Command.Removal) !Removal.Report {
    const s = w.state;
    const id = old.summary.id;
    try w.guard(id, .unclaimed);
    var result = try Removal.run(s.project, r.ref orelse id, id, r.revision.bytes, true);
    var replaces: std.ArrayList(Str) = .empty;
    for (old.links) |link| {
        if (link.properties.supersedes and try s.project.hasRecord(link.target)) try replaces.append(s.project.arena, link.target);
    }
    result.replaces = replaces.items;
    result.dry_run = r.dry_run;
    if (result.blocked() or r.dry_run) return result;
    result.removed = true;
    const pending = Intent{ .id = id, .base = old.recordRevision(), .body = null, .ref = r.ref };
    try s.write("INSERT INTO intent VALUES(1,?)", .{try s.encode(pending)});
    try s.version(old);
    try s.write("INSERT INTO versions(id,revision,body) VALUES(?,'','')", .{id});
    return result;
}

pub fn stage(w: Writer, old: ?Record, record: Record, authority: Authority) !Reply {
    const s = w.state;
    const registry = w.registry;
    const p = s.project;
    const id = record.summary.id;
    if (old) |prior| if (!eq(prior.summary.id, id)) return error.InvalidRecord;
    try w.guard(id, authority);
    try p.validateLinks(record);
    if (try s.setting("hosted") != null) {
        var inputs: Inputs = .{};
        try inputs.validate(s, record);
    }
    if (record.summary.slug) |slug| {
        const slug_lock = try p.lockSlug(registry, id, slug);
        slug_lock.close(p.io);
    }
    if (old) |prior| {
        if (!eq(prior.summary.created, record.summary.created)) return error.InvalidRecord;
        try @import("Catalog.zig").validateEdit(p, prior, record);
        try s.version(prior);
    } else if (try p.hasRecord(id)) return error.StaleRevision;
    try s.version(record);
    const intent = Intent{ .id = id, .base = if (old) |r| r.recordRevision() else null, .body = record.text };
    try s.write("INSERT INTO intent VALUES(1,?)", .{try s.encode(intent)});
    return .{ .id = id, .record = record.summary };
}

pub const Inputs = struct {
    checked: std.StringHashMapUnmanaged(void) = .empty,
    path: std.StringHashMapUnmanaged(void) = .empty,

    pub fn validate(inputs: *Inputs, s: State, rec: Record) anyerror!void {
        const p = s.project;
        const id = rec.summary.id;
        if (inputs.checked.contains(rec.summary.revision)) return;
        if (inputs.path.count() >= 128 or (try inputs.path.getOrPut(p.arena, id)).found_existing) return error.RestrictedEvidence;
        defer _ = inputs.path.remove(id);
        const claimed = try claimedTask(s, rec);
        for (rec.links) |link| {
            switch (link.kind) {
                .@"BASED-ON", .@"DERIVED-FROM", .REQUIRES, .ASSUMES => {},
                .SOURCE => if (rec.summary.type == .note or eq(link.target, claimed orelse "")) continue,
                else => continue,
            }
            const target = if (Project.qualified(link.target)) |qualified| blk: {
                if (!eq(p.id, qualified.project)) return error.RestrictedEvidence;
                break :blk qualified.id;
            } else link.target;
            if (!Project.isId(target) or !try p.hasRecord(target)) return error.RestrictedEvidence;
            var input = try p.read(target);
            if (link.properties.revision) |rev| if (!eq(input.summary.revision, rev)) {
                const body = try s.get("SELECT body FROM versions WHERE id=? AND revision=?", .{ target, rev }) orelse return error.RestrictedEvidence;
                input = try Record.parseStored(p.arena, target, body, null);
                if (!eq(input.summary.revision, rev)) return error.RestrictedEvidence;
            };
            try inputs.validate(s, input);
        }
        try inputs.checked.put(p.arena, rec.summary.revision, {});
    }

    fn claimedTask(s: State, rec: Record) !?Str {
        for (rec.properties) |prop| {
            if (Record.isClaimField(prop.key)) return s.get("SELECT task FROM claims WHERE id=?", .{prop.value});
        }
        return null;
    }
};

test "removal rechecks the target, alias and references after preview and keeps attachments when blocked" {
    const testing = std.testing;
    const TestProject = @import("../TestProject.zig");
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const records = project.records.?;
    const io = project.io;
    const git = try std.process.run(project.arena, io, .{ .argv = &.{ "git", "init", "-q" }, .cwd = .{ .dir = project.root } });
    try testing.expect(git.term.success());
    const id = "000000000001";
    const record = try project.publish(null, id, try TestProject.published(project.arena, id, "# First\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n- SLUG: first\n\n" ++ id ++ "\n"));
    const preview = try Removal.run(project, "first", id, record.revision, true);
    try testing.expect(!preview.blocked());
    const other = "zzzzzzzzzzzz";
    const path = other ++ "/RECORD.md";
    const header = "# Other\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n";
    try records.createDir(io, other, .default_dir);
    try records.writeFile(io, .{ .sub_path = path, .data = "# Broken\n" });
    try testing.expectError(error.InvalidRecord, Removal.run(project, "first", id, preview.revision, false));
    try records.writeFile(io, .{ .sub_path = path, .data = try TestProject.published(project.arena, other, header ++ "- SLUG: first\n") });
    try testing.expectError(error.Ambiguous, Removal.run(project, "first", id, preview.revision, false));
    try records.writeFile(io, .{ .sub_path = path, .data = try TestProject.published(project.arena, other, header ++ "\nSee " ++ id ++ "\n") });
    try records.writeFile(io, .{ .sub_path = id ++ "/attachment", .data = "keep" });
    const padding: [8188]u8 = @splat(' ');
    try project.root.writeFile(io, .{ .sub_path = "new file", .data = &padding ++ id });
    const blocked = try Removal.run(project, "first", id, preview.revision, false);
    try testing.expect(!blocked.removed);
    try testing.expectEqual(2, blocked.references.len);
    try testing.expectEqualStrings(other, blocked.references[0].id.?);
    try testing.expectEqualStrings("new file", blocked.references[1].path);
    try testing.expectEqualStrings("attachment", blocked.attachments[0]);
    try records.access(io, id ++ "/attachment", .{});
    _ = try project.update(null, id, null, &.{.{ .title = "Later" }});
    try testing.expectError(error.StaleRevision, Removal.run(project, "first", id, preview.revision, false));
    try testing.expect(try project.hasRecord(id));
}

test "a pending removal survives a new reference and can be replayed once it clears" {
    const testing = std.testing;
    var tmp: @import("../TestProject.zig") = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const record = try project.createRecord(null, "Target", .fact, "");
    const preview = try Removal.run(project, record.id, record.id, record.revision, true);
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

test "an interrupted removal finishes deleting attachments and leaves symlink targets alone" {
    const testing = std.testing;
    var tmp: @import("../TestProject.zig") = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    const record = try project.createRecord(null, "Target", .fact, "");
    const records = project.records.?;
    const dir = try records.openDir(io, record.id, .{});
    defer dir.close(io);
    try dir.createDirPath(io, "runs");
    try dir.writeFile(io, .{ .sub_path = "runs/log", .data = "attached" });
    try project.root.createDirPath(io, "outside");
    try project.root.writeFile(io, .{ .sub_path = "outside/data", .data = "keep" });
    if (@import("builtin").os.tag != .windows) try dir.symLink(io, "../../../outside", "link", .{});
    const state = try State.open(project);
    defer state.close();
    const intent = try state.encode(.{ .id = record.id, .base = record.revision, .body = null });
    try state.write("INSERT INTO intent VALUES(1,?)", .{intent});
    try dir.deleteFile(io, "RECORD.md");
    try recover(state, null);
    try testing.expectError(error.FileNotFound, records.access(io, record.id, .{}));
    try project.root.access(io, "outside/data", .{});
}

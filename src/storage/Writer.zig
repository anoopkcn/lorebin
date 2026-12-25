const Writer = @This();
const std = @import("std");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const State = @import("State.zig");
const Project = @import("Project.zig");
const Record = @import("../model/Record.zig");
const Registry = @import("Registry.zig");
const Reply = @import("../protocol/Reply.zig");
const Decision = @import("../engine/Decision.zig");
const Removal = @import("remove.zig");
const Command = @import("../engine/Command.zig");
const Str = []const u8;
const Revision = Record.RecordRevision;
pub const Authority = Decision.Authority;
pub const Intent = struct { id: Str, base: ?Revision, body: ?Str, ref: ?Str = null };

state: State,
registry: ?Registry,

pub fn init(state: State, registry: ?Registry) Writer {
    return .{ .state = state, .registry = registry };
}

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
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
        .done => {},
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
        inline .create, .suggest, .report, .update => |*payload| payload.text = try stableText(s.project.arena, payload.text),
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
        for (rec.links) |link| {
            switch (link.kind) {
                .@"BASED-ON", .@"DERIVED-FROM", .REQUIRES, .ASSUMES => {},
                .SOURCE => if (rec.summary.type == .note) continue,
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
};

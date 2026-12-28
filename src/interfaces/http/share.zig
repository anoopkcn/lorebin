const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const Str = []const u8;
const sql = @import("sqlite");
const sqlite = @import("../../storage/sqlite.zig");
const State = @import("../../storage/State.zig");
const Project = @import("../../storage/Project.zig");
const Record = @import("../../model/Record.zig");
const Catalog = @import("../../storage/Catalog.zig");
const Registry = @import("../../storage/Registry.zig");
const Writer = @import("../../storage/Writer.zig");
const sync = @import("../../search/sync.zig");
const api = @import("../../Queue.zig");
const protocol = @import("../../protocol.zig");
const Command = @import("../../engine/Command.zig");
const endpoint = protocol.endpoint;
const socket_scheme = "unix:";
const socket_path_max = if (@import("builtin").os.tag == .windows) Io.net.UnixAddress.max_len else @typeInfo(@FieldType(std.posix.sockaddr.un, "path")).array.len - 1;
const Env = std.process.Environ.Map;
const eq = sqlite.eq;

pub fn access(env: *const Env) Project.Access {
    return .{ .environment = env, .check = checkAccess };
}

fn socketPath(address: Str) ?Str {
    return if (mem.startsWith(u8, address, socket_scheme)) address[socket_scheme.len..] else null;
}

fn socketAddress(path: Str) !Io.net.UnixAddress {
    if (path.len == 0) return error.InvalidInput;
    if (path.len > socket_path_max) return error.SocketPathTooLong;
    return .{ .path = path };
}

fn bindSocket(p: Project, path: Str) !struct { Io.net.Server, Io.File } {
    const address = try socketAddress(path);
    const cwd = Io.Dir.cwd();
    const guard = cwd.createFile(p.io, try p.arena.print("{s}.lock", .{path}), .{ .truncate = false, .lock = .exclusive, .lock_nonblocking = true }) catch |err| switch (err) {
        error.WouldBlock => return error.AddressInUse,
        else => return err,
    };
    errdefer guard.close(p.io);
    if (cwd.statFile(p.io, path, .{ .follow_symlinks = false })) |stat| {
        if (stat.kind != .unix_domain_socket) return error.AddressInUse;
        try cwd.deleteFile(p.io, path);
    } else |err| if (err != error.FileNotFound) return err;
    var listener = try address.listen(p.io, .{});
    errdefer listener.deinit(p.io);
    if (@hasDecl(Io.File.Permissions, "fromMode")) try cwd.setFilePermissions(p.io, path, .fromMode(0o600), .{});
    return .{ listener, guard };
}

fn checkAccess(p: Project, env: *const Env) anyerror!void {
    const s = try State.open(p);
    defer s.close();
    const expiry = try s.settingInt("expires");
    if (expiry > s.now() and try s.setting("pending_snapshot") == null) {
        _ = try credential(s, env);
        @import("../../model/diagnostics.zig").diagnostic(.dim, "Shared snapshot, age {d}s. Use 'lorebin sync' to refresh.", .{s.now() - try s.settingInt("fetched")});
        return;
    }
    if (p.readOnly()) return error.RefreshRequired;
    try refresh(s, env, false);
}

const Host = struct {
    fn identity(s: State) !Str {
        if (try s.setting("authority")) |value| return value;
        const value = try s.id("host-");
        try s.set("authority", value);
        return value;
    }

    fn capture(state: State) !void {
        var scratch = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        defer scratch.deinit();
        var s = state;
        s.project.arena = scratch.allocator();
        const p = s.project;
        const first = try s.setting("hosted") == null;
        try s.exec("BEGIN IMMEDIATE");
        errdefer s.rollback();
        var local = try Catalog.scan(p, .search);
        try local.loadRemaining(null, local.ids.len);
        const latest = try s.prepare("SELECT revision FROM versions WHERE id=? ORDER BY seq DESC LIMIT 1", .{});
        defer _ = sql.sqlite3_finalize(latest);
        const insert = try s.prepare("INSERT INTO versions(id,revision,body) VALUES(?,?,?)", .{});
        defer _ = sql.sqlite3_finalize(insert);
        for (local.ids, 0..) |id, i| {
            const rec = local.loaded(i) orelse continue;
            try sqlite.bind(latest, 1, id);
            const unchanged = try sqlite.step(latest) and eq(try sqlite.column(latest, 0), rec.revision);
            try sqlite.check(sql.sqlite3_reset(latest));
            if (unchanged) continue;
            if (!first) return error.PendingConflict;
            try sqlite.run(insert, .{ id, rec.revision, rec.text });
        }
        var restored: std.ArrayList(Record) = .empty;
        var cursor: usize = 0;
        const q = try s.prepare("SELECT id,body FROM versions WHERE seq IN (SELECT max(seq) FROM versions GROUP BY id) AND revision != ''", .{});
        defer _ = sql.sqlite3_finalize(q);
        while (try sqlite.step(q)) {
            const id = try sqlite.column(q, 0);
            if (!Project.isId(id)) return error.PendingConflict;
            if (Catalog.lookup(local.ids, id, &cursor)) |i| if (local.loaded(i) != null) continue;
            const missing = try p.arena.dupe(u8, id);
            if (first) {
                try sqlite.run(insert, .{ missing, "", "" });
            } else {
                const doc = try sqlite.copyColumn(p.arena, q, 1);
                _ = try p.publish(null, missing, doc);
                try restored.append(p.arena, try p.read(missing));
            }
        }
        var inputs: Writer.Inputs = .{};
        for (0..local.ids.len) |i| if (local.loaded(i)) |rec| try inputs.validate(s, rec.record.?.*);
        for (restored.items) |rec| try inputs.validate(s, rec);
        try s.set("hosted", "1");
        _ = try identity(s);
        _ = try s.generation();
        try s.exec("COMMIT");
    }

    fn snapshot(s: State, actor: api.Principal, grant: Str, request: protocol.Sync) !protocol.Response {
        const p = s.project;
        const generation = try s.generation();
        if (request.project) |id| if (!eq(id, p.id)) return error.GenerationChanged;
        if (request.since) |since| if (!eq(generation, since.generation)) return error.GenerationChanged;
        const sequence = std.fmt.parseInt(i64, (try s.get("SELECT coalesce(max(seq),0) FROM versions", .{})).?, 10) catch return error.IndexFailed;
        const after = if (request.since) |since| since.sequence else 0;
        if (after < 0 or after > sequence) return error.GenerationChanged;
        var docs: std.ArrayList(protocol.Snapshot.Document) = .empty;
        var removed: std.ArrayList(Str) = .empty;
        const q = try s.prepare("SELECT id,revision,body FROM versions WHERE seq IN (SELECT max(seq) FROM versions WHERE seq>? GROUP BY id) ORDER BY id", .{after});
        defer _ = sql.sqlite3_finalize(q);
        while (try sqlite.step(q)) {
            const id = try sqlite.copyColumn(p.arena, q, 0);
            const revision = try sqlite.copyColumn(p.arena, q, 1);
            if (revision.len == 0) {
                if (request.since != null) try removed.append(p.arena, id);
            } else try docs.append(p.arena, .{ .id = id, .body = try sqlite.copyColumn(p.arena, q, 2), .revision = revision });
        }
        const reply = protocol.Snapshot{ .documents = docs.items, .removed = removed.items, .actor = actor.name, .project = p.id, .generation = generation, .authority = try identity(s), .sequence = sequence, .expires = s.now() + try s.settingInt("offline"), .grant = grant };
        return .{ .snapshot = .{ .data = reply, .digest = try Record.revision(p.arena, try s.encode(reply)) } };
    }

    fn execute(init: std.process.Init, project: Project, token: Str, payload: Str) !protocol.Response {
        var p = project;
        const request = std.json.parseFromSliceLeaky(protocol.Request, p.arena, payload, .{ .allocate = .alloc_always }) catch return error.InvalidInput;
        if (request == .execute and request.execute.read_only) p.observing = true;
        const s = try State.open(p);
        defer s.close();
        const hash = try Record.revision(p.arena, token);
        const q = try s.prepare("SELECT actor,role FROM grants WHERE token=?", .{hash});
        const actor: api.Principal = blk: {
            defer _ = sql.sqlite3_finalize(q);
            if (!try sqlite.step(q)) return error.AccessDenied;
            break :blk .{ .name = try sqlite.copyColumn(p.arena, q, 0), .role = std.meta.stringToEnum(api.Role, try sqlite.column(q, 1)) orelse return error.AccessDenied };
        };
        const reg = Registry.openLocal(init, p);
        defer if (reg) |g| g.close();
        switch (request) {
            .snapshot => |sync_req| {
                try api.recover(s, reg);
                return snapshot(s, actor, try Record.revision(p.arena, hash), sync_req);
            },
            .execute => |call| {
                if (!eq(call.project, p.id)) return error.GenerationChanged;
                try s.validate(call.generation);
                const queue = api.init(s, reg, actor);
                return .{ .reply = try queue.execute(call.action, call.key) };
            },
        }
    }

    fn start(init: std.process.Init, p: Project, restore: bool) !void {
        const s = try State.open(p);
        defer s.close();
        if (try s.setting("url") != null) return error.AccessDenied;
        const reg = Registry.openLocal(init, p);
        defer if (reg) |g| g.close();
        try api.recover(s, reg);
        try capture(s);
        if (restore) {
            try s.exec("BEGIN IMMEDIATE");
            errdefer s.rollback();
            try s.set("generation", try s.id("g-"));
            try s.exec("UPDATE claims SET status='expired' WHERE status='active'; INSERT OR IGNORE INTO retired SELECT actor,key FROM receipts; DELETE FROM receipts; DELETE FROM prepared; COMMIT");
        }
    }
};

const Mirror = struct {
    const Snapshot = protocol.Snapshot;
    const Change = struct {
        revision: Str,
        observed: ?Str = null,

        fn inspect(change: *Change, p: Project, mirror: *sql.sqlite3_stmt, rec: Record.Summary) !void {
            if (eq(rec.revision, change.revision)) {
                change.observed = change.revision;
                return;
            }
            try sqlite.bind(mirror, 1, rec.id);
            if (!try sqlite.step(mirror) or !eq(rec.revision, try sqlite.column(mirror, 0))) return error.PendingConflict;
            change.observed = try sqlite.copyColumn(p.arena, mirror, 0);
            try sqlite.check(sql.sqlite3_reset(mirror));
        }

        fn needsWrite(change: Change, p: Project, id: Str) !bool {
            if (change.observed) |old| if (eq(old, change.revision)) return false;
            if (!try p.hasRecord(id)) return change.revision.len != 0;
            const actual = (try p.read(id)).summary.revision;
            if (eq(actual, change.revision)) return false;
            if (!eq(actual, change.observed orelse "")) return error.PendingConflict;
            return true;
        }
    };

    const Changes = std.StringArrayHashMapUnmanaged(Change);

    fn writeDocuments(p: Project, changes: *const Changes, documents: []const Snapshot.Document) anyerror!void {
        const records = p.records.?;
        for (documents) |doc| {
            if (!try changes.get(doc.id).?.needsWrite(p, doc.id)) continue;
            records.createDir(p.io, doc.id, .default_dir) catch |err| if (err != error.PathAlreadyExists) return err;
            const dir = try records.openDir(p.io, doc.id, .{ .follow_symlinks = false });
            defer dir.close(p.io);
            try Project.writeAtomic(p.io, dir, "RECORD.md", doc.body, .default_file);
        }
    }

    fn writeMirror(p: Project, changes: *const Changes, documents: []const Snapshot.Document) !void {
        const max_workers = 4;
        const count = @min(max_workers, @max(1, documents.len / 64));
        var tasks: [max_workers - 1]Io.Future(anyerror!void) = undefined;
        var started: usize = 0;
        errdefer for (tasks[0..started]) |*task| task.cancel(p.io) catch {};
        var start: usize = 0;
        while (started + 1 < count) : (started += 1) {
            const end = documents.len * (started + 1) / count;
            tasks[started] = p.io.async(writeDocuments, .{ p, changes, documents[start..end] });
            start = end;
        }
        try writeDocuments(p, changes, documents[start..]);
        for (tasks[0..started]) |*task| try task.await(p.io);
    }

    fn materialize(s: State, packet: Snapshot, full: bool) !void {
        try apply(s, packet.documents, packet.removed, full, packet);
    }

    fn apply(s: State, documents: []const Snapshot.Document, removed: []const Str, full: bool, remote: ?Snapshot) !void {
        const p = s.project;
        const records = p.records orelse return error.NoProject;
        var next: Changes = .empty;
        try next.ensureTotalCapacity(p.arena, documents.len + removed.len);
        for (documents) |doc| {
            if (!Project.isId(doc.id) or !eq(doc.revision, try Record.revision(p.arena, doc.body))) return error.InvalidResponse;
            _ = try Record.parseStored(p.arena, doc.id, doc.body, doc.revision);
            try next.put(p.arena, doc.id, .{ .revision = doc.revision });
        }
        for (removed) |id| {
            if (!Project.isId(id)) return error.InvalidResponse;
            try next.put(p.arena, id, .{ .revision = "" });
        }
        if (next.count() != documents.len + removed.len) return error.InvalidResponse;
        const mirror = try s.prepare("SELECT revision FROM mirror WHERE id=?", .{});
        defer _ = sql.sqlite3_finalize(mirror);
        if (full) {
            var batches = try Catalog.Batches.init(p);
            defer batches.deinit();
            while (try batches.next(.search)) |entries| {
                for (entries) |entry| {
                    const rec = entry.record.summary;
                    const change = try next.getOrPutValue(p.arena, rec.id, .{ .revision = "" });
                    try change.value_ptr.inspect(p, mirror, rec);
                }
            }
        } else {
            for (next.keys(), next.values()) |id, *change| {
                if (try p.hasRecord(id)) try change.inspect(p, mirror, (try p.read(id)).summary);
            }
        }
        try s.set("pending_snapshot", "1");
        try s.exec("BEGIN IMMEDIATE");
        errdefer s.rollback();
        if (full) try s.exec("DELETE FROM mirror");
        var it = next.iterator();
        while (it.next()) |entry| {
            if (entry.value_ptr.revision.len != 0) continue;
            const id = entry.key_ptr.*;
            if (try entry.value_ptr.needsWrite(p, id)) {
                const dir = try records.openDir(p.io, id, .{ .follow_symlinks = false });
                {
                    defer dir.close(p.io);
                    try dir.deleteFile(p.io, "RECORD.md");
                }
                records.deleteDir(p.io, id) catch |err| if (err != error.DirNotEmpty) return err;
            }
            if (!full) try s.write("DELETE FROM mirror WHERE id=?", .{id});
        }
        try writeMirror(p, &next, documents);
        const put = try s.prepare("INSERT OR REPLACE INTO mirror VALUES(?,?)", .{});
        defer _ = sql.sqlite3_finalize(put);
        for (documents) |doc| try sqlite.run(put, .{ doc.id, doc.revision });
        _ = try sync.refresh(p, if (full) &.{} else next.keys());
        if (remote) |packet| {
            try s.set("generation", packet.generation);
            try s.set("authority", packet.authority);
            try s.set("principal", packet.actor);
            try s.set("grant", packet.grant);
            try s.set("sequence", try p.arena.print("{d}", .{packet.sequence}));
            try s.set("expires", try p.arena.print("{d}", .{packet.expires}));
            try s.set("fetched", try p.arena.print("{d}", .{s.now()}));
        }
        try s.exec("DELETE FROM settings WHERE key='pending_snapshot'; COMMIT");
    }

    fn leave(s: State) !void {
        const p = s.project;
        const original = try s.setting("local_id") orelse return error.InvalidInput;
        var originals: std.ArrayList(Snapshot.Document) = .empty;
        {
            const q = try s.prepare("SELECT id,revision,body FROM before_join", .{});
            defer _ = sql.sqlite3_finalize(q);
            while (try sqlite.step(q)) try originals.append(p.arena, .{ .id = try sqlite.copyColumn(p.arena, q, 0), .revision = try sqlite.copyColumn(p.arena, q, 1), .body = try sqlite.copyColumn(p.arena, q, 2) });
        }
        try apply(s, originals.items, &.{}, true, null);
        try Project.writeAtomic(p.io, p.meta, "id", try p.arena.print("{s}\n", .{original}), .default_file);
        try s.dir.deleteFile(p.io, "joined");
        try s.exec("DELETE FROM before_join; DELETE FROM mirror; DELETE FROM prepared; DELETE FROM settings WHERE key IN ('authority','credential','generation','principal','local_id','grant','sequence','expires','url','fetched')");
    }

    fn join(s: State, local: Str, url: Str, token: Str, packet: Snapshot) !void {
        const p = s.project;
        const same = eq(local, packet.project);
        const ids = try p.ids();
        if (!same and (ids.len != 0 or try s.get("SELECT id FROM versions LIMIT 1", .{}) != null)) return error.NonemptyProject;
        if (try s.get("SELECT id FROM claims WHERE status='active' AND expiry>? LIMIT 1", .{s.now()}) != null) return error.AlreadyClaimed;
        if (try s.get("SELECT body FROM intent", .{}) != null) return error.PendingConflict;
        var remote: std.StringHashMapUnmanaged(Str) = .empty;
        for (packet.documents) |doc| try remote.put(p.arena, doc.id, doc.revision);
        try s.exec("BEGIN IMMEDIATE");
        errdefer s.rollback();
        for (ids) |id| {
            const original = try p.read(id);
            const revision = original.summary.revision;
            try s.write("INSERT INTO before_join VALUES(?,?,?)", .{ id, revision, original.text });
            try s.write("INSERT INTO mirror VALUES(?,?)", .{ id, revision });
            const base = remote.get(id);
            if (!eq(revision, base orelse "")) {
                const target: ?Str = if (base == null) null else id;
                try s.write("INSERT INTO drafts VALUES(?,?,?,?,?)", .{ try s.id("d-"), original.text, base, target, try s.id("submit-") });
            }
        }
        try s.set("local_id", local);
        try s.set("credential", try Record.revision(p.arena, token));
        try s.set("url", url);
        try s.set("authority", packet.authority);
        try s.set("pending_snapshot", "1");
        try s.dir.writeFile(p.io, .{ .sub_path = "joined", .data = "1\n" });
        try s.exec("COMMIT");
        if (!same) try Project.writeAtomic(p.io, p.meta, "id", try p.arena.print("{s}\n", .{packet.project}), .default_file);
        try materialize(s, packet, true);
    }
};

fn handle(init: std.process.Init, p: Project, stream: Io.net.Stream) !void {
    var read_buffer: [16384]u8 = undefined;
    var write_buffer: [16384]u8 = undefined;
    var reader = stream.reader(p.io, &read_buffer);
    var writer = stream.writer(p.io, &write_buffer);
    var server = std.http.Server.init(&reader.interface, &writer.interface);
    var req = try server.receiveHead();
    if (req.head.method != .POST or !eq(req.head.target, endpoint)) return req.respond("", .{ .status = .not_found, .keep_alive = false });
    var headers = req.iterateHeaders();
    var bearer: ?Str = null;
    while (headers.next()) |h| {
        if (std.ascii.eqlIgnoreCase(h.name, "authorization") and mem.startsWith(u8, h.value, "Bearer ")) bearer = try p.arena.dupe(u8, h.value[7..]);
    }
    const token = bearer orelse return req.respond("", .{ .status = .unauthorized, .keep_alive = false });
    const body = try (try req.readerExpectContinue(&.{})).allocRemaining(p.arena, .limited(8 * 1024 * 1024));
    const result = Host.execute(init, p, token, body) catch |err| protocol.Response{ .failure = @errorName(err) };
    const bytes = try std.json.Stringify.valueAlloc(p.arena, result, .{});
    try req.respond(bytes, .{ .status = if (result == .failure) if (eq(result.failure, "AccessDenied")) .forbidden else .bad_request else .ok, .keep_alive = false, .extra_headers = &.{ .{ .name = "content-type", .value = "application/json" }, .{ .name = "cache-control", .value = "no-store" } } });
}

pub fn serve(init: std.process.Init, p: Project, listen: Str, restore: bool) !void {
    const socket: ?Str = if (eq(listen, "unix")) blk: {
        try p.meta.createDirPath(p.io, "state");
        break :blk try p.arena.print("{s}/.lorebin/state/serve.sock", .{p.path});
    } else socketPath(listen);
    var guard: ?Io.File = null;
    defer if (guard) |file| file.close(p.io);
    defer if (guard != null) Io.Dir.cwd().deleteFile(p.io, socket.?) catch {};
    var listener = if (socket) |path| blk: {
        const bound, guard = try bindSocket(p, path);
        break :blk bound;
    } else blk: {
        if (!mem.startsWith(u8, listen, "127.0.0.1:") and !mem.startsWith(u8, listen, "[::1]:")) return error.InvalidInput;
        const address = Io.net.IpAddress.parseLiteral(listen) catch return error.InvalidInput;
        break :blk try address.listen(p.io, .{ .reuse_address = true });
    };
    defer listener.deinit(p.io);
    try Host.start(init, p, restore);
    @import("../../model/diagnostics.zig").diagnostic(.green, "Serving {s} on {s}{s}", .{ p.id, if (socket == null) "http://" else socket_scheme, socket orelse listen });
    var group: Io.Group = .init;
    defer group.cancel(p.io);
    while (true) {
        const stream = try listener.accept(p.io);
        group.concurrent(p.io, connection, .{ init, p, stream }) catch {
            stream.close(p.io);
        };
    }
}

fn connection(init: std.process.Init, p: Project, stream: Io.net.Stream) Io.Cancelable!void {
    defer stream.close(p.io);
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    var scoped = p;
    scoped.arena = arena.allocator();
    var start = init;
    start.arena = &arena;
    handle(start, scoped, stream) catch |err| std.log.warn("Request failed ({t})", .{err});
}

fn credential(s: State, env: *const Env) !Str {
    const token = env.get("LOREBIN_TOKEN") orelse return error.AccessDenied;
    if (token.len != 67 or !mem.startsWith(u8, token, "lb_") or mem.findAny(u8, token, "\r\n") != null) return error.AccessDenied;
    if (try s.setting("credential")) |expected| {
        if (!eq(expected, try Record.revision(s.project.arena, token))) return error.AccessDenied;
    }
    return token;
}

fn exchange(p: Project, address: Io.net.UnixAddress, bearer: Str, payload: Str, out: *Io.Writer) !std.http.Status {
    const stream = try address.connect(p.io);
    defer stream.close(p.io);
    var read_buffer: [16384]u8 = undefined;
    var write_buffer: [4096]u8 = undefined;
    var reader = stream.reader(p.io, &read_buffer);
    var writer = stream.writer(p.io, &write_buffer);
    const w = &writer.interface;
    try w.print("POST " ++ endpoint ++ " HTTP/1.1\r\nhost: localhost\r\nauthorization: {s}\r\ncontent-length: {d}\r\nconnection: close\r\n\r\n", .{ bearer, payload.len });
    try w.writeAll(payload);
    try w.flush();
    var incoming: std.http.Reader = .{ .in = &reader.interface, .interface = undefined, .state = .ready, .max_head_len = read_buffer.len, .side = .response };
    const head = try std.http.Client.Response.Head.parse(try incoming.receiveHead());
    var transfer_buffer: [64]u8 = undefined;
    _ = try incoming.bodyReader(&transfer_buffer, head.transfer_encoding, head.content_length).streamRemaining(out);
    return head.status;
}

fn fetch(s: State, url: Str, token: Str, r: protocol.Request) !protocol.Response {
    const p = s.project;
    const a = p.arena;
    const bearer = try a.print("Bearer {s}", .{token});
    const payload = try s.encode(r);
    var response = Io.Writer.Allocating.init(a);
    const status = if (socketPath(url)) |path| blk: {
        const address = try socketAddress(path);
        break :blk exchange(p, address, bearer, payload, &response.writer) catch return error.Offline;
    } else blk: {
        if (!mem.startsWith(u8, url, "https://") and !mem.startsWith(u8, url, "http://127.0.0.1:") and !mem.startsWith(u8, url, "http://[::1]:")) return error.InvalidInput;
        if (mem.findAny(u8, url, "@?#\\\r\n") != null) return error.InvalidInput;
        var client = std.http.Client{ .allocator = a, .io = p.io };
        defer client.deinit();
        const result = client.fetch(.{ .method = .POST, .location = .{ .url = try a.print("{s}" ++ endpoint, .{url}) }, .redirect_behavior = .not_allowed, .headers = .{ .authorization = .{ .override = bearer } }, .payload = payload, .response_writer = &response.writer }) catch return error.Offline;
        break :blk result.status;
    };
    if (status == .not_found) return error.HostVersion;
    const envelope = s.decode(protocol.Response, response.written()) catch return error.InvalidResponse;
    if (envelope == .failure) {
        const message = envelope.failure;
        inline for (.{ error.AccessDenied, error.GenerationChanged, error.StaleRevision, error.StaleClaim, error.UnknownClaim, error.AlreadyClaimed, error.CheckRequired, error.KeyReused, error.NotReady, error.MissingRecord, error.NotPending, error.NoSuggestion, error.AcceptanceDisabled, error.RuleApproval, error.RuleOwner, error.PendingConflict, error.RestrictedEvidence, error.InvalidInput, error.Ambiguous, error.SuggestionType }) |err| {
            if (eq(message, @errorName(err))) {
                if (!s.project.readOnly() and (err == error.AccessDenied or err == error.GenerationChanged)) try s.set("expires", "0");
                return err;
            }
        }
        return error.InvalidResponse;
    }
    if (status != .ok) return error.InvalidResponse;
    return envelope;
}

fn fetchSnapshot(s: State, url: Str, token: Str, request: protocol.Sync) !protocol.Snapshot {
    const response = try fetch(s, url, token, .{ .snapshot = request });
    if (response != .snapshot) return error.InvalidResponse;
    const packet = response.snapshot;
    const data = packet.data;
    const arena = s.project.arena;
    if (!Project.isProjectId(data.project)) return error.InvalidResponse;
    if (!eq(data.grant, try Record.revision(arena, try Record.revision(arena, token)))) return error.InvalidResponse;
    if (!eq(packet.digest, try Record.revision(arena, try s.encode(data)))) return error.InvalidResponse;
    if (try s.setting("authority")) |authority| if (!eq(authority, data.authority)) return error.GenerationChanged;
    return data;
}

pub fn join(s: State, env: *const Env, address: Str) !void {
    const p = s.project;
    const local = p.id;
    if (try s.setting("hosted") != null or try s.setting("url") != null) return error.NonemptyProject;
    const url = if (socketPath(address)) |path| blk: {
        if (path.len == 0) return error.InvalidInput;
        const dir = try Io.Dir.cwd().realPathFileAlloc(p.io, Io.Dir.path.dirname(path) orelse ".", p.arena);
        break :blk try p.arena.print(socket_scheme ++ "{s}", .{try Io.Dir.path.join(p.arena, &.{ dir, Io.Dir.path.basename(path) })});
    } else mem.trimEnd(u8, address, "/");
    const token = try credential(s, env);
    const packet = try fetchSnapshot(s, url, token, .{});
    try Mirror.join(s, local, url, token, packet);
}

pub fn refresh(s: State, env: *const Env, reset: bool) !void {
    const url = try s.setting("url") orelse return error.AccessDenied;
    const token = try credential(s, env);
    const full = reset or try s.setting("pending_snapshot") != null;
    const packet = try fetchSnapshot(s, url, token, .{
        .project = s.project.id,
        .since = if (full) null else .{
            .generation = try s.setting("generation") orelse return error.GenerationChanged,
            .sequence = try s.settingInt("sequence"),
        },
    });
    if (!eq(packet.project, s.project.id)) return error.GenerationChanged;
    if (!full and packet.sequence == try s.settingInt("sequence") and packet.documents.len == 0 and packet.removed.len == 0) {
        try s.set("expires", try s.project.arena.print("{d}", .{packet.expires}));
        try s.set("fetched", try s.project.arena.print("{d}", .{s.now()}));
        return;
    }
    try Mirror.materialize(s, packet, full);
}

pub const leave = Mirror.leave;

pub fn send(s: State, env: *const Env, url: Str, action: Command.Action, key: ?Str) !protocol.Reply {
    const request_id = key orelse try s.id("req-");
    const request: protocol.Request = .{ .execute = .{
        .project = s.project.id,
        .generation = try s.setting("generation") orelse return error.GenerationChanged,
        .read_only = s.project.readOnly(),
        .key = request_id,
        .action = action,
    } };
    const response = fetch(s, url, try credential(s, env), request) catch |err| {
        if (err == error.Offline and key == null and action == .mutation) {
            @import("../../model/diagnostics.zig").diagnostic(.yellow, "The host may have received request {s}. Check the record or its history before writing again.", .{request_id});
        }
        return err;
    };
    if (response != .reply) return error.InvalidResponse;
    if (action.changesRecords()) refresh(s, env, false) catch |err| {
        try s.set("expires", "0");
        @import("../../model/diagnostics.zig").diagnostic(.yellow, "The host returned a receipt. Run 'lorebin sync' to refresh this checkout ({t}).", .{err});
    };
    return response.reply;
}

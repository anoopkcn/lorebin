const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const Str = []const u8;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const State = @import("State.zig");
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Registry = @import("Registry.zig");
const api = @import("coordination.zig");
const sync = @import("sync.zig");
const endpoint = "/v1/project";
const socket_scheme = "unix:";
const socket_path_max = if (@import("builtin").os.tag == .windows) Io.net.UnixAddress.max_len else @typeInfo(@FieldType(std.posix.sockaddr.un, "path")).array.len - 1;
const Envelope = struct { reply: ?api.Reply = null, failure: ?Str = null };
const Env = std.process.Environ.Map;
var environment: ?*const Env = null;

pub fn install(env: *const Env) void {
    environment = env;
    Project.access = checkAccess;
}

fn eq(a: Str, b: Str) bool {
    return mem.eql(u8, a, b);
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

fn checkAccess(p: Project) anyerror!void {
    if (p.meta.statFile(p.io, "state/pending", .{ .follow_symlinks = false })) |_| {
        const s = try State.open(p);
        defer s.close();
        try api.recover(s, null);
    } else |err| if (err != error.FileNotFound) return err;
    _ = p.meta.statFile(p.io, "state/joined", .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => return,
        else => return err,
    };
    const s = try State.open(p);
    defer s.close();
    const env = environment orelse return error.AccessDenied;
    const expiry = try number(s, "expires");
    if (expiry > s.now() and try s.setting("pending_snapshot") == null) {
        _ = try credential(s, env);
        @import("terminal.zig").diagnostic(.dim, "Shared snapshot, age {d}s. Use 'lorebin sync' to refresh.", .{s.now() - try number(s, "fetched")});
        return;
    }
    try refresh(s, env, false);
}

fn number(s: State, name: Str) !i64 {
    return std.fmt.parseInt(i64, try s.setting(name) orelse "0", 10) catch return error.InvalidInput;
}

fn identity(s: State) !Str {
    if (try s.setting("authority")) |value| return value;
    const value = try s.id("host-");
    try s.set("authority", value);
    return value;
}

fn capture(s: State) !void {
    const p = s.project;
    const first = try s.setting("hosted") == null;
    try s.exec("BEGIN IMMEDIATE");
    errdefer s.rollback();
    for (try p.ids()) |id| {
        if (!try p.hasRecord(id)) continue;
        const rec = try p.read(id);
        if (!first) {
            const latest = try s.get("SELECT revision FROM versions WHERE id=? ORDER BY seq DESC LIMIT 1", .{id}) orelse return error.PendingConflict;
            if (!eq(latest, rec.summary.revision)) return error.PendingConflict;
        }
        try s.version(rec);
    }
    const q = try s.prepare("SELECT id,body FROM versions WHERE seq IN (SELECT max(seq) FROM versions GROUP BY id) AND revision != ''", .{});
    defer _ = sql.sqlite3_finalize(q);
    while (try sqlite.step(q)) {
        const id = try sqlite.copyColumn(p.arena, q, 0);
        if (!Project.isId(id)) return error.PendingConflict;
        if (!try p.hasRecord(id)) {
            if (first) {
                try s.write("INSERT INTO versions(id,revision,body) VALUES(?,'','')", .{id});
            } else {
                const doc = try sqlite.copyColumn(p.arena, q, 1);
                _ = try p.publish(null, id, doc);
            }
        }
    }
    var inputs: api.Inputs = .{};
    for (try p.ids()) |id| if (try p.hasRecord(id)) try inputs.validate(s, try p.read(id));
    try s.set("hosted", "1");
    _ = try identity(s);
    _ = try s.generation();
    try s.exec("COMMIT");
}

fn snapshot(s: State, actor: api.Principal, grant: Str, r: api.Request) !api.Reply {
    const p = s.project;
    const generation = try s.generation();
    if (r.project) |id| if (!eq(id, p.id.?)) return error.GenerationChanged;
    if (r.generation) |g| if (!eq(generation, g)) return error.GenerationChanged;
    const sequence = std.fmt.parseInt(i64, (try s.get("SELECT coalesce(max(seq),0) FROM versions", .{})).?, 10) catch return error.IndexFailed;
    const after = r.after orelse 0;
    if (after < 0 or after > sequence) return error.GenerationChanged;
    var docs: std.ArrayList(api.Document) = .empty;
    var removed: std.ArrayList(Str) = .empty;
    const q = try s.prepare("SELECT id,revision,body FROM versions WHERE seq IN (SELECT max(seq) FROM versions WHERE seq>? GROUP BY id) ORDER BY id", .{after});
    defer _ = sql.sqlite3_finalize(q);
    while (try sqlite.step(q)) {
        const id = try sqlite.copyColumn(p.arena, q, 0);
        const revision = try sqlite.copyColumn(p.arena, q, 1);
        if (revision.len == 0) {
            if (r.after != null) try removed.append(p.arena, id);
        } else try docs.append(p.arena, .{ .id = id, .body = try sqlite.copyColumn(p.arena, q, 2), .revision = revision });
    }
    var reply = api.Reply{ .documents = docs.items, .removed = removed.items, .actor = actor.name, .project = p.id, .generation = generation, .authority = try identity(s), .sequence = sequence, .expires = s.now() + try number(s, "offline"), .grant = grant };
    reply.digest = try Record.revision(p.arena, try s.encode(reply));
    return reply;
}

fn execute(init: std.process.Init, p: Project, token: Str, payload: Str) !api.Reply {
    const s = try State.open(p);
    defer s.close();
    const hash = try Record.revision(p.arena, token);
    const q = try s.prepare("SELECT actor,role FROM grants WHERE token=?", .{hash});
    const actor: api.Principal = blk: {
        defer _ = sql.sqlite3_finalize(q);
        if (!try sqlite.step(q)) return error.AccessDenied;
        break :blk .{ .name = try sqlite.copyColumn(p.arena, q, 0), .role = std.meta.stringToEnum(api.Role, try sqlite.column(q, 1)) orelse return error.AccessDenied };
    };
    const r = try s.decode(api.Request, payload);
    const reg = Registry.openLocal(init, p);
    defer if (reg) |g| g.close();
    if (r.op == .snapshot) {
        try api.recover(s, reg);
        return snapshot(s, actor, try Record.revision(p.arena, hash), r);
    }
    if (r.generation == null or r.project == null or r.key == null) return error.InvalidInput;
    return api.perform(s, reg, actor, r);
}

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
    const result: Envelope = if (execute(init, p, token, body)) |reply| .{ .reply = reply } else |err| .{ .failure = @errorName(err) };
    const bytes = try std.json.Stringify.valueAlloc(p.arena, result, .{});
    try req.respond(bytes, .{ .status = if (result.failure) |failure| if (eq(failure, "AccessDenied")) .forbidden else .bad_request else .ok, .keep_alive = false, .extra_headers = &.{ .{ .name = "content-type", .value = "application/json" }, .{ .name = "cache-control", .value = "no-store" } } });
}

pub fn serve(init: std.process.Init, p: Project, listen: Str, restore: bool) !void {
    if (p.id == null) return error.LegacyProject;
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
    {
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
            try s.exec("UPDATE attempts SET status='expired' WHERE status='active'; INSERT OR IGNORE INTO retired SELECT actor,key FROM receipts; DELETE FROM receipts; COMMIT");
        }
    }
    @import("terminal.zig").diagnostic(.green, "Serving {s} on {s}{s}", .{ p.id.?, if (socket == null) "http://" else socket_scheme, socket orelse listen });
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

fn fetch(s: State, url: Str, token: Str, r: api.Request) !api.Reply {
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
    const envelope = s.decode(Envelope, response.written()) catch return error.InvalidResponse;
    if (envelope.failure) |message| {
        inline for (.{ error.AccessDenied, error.GenerationChanged, error.StaleRevision, error.StaleAttempt, error.UnknownAttempt, error.AlreadyClaimed, error.CheckRequired, error.KeyReused, error.NotReady, error.MissingRecord, error.NotPending, error.NoSuggestion, error.AcceptanceDisabled, error.RuleApproval, error.PendingConflict, error.RestrictedEvidence, error.InvalidInput, error.Ambiguous, error.SuggestionType }) |err| {
            if (eq(message, @errorName(err))) {
                if (err == error.AccessDenied or err == error.GenerationChanged) try s.set("expires", "0");
                return err;
            }
        }
        return error.InvalidResponse;
    }
    if (status != .ok) return error.InvalidResponse;
    return envelope.reply orelse error.InvalidResponse;
}

fn materialize(s: State, packet: api.Reply, full: bool) !void {
    const p = s.project;
    const records = p.records orelse return error.NoProject;
    var next: std.StringArrayHashMapUnmanaged(Str) = .empty;
    for (packet.documents) |doc| {
        if (!Project.isId(doc.id) or !eq(doc.revision, try Record.revision(p.arena, doc.body))) return error.InvalidResponse;
        _ = try Record.parse(p.arena, doc.id, doc.body, null);
        try next.put(p.arena, doc.id, doc.revision);
    }
    for (packet.removed) |id| {
        if (!Project.isId(id)) return error.InvalidResponse;
        try next.put(p.arena, id, "");
    }
    const inspect = if (full) try p.ids() else next.keys();
    for (inspect) |id| {
        if (!try p.hasRecord(id)) continue;
        const actual = (try p.read(id)).summary.revision;
        const expected = try s.get("SELECT revision FROM mirror WHERE id=?", .{id});
        if (!eq(actual, expected orelse "") and !eq(actual, next.get(id) orelse "")) return error.PendingConflict;
        if (full and next.get(id) == null) try next.put(p.arena, id, "");
    }
    try s.set("pending_snapshot", "1");
    try s.exec("BEGIN IMMEDIATE");
    errdefer s.rollback();
    if (full) try s.exec("DELETE FROM mirror");
    var it = next.iterator();
    while (it.next()) |entry| {
        if (entry.value_ptr.*.len != 0) continue;
        const id = entry.key_ptr.*;
        if (try p.hasRecord(id)) {
            const dir = try records.openDir(p.io, id, .{ .follow_symlinks = false });
            {
                defer dir.close(p.io);
                try dir.deleteFile(p.io, "RECORD.md");
            }
            records.deleteDir(p.io, id) catch |err| if (err != error.DirNotEmpty) return err;
        }
        try s.write("DELETE FROM mirror WHERE id=?", .{id});
    }
    for (packet.documents) |doc| {
        if (!try p.hasRecord(doc.id) or !eq((try p.read(doc.id)).summary.revision, doc.revision)) {
            records.createDir(p.io, doc.id, .default_dir) catch |err| if (err != error.PathAlreadyExists) return err;
            const dir = try records.openDir(p.io, doc.id, .{ .follow_symlinks = false });
            defer dir.close(p.io);
            try Project.writeAtomic(p.io, dir, "RECORD.md", doc.body, .default_file);
        }
        try s.write("INSERT OR REPLACE INTO mirror VALUES(?,?)", .{ doc.id, doc.revision });
    }
    _ = try sync.refresh(p, if (full) &.{} else next.keys());
    try s.set("generation", packet.generation.?);
    try s.set("authority", packet.authority.?);
    try s.set("principal", packet.actor.?);
    try s.set("grant", packet.grant.?);
    try s.set("sequence", try p.arena.print("{d}", .{packet.sequence}));
    try s.set("expires", try p.arena.print("{d}", .{packet.expires}));
    try s.set("fetched", try p.arena.print("{d}", .{s.now()}));
    try s.exec("DELETE FROM settings WHERE key='pending_snapshot'; COMMIT");
}

fn verify(s: State, reply: api.Reply, token: Str) !void {
    var copy = reply;
    copy.digest = null;
    const a = s.project.arena;
    if (!Project.isProjectId(reply.project orelse "") or reply.authority == null or reply.actor == null or reply.generation == null or !eq(reply.grant orelse "", try Record.revision(a, try Record.revision(a, token))) or !eq(reply.digest orelse "", try Record.revision(a, try s.encode(copy)))) return error.InvalidResponse;
    if (try s.setting("authority")) |authority| if (!eq(authority, reply.authority.?)) return error.GenerationChanged;
}

pub fn join(s: State, env: *const Env, address: Str) !void {
    const p = s.project;
    const local = p.id orelse return error.LegacyProject;
    if (try s.setting("hosted") != null or try s.setting("url") != null) return error.NonemptyProject;
    const url = if (socketPath(address)) |path| blk: {
        if (path.len == 0) return error.InvalidInput;
        const dir = try Io.Dir.cwd().realPathFileAlloc(p.io, Io.Dir.path.dirname(path) orelse ".", p.arena);
        break :blk try p.arena.print(socket_scheme ++ "{s}", .{try Io.Dir.path.join(p.arena, &.{ dir, Io.Dir.path.basename(path) })});
    } else mem.trimEnd(u8, address, "/");
    const token = try credential(s, env);
    const packet = try fetch(s, url, token, .{ .op = .snapshot });
    try verify(s, packet, token);
    const same = eq(local, packet.project.?);
    const ids = try p.ids();
    if (!same and (ids.len != 0 or try s.get("SELECT id FROM versions LIMIT 1", .{}) != null)) return error.NonemptyProject;
    if (try s.get("SELECT id FROM attempts WHERE status='active' AND expiry>? LIMIT 1", .{s.now()}) != null) return error.AlreadyClaimed;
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
    try s.set("authority", packet.authority.?);
    try s.set("pending_snapshot", "1");
    try s.dir.writeFile(p.io, .{ .sub_path = "joined", .data = "1\n" });
    try s.exec("COMMIT");
    if (!same) try Project.writeAtomic(p.io, p.meta, "id", try p.arena.print("{s}\n", .{packet.project.?}), .default_file);
    try materialize(s, packet, true);
}

pub fn refresh(s: State, env: *const Env, reset: bool) !void {
    const url = try s.setting("url") orelse return error.AccessDenied;
    const token = try credential(s, env);
    const full = reset or try s.setting("pending_snapshot") != null;
    const packet = try fetch(s, url, token, .{ .op = .snapshot, .project = s.project.id, .generation = if (full) null else try s.setting("generation"), .after = if (full) null else try number(s, "sequence") });
    try verify(s, packet, token);
    if (!eq(packet.project.?, s.project.id orelse "")) return error.GenerationChanged;
    if (!full and packet.sequence == try number(s, "sequence") and packet.documents.len == 0 and packet.removed.len == 0) {
        try s.set("expires", try s.project.arena.print("{d}", .{packet.expires}));
        try s.set("fetched", try s.project.arena.print("{d}", .{s.now()}));
        return;
    }
    try materialize(s, packet, full);
}

pub fn leave(s: State) !void {
    const p = s.project;
    const original = try s.setting("local_id") orelse return error.InvalidInput;
    var originals: std.ArrayList(api.Document) = .empty;
    {
        const q = try s.prepare("SELECT id,revision,body FROM before_join", .{});
        defer _ = sql.sqlite3_finalize(q);
        while (try sqlite.step(q)) try originals.append(p.arena, .{ .id = try sqlite.copyColumn(p.arena, q, 0), .revision = try sqlite.copyColumn(p.arena, q, 1), .body = try sqlite.copyColumn(p.arena, q, 2) });
    }
    try materialize(s, .{ .actor = "", .grant = "", .authority = "", .generation = "", .documents = originals.items }, true);
    try Project.writeAtomic(p.io, p.meta, "id", try p.arena.print("{s}\n", .{original}), .default_file);
    try s.dir.deleteFile(p.io, "joined");
    try s.exec("DELETE FROM before_join; DELETE FROM mirror; DELETE FROM settings WHERE key IN ('authority','credential','generation','principal','local_id','grant','sequence','expires','url','fetched')");
}

pub fn send(s: State, env: *const Env, url: Str, request: api.Request) !api.Reply {
    var r = request;
    r.project = s.project.id;
    r.generation = try s.setting("generation") orelse return error.GenerationChanged;
    r.key = r.key orelse try s.id("req-");
    const result = fetch(s, url, try credential(s, env), r) catch |err| {
        if (err == error.Offline and request.key == null) switch (r.op) {
            .change_action, .create, .report, .finish, .reopen, .update, .remove, .accept, .accept_work, .request_changes, .process, .renew, .claim, .release, .suggest, .withdraw, .dismiss, .review, .request, .reply => @import("terminal.zig").diagnostic(.yellow, "Retry with --request-id {s} to recover the result.", .{r.key.?}),
            else => {},
        };
        return err;
    };
    switch (r.op) {
        .change_action, .create, .report, .finish, .reopen, .update, .remove, .accept, .accept_work, .request_changes, .release, .process => refresh(s, env, false) catch |err| {
            try s.set("expires", "0");
            @import("terminal.zig").diagnostic(.yellow, "The host returned a receipt. Run 'lorebin sync' to refresh this checkout ({t}).", .{err});
        },
        else => {},
    }
    return result;
}

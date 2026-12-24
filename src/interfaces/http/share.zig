const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const Str = []const u8;
const State = @import("../../storage/State.zig");
const Project = @import("../../storage/Project.zig");
const Record = @import("../../model/Record.zig");
const api = @import("../../Queue.zig");
const protocol = @import("../../protocol/Host.zig");
const Command = @import("../../engine/Command.zig");
const endpoint = protocol.endpoint;
const socket_scheme = "unix:";
const socket_path_max = if (@import("builtin").os.tag == .windows) Io.net.UnixAddress.max_len else @typeInfo(@FieldType(std.posix.sockaddr.un, "path")).array.len - 1;
const Env = std.process.Environ.Map;

pub fn access(env: *const Env) Project.Access {
    return .{ .environment = env, .check = checkAccess };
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

fn checkAccess(p: Project, env: *const Env) anyerror!void {
    const s = try State.open(p);
    defer s.close();
    const expiry = try number(s, "expires");
    if (expiry > s.now() and try s.setting("pending_snapshot") == null) {
        _ = try credential(s, env);
        @import("../../model/diagnostics.zig").diagnostic(.dim, "Shared snapshot, age {d}s. Use 'lorebin sync' to refresh.", .{s.now() - try number(s, "fetched")});
        return;
    }
    if (p.readOnly()) return error.RefreshRequired;
    try refresh(s, env, false);
}

const Host = @import("../../storage/Host.zig");
const Mirror = @import("../../storage/Mirror.zig");
const number = Host.number;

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
    const envelope = s.decode(protocol.Response, response.written()) catch return error.InvalidResponse;
    if (envelope == .failure) {
        const message = envelope.failure;
        inline for (.{ error.AccessDenied, error.GenerationChanged, error.StaleRevision, error.StaleAttempt, error.UnknownAttempt, error.AlreadyClaimed, error.CheckRequired, error.KeyReused, error.NotReady, error.MissingRecord, error.NotPending, error.NoSuggestion, error.AcceptanceDisabled, error.RuleApproval, error.RuleOwner, error.PendingConflict, error.RestrictedEvidence, error.InvalidInput, error.Ambiguous, error.SuggestionType }) |err| {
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
            .sequence = try number(s, "sequence"),
        },
    });
    if (!eq(packet.project, s.project.id)) return error.GenerationChanged;
    if (!full and packet.sequence == try number(s, "sequence") and packet.documents.len == 0 and packet.removed.len == 0) {
        try s.set("expires", try s.project.arena.print("{d}", .{packet.expires}));
        try s.set("fetched", try s.project.arena.print("{d}", .{s.now()}));
        return;
    }
    try Mirror.materialize(s, packet, full);
}

pub const leave = Mirror.leave;

pub fn send(s: State, env: *const Env, url: Str, action: Command.Action, key: ?Str) !api.Reply {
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
            @import("../../model/diagnostics.zig").diagnostic(.yellow, "Retry with --request-id {s} to recover the result.", .{request_id});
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

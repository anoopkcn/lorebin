const Session = @This();
const std = @import("std");
const State = @import("State.zig");
const commands = @import("commands.zig");
const Project = @import("Project.zig");
const Registry = @import("Registry.zig");
const Record = @import("Record.zig");
const api = @import("coordination.zig");
const Output = @import("Output.zig");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Str = []const u8;

init: std.process.Init,
state: State,
actor: Str,
key: ?Str,

pub fn open(init: std.process.Init, project: Project, agent: ?Str, key: ?Str) !Session {
    const actor = agent orelse init.environ_map.get("LOREBIN_AGENT") orelse init.environ_map.get("USER") orelse "local";
    try validateName(actor);
    return .{ .init = init, .state = try State.open(project), .actor = actor, .key = key };
}

fn validateName(actor: Str) !void {
    if (actor.len == 0 or actor.len > 128) return error.InvalidInput;
    for (actor) |c| if (!std.ascii.isAlphanumeric(c) and std.mem.findScalar(u8, "_-@.", c) == null) return error.InvalidInput;
}

pub fn close(c: Session) void {
    c.state.close();
}

pub fn shared(c: Session) !bool {
    return try c.state.setting("url") != null or try c.state.setting("hosted") != null;
}

pub fn send(c: Session, request: api.Request) !api.Reply {
    var r = request;
    const s = c.state;
    r.key = r.key orelse c.key;
    if (try s.setting("url")) |url| return @import("share.zig").send(s, c.init.environ_map, url, r);
    const reg = Registry.openLocal(c.init, s.project);
    defer if (reg) |g| g.close();
    return api.perform(s, reg, .{ .name = c.actor }, r);
}

pub fn sendForOutput(c: Session, out: Output, request: api.Request) !api.Reply {
    const compact = switch (request.op) {
        .history => out.quiet and !out.json,
        .status => true,
        .list, .suggestions => out.tty and !out.quiet and try c.shared(),
        else => false,
    };
    if (!compact) return c.send(request);
    var r = request;
    r.compact = true;
    return c.send(r) catch |err| switch (err) {
        error.InvalidInput => c.send(request),
        else => err,
    };
}

pub fn publish(c: Session, out: Output, r: api.Request, draft: bool) !void {
    if (draft) {
        const s = c.state;
        const id = try s.id("d-");
        try s.write("INSERT INTO drafts VALUES(?,?,?,?,?)", .{ id, r.text, r.revision, r.id, try s.id("submit-") });
        if (out.json) return out.result(.{ .id = id, .base = r.revision, .target = r.id });
        return out.printId(id);
    }
    if (r.op == .suggest and !try c.shared()) {
        const s = c.state;
        const p = s.project;
        const here = p.id orelse return error.LegacyProject;
        const rec = try Record.parse(p.arena, "", r.text.?, null);
        var properties = std.Io.Writer.Allocating.init(p.arena);
        var source: ?Str = null;
        for (rec.properties) |prop| {
            if (eq(prop.key, "TYPE") or eq(prop.key, "CREATED") or eq(prop.key, "UPDATED") or eq(prop.key, "STATUS") or eq(prop.key, "SLUG")) continue;
            if (eq(prop.key, "SOURCE")) {
                if (source != null or std.mem.findScalar(u8, prop.value, ',') != null) return error.InvalidInput;
                source = prop.value;
            } else try properties.writer.print("- {s}: {s}\n", .{ prop.key, prop.value });
        }
        const start = @intFromPtr(rec.sections[0].text.ptr) - @intFromPtr(rec.text.ptr);
        const registry = try Registry.open(c.init, p, true);
        defer registry.close();
        const item = try @import("Suggestion.zig").send(registry, p, .{ .id = try s.id("s-"), .state = .{ .sender = here, .recipient = here }, .type = rec.summary.type, .source = source, .title = rec.summary.title, .properties = properties.written(), .body = std.mem.trim(u8, rec.text[start..], "\r\n") }, false);
        if (out.json) return out.result(item.view(here));
        return out.printId(item.id);
    }
    const result = try c.send(r);
    if (result.record) |rec| return out.saved(rec);
    if (out.json) return out.result(.{ .id = result.id.?, .status = "pending" });
    try out.printId(result.id.?);
}

pub fn draftId(c: Session, prefix: Str) !?Str {
    const q = try c.state.prepare("SELECT id FROM drafts WHERE substr(id,1,length(?1))=?1 LIMIT 2", .{prefix});
    defer _ = sql.sqlite3_finalize(q);
    if (!try sqlite.step(q)) return null;
    const id = try sqlite.copyColumn(c.state.project.arena, q, 0);
    if (try sqlite.step(q)) {
        @import("terminal.zig").diagnostic(.red, "Multiple drafts match '{s}'. Use the full ID.", .{prefix});
        return error.Ambiguous;
    }
    return id;
}

pub fn workOwner(start: std.process.Init, project: Project, id: Str) !?Str {
    _ = project.meta.statFile(project.io, "state/lorebin.sqlite", .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
    const c = try Session.open(start, project, null, null);
    defer c.close();
    if (try c.state.setting("url") == null) {
        const active = try c.state.active(id) orelse return null;
        return c.state.get("SELECT actor FROM attempts WHERE id=?", .{active});
    }
    const reply = try c.send(.{ .op = .list, .id = id });
    for (reply.attempts) |a| if (eq(a.task, id)) return a.actor;
    return null;
}

const Draft = struct {
    id: Str,
    title: Str,
    kind: Record.Kind,
    target: ?Str,
    base: ?Str,
    body: ?Str,
};

const DraftData = struct { item: Draft, record: Record, request: Str };

fn readDraft(c: Session, q: *sql.sqlite3_stmt, full: bool) !DraftData {
    const arena = c.state.project.arena;
    const key = try sqlite.copyColumn(arena, q, 0);
    const body = try sqlite.copyColumn(arena, q, 1);
    const rec = try Record.parse(arena, key, body, null);
    return .{
        .record = rec,
        .request = try sqlite.copyColumn(arena, q, 4),
        .item = .{
            .id = key,
            .title = rec.summary.title,
            .kind = rec.summary.type,
            .base = try sqlite.copyOptionalColumn(arena, q, 2),
            .target = try sqlite.copyOptionalColumn(arena, q, 3),
            .body = if (full) body else null,
        },
    };
}

pub fn draftData(c: Session, id: Str) !DraftData {
    const q = try c.state.prepare("SELECT id,body,base,target,request FROM drafts WHERE id=?", .{id});
    defer _ = sql.sqlite3_finalize(q);
    if (!try sqlite.step(q)) return error.MissingRecord;
    return c.readDraft(q, true);
}

pub fn listDrafts(c: Session, out: Output, limit: ?usize) !void {
    const s = c.state;
    if (!out.json and !out.quiet) {
        var overview: @import("Overview.zig") = .{};
        try overview.addDrafts(c, .{ .op = .overview, .limit = limit });
        return overview.printRows(out);
    }
    var items: std.ArrayList(Draft) = .empty;
    const q = try s.prepare("SELECT id,body,base,target,request FROM drafts ORDER BY rowid", .{});
    defer _ = sql.sqlite3_finalize(q);
    while (try sqlite.step(q)) {
        try items.append(s.project.arena, (try c.readDraft(q, false)).item);
        if (items.items.len == limit) break;
    }
    if (out.json) return out.result(items.items);
    for (items.items) |item| try out.printId(item.id);
}

pub fn drafts(c: Session, out: Output, cmd: commands.Draft, id: Str, title: ?Str, message: ?Str, suggest: bool) !void {
    const s = c.state;
    const p = s.project;
    const data = try c.draftData(id);
    const d = data.item;
    if (cmd == .edit) {
        var rec = data.record;
        if (title) |value| rec = try p.revised(rec, &.{.{ .title = value }});
        if (message) |value| rec = try p.revised(rec, &.{.{ .append = .{ .section = "Notes", .text = value } }});
        if (title == null and message == null) return error.InvalidInput;
        try s.write("UPDATE drafts SET body=?, request=? WHERE id=?", .{ rec.text, try s.id("submit-"), d.id });
    } else {
        if (cmd == .submit) {
            if (d.target != null and suggest) return error.InvalidInput;
            try c.publish(out, .{ .op = if (d.target != null) .update else if (suggest) .suggest else .create, .text = d.body, .id = d.target, .revision = d.base, .key = data.request }, false);
            return s.write("DELETE FROM drafts WHERE id=?", .{d.id});
        }
        if (cmd != .discard) return error.InvalidInput;
        try s.write("DELETE FROM drafts WHERE id=?", .{d.id});
    }
    if (out.json) return out.result(.{ .id = d.id });
    return out.printId(d.id);
}

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

pub fn policy(c: Session, out: Output, cmd: commands.Policy, name: ?Str, value: ?Str, rule: api.Delegation) !void {
    const s = c.state;
    const p = s.project;
    const remote = try s.setting("url") != null;
    if (remote and cmd != .show) return error.AccessDenied;
    if (cmd == .set) {
        const v = value.?;
        const setting = name.?;
        if (eq(setting, "acceptance")) {
            _ = std.meta.stringToEnum(State.Acceptance, v) orelse return error.InvalidInput;
        } else if (eq(setting, "checks")) {
            if (!eq(v, "required") and !eq(v, "optional")) return error.InvalidInput;
        } else if (eq(setting, "offline")) {
            _ = std.fmt.parseUnsigned(u32, v, 10) catch return error.InvalidInput;
        } else return error.InvalidInput;
        try s.exec("BEGIN IMMEDIATE");
        errdefer s.rollback();
        if (eq(setting, "acceptance")) try s.set("delegation", try s.encode(rule));
        try s.set(setting, v);
        try s.exec("COMMIT");
    } else if (cmd == .grant) {
        try validateName(name.?);
        const role = std.meta.stringToEnum(api.Role, value.?) orelse return error.InvalidInput;
        var secret: [32]u8 = undefined;
        try p.io.randomSecure(&secret);
        const token = try p.arena.print("lb_{s}", .{std.fmt.bytesToHex(secret, .lower)});
        try s.exec("BEGIN IMMEDIATE");
        errdefer s.rollback();
        try s.write("UPDATE attempts SET status='revoked' WHERE actor=? AND status='active'", .{name.?});
        try s.write("INSERT OR REPLACE INTO grants VALUES(?,?,?)", .{ name.?, @tagName(role), try Record.revision(p.arena, token) });
        try s.exec("COMMIT");
        if (out.json) return out.result(.{ .agent = name.?, .role = role, .token = token });
        return out.printId(token);
    } else if (cmd == .revoke) {
        try s.exec("BEGIN IMMEDIATE");
        errdefer s.rollback();
        try s.write("DELETE FROM grants WHERE actor=?", .{name.?});
        try s.write("UPDATE attempts SET status='revoked' WHERE actor=? AND status='active'", .{name.?});
        try s.exec("COMMIT");
    }
    const rules = if (remote) (try c.send(.{ .op = .policy })).policy.? else try api.Policy.load(s);
    const Grant = struct { agent: Str, role: Str };
    var grants: std.ArrayList(Grant) = .empty;
    if (!remote) {
        const q = try s.prepare("SELECT actor,role FROM grants ORDER BY actor", .{});
        defer _ = sql.sqlite3_finalize(q);
        while (try sqlite.step(q)) try grants.append(p.arena, .{ .agent = try sqlite.copyColumn(p.arena, q, 0), .role = try sqlite.copyColumn(p.arena, q, 1) });
    }
    if (out.json) {
        if (remote) return out.result(rules);
        return out.result(.{ .delegation = rules.delegation, .acceptance = rules.acceptance, .checks = rules.checks, .offline = rules.offline, .grants = grants.items });
    }
    try out.term.writer.print("Acceptance  {t}\nChecks      {s}\nOffline     {s} seconds\n", .{ rules.acceptance, rules.checks, rules.offline });
    if (rules.acceptance == .automatic) try out.term.writer.print("Accept      {s} from {s}, check {t}\n", .{ if (rules.delegation.kind) |kind| @tagName(kind) else "task and notes", rules.delegation.from orelse "project members", rules.delegation.require });
    for (grants.items) |grant| try out.term.writer.print("{s}  {s}\n", .{ grant.agent, grant.role });
}

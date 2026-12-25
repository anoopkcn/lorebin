const Policy = @This();
const std = @import("std");
const State = @import("State.zig");
const Project = @import("Project.zig");
const Record = @import("../model/Record.zig");
const Role = @import("../engine/Eligibility.zig").Role;
const index = @import("../search/Index.zig");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Str = []const u8;

acceptance: State.Acceptance,
checks: Str,
offline: Str,
delegation: Delegation,

pub fn load(s: State) !Policy {
    return .{
        .acceptance = try s.acceptance(),
        .checks = try s.setting("checks") orelse "optional",
        .offline = try s.setting("offline") orelse "0",
        .delegation = try Delegation.load(s),
    };
}

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

pub const Delegation = struct {
    from: ?Str = null,
    kind: ?Record.Kind = null,
    require: enum { none, metric, command, subject } = .none,

    pub fn load(s: State) !Delegation {
        return s.decode(Delegation, try s.setting("delegation") orelse "{}");
    }

    pub fn allows(rule: Delegation, p: Project, sender: Str, rec: Record) !bool {
        const kind = rec.summary.type;
        if (kind != .task and kind != .note) return false;
        if (rule.kind) |k| if (kind != k) return false;
        if (rule.from) |who| if (!eq(sender, who)) return false;
        switch (rule.require) {
            .none => {},
            .subject => if (rec.subject == null) return false,
            .command => if (kind != .note or rec.content.execution.command == null) return false,
            .metric => if (kind != .note or !rec.content.data.hasMetric()) return false,
        }
        if ((try index.duplicates(p, null, rec.summary.title, kind, rec.files)).len != 0) return false;
        for (rec.links) |link| {
            if (!Project.isId(link.target) or !try p.hasRecord(link.target)) return false;
            if (link.properties.revision != null) {
                const target = try p.read(link.target);
                if (!link.matchesVersion(target.summary.revision, target.statement.bytes)) return false;
            }
        }
        return true;
    }
};

fn requireLocal(s: State) !void {
    if (try s.setting("url") != null) return error.AccessDenied;
}

pub fn set(s: State, name: Str, value: Str, rule: Delegation) !void {
    try requireLocal(s);
    if (eq(name, "acceptance")) {
        _ = std.meta.stringToEnum(State.Acceptance, value) orelse return error.InvalidInput;
    } else if (eq(name, "checks")) {
        if (!eq(value, "required") and !eq(value, "optional")) return error.InvalidInput;
    } else if (eq(name, "offline")) {
        _ = std.fmt.parseUnsigned(u32, value, 10) catch return error.InvalidInput;
    } else return error.InvalidInput;
    try s.exec("BEGIN IMMEDIATE");
    errdefer s.rollback();
    if (eq(name, "acceptance")) try s.set("delegation", try s.encode(rule));
    try s.set(name, value);
    try s.exec("COMMIT");
}

pub fn validateName(actor: Str) !void {
    if (actor.len == 0 or actor.len > 128) return error.InvalidInput;
    for (actor) |c| if (!std.ascii.isAlphanumeric(c) and std.mem.findScalar(u8, "_-@.", c) == null) return error.InvalidInput;
}

pub const Credential = struct { agent: Str, role: Role, token: Str };
pub const Grant = struct { agent: Str, role: Str };

pub fn grant(s: State, name: Str, role_name: Str) !Credential {
    try requireLocal(s);
    try validateName(name);
    const role = std.meta.stringToEnum(Role, role_name) orelse return error.InvalidInput;
    var secret: [32]u8 = undefined;
    try s.project.io.randomSecure(&secret);
    const token = try s.project.arena.print("lb_{s}", .{std.fmt.bytesToHex(secret, .lower)});
    const credential = Credential{ .agent = name, .role = role, .token = token };
    try changeGrant(s, name, credential);
    return credential;
}

pub fn revoke(s: State, name: Str) !void {
    try requireLocal(s);
    try changeGrant(s, name, null);
}

fn changeGrant(s: State, actor: Str, credential: ?Credential) !void {
    try s.exec("BEGIN IMMEDIATE");
    errdefer s.rollback();
    try s.write("UPDATE attempts SET status='revoked' WHERE actor=? AND status='active'", .{actor});
    if (credential) |access| {
        try s.write("INSERT OR REPLACE INTO grants VALUES(?,?,?)", .{ actor, @tagName(access.role), try Record.revision(s.project.arena, access.token) });
    } else try s.write("DELETE FROM grants WHERE actor=?", .{actor});
    try s.exec("COMMIT");
}

pub fn grants(s: State) ![]const Grant {
    try requireLocal(s);
    const arena = s.project.arena;
    var rows: std.ArrayList(Grant) = .empty;
    const q = try s.prepare("SELECT actor,role FROM grants ORDER BY actor", .{});
    defer _ = sql.sqlite3_finalize(q);
    while (try sqlite.step(q)) try rows.append(arena, .{ .agent = try sqlite.copyColumn(arena, q, 0), .role = try sqlite.copyColumn(arena, q, 1) });
    return rows.items;
}

test "replacing access revokes the previous lease and joined checkouts cannot grant access" {
    const testing = std.testing;
    var tmp: @import("../testing/TestProject.zig") = undefined;
    const p = try tmp.open();
    defer tmp.close();
    const s = try State.open(p);
    defer s.close();
    _ = try grant(s, "worker", "worker");
    try s.write("INSERT INTO attempts VALUES('a-1','a','worker',1,?,'active','rev')", .{s.now() + 60});
    try testing.expect(try s.active("a") != null);
    _ = try grant(s, "worker", "reader");
    try testing.expect(try s.active("a") == null);
    try testing.expectEqualStrings("reader", (try grants(s))[0].role);
    try revoke(s, "worker");
    try testing.expectEqual(0, (try grants(s)).len);
    try s.set("url", "unix:service.sock");
    try testing.expectError(error.AccessDenied, grant(s, "worker", "editor"));
    try testing.expectError(error.AccessDenied, set(s, "checks", "optional", .{}));
    try testing.expectError(error.AccessDenied, revoke(s, "worker"));
}

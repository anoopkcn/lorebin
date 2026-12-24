const checkout = @import("checkout.zig");
const lorebin = @import("lorebin");
const Session = @This();
const std = @import("std");
const State = lorebin.storage.State;
const commands = @import("commands.zig");
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const Record = lorebin.Record;
const Output = @import("Output.zig");
const Drafts = lorebin.storage.Drafts;
const Policy = lorebin.storage.Policy;
const Str = []const u8;

init: std.process.Init,
state: State,
actor: Str,
key: ?Str,

pub fn open(init: std.process.Init, project: Project, agent: ?Str, key: ?Str) !Session {
    const actor = agent orelse init.environ_map.get("LOREBIN_AGENT") orelse init.environ_map.get("USER") orelse "local";
    try Policy.validateName(actor);
    return .{ .init = init, .state = try State.open(project), .actor = actor, .key = key };
}

pub fn close(c: Session) void {
    c.state.close();
}

pub fn shared(c: Session) !bool {
    return try c.state.setting("url") != null or try c.state.setting("hosted") != null;
}

pub fn query(c: Session, request: lorebin.Query) !lorebin.Reply {
    return c.send(.{ .query = request });
}

pub fn mutate(c: Session, command: lorebin.Command) !lorebin.Reply {
    if (c.init.environ_map.get("LOREBIN_ALLOW_WRITES") != null) {
        switch (command) {
            inline .accept_work, .request_changes => |op| {
                if (op.revision == null) return error.RevisionRequired;
                if (c.key == null or c.key.?.len == 0) return error.RequestIdRequired;
            },
            else => {},
        }
    }
    return c.send(.{ .mutation = command });
}

pub fn process(c: Session, dry_run: bool) !lorebin.Reply {
    return c.send(.{ .process = dry_run });
}

fn send(c: Session, action: lorebin.commands.Action) !lorebin.Reply {
    const s = c.state;
    if (s.project.readOnly() and action.writes()) return error.ReadOnly;
    if (try s.setting("url")) |url| {
        return lorebin.http.send(s, c.init.environ_map, url, action, c.key);
    }
    const reg = Registry.openLocal(c.init, s.project);
    defer if (reg) |g| g.close();
    return lorebin.Queue.init(s, reg, .{ .name = c.actor }).execute(action, c.key);
}

pub fn queryForOutput(c: Session, out: Output, request: lorebin.Query) !lorebin.Reply {
    var selection = request;
    switch (selection) {
        .history => |*r| r.compact = out.quiet and !out.json,
        .status => |*r| r.compact = true,
        inline .list, .suggestions => |*r| r.compact = out.tty and !out.quiet and try c.shared(),
        else => {},
    }
    return c.query(selection);
}

pub const Publication = Drafts.Publication;

pub fn publish(c: Session, out: Output, publication: Publication, draft: bool) !void {
    if (draft) {
        const saved = try Drafts.save(c.state, publication);
        if (out.json) return out.result(saved);
        return out.printId(saved.id);
    }
    if (publication == .suggest and !try c.shared()) {
        const s = c.state;
        const p = s.project;
        const here = p.id;
        const rec = try Record.parse(p.arena, "", publication.suggest, null);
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
        const registry = try checkout.registry(c.init, p, true);
        defer registry.close();
        const item = try lorebin.storage.Suggestion.send(registry, p, .{ .id = try s.id("s-"), .state = .{ .sender = here, .recipient = here }, .type = rec.summary.type, .source = source, .title = rec.summary.title, .properties = properties.written(), .body = std.mem.trim(u8, rec.text[start..], "\r\n") }, false);
        if (out.json) return out.result(item.view(here));
        return out.printId(item.id);
    }
    const result = try c.mutate(publication.mutation());
    if (result.record) |rec| return out.saved(rec);
    if (out.json) return out.result(.{ .id = result.id.?, .status = "pending" });
    try out.printId(result.id.?);
}

pub fn draftId(c: Session, prefix: Str) !?Str {
    return Drafts.resolve(c.state, prefix) catch |err| {
        if (err == error.Ambiguous) @import("terminal.zig").diagnostic(.red, "Multiple drafts match '{s}'. Use the full ID.", .{prefix});
        return err;
    };
}

pub fn workOwner(start: std.process.Init, project: Project, id: Str) !?Str {
    _ = project.meta.statFile(project.io, "state/lorebin.sqlite", .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
    const c = try Session.open(start, project, null, null);
    defer c.close();
    if (try c.state.setting("url") == null) return c.state.workOwner(id);
    const reply = try c.query(.{ .list = .{ .id = id } });
    for (reply.attempts) |a| if (eq(a.task, id)) return a.actor;
    return null;
}

pub fn draftData(c: Session, id: Str) !Drafts.Data {
    return Drafts.load(c.state, id);
}

pub fn listDrafts(c: Session, out: Output, limit: ?usize) !void {
    const s = c.state;
    if (!out.json and !out.quiet) {
        var overview: lorebin.Overview = .{};
        try overview.addDrafts(s, c.init, .{ .limit = limit });
        return @import("OverviewOutput.zig").printRows(overview, out);
    }
    const items = try Drafts.list(s, limit);
    if (out.json) return out.result(items);
    for (items) |item| try out.printId(item.id);
}

pub fn drafts(c: Session, out: Output, cmd: commands.Draft, id: Str, title: ?Str, message: ?Str, suggest: bool) !void {
    const data = try c.draftData(id);
    switch (cmd) {
        .edit => try Drafts.edit(c.state, data, title, message),
        .discard => try Drafts.remove(c.state, data),
        .submit => {
            var submission = c;
            submission.key = data.request;
            try submission.publish(out, try data.publication(suggest), false);
            return Drafts.remove(c.state, data);
        },
        .list => return error.InvalidInput,
    }
    if (out.json) return out.result(.{ .id = id });
    return out.printId(id);
}

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

pub fn policy(c: Session, out: Output, cmd: commands.Policy, name: ?Str, value: ?Str, rule: Policy.Delegation) !void {
    const s = c.state;
    switch (cmd) {
        .show => {},
        .set => try Policy.set(s, name orelse return error.InvalidInput, value orelse return error.InvalidInput, rule),
        .revoke => try Policy.revoke(s, name orelse return error.InvalidInput),
        .grant => {
            const credential = try Policy.grant(s, name orelse return error.InvalidInput, value orelse return error.InvalidInput);
            if (out.json) return out.result(credential);
            return out.printId(credential.token);
        },
    }
    const remote = try s.setting("url") != null;
    const rules = if (remote) (try c.query(.policy)).policy orelse return error.InvalidResponse else try Policy.load(s);
    const grants = if (remote) &.{} else try Policy.grants(s);
    if (out.json) {
        if (remote) return out.result(rules);
        return out.result(.{ .delegation = rules.delegation, .acceptance = rules.acceptance, .checks = rules.checks, .offline = rules.offline, .grants = grants });
    }
    try out.term.writer.print("Acceptance  {t}\nChecks      {s}\nOffline     {s} seconds\n", .{ rules.acceptance, rules.checks, rules.offline });
    if (rules.acceptance == .automatic) try out.term.writer.print("Accept      {s} from {s}, check {t}\n", .{ if (rules.delegation.kind) |kind| @tagName(kind) else "task and notes", rules.delegation.from orelse "project members", rules.delegation.require });
    for (grants) |grant| try out.term.writer.print("{s}  {s}\n", .{ grant.agent, grant.role });
}

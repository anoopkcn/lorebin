const lorebin = @import("lorebin");
const Session = @This();
const std = @import("std");
const mem = std.mem;
const State = lorebin.storage.State;
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const Suggestion = lorebin.storage.Suggestion;
const Record = lorebin.Record;
const Output = @import("Output.zig");
const diagnostic = Output.diagnostic;
const arguments = @import("arguments.zig");
const checkout = arguments.checkout;
const commands = arguments.commands;
const eq = arguments.eq;
const Drafts = lorebin.storage.Drafts;
const Policy = lorebin.storage.Policy;
const Str = []const u8;

pub const Item = union(enum) { record: Str, suggestion: Suggestion };

pub fn resolveItem(project: Project, registry: ?Registry, target: Project.Reference) !Item {
    const ref = target.ref;
    if (target.project) |id| {
        if (!eq(project.id, id)) return error.ExternalEdit;
        return .{ .record = try project.resolve(ref) };
    }
    const id = project.resolve(ref) catch |err| if (err == error.MissingRecord) null else return err;
    const suggestion = if (!Project.isId(ref) and registry != null)
        Suggestion.get(registry.?, project.id, null, ref) catch |err| if (err == error.NoSuggestion) null else return err
    else
        null;
    if (suggestion) |item| {
        if (id == null) return .{ .suggestion = item };
        diagnostic(.red, "Multiple items match '{s}'. Use the full ID or PROJECT/ID for a record.", .{ref});
        return error.Ambiguous;
    }
    return .{ .record = id orelse return error.MissingItem };
}

init: std.process.Init,
state: State,
actor: Str,
key: ?Str,
request: ?State.Prepared = null,

pub fn previous(c: Session) ?lorebin.Command {
    const r = c.request orelse return null;
    return r.previous;
}

pub fn open(init: std.process.Init, project: Project, agent: ?Str, key: ?Str) !Session {
    const actor = agent orelse init.environ_map.get("LOREBIN_AGENT") orelse init.environ_map.get("USER") orelse "local";
    try Policy.validateName(actor);
    return .{ .init = init, .state = try State.open(project), .actor = actor, .key = key };
}

pub fn from(init: std.process.Init, project: Project, args: arguments.Args) !Session {
    var c = try open(init, project, args.agent, args.key);
    errdefer c.close();
    if (args.retry == .prepared) {
        c.request = try State.Prepared.load(c.state, c.actor, args.key.?, args.retry.prepared);
    }
    return c;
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
    const r = c.request orelse return c.send(.{ .mutation = command });
    if (r.previous) |prior| return c.send(.{ .mutation = prior });
    const s = c.state;
    try r.save(s, command);
    return c.send(.{ .mutation = command }) catch |err| {
        switch (err) {
            error.Offline, error.InvalidResponse, error.PendingConflict, error.IndexFailed => {},
            else => try r.discard(s),
        }
        return err;
    };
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

pub fn publish(c: Session, out: Output, publication: Drafts.Publication, draft: bool) !void {
    if (draft) {
        const saved = try Drafts.save(c.state, publication);
        if (out.json) return out.result(saved);
        const data = try c.draftData(saved.id);
        return out.receipt("Saved draft", .green, saved.id, @tagName(data.item.kind), data.item.title);
    }
    if (publication == .suggest and !try c.shared()) {
        const s = c.state;
        const p = s.project;
        const here = p.id;
        const rec = try Record.parse(p.arena, "", publication.suggest, null);
        var properties = std.Io.Writer.Allocating.init(p.arena);
        var source: ?Str = null;
        for (rec.properties) |prop| {
            if (eq(prop.key, "TYPE") or eq(prop.key, "CREATED") or eq(prop.key, "UPDATED") or eq(prop.key, "STATUS")) continue;
            if (eq(prop.key, "SOURCE")) {
                if (source != null or mem.findScalar(u8, prop.value, ',') != null) return error.InvalidInput;
                source = prop.value;
            } else try properties.writer.print("- {s}: {s}\n", .{ prop.key, prop.value });
        }
        const registry = try checkout.registry(c.init, p, true);
        defer registry.close();
        const item = try Suggestion.send(registry, p, .{ .id = try s.id("s-"), .state = .{ .sender = here, .recipient = here }, .type = rec.summary.type, .source = source, .title = rec.summary.title, .properties = properties.written(), .body = mem.trim(u8, rec.text[rec.bodyOffset()..], "\r\n") }, false);
        if (out.json) return out.result(item.view(here));
        return out.receipt("Suggested", .green, item.id, @tagName(item.type), item.title);
    }
    const result = try c.mutate(publication.mutation());
    if (result.record) |rec| {
        if (publication != .update) return out.saved("Added", rec);
        if (out.json or !eq(publication.update.revision.bytes, rec.revision)) return out.saved("Updated", rec);
        return out.receipt("Unchanged", .dim, rec.id, @tagName(rec.type), rec.title);
    }
    if (out.json) return out.result(.{ .id = result.id.?, .status = "pending" });
    try out.receiptId("Suggested", result.id.?);
}

pub fn draftId(c: Session, prefix: Str) !?Str {
    return Drafts.resolve(c.state, prefix) catch |err| {
        if (err == error.Ambiguous) diagnostic(.red, "Multiple drafts match '{s}'. Use the full ID.", .{prefix});
        return err;
    };
}

pub fn sessionItemId(c: Session, ref: Str, partial: bool) !?Str {
    const draft = mem.startsWith(u8, ref, "d-");
    if (!draft and !try c.shared()) return null;
    if (!partial) return ref;
    const id = if (draft) try c.draftId(ref) orelse return null else ref;
    const p = c.state.project;
    const reg = Registry.openLocal(c.init, p);
    defer if (reg) |registry| registry.close();
    if (resolveItem(p, reg, .{ .ref = ref })) |_| {
        if (!draft) return null;
        diagnostic(.red, "Multiple items match '{s}'. Use the full ID.", .{ref});
        return error.Ambiguous;
    } else |err| if (err != error.MissingItem) return err;
    return id;
}

pub fn workOwner(start: std.process.Init, project: Project, id: Str) !?Str {
    if (try Registry.read(project)) |reg| reg.close() else return null;
    const c = try Session.open(start, project, null, null);
    defer c.close();
    if (try c.state.setting("url") == null) return c.state.workOwner(id);
    const reply = try c.query(.{ .list = .{ .id = id } });
    for (reply.claims) |a| if (eq(a.task, id)) return a.actor;
    return null;
}

pub fn draftData(c: Session, id: Str) !Drafts.Data {
    return Drafts.load(c.state, id);
}

pub fn drafts(c: Session, out: Output, cmd: commands.Draft, id: Str, title: ?Str, message: ?Str, suggest: bool) !void {
    const data = try c.draftData(id);
    switch (cmd) {
        .edit => try Drafts.edit(c.state, data, title, message),
        .discard => try Drafts.remove(c.state, data),
        .submit => {
            var submission = c;
            submission.key = data.request;
            const p = c.state.project;
            const local = !try c.shared();
            const review = suggest or (local and try p.isLinkedWorktree());
            if (review and local and data.item.target != null) {
                const registry = try checkout.registry(c.init, p, true);
                defer registry.close();
                const item = try Suggestion.send(registry, p, .{
                    .id = try c.state.id("s-"),
                    .state = .{ .sender = p.id, .recipient = p.id },
                    .type = data.item.kind,
                    .title = try p.arena.print("Edit {s} ({s})", .{ data.item.title, data.item.target.? }),
                    .body = data.item.body,
                    .edit_target = data.item.target,
                    .source = null,
                    .edit_base = data.item.base,
                }, false);
                if (out.json) try out.result(item.view(p.id)) else try out.receipt("Suggested", .green, item.id, @tagName(item.type), item.title);
            } else try submission.publish(out, try data.publication(review), false);
            return Drafts.remove(c.state, data);
        },
        .list => return error.InvalidInput,
    }
    if (out.json) return out.result(.{ .id = id });
    return out.receipt(if (cmd == .discard) "Discarded draft" else "Updated draft", .green, id, @tagName(data.item.kind), title orelse data.item.title);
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
    const arena = s.project.arena;
    var list = out.list();
    try list.property("Acceptance", @tagName(rules.acceptance));
    if (rules.acceptance == .automatic) {
        const kind = if (rules.delegation.kind) |k| @tagName(k) else "tasks and notes";
        try list.property("Accept", try arena.print("{s} from {s}, check {t}", .{ kind, rules.delegation.from orelse "project members", rules.delegation.require }));
    }
    try list.property("Checks", rules.checks);
    try list.property("Offline", try arena.print("{s} seconds", .{rules.offline}));
    if (grants.len == 0) return;
    try list.heading("Access", null);
    for (grants) |grant| try list.line(try arena.print("{s} {s}", .{ grant.agent, grant.role }), null);
}

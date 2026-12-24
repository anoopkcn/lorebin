const std = @import("std");
const State = @import("storage/State.zig");
const Project = @import("storage/Project.zig");
const Record = @import("model/Record.zig");
const Overview = @import("Overview.zig");
const Registry = @import("storage/Registry.zig");
const Str = []const u8;
const Policy = @import("storage/Policy.zig");
const Eligibility = @import("engine/Eligibility.zig");
const Workflow = @import("model/Workflow.zig");
const Command = @import("engine/Command.zig");
const Records = @import("storage/Records.zig");
const Tasks = @import("storage/Tasks.zig");
const Proposals = @import("storage/Proposals.zig");
const Writer = @import("storage/Writer.zig");

pub const Role = Eligibility.Role;
pub const Principal = Eligibility.Principal;
pub const Request = @import("protocol/Request.zig");
pub const Reply = @import("protocol/Reply.zig");
pub const recover = Writer.recover;

const Queue = @This();

state: State,
registry: ?Registry,
actor: Principal,

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

fn authorize(actor: Principal, op: Request.Operation) !void {
    const minimum: Role = switch (op) {
        .timeline, .list, .overview, .inspect, .history, .snapshot, .status, .policy => .reader,
        .create, .change_action, .claim, .renew, .report, .finish, .release, .request_changes, .suggest, .withdraw, .suggestions, .reply, .events => .worker,
        else => .editor,
    };
    if (@backingInt(actor.role) < @backingInt(minimum)) return error.AccessDenied;
}

fn mutate(w: Writer, actor: Principal, command: Command.Mutation) !Reply {
    const s = w.state;
    switch (command) {
        .create => |r| return Records.create(w, actor, r.text),
        .update => |r| return Records.update(w, actor, r),
        .reopen => |r| return Records.reopen(w, actor, r),
        .remove => |r| return Records.remove(w, actor, r),
        .change_action => |r| return Records.change(w, actor, r),
        .claim => |r| return Tasks.claim(s, w.registry, actor, r),
        .renew => |r| return Tasks.renew(s, actor, r),
        .release => |r| return Tasks.release(w, actor, r),
        .report => |r| return Tasks.report(w, actor, r),
        .finish => |r| return Tasks.finish(w, actor, r),
        .accept_work => |r| return Tasks.reviewTask(w, actor, r, null),
        .request_changes => |r| return Tasks.reviewTask(w, actor, .{ .id = r.id, .revision = r.revision }, r.message),
        .suggest => |r| return Proposals.submit(s, actor, r.text),
        .accept => |r| return Proposals.accept(w, actor, r.id, r.kind),
        inline .dismiss, .withdraw => |r, op| return Proposals.respond(s, actor, r.id, @field(Proposals.Response, @tagName(op)), r.message, null),
        inline .review, .request, .reply => |r, op| return Proposals.respond(s, actor, r.id, @field(Proposals.Response, @tagName(op)), r.message, r.section),
    }
}

fn read(s: State, registry: ?Registry, actor: Principal, selection: Command.Query) !Reply {
    const p = s.project;
    switch (selection) {
        .timeline => |r| {
            const id = try Records.resolveRecord(s, registry, r.id);
            const rec = try p.read(id);
            return .{
                .id = id,
                .body = rec.text,
                .record = rec.summary,
                .attempt = if (try s.active(id)) |lease| try Tasks.attempt(s, lease) else null,
            };
        },
        .policy => return .{ .policy = try Policy.load(s) },
        .overview => |r| return .{ .overview = try Overview.load(s, registry, actor, r) },
        .suggestions => |r| return .{ .suggestions = try Proposals.readSuggestions(s, actor, r) },
        .events => |r| return Proposals.events(s, actor, r.id),
        .status, .list => |r| {
            var filter = r;
            if (r.id) |ref| {
                if (!Project.isId(ref)) filter.id = try Records.resolveRecord(s, registry, ref);
            }
            var reply = try Tasks.listTasks(s, actor, if (selection == .status) .status else .list, filter);
            reply.actor = actor.name;
            reply.project = p.id;
            reply.generation = try s.generation();
            reply.authority = try s.setting("authority");
            return reply;
        },
        .inspect => |r| {
            const a = try Tasks.attempt(s, r.id);
            return .{ .id = a.id, .attempt = a, .record = (try p.read(a.task)).summary };
        },
        .history => |r| {
            const id = r.id;
            if (r.revision) |rev| {
                const body = try s.get("SELECT body FROM versions WHERE id=? AND revision=?", .{ id, rev.bytes }) orelse return error.MissingRecord;
                return .{ .id = id, .body = body };
            }
            const versions = try s.history(id, r.compact);
            if (r.compact) return .{
                .body = if (versions.revisions.len != 0) try std.mem.join(p.arena, "\n", versions.revisions) else null,
                .archived = versions.archived,
            };
            var reply = Reply{ .items = versions.items, .workflows = versions.workflows, .archived = versions.archived };
            if (reply.workflows.len != 0) try Tasks.taskHistory(s, id, &reply);
            return reply;
        },
    }
}

pub fn open(project: Project, registry: ?Registry, actor: Principal) !Queue {
    try Policy.validateName(actor.name);
    const state = try State.open(project);
    errdefer state.close();
    if (try state.setting("url") != null) return error.AccessDenied;
    try recover(state, registry);
    return .{ .state = state, .registry = registry, .actor = actor };
}

pub fn close(queue: Queue) void {
    queue.state.close();
}

pub fn query(queue: Queue, selection: Command.Query) !Reply {
    return queue.execute(.{ .query = selection }, null);
}

pub fn submit(queue: Queue, command: Command.Mutation, key: ?Str) !Reply {
    return queue.execute(.{ .mutation = command }, key);
}

pub fn execute(queue: Queue, action: Command.Action, key: ?Str) anyerror!Reply {
    const packet = Request.encode(action).routed(.{ .key = key });
    try authorize(queue.actor, packet.op);
    try packet.validate();
    return queue.dispatch(action, packet);
}

pub fn perform(s: State, registry: ?Registry, actor: Principal, r: Request) anyerror!Reply {
    const queue: Queue = .{ .state = s, .registry = registry, .actor = actor };
    try authorize(actor, r.op);
    return queue.dispatch(try r.decode(), r);
}

fn dispatch(queue: Queue, action: Command.Action, r: Request) anyerror!Reply {
    const s = queue.state;
    const registry = queue.registry;
    const actor = queue.actor;
    if (try s.setting("url") != null) return error.AccessDenied;
    if (r.id) |id| switch (r.op) {
        .update, .history, .remove => if (!Project.isId(id)) return error.InvalidInput,
        else => {},
    };
    try recover(s, registry);
    if (r.generation) |generation| try s.validate(generation);
    if (r.project) |id| if (!eq(id, s.project.id orelse "")) return error.GenerationChanged;
    switch (action) {
        .process => |dry_run| return queue.process(dry_run),
        .query => |selection| {
            const reply = try read(s, registry, actor, selection);
            if (r.compact and (selection == .list or selection == .suggestions)) {
                return .{ .overview = try Overview.fromList(s, registry, actor, reply) };
            }
            return reply;
        },
        .mutation => |command| return queue.commit(command, r),
    }
}

fn process(queue: Queue, dry_run: bool) !Reply {
    const s = queue.state;
    const actor = queue.actor;
    if (try s.acceptance() != .automatic) return error.AcceptanceDisabled;
    const delegation = try Policy.Delegation.load(s);
    const pending = try Proposals.readSuggestions(s, actor, .{});
    var accepted: std.ArrayList(Reply.Suggestion) = .empty;
    for (pending) |item| {
        const body = try s.get("SELECT body FROM proposals WHERE id=?", .{item.id}) orelse continue;
        const rec = try Record.parse(s.project.arena, item.id, body, null);
        if (!try delegation.allows(s.project, item.actor, rec)) continue;
        var reviewed = item;
        if (!dry_run) {
            const result = try queue.submit(.{ .accept = .{ .id = item.id } }, item.id);
            reviewed.record = result.id;
            reviewed.status = "accepted";
        }
        try accepted.append(s.project.arena, reviewed);
    }
    return .{ .suggestions = accepted.items };
}

fn commit(queue: Queue, command: Command.Mutation, r: Request) !Reply {
    const s = queue.state;
    const writer = Writer.init(s, queue.registry);
    const receipt = try writer.receipt(queue.actor.name, r);
    if (receipt == .replay) return receipt.replay;
    try s.exec("BEGIN IMMEDIATE");
    errdefer s.rollback();
    var reply = try mutate(writer, queue.actor, command);
    try writer.commit(&reply, receipt.fresh);
    return reply;
}

test "limits follow eligibility and compact status includes every open task" {
    const testing = std.testing;
    var checkout: @import("testing/TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const s = try State.open(p);
    defer s.close();
    const actor = Principal{ .name = "owner" };
    for (0..3) |_| _ = try p.createRecord(null, "Build", .task, "");
    const tasks = (try perform(s, null, actor, .{ .op = .list })).items;
    const first = try perform(s, null, actor, .{ .op = .claim, .id = tasks[0].id });
    const other = Principal{ .name = "worker" };
    _ = try perform(s, null, other, .{ .op = .claim, .id = tasks[1].id });
    const request = Request{ .op = .list, .ready = true, .limit = 1 };
    const ready = try perform(s, null, actor, request);
    try testing.expectEqual(1, ready.items.len);
    try testing.expectEqualStrings(tasks[2].id, ready.items[0].id);
    const mine = try perform(s, null, actor, .{ .op = .list, .mine = true, .descending = true, .limit = 1 });
    try testing.expectEqualStrings(first.id.?, mine.attempts[0].id);
    const full = try perform(s, null, actor, .{ .op = .status });
    const compact = try perform(s, null, actor, .{ .op = .status, .compact = true });
    try testing.expectEqual(3, compact.overview.?.items.counts.tasks);
    try testing.expectEqualDeep(full.attempts, compact.attempts);
    try testing.expectEqual(0, compact.items.len);
    const overview = (try perform(s, null, actor, .{ .op = .overview, .limit = 1 })).overview.?;
    try testing.expectEqual(1, overview.items.tasks.len);
    try testing.expectEqual(3, overview.items.counts.tasks);
    try p.meta.deleteTree(p.io, "cache");
    try p.meta.writeFile(p.io, .{ .sub_path = "cache", .data = "" });
    try testing.expectEqualDeep(ready.items, (try perform(s, null, actor, request)).items);
    const next = try perform(s, null, actor, .{ .op = .claim });
    try testing.expectEqualStrings(tasks[2].id, next.record.?.id);
}

test "a task retains its timeline and custom metadata through completion and reopening" {
    const testing = std.testing;
    var checkout: @import("testing/TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const s = try State.open(p);
    defer s.close();
    const actor = Principal{ .name = "owner" };
    const headers = "- TEAM: client\n";
    const text = try Record.render(p.arena, p.io, "Example", .task, headers);
    const id = (try perform(s, null, actor, .{ .op = .create, .text = text })).id.?;
    const prior = try p.read(id);
    const update = try p.revised(prior, &.{.{ .title = "Renamed" }});
    _ = try perform(s, null, actor, .{ .op = .update, .id = id, .revision = prior.summary.revision, .text = update.text });
    const lease = (try perform(s, null, actor, .{ .op = .claim, .id = id })).id.?;
    const done = Request{ .op = .finish, .id = lease };
    try testing.expect(std.mem.endsWith(u8, try s.encode(done), "\"after\":null}"));
    _ = try perform(s, null, actor, done);
    _ = try perform(s, null, actor, .{ .op = .reopen, .id = id });
    const reopened = try p.read(id);
    try testing.expectEqualStrings("Renamed", reopened.summary.title);
    try testing.expect(std.mem.find(u8, reopened.text, headers) != null);
    try testing.expectEqual(4, reopened.actions.len);
    try testing.expectEqualStrings("reopen", reopened.actions[3].action);
    try testing.expectEqualStrings("close", reopened.actions[2].action);
    try testing.expectEqualStrings(reopened.actions[1].revision, reopened.actions[3].revision);
    try testing.expectError(error.InvalidInput, perform(s, null, actor, .{ .op = .update, .id = id, .revision = reopened.summary.revision, .text = text }));
}

test "workers and editors can add every type but only the owner changes a rule" {
    const testing = std.testing;
    var checkout: @import("testing/TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const s = try State.open(p);
    defer s.close();
    const editor = Principal{ .name = "editor", .role = .editor };
    const alice = Principal{ .name = "alice", .role = .worker };
    for (std.enums.values(Record.Kind)) |kind| {
        const text = try Record.render(p.arena, p.io, "Added", kind, "- SUBJECT: retries\n");
        for ([_]Principal{ alice, editor }) |actor| {
            const added = try perform(s, null, actor, .{ .op = .create, .text = text });
            if (kind != .rule) continue;
            const old = try p.read(added.id.?);
            try testing.expectError(error.RuleOwner, perform(s, null, editor, .{ .op = .update, .id = old.summary.id, .revision = old.summary.revision, .text = old.text }));
            for ([_]struct { Str, Str }{
                .{ "- CONTEXT: os=macos\n", "" },
                .{ "", "+supersedes" },
            }) |entry| {
                const context, const suffix = entry;
                const link = try p.arena.print("- SUBJECT: retries\n{s}- EXTENDS: {s}{s}\n", .{ context, old.summary.id, suffix });
                const change = try Record.render(p.arena, p.io, "Changed", .rule, link);
                try testing.expectError(error.RuleOwner, perform(s, null, actor, .{ .op = .create, .text = change }));
                const suggestion = (try perform(s, null, alice, .{ .op = .suggest, .text = change })).id.?;
                try testing.expectError(error.RuleOwner, perform(s, null, editor, .{ .op = .accept, .id = suggestion, .kind = .rule }));
            }
            const link = try p.arena.print("- SUBJECT: logging\n- EXTENDS: {s}\n", .{old.summary.id});
            const extension = try Record.render(p.arena, p.io, "Extension", .rule, link);
            _ = try perform(s, null, actor, .{ .op = .create, .text = extension });
        }
        try testing.expectError(error.AccessDenied, perform(s, null, .{ .name = "reader", .role = .reader }, .{ .op = .create, .text = text }));
    }
    const rule = try Record.render(p.arena, p.io, "Suggested", .rule, "");
    const suggestion = (try perform(s, null, alice, .{ .op = .suggest, .text = rule })).id.?;
    try testing.expectError(error.AccessDenied, perform(s, null, alice, .{ .op = .accept, .id = suggestion, .kind = .rule }));
    try testing.expectError(error.RuleApproval, perform(s, null, editor, .{ .op = .accept, .id = suggestion }));
    const accepted = try perform(s, null, editor, .{ .op = .accept, .id = suggestion, .kind = .rule });
    try testing.expectEqual(Record.Kind.rule, accepted.record.?.type);
}

test "review leases and rework stay bound to the submitted task revision" {
    const testing = std.testing;
    var checkout: @import("testing/TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const s = try State.open(p);
    defer s.close();
    const editor = Principal{ .name = "editor", .role = .editor };
    const alice = Principal{ .name = "alice", .role = .worker };
    const bob = Principal{ .name = "bob", .role = .worker };
    const text = try Record.render(p.arena, p.io, "Task", .task, "- REVIEW: both\n- SLUG: config\n");
    const id = (try perform(s, null, editor, .{ .op = .create, .text = text })).id.?;
    const impl = (try perform(s, null, alice, .{ .op = .claim, .id = "config" })).id.?;
    const submission = try perform(s, null, alice, .{ .op = .finish, .id = impl, .commit = "abcdef0" });
    const approval = Request{ .op = .accept_work, .id = id, .revision = submission.record.?.revision };
    try testing.expectError(error.AccessDenied, perform(s, null, alice, approval));
    _ = try perform(s, null, editor, approval);
    const poll = Request{ .op = .claim, .review = true };
    try testing.expect((try perform(s, null, alice, poll)).empty);
    const review = (try perform(s, null, bob, poll)).id.?;
    try s.write("UPDATE attempts SET expiry=0 WHERE id=?", .{review});
    try testing.expectError(error.StaleAttempt, perform(s, null, bob, .{ .op = .finish, .id = review }));
    try testing.expectError(error.AccessDenied, perform(s, null, bob, .{ .op = .request_changes, .id = id, .message = "Change" }));
    const next = (try perform(s, null, bob, poll)).id.?;
    const failed = try perform(s, null, bob, .{ .op = .report, .id = next, .passed = false, .text = try Record.render(p.arena, p.io, "Check failed", .note, "") });
    const change = Request{ .op = .request_changes, .id = id, .message = "Change", .key = "reject" };
    _ = try perform(s, null, bob, change);
    const fix = (try perform(s, null, alice, .{ .op = .claim })).id.?;
    _ = try perform(s, null, alice, .{ .op = .finish, .id = fix, .commit = "abcdef1" });
    _ = try perform(s, null, bob, change);
    try testing.expectError(error.StaleRevision, perform(s, null, editor, approval));
    try testing.expectError(error.StaleAttempt, perform(s, null, bob, .{ .op = .renew, .id = next }));
    const versions = try perform(s, null, editor, .{ .op = .history, .id = id });
    try testing.expectEqual(Workflow.Phase.submitted, versions.workflows[0].workflow.phase());
    try testing.expectEqual(Workflow.Phase.changes_requested, versions.workflows[1].workflow.phase());
    try testing.expectEqual(Workflow.Phase.review, versions.workflows[2].workflow.phase());
    try testing.expectEqualStrings("abcdef1", versions.workflows[0].workflow.commit().?);
    try testing.expectEqualStrings("abcdef0", versions.workflows[2].workflow.commit().?);
    try testing.expectEqualStrings("config", versions.items[2].slug.?);
    try testing.expectEqual(4, versions.attempts.len);
    try testing.expectEqualStrings("released", versions.attempts[1].status);
    try testing.expectEqualStrings("Change", versions.attempts[1].reason.?);
    try testing.expectEqualStrings("expired", versions.attempts[2].status);
    try testing.expectEqual(1, versions.reports.len);
    try testing.expectEqualStrings(next, versions.reports[0].attempt);
    try testing.expectEqualStrings(failed.id.?, versions.reports[0].id);
    try testing.expectEqualStrings(failed.record.?.revision, versions.reports[0].revision);
    try testing.expect(versions.reports[0].check == .failed);
    const compact = try perform(s, null, editor, .{ .op = .history, .id = id, .compact = true });
    try testing.expect(compact.items.len == 0 and compact.workflows.len == 0 and compact.attempts.len == 0 and compact.reports.len == 0);
    var lines = std.mem.splitScalar(u8, compact.body.?, '\n');
    for (versions.items) |item| try testing.expectEqualStrings(item.revision, lines.next().?);
    try testing.expect(lines.next() == null);
}

test "history preserves archived revisions and shows unpublished file edits first" {
    const testing = std.testing;
    var checkout: @import("testing/TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const s = try State.open(p);
    defer s.close();
    const actor = Principal{ .name = "owner" };
    const first = try p.publish(null, null, try Record.render(p.arena, p.io, "Original", .fact, ""));
    const id = first.id;
    try s.version(try p.read(id));
    const second = try p.update(null, id, first.revision, &.{.{ .title = "Saved" }});
    try s.version(try p.read(id));
    const old = "# Old record\n\n- TYPE: retired\n";
    const archived = try Record.revision(p.arena, old);
    try s.write("INSERT INTO versions(id,revision,body) VALUES(?,?,?),(?,'','')", .{ id, archived, old, id });
    const saved = try perform(s, null, actor, .{ .op = .history, .id = id, .compact = true });
    try testing.expectEqualStrings(try std.mem.join(p.arena, "\n", &.{ second.revision, first.revision }), saved.body.?);
    try testing.expectEqualStrings(archived, saved.archived[0]);

    const current = try p.update(null, id, second.revision, &.{.{ .title = "External" }});
    const full = try perform(s, null, actor, .{ .op = .history, .id = id });
    try testing.expectEqual(3, full.items.len);
    for (full.items, [_]Record.Summary{ current, second, first }) |item, expected| {
        try testing.expectEqualStrings(expected.revision, item.revision);
        try testing.expectEqualStrings(expected.title, item.title);
    }
    try testing.expectEqualStrings(archived, full.archived[0]);
    const compact = try perform(s, null, actor, .{ .op = .history, .id = id, .compact = true });
    try testing.expectEqualStrings(try std.mem.join(p.arena, "\n", &.{ current.revision, second.revision, first.revision }), compact.body.?);
    try testing.expectEqualStrings(archived, compact.archived[0]);
    const pinned = try perform(s, null, actor, .{ .op = .history, .id = id, .revision = archived });
    try testing.expectEqualStrings(old, pinned.body.?);
}

test "a receipt failure rolls back the claim and retrying an empty poll cannot acquire work" {
    const testing = std.testing;
    var checkout: @import("testing/TestProject.zig") = undefined;
    const project = try checkout.open();
    defer checkout.close();
    const s = try State.open(project);
    defer s.close();
    const first = Principal{ .name = "first" };
    const second = Principal{ .name = "second" };
    const poll = Request{ .op = .claim, .key = "empty" };
    try testing.expect((try perform(s, null, first, poll)).empty);
    _ = try perform(s, null, first, .{ .op = .create, .text = try Record.render(project.arena, project.io, "Task", .task, "") });
    try testing.expect((try perform(s, null, first, poll)).empty);
    try s.exec("CREATE TRIGGER broken BEFORE INSERT ON receipts BEGIN SELECT RAISE(ABORT,'disk error'); END");
    try testing.expectError(error.IndexFailed, perform(s, null, first, .{ .op = .claim, .key = "claim" }));
    try s.exec("DROP TRIGGER broken");
    const result = try perform(s, null, second, .{ .op = .claim, .key = "claim" });
    try testing.expectEqual(1, result.attempt.?.number);
    try testing.expectEqualStrings(second.name, result.attempt.?.actor);
}

test "a committed write intent survives restart, preserves a conflicting edit and replays once" {
    const testing = std.testing;
    var checkout: @import("testing/TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const id = try Project.newId(p.arena, p.io);
    const original = try Record.render(p.arena, p.io, "Original", .task, "");
    _ = try p.publish(null, id, original);
    const old = try p.read(id);
    const updated = try p.revised(old, &.{.{ .title = "Reviewed" }});
    {
        const s = try State.open(p);
        defer s.close();
        try s.exec("BEGIN IMMEDIATE");
        _ = try Writer.init(s, null).stage(old, updated, .unclaimed);
        try s.exec("COMMIT");
    }
    _ = try p.update(null, id, old.summary.revision, &.{.{ .title = "Intervening" }});
    const s = try State.open(p);
    defer s.close();
    try testing.expectError(error.PendingConflict, perform(s, null, .{ .name = "a" }, .{ .op = .claim }));
    try testing.expectEqualStrings("Intervening", (try p.read(id)).summary.title);
    const dir = try p.records.?.openDir(p.io, id, .{});
    defer dir.close(p.io);
    try Project.writeAtomic(p.io, dir, "RECORD.md", original, .default_file);
    try recover(s, null);
    try testing.expectEqualStrings(updated.summary.revision, (try p.read(id)).summary.revision);
    try s.write("INSERT INTO intent VALUES(1,?)", .{try s.encode(Writer.Intent{ .id = id, .base = old.recordRevision(), .body = updated.text })});
    try recover(s, null);
    try testing.expectEqual(2, (try s.history(id, false)).items.len);
    try testing.expect(try s.get("SELECT body FROM intent", .{}) == null);
}

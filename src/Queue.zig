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
pub const Reply = @import("protocol/Reply.zig");
pub const recover = Writer.recover;

const Queue = @This();

state: State,
registry: ?Registry,
actor: Principal,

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
            const active = if (try s.active(id)) |lease| try Tasks.getClaim(s, lease) else null;
            return .{
                .id = id,
                .body = rec.text,
                .assessments = try @import("storage/Decisions.zig").assessments(p, rec, r.context),
                .record = rec.summary,
                .claim = active,
                .actions = try Tasks.actions(s, actor, rec, active),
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
            reply.generation = if (p.readOnly()) try s.setting("generation") else try s.generation();
            reply.authority = try s.setting("authority");
            return reply;
        },
        .inspect => |r| {
            const a = try Tasks.getClaim(s, r.id);
            const task = try p.read(a.task);
            return .{ .id = a.id, .claim = a, .record = task.summary, .actions = try Tasks.actions(s, actor, task, a) };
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

pub fn init(state: State, registry: ?Registry, actor: Principal) Queue {
    return .{ .state = state, .registry = registry, .actor = actor };
}

pub fn open(project: Project, registry: ?Registry, actor: Principal) !Queue {
    try Policy.validateName(actor.name);
    const state = try State.open(project);
    errdefer state.close();
    if (try state.setting("url") != null) return error.AccessDenied;
    try recover(state, registry);
    return init(state, registry, actor);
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
    if (queue.state.project.readOnly() and action.writes()) return error.ReadOnly;
    try action.validate(queue.actor.role);
    if (try queue.state.setting("url") != null) return error.AccessDenied;
    try recover(queue.state, queue.registry);
    switch (action) {
        .process => |dry_run| return queue.process(dry_run),
        .query => |selection| {
            const reply = try read(queue.state, queue.registry, queue.actor, selection);
            const compact = switch (selection) {
                inline .list, .suggestions => |filter| filter.compact,
                else => false,
            };
            if (compact) return .{ .overview = try Overview.fromList(queue.state, queue.registry, queue.actor, reply) };
            return reply;
        },
        .mutation => |command| return queue.commit(command, key),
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

fn commit(queue: Queue, command: Command.Mutation, key: ?Str) !Reply {
    const s = queue.state;
    const writer = Writer.init(s, queue.registry);
    if (command == .remove and command.remove.dry_run) return mutate(writer, queue.actor, command);
    const receipt = try writer.receipt(queue.actor.name, key, command);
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
    const queue = Queue.init(s, null, .{ .name = "owner" });
    for (0..3) |_| _ = try p.createRecord(null, "Build", .task, "");
    const tasks = (try queue.query(.{ .list = .{} })).items;
    const first = try queue.submit(.{ .claim = .{ .id = tasks[0].id } }, null);
    const other = Queue.init(s, null, .{ .name = "worker" });
    _ = try other.submit(.{ .claim = .{ .id = tasks[1].id } }, null);
    const request: Command.Query = .{ .list = .{ .ready = true, .limit = 1 } };
    const ready = try queue.query(request);
    try testing.expectEqual(1, ready.items.len);
    try testing.expectEqualStrings(tasks[2].id, ready.items[0].id);
    const mine = try queue.query(.{ .list = .{ .mine = true, .descending = true, .limit = 1 } });
    try testing.expectEqualStrings(first.id.?, mine.claims[0].id);
    const full = try queue.query(.{ .status = .{} });
    const compact = try queue.query(.{ .status = .{ .compact = true } });
    try testing.expectEqual(3, compact.overview.?.items.counts.tasks);
    try testing.expectEqualDeep(full.claims, compact.claims);
    try testing.expectEqual(0, compact.items.len);
    const overview = (try queue.query(.{ .overview = .{ .limit = 1 } })).overview.?;
    try testing.expectEqual(1, overview.items.tasks.len);
    try testing.expectEqual(3, overview.items.counts.tasks);
    try p.meta.deleteTree(p.io, "cache");
    try p.meta.writeFile(p.io, .{ .sub_path = "cache", .data = "" });
    try testing.expectEqualDeep(ready.items, (try queue.query(request)).items);
    const next = try queue.submit(.{ .claim = .{} }, null);
    try testing.expectEqualStrings(tasks[2].id, next.record.?.id);
}

test "a task retains its timeline and custom metadata through completion and reopening" {
    const testing = std.testing;
    var checkout: @import("testing/TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const s = try State.open(p);
    defer s.close();
    const queue = Queue.init(s, null, .{ .name = "owner" });
    const headers = "- TEAM: client\n";
    const text = try Record.render(p.arena, p.io, "Example", .task, headers);
    const id = (try queue.submit(.{ .create = .{ .text = text } }, null)).id.?;
    const prior = try p.read(id);
    const update = try p.revised(prior, &.{.{ .title = "Renamed" }});
    _ = try queue.submit(.{ .update = .{ .id = id, .revision = prior.recordRevision(), .text = update.text } }, null);
    const lease = (try queue.submit(.{ .claim = .{ .id = id } }, null)).id.?;
    const done: Command.Mutation = .{ .finish = .{ .id = lease } };
    _ = try queue.submit(done, null);
    _ = try queue.submit(.{ .reopen = .{ .id = id } }, null);
    const reopened = try p.read(id);
    try testing.expectEqualStrings("Renamed", reopened.summary.title);
    try testing.expect(std.mem.find(u8, reopened.text, headers) != null);
    try testing.expectEqual(4, reopened.actions.len);
    try testing.expectEqualStrings("reopen", reopened.actions[3].action);
    try testing.expectEqualStrings("close", reopened.actions[2].action);
    try testing.expect(reopened.actions[1].statement.eql(reopened.actions[3].statement));
    try testing.expectError(error.InvalidInput, queue.submit(.{ .update = .{ .id = id, .revision = reopened.recordRevision(), .text = text } }, null));
}

test "workers and editors can add every type but only the owner changes a rule" {
    const testing = std.testing;
    var checkout: @import("testing/TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const s = try State.open(p);
    defer s.close();
    const editor = Queue.init(s, null, .{ .name = "editor", .role = .editor });
    const alice = Queue.init(s, null, .{ .name = "alice", .role = .worker });
    const reader = Queue.init(s, null, .{ .name = "reader", .role = .reader });
    for (std.enums.values(Record.Kind)) |kind| {
        const text = try Record.render(p.arena, p.io, "Added", kind, "- SUBJECT: retries\n");
        for ([_]Queue{ alice, editor }) |queue| {
            const added = try queue.submit(.{ .create = .{ .text = text } }, null);
            if (kind != .rule) continue;
            const old = try p.read(added.id.?);
            try testing.expectError(error.RuleOwner, editor.submit(.{ .update = .{ .id = old.summary.id, .revision = old.recordRevision(), .text = old.text } }, null));
            for ([_]struct { Str, Str }{
                .{ "- CONTEXT: os=macos\n", "" },
                .{ "", "+supersedes" },
            }) |entry| {
                const context, const suffix = entry;
                const link = try p.arena.print("- SUBJECT: retries\n{s}- EXTENDS: {s}{s}\n", .{ context, old.summary.id, suffix });
                const change = try Record.render(p.arena, p.io, "Changed", .rule, link);
                try testing.expectError(error.RuleOwner, queue.submit(.{ .create = .{ .text = change } }, null));
                const suggestion = (try alice.submit(.{ .suggest = .{ .text = change } }, null)).id.?;
                try testing.expectError(error.RuleOwner, editor.submit(.{ .accept = .{ .id = suggestion, .kind = .rule } }, null));
            }
            const link = try p.arena.print("- SUBJECT: logging\n- EXTENDS: {s}\n", .{old.summary.id});
            const extension = try Record.render(p.arena, p.io, "Extension", .rule, link);
            _ = try queue.submit(.{ .create = .{ .text = extension } }, null);
        }
        try testing.expectError(error.AccessDenied, reader.submit(.{ .create = .{ .text = text } }, null));
    }
    const rule = try Record.render(p.arena, p.io, "Suggested", .rule, "");
    const suggestion = (try alice.submit(.{ .suggest = .{ .text = rule } }, null)).id.?;
    try testing.expectError(error.AccessDenied, alice.submit(.{ .accept = .{ .id = suggestion, .kind = .rule } }, null));
    try testing.expectError(error.RuleApproval, editor.submit(.{ .accept = .{ .id = suggestion } }, null));
    const accepted = try editor.submit(.{ .accept = .{ .id = suggestion, .kind = .rule } }, null);
    try testing.expectEqual(Record.Kind.rule, accepted.record.?.type);
}

test "review leases and rework stay bound to the submitted task revision" {
    const testing = std.testing;
    var checkout: @import("testing/TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const s = try State.open(p);
    defer s.close();
    const editor = Queue.init(s, null, .{ .name = "editor", .role = .editor });
    const alice = Queue.init(s, null, .{ .name = "alice", .role = .worker });
    const bob = Queue.init(s, null, .{ .name = "bob", .role = .worker });
    const text = try Record.render(p.arena, p.io, "Task", .task, "- REVIEW: both\n- SLUG: config\n");
    const id = (try editor.submit(.{ .create = .{ .text = text } }, null)).id.?;
    const impl = (try alice.submit(.{ .claim = .{ .id = "config" } }, null)).id.?;
    const submission = try alice.submit(.{ .finish = .{ .id = impl, .commit = "abcdef0" } }, null);
    const approval: Command.Mutation = .{ .accept_work = .{ .id = id, .revision = .init(submission.record.?.revision) } };
    try testing.expectError(error.AccessDenied, alice.submit(approval, null));
    _ = try editor.submit(approval, null);
    const poll: Command.Mutation = .{ .claim = .{ .review = true } };
    try testing.expect((try alice.submit(poll, null)).empty);
    const review = (try bob.submit(poll, null)).id.?;
    try s.write("UPDATE claims SET expiry=0 WHERE id=?", .{review});
    try testing.expectError(error.StaleClaim, bob.submit(.{ .finish = .{ .id = review } }, null));
    try testing.expectError(error.AccessDenied, bob.submit(.{ .request_changes = .{ .id = id, .message = "Change" } }, null));
    const next = (try bob.submit(poll, null)).id.?;
    const failed = try bob.submit(.{ .report = .{ .id = next, .passed = false, .text = try Record.render(p.arena, p.io, "Check failed", .note, "") } }, null);
    const change: Command.Mutation = .{ .request_changes = .{ .id = id, .message = "Change" } };
    _ = try bob.submit(change, "reject");
    const fix = (try alice.submit(.{ .claim = .{} }, null)).id.?;
    _ = try alice.submit(.{ .finish = .{ .id = fix, .commit = "abcdef1" } }, null);
    _ = try bob.submit(change, "reject");
    try testing.expectError(error.StaleRevision, editor.submit(approval, null));
    try testing.expectError(error.StaleClaim, bob.submit(.{ .renew = .{ .id = next } }, null));
    const versions = try editor.query(.{ .history = .{ .id = id } });
    try testing.expectEqual(Workflow.Phase.submitted, versions.workflows[0].workflow.phase());
    try testing.expectEqual(Workflow.Phase.changes_requested, versions.workflows[1].workflow.phase());
    try testing.expectEqual(Workflow.Phase.review, versions.workflows[2].workflow.phase());
    try testing.expectEqualStrings("abcdef1", versions.workflows[0].workflow.commit().?);
    try testing.expectEqualStrings("abcdef0", versions.workflows[2].workflow.commit().?);
    try testing.expectEqualStrings("config", versions.items[2].slug.?);
    try testing.expectEqual(4, versions.claims.len);
    try testing.expectEqualStrings("released", versions.claims[1].status);
    try testing.expectEqualStrings("Change", versions.claims[1].reason.?);
    try testing.expectEqualStrings("expired", versions.claims[2].status);
    try testing.expectEqual(1, versions.reports.len);
    try testing.expectEqualStrings(next, versions.reports[0].claim);
    try testing.expectEqualStrings(failed.id.?, versions.reports[0].id);
    try testing.expectEqualStrings(failed.record.?.revision, versions.reports[0].revision);
    try testing.expect(versions.reports[0].check == .failed);
    const compact = try editor.query(.{ .history = .{ .id = id, .compact = true } });
    try testing.expect(compact.items.len == 0 and compact.workflows.len == 0 and compact.claims.len == 0 and compact.reports.len == 0);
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
    const queue = Queue.init(s, null, .{ .name = "owner" });
    const first = try p.publish(null, null, try Record.render(p.arena, p.io, "Original", .fact, ""));
    const id = first.id;
    try s.version(try p.read(id));
    const second = try p.update(null, id, first.revision, &.{.{ .title = "Saved" }});
    try s.version(try p.read(id));
    const old = "# Old record\n\n- TYPE: retired\n";
    const archived = try Record.revision(p.arena, old);
    try s.write("INSERT INTO versions(id,revision,body) VALUES(?,?,?),(?,'','')", .{ id, archived, old, id });
    const saved = try queue.query(.{ .history = .{ .id = id, .compact = true } });
    try testing.expectEqualStrings(try std.mem.join(p.arena, "\n", &.{ second.revision, first.revision }), saved.body.?);
    try testing.expectEqualStrings(archived, saved.archived[0]);

    const current = try p.update(null, id, second.revision, &.{.{ .title = "External" }});
    const full = try queue.query(.{ .history = .{ .id = id } });
    try testing.expectEqual(3, full.items.len);
    for (full.items, [_]Record.Summary{ current, second, first }) |item, expected| {
        try testing.expectEqualStrings(expected.revision, item.revision);
        try testing.expectEqualStrings(expected.title, item.title);
    }
    try testing.expectEqualStrings(archived, full.archived[0]);
    const compact = try queue.query(.{ .history = .{ .id = id, .compact = true } });
    try testing.expectEqualStrings(try std.mem.join(p.arena, "\n", &.{ current.revision, second.revision, first.revision }), compact.body.?);
    try testing.expectEqualStrings(archived, compact.archived[0]);
    const pinned = try queue.query(.{ .history = .{ .id = id, .revision = .init(archived) } });
    try testing.expectEqualStrings(old, pinned.body.?);
}

test "a receipt failure rolls back the claim and retrying an empty poll cannot acquire work" {
    const testing = std.testing;
    var checkout: @import("testing/TestProject.zig") = undefined;
    const project = try checkout.open();
    defer checkout.close();
    const s = try State.open(project);
    defer s.close();
    const first = Queue.init(s, null, .{ .name = "first" });
    const second = Queue.init(s, null, .{ .name = "second" });
    const poll: Command.Mutation = .{ .claim = .{} };
    try testing.expect((try first.submit(poll, "empty")).empty);
    _ = try first.submit(.{ .create = .{ .text = try Record.render(project.arena, project.io, "Task", .task, "") } }, null);
    try testing.expect((try first.submit(poll, "empty")).empty);
    try s.exec("CREATE TRIGGER broken BEFORE INSERT ON receipts BEGIN SELECT RAISE(ABORT,'disk error'); END");
    try testing.expectError(error.IndexFailed, first.submit(.{ .claim = .{} }, "claim"));
    try s.exec("DROP TRIGGER broken");
    const result = try second.submit(.{ .claim = .{} }, "claim");
    try testing.expectEqual(1, result.claim.?.number);
    try testing.expectEqualStrings(second.actor.name, result.claim.?.actor);
}

test "revisions, pending file updates and retry receipts share one commit" {
    const testing = std.testing;
    var checkout: @import("testing/TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const command = Command.Mutation{ .create = .{ .text = try Record.render(p.arena, p.io, "Release", .task, "") } };
    const accepted = blk: {
        const q = try Queue.open(p, null, .{ .name = "owner" });
        defer q.close();
        const s = q.state;
        try s.exec("CREATE TRIGGER broken BEFORE INSERT ON receipts BEGIN SELECT RAISE(ABORT,'abort'); END");
        try testing.expectError(error.IndexFailed, q.submit(command, "write"));
        try s.exec("DROP TRIGGER broken");
        try testing.expect(try s.get("SELECT seq FROM versions", .{}) == null);
        try testing.expect(try s.get("SELECT slot FROM intent", .{}) == null);
        try s.exec("CREATE TRIGGER broken BEFORE DELETE ON intent BEGIN SELECT RAISE(ABORT,'abort'); END");
        try testing.expectError(error.IndexFailed, q.submit(command, "write"));
        try testing.expect(try s.get("SELECT slot FROM intent", .{}) != null);
        try s.exec("DROP TRIGGER broken");
        break :blk (try s.get("SELECT id FROM versions", .{})).?;
    };
    const q = try Queue.open(p, null, .{ .name = "owner" });
    defer q.close();
    const reply = try q.submit(command, "write");
    try testing.expectEqualStrings(accepted, reply.id.?);
    try testing.expectEqualStrings(reply.record.?.revision, (try p.read(accepted)).summary.revision);
    try testing.expect(try q.state.get("SELECT slot FROM intent", .{}) == null);
    try testing.expectEqualStrings("1", (try q.state.get("SELECT count(*) FROM versions", .{})).?);
}

test "a committed write intent survives restart, preserves a conflicting edit and replays once" {
    const testing = std.testing;
    var checkout: @import("testing/TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const id = try Project.newId(p.arena, p.io);
    const original = try @import("testing/TestProject.zig").published(p.arena, id, try Record.render(p.arena, p.io, "Original", .task, ""));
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
    try testing.expectError(error.PendingConflict, Queue.init(s, null, .{ .name = "a" }).submit(.{ .claim = .{} }, null));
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

test "older claims remain readable before migration and keep their receipts and reports" {
    const testing = std.testing;
    var checkout: @import("testing/TestProject.zig") = undefined;
    const p = try checkout.open();
    defer checkout.close();
    const task = try p.createRecord(null, "Continue working", .task, "");
    const actor: Principal = .{ .name = "owner" };
    const request: Command.Mutation = .{ .claim = .{ .id = task.id } };
    const id = "a-0123456789ab";
    {
        const q = try Queue.open(p, null, actor);
        defer q.close();
        const receipt = try q.submit(request, "take");
        try testing.expect(std.mem.startsWith(u8, receipt.claim.?.id, "c-"));
        try q.state.write("UPDATE claims SET id=?", .{id});
        try q.state.write("INSERT INTO reports VALUES('report',?,'rev',-1)", .{id});
        try q.state.exec(
            \\DROP VIEW attempts;
            \\ALTER TABLE claims RENAME TO attempts;
            \\ALTER TABLE reports RENAME COLUMN claim TO attempt;
            \\UPDATE receipts SET response=json_remove(json_set(response,
            \\  '$.id','a-0123456789ab','$.attempt',json_set(response->'$.claim','$.id','a-0123456789ab'),
            \\  '$.attempts',json_array()),'$.claim','$.claims');
        );
    }
    var observing = p;
    observing.observing = true;
    for ([_]Project{ observing, p, p }) |project| {
        const q = try Queue.open(project, null, actor);
        defer q.close();
        const history = try q.query(.{ .history = .{ .id = task.id } });
        try testing.expectEqualStrings(id, history.claims[0].id);
        try testing.expectEqualStrings(id, history.reports[0].claim);
        const legacy = try q.state.get("SELECT type FROM sqlite_schema WHERE name='attempts'", .{});
        if (project.readOnly()) {
            try testing.expectEqualStrings("table", legacy.?);
            continue;
        }
        try testing.expectEqualStrings("view", legacy.?);
        try q.state.exec("CREATE TABLE IF NOT EXISTS attempts(id TEXT PRIMARY KEY)");
        try testing.expectEqualStrings(id, (try q.state.get("SELECT id FROM attempts WHERE status='active'", .{})).?);
        try testing.expectEqualStrings(id, (try q.submit(request, "take")).claim.?.id);
        try testing.expectError(error.NotReady, q.submit(request, null));
    }
    const q = try Queue.open(p, null, actor);
    defer q.close();
    _ = try q.submit(.{ .release = .{ .id = id } }, null);
    const next = (try q.submit(request, null)).claim.?;
    try testing.expectEqual(2, next.number);
    try testing.expect(std.mem.startsWith(u8, next.id, "c-"));
}

test "observing the queue cannot create a receipt, recover a write or change a lease" {
    const testing = std.testing;
    var checkout: @import("testing/TestProject.zig") = undefined;
    var project = try checkout.open();
    defer checkout.close();
    const rec = try project.createRecord(null, "Investigate", .task, "");
    {
        const s = try State.open(project);
        defer s.close();
        try s.write("INSERT INTO intent VALUES(1,?)", .{"pending"});
    }
    project.observing = true;
    const s = try State.open(project);
    defer s.close();
    const q = Queue.init(s, null, .{ .name = "owner" });
    try testing.expectError(error.ReadOnly, q.submit(.{ .claim = .{ .id = rec.id } }, "key"));
    try testing.expectError(error.ReadOnly, q.execute(.{ .process = false }, null));
    try testing.expectError(error.PendingConflict, q.query(.{ .timeline = .{ .id = rec.id } }));
    try testing.expectEqualStrings("pending", (try s.get("SELECT body FROM intent WHERE slot=1", .{})).?);
    try testing.expect(try s.active(rec.id) == null);
    try testing.expect(try s.get("SELECT key FROM receipts", .{}) == null);
}

const checkout = @import("checkout.zig");
const lorebin = @import("lorebin");
const share = lorebin.http;
const Session = @import("Session.zig");
const std = @import("std");
const Io = std.Io;
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const Record = lorebin.Record;
const Output = @import("Output.zig");
const OverviewOutput = @import("OverviewOutput.zig");
const Suggestion = lorebin.storage.Suggestion;
const spelling = lorebin.search.spelling;
const Str = []const u8;
const arguments = @import("arguments.zig");
const record_input = @import("input.zig");
const listing = @import("listing.zig");
const invalid = arguments.invalid;
const Args = arguments.Args;
const Input = record_input.Input;
const eq = arguments.eq;

fn runTimeline(client: Session, args: *Args, out: Output) !void {
    const arena = client.state.project.arena;
    const Timeline = Record.Timeline;
    var change: ?Timeline.Change = null;
    inline for (std.enums.values(@FieldType(Timeline.Change, "operation"))) |op| {
        const flag = "--" ++ @tagName(op);
        const value: ?Str = if (op == .hold or op == .withdraw)
            (if (args.remove(flag) != null) "" else null)
        else
            try args.once(flag);
        if (value) |target| {
            if (change != null) return error.InvalidInput;
            change = .{ .operation = op, .target = target };
        }
    }
    const reply = if (change) |*edit| blk: {
        const revision = lorebin.commands.revision(try args.once("--revision"));
        edit.data = try args.once("--data");
        edit.note = try args.once("--note");
        edit.assessment = try args.once("--assessment");
        edit.fallback = try args.once("--fallback");
        edit.reason = try args.once("--reason");
        edit.changed = try args.once("--changed");
        if (edit.operation == .plan) spelling.checkPlan(client.state.project, edit.target, edit.changed) catch {};
        edit.closed = try args.once("--closed");
        edit.due = try args.once("--due");
        if (try args.once("--outcome")) |name| edit.outcome = std.meta.stringToEnum(Timeline.Outcome, name) orelse return error.InvalidInput;
        const context = if (edit.operation == .start) try arguments.currentConditions(args, arena) else &.{};
        break :blk try client.mutate(.{ .change_action = .{ .id = try args.one(), .revision = revision, .context = context, .change = edit.* } });
    } else blk: {
        const context = try arguments.currentConditions(args, arena);
        break :blk try client.query(.{ .timeline = .{ .id = try args.one(), .context = context } });
    };
    if (change != null) {
        if (out.json) return out.result(.{ .id = reply.id, .record = reply.record });
        return out.printId(reply.id.?);
    }
    const rec = try Record.parse(arena, reply.id.?, reply.body.?, null);
    var timeline = try Timeline.fromRecord(arena, rec);
    if (reply.attempt) |lease| timeline.claim = .{ .id = lease.id, .actor = lease.actor, .expires = lease.expires };
    if (out.json) {
        const actions = try @import("access.zig").actions(client.init, reply.actions);
        return out.result(.{
            .memory_id = timeline.memory_id,
            .revision = timeline.revision,
            .statement = timeline.statement,
            .record_revision = rec.summary.revision,
            .disposition = rec.summary.disposition,
            .assessments = reply.assessments,
            .actions = timeline.actions,
            .claim = timeline.claim,
            .available_actions = actions.available_actions,
            .blocked_actions = actions.blocked_actions,
        });
    }
    const w = out.term.writer;
    if (timeline.claim) |lease| {
        if (out.quiet) try out.printId(lease.id) else try w.print("{s}  [present]  claim · {s}\n", .{ lease.id, lease.actor });
    }
    var assessments = reply.assessments;
    for (timeline.actions) |a| {
        if (out.quiet) {
            try out.printId(a.id);
            continue;
        }
        const stamp = a.started orelse a.created;
        const actor = if (a.completed) |end| end.actor else stamp.actor;
        const at = if (a.completed) |end| end.at else stamp.at;
        try w.print("{s}  [{t}]  {s}", .{ a.id, a.period(), a.action });
        if (a.completed) |end| try w.print(" · {t}", .{end.outcome});
        if (actor) |who| try w.print(" · {s}", .{who});
        try w.print(" · {s}", .{at});
        if (a.trigger) |trigger| switch (trigger) {
            .changed => |c| try w.print(" · when {s} changes from {s}", .{ c.name, c.value }),
            .closed => |id| try w.print(" · after {s} closes", .{id}),
        };
        if (a.due) |due| try w.print(" · due {s}", .{due});
        if (assessments.len > 0 and eq(assessments[0].id, a.id)) {
            const row = assessments[0];
            assessments = assessments[1..];
            try w.print(" · {t} · {s} · {t}", .{ row.judgment, std.mem.sliceTo(row.note, '@'), row.standing });
            if (row.applicability) |scope| try w.print(" · {t}", .{scope});
        }
        if (Record.Standing.protected(a.action) or eq(a.action, "close")) {
            for ([_]Str{ "assessment", "hold", "fallback", "result", "reason" }) |key| {
                if (a.get(key)) |v| try w.print(" · {s} {s}", .{ key, v });
            }
        }
        if (a.completed == null and !eq(a.revision, timeline.revision)) try w.writeAll(" · content changed");
        try w.writeByte('\n');
    }
}

pub fn runSession(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const cmd = args.topic;
    const p = try checkout.openUnchecked(init, root, cmd == .project and cmd.project == .join);
    defer p.close();
    if (cmd == .serve) {
        const listen = try args.once("--listen") orelse "127.0.0.1:7474";
        const restore = args.remove("--restore") != null;
        try args.done();
        return share.serve(init, p, listen, restore);
    }
    const c = try args.session(init, p);
    defer c.close();
    const s = c.state;
    if (cmd == .timeline) return runTimeline(c, args, out);
    if (cmd == .list) {
        const needs_me = args.remove("--needs-me") != null;
        const all = args.remove("--all") != null;
        const grouped = out.tty and !out.quiet and !needs_me and !all;
        const request: lorebin.commands.Overview = .{
            .kind = try args.recordType(),
            .needs_me = needs_me,
            .context = if (needs_me) try arguments.currentConditions(args, p.arena) else &.{},
            .descending = args.remove("--reverse") == null,
            .tag = try args.once("--tag"),
            .file = if (try args.once("--file")) |file| try arguments.recordPath(p.arena, file) else null,
            .all = all,
            .updated = args.remove("--updated") != null,
            .limit = if (grouped) try args.limit() orelse 10 else try args.listLimit(out),
        };
        try args.done();
        if (request.needs_me and request.all) return error.InvalidInput;
        var overview = (try c.query(.{ .overview = request })).overview orelse return error.InvalidResponse;
        if (request.all) try overview.addDrafts(s, init, request);
        if (grouped) {
            const registry = Registry.openLocal(init, p);
            defer if (registry) |r| r.close();
            return OverviewOutput.printGroups(overview, out, p, registry, request);
        }
        return OverviewOutput.print(overview, out, request);
    }
    if (cmd == .project and cmd.project != .status) {
        if (cmd.project == .join) try share.join(s, init.environ_map, try args.one()) else {
            try args.done();
            try share.leave(s);
        }
        const id = try p.readProjectId("id");
        if (out.json) return out.result(.{ .project = id, .url = try s.setting("url") });
        return out.printId(id.?);
    }
    if (cmd == .policy) {
        const sub = cmd.policy;
        var rule: lorebin.storage.Policy.Delegation = .{};
        var setting: ?Str = null;
        var value: ?Str = null;
        switch (sub) {
            .show => {},
            .set => {
                inline for (.{ "acceptance", "checks", "offline" }) |key| {
                    if (try args.once("--" ++ key)) |v| {
                        if (setting != null) return invalid("Choose one policy setting.", .{});
                        setting = key;
                        value = v;
                    }
                }
                if (setting == null) return error.InvalidInput;
                if (eq(setting.?, "acceptance") and eq(value.?, "automatic")) {
                    rule.from = try args.once("--from");
                    rule.kind = try args.recordType();
                    if (rule.kind) |kind| if (kind != .note and kind != .task) return error.InvalidInput;
                    if (try args.once("--require")) |check| rule.require = std.meta.stringToEnum(@TypeOf(rule.require), check) orelse return error.InvalidInput;
                }
            },
            .grant => {
                setting = try args.once("--grant") orelse return error.InvalidInput;
                value = try args.once("--role") orelse return error.InvalidInput;
            },
            .revoke => setting = try args.once("--revoke") orelse return error.InvalidInput,
        }
        try args.done();
        return c.policy(out, sub, setting, value, rule);
    }
    if (cmd == .draft) {
        const sub = cmd.draft;
        if (sub == .list) {
            const limit = try args.listLimit(out);
            try args.done();
            return c.listDrafts(out, limit);
        }
        const inbox = sub == .submit and args.remove("--inbox") != null;
        return c.drafts(out, sub, try args.one(), null, null, inbox);
    }
    if (cmd == .suggestion) {
        const dry = args.remove("--dry-run") != null;
        try args.done();
        if (try c.shared()) return listing.displaySuggestions(out, .process, try c.process(dry));
        if (try s.acceptance() != .automatic) return error.AcceptanceDisabled;
        const reg = try checkout.registry(init, p, !dry);
        defer reg.close();
        var rows: std.ArrayList(lorebin.Reply.Suggestion) = .empty;
        const here = p.id;
        const delegation = try lorebin.storage.Policy.Delegation.load(s);
        for (try Suggestion.list(reg, here, .{ .box = .inbox, .include_body = true })) |item| {
            if (item.state.status != .pending or delegation.from == null and !eq(item.state.sender, here)) continue;
            if (!try delegation.allows(p, item.state.sender, try item.asRecord(p))) continue;
            const accepted = if (dry) item else try Suggestion.accept(reg, s, item.id, .{ .actor = c.actor, .expected = item.type, .reviewed = item.content() });
            try rows.append(p.arena, .{ .id = item.id, .kind = item.type, .title = item.title, .actor = item.state.sender, .status = @tagName(accepted.state.status), .record = accepted.state.record_id });
        }
        return listing.displaySuggestions(out, .process, .{ .suggestions = rows.items });
    }
    if (cmd == .task and cmd.task != .list) return runTaskMutation(c, args, out);
    return runTaskQuery(c, args, out);
}

fn taskMutation(c: Session, args: *Args) !lorebin.Command {
    const p = c.state.project;
    switch (args.topic.task) {
        .claim, .renew => {
            const seconds = try args.count("--lease", 1) orelse lorebin.commands.default_lease;
            const lease = std.math.cast(u32, seconds) orelse return error.InvalidInput;
            if (args.topic.task == .renew) return .{ .renew = .{ .revision = lorebin.commands.revision(try args.once("--revision")), .id = try args.one(), .lease = lease } };
            const tag = try args.once("--tag");
            const review_only = args.remove("--review") != null;
            return .{ .claim = .{
                .id = if (args.values.items.len == 0) null else try args.one(),
                .lease = lease,
                .tag = tag,
                .review = review_only,
            } };
        },
        .report => {
            const input = try Input.withEditor(args);
            const revision = lorebin.commands.revision(try args.once("--revision"));
            const title = try args.once("--title") orelse "Work report";
            const passed: ?bool = if (try args.once("--check")) |value|
                if (eq(value, "passed")) true else if (eq(value, "failed")) false else return invalid("Use --check passed or --check failed. Describe the check with --message.", .{})
            else
                null;
            var properties = Io.Writer.Allocating.init(p.arena);
            try record_input.writeAttributes(args, p.arena, &properties.writer, .note);
            if (passed == null and properties.written().len == 0 and input == null) return error.InvalidInput;
            const id = try args.one();
            const header = try Record.render(p.arena, p.io, title, .note, properties.written());
            const text = if (input) |body| try p.arena.print("{s}\n{s}\n", .{ header, try body.read(c.init, p) }) else header;
            return .{ .report = .{ .id = id, .revision = revision, .passed = passed, .text = text } };
        },
        .finish => {
            const result = std.meta.stringToEnum(Record.Standing.WorkResult, try args.once("--result") orelse "completed") orelse return error.InvalidInput;
            const commit = try args.once("--commit");
            const revision = lorebin.commands.revision(try args.once("--revision"));
            const input = try Input.withEditor(args);
            const capture = try record_input.captureVerification(c.init, args, p);
            const id = try args.one();
            const checked = if (capture.conditions == null) capture else blk: {
                const claim = try c.query(.{ .inspect = .{ .id = id } });
                const attempt = claim.attempt orelse return error.InvalidResponse;
                const task = try p.readIfPresent(attempt.task);
                break :blk try capture.withFiles(p, if (task) |record| record.files else &.{});
            };
            return .{ .finish = .{
                .result = result,
                .id = id,
                .commit = commit,
                .revision = revision,
                .verified = checked.date,
                .conditions = checked.conditions,
                .message = if (input) |body| try body.read(c.init, p) else null,
            } };
        },
        .release => {
            const reason = try args.once("--reason");
            return .{ .release = .{ .id = try args.one(), .message = reason } };
        },
        .reopen => {
            const revision = lorebin.commands.revision(try args.once("--revision"));
            return .{ .reopen = .{ .id = try args.one(), .revision = revision } };
        },
        .list => unreachable,
    }
}

fn runTaskMutation(c: Session, args: *Args, out: Output) !void {
    const command = try taskMutation(c, args);
    const reply = try c.mutate(command);
    if (out.json and command == .report) {
        if (reply.attempt) |claim| return out.writeJson(.{
            .version = Output.json_version,
            .result = reply.record orelse return error.InvalidResponse,
            .task_at_report = .{
                .id = claim.task,
                .status = "OPEN",
                .revision = claim.revision,
                .claim_id = claim.id,
                .handoff = [_]Str{ "lorebin", "show", claim.task, "--handoff", "--json" },
            },
        });
    }
    switch (command) {
        .finish, .report, .reopen => return out.saved(reply.record orelse return error.InvalidResponse),
        .claim, .renew, .release => {},
        else => unreachable,
    }
    const actions = try @import("access.zig").actions(c.init, reply.actions);
    if (out.json) return out.result(.{
        .available_actions = actions.available_actions,
        .blocked_actions = actions.blocked_actions,
        .project = reply.project,
        .generation = reply.generation,
        .authority = reply.authority,
        .id = reply.id,
        .empty = reply.empty,
        .attempt = reply.attempt,
        .record = reply.record,
        .body = reply.body,
        .request_id = reply.request_id,
        .workflow = if (reply.workflows.len != 0) reply.workflows[0].workflow else null,
    });
    const w = out.term.writer;
    if (reply.empty) {
        if (out.tty and !out.quiet) try w.writeAll("No work is ready.\n");
        return;
    }
    const id = reply.id orelse return error.InvalidResponse;
    if (out.tty and !out.quiet and reply.record != null) return w.print("Claimed {s}  {s}\nClaim   {s}\n", .{ reply.record.?.id, reply.record.?.title, id });
    try out.printId(id);
}

fn taskListOptions(args: *Args, p: Project, out: Output) !lorebin.commands.Tasks {
    if (try args.recordType()) |kind| if (kind != .task) return error.InvalidInput;
    const r: lorebin.commands.Tasks = .{
        .blocked = args.remove("--blocked") != null,
        .ready = args.remove("--ready") != null,
        .all = args.remove("--all") != null,
        .mine = args.remove("--mine") != null,
        .file = if (try args.once("--file")) |file| try arguments.recordPath(p.arena, file) else null,
        .updated = args.remove("--updated") != null,
        .descending = args.remove("--reverse") == null,
        .tag = try args.once("--tag"),
        .limit = try args.listLimit(out),
    };
    if ((r.ready and (r.mine or r.all or r.blocked)) or (r.mine and (r.blocked or r.all)) or (r.blocked and r.all))
        return invalid("Choose one of --ready, --mine, --blocked or --all.", .{});
    try args.done();
    return r;
}

fn runTaskQuery(c: Session, args: *Args, out: Output) !void {
    const p = c.state.project;
    const query: lorebin.Query = switch (args.topic) {
        .task => .{ .list = try taskListOptions(args, p, out) },
        .show => blk: {
            const ref = try args.one();
            break :blk .{ .history = .{ .id = if (Project.isId(ref)) ref else try p.resolve(ref) } };
        },
        .project => blk: {
            try args.done();
            break :blk .{ .status = .{} };
        },
        else => unreachable,
    };
    const reply = try c.queryForOutput(out, query);
    const w = out.term.writer;
    if (query == .status) {
        const url = try c.state.setting("url");
        const mode: Str = if (url != null) "joined" else if (reply.authority != null) "host" else "standalone";
        const open = if (reply.overview) |view| view.items.counts.tasks else reply.items.len;
        if (out.json) return out.result(.{ .mode = mode, .url = url, .project = reply.project, .generation = reply.generation, .actor = reply.actor, .open = open, .attempts = reply.attempts });
        try w.print("Mode      {s}\n", .{mode});
        if (url) |address| try w.print("Service   {s}\n", .{address});
        try w.print("Project   {s}\nAgent     {s}\nOpen      {d}\nClaimed   {d}\n", .{ reply.project orelse return error.InvalidResponse, reply.actor orelse return error.InvalidResponse, open, reply.attempts.len });
        for (reply.attempts) |a| try w.print("{s}  {s}  {s}\n", .{ a.task, a.id, a.actor });
        return;
    }
    if (out.json) return out.writeJson(.{
        .version = Output.json_version,
        .result = reply.items,
        .attempts = reply.attempts,
        .workflows = reply.workflows,
        .reports = reply.reports,
        .archived = reply.archived,
    });
    if (query == .list) {
        const r = query.list;
        const empty = if (reply.overview) |view| view.items.tasks.len == 0 else reply.items.len == 0;
        if (!out.quiet and empty and !r.ready and !r.mine and !r.all and r.tag == null and r.file == null) return w.writeAll("No unfinished work in this checkout.\n");
        if (reply.overview) |view| return OverviewOutput.printRows(view, out);
        return listing.printRecordRows(c.init, p, out, reply.items);
    }
    if (out.quiet) if (reply.body) |revisions| try out.printId(revisions);
    for (reply.items, 0..) |rec, i| {
        if (out.quiet) {
            try out.printId(rec.revision);
        } else {
            try w.print("{s}  {s}  {s}", .{ rec.revision, rec.updated, rec.title });
            if (i < reply.workflows.len) try w.print("  {t}", .{reply.workflows[i].workflow.phase()});
            try w.writeByte('\n');
        }
    }
    for (reply.archived) |rev| {
        if (out.quiet) try out.printId(rev) else try w.print("{s}  archived (use --revision with --format markdown)\n", .{rev});
    }
    if (!out.quiet) {
        for (reply.attempts) |attempt| {
            try w.print("{s}  {s}  {s}  {s}\n", .{ attempt.id, attempt.actor, attempt.status, attempt.reason orelse "" });
        }
        for (reply.reports) |report| {
            try w.print("{s}  {s}  {t}  {s}\n", .{ report.id, report.attempt, report.check, report.revision });
        }
    }
}

const lorebin = @import("lorebin");
const share = lorebin.http;
const Session = @import("Session.zig");
const std = @import("std");
const mem = std.mem;
const Io = std.Io;
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const Connections = lorebin.storage.Connections;
const Doctor = lorebin.storage.Doctor;
const Record = lorebin.Record;
const Output = @import("Output.zig");
const terminal = Output.terminal;
const diagnostic = Output.diagnostic;
const Suggestion = lorebin.storage.Suggestion;
const spelling = lorebin.search.spelling;
const Str = []const u8;
const arguments = @import("arguments.zig");
const checkout = arguments.checkout;
const record_input = arguments.input;
const listing = @import("listing.zig");
const invalid = arguments.invalid;
const Args = arguments.Args;
const Input = record_input.Input;
const eq = arguments.eq;

pub fn runProject(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const action = args.topic.project;
    if (action == .join or action == .leave or action == .status) return runSession(init, args, root, out);
    if (action == .show or action == .init or action == .fork) {
        try args.done();
        var project = try checkout.open(init, root, action == .init);
        defer project.close();
        if (action == .fork) {
            const client = try Session.from(init, project, args.*);
            defer client.close();
            if (try client.shared()) return error.AccessDenied;
            try project.fork();
            try client.state.fork();
        }
        const registry = Registry.openLocal(init, project);
        defer if (registry) |r| r.close();
        if (action == .init) {
            if (out.json) return out.result(.{ .path = ".lorebin/records" });
            try out.term.writer.writeAll("Initialized ");
            return terminal.line(out.term, .bold, ".lorebin/records/", .{});
        }
        return out.projectInfo(project, registry);
    }

    if (action == .connections or action == .connect or action == .disconnect or action == .scope) {
        const project = try checkout.open(init, root, false);
        defer project.close();
        const id = project.id;
        if (action == .scope) {
            const update = if (args.values.items.len == 0) null else std.meta.stringToEnum(Registry.Scope, args.take()) orelse return error.InvalidInput;
            try args.done();
            const registry = try checkout.registry(init, project, update != null);
            defer registry.close();
            const scope = try registry.searchScope(project, update);
            if (out.json) return out.result(.{ .scope = scope });
            return terminal.line(out.term, .bold, "{t}", .{scope});
        }
        if (action == .connections) {
            try args.done();
            const registry = try checkout.registry(init, project, false);
            defer registry.close();
            const connections = try Connections.load(project);
            const names = try registry.slugs();
            const connected = try describeConnections(registry, names, project, connections.enabled);
            if (out.json) return out.result(.{ .suggested = connections.suggested, .enabled = try connections.targets(project), .connections = connected });
            var list = out.list();
            for (connections.suggested) |target| {
                const path = try registry.location(target);
                try list.item(target, "suggested", .yellow, path);
                if (names.forCheckout(target, path)) |slug| try list.idField("Slug", slug);
            }
            for (connected) |entry| {
                try list.item(entry.project, "enabled", .green, entry.path);
                if (entry.slug) |slug| try list.idField("Slug", slug);
                if (entry.uses) |uses| try list.field("Uses", uses);
                if (entry.provides) |provides| try list.field("Provides", provides);
            }
            return;
        }
        const uses: ?Str = if (try args.once("--message")) |text| mem.trim(u8, text, " \t") else null;
        if (uses) |text| {
            if (action != .connect) return invalid("Use --message with --connect.", .{});
            if (!Connections.validUses(text)) return invalid("Say what this project uses in one line of up to {d} characters.", .{Connections.uses_limit});
        }
        const name = try args.one();
        const registry = try checkout.registry(init, project, true);
        defer registry.close();
        const target = if (Project.isProjectRef(name)) try registry.projectId(name) else blk: {
            if (mem.findAny(u8, name, "/\\") == null) return error.InvalidInput;
            const peer = try checkout.open(init, name, false);
            defer peer.close();
            const peer_id = peer.id;
            const registered = try checkout.registry(init, peer, true);
            registered.close();
            break :blk peer_id;
        };
        if (eq(id, target)) return error.InvalidInput;
        const enabled = action == .connect;
        const description = try Connections.set(project, target, uses, enabled);
        if (out.json) return out.result(.{ .target = target, .enabled = enabled, .uses = description });
        var list = out.list();
        try list.item(target, if (enabled) "enabled" else "disabled", if (enabled) .green else .dim, null);
        if (description) |text| try list.field("Uses", text);
        return;
    }

    if (root != null) return error.InvalidInput;
    switch (action) {
        .prefer => {
            const project = try checkout.open(init, try args.one(), false);
            defer project.close();
            const registry = try checkout.registry(init, project, true);
            defer registry.close();
            try registry.prefer(project);
            return out.projectInfo(project, registry);
        },
        .forget => {
            const dir = try args.one();
            const registry = try checkout.registry(init, null, true);
            defer registry.close();
            const path = try registry.forget(dir);
            if (out.json) return out.result(.{ .path = path });
            try out.term.writer.writeAll("Forgot ");
            return terminal.line(out.term, .bold, "{s}", .{path});
        },
        .list, .discover => {
            const dir = if (action == .discover) try args.one() else blk: {
                try args.done();
                break :blk null;
            };
            const registry = try checkout.registry(init, null, action == .discover);
            defer registry.close();
            const entries = if (dir) |path| try registry.discover(path) else try registry.list();
            const names = try registry.slugs();
            for (entries) |*e| e.slug = names.forCheckout(e.id, e.path);
            if (out.json) return out.result(entries);
            var list = out.list();
            for (entries) |e| {
                const preferred = e.preferred orelse false;
                const label: Str = if (!e.available) "unavailable" else if (preferred) "preferred" else "available";
                try list.item(e.id, label, if (e.available) .green else .yellow, e.path);
                if (e.slug) |slug| try list.idField("Slug", slug);
                if (!e.available and preferred) try list.field("Preferred", "yes");
            }
        },
        else => unreachable,
    }
}

pub fn runDoctor(args: *Args, refs: *Registry.References, out: Output) !void {
    const arena = refs.local.arena;
    const all = args.remove("--all") != null;
    var options = try arguments.comparisonOptions(arena, args);
    options.since = try args.once("--since");
    const limit = try args.limit();
    if (args.values.items.len != 0) return invalid("Remove {s} from 'doctor'. Run 'lorebin doctor --help' for available checks.", .{args.values.items[0]});
    const report = try Doctor.diagnose(refs, options, limit);
    if (out.json) try out.result(report) else try printDoctor(arena, out, report, all);
    if (report.counts.fix != 0) return error.DoctorProblems;
}

fn printDoctor(arena: mem.Allocator, out: Output, report: Doctor.Report, all: bool) !void {
    const writer = out.term.writer;
    if (out.quiet) {
        var seen: std.StringHashMapUnmanaged(void) = .empty;
        for (report.findings) |finding| for (finding.records) |id| {
            if (!(try seen.getOrPut(arena, id)).found_existing) try out.printId(id);
        };
        return;
    }
    const counts = report.counts;
    try writer.print("{d} {s} checked   Fix {d}   Review {d}   Improve {d}\n", .{ report.checked, if (report.checked == 1) "memory" else "memories", counts.fix, counts.review, counts.improve });
    if (report.checks_deferred) {
        try writer.writeAll("Fix the unreadable records and rerun doctor to check links, evidence and merges.\n");
    } else switch (report.merge) {
        .current => if (all) try writer.writeAll("Checked the current checkout only.\n"),
        .pending => try writer.writeAll("Compared the pending merge with both branches.\n"),
        .committed => try writer.writeAll("Compared the latest merge with both parents.\n"),
        .unavailable => try terminal.line(out.term, .yellow, "Merge comparison incomplete. Check the original branches.", .{}),
    }
    var remaining = report.findings;
    var omitted = report.omitted;
    for (std.enums.values(Doctor.Level)) |level| {
        const n = @min(remaining.len, counts.get(level));
        if (n == 0) continue;
        const section = remaining[0..n];
        remaining = remaining[n..];
        const color: Io.Terminal.Color = switch (level) {
            .fix => .red,
            .review => .yellow,
            .improve => .cyan,
        };
        try writer.writeByte('\n');
        try terminal.line(out.term, color, "{s}", .{switch (level) {
            .fix => "Fix",
            .review => "Review",
            .improve => "Improve",
        }});
        if (all or level != .improve) {
            const shown = if (!all and level == .review) @min(10, n) else n;
            for (section[0..shown]) |finding| try displayFinding(arena, out, finding, all);
            omitted += n - shown;
            continue;
        }
        var groups: std.EnumArray(Doctor.Kind, usize) = .initFill(0);
        for (section) |finding| groups.getPtr(finding.kind).* += 1;
        for (std.enums.values(Doctor.Kind)) |kind| {
            const count = groups.get(kind);
            if (count == 0) continue;
            const label: Str = switch (kind) {
                .missing_evidence => "Missing evidence",
                .untested_fact => "Facts without recorded tests",
                .missing_rationale => "Rules without a rationale",
                .missing_result => "Test tasks without a result note",
                .unknown_field => "Unrecognized fields",
                else => unreachable,
            };
            try writer.print("  {s}  {d}\n", .{ label, count });
        }
    }
    if (omitted != 0) try writer.print("\n{d} more findings.\n", .{omitted});
    if (omitted != 0 or (!all and counts.improve != 0)) try writer.writeAll("Run 'lorebin doctor --all' for details.\n");
}

fn displayFinding(arena: mem.Allocator, out: Output, f: Doctor.Finding, all: bool) !void {
    const w = out.term.writer;
    if (f.level == .fix) {
        const reason = if (f.target) |target| try arena.print("{s} {s}", .{ f.reason, target }) else f.reason;
        try out.location(try arguments.displayPath(arena, f.path), f.line, .red, reason);
    } else if (f.check) |check| {
        var list = out.list();
        try list.header(check.id, "stale", .yellow, check.title, null);
        try list.field("Last check", check.at orelse check.verified orelse "Not recorded");
        if (all) {
            for (check.changed) |c| try list.warningField("Recheck", try c.describe(arena), null);
            for (check.unknown) |c| try list.field("Unknown", try c.describe(arena));
        } else try list.warningField("Recheck", f.reason, null);
    } else {
        try w.print("  {s}\n", .{f.reason});
    }
    if (f.context.len != 0) {
        try w.writeAll("  Example context");
        for (f.context) |c| try w.print("  {s}={s}", .{ c.name, c.value });
        try w.writeByte('\n');
    }
    if (f.check == null and (all or f.level == .review or f.kind == .rule_conflict)) {
        const n = if (all) f.evidence.len else @min(3, f.evidence.len);
        for (f.evidence[0..n]) |entry| {
            try w.print("  {s}  {s}", .{ entry.id, entry.title });
            if (all) if (entry.subject) |subject| try w.print("  {s}", .{subject});
            if (all) for (entry.conditions) |condition| try w.print("  {s}={s}", .{ condition.name, condition.value });
            if (entry.run) |run_info| {
                try w.print("  {s}  {s}", .{ run_info.producer, run_info.run });
                if (run_info.event) |event| try w.print("  {s}", .{event});
            }
            if (!entry.data.empty()) try w.print("  {s}", .{entry.data.bytes});
            try w.writeByte('\n');
            if (all) for (entry.assessments) |row| {
                try w.print("    {s}  {t}  {t}", .{ row.reviewer, row.judgment, row.standing });
                if (row.applicability) |scope| try w.print("  {t}", .{scope});
                try w.print("  {s}\n", .{row.note});
            };
        }
        if (n < f.evidence.len) try w.print("  and {d} more records\n", .{f.evidence.len - n});
    }
    for (f.investigations) |task| try w.print("  Open task  {s}  {s}\n", .{ task.id, task.title });
    if (all or f.level == .review) try w.print("  {s}\n", .{f.action});
}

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
    const rec = try Record.parseStored(arena, reply.id.?, reply.body.?, null);
    var timeline = Timeline.fromRecord(rec);
    if (reply.claim) |lease| timeline.claim = .{ .id = lease.id, .actor = lease.actor, .expires = lease.expires };
    if (out.json) {
        const actions = try arguments.access.actions(client.init, reply.actions);
        return out.result(.{
            .memory_id = timeline.memory_id,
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
            try w.print(" · {t} · {s} · {t}", .{ row.judgment, mem.sliceTo(row.note, '@'), row.standing });
            if (row.applicability) |scope| try w.print(" · {t}", .{scope});
        }
        if (Record.Standing.protected(a.action) or eq(a.action, "close")) {
            for ([_]Str{ "assessment", "hold", "fallback", "result", "reason" }) |key| {
                if (a.get(key)) |v| try w.print(" · {s} {s}", .{ key, v });
            }
        }
        if (a.completed == null and !a.statement.eql(timeline.statement)) try w.writeAll(" · statement changed");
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
    const c = try Session.from(init, p, args.*);
    defer c.close();
    const s = c.state;
    if (cmd == .timeline) return runTimeline(c, args, out);
    if (cmd == .list) {
        const needs_me = args.remove("--needs-me") != null;
        const all = args.remove("--all") != null;
        const grouped = !out.json and !out.quiet and !needs_me and !all;
        const request: lorebin.commands.Overview = .{
            .kind = try args.recordType(),
            .needs_me = needs_me,
            .context = if (needs_me) try arguments.currentConditions(args, p.arena) else &.{},
            .descending = args.remove("--reverse") == null,
            .tag = try args.once("--tag"),
            .file = if (try args.once("--file")) |file| try arguments.recordPath(p.arena, file) else null,
            .all = all,
            .updated = args.remove("--updated") != null,
            .limit = if (grouped) try args.limit() orelse 10 else try args.listLimit(out, all),
        };
        try args.done();
        if (request.needs_me and request.all) return error.InvalidInput;
        var overview = (try c.query(.{ .overview = request })).overview orelse return error.InvalidResponse;
        if (request.all) try lorebin.Overview.addDrafts(&overview, s, init, request);
        if (grouped) {
            const registry = Registry.openLocal(init, p);
            defer if (registry) |r| r.close();
            return listing.printGroups(overview, out, p, registry, request);
        }
        return listing.printOverview(overview, out, request);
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
            const limit = try args.listLimit(out, false);
            try args.done();
            return listing.listDrafts(c, out, limit);
        }
        const inbox = sub == .submit and args.remove("--inbox") != null;
        const ref = try args.one();
        const id = try c.draftId(ref) orelse {
            if (Project.isId(ref[2..])) return error.MissingRecord;
            return invalid("No draft matches '{s}'. Check 'lorebin list --drafts'. To use it as a title, put -- before it.", .{ref});
        };
        return c.drafts(out, sub, id, null, null, inbox);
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
        const delegation = try lorebin.storage.Policy.loadDelegation(s);
        for (try Suggestion.list(reg, here, .{ .box = .inbox, .include_body = true })) |item| {
            if (item.state.status != .pending or delegation.from == null and !eq(item.state.sender, here)) continue;
            if (!try lorebin.storage.Policy.allows(delegation, p, item.state.sender, try item.asRecord(p))) continue;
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
        .finish => {
            const result = std.meta.stringToEnum(lorebin.Workflow.FinishResult, try args.once("--result") orelse "completed") orelse return error.InvalidInput;
            const commit = try args.once("--commit");
            const revision = lorebin.commands.revision(try args.once("--revision"));
            const input = try Input.withEditor(args);
            const capture = try record_input.captureVerification(c.init, args, p);
            const id = try args.one();
            const checked = if (capture.conditions == null) capture else blk: {
                const inspected = try c.query(.{ .inspect = .{ .id = id } });
                const claim = inspected.claim orelse return error.InvalidResponse;
                const task = try p.readIfPresent(claim.task);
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

const Connected = struct { project: Str, slug: ?Str, path: Str, uses: ?Str, provides: ?Str };

fn describeConnections(registry: Registry, names: Registry.Slugs, p: Project, enabled: []const Connections.Entry) ![]const Connected {
    const connected = try p.arena.alloc(Connected, enabled.len);
    for (connected, enabled) |*item, entry| {
        const path = try registry.location(entry.project);
        item.* = .{
            .project = entry.project,
            .slug = names.forCheckout(entry.project, path),
            .path = path,
            .uses = entry.uses,
            .provides = try registry.usedBy(entry.project, p.id),
        };
    }
    return connected;
}

fn loadDependents(c: Session) ![]const Connected {
    const p = c.state.project;
    const registry = Registry.openLocal(c.init, p) orelse return &.{};
    defer registry.close();
    var dependents: std.ArrayList(Connected) = .empty;
    for (try describeConnections(registry, try registry.slugs(), p, (try Connections.load(p)).enabled)) |item| {
        if (item.provides != null) try dependents.append(p.arena, item);
    }
    return dependents.items;
}

fn printFinished(c: Session, out: Output, record: Record.Summary) !void {
    const dependents = loadDependents(c) catch |err| if (err == error.OutOfMemory) return err else &.{};
    if (out.json) return out.writeJson(.{ .version = Output.json_version, .result = record, .dependents = dependents });
    try out.printId(record.id);
    if (out.quiet or dependents.len == 0) return;
    diagnostic(.bold, "Connected projects that use this one:", .{});
    for (dependents) |item| diagnostic(.dim, "  {s}: {s}", .{ item.slug orelse item.project, item.provides.? });
    diagnostic(.dim, "If you changed any of this, send a suggestion with 'lorebin add TITLE --to PROJECT --source ID --message TEXT'.", .{});
}

fn runTaskMutation(c: Session, args: *Args, out: Output) !void {
    const command = c.previous() orelse try taskMutation(c, args);
    const reply = try c.mutate(command);
    switch (command) {
        .finish => return printFinished(c, out, reply.record orelse return error.InvalidResponse),
        .reopen => return out.saved(reply.record orelse return error.InvalidResponse),
        .claim, .renew, .release => {},
        else => unreachable,
    }
    const actions = try arguments.access.actions(c.init, reply.actions);
    if (out.json) return out.result(.{
        .available_actions = actions.available_actions,
        .blocked_actions = actions.blocked_actions,
        .project = reply.project,
        .generation = reply.generation,
        .authority = reply.authority,
        .id = reply.id,
        .empty = reply.empty,
        .claim = reply.claim,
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
    const all = args.remove("--all") != null;
    const r: lorebin.commands.Tasks = .{
        .blocked = args.remove("--blocked") != null,
        .ready = args.remove("--ready") != null,
        .all = all,
        .mine = args.remove("--mine") != null,
        .file = if (try args.once("--file")) |file| try arguments.recordPath(p.arena, file) else null,
        .updated = args.remove("--updated") != null,
        .descending = args.remove("--reverse") == null,
        .tag = try args.once("--tag"),
        .limit = try args.listLimit(out, all),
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
        if (out.json) return out.result(.{ .mode = mode, .url = url, .project = reply.project, .generation = reply.generation, .actor = reply.actor, .open = open, .claims = reply.claims });
        try w.print("Mode      {s}\n", .{mode});
        if (url) |address| try w.print("Service   {s}\n", .{address});
        try w.print("Project   {s}\nAgent     {s}\nOpen      {d}\nClaimed   {d}\n", .{ reply.project orelse return error.InvalidResponse, reply.actor orelse return error.InvalidResponse, open, reply.claims.len });
        for (reply.claims) |a| try w.print("{s}  {s}  {s}\n", .{ a.task, a.id, a.actor });
        return;
    }
    if (out.json) return out.writeJson(.{
        .version = Output.json_version,
        .result = reply.items,
        .claims = reply.claims,
        .workflows = reply.workflows,
        .reports = reply.reports,
        .archived = reply.archived,
    });
    if (query == .list) {
        const r = query.list;
        const empty = if (reply.overview) |view| view.items.tasks.len == 0 else reply.items.len == 0;
        if (!out.quiet and empty and !r.ready and !r.mine and !r.all and r.tag == null and r.file == null) return w.writeAll("No unfinished work in this checkout.\n");
        if (reply.overview) |view| return listing.printRows(view, out);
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
        for (reply.claims) |claim| {
            try w.print("{s}  {s}  {s}  {s}\n", .{ claim.id, claim.actor, claim.status, claim.reason orelse "" });
        }
        for (reply.reports) |report| {
            try w.print("{s}  {s}  {t}  {s}\n", .{ report.id, report.claim, report.check, report.revision });
        }
    }
}

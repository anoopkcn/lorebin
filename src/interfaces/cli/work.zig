const lorebin = @import("lorebin");
const share = lorebin.http;
const Session = @import("Session.zig");
const std = @import("std");
const mem = std.mem;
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
            return out.term.writer.writeAll("Initialized .lorebin/records/\n");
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
            return out.term.writer.print("{t}\n", .{scope});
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
            for (connected) |entry| {
                try list.row(.{ .text = entry.project }, "project", entry.path, entry.slug);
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
        try out.receipt(if (enabled) "Connected" else "Disconnected", .green, target, "project", try registry.location(target));
        if (description) |text| if (out.tty and !out.quiet) try out.list().field("Uses", text);
        return;
    }

    if (action == .prune) {
        const preview = args.remove("--dry-run") != null;
        try args.done();
        if (preview) try init.environ_map.put("LOREBIN_READ_ONLY", "1");
        const project = try checkout.open(init, root, false);
        defer project.close();
        const registry = try checkout.registry(init, project, !preview);
        defer registry.close();
        const removed = try registry.prune(project, preview);
        if (out.json) return out.result(.{ .dry_run = preview, .worktrees = removed });
        for (removed) |item| {
            if (out.quiet) {
                try out.printId(item.path);
            } else {
                try out.term.writer.print("{s} {s} ({d} {s})\n", .{
                    if (preview) "Would prune" else "Pruned", item.path, item.drafts, if (item.drafts == 1) "draft" else "drafts",
                });
            }
        }
        return;
    }
    if (action == .slug or action == .@"remove-slug") {
        const slug = if (action == .slug) try args.one() else blk: {
            try args.done();
            break :blk null;
        };
        const project = try checkout.open(init, root, false);
        defer project.close();
        const registry = try checkout.registry(init, project, true);
        defer registry.close();
        try registry.setSlug(project.id, slug);
        return out.projectInfo(project, registry);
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
            return out.term.writer.print("Forgot {s}\n", .{path});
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
                const label: Str = if (e.available)
                    (if (preferred) "preferred project" else "project")
                else if (preferred) "unavailable preferred project" else "unavailable project";
                try list.row(.{ .text = e.id }, label, e.path, e.slug);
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
    if (out.json) try out.result(report) else try printDoctor(refs, out, report, all);
    if (report.counts.fix != 0) return error.DoctorProblems;
}

fn printDoctor(refs: *Registry.References, out: Output, report: Doctor.Report, all: bool) !void {
    const arena = refs.local.arena;
    const writer = out.term.writer;
    if (out.quiet) {
        var seen: std.StringHashMapUnmanaged(void) = .empty;
        for (report.findings) |finding| for (finding.records) |id| {
            if (!(try seen.getOrPut(arena, id)).found_existing) try out.printId(id);
        };
        return;
    }
    const counts = report.counts;
    try writer.print("{d} {s} checked.{s}\n", .{ report.checked, if (report.checked == 1) "memory" else "memories", try doctorSummary(arena, counts) });
    if (report.checks_deferred) {
        try writer.writeAll("Fix the unreadable records and rerun doctor to check links, evidence and merges.\n");
    } else switch (report.merge) {
        .current => {},
        .pending => try writer.writeAll("Compared the pending merge with both branches.\n"),
        .committed => try writer.writeAll("Compared the latest merge with both parents.\n"),
        .unavailable => try writer.writeAll("Merge comparison incomplete. Check the original branches.\n"),
    }
    var list = out.list();
    if (out.tty) {
        var ids: std.ArrayList(Str) = .empty;
        for (report.findings) |finding| {
            try ids.appendSlice(arena, finding.records);
            for (finding.evidence) |entry| try ids.append(arena, entry.id);
            for (finding.investigations) |task| try ids.append(arena, task.id);
        }
        list.abbreviateIds(refs.local, refs.registry, ids.items);
    }
    var remaining = report.findings;
    var omitted = report.omitted;
    for (std.enums.values(Doctor.Level)) |level| {
        const n = @min(remaining.len, counts.get(level));
        if (n == 0) continue;
        const section = remaining[0..n];
        remaining = remaining[n..];
        switch (level) {
            .fix => try list.heading("Fix", .red),
            .review => try list.heading("Review", .yellow),
            .improve => try list.heading("Improve", null),
        }
        if (all or level != .improve) {
            const shown = if (!all and level == .review) @min(10, n) else n;
            var gap = false;
            for (section[0..shown], 0..) |finding, i| {
                if (gap or (i != 0 and level != .fix)) try writer.writeByte('\n');
                try displayFinding(arena, out, &list, finding, all);
                gap = (all or level == .review) and (i + 1 == shown or section[i + 1].kind != finding.kind);
                if (!gap) continue;
                try writer.writeByte('\n');
                try list.hint(finding.action);
            }
            omitted += n - shown;
            continue;
        }
        var groups: std.EnumArray(Doctor.Kind, usize) = .initFill(0);
        for (section) |finding| groups.getPtr(finding.kind).* += 1;
        const width = std.fmt.count("{d}", .{mem.max(usize, &groups.values)});
        for (std.enums.values(Doctor.Kind)) |kind| {
            const count = groups.get(kind);
            if (count == 0) continue;
            const one = count == 1;
            const label: Str = switch (kind) {
                .missing_evidence => if (one) "fact without evidence" else "facts without evidence",
                .untested_fact => if (one) "fact without recorded tests" else "facts without recorded tests",
                .missing_rationale => if (one) "rule without a rationale" else "rules without a rationale",
                .missing_result => if (one) "test task without a result note" else "test tasks without a result note",
                .unknown_field => if (one) "unrecognized field" else "unrecognized fields",
                else => unreachable,
            };
            const text = try arena.print("{d}", .{count});
            try writer.splatByteAll(' ', 2 + width - text.len);
            try writer.print("{s} {s}\n", .{ text, label });
        }
    }
    if (omitted == 0 and (all or counts.improve == 0)) return;
    try writer.writeByte('\n');
    const more = if (omitted != 0) try arena.print("{d} more finding{s}. ", .{ omitted, if (omitted == 1) "" else "s" }) else "";
    try list.hint(try arena.print("{s}Run 'lorebin doctor --all' for details.", .{more}));
}

fn doctorSummary(arena: mem.Allocator, counts: Doctor.Counts) !Str {
    if (counts.fix + counts.review + counts.improve == 0) return " No problems found.";
    var parts: std.ArrayList(Str) = .empty;
    if (counts.fix != 0) try parts.append(arena, try arena.print("{d} need{s} fixing", .{ counts.fix, if (counts.fix == 1) "s" else "" }));
    if (counts.review != 0) try parts.append(arena, try arena.print("{d} need{s} review", .{ counts.review, if (counts.review == 1) "s" else "" }));
    if (counts.improve != 0) try parts.append(arena, try arena.print("{d} could be improved", .{counts.improve}));
    const items = parts.items;
    return switch (items.len) {
        1 => arena.print(" {s}.", .{items[0]}),
        2 => arena.print(" {s} and {s}.", .{ items[0], items[1] }),
        else => arena.print(" {s}, {s} and {s}.", .{ items[0], items[1], items[2] }),
    };
}

fn displayFinding(arena: mem.Allocator, out: Output, list: *Output.List, f: Doctor.Finding, all: bool) !void {
    if (f.level == .fix) {
        const reason = if (f.target) |target| try arena.print("{s} {s}", .{ f.reason, target }) else f.reason;
        try out.location(try arguments.displayPath(arena, f.path), f.line, .red, reason);
    } else if (f.check) |check| {
        try list.row(list.displayKey(check.id), if (f.evidence.len != 0) @tagName(f.evidence[0].type) else "record", check.title, null);
        const checked = check.at orelse check.verified;
        try list.field("Last check", if (checked) |at| try terminal.date(arena, at, .day) else "Not recorded");
        if (all) {
            for (check.changed) |c| try list.field("Changed", try c.describe(arena));
            for (check.unknown) |c| try list.field("Unknown", try c.describe(arena));
        } else {
            const cap = 5;
            var names: std.ArrayList(Str) = .empty;
            for (check.changed[0..@min(cap, check.changed.len)]) |c| {
                try names.append(arena, if (c.recorded != null)
                    try c.describe(arena)
                else if (eq(c.reason, "removed"))
                    try arena.print("{s} (removed)", .{c.name})
                else
                    c.name);
            }
            const more = if (check.changed.len > cap) try arena.print(" and {d} more", .{check.changed.len - cap}) else "";
            try list.field("Changed", try arena.print("{s}{s}", .{ try mem.join(arena, ", ", names.items), more }));
        }
    } else try list.wrapped(0, f.reason, null);
    if (f.context.len != 0) {
        const conditions = try arena.alloc(Str, f.context.len);
        for (conditions, f.context) |*text, c| text.* = try arena.print("{s}={s}", .{ c.name, c.value });
        try list.field("Context", try mem.join(arena, " ", conditions));
    }
    if (f.check == null and (all or f.level == .review or f.kind == .rule_conflict)) {
        const n = if (all) f.evidence.len else @min(3, f.evidence.len);
        list.indent = 2;
        list.key_width = 0;
        for (f.evidence[0..n]) |entry| list.measure(entry.id);
        for (f.evidence[0..n]) |entry| {
            try list.typedRow(list.displayKey(entry.id), entry.type, entry.title, null);
            if (all) if (entry.subject) |subject| try list.field("Subject", subject);
            if (all) for (entry.conditions) |condition| try list.field("Context", try arena.print("{s}={s}", .{ condition.name, condition.value }));
            if (entry.run) |run_info| {
                const event = if (run_info.event) |name| try arena.print(" {s}", .{name}) else "";
                try list.field("Run", try arena.print("{s} {s}{s}", .{ run_info.producer, run_info.run, event }));
            }
            if (!entry.data.empty()) try list.field("Data", entry.data.bytes);
            if (all) for (entry.assessments) |row| {
                const scope = if (row.applicability) |value| try arena.print(", {t}", .{value}) else "";
                try list.field("Assessment", try arena.print("{t} ({t}{s}) by {s} on {s}", .{ row.judgment, row.standing, scope, row.reviewer, try list.reference(arena, row.note) }));
            };
        }
        list.indent = 0;
        if (n < f.evidence.len) try list.line(try arena.print("{d} more records", .{f.evidence.len - n}), .dim);
    }
    for (f.investigations) |task| try list.field("Open task", try arena.print("{s} {s}", .{ list.displayKey(task.id).text, task.title }));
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
        const verb: Str = switch (change.?.operation) {
            .plan => "Planned",
            .start => "Started",
            .complete => "Completed",
            .cancel => "Cancelled",
            .assess => "Assessed",
            .withdraw => "Withdrew",
            .hold => "Held",
            .release => "Released",
        };
        const saved = reply.record orelse return out.receiptId(verb, reply.id.?);
        if (!out.tty or out.quiet) return out.printId(reply.id.?);
        try out.announce(verb, .green, saved.id, @tagName(saved.type), saved.title);
        if (!eq(saved.id, reply.id.?)) try out.list().idField("Action", reply.id.?);
        return;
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
    if (out.quiet) {
        if (timeline.claim) |lease| try out.printId(lease.id);
        for (timeline.actions) |a| try out.printId(a.id);
        return;
    }
    const w = out.term.writer;
    var list = out.list();
    try list.row(.{ .text = rec.summary.id }, @tagName(rec.summary.type), rec.summary.title, null);
    list.indent = 2;
    var names: usize = if (timeline.claim == null) 0 else "claim".len;
    for (timeline.actions) |a| names = @max(names, a.action.len);
    for (std.enums.values(Timeline.Action.Period)) |period| {
        const held = if (period == .present) timeline.claim else null;
        var started = false;
        if (held) |lease| {
            started = true;
            try list.heading("Present", null);
            try printStep(&list, lease.id, "claim", names, null, lease.actor);
        }
        for (timeline.actions) |a| {
            if (a.period() != period) continue;
            if (!started) try list.heading(switch (period) {
                .past => "Past",
                .present => "Present",
                .future => "Future",
            }, null);
            started = true;
            const stamp = a.started orelse a.created;
            const actor = if (a.completed) |end| end.actor else stamp.actor;
            const at = if (a.completed) |end| end.at else stamp.at;
            try printStep(&list, a.id, a.action, names, try terminal.date(arena, at, .minute), actor);
            if (a.completed) |end| if (end.outcome != .succeeded) try list.field("Outcome", @tagName(end.outcome));
            if (a.trigger) |trigger| try list.field("When", switch (trigger) {
                .changed => |c| try arena.print("{s} changes from {s}", .{ c.name, c.value }),
                .closed => |id| try arena.print("{s} closes", .{id}),
            });
            if (a.due) |due| try list.field("Due", try terminal.date(arena, due, .minute));
            for (reply.assessments) |row| {
                if (!eq(row.id, a.id)) continue;
                const scope = if (row.applicability) |value| try arena.print(", {t}", .{value}) else "";
                try list.field("Judgment", try arena.print("{t} ({t}{s})", .{ row.judgment, row.standing, scope }));
                try list.idField("Note", mem.sliceTo(row.note, '@'));
            }
            if (Record.Standing.protected(a.action) or eq(a.action, "close")) {
                for ([_]Str{ "assessment", "hold", "fallback", "result", "reason" }, [_]Str{ "Assessment", "Hold", "Fallback", "Result", "Reason" }) |key, label| {
                    if (a.get(key)) |v| try list.field(label, v);
                }
            }
            if (a.completed == null and !a.statement.eql(timeline.statement)) try list.field("Changed", "The statement changed after this action was added");
        }
    }
    if (timeline.actions.len == 0 and timeline.claim == null) try w.writeAll("\nNo recorded actions.\n");
}

fn printStep(list: *Output.List, id: Str, action: Str, width: usize, at: ?Str, actor: ?Str) !void {
    const w = list.term.writer;
    try w.splatByteAll(' ', list.indent);
    try terminal.write(list.term, .id, id);
    try w.print(" {s}", .{action});
    if (at) |time| {
        try w.splatByteAll(' ', width - action.len + 1);
        try w.writeAll(time);
    }
    if (actor) |name| try terminal.print(list.term, .dim, " · {s}", .{name});
    try w.writeByte('\n');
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
        return out.receiptId(if (cmd.project == .join) "Joined" else "Left", id.?);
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
        if (try c.shared()) return listing.displayAccepted(out, try c.process(dry), dry);
        if (try p.isLinkedWorktree()) return invalid("Run automatic acceptance in the primary checkout.", .{});
        if (try s.acceptance() != .automatic) return error.AcceptanceDisabled;
        const reg = try checkout.registry(init, p, !dry);
        defer reg.close();
        var rows: std.ArrayList(lorebin.Reply.Suggestion) = .empty;
        const here = p.id;
        const delegation = try lorebin.storage.Policy.loadDelegation(s);
        for (try Suggestion.list(reg, here, .{ .box = .inbox, .include_body = true })) |item| {
            if (item.edit_target != null) continue;
            if (item.state.status != .pending or delegation.from == null and !eq(item.state.sender, here)) continue;
            if (!try lorebin.storage.Policy.allows(delegation, p, item.state.sender, try item.asRecord(p))) continue;
            const accepted = if (dry) item else try Suggestion.accept(reg, s, item.id, .{ .actor = c.actor, .expected = item.type, .reviewed = item.content() });
            try rows.append(p.arena, .{ .id = item.id, .kind = item.type, .title = item.title, .actor = item.state.sender, .status = @tagName(accepted.state.status), .record = accepted.state.record_id });
        }
        return listing.displayAccepted(out, .{ .suggestions = rows.items }, dry);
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
    try out.saved("Finished", record);
    if (out.quiet or dependents.len == 0) return;
    diagnostic(null, "Connected projects that use this one:", .{});
    for (dependents) |item| diagnostic(null, "  {s}: {s}", .{ item.slug orelse item.project, item.provides.? });
    diagnostic(.dim, "If you changed any of this, send a suggestion with 'lorebin add TITLE --to PROJECT --source ID --message TEXT'.", .{});
}

fn runTaskMutation(c: Session, args: *Args, out: Output) !void {
    const command = c.previous() orelse try taskMutation(c, args);
    const reply = try c.mutate(command);
    switch (command) {
        .finish => return printFinished(c, out, reply.record orelse return error.InvalidResponse),
        .reopen => return out.saved("Reopened", reply.record orelse return error.InvalidResponse),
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
    if (reply.empty) {
        if (out.tty and !out.quiet) try out.term.writer.writeAll("No work is ready.\n");
        return;
    }
    const id = reply.id orelse return error.InvalidResponse;
    const verb: Str = switch (command) {
        .claim => "Claimed",
        .renew => "Renewed",
        else => "Released",
    };
    const task = reply.record orelse return out.receiptId(verb, id);
    if (!out.tty or out.quiet) return out.printId(id);
    try out.announce(verb, .green, task.id, @tagName(task.type), task.title);
    if (command != .release) try out.list().advice("Next", try c.state.project.arena.print("When the work is done, run 'lorebin finish {s}'.", .{id}));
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
        return printStatus(c, out, reply, url, mode, open);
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
    if (out.quiet) {
        if (reply.body) |revisions| try out.printId(revisions);
        for (reply.items) |rec| try out.printId(rec.revision);
        for (reply.archived) |rev| try out.printId(rev);
        return;
    }
    return printHistory(p, out, query.history.id, reply);
}

fn printStatus(c: Session, out: Output, reply: lorebin.Reply, url: ?Str, mode: Str, open: usize) !void {
    const p = c.state.project;
    const id = reply.project orelse return error.InvalidResponse;
    var list = out.list();
    const registry = Registry.openLocal(c.init, p);
    defer if (registry) |r| r.close();
    if (registry) |r| if ((try r.slugs()).forCheckout(id, p.path)) |slug| {
        try out.term.writer.writeAll(slug);
        try terminal.write(out.term, .dim, " · ");
    };
    try terminal.write(out.term, .id, id);
    try terminal.line(out.term, .dim, " · {s}", .{mode});
    try out.term.writer.writeByte('\n');
    if (url) |address| try list.property("Service", address);
    try list.property("Agent", reply.actor orelse return error.InvalidResponse);
    try list.property("Open tasks", if (open == 0) "none" else try p.arena.print("{d}", .{open}));
    if (reply.claims.len == 0) return;
    try list.heading("Claimed", null);
    for (reply.claims) |claim| {
        try out.term.writer.writeAll("  ");
        try terminal.write(out.term, .id, claim.task);
        try out.term.writer.writeByte(' ');
        try terminal.write(out.term, .id, claim.id);
        try terminal.line(out.term, .dim, " · {s}", .{claim.actor});
    }
}

fn printHistory(p: Project, out: Output, id: Str, reply: lorebin.Reply) !void {
    const arena = p.arena;
    const w = out.term.writer;
    const current = try p.readIfPresent(id);
    const latest = if (current) |rec| rec.summary else if (reply.items.len != 0) reply.items[0] else null;
    var list = out.list();
    if (latest) |rec| {
        try list.row(.{ .text = id }, @tagName(rec.type), rec.title, null);
    } else try out.printId(id);
    if (reply.items.len + reply.archived.len != 0) try list.heading("Revisions", null);
    const width: usize = if (out.tty) 12 else 64;
    for (reply.items, 0..) |rec, i| {
        try w.writeAll("  ");
        try terminal.write(out.term, .id, rec.revision[0..@min(width, rec.revision.len)]);
        try w.print(" {s}", .{try terminal.date(arena, rec.updated, .minute)});
        if (i < reply.workflows.len) try terminal.print(out.term, .dim, " · {t}", .{reply.workflows[i].workflow.phase()});
        try w.writeByte('\n');
    }
    for (reply.archived) |rev| {
        try w.writeAll("  ");
        try terminal.write(out.term, .id, rev[0..@min(width, rev.len)]);
        try w.writeAll(" archived\n");
    }
    var titles: std.ArrayList(Str) = .empty;
    var newer = latest;
    for (reply.items) |older| {
        if (!eq(older.title, newer.?.title))
            try titles.append(arena, try arena.print("{s} (until {s})", .{ older.title, try terminal.date(arena, newer.?.updated, .day) }));
        newer = older;
    }
    if (titles.items.len != 0) try list.heading(if (titles.items.len == 1) "Earlier title" else "Earlier titles", null);
    for (titles.items) |title| try list.line(title, null);
    if (reply.claims.len != 0) try list.heading("Claims", null);
    for (reply.claims) |claim| {
        const reason = if (claim.reason) |text| try arena.print(" ({s})", .{text}) else "";
        try w.writeAll("  ");
        try terminal.write(out.term, .id, claim.id);
        try w.print(" {s}{s}", .{ claim.status, reason });
        try terminal.line(out.term, .dim, " · {s}", .{claim.actor});
    }
    if (reply.reports.len != 0) try list.heading("Checks", null);
    for (reply.reports) |report| {
        try w.writeAll("  ");
        try terminal.write(out.term, .id, report.id);
        try w.print(" {t}", .{report.check});
        try terminal.write(out.term, .dim, " · ");
        try terminal.line(out.term, .id, "{s}", .{report.claim});
    }
    if (reply.items.len + reply.archived.len < 2) return;
    try w.writeByte('\n');
    if (out.tty and current != null) list.abbreviateIds(p, null, &.{id});
    try list.hint(try arena.print("To read one, run 'lorebin show {s} --revision HASH --format markdown'.", .{list.displayKey(id).text}));
}

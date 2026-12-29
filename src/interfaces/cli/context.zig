const std = @import("std");
const mem = std.mem;
const lorebin = @import("lorebin");
const Record = lorebin.Record;
const Project = lorebin.Project;
const graph = lorebin.search.graph;
const context = lorebin.search.context;
const recall = lorebin.search.recall;
const Index = lorebin.search.Index;
const arguments = @import("arguments.zig");
const browse = @import("browse.zig");
const queries = @import("queries.zig");
const Output = @import("Output.zig");
const List = Output.List;
const terminal = Output.terminal;
const Session = @import("Session.zig");
const Str = []const u8;

const Commands = struct {
    claim: ?[6]Str = null,
    add: ?[12]Str = null,
    finish: ?[8]Str = null,

    fn prepare(project: Project, task: Record.Summary, live: browse.TaskAccess) !Commands {
        var result: Commands = .{};
        for (live.actions.available_actions) |action| {
            switch (action) {
                .claim => result.claim = .{ "lorebin", "claim", task.id, "--request-id", try key(project, "claim"), "--json" },
                .add, .finish => {
                    const active = live.claim orelse return error.InvalidResponse;
                    if (!arguments.eq(active.task, task.id) or !arguments.eq(active.status, "active")) return error.InvalidResponse;
                    const request = try key(project, @tagName(action));
                    if (action == .add) {
                        result.add = .{ "lorebin", "add", "TITLE", "--claim", active.id, "--check", "passed|failed", "--revision", task.revision, "--request-id", request, "--json" };
                    } else {
                        result.finish = .{ "lorebin", "finish", active.id, "--revision", task.revision, "--request-id", request, "--json" };
                    }
                },
                else => {},
            }
        }
        return result;
    }

    fn key(project: Project, verb: Str) !Str {
        return project.arena.print("{s}-{s}", .{ verb, try Project.newId(project.arena, project.io) });
    }
};

const Request = struct {
    task: ?Str = null,
    question: Str = "",
    files: []const Str = &.{},
    conditions: []const Str = &.{},

    fn parse(arena: mem.Allocator, args: *arguments.Args) !struct { Request, bool } {
        var pairs: std.ArrayList(Str) = .empty;
        while (try args.option("--context")) |pair| try pairs.append(arena, pair);
        var files: std.StringArrayHashMapUnmanaged(void) = .empty;
        while (try args.option("--file")) |file| try files.put(arena, try path(arena, file), {});
        const input = if (args.values.items.len == 0) "" else mem.trim(u8, try args.raw(), " \r\n\t");
        if (args.values.items.len != 0 and input.len == 0) return error.InvalidInput;
        const structured = mem.startsWith(u8, input, "{");
        var request: Request = if (structured)
            std.json.parseFromSliceLeaky(Request, arena, input, .{}) catch |err| switch (err) {
                error.OutOfMemory => return err,
                else => return arguments.invalid("Use one JSON object with task, question, files or conditions.", .{}),
            }
        else
            .{ .question = input };
        if (mem.findScalar(u8, request.question, 0) != null) return error.InvalidInput;
        for (request.files) |file| try files.put(arena, try path(arena, file), {});
        try pairs.appendSlice(arena, request.conditions);
        request.files = files.keys();
        request.conditions = pairs.items;
        return .{ request, structured };
    }
};

const Response = struct {
    status: Str,
    external: ?Project = null,
    result: context.Result = .{},
    choices: []const Record.Summary = &.{},
    live: ?browse.TaskAccess = null,
    commands: ?Commands = null,
    search: ?recall.Result = null,

    fn warn(self: *Response, arena: mem.Allocator, kind: Str, detail: Str) !void {
        const issue: context.Issue = .{ .kind = kind, .id = self.result.work.?.summary.id, .detail = detail };
        self.result.issues = try mem.concat(arena, context.Issue, &.{ self.result.issues, &.{issue} });
    }

    pub fn jsonStringify(self: Response, w: *std.json.Stringify) !void {
        try w.beginObject();
        try w.objectField("status");
        try w.write(self.status);
        if (self.external) |p| {
            try w.objectField("project");
            try w.write(.{ .id = p.id, .root = p.path });
        }
        if (self.choices.len != 0) {
            try w.objectField("choices");
            try w.beginArray();
            for (self.choices) |s| try w.write(.{ .id = s.id, .title = s.title, .slug = s.slug });
            try w.endArray();
        }
        if (self.result.work) |r| {
            try w.objectField("work");
            try w.write(.{
                .id = r.summary.id,
                .revision = r.summary.revision,
                .title = r.summary.title,
                .type = r.summary.type,
                .subject = r.subject,
                .conditions = r.conditions,
                .summary = self.result.focus.?.summary,
                .lifecycle = self.result.focus.?.lifecycle,
                .applicability = self.result.focus.?.applicability,
                .files = r.files,
                .links = r.links,
                .workflow = r.workflow,
                .checkpoint = if (r.summary.type == .task) r.taskSummary() else null,
                .content = if (r.summary.type != .task) r.content else null,
                .verified = r.verified,
            });
        }
        if (self.live) |live| {
            try w.objectField("claim");
            try w.write(live.claim);
            try w.objectField("available_actions");
            try w.write(live.actions.available_actions);
            try w.objectField("blocked_actions");
            try w.write(live.actions.blocked_actions);
            try w.objectField("commands");
            try w.write(self.commands);
        }
        inline for (.{ "needs", "effects", "decisions", "assessments", "issues" }) |field| {
            try w.objectField(field);
            try w.write(@field(self.result, field));
        }
        if (self.search) |found| {
            try found.writeFields(w);
        } else {
            try w.objectField("matches");
            try w.beginArray();
            try w.endArray();
        }
        try w.endObject();
    }

    const affected_limit = 10;

    fn print(self: Response, out: Output, project: Project, registry: ?lorebin.storage.Registry, all: bool) !void {
        const arena = project.arena;
        if (out.json) return out.result(self);
        if (out.quiet) {
            if (self.result.work) |r| return out.printId(r.summary.id);
            for (self.choices) |s| try out.printId(s.id);
            for (self.result.needs) |item| try out.printId(item.id);
            if (self.search) |found| {
                for (found.matches) |match| try out.printId(match.record.id);
                for (found.linked) |match| try out.printId(match.record.id);
            }
            return;
        }
        var list = out.list();
        if (out.tty) list.abbreviateIds(project, registry, try self.ids(arena));
        if (self.external) |p| try list.hint(try arena.print("Project {s}", .{p.path}));
        if (self.choices.len > 0) {
            for (self.choices) |s| list.measure(s.id);
            for (self.choices) |s| try list.typedRow(list.displayKey(s.id), s.type, s.title, s.slug);
            try list.term.writer.writeByte('\n');
            return list.hint("Choose an open task with 'lorebin context ID'.");
        }
        if (mem.eql(u8, self.status, "idle")) return list.hint("No open tasks in this checkout.");
        const work = self.result.work;
        if (work) |record| try self.printWork(record, &list, arena);
        const counted = try self.printIssues(&list, arena, all);
        var decided = false;
        for (self.result.decisions) |decision| {
            if (!all and decision.status == .resolved and (decision.data == null or decision.data.?.empty())) continue;
            if (!decided) try separate(&list, "Decisions", null);
            decided = true;
            list.indent = 2;
            try browse.printChoice(decision, arena, &list);
        }
        list.indent = 0;
        const show_needs = all or work == null;
        if (show_needs) try printItems(&list, arena, "Needs", self.result.needs, all);
        const affected = self.result.effects;
        const shown = if (all) affected.len else @min(affected.len, affected_limit);
        try printItems(&list, arena, "Affects", affected[0..shown], all);
        if (all and self.result.assessments.len != 0) {
            try separate(&list, "Assessments", null);
            for (self.result.assessments) |assessment| {
                const fact = list.displayKey(assessment.fact).text;
                if (assessment.comparisons.len == 0) try list.line(try arena.print("{s} has not been compared with an observation", .{fact}), null);
                for (assessment.comparisons) |row| {
                    try list.line(try arena.print("{s} {t} on {s} ({t}, {t})", .{ fact, row.judgment, try list.reference(arena, row.note), row.standing, row.applicability orelse .unknown }), null);
                }
            }
        }
        const needed = if (show_needs) 0 else self.result.needs.len;
        const hidden = affected.len - shown;
        if (needed + hidden != 0 or (!all and counted)) {
            try list.term.writer.writeByte('\n');
            const task = work != null and work.?.summary.type == .task;
            const owner: Str = if (task) "this task" else "this record";
            const plural: Str = if (needed == 1) "" else "s";
            try list.hint(if (needed != 0 and hidden != 0)
                try arena.print("Not shown: {d} record{s} {s} needs and {d} more it affects. Use --all to list everything.", .{ needed, plural, owner, hidden })
            else if (needed != 0)
                try arena.print("Not shown: {d} record{s} {s} needs. Use --all to list everything.", .{ needed, plural, owner })
            else if (hidden != 0)
                try arena.print("Not shown: {d} more under Affects. Use --all to list everything.", .{hidden})
            else
                "Use --all to list each one.");
        }
        if (self.search) |found| {
            if (list.started) try list.term.writer.writeByte('\n');
            return queries.printRecall(found, project, registry, out, arena);
        }
        if (mem.eql(u8, self.status, "no_match")) try list.hint("No matching records.");
    }

    fn ids(self: Response, arena: mem.Allocator) ![]const Str {
        var result: std.ArrayList(Str) = .empty;
        for (self.choices) |s| try result.append(arena, s.id);
        for ([_][]const context.Item{ self.result.needs, self.result.effects }) |items| {
            for (items) |item| try result.append(arena, item.id);
        }
        for (self.result.issues) |issue| {
            try result.append(arena, issue.id);
            try result.append(arena, issue.detail);
        }
        return result.items;
    }

    fn separate(list: *List, name: Str, style: ?terminal.Style) !void {
        if (list.started) return list.heading(name, style);
        list.started = true;
        try terminal.line(list.term, style, "{s}", .{name});
    }

    fn printWork(self: Response, record: *const Record, list: *List, arena: mem.Allocator) !void {
        const summary = record.summary;
        const claim = if (self.live) |live| live.claim else null;
        const state: ?Str = if (summary.type != .task)
            (if (self.result.focus.?.lifecycle == .current) summary.status else @tagName(self.result.focus.?.lifecycle))
        else if (summary.disposition == .unavailable)
            "Closed, outcome unknown"
        else if (record.taskHasStatus("CLOSED"))
            "Closed"
        else if (claim) |held|
            try arena.print("Open, claimed by {s}", .{held.actor})
        else
            "Open";
        try list.page(arena, summary.id, @tagName(summary.type), summary.title, .{ .state = state, .slug = summary.slug, .created = summary.created, .updated = summary.updated });
        if (claim) |held| {
            try list.heading("Claim", null);
            try list.line(held.id, .id);
        }
        if (summary.type != .task) return list.section("Summary", self.result.focus.?.summary);
        const work = record.taskSummary();
        try list.section("Objective", work.objective);
        try list.section("Attempts", work.attempts);
        try list.section("Progress", work.progress);
        try list.section("Verification", work.verification);
        try list.section("Next step", work.next);
    }

    fn printItems(list: *List, arena: mem.Allocator, name: Str, items: []const context.Item, detailed: bool) !void {
        if (items.len == 0) return;
        try separate(list, name, null);
        list.indent = 2;
        list.key_width = 0;
        for (items) |item| list.measure(item.id);
        for (items) |item| {
            try list.typedRow(list.displayKey(item.id), item.type, item.title, null);
            if (!detailed) continue;
            if ((item.lifecycle != .current and item.lifecycle != .closed) or item.applicability != .matches)
                try list.field("State", try arena.print("{t}, {t}", .{ item.lifecycle, item.applicability }));
            if (item.via) |via| try list.field("Via", try via.describe(arena));
            if (item.summary) |text| try list.field("Summary", text);
        }
        list.indent = 0;
    }

    const Reason = struct {
        one: ?Str = null,
        many: Str,
        names: enum { none, record, target, replacement } = .record,
        issues: std.ArrayList(context.Issue) = .empty,
    };

    fn explain(issue: context.Issue) Reason {
        const Kind = enum { changed_file, unknown_file, changed_condition, missing_condition, superseded, stale_evidence, stale_link, new_decision, blocked, conflict, unknown_decision, unavailable_decision, contrary, inconclusive, unapproved, paused, withdrawn, cancelled };
        return switch (std.meta.stringToEnum(Kind, issue.kind) orelse return .{ .many = issue.detail }) {
            .changed_file => .{ .one = "file change since the last checks", .many = "file changes since the last checks", .names = .none },
            .unknown_file => .{ .one = "file that could not be compared", .many = "files that could not be compared", .names = .none },
            .changed_condition => .{ .one = "changed condition", .many = "changed conditions", .names = .none },
            .missing_condition => if (mem.find(u8, issue.detail, "version not supplied") != null)
                .{ .one = "version not supplied", .many = "versions not supplied", .names = .none }
            else
                .{ .one = "condition not supplied", .many = "conditions not supplied", .names = .none },
            .superseded => .{ .one = "superseded record", .many = "superseded records", .names = .replacement },
            .stale_evidence => .{ .one = "fact without a current assessment", .many = "facts without a current assessment" },
            .stale_link => .{ .one = "link to an older revision", .many = "links to older revisions", .names = .target },
            .new_decision => .{ .one = "rule changed after this task", .many = "rules changed after this task" },
            .blocked => .{ .one = "unfinished prerequisite", .many = "unfinished prerequisites", .names = .target },
            .conflict => .{ .one = "conflict", .many = "conflicts", .names = .target },
            .unknown_decision => .{ .one = "decision without an approved rule", .many = "decisions without an approved rule", .names = .target },
            .unavailable_decision => .{ .one = "decision that cannot be used", .many = "decisions that cannot be used", .names = .target },
            .contrary => .{ .one = "contrary observation", .many = "contrary observations" },
            .inconclusive => .{ .one = "inconclusive observation", .many = "inconclusive observations" },
            .unapproved => .{ .one = "rule without approval", .many = "rules without approval" },
            .paused => .{ .one = "record on hold", .many = "records on hold" },
            .withdrawn => .{ .one = "withdrawn record", .many = "withdrawn records" },
            .cancelled => .{ .one = "cancelled record", .many = "cancelled records" },
        };
    }

    fn subjects(reason: Reason, list: *const List, arena: mem.Allocator) !Str {
        if (reason.names == .none) return "";
        const issues = reason.issues.items;
        var names: std.StringArrayHashMapUnmanaged(void) = .empty;
        for (issues) |issue| try names.put(arena, list.displayKey(if (reason.names == .record) issue.id else issue.detail).text, {});
        if (names.count() > 3) return "";
        const lead: Str = if (reason.names != .replacement)
            ": "
        else if (names.count() == 1 and issues.len == 2)
            ", both replaced by "
        else
            ", replaced by ";
        return mem.concat(arena, u8, &.{ lead, try mem.join(arena, ", ", names.keys()) });
    }

    fn printIssues(self: Response, list: *List, arena: mem.Allocator, all: bool) !bool {
        if (self.result.issues.len == 0) return false;
        var counted = false;
        var reasons: std.StringArrayHashMapUnmanaged(Reason) = .empty;
        for (self.result.issues) |issue| {
            const reason = explain(issue);
            const entry = try reasons.getOrPutValue(arena, reason.many, reason);
            try entry.value_ptr.issues.append(arena, issue);
        }
        const Order = struct {
            values: []const Reason,
            pub fn lessThan(order: @This(), a: usize, b: usize) bool {
                return order.values[a].issues.items.len > order.values[b].issues.items.len;
            }
        };
        reasons.sort(Order{ .values = reasons.values() });
        try separate(list, "Needs review", .yellow);
        const width = std.fmt.count("{d}", .{reasons.values()[0].issues.items.len});
        for (reasons.values()) |reason| {
            const issues = reason.issues.items;
            const one = reason.one orelse {
                try list.line(reason.many, null);
                continue;
            };
            counted = true;
            const count = try arena.print("{d}", .{issues.len});
            try list.term.writer.splatByteAll(' ', 2 + width - count.len);
            try list.wrapped(3 + width, try arena.print("{s} {s}{s}", .{ count, if (issues.len == 1) one else reason.many, try subjects(reason, list, arena) }), null);
            if (!all) continue;
            for (issues) |issue| {
                try list.term.writer.splatByteAll(' ', 3 + width);
                const key = list.displayKey(issue.id);
                try key.write(list.term);
                try list.term.writer.writeByte(' ');
                try list.wrapped(4 + width + key.text.len, try list.reference(arena, issue.detail), null);
            }
        }
        return counted;
    }
};

fn conditions(init: std.process.Init, project: Project, pairs: []const Str) !graph.Context {
    const arena = project.arena;
    var values: std.ArrayList(Record.model.Condition) = .empty;
    var ctx: graph.Context = .{ .project = project, .env = init.environ_map, .conditions = &.{}, .comparison = .{} };
    for (pairs) |pair| {
        if (mem.findAny(u8, pair, "\x00\r\n") != null or mem.trim(u8, pair, " \t").len != pair.len) return error.InvalidInput;
        if (mem.cutPrefix(u8, pair, "tool.")) |version| {
            try arguments.addVersion(arena, &ctx.comparison, .tool, version);
        } else if (mem.cutPrefix(u8, pair, "dependency.")) |version| {
            try arguments.addVersion(arena, &ctx.comparison, .dependency, version);
        } else {
            try Record.model.Condition.add(&values, arena, pair);
        }
    }
    ctx.conditions = values.items;
    ctx = try arguments.versionContext(ctx);
    for (values.items) |condition| {
        if (ctx.comparison.dependencies.get(condition.name)) |v| {
            if (!arguments.eq(v, condition.value)) return error.InvalidInput;
        } else try ctx.comparison.dependencies.put(arena, condition.name, condition.value);
    }
    return ctx;
}

fn referenceFor(value: Str) ?Project.Reference {
    const ref = Project.splitReference(value) catch return null;
    if (Project.isId(ref.ref) or Record.validSlugReference(ref.ref) or Project.isSuggestionId(ref.ref)) return ref;
    return null;
}

fn resolve(init: std.process.Init, view: *lorebin.search.sync.Read, ref: Str) !Str {
    const project = view.project;
    if (mem.startsWith(u8, ref, "s-") and (Project.isSuggestionId(ref) or Project.isIdPrefix(ref[2..]))) {
        var observing = project;
        observing.observing = true;
        const client = try Session.open(init, observing, null, null);
        defer client.close();
        const work = try client.query(.{ .list = .{ .id = ref } });
        if (work.items.len == 0) return error.MissingItem;
        return work.items[0].id;
    }
    return Index.resolve(view, ref);
}

pub fn run(init: std.process.Init, args: *arguments.Args, root: ?Str, out: Output) !void {
    const arena = init.arena.allocator();
    const all = args.remove("--all") != null;
    const request, const structured = try Request.parse(arena, args);
    var ref = if (request.task) |key| try Project.splitReference(key) else if (!structured) referenceFor(request.question) else null;
    var name = if (ref) |r| r.project else null;
    const here = try arguments.openCheckout(init, root, name != null);
    defer if (here) |p| p.close();
    const registry = if (name != null)
        try arguments.checkout.registry(init, here, false)
    else if (out.tty and !out.quiet and here != null)
        lorebin.storage.Registry.openLocal(init, here.?)
    else
        null;
    defer if (registry) |r| r.close();
    if (name) |key| {
        if (!structured and !Project.isProjectId(key)) {
            name = try (try registry.?.slugs()).lookup(key);
            if (name == null) ref = null;
        }
    }
    const project, const local = try arguments.checkout.select(here, registry, name);
    defer if (!local) project.close();
    var reply: Response = .{ .status = "found", .external = if (local) null else project };
    {
        var view: lorebin.search.sync.Read = .{ .project = project };
        defer view.close();
        var ctx = try conditions(init, project, request.conditions);
        ctx.view = &view;
        var question = request.question;
        var id: ?Str = null;
        if (ref) |target| {
            id = resolve(init, &view, target.ref) catch |err| switch (err) {
                error.MissingRecord => if (structured or target.project != null) return err else null,
                else => return err,
            };
            if (id != null and !structured) question = "";
        } else if (question.len == 0 and request.files.len == 0) {
            const open = try Index.listIn(&view, .{ .kind = .task, .task_status = "OPEN", .descending = true, .sort_by = .updated });
            if (open.len != 1) {
                const choices: Response = .{ .status = if (open.len == 0) "idle" else "choose", .choices = open };
                return choices.print(out, project, registry, all);
            }
            id = open[0].id;
        }
        const record = if (id) |key| load: {
            const focus = try arena.create(Record);
            focus.* = try project.read(key);
            if (request.task != null and focus.summary.type != .task) return arguments.invalid("Use a task ID for task.", .{});
            break :load focus;
        } else null;
        reply.result = try context.collect(ctx, record, request.files);
        if (question.len != 0) reply.search = try context.question(init, ctx, question);
    }
    if (reply.result.work) |r| {
        if (r.taskHasStatus("OPEN")) {
            const live = try browse.taskAccess(init, project, r.summary, args.agent);
            reply.live = live;
            if (out.json) reply.commands = if (local) try Commands.prepare(project, r.summary, live) else .{};
            if (!live.available) try reply.warn(arena, "unavailable", "Check the current claim and revision");
            if (live.claim) |claim| {
                for (live.actions.blocked_actions) |block| {
                    if (block.action == .add and mem.eql(u8, block.reason, "AccessDenied"))
                        try reply.warn(arena, "blocked", try arena.print("Claim held by {s}", .{claim.actor}));
                }
            }
        }
    }
    reply.status = reply.result.status(reply.search);
    return reply.print(out, project, registry, all);
}

fn path(arena: mem.Allocator, value: Str) !Str {
    return lorebin.storage.evidence.relativePath(try arguments.recordPath(arena, value)) orelse error.InvalidInput;
}

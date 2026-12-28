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

    fn print(self: Response, out: Output, arena: mem.Allocator) !void {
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
        if (self.external) |p| try list.field("Project", p.path);
        if (self.choices.len > 0) {
            try out.term.writer.writeAll("Choose an open task with 'lorebin context ID'.\n");
            for (self.choices) |s| try list.record(s);
            return;
        }
        if (mem.eql(u8, self.status, "idle")) return out.term.writer.writeAll("No open tasks in this checkout.\n");
        if (self.result.work) |record| {
            try list.record(record.summary);
            try list.field("Status", self.status);
            if (self.live) |live| if (live.claim) |claim| try list.field("Claim", try arena.print("{s} ({s})", .{ claim.id, claim.actor }));
            if (record.summary.type == .task) {
                const work = record.taskSummary();
                if (work.objective) |text| try list.field("Objective", text);
                if (work.attempts) |text| try list.field("Attempts", text);
                if (work.progress) |text| try list.field("Progress", text);
                if (work.verification) |text| try list.field("Verification", text);
                if (work.next) |text| try list.field("Next step", text);
            } else if (self.result.focus.?.summary) |text| try list.field("Summary", text);
        }
        for (self.result.issues) |issue| try list.warningField("Issue", try arena.print("{s}  {s}  {s}", .{ issue.kind, issue.id, issue.detail }), null);
        for (self.result.decisions) |decision| try browse.printChoice(decision, arena, &list);
        for ([_][]const context.Item{ self.result.needs, self.result.effects }, [_]Str{ "Needs", "Affects" }) |items, label| {
            for (items) |item| {
                try list.field(label, try arena.print("{s}  {s} [{t}, {t}]", .{ item.id, item.title, item.lifecycle, item.applicability }));
                if (item.via) |via| try list.field("Via", try via.describe(arena));
                if (item.summary) |text| try list.field("Summary", text);
            }
        }
        for (self.result.assessments) |assessment| {
            if (assessment.comparisons.len == 0) try list.field("Unassessed", assessment.fact);
            for (assessment.comparisons) |row| try list.field("Assessment", try arena.print("{s}  {t} ({t}, {t})  {s}", .{ assessment.fact, row.judgment, row.standing, row.applicability orelse .unknown, row.note }));
        }
        if (self.search) |found| return queries.printRecall(found, arena, &list);
        if (mem.eql(u8, self.status, "no_match")) try out.term.writer.writeAll("No matching records.\n");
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

fn resolve(init: std.process.Init, project: Project, ref: Str) !Str {
    if (mem.startsWith(u8, ref, "s-") and (Project.isSuggestionId(ref) or Project.isIdPrefix(ref[2..]))) {
        var observing = project;
        observing.observing = true;
        const client = try Session.open(init, observing, null, null);
        defer client.close();
        const work = try client.query(.{ .list = .{ .id = ref } });
        if (work.items.len == 0) return error.MissingItem;
        return work.items[0].id;
    }
    return project.resolve(ref);
}

pub fn run(init: std.process.Init, args: *arguments.Args, root: ?Str, out: Output) !void {
    const arena = init.arena.allocator();
    const request, const structured = try Request.parse(arena, args);
    var ref = if (request.task) |key| try Project.splitReference(key) else if (!structured) referenceFor(request.question) else null;
    var name = if (ref) |r| r.project else null;
    const here = try arguments.openCheckout(init, root, name != null);
    defer if (here) |p| p.close();
    const registry = if (name != null) try arguments.checkout.registry(init, here, false) else null;
    defer if (registry) |r| r.close();
    if (name) |key| {
        if (!structured and !Project.isProjectId(key)) {
            name = try (try registry.?.slugs()).lookup(key);
            if (name == null) ref = null;
        }
    }
    const project, const local = try arguments.checkout.select(here, registry, name);
    defer if (!local) project.close();
    const ctx = try conditions(init, project, request.conditions);
    var question = request.question;
    var id: ?Str = null;
    if (ref) |target| {
        id = resolve(init, project, target.ref) catch |err| switch (err) {
            error.MissingRecord => if (structured or target.project != null) return err else null,
            else => return err,
        };
        if (id != null and !structured) question = "";
    } else if (question.len == 0 and request.files.len == 0) {
        const open = try Index.list(project, .{ .kind = .task, .task_status = "OPEN", .descending = true, .sort_by = .updated });
        if (open.len != 1) {
            const choices: Response = .{ .status = if (open.len == 0) "idle" else "choose", .choices = open };
            return choices.print(out, arena);
        }
        id = open[0].id;
    }
    const record = if (id) |key| blk: {
        const focus = try arena.create(Record);
        focus.* = try project.read(key);
        if (request.task != null and focus.summary.type != .task) return arguments.invalid("Use a task ID for task.", .{});
        break :blk focus;
    } else null;
    var reply: Response = .{ .status = "found", .external = if (local) null else project, .result = try context.collect(ctx, record, request.files) };
    if (question.len != 0) reply.search = try queries.question(init, ctx, question);
    if (record) |r| {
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
            reply.status = "resume";
        } else if (r.summary.type == .task) reply.status = "closed";
    } else if (reply.result.needs.len == 0 and (reply.search == null or reply.search.?.matches.len == 0)) reply.status = "no_match";
    if (reply.result.issues.len != 0) reply.status = "review";
    for (reply.result.issues) |issue| if (mem.eql(u8, issue.kind, "blocked")) {
        reply.status = "blocked";
        break;
    };
    return reply.print(out, arena);
}

fn path(arena: mem.Allocator, value: Str) !Str {
    return lorebin.storage.evidence.relativePath(try arguments.recordPath(arena, value)) orelse error.InvalidInput;
}

const checkout = @import("checkout.zig");
const lorebin = @import("lorebin");
const Session = @import("Session.zig");
const std = @import("std");
const mem = std.mem;
const terminal = @import("terminal.zig");
const diagnostic = terminal.diagnostic;
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const Record = lorebin.Record;
const Show = @import("Show.zig");
const Output = @import("Output.zig");
const index = lorebin.search.Index;
const source = lorebin.search.source;
const verification_history = lorebin.storage.verification;
const evidence = lorebin.storage.evidence;
const memory = lorebin.search.recall;
const help = @import("help.zig");
const Str = []const u8;
const arguments = @import("arguments.zig");
const context_query = @import("context.zig");
const listing = @import("listing.zig");
const references = @import("references.zig");
const suggestions = @import("suggestions.zig");
const invalid = arguments.invalid;
const Args = arguments.Args;
const Item = references.Item;
const eq = arguments.eq;

const ItemView = union(enum) {
    summary,
    inspect,
    brief,
    full,
    similar: struct { selection: Registry.Selection, limit: ?usize },
};

pub fn runShow(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const arena = init.arena.allocator();
    if (args.topic.show != .trace and args.flagIndex("--follow") != null) return invalid("Use --follow with --trace.", .{});
    switch (args.topic.show) {
        .item => if (args.flagIndex("--relation") == null) return showItem(init, args, root, out),
        .history => return suggestions.runHistory(init, args, root, out),
        .handoff => return runItem(init, root, out, try args.one(), .inspect, .{ .agent = args.agent }),
        else => {},
    }
    const project = try checkout.open(init, root, false);
    defer project.close();
    switch (args.topic.show) {
        .item, .trace => return context_query.runGraph(init, args, project, out),
        .evidence => {
            const options = try context_query.comparisonOptions(arena, args);
            const id = try project.resolve(try args.one());
            return context_query.showEvidence(init, project, try project.read(id), options, out);
        },
        .references => {
            var refs: Registry.References = .{ .init = init, .local = project, .registry = Registry.openLocal(init, project) };
            defer if (refs.registry) |r| r.close();
            const hits = try source.scan(project, .{ .id = try refs.resolveTarget(try args.one()) });
            if (out.json) return out.result(hits);
            for (hits) |hit| {
                if (hit.id) |id| {
                    try terminal.write(out.term, terminal.id_color, id);
                    try out.term.writer.writeAll("  ");
                }
                try out.location(try arguments.displayPath(arena, hit.path), hit.line, null, hit.text);
            }
        },
        .history, .handoff => unreachable,
    }
}

fn showItem(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const mode = try args.showView();
    const rev = try args.once("--revision");
    const format = try args.once("--format");
    if (format) |f| if (!eq(f, "markdown") or mode != null) return error.InvalidInput;
    if (args.values.items.len == 1) {
        const ref = args.values.items[0];
        const draft = mem.startsWith(u8, ref, "d-");
        const suggestion = mem.startsWith(u8, ref, "s-");
        const partial = (draft or suggestion) and Project.isIdPrefix(ref[2..]);
        if (partial or Project.isClaimId(ref) or ((draft or suggestion) and Project.isId(ref[2..]))) {
            const project = if (partial)
                try arguments.openCheckout(init, root, true)
            else
                try checkout.openUnchecked(init, root, false);
            if (project) |p| {
                defer p.close();
                const c = try args.session(init, p);
                defer c.close();
                if (try showSessionItem(c, out, ref, partial, rev, format, mode)) return;
            }
        }
    }
    if (args.flagIndex("--since") != null or args.flagIndex("--limit") != null)
        return invalid("Use 'doctor' to list records with changed conditions.", .{});
    if (args.flagIndex("--tool") != null or args.flagIndex("--dependency") != null)
        return invalid("Use 'show ID --evidence' or 'doctor' to compare versions.", .{});
    const view: ItemView = if (mode) |selected| switch (selected) {
        .brief => .brief,
        .full => .full,
    } else .summary;
    if (args.values.items.len != 1)
        return invalid("Use '{s}' with one ID or slug.", .{if (mode) |v| v.usage() else "show ID"});
    return runItem(init, root, out, try args.one(), view, .{ .revision = rev, .markdown = format != null, .agent = args.agent });
}

fn showSessionItem(c: Session, out: Output, ref: Str, partial: bool, rev: ?Str, format: ?Str, mode: ?help.ShowView) !bool {
    const arena = c.state.project.arena;
    const show = Show.init(arena, out, mode == .brief);
    if (Project.isClaimId(ref)) {
        const result = c.query(.{ .inspect = .{ .id = ref } }) catch |err| {
            if (err != error.UnknownClaim or !Record.validSlugReference(ref)) return err;
            _ = c.state.project.resolve(ref) catch |resolve_err| return if (resolve_err == error.MissingRecord) err else resolve_err;
            return false;
        };
        if (rev != null or format != null) return error.InvalidInput;
        if (out.json) {
            const actions = try @import("access.zig").actions(c.init, result.actions);
            try out.result(.{ .id = result.id, .claim = result.claim, .record = result.record, .available_actions = actions.available_actions, .blocked_actions = actions.blocked_actions });
        } else if (out.quiet) {
            try out.printId(ref);
        } else if (mode == .full) {
            const a = result.claim.?;
            try out.term.writer.print("{s}  {s}  {s}  {s}  #{d}\n", .{ a.id, a.task, a.actor, a.status, a.number });
        } else try show.showClaim(result.record.?.title, result.claim.?);
        return true;
    }
    const id = try references.sessionItemId(c, ref, partial) orelse return false;
    if (rev != null) return error.InvalidInput;
    if (mem.startsWith(u8, ref, "d-")) {
        const data = try c.draftData(id);
        if (out.json) {
            try out.result(data.item);
        } else if (format != null or mode == .full) {
            try out.term.writer.writeAll(data.record.text);
        } else if (out.quiet) {
            try out.printId(id);
        } else try show.render(data.record, .{ .origin = "private draft", .target = data.item.target });
    } else {
        const result = try c.query(.{ .suggestions = .{ .id = ref, .limit = 2 } });
        if (result.suggestions.len == 0) return if (partial) false else error.NoSuggestion;
        if (result.suggestions.len > 1) {
            diagnostic(.red, "Multiple suggestions match '{s}'. Use the full ID.", .{ref});
            return error.Ambiguous;
        }
        const suggestion = result.suggestions[0];
        if (out.json) {
            try out.result(suggestion);
        } else if (format != null or mode == .full) {
            try out.term.writer.writeAll(suggestion.body.?);
        } else if (out.quiet) {
            try out.printId(suggestion.id);
        } else {
            const rec = try Record.parse(arena, suggestion.id, suggestion.body.?, null);
            try show.render(rec, .{
                .origin = try arena.print("{s} suggestion", .{suggestion.status}),
                .submitted_by = suggestion.actor,
                .target = suggestion.record,
            });
        }
    }
    return true;
}

fn readRevision(init: std.process.Init, project: Project, id: Str, revision: Str) !Str {
    if (try project.readIfPresent(id)) |current| {
        if (eq(current.summary.revision, revision)) return current.text;
    }
    const client = try Session.open(init, project, null, null);
    defer client.close();
    const reply = try client.query(.{ .history = .{ .id = id, .revision = .{ .bytes = revision } } });
    const body = reply.body orelse return error.InvalidResponse;
    if (!eq(try Record.revision(project.arena, body), revision)) return error.StaleRevision;
    return body;
}

pub fn runItem(init: std.process.Init, root: ?Str, out: Output, value: Str, view: ItemView, options: struct { revision: ?Str = null, markdown: bool = false, agent: ?Str = null }) !void {
    const arena = init.arena.allocator();
    var selection: Registry.Selection = if (view == .similar) view.similar.selection else .{};
    var reference = try Project.splitReference(value);
    const info = Project.isProjectId(value);
    const bare_slug = view == .summary and Record.validSlug(value);
    const name = if (info) value else reference.project;
    const current = try arguments.openCheckout(init, root, name != null or bare_slug);
    defer if (current) |p| p.close();
    const registry = if (current != null and (name == null or mem.eql(u8, current.?.id, name.?)) and !selection.allowsNoProject())
        Registry.openLocal(init, current.?)
    else
        try checkout.registry(init, current, false);
    defer if (registry) |r| r.close();
    var target = name;
    var item_here: ?Item = null;
    if (bare_slug) {
        if (current) |p| {
            item_here = references.resolveItem(p, registry, reference) catch |err| if (err == error.MissingItem) null else return err;
        }
        if (item_here == null) {
            if (registry) |r| target = try (try r.slugs()).lookup(value);
            if (target == null) return if (current == null) error.NoProject else error.MissingItem;
        }
    } else if (reference.project) |key| {
        if (!Project.isProjectId(key)) reference.project = try registry.?.projectId(key);
        target = reference.project;
    }
    const local = target == null or (current != null and mem.eql(u8, current.?.id, target.?));
    const project = if (local) current.? else try registry.?.resolve(target.?);
    defer if (!local) project.close();
    if (info or (bare_slug and target != null)) {
        if (view != .summary or options.revision != null or options.markdown) return error.InvalidInput;
        return out.projectInfo(project, registry);
    }
    const no_handoff = "Only an open task has a handoff. Use 'lorebin show ID' to read other items.";
    if (view == .inspect and mem.startsWith(u8, reference.ref, "s-") and
        (Project.isSuggestionId(reference.ref) or Project.isIdPrefix(reference.ref[2..])))
    {
        const client = try Session.open(init, project, null, null);
        defer client.close();
        const work = client.query(.{ .list = .{ .id = reference.ref } }) catch |err| switch (err) {
            error.NotReady => return invalid(no_handoff, .{}),
            else => return err,
        };
        if (work.items.len == 0) return invalid(no_handoff, .{});
        reference.ref = work.items[0].id;
    }
    var target_item: Item = if (options.revision != null and Project.isId(reference.ref))
        .{ .record = reference.ref }
    else
        item_here orelse try references.resolveItem(project, registry, reference);
    var record = switch (target_item) {
        .record => |id| if (options.revision) |rev| blk: {
            const body = try readRevision(init, project, id, rev);
            if (options.markdown) return if (out.json) out.result(body) else out.term.writer.writeAll(body);
            break :blk try Record.parseStored(arena, id, body, rev);
        } else try project.read(id),
        .suggestion => |item| if (options.revision == null) try item.asRecord(project) else return error.InvalidInput,
    };
    if (view == .inspect and !record.taskHasStatus("OPEN")) return invalid(no_handoff, .{});
    if (options.markdown) return if (out.json) out.result(record.text) else out.term.writer.writeAll(record.text);
    if (out.quiet) return out.printId(record.summary.id);
    if (view != .similar and record.summary.state == .suggested) {
        const item = &target_item.suggestion;
        const here = project.id;
        if (view == .brief and out.json) record.content = record.content.preview(480);
        if (view == .full) try item.loadEvidence(registry.?, here) else item.body = null;
        if (out.json) {
            var result = item.view(here);
            result.record = &record;
            return out.result(result);
        }
        if (view == .full) {
            var list = out.list();
            list.term.mode = .no_color;
            return list.suggestionDetails(project, item.*, record, .full);
        }
        return Show.init(arena, out, view == .brief).render(record, .{
            .origin = try arena.print("{t} suggestion", .{item.state.status}),
            .suggestion = item.view(here),
            .sender_label = try item.senderLabel(project),
        });
    }
    if (view == .similar) {
        if (!local and selection.mode == null) {
            selection.mode = .projects;
            try selection.projects.put(arena, target.?, 0);
        }
        if (current == null and !selection.allowsNoProject()) return error.NoProject;
        var query: lorebin.search.similar.SimilarQuery = .{ .title = record.summary.title, .files = record.files };
        if (record.summary.state == .recorded) query.exclude = record.summary.id else query.exclude_suggestion = record.summary.id;
        return listing.printSimilar(init, current, registry, .{
            .selection = selection,
            .limit = view.similar.limit,
            .external = if (local) null else project,
            .query = query,
        }, out);
    }
    var claim: ?lorebin.Claim = null;
    const actions: lorebin.Eligibility.Actions = if (out.json and record.summary.type == .task and options.revision == null) blk: {
        var observing = project;
        observing.observing = true;
        const session = try Session.open(init, observing, options.agent, null);
        defer session.close();
        const live = session.query(.{ .timeline = .{ .id = record.summary.id } }) catch |err| switch (err) {
            error.Offline, error.GenerationChanged => break :blk .{},
            else => return err,
        };
        if (!eq(live.record.?.revision, record.summary.revision)) break :blk .{};
        claim = live.claim;
        break :blk try @import("access.zig").actions(init, live.actions);
    } else .{};
    const replacements: ?[]const Str = if (options.revision != null or record.summary.type == .task) null else blk: {
        const history = index.replacementHistory(project) catch |err| {
            diagnostic(.yellow, "Could not check for replacements ({t}).", .{err});
            break :blk null;
        };
        record.summary = history.annotate(record.summary);
        break :blk history.forId(record.summary.id);
    };
    if (view == .full) {
        if (out.json) {
            var timeline = Record.Timeline.fromRecord(record);
            if (options.revision == null or record.summary.type != .fact) timeline.assessments = try lorebin.storage.assessments(project, record, &.{});
            return out.result(.{
                .record = record.summary,
                .memory = try record.memory(arena),
                .claim = claim,
                .available_actions = actions.available_actions,
                .blocked_actions = actions.blocked_actions,
                .timeline = timeline,
                .subject = record.subject,
                .conditions = record.conditions,
                .content = record.content,
                .links = record.links,
                .text = record.text,
                .workflow = record.workflow,
                .superseded_by = replacements,
                .checks = try verification_history.checks(arena, record),
            });
        }
        for (replacements orelse &.{}) |id| diagnostic(.yellow, "Superseded by {s}.", .{id});
        if (record.summary.conflicts_with) |id| diagnostic(.yellow, "Conflicts with {s}. Run 'lorebin doctor'.", .{id});
        return out.term.writer.print("{s}  revision {s}\n{s}", .{ record.summary.id, record.summary.revision, record.text });
    }
    if (record.summary.type != .task) {
        if (!out.json) return Show.init(arena, out, view == .brief).render(record, .{ .replacements = replacements orelse &.{} });
        if (view == .brief) record.content = record.content.preview(480);
        var summary: Str = "";
        for (record.sections) |section| {
            if (try verification_history.Check.fromSection(arena, section) != null) continue;
            const heading = section.baseHeading();
            if (record.summary.type == .rule and (std.ascii.eqlIgnoreCase(heading, "Recheck") or std.ascii.eqlIgnoreCase(heading, "Rationale"))) continue;
            var paragraphs = section.paragraphs();
            const text = paragraphs.next() orelse continue;
            if (summary.len == 0) summary = text;
            if (std.ascii.eqlIgnoreCase(heading, "Rule") or std.ascii.eqlIgnoreCase(heading, "Findings")) summary = text;
        }
        if (view == .brief) {
            summary = try excerpt(arena, summary, 480, .start);
            return out.result(.{ .record = briefRecord(record.summary), .subject = record.subject, .conditions = record.conditions, .content = record.content, .summary = summary, .superseded_by = replacements });
        }
        return out.result(.{ .record = record.summary, .subject = record.subject, .conditions = record.conditions, .content = record.content, .summary = summary, .tags = record.tags, .files = record.files, .links = record.links, .superseded_by = replacements });
    }
    const live_work = if (options.revision == null) try workContext(project, record, init.environ_map) else null;
    if (!out.json and view != .inspect) {
        const owner = if (options.revision == null and record.taskHasStatus("OPEN"))
            Session.workOwner(init, project, record.summary.id) catch |err| blk: {
                diagnostic(.yellow, "Could not check the current claim ({t}).", .{err});
                break :blk null;
            }
        else
            null;
        const details: Show.Context = if (live_work) |context| .{
            .owner = owner,
            .unresolved = context.unresolved,
            .changed = context.changed,
        } else .{};
        return Show.init(arena, out, view == .brief).render(record, details);
    }
    const commands = if (local and view == .inspect and out.json)
        try HandoffCommands.prepare(project, record.summary, actions, claim)
    else
        HandoffCommands{};
    try printWorkSummary(arena, record, live_work, view, out, actions, claim, commands);
}

const WorkContext = struct {
    unresolved: []const Str,
    changed: []const verification_history.Change,
};

fn workContext(project: Project, record: Record, env: *const std.process.Environ.Map) !WorkContext {
    const arena = project.arena;
    var unresolved: std.ArrayList(Str) = .empty;
    for (record.links) |link| {
        if (link.kind != .REQUIRES) continue;
        if (project.read(link.target)) |dependency| {
            if (dependency.taskCompleted()) continue;
        } else |err| switch (err) {
            error.FileNotFound, error.NotDir, error.SymLinkLoop, error.IsDir, error.MissingRecord => {},
            else => return err,
        }
        for (unresolved.items) |seen| {
            if (mem.eql(u8, seen, link.target)) break;
        } else try unresolved.append(arena, link.target);
    }
    return .{ .unresolved = unresolved.items, .changed = try changedInputs(project, record, env) };
}

fn changedInputs(project: Project, record: Record, env: *const std.process.Environ.Map) ![]const verification_history.Change {
    if (record.verified == null) return &.{};
    const base = try evidence.Baseline.fromRecord(project.arena, record);
    if (base.check == null) return verification_history.changes(project, record, env);
    const report = try evidence.inspect(project, env, base, .{});
    var changed: std.ArrayList(verification_history.Change) = .empty;
    for (report.changed) |condition| {
        if (condition.kind != .input) continue;
        try changed.append(project.arena, .{
            .path = condition.name,
            .source = if (condition.approximate) .mtime else if (base.check.?.observed.fileAt(condition.name) != null) .content else .git,
            .approximate = condition.approximate,
            .commits = null,
            .latest = null,
        });
    }
    return changed.items;
}

const BriefRecord = struct {
    id: Str,
    title: Str,
    type: Record.Kind,
    state: Record.State,
    status: ?Str,
    disposition: ?Record.Standing.Disposition,
    conflicts_with: ?Str,

    pub fn jsonStringify(s: BriefRecord, writer: *std.json.Stringify) !void {
        try Record.writeSummary(s, writer);
    }
};

fn briefRecord(s: Record.Summary) BriefRecord {
    return .{ .id = s.id, .title = s.title, .type = s.type, .state = s.state, .status = s.status, .disposition = s.disposition, .conflicts_with = s.conflicts_with };
}

const excerpt = memory.excerpt;

test "brief excerpts prefer whole words and keep UTF-8 intact" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("First ...", try excerpt(a, "First middle last", 8, .start));
    try std.testing.expectEqualStrings("... last", try excerpt(a, "First middle last", 7, .end));
    try std.testing.expectEqualStrings("日本 ...", try excerpt(a, "日本語版", 7, .start));
    try std.testing.expectEqualStrings("... 語版", try excerpt(a, "日本語版", 8, .end));
}

const HandoffCommands = struct {
    claim: ?[6]Str = null,
    report: ?[10]Str = null,
    finish: ?[8]Str = null,

    fn prepare(project: Project, task: Record.Summary, actions: lorebin.Eligibility.Actions, claim: ?lorebin.Claim) !HandoffCommands {
        var result: HandoffCommands = .{};
        for (actions.available_actions) |action| {
            switch (action) {
                .claim => result.claim = .{ "lorebin", "claim", task.id, "--request-id", try key(project, "claim"), "--json" },
                .report, .finish => {
                    const active = claim orelse return error.InvalidResponse;
                    if (!eq(active.task, task.id) or !eq(active.status, "active")) return error.InvalidResponse;
                    const request = try key(project, @tagName(action));
                    if (action == .report) {
                        result.report = .{ "lorebin", "report", active.id, "--check", "passed|failed", "--revision", task.revision, "--request-id", request, "--json" };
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

fn printWorkSummary(arena: mem.Allocator, record: Record, current: ?WorkContext, view: ItemView, out: Output, actions: lorebin.Eligibility.Actions, claim: ?lorebin.Claim, commands: HandoffCommands) !void {
    const unresolved = if (current) |context| context.unresolved else null;
    const changed = if (current) |context| context.changed else null;
    const work = record.taskSummary();
    const flow = record.workflow.?;
    if (view == .brief) {
        return out.result(.{
            .record = briefRecord(record.summary),
            .workflow = flow,
            .claim = claim,
            .available_actions = actions.available_actions,
            .blocked_actions = actions.blocked_actions,
            .objective = if (work.objective) |text| try excerpt(arena, text, 240, .start) else null,
            .progress = if (work.progress) |text| try excerpt(arena, text, 480, .end) else null,
            .verification = if (work.verification) |text| try excerpt(arena, text, 320, .end) else null,
            .verified = record.verified,
            .changed_files = changed,
            .unresolved = unresolved,
            .next_step = work.next,
        });
    }
    const handoff = view == .inspect;
    var progress = work.progress;
    if (handoff and work.attempts != null and progress != null and mem.eql(u8, work.attempts.?, progress.?)) progress = null;
    if (out.json) {
        const format: enum { summary, changed, handoff } = if (handoff) .handoff else if (changed != null and changed.?.len > 0) .changed else .summary;
        switch (format) {
            inline else => |mode| return out.result(.{
                .record = record.summary,
                .subject = record.subject,
                .conditions = record.conditions,
                .content = record.content,
                .files = record.files,
                .tags = if (mode == .handoff) {} else record.tags,
                .links = record.links,
                .workflow = flow,
                .claim = claim,
                .available_actions = actions.available_actions,
                .blocked_actions = actions.blocked_actions,
                .commands = if (mode == .handoff) commands else {},
                .objective = work.objective orelse record.summary.title,
                .attempts = if (mode == .handoff) work.attempts else {},
                .progress = progress,
                .verification = work.verification,
                .verified = record.verified,
                .changed_files = if (mode == .summary) {} else changed,
                .unresolved = unresolved,
                .next_step = work.next,
            }),
        }
    }
    var list = out.list();
    try list.details(arena, record.summary, record);
    if (flow.review != .none) {
        try list.field("Review", @tagName(flow.review));
        try list.field("Stage", @tagName(flow.phase()));
        if (flow.implementationCheck()) |check| try list.field("Check", check);
    }
    if (flow.commit()) |commit| try list.field("Commit", commit);
    if (record.files.len != 0) try list.field("Files", try mem.join(arena, ", ", record.files));
    if (work.objective) |text| {
        if (!mem.eql(u8, text, record.summary.title)) try list.field("Objective", text);
    }
    if (work.attempts) |text| try list.field("Attempts", text);
    if (progress) |text| try list.field("Progress", text);
    if (work.verification) |text| try list.field("Verification", text);
    if (record.verified) |date| try list.field("Verified", date);
    for (changed orelse &.{}) |change| {
        try list.warningField("Since check", try change.describe(arena), null);
    }
    if (unresolved) |ids| {
        if (ids.len != 0) try list.warningField("Unresolved", try mem.join(arena, ", ", ids), terminal.id_color);
    }
    if (work.next) |text| try list.field("Next step", text);
}

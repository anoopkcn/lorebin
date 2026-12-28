const lorebin = @import("lorebin");
const std = @import("std");
const mem = std.mem;
const Io = std.Io;
const Output = @import("Output.zig");
const terminal = Output.terminal;
const diagnostic = Output.diagnostic;
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const Record = lorebin.Record;
const Suggestion = lorebin.storage.Suggestion;
const Catalog = lorebin.storage.Catalog;
const evidence = lorebin.storage.evidence;
const spelling = lorebin.search.spelling;
const model = Record.model;
const Str = []const u8;
const Session = @import("Session.zig");
const arguments = @import("arguments.zig");
const checkout = arguments.checkout;
const commands = arguments.commands;
const record_input = arguments.input;
const listing = @import("listing.zig");
const work = @import("work.zig");
const invalid = arguments.invalid;
const Args = arguments.Args;
const Input = record_input.Input;
const Item = Session.Item;
const eq = arguments.eq;

fn inferLink(project: Project, from: Record.Kind, to: Str) !Record.Link {
    const ref = try Record.Link.fromReference(.SOURCE, to, 0);
    const target = try project.read(try project.resolve(ref.target));
    const relation = Record.Relation.suggest(from, target.summary.type);
    if (ref.properties.revision) |pin| {
        if (relation != .SUPPORTS) return invalid("For a pinned citation, use --based-on TARGET@HASH.", .{});
        if (!eq(target.statement.bytes, pin)) return error.StaleRevision;
    }
    return .{ .kind = relation.field(), .target = target.summary.id, .line = 0, .properties = ref.properties };
}

fn newLink(refs: *Registry.References, from: Record.Kind, field: ?Record.LinkField, to: Str, flags: Record.LinkProperties) !Record.Link {
    var link = if (field) |key| try resolveLink(refs, key, to) else try inferLink(refs.local, from, to);
    if (!flags.hasFlags()) return link;
    const relation = link.kind.typed() orelse return invalid("Use relation properties with a typed link.", .{});
    link.properties.setFlags(flags, true);
    if (relation.propertyIssue(link.properties)) |reason| return invalid("{s}.", .{reason});
    return link;
}

fn resolveLink(refs: *Registry.References, kind: Record.LinkField, value: Str) !Record.Link {
    const project = refs.local;
    var link = try Record.Link.fromReference(kind, value, 0);
    link.target = if (kind == .SOURCE) try refs.resolveTarget(link.target) else try project.resolve(link.target);
    if (link.properties.revision != null) {
        const rec = try readTarget(refs, link.target);
        if (!link.matchesVersion(rec.summary.revision, rec.statement.bytes)) return error.StaleRevision;
    }
    return link;
}

fn readTarget(refs: *Registry.References, target: Str) !Record {
    const qualified = Project.qualified(target);
    const foreign = qualified != null and !eq(qualified.?.project, refs.local.id);
    const project = if (foreign) try refs.external(qualified.?.project) else refs.local;
    defer if (foreign) project.close();
    return project.read(if (qualified) |t| t.id else target);
}

fn describeLink(refs: *Registry.References, kind: Record.Kind, title: Str, link: Record.Link, note: Str) !void {
    const arena = refs.local.arena;
    const verb: Str = switch (link.kind) {
        .SOURCE, .ORIGIN => "cites",
        .@"BASED-ON" => "is based on",
        .@"DERIVED-FROM" => "is derived from",
        else => link.kind.verb(),
    };
    const target = if (readTarget(refs, link.target)) |rec|
        try arena.print("{t} \"{s}\"", .{ rec.summary.type, rec.summary.title })
    else |_|
        link.target;
    var properties = link.properties;
    properties.revision = null;
    const source = @tagName(kind);
    diagnostic(.dim, "{c}{s} \"{s}\" {s} {s}{s}", .{ std.ascii.toUpper(source[0]), source[1..], title, verb, try properties.describe(arena, target), note });
}

fn describeLinks(refs: *Registry.References, out: Output, kind: Record.Kind, title: Str, links: []const Record.Link) !void {
    if (out.json or out.quiet) return;
    for (links) |link| try describeLink(refs, kind, title, link, "");
}

const LinkRequest = struct {
    target: Str,
    remove: bool = false,
    field: ?Record.LinkField = null,
    flags: Record.LinkProperties = .{},
};

const LinkChange = struct {
    operation: enum { link, update, unlink },
    link: Record.Link,
    changed: bool = true,

    fn note(change: LinkChange, dry_run: bool) Str {
        if (!change.changed) return " (already linked)";
        return switch (change.operation) {
            .link => if (dry_run) " (would add)" else "",
            .update => if (dry_run) " (would update)" else " (updated)",
            .unlink => if (dry_run) " (would remove)" else " (removed)",
        };
    }

    pub fn jsonStringify(change: LinkChange, writer: *std.json.Stringify) !void {
        try writer.write(.{
            .operation = change.operation,
            .relation = change.link.kind.verb(),
            .target = change.link.target,
            .properties = change.link.properties,
            .changed = change.changed,
        });
    }
};

fn linkRequests(arena: mem.Allocator, args: *Args) ![]const LinkRequest {
    var requests: std.ArrayList(LinkRequest) = .empty;
    const relation = if (try args.once("--relation")) |name| try arguments.parseLinkField(try arguments.singleLine(name)) else null;
    if (relation != null and args.flagIndex("--unlink") == null) return invalid("Use --relation VERB with --unlink TARGET to choose a link.", .{});
    while (try args.option("--unlink")) |to| try requests.append(arena, .{ .target = to, .remove = true, .field = relation });
    inline for (Record.LinkProperties.flag_names) |key| {
        var flags: Record.LinkProperties = .{};
        @field(flags, key) = true;
        while (try args.option("--remove-" ++ key)) |to| try requests.append(arena, .{ .target = to, .remove = true, .flags = flags });
        while (try args.option("--" ++ key)) |to| try requests.append(arena, .{ .target = to, .flags = flags });
    }
    while (try args.option("--link")) |to| try requests.append(arena, .{ .target = to });
    for (link_options) |option| {
        const flag, const field = option;
        while (try args.option(flag)) |to| try requests.append(arena, .{ .target = to, .field = field });
    }
    return requests.items;
}

fn findLink(refs: *Registry.References, id: Str, links: []const Record.Link, request: LinkRequest) !usize {
    const to = try arguments.singleLine(request.target);
    const ref = try Record.Link.fromReference(request.field orelse .SOURCE, to, 0);
    const target = if (Project.isId(ref.target) or Project.qualified(ref.target) != null) ref.target else try refs.resolveTarget(ref.target);
    var found: ?usize = null;
    for (links, 0..) |link, i| {
        if (link.kind == .ORIGIN or !eq(link.target, target) or !link.properties.includesFlags(request.flags)) continue;
        if (request.field) |only| if (link.kind != only) continue;
        if (ref.properties.revision) |rev| if (!eq(link.properties.revision orelse "", rev)) continue;
        if (found) |index| {
            const other = links[index];
            if (other.kind != link.kind)
                return invalid("Both '{s}' and '{s}' link these memories. Add --relation VERB to choose one.", .{ other.kind.verb(), link.kind.verb() });
            if (!eq(link.properties.revision orelse "", other.properties.revision orelse ""))
                return invalid("Several revisions are linked. Use '--unlink TARGET@HASH --relation {s}'.", .{link.kind.verb()});
        }
        found = i;
    }
    return found orelse invalid("No matching link from {s} to {s}. Check the direction with 'show {s} --full'.", .{ id, to, id });
}

fn hasLink(arena: mem.Allocator, links: []const Record.Link, link: Record.Link) !bool {
    const reference = try link.reference(arena);
    for (links) |other| if (other.kind == link.kind and eq(try other.reference(arena), reference)) return true;
    return false;
}

fn linkEdits(refs: *Registry.References, original: Record, requests: []const LinkRequest, edits: *std.ArrayList(Record.Edit)) ![]const LinkChange {
    const arena = refs.local.arena;
    const id = original.summary.id;
    var changes: std.ArrayList(LinkChange) = .empty;
    var links: std.ArrayList(Record.Link) = .empty;
    try links.appendSlice(arena, original.links);
    for (requests) |request| {
        if (!request.remove) continue;
        const i = try findLink(refs, id, links.items, request);
        if (request.flags.hasFlags()) {
            links.items[i].properties.setFlags(request.flags, false);
            try changes.append(arena, .{ .operation = .update, .link = links.items[i] });
        } else try changes.append(arena, .{ .operation = .unlink, .link = links.orderedRemove(i) });
    }
    var added: std.ArrayList(Record.Link) = .empty;
    for (requests) |request| {
        if (request.remove) continue;
        const link = try newLink(refs, original.summary.type, request.field, try arguments.singleLine(request.target), request.flags);
        if (eq(id, link.target)) return invalid("Choose two different memories.", .{});
        try appendLink(arena, &added, link);
    }
    for (added.items) |*link| {
        var i: usize = 0;
        while (i < links.items.len) {
            if (link.sameEdge(links.items[i])) link.properties.setFlags(links.orderedRemove(i).properties, true) else i += 1;
        }
        try changes.append(arena, .{ .operation = .link, .link = link.*, .changed = !try hasLink(arena, original.links, link.*) });
    }
    try links.appendSlice(arena, added.items);
    for (original.links) |link| if (!try hasLink(arena, links.items, link)) try edits.append(arena, try link.edit(arena, .remove));
    for (links.items) |link| if (!try hasLink(arena, original.links, link)) try edits.append(arena, try link.edit(arena, .add));
    return changes.items;
}

pub fn recordVerification(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    const revision = try args.once("--revision");
    const observed = try record_input.captureNow(init, args, project);
    const id = try project.resolve(try args.one());
    const old = try project.read(id);
    if (revision) |rev| if (!eq(rev, old.summary.revision)) return error.StaleRevision;
    const capture = try observed.withFiles(project, old.files);
    const updated = try project.revised(old, &.{
        .{ .field = .{ .key = "VERIFIED", .value = capture.date.? } },
        .{ .new_section = capture.conditions.? },
    });
    const client = try Session.from(init, project, args.*);
    defer client.close();
    return client.publish(out, .{ .update = .{ .id = id, .revision = old.recordRevision(), .text = updated.text, .verified = capture.date } }, false);
}

const link_options = blk: {
    @setEvalBranchQuota(5000);
    var options: [commands.creation_links.len]struct { Str, Record.LinkField } = undefined;
    for (commands.creation_links, &options) |kind, *opt| opt.* = .{ "--" ++ kind.name(.option), kind };
    break :blk options;
};

fn checkDuplicates(project: Project, registry: ?Registry, title: Str, kind: Record.Kind, files: []const Str, out: Output) !void {
    const matches = try lorebin.search.similar.duplicates(project, registry, title, kind, files);
    if (matches.len == 0) return;
    if (out.json) {
        try out.result(.{ .duplicates = matches });
    } else {
        diagnostic(.yellow, "Possible duplicates. Nothing saved. Review with 'show ID' or omit --unique for distinct work.", .{});
        for (matches) |hit| terminal.diagnosticCandidate(hit.id, hit.title);
    }
    return error.PossibleDuplicate;
}

fn appendLink(arena: mem.Allocator, links: *std.ArrayList(Record.Link), link: Record.Link) !void {
    for (links.items) |*old| {
        if (!old.sameEdge(link)) continue;
        old.properties.setFlags(link.properties, true);
        return;
    }
    try links.append(arena, link);
}

fn printClaimed(out: Output, reply: lorebin.Reply) !void {
    const saved = reply.record orelse return error.InvalidResponse;
    if (!out.json) return out.saved(saved);
    const held = reply.claim orelse return error.InvalidResponse;
    return out.writeJson(.{
        .version = Output.json_version,
        .result = saved,
        .task_at_save = .{
            .id = held.task,
            .status = "OPEN",
            .revision = held.revision,
            .claim_id = held.id,
            .context = [_]Str{ "lorebin", "context", held.task, "--json" },
        },
    });
}

fn replay(client: Session, out: Output) !bool {
    const command = client.previous() orelse return false;
    const reply = try client.mutate(command);
    if (command == .create and command.create.claim != null) {
        try printClaimed(out, reply);
    } else try out.saved(reply.record orelse return error.InvalidResponse);
    return true;
}

pub fn createEntry(init: std.process.Init, args: *Args, project: Project, out: Output) !void {
    const request = if (args.retry == .prepared) try Session.from(init, project, args.*) else null;
    defer if (request) |client| client.close();
    if (request) |client| if (try replay(client, out)) return;
    const arena = project.arena;
    const target = try args.once("--to");
    const inbox = args.remove("--inbox") != null;
    if (inbox and target != null) return invalid("Choose --inbox for a local suggestion or --to PROJECT to send it elsewhere.", .{});
    const queued = inbox or target != null;
    const private = !queued and args.remove("--draft") != null;
    const producer = try args.once("--producer");
    const run_id = try args.once("--run");
    const event = try args.once("--event");
    if ((producer == null) != (run_id == null) or event != null and producer == null) return error.InvalidInput;
    const claim = try args.once("--claim");
    const revision = try args.once("--revision");
    if (claim == null and revision != null) return invalid("Use --revision with --claim to require a task revision.", .{});
    if (claim != null and (queued or private)) return invalid("Use --claim when saving directly. For a suggestion or draft, cite the task with --source.", .{});
    if (claim != null and producer != null) return invalid("Omit --producer, --run and --event with --claim. The claim identifies the run.", .{});
    const passed: ?bool = if (args.flagIndex("--check") == null) null else if (args.hasValue("--check", "passed")) true else if (args.hasValue("--check", "failed")) false else return invalid("Use --check passed or --check failed with --claim. To stop on a likely duplicate, use --unique.", .{});
    _ = try args.once("--check");
    if (passed != null and claim == null) return invalid("Use --claim CLAIM with --check to say which work you checked.", .{});
    const unique = target == null and args.remove("--unique") != null;
    var files: std.ArrayList(Str) = .empty;
    const measurement = claim != null or producer != null or args.flagIndex("--metric") != null or args.flagIndex("--command") != null;
    const kind = try args.recordType() orelse if (measurement) Record.Kind.note else Record.Kind.task;
    if (passed != null and kind != .note) return invalid("Record a check result as a note.", .{});
    const required = kind == .task and args.remove("--require-check") != null;
    const review_mode = if (kind == .task) try args.once("--review") else null;
    if (review_mode) |mode| {
        if ((std.meta.stringToEnum(lorebin.Workflow.Review, mode) orelse .none) == .none)
            return invalid("Use --review human, independent or both.", .{});
    }
    const input = try Input.withEditor(args);
    var refs: Registry.References = .{
        .init = init,
        .local = project,
        .registry = if (queued) null else Registry.openLocal(init, project),
    };
    defer if (refs.registry) |r| r.close();
    var properties = Io.Writer.Allocating.init(arena);
    if (required) try properties.writer.writeAll("- CHECK: required\n");
    if (review_mode) |mode| try properties.writer.print("- REVIEW: {s}\n", .{mode});
    if (producer) |author| {
        try properties.writer.print("- PRODUCER: {s}\n- RUN: {s}\n", .{ try record_input.checkedItem(author), try record_input.checkedItem(run_id.?) });
        if (event) |sample| try properties.writer.print("- EVENT: {s}\n", .{try record_input.checkedItem(sample)});
    }
    if (!queued) if (try args.option("--slug")) |slug| {
        try properties.writer.print("- SLUG: {s}\n", .{try record_input.checkedItem(slug)});
    };
    var links: std.ArrayList(Record.Link) = .empty;
    if (target == null) {
        while (try args.option("--link")) |to| {
            try appendLink(arena, &links, try newLink(&refs, kind, null, to, .{}));
        }
        for (link_options) |option| {
            const flag, const field = option;
            if (queued and field == .SOURCE) continue;
            if (field == .REQUIRES and kind != .task and args.flagIndex(flag) != null)
                return invalid("The {s} flag expects task -> task.", .{flag});
            while (try args.option(flag)) |value| {
                try appendLink(arena, &links, try newLink(&refs, kind, field, value, .{}));
            }
        }
        inline for (Record.LinkProperties.flag_names) |key| {
            var flags: Record.LinkProperties = .{};
            @field(flags, key) = true;
            while (try args.option("--" ++ key)) |value| {
                try appendLink(arena, &links, try newLink(&refs, kind, null, value, flags));
            }
        }
        inline for (.{ "--tag", "--file" }, .{ "TAGS", "FILES" }) |flag, key| {
            var first = true;
            while (try args.option(flag)) |value| {
                if (first) try properties.writer.writeAll("- " ++ key ++ ": ") else try properties.writer.writeAll(", ");
                var resolved = try record_input.checkedItem(value);
                if (comptime eq(flag, "--file")) {
                    resolved = evidence.relativePath(try arguments.recordPath(arena, resolved)) orelse return error.InvalidInput;
                    if (unique) try files.append(arena, resolved);
                }
                try properties.writer.writeAll(resolved);
                first = false;
            }
            if (!first) try properties.writer.writeByte('\n');
        }
        for (links.items) |link| try properties.writer.print("- {t}: {s}\n", .{ link.kind, try link.reference(arena) });
    }

    try record_input.writeAttributes(args, arena, &properties.writer, kind);
    if (!queued) if (try args.option("--origin")) |value| {
        const origin = if (Project.qualified(value) != null) value else try refs.resolveTarget(value);
        try properties.writer.print("- ORIGIN: {s}\n", .{origin});
    };
    const capture: evidence.Capture = if (queued) .{} else try record_input.captureVerification(init, args, project);
    if (capture.date) |date| try properties.writer.print("- VERIFIED: {s}\n", .{date});
    const scope = try args.once("--scope");
    const recheck = try args.once("--recheck");
    const rationale = try args.once("--rationale");
    const support = try args.once("--evidence");
    const next = try args.once("--next");
    const source_ref = if (queued) try args.once("--source") else null;
    const resubmit = queued and args.remove("--resubmit") != null;
    if (target) |name| {
        if (!Project.isProjectRef(name) or source_ref == null or input == null)
            return invalid("Use 'add TITLE --to PROJECT' with one --source and a message.", .{});
    }
    const title = try args.one();
    if (args.flag_end > 0 and arguments.isDraftRef(title)) return invalid("'{s}' looks like a draft ID. Publish a draft with 'add DRAFT' and no option except --inbox. To use it as a title, put -- before it.", .{title});
    const here = project.id;
    const recipient = if (target) |name| blk: {
        if (Project.isProjectId(name)) break :blk name;
        refs.registry = try checkout.registry(init, project, true);
        break :blk try refs.registry.?.projectId(name);
    } else here;
    if (target != null and eq(here, recipient)) return error.InvalidInput;
    const citation = if (source_ref) |value| blk: {
        if (target != null or (try Project.splitReference(value)).project == null) break :blk try project.resolve(value);
        refs.registry = try checkout.registry(init, project, true);
        break :blk try refs.resolveTarget(value);
    } else null;
    if (unique) {
        if (queued and refs.registry == null) refs.registry = try checkout.registry(init, project, true);
        try checkDuplicates(project, refs.registry, title, kind, files.items, out);
    }
    const header = try Record.render(arena, init.io, title, kind, properties.written());
    var body = if (input) |src| try src.read(init, project) else "";
    var text = if (body.len == 0) header else try arena.print("{s}\n{s}\n", .{ header, mem.trimEnd(u8, body, "\r\n") });
    for ([_]struct { Str, ?Str }{
        .{ "Applicability", scope },
        .{ "Evidence", support },
        .{ "Rationale", rationale },
        .{ "Recheck", recheck },
        .{ "Next step", next },
    }) |entry| {
        const value = entry[1] orelse continue;
        const draft = try Record.parse(arena, "", text, "");
        text = try draft.edited(arena, .{ .new_section = .{ .section = entry[0], .text = value } });
        body = mem.trim(u8, text[header.len..], "\r\n");
    }
    if (capture.conditions != null) {
        const draft = try Record.parse(arena, "", text, "");
        const checked = try capture.withFiles(project, draft.files);
        text = try draft.edited(arena, .{ .new_section = checked.conditions.? });
    }
    if (target == null) spelling.checkNames(project, null, try Record.parse(arena, "", text, "")) catch {};
    const client = request orelse try Session.from(init, project, args.*);
    defer if (request == null) client.close();
    if (claim) |id| {
        const reply = try client.mutate(.{ .create = .{ .text = text, .claim = .{ .id = id, .revision = lorebin.commands.revision(revision), .passed = passed } } });
        try describeLinks(&refs, out, kind, title, links.items);
        return printClaimed(out, reply);
    }
    if (!queued) {
        try client.publish(out, .{ .create = text }, private);
        return describeLinks(&refs, out, kind, title, links.items);
    }
    if (target == null and try client.shared()) {
        if (citation) |source_id| {
            const position = header.len;
            text = try arena.print("{s}- SOURCE: {s}\n{s}", .{ text[0..position], source_id, text[position..] });
        }
        const id = (try client.mutate(.{ .suggest = .{ .text = text } })).id.?;
        try describeLinks(&refs, out, kind, title, links.items);
        if (out.json) return out.result(.{ .id = id, .status = "pending", .type = kind, .title = title });
        if (!out.tty or out.quiet) return out.printId(id);
        var list = out.list();
        list.layout = .compact;
        return list.header(id, try arena.print("pending {t}", .{kind}), .yellow, title, null);
    }

    if (refs.registry == null) refs.registry = try checkout.registry(init, project, true);
    const result = try Suggestion.send(refs.registry.?, project, .{
        .id = try Project.newSuggestionId(arena, init.io),
        .state = .{ .sender = here, .recipient = recipient },
        .source = citation,
        .type = kind,
        .title = title,
        .properties = properties.written(),
        .body = body,
    }, resubmit);
    try describeLinks(&refs, out, kind, title, links.items);
    if (out.json) return out.result(result.view(here));
    if (target == null) {
        if (!out.tty or out.quiet) return out.printId(result.id);
        var list = out.list();
        list.layout = .compact;
        const items = [_]Suggestion.View{result.view(here)};
        list.abbreviate(project, refs.registry, &items);
        return list.suggestion(result, .inbox, .brief, try result.senderLabel(project));
    }
    if (result.state.status != .pending) {
        var list = out.list();
        return list.suggestionDetails(project, result, try result.asRecord(project), .full);
    }
    return out.printId(result.id);
}

pub fn runRemove(args: *Args, refs: *Registry.References, out: Output) !void {
    const dry_run = args.remove("--dry-run") != null;
    const revision = try args.once("--revision");
    const ref = try args.one();
    if (Project.isProjectId(ref) or Project.isSuggestionId(ref) or mem.findScalar(u8, ref, '/') != null) return error.RecordOnly;
    const client = try Session.from(refs.init, refs.local, args.*);
    defer client.close();
    if (arguments.isDraftRef(ref)) {
        if (Project.isId(ref[2..])) return invalid("Use 'show {s}' to read this draft or 'remove {s}' with no other options to discard it.", .{ ref, ref });
        if (try client.sessionItemId(ref, true)) |id| return invalid("Use the full ID to discard this draft: lorebin remove {s}", .{id});
    }
    const command = client.previous() orelse blk: {
        const item = try Session.resolveItem(refs.local, refs.registry, .{ .ref = ref });
        if (item != .record) return error.RecordOnly;
        const expected = lorebin.commands.revision(revision) orelse (try refs.local.read(item.record)).recordRevision();
        break :blk lorebin.Command{ .remove = .{ .ref = ref, .id = item.record, .revision = expected, .dry_run = dry_run } };
    };
    const result = try client.mutate(command);
    const report = result.removal orelse return error.InvalidResponse;
    if (out.json) {
        try out.result(report);
    } else if (report.blocked()) {
        const current = if (report.replaces.len != 0) try refs.local.readIfPresent(report.id) else null;
        for (report.replaces) |id| {
            diagnostic(.red, "Cannot remove {s} because it replaced {s}, which could become current again.", .{ report.id, id });
            if (current == null) continue;
            if (current.?.summary.disposition == .withdrawn) {
                diagnostic(.yellow, "It is already withdrawn. Keep it so that {s} stays replaced.", .{id});
            } else diagnostic(.yellow, "To retire it, run 'lorebin timeline {s} --withdraw'. To restore {s}, run 'lorebin edit {s} --unlink {s}' and then remove it.", .{ report.id, id, report.id, id });
        }
        if (report.references.len != 0) diagnostic(.red, "Cannot remove {s}. Resolve the following references first.", .{report.id});
        for (report.references) |hit| diagnostic(.yellow, "{s}:{d}", .{ hit.path, hit.line });
    } else if (dry_run) {
        var list = out.list();
        try list.header(report.id, "would remove", .yellow, report.title, null);
        try list.idField("Revision", report.revision);
        for (report.attachments) |name| try list.warningField("Attachment", name, null);
    } else {
        for (report.attachments) |name| diagnostic(.yellow, "Deleted attachment: {s}", .{name});
        try out.printId(report.id);
    }
    if (report.blocked()) return error.RemovalBlocked;
}

fn labelEdits(arena: mem.Allocator, args: *Args, edits: *std.ArrayList(Record.Edit)) !void {
    if (args.remove("--remove-slug") != null) {
        try edits.append(arena, .{ .field = .{ .key = "SLUG", .value = null } });
    } else if (try args.option("--slug")) |slug| {
        if (!Record.validSlug(slug)) return error.InvalidSlug;
        try edits.append(arena, .{ .field = .{ .key = "SLUG", .value = slug } });
    }
    inline for (.{ .add, .remove }) |action| {
        while (try args.option("--" ++ @tagName(action) ++ "-tag")) |raw| {
            const value = try record_input.checkedItem(raw);
            try edits.append(arena, .{ .field = .{ .key = "TAGS", .value = value, .action = action } });
        }
    }
}

fn editTarget(refs: *Registry.References, ref: Str) !Item {
    if (Project.isProjectId(ref)) return error.ProjectEdit;
    var target = try Project.splitReference(ref);
    if (target.project) |name| {
        if (!Project.isProjectId(name)) target.project = try (refs.registry orelse return error.ProjectUnavailable).projectId(name);
    }
    return Session.resolveItem(refs.local, refs.registry, target);
}

const saved_only = "Use link options and --dry-run with a saved record. Accept a suggestion or publish a draft first.";

pub fn runEdit(args: *Args, refs: *Registry.References, out: Output) !void {
    const p = refs.local;
    const arena = p.arena;
    var edits: std.ArrayList(Record.Edit) = .empty;
    try labelEdits(arena, args, &edits);
    const links = try linkRequests(arena, args);
    if (links.len != 0) args.retry = .none;
    if (args.retry == .prepared) {
        const client = try Session.from(refs.init, p, args.*);
        defer client.close();
        if (try replay(client, out)) return;
    }
    const dry_run = args.remove("--dry-run") != null;
    const title = try args.once("--title");
    const input = try Input.parse(args);
    if (args.values.items.len == 1) {
        const ref = try args.one();
        const draft = mem.startsWith(u8, ref, "d-");
        if (draft or mem.startsWith(u8, ref, "s-")) {
            const partial = Project.isIdPrefix(ref[2..]);
            if (partial or Project.isId(ref[2..])) {
                const client = try Session.from(refs.init, p, args.*);
                defer client.close();
                if (try client.sessionItemId(ref, partial)) |id| {
                    if (links.len != 0 or dry_run) return invalid(saved_only, .{});
                    if (!draft) return invalid("Suggestion editing is available only in standalone projects.", .{});
                    if (edits.items.len != 0) return error.InvalidInput;
                    return client.drafts(out, .edit, id, title, if (input) |body| try body.read(refs.init, p) else null, false);
                }
            }
        }
        switch (try editTarget(refs, ref)) {
            .record => |id| {
                if (input != null) return error.InvalidInput;
                if (title) |name| try edits.append(arena, .{ .title = name });
                return editRecord(args, refs, out, id, .{ .edits = edits.items, .links = links, .dry_run = dry_run });
            },
            .suggestion => |suggestion| return if (links.len != 0 or dry_run) invalid(saved_only, .{}) else runSuggestionEdit(refs.init, args, p, out, suggestion, title, input, edits.items),
        }
    }
    const revision = try args.once("--revision");
    if (title) |name| try edits.append(arena, .{ .title = name });
    if (args.flagIndex("--status") != null) return invalid("Use 'finish CLAIM' to close work or 'reopen ID' to reopen it.", .{});
    const private = args.remove("--draft") != null;
    if (private and dry_run) return invalid("Choose --draft to save privately or --dry-run to save nothing.", .{});
    const capture = try record_input.captureVerification(refs.init, args, p);
    inline for (.{ .add, .remove }) |action| {
        while (try args.option("--" ++ @tagName(action) ++ "-file")) |raw| {
            const path = try arguments.recordPath(arena, try record_input.checkedItem(raw));
            try edits.append(arena, .{ .field = .{ .key = "FILES", .value = path, .action = action } });
        }
    }
    inline for (record_input.attributes) |attribute| {
        const name, const key = attribute;
        const multiple = comptime eq(key, "CONTEXT");
        while (try args.option("--" ++ name)) |value| {
            const text = if (comptime eq(key, "DATA")) (try model.Data.parse(arena, value)).bytes else try record_input.attributeValue(value);
            try edits.append(arena, .{ .field = .{ .key = key, .value = text } });
        }
        if (multiple) {
            while (try args.option("--remove-" ++ name)) |value| {
                if (!model.validName(value)) return error.InvalidInput;
                try edits.append(arena, .{ .field = .{ .key = key, .value = value, .action = .remove } });
            }
        } else if (args.remove("--remove-" ++ name) != null) {
            try edits.append(arena, .{ .field = .{ .key = key, .value = null } });
        }
    }
    const append = try args.option("--append");
    const heading = append orelse try args.option("--replace");
    if ((heading != null) != (input != null)) return error.InvalidInput;
    while (try args.option("--clear")) |section| {
        if (std.ascii.eqlIgnoreCase(section, heading orelse "")) return error.InvalidInput;
        try edits.append(arena, .{ .replace = .{ .section = section, .text = null } });
    }
    const item = try editTarget(refs, try args.one());
    if (item == .suggestion) return invalid("Use 'lorebin edit --help' to see suggestion editing options.", .{});
    if (input) |body| {
        const text = try body.read(refs.init, p);
        try edits.append(arena, if (append) |section|
            .{ .append = .{ .section = section, .text = text } }
        else
            .{ .replace = .{ .section = heading.?, .text = text } });
    }
    const checked = if (capture.conditions == null) capture else blk: {
        const planned = try p.prepareUpdate(try p.read(item.record), edits.items);
        break :blk try capture.withFiles(p, planned.files);
    };
    try checked.appendEdits(arena, &edits);
    return editRecord(args, refs, out, item.record, .{ .revision = revision, .private = private, .edits = edits.items, .links = links, .dry_run = dry_run });
}

fn editRecord(args: *Args, refs: *Registry.References, out: Output, id: Str, options: struct {
    revision: ?Str = null,
    private: bool = false,
    dry_run: bool = false,
    edits: []const Record.Edit = &.{},
    links: []const LinkRequest = &.{},
}) !void {
    const p = refs.local;
    var edits: std.ArrayList(Record.Edit) = .empty;
    try edits.appendSlice(p.arena, options.edits);
    var expected = options.revision;
    if (edits.items.len == 0 and options.links.len == 0) {
        if (options.dry_run) return invalid("Name a change to preview with --dry-run.", .{});
        args.retry = .none;
        const initial = try p.read(id);
        if (expected) |base| if (!eq(base, initial.summary.revision)) return error.StaleRevision;
        expected = initial.summary.revision;
        try edits.append(p.arena, .{ .rewrite = try record_input.openEditor(refs.init, p, initial.text) });
    }
    const client = if (options.dry_run) null else try Session.from(refs.init, p, args.*);
    defer if (client) |c| c.close();
    if (client) |c| if (try replay(c, out)) return;
    const record = try p.read(id);
    if (expected) |base| if (!eq(base, record.summary.revision)) return error.StaleRevision;
    const links = try linkEdits(refs, record, options.links, &edits);
    const updated = try p.revised(record, edits.items);
    spelling.checkNames(p, record, updated) catch {};
    const changed = !eq(updated.summary.revision, record.summary.revision);
    var saved = record.summary;
    if (client) |c| {
        const update: lorebin.commands.Update = .{ .id = id, .revision = record.recordRevision(), .text = updated.text };
        if (options.links.len == 0 or options.private and changed) {
            try c.publish(out, .{ .update = update }, options.private);
            if (out.json or out.quiet) return;
            for (links) |change| try describeLink(refs, updated.summary.type, updated.summary.title, change.link, change.note(false));
            return;
        }
        if (changed) saved = (try c.mutate(.{ .update = update })).record orelse return error.InvalidResponse;
    } else {
        try p.validateLinks(updated);
        try lorebin.Workflow.validateWrite(record, updated);
    }
    if (out.json) return out.writeJson(.{ .version = Output.json_version, .result = saved, .links = links, .changed = changed, .dry_run = options.dry_run });
    if (out.quiet) return out.printId(id);
    if (options.dry_run and options.edits.len != 0) {
        var list = out.list();
        try list.header(id, if (changed) "would update" else "unchanged", .yellow, updated.summary.title, null);
    }
    for (links) |change| {
        const note = change.note(options.dry_run);
        try describeLink(refs, updated.summary.type, updated.summary.title, change.link, note);
        try out.term.writer.print("{s} {s} {s}{s}\n", .{ id, change.link.kind.verb(), try change.link.display(p.arena), note });
    }
}

fn runSuggestionEdit(init: std.process.Init, args: *Args, project: Project, out: Output, item: Suggestion, title: ?Str, input: ?Input, labels: []const Record.Edit) !void {
    args.retry = .none;
    const here = project.id;
    {
        const client = try Session.from(init, project, args.*);
        defer client.close();
        if (try client.shared()) return invalid("Suggestion editing is available only in standalone projects.", .{});
    }
    const registry = try checkout.registry(init, project, true);
    defer registry.close();
    var content: ?Suggestion.Content = null;
    if (title != null or input != null or labels.len == 0) {
        try item.checkEditable();
        if (title == null and input == null) {
            const initial = item.content();
            const text = try record_input.openEditor(init, project, try initial.markdown(project.arena));
            content = initial.fromEditor(text) catch return invalid("Start the suggestion with '# Title' on the first line.", .{});
        } else content = .{
            .title = title orelse item.title,
            .body = if (input) |body| try body.read(init, project) else item.body.?,
        };
    }
    const client = try Session.from(init, project, args.*);
    defer client.close();
    if (try client.shared() or !eq(here, try project.readProjectId("id") orelse "")) return error.GenerationChanged;
    const result = try item.edit(registry, project, content, labels);
    return if (out.json) out.result(result.view(here)) else out.printId(result.id);
}

fn isSuggestion(init: std.process.Init, project: Project, ref: Str) !bool {
    if (Project.isId(ref)) return false;
    if (Project.isSuggestionId(ref)) return true;
    if (mem.findScalar(u8, ref, '/') != null) return error.InvalidInput;
    const registry = Registry.openLocal(init, project);
    defer if (registry) |r| r.close();
    const item = Session.resolveItem(project, registry, .{ .ref = ref }) catch |err| {
        if (err == error.MissingItem) return mem.startsWith(u8, ref, "s-") and Project.isIdPrefix(ref[2..]);
        return err;
    };
    return item == .suggestion;
}

pub fn runHistory(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const ref = try args.one();
    if (!Project.isId(ref)) {
        const p = try checkout.openUnchecked(init, root, false);
        defer p.close();
        if (try isSuggestion(init, p, ref)) return runSuggestions(init, args, p, out, .history);
    }
    return work.runSession(init, args, root, out);
}

pub fn runSuggestions(init: std.process.Init, args: *Args, project: Project, out: Output, cmd: commands.Suggestion) !void {
    const here = project.id;
    if (cmd == .list) return listing.runList(init, args, project, out);
    const client = try Session.from(init, project, args.*);
    defer client.close();
    const shared = try client.shared();
    const responding = cmd == .review or cmd == .request or cmd == .reply;
    const reviewer = if (responding and !shared) try args.once("--reviewer") else null;
    const section = if (cmd == .request) "Changes" else if (responding) try args.once("--section") orelse "Evidence" else null;
    const input = if (responding) try Input.parse(args) orelse return error.InvalidInput else null;
    const expected = if (cmd == .accept) try args.recordType() else null;
    const into = if (cmd == .accept and !shared) try args.once("--into") else null;
    const preview_only = into != null and args.remove("--preview") != null;
    const revision = if (cmd == .accept or cmd == .request) try args.once("--revision") else null;
    if (revision) |rev| if (!Record.validRevision(rev)) return error.InvalidInput;
    if (into != null and preview_only == (revision != null)) return error.InvalidInput;
    const reason = if (cmd == .dismiss or cmd == .withdraw) try args.once("--message") else null;
    const ref = try args.one();
    if ((cmd == .accept or cmd == .request) and into == null) {
        if (revision != null or !try isSuggestion(init, project, ref)) {
            if (reviewer != null or expected != null) return error.InvalidInput;
            const guard = lorebin.commands.revision(revision);
            const result = try client.mutate(if (cmd == .accept)
                .{ .accept_work = .{ .id = ref, .revision = guard } }
            else
                .{ .request_changes = .{ .id = ref, .revision = guard, .message = try input.?.read(init, project) } });
            return out.saved(result.record.?);
        }
    }
    if (shared) {
        const result = if (cmd == .history)
            try client.query(.{ .events = .{ .id = ref } })
        else
            try client.mutate(switch (cmd) {
                .accept => .{ .accept = .{ .id = ref, .kind = expected } },
                .dismiss => .{ .dismiss = .{ .id = ref, .message = reason } },
                .withdraw => .{ .withdraw = .{ .id = ref, .message = reason } },
                inline .review, .request, .reply => |event| @unionInit(lorebin.Command, @tagName(event), .{
                    .id = ref,
                    .message = try input.?.read(init, project),
                    .section = section,
                }),
                else => return error.InvalidInput,
            });
        if (cmd == .history) {
            if (out.json) return out.result(.{ .id = result.id, .history = result.history, .status = result.suggestions[0].status, .record_id = result.suggestions[0].record });
            for (result.history) |event| try out.term.writer.print("{s}  {s}  {s}\n", .{ event.event, event.actor, event.message orelse "" });
            return;
        }
        if (result.record) |rec| return out.saved(rec);
        if (out.json) return out.result(.{ .id = result.id });
        return out.printId(result.id.?);
    }
    switch (cmd) {
        .history => {
            const r = try checkout.registry(init, project, false);
            defer r.close();
            const item, const entries = try Suggestion.withHistory(r, here, ref);
            if (out.json) return out.result(.{
                .id = item.id,
                .title = item.title,
                .type = item.type,
                .state = Record.State{ .suggested = item.state },
                .box = item.state.boxFor(here),
                .sender = item.state.sender,
                .sender_name = item.sender_name,
                .recipient = item.state.recipient,
                .source = item.source,
                .status = item.state.status,
                .record_id = item.state.record_id,
                .history = entries,
            });
            var list = out.list();
            try list.suggestionDetails(project, item, try item.asRecord(project), .history);
            return list.history(entries);
        },
        .review, .request, .reply => {
            const body = try input.?.read(init, project);
            const r = try checkout.registry(init, project, true);
            defer r.close();
            const event: Suggestion.Event = switch (cmd) {
                .review => .review,
                .request => .changes_requested,
                .reply => .follow_up,
                else => unreachable,
            };
            const result = try Suggestion.respond(r, project, ref, event, .{
                .section = section.?,
                .reviewer = reviewer,
                .text = body,
            });
            return if (out.json) out.result(result.view(here)) else out.printId(result.id);
        },
        .accept, .dismiss, .withdraw => {},
        .list, .process => unreachable,
    }
    const r = try checkout.registry(init, project, !preview_only);
    defer r.close();
    if (preview_only) {
        const item = try Suggestion.get(r, here, .inbox, ref);
        if (item.state.status != .pending) return error.NotPending;
        try item.checkType(expected);
        const record = try project.read(try project.resolve(into.?));
        const preview = try item.preview(r, project, record);
        if (out.json) return out.result(preview);
        var list = out.list();
        try list.record(preview.record);
        try list.field("Checkout", preview.root);
        if (preview.branch) |branch| try list.field("Branch", branch);
        if (preview.commit) |commit| try list.idField("Commit", commit);
        try list.idField("Revision", preview.revision);
        try out.term.writer.writeAll("\nSuggested addition to ");
        try terminal.line(out.term, .bold, "{s}", .{record.summary.path});
        return out.term.writer.writeAll(preview.text);
    }
    const box: Suggestion.Box = if (cmd == .withdraw) .outbox else .inbox;
    const id = if (Project.isSuggestionId(ref)) ref else (try Suggestion.get(r, here, box, ref)).id;
    const target: ?Suggestion.Target = if (into) |name| .{ .id = try project.resolve(name), .revision = revision.? } else null;
    const result = if (cmd == .accept)
        try Suggestion.accept(r, client.state, id, .{ .actor = client.actor, .expected = expected, .into = target })
    else
        try Suggestion.finish(r, project, id, box, reason);
    if (out.json) return out.result(result.view(here));
    try out.printId(if (cmd == .accept) result.state.record_id.? else result.id);
}

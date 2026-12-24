const checkout = @import("checkout.zig");
const lorebin = @import("lorebin");
const commands = @import("commands.zig");
const std = @import("std");
const mem = std.mem;
const terminal = @import("terminal.zig");
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const Record = lorebin.Record;
const Output = @import("Output.zig");
const Suggestion = lorebin.storage.Suggestion;
const Str = []const u8;
const arguments = @import("arguments.zig");
const record_input = @import("input.zig");
const listing = @import("listing.zig");
const references = @import("references.zig");
const work = @import("work.zig");
const invalid = arguments.invalid;
const Args = arguments.Args;
const Input = record_input.Input;
const eq = arguments.eq;

pub fn runSuggestionEdit(init: std.process.Init, args: *Args, project: Project, out: Output, item: Suggestion, title: ?Str, input: ?Input, labels: []const Record.Edit) !void {
    const here = project.id orelse return error.LegacyProject;
    {
        const client = try args.session(init, project);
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
    const client = try args.session(init, project);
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
    const item = references.resolveItem(project, registry, .{ .ref = ref }) catch |err| {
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
    const here = project.id orelse return error.LegacyProject;
    if (cmd == .list) return listing.runList(init, args, project, out);
    const client = try args.session(init, project);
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

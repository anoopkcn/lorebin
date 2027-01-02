const lorebin = @import("lorebin");
const share = lorebin.http;
const std = @import("std");
const version = @import("options").version;
const mem = std.mem;
const Io = std.Io;
const Output = @import("Output.zig");
const terminal = Output.terminal;
const diagnostic = Output.diagnostic;
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const sql_query = lorebin.search.query;
const sync = lorebin.search.sync;
const Session = @import("Session.zig");
const help = @import("help.zig");
const completion = @import("completion.zig");
const skill = @import("skill.zig");
const Str = []const u8;
const arguments = @import("arguments.zig");
const checkout = arguments.checkout;
const commands = arguments.commands;
const browse = @import("browse.zig");
const listing = @import("listing.zig");
const queries = @import("queries.zig");
const records = @import("records.zig");
const work = @import("work.zig");
const invalid = arguments.invalid;
const Args = arguments.Args;
const eq = arguments.eq;

fn fail(code: u8, message: Str) u8 {
    diagnostic(.red, "{s}", .{message});
    return code;
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(arena);
    var args = try Args.init(arena, argv);
    var buffer: [4096]u8 = undefined;
    var stdout = Io.File.stdout().writerStreaming(init.io, &buffer);
    var messages = Io.Writer.Allocating.init(arena);
    const json = args.flagIndex("--json") != null;
    if (json) terminal.capture = &messages.writer;
    defer terminal.capture = null;
    var code: u8 = 0;
    run(init, &args, &stdout.interface) catch |err| {
        code = explain(&args, err);
        if (json and err != error.WriteFailed) {
            terminal.capture = null;
            const message = mem.trim(u8, messages.written(), " \r\n\t");
            const response = try std.json.Stringify.valueAlloc(arena, .{ .version = Output.json_version, .@"error" = .{
                .code = @errorName(err),
                .message = if (message.len != 0) message else @errorName(err),
                .exit_code = code,
                .retryable = err == error.Offline and args.retry != .none,
                .recovery = recovery(err, args.retry != .none),
            } }, .{});
            terminal.color_allowed = false;
            diagnostic(.red, "{s}", .{response});
        }
    };
    terminal.capture = null;
    if (json and code == 0 and messages.written().len != 0) diagnostic(null, "{s}", .{mem.trimEnd(u8, messages.written(), "\n")});
    stdout.interface.flush() catch |err| {
        if ((stdout.err orelse err) != error.BrokenPipe) return err;
        if (code == 0) return 1;
    };
    if (!json and code == 4 and args.topic == .skill) diagnostic(.red, "Skill conflict. Review the reported paths before trying again.", .{});
    return code;
}

fn explain(args: *Args, err: anyerror) u8 {
    return switch (err) {
        error.ReadOnly => return fail(4, "Read-only mode forbids this operation."),
        error.UnauthorizedOperation => return fail(4, "This operation is outside the authorized writes."),
        error.RequestIdRequired => return fail(2, "Supply --request-id for this write."),
        error.RevisionRequired => return fail(2, "Supply the current record --revision for this write."),
        error.InvalidInput => {
            if (args.verb.len == 0) {
                diagnostic(.red, "Invalid arguments. Run 'lorebin --help' for usage.", .{});
            } else diagnostic(.red, "Invalid arguments. Run 'lorebin {s} --help' for usage.", .{args.verb});
            return 2;
        },
        error.RestrictedEvidence => return fail(4, "A required input is missing, circular or outside the shared project. Check the cited revisions."),
        error.NonemptyProject => return fail(4, "Use an empty checkout or a copy of the same project. Existing records were left intact."),
        error.Offline => return fail(1, recovery(err, args.retry != .none)),
        error.InvalidResponse => return fail(1, "The service returned an invalid response."),
        error.HostVersion => return fail(1, "The host does not support this version of Lorebin. Install the same version on the host and every joined checkout."),
        error.AddressInUse => return fail(1, "The address is in use. Another server may be running, or the socket path names an existing file."),
        error.SocketPathTooLong => return fail(2, "The socket path is too long for this system. Choose a shorter one with unix:PATH."),
        error.UnknownClaim => return fail(3, "Claim not found. Get the active claim ID from 'lorebin list --mine --json'."),
        error.PlanWaiting => return fail(4, "This action is waiting. Check the trigger, current conditions and start time."),
        error.ActionEnded => return fail(4, "This action has ended. Plan a new action to repeat it."),
        error.NotReady, error.AlreadyClaimed => return fail(4, "Work is unavailable. Check 'lorebin list --ready'."),
        error.CheckRequired => return fail(4, "This claim needs a passing check. After checking, use 'lorebin add TITLE --claim CLAIM --check passed'."),
        error.AccessDenied => return fail(1, "Access denied. Check the credential and claim owner."),
        error.StaleClaim => return fail(5, "This claim has expired or ended. Claim the work again."),
        error.GenerationChanged => return fail(5, "The project history changed. Sync and check the current revision."),
        error.KeyReused => return fail(5, "Request ID already used for a different operation."),
        error.PendingConflict => return fail(5, "A pending write conflicts with the file on disk. Preserve both revisions for review."),
        error.SharedUpgrade => return fail(4, "Upgrade a standalone checkout. Shared hosts and joined checkouts cannot use --upgrade."),
        error.NoGitWorkTree => return fail(1, "This operation requires Git and a local working tree. Use 'recall --line PATH:LINE' without Git."),
        error.UnknownCommit => return fail(3, "Commit not found or ambiguous. Use a unique local commit ID or HEAD."),
        error.UnknownRevision => return fail(3, "Cannot resolve --since to a local Git commit. Check the revision and checkout."),
        error.GitDiffFailed, error.InvalidPatch => return fail(1, "Could not read the selected Git changes. Check the local checkout and its history."),
        error.GitOutputTooLong => return fail(1, "Git output exceeded the size limit."),
        error.InvalidLocation => return fail(2, "Invalid source location. Use a project-relative text file and an existing line, starting at 1."),
        error.UsageError, error.InvalidRecord, error.InvalidQuery => return 2,
        error.NoEditor => return fail(2, "Set VISUAL or EDITOR, or supply edit options on the command line."),
        error.EditorFailed => return fail(1, "The editor failed. No changes were saved."),
        error.NoQueryIndex => return fail(1, "No usable index. Run 'lorebin sync' before 'lorebin query'."),
        error.NotConnected => return fail(2, "Enable a direct connection with 'lorebin project --connect PROJECT' before sending."),
        error.NoSuggestion => return fail(3, "Suggestion not found in this project and view."),
        error.MissingItem => return fail(3, "No matching record or suggestion in this project."),
        error.ExternalSuggestion => return fail(2, "Only local suggestion text can be edited. Use 'review ID --request' to ask for changes or 'review ID --reply' to follow up."),
        error.StaleSuggestion => return fail(5, "The suggestion changed. Read it again before retrying."),
        error.SuggestionHistory => return fail(2, "Use 'show ID --history' with an inbox or outbox suggestion ID."),
        error.ExternalEdit => return fail(2, "To edit another project's records, select its checkout with --root DIR."),
        error.ProjectEdit => return fail(2, "A project ID selects a checkout. Give 'edit' a record or suggestion ID."),
        error.InvalidSlug => return fail(2, "Use lowercase letters, digits and internal hyphens for a slug. Full IDs are reserved."),
        error.NotPending => return fail(4, "This action requires a pending suggestion."),
        error.AcceptanceDisabled => return fail(2, "Acceptance is disabled in this checkout. See 'lorebin policy'."),
        error.RuleOwner => return fail(1, "Only the project owner can edit, replace or override a rule. Add a separate rule or suggest the change with --inbox."),
        error.RuleApproval => return fail(2, "This would approve a rule. Leave it pending unless the choice is authorized. Use --type rule only for an approved choice."),
        error.RuleTarget => return fail(2, "Choose a local task or fact for --into. Rules require separate review."),
        error.StaleMerge => return fail(5, "The checkout, Git state, record or evidence changed. Run 'accept ID --into RECORD --preview' again."),
        error.StaleReservation => return 5,
        error.WrongCheckout => return fail(4, "Retry in the checkout where acceptance started."),
        error.SuggestionConflict => return fail(4, "The record conflicts with this suggestion's acceptance. Check the target and suggestion ID."),
        error.MissingProjectId => return fail(2, "Missing .lorebin/id. Restore the project ID or run 'lorebin project --init' to create one."),
        error.UnsupportedRegistryVersion => return fail(1, "Unsupported project registry version. Keep lorebin.sqlite and use a compatible Lorebin version."),
        error.DoctorProblems, error.RemovalBlocked => 2,
        error.RecordOnly => return fail(2, "Use 'remove' with a local record ID or slug. Select the checkout with --root DIR."),
        error.NoProject => return fail(3, "No Lorebin project found. Run 'lorebin project --init'."),
        error.ProjectUnavailable => return fail(3, "Project unavailable. Check 'lorebin project --list' or choose a checkout with 'lorebin project --prefer DIR'."),
        error.MissingRecord, error.FileNotFound => return fail(3, "Record or path not found."),
        error.Ambiguous => return 4,
        error.SkillConflict, error.PossibleDuplicate, error.SuggestionType => 4,
        error.GitFailed => return fail(1, "Git could not list the project's files, so Lorebin cannot tell which ones Git ignores."),
        error.StaleRevision => return fail(5, "Revision changed. Read the record again before updating it."),
        else => {
            if (err != error.WriteFailed)
                diagnostic(.red, "lorebin: {t}", .{err});
            return 1;
        },
    };
}

fn recovery(err: anyerror, retryable: bool) Str {
    return switch (err) {
        error.ReadOnly, error.UnauthorizedOperation, error.AccessDenied => "Stop. Request authorization before attempting a write.",
        error.RevisionRequired, error.StaleRevision, error.StaleMerge => "Read the current revision, reconcile changes and submit a new request.",
        error.UnknownClaim => "Pass the matching .claims[].id as CLAIM in 'lorebin add TITLE --claim CLAIM' or 'lorebin finish CLAIM'. Use a separate --request-id for each new write.",
        error.DoctorProblems => "Inspect the reported issues on stdout and correct affected records.",
        error.RemovalBlocked => "Review the blockers in the removal preview before retrying.",
        error.CheckRequired => "Run the check and save its result with 'add TITLE --claim CLAIM --check passed' before finishing.",
        error.RequestIdRequired => "Choose a unique --request-id. Preserve it for identical retries.",
        error.KeyReused => "Check the original outcome. Use a new request ID only for new work.",
        error.Offline => if (retryable) "Service unavailable. Repeat the same command and input in the same checkout with the same actor and --request-id." else "Service unavailable. Check the current state before writing again.",
        error.StaleClaim, error.NotReady, error.AlreadyClaimed => "Inspect the current task with lorebin timeline TASK --json.",
        error.PendingConflict, error.RefreshRequired => "Ask an authorized writer to reconcile or sync the project.",
        error.MissingRecord, error.PossibleDuplicate, error.Ambiguous => "Use lorebin recall to confirm the record ID.",
        else => "Inspect the diagnostic and lorebin help COMMAND --json before proceeding.",
    };
}

fn run(init: std.process.Init, args: *Args, writer: *Io.Writer) !void {
    const arena = init.arena.allocator();
    const io = init.io;
    if (args.remove("--read-only") != null) try init.environ_map.put("LOREBIN_READ_ONLY", "1");
    const json = args.flagIndex("--json") != null;
    var out = try Output.init(io, init.environ_map, writer, json);
    out.quiet = args.remove("--quiet") != null;
    if (out.quiet and json) return error.InvalidInput;
    args.key = try args.once("--request-id");
    const root = try args.once("--root");
    if (json) _ = args.remove("--json");
    const help_flag = args.remove("--help") != null;
    if (help_flag and args.values.items.len == 1 and args.remove("--all") != null)
        return out.helpPage(help.all);
    if (args.values.items.len == 0 or !eq(args.values.items[0], "skill")) args.agent = try args.once("--agent");
    if (help_flag and args.values.items.len == 0) return out.helpPage(help.overview);
    const first = if (args.values.items.len == 0) "tree" else args.take();
    if (eq(first, "report")) return invalid("Use 'lorebin add TITLE --claim CLAIM --check passed|failed' to save a result.", .{});
    if (eq(first, "link")) return invalid("Use 'lorebin edit SOURCE --link TARGET' to connect two memories.", .{});
    if (eq(first, "unlink")) return invalid("Use 'lorebin edit SOURCE --unlink TARGET' to remove a link.", .{});
    if (eq(first, "draft")) return invalid("Use 'lorebin add DRAFT' to publish a draft or 'lorebin remove DRAFT' to discard it.", .{});
    if (eq(first, "search")) return invalid("Use 'lorebin context QUERY' to search this checkout.", .{});
    args.topic = if (eq(first, "--version")) .version else commands.parse(first) orelse
        return invalid("Unknown command '{s}'. Run 'lorebin --help' to see commands.", .{first});
    if (args.topic != .version) args.verb = first;
    if (args.topic == .show) {
        if (args.flagIndex("--trace") != null) return invalid("Use 'lorebin tree ID' to follow links from a memory.", .{});
        for ([_]Str{ "--follow", "--depth", "--leads", "--relation", "--context" }) |flag| {
            if (args.flagIndex(flag) != null) return invalid("Use {s} with 'lorebin tree ID' to follow links from a memory.", .{flag});
        }
    }
    if (help_flag) {
        if (args.topic == .version) return error.InvalidInput;
        for (help.extras(args.topic)) |other| {
            if (args.remove(other.flag) != null) return out.helpPage(other.page.full);
        }
        if (args.topic == .show) {
            if (try args.showView()) |view| return out.helpPage(help.showViewHelp(view).full);
        }
        return out.helpPage(help.command(args.topic).full);
    }
    switch (args.topic) {
        .help => {
            const target = if (args.values.items.len == 0) null else commands.parse(try args.one()) orelse return error.InvalidInput;
            if (json) return help.discovery.write(out, arena, target);
            return out.helpPage(if (target) |cmd| help.command(cmd).full else help.overview);
        },
        .project => args.topic = .{ .project = try args.action(commands.Project, .show) },
        .policy => args.topic = .{ .policy = if (args.flagIndex("--grant") != null)
            .grant
        else if (args.flagIndex("--revoke") != null)
            .revoke
        else if (args.values.items.len == 0)
            .show
        else
            .set },
        .add => if (args.draftRef("--inbox") != null) {
            args.topic = .{ .draft = .submit };
        },
        .remove => if (args.draftRef(null)) |ref| {
            if (Project.isId(ref[2..])) args.topic = .{ .draft = .discard };
        },
        .list => args.topic = args.listCommand(),
        .show => args.topic = .{ .show = try args.action(commands.Show, .item) },
        .task => |action| if (action == .claim) {
            args.topic = .{ .task = switch (try args.action(enum { claim, renew, release }, .claim)) {
                .claim => .claim,
                .renew => .renew,
                .release => .release,
            } };
        },
        .review => args.topic = switch (try args.action(enum { review, request, reply }, .review)) {
            .request => .{ .suggestion = .request },
            .reply => .{ .suggestion = .reply },
            .review => if (args.flagIndex("--message") != null or args.flagIndex("--stdin") != null) .{ .suggestion = .review } else .review,
        },
        .suggestion => |action| switch (action) {
            .accept => if (args.remove("--automatic") != null) {
                args.topic = .{ .suggestion = .process };
            },
            .dismiss => if (args.remove("--withdraw") != null) {
                args.topic = .{ .suggestion = .withdraw };
            },
            else => unreachable,
        },
        else => {},
    }
    const cmd = args.topic;
    if (cmd == .doctor) try init.environ_map.put("LOREBIN_READ_ONLY", "1");
    if (cmd == .add or cmd == .edit) draft: {
        for ([_]Str{ "--publish", "--dry-run", "--draft", "--claim", "--inbox", "--to" }) |flag| {
            if (args.flagIndex(flag) != null) break :draft;
        }
        const candidate = try checkout.openUnchecked(init, root, false);
        defer candidate.close();
        args.implicit_draft = try candidate.isLinkedWorktree();
    }
    if (try arguments.access.check(init.environ_map, args.*)) |op| try args.identify(init, op);
    switch (cmd) {
        .skill => return skill.run(init, args, root, out),
        .version => {
            try args.done();
            if (out.json) return out.result(version);
            return writer.writeAll("lorebin " ++ version ++ "\n");
        },
        .completion => {
            const line = try args.optionValue("--line");
            const shell = std.meta.stringToEnum(commands.Shell, try args.one()) orelse return error.InvalidInput;
            if (line) |text| return completion.run(init, out, shell, text);
            const script = completion.script(shell);
            return if (out.json) out.result(script) else writer.writeAll(script);
        },
        .recall => return queries.runRecall(init, args, root, out),
        .context => return @import("context.zig").run(init, args, root, out),
        .show => return browse.runShow(init, args, root, out),
        .project => return work.runProject(init, args, root, out),
        .task => return work.runSession(init, args, root, out),
        .list => |view| if (view == .overview) return work.runSession(init, args, root, out),
        .suggestion => |action| if (action == .process) return work.runSession(init, args, root, out),
        .timeline => if (args.remove("--verify") == null) return work.runSession(init, args, root, out),
        .policy, .serve, .draft => return work.runSession(init, args, root, out),
        else => {},
    }
    const draft = (cmd == .add or cmd == .edit) and args.flagIndex("--draft") != null;
    const private_edit = cmd == .edit and args.values.items.len > 0 and mem.startsWith(u8, args.values.items[0], "d-") and Project.isId(args.values.items[0][2..]);
    const project = if (cmd == .sync or draft or private_edit) try checkout.openUnchecked(init, root, false) else try checkout.open(init, root, false);
    defer project.close();
    if (cmd == .sync and args.remove("--upgrade") != null) {
        const preview = args.remove("--dry-run") != null;
        try args.done();
        var local = project;
        if (preview) local.observing = true;
        const client = try Session.from(init, local, args.*);
        defer client.close();
        const result = try lorebin.storage.upgrade018(client.state, preview);
        if (out.json) return out.result(result);
        try writer.print("{d} checked, {d} {s}, {d} with unknown outcomes.\n", .{ result.checked, result.upgrades, if (preview) "would be upgraded" else "upgraded", result.unknown_outcomes });
        if (preview) return writer.writeAll("No changes saved. Back up .lorebin/ before running 'lorebin sync --upgrade'.\n");
        return writer.writeAll("Run 'lorebin doctor' to check the project.\n");
    }
    switch (cmd) {
        .query => {
            const statement = if (args.remove("--stdin") != null) blk: {
                try args.done();
                break :blk try arguments.readStdin(arena, io);
            } else try args.raw();
            const result = try sql_query.run(project, statement);
            return if (out.json) out.result(result) else result.print(writer);
        },
        .tree, .resolve => return browse.runGraph(init, args, project, out),
        .timeline => return records.recordVerification(init, args, project, out),
        .review => return queries.runReview(init, args, project, out),
        .add => return records.createEntry(init, args, project, out),
        .list => return listing.runList(init, args, project, out),
        .suggestion => |a| return records.runSuggestions(init, args, project, out, a),
        else => {},
    }
    var refs: Registry.References = .{ .init = init, .local = project, .registry = Registry.openLocal(init, project) };
    defer if (refs.registry) |r| r.close();
    switch (cmd) {
        else => unreachable,
        .edit => return records.runEdit(args, &refs, out),
        .remove => return records.runRemove(args, &refs, out),
        .sync => {
            const client = try Session.from(init, project, args.*);
            defer client.close();
            if (try client.state.setting("url") != null) {
                try args.done();
                try share.refresh(client.state, init.environ_map, true);
                if (out.json) return out.result(.{ .project = project.id, .generation = try client.state.setting("generation"), .sequence = try client.state.setting("sequence") });
                return writer.writeAll("Shared snapshot refreshed.\n");
            }
            try lorebin.Queue.recover(client.state, refs.registry);
            const counts = try sync.refresh(project, args.values.items);
            if (out.json) return out.result(counts);
            if (counts.added == 0 and counts.updated == 0 and counts.removed == 0)
                return writer.writeAll("Already up to date.\n");
            try writer.print("{d} added, {d} updated, {d} removed.\n", .{ counts.added, counts.updated, counts.removed });
        },
        .doctor => return work.runDoctor(args, &refs, out),
    }
}

test {
    _ = help;
    _ = completion;
    _ = Output;
    _ = listing;
    _ = browse;
    _ = queries;
}

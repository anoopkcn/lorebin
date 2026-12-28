const lorebin = @import("lorebin");
const std = @import("std");
const mem = std.mem;
const Io = std.Io;
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const Connections = lorebin.storage.Connections;
const Drafts = lorebin.storage.Drafts;
const Suggestion = lorebin.storage.Suggestion;
const Record = lorebin.Record;
const Standing = Record.Timeline.Standing;
const Index = lorebin.search.Index;
const arguments = @import("arguments.zig");
const checkout = arguments.checkout;
const commands = arguments.commands;
const eq = arguments.eq;
const help = @import("help.zig");
const Output = @import("Output.zig");
const terminal = Output.terminal;
const Session = @import("Session.zig");
const Str = []const u8;

const list_limit = 20;
const title_min = 3;
const note_width = 60;

const Mode = enum { words, menu, paths, dirs };

const Candidate = struct {
    value: Str,
    note: Str = "",

    fn before(_: void, a: Candidate, b: Candidate) bool {
        return mem.lessThan(u8, a.value, b.value);
    }
};

const Result = struct { mode: Mode = .words, items: []const Candidate = &.{} };

pub fn script(shell: commands.Shell) Str {
    return switch (shell) {
        .bash => bash_script,
        .zsh => zsh_script,
        .fish => fish_script,
    };
}

pub fn run(init: std.process.Init, out: Output, shell: commands.Shell, text: Str) !void {
    const arena = init.arena.allocator();
    var discard: Io.Writer.Discarding = .init(&.{});
    const captured = terminal.capture;
    terminal.capture = &discard.writer;
    defer terminal.capture = captured;
    try init.environ_map.put("LOREBIN_READ_ONLY", "1");
    var line = try Line.parse(arena, text);
    const result = line.complete(init) catch |err| switch (err) {
        error.OutOfMemory => return err,
        else => Result{},
    };
    if (out.json) return out.result(result);
    return write(out.term.writer, shell, if (shell == .bash) try line.word.insertion(arena, result) else result);
}

fn write(w: *Io.Writer, shell: commands.Shell, result: Result) !void {
    try w.print("{t}\n", .{result.mode});
    for (result.items) |item| {
        if (hasControl(item.value) or (shell == .zsh and mem.findScalar(u8, item.value, '\\') != null)) continue;
        if (shell == .zsh and result.mode != .paths) {
            for (item.value) |c| {
                if (c == ':') try w.writeByte('\\');
                try w.writeByte(c);
            }
        } else try w.writeAll(item.value);
        if (item.note.len != 0) {
            try w.writeByte(if (shell == .zsh) ':' else '\t');
            try writeNote(w, item.note, if (shell == .bash) note_width else std.math.maxInt(usize));
        }
        try w.writeByte('\n');
    }
}

fn hasControl(text: Str) bool {
    for (text) |c| if (std.ascii.isControl(c)) return true;
    return false;
}

fn writeNote(w: *Io.Writer, text: Str, width: usize) !void {
    var it = (std.unicode.Utf8View.init(text) catch return).iterator();
    var used: usize = 0;
    while (it.nextCodepointSlice()) |char| : (used += 1) {
        if (used == width) return w.writeAll("...");
        const code = std.unicode.utf8Decode(char) catch return;
        if (code < 0x20 or (code >= 0x7f and code < 0xa0)) try w.writeByte(' ') else try w.writeAll(char);
    }
}

fn startsWith(text: Str, prefix: Str) bool {
    return std.ascii.startsWithIgnoreCase(text, prefix);
}

fn hasWord(title: Str, word: Str) bool {
    for (0..title.len) |i| {
        if (i != 0 and (std.ascii.isAlphanumeric(title[i - 1]) or title[i - 1] >= 0x80)) continue;
        if (startsWith(title[i..], word)) return true;
    }
    return false;
}

const Word = struct {
    text: Str = "",
    quote: enum { none, single, double } = .none,
    cut: usize = 0,

    fn insertion(word: Word, arena: mem.Allocator, result: Result) !Result {
        const menu = result.mode == .menu;
        if (menu and word.cut != 0) return .{};
        var items: std.ArrayList(Candidate) = .empty;
        for (result.items) |item| {
            if (!menu and !mem.startsWith(u8, item.value, word.text)) continue;
            const value = try word.quoted(arena, item.value[word.cut..]) orelse continue;
            try items.append(arena, .{ .value = value, .note = item.note });
        }
        if (menu and items.items.len > 1) {
            var shared = items.items[0].value;
            for (items.items[1..]) |item| shared = shared[0 .. mem.findDiff(u8, shared, item.value) orelse shared.len];
            if (shared.len != 0 and !mem.startsWith(u8, shared, word.text)) try items.append(arena, .{ .value = " " });
        }
        return .{ .mode = result.mode, .items = items.items };
    }

    fn quoted(word: Word, arena: mem.Allocator, value: Str) !?Str {
        switch (word.quote) {
            .single => return if (mem.findScalar(u8, value, '\'') == null) value else null,
            .double => return if (mem.findAny(u8, value, "\"$`\\!") == null) value else null,
            .none => {},
        }
        var text: std.ArrayList(u8) = .empty;
        for (value) |c| {
            if (!std.ascii.isAlphanumeric(c) and c < 0x80 and mem.findScalar(u8, "_./,:=@%+-", c) == null) try text.append(arena, '\\');
            try text.append(arena, c);
        }
        return text.items;
    }
};

const Flag = struct { value: ?Str = null, note: Str = "" };

const Flags = struct {
    map: std.StringArrayHashMapUnmanaged(Flag) = .empty,

    fn add(flags: *Flags, arena: mem.Allocator, syntax: Str, note: Str) !void {
        var words = mem.tokenizeAny(u8, syntax, " []");
        while (words.next()) |word| {
            const name = mem.trimEnd(u8, word, ")");
            if (!mem.startsWith(u8, name, "--")) continue;
            const value = if (words.peek()) |next| switch (next[0]) {
                '-', '|', '(' => null,
                else => mem.trimEnd(u8, next, ")"),
            } else null;
            const entry = try flags.map.getOrPut(arena, name);
            const old: Str = if (entry.found_existing) entry.value_ptr.note else "";
            entry.value_ptr.* = .{ .value = value, .note = if (note.len != 0) note else old };
        }
    }

    fn addPage(flags: *Flags, arena: mem.Allocator, page: help.Page) !void {
        for (page.globals) |option| try flags.add(arena, option[0], option[1]);
        try flags.add(arena, page.usage, "");
        for (page.options) |option| try flags.add(arena, option[0], option[1]);
    }

    fn addTopic(flags: *Flags, arena: mem.Allocator, topic: commands.Command) !void {
        for (help.extras(topic)) |extra| try flags.addPage(arena, extra.page);
        try flags.addPage(arena, help.command(topic));
    }

    fn candidates(flags: Flags, arena: mem.Allocator) !Result {
        const items = try arena.alloc(Candidate, flags.map.count());
        for (items, flags.map.keys(), flags.map.values()) |*item, name, flag| item.* = .{ .value = name, .note = flag.note };
        mem.sort(Candidate, items, {}, Candidate.before);
        return .{ .items = items };
    }
};

const Line = struct {
    arena: mem.Allocator,
    words: []const Str,
    word: Word,
    topic: ?commands.Command = null,
    args: std.ArrayList(Str) = .empty,
    used: std.StringHashMapUnmanaged(Str) = .empty,

    fn parse(arena: mem.Allocator, text: Str) !Line {
        var words: std.ArrayList(Str) = .empty;
        var current: std.ArrayList(u8) = .empty;
        var word: Word = .{};
        var started = false;
        var i: usize = 0;
        while (i < text.len) : (i += 1) {
            const c = text[i];
            if (word.quote == .none) switch (c) {
                ' ', '\t', '\r', '\n' => {
                    if (started) try words.append(arena, try current.toOwnedSlice(arena));
                    started = false;
                    word.cut = 0;
                    continue;
                },
                '\'', '"' => {
                    started = true;
                    word.quote = if (c == '"') .double else .single;
                    word.cut = current.items.len;
                    continue;
                },
                else => {},
            } else if (c == @as(u8, if (word.quote == .double) '"' else '\'')) {
                word.quote = .none;
                continue;
            }
            started = true;
            if (c == '\\' and word.quote != .single and i + 1 < text.len) {
                i += 1;
                try current.append(arena, text[i]);
                continue;
            }
            try current.append(arena, c);
            if (word.quote == .none and mem.findScalar(u8, "=:@", c) != null) word.cut = current.items.len;
        }
        word.text = current.items;
        var first: usize = 0;
        while (first < words.items.len and mem.findScalar(u8, words.items[first], '=') != null) first += 1;
        return .{ .arena = arena, .words = words.items[@min(first + 1, words.items.len)..], .word = word };
    }

    fn has(line: Line, flag: Str) bool {
        return line.used.contains(flag);
    }

    fn complete(line: *Line, init: std.process.Init) !Result {
        const arena = line.arena;
        var flags: Flags = .{};
        for (help.root_options) |option| try flags.add(arena, option[0], option[1]);
        var view: ?help.Extra = null;
        var i: usize = 0;
        while (i < line.words.len) : (i += 1) {
            const word = commands.longFlag(line.words[i]);
            if (eq(word, "--") or eq(word, "--version")) return .{};
            if (mem.startsWith(u8, word, "--")) {
                const value = if (flags.map.get(word)) |flag| flag.value else null;
                try line.used.put(arena, word, "");
                const mode = if (eq(word, "--follow")) "--trace" else if (value == null) word else null;
                if (mode) |flag| {
                    if (line.topic) |topic| for (help.extras(topic)) |extra| if (eq(extra.flag, flag)) {
                        view = extra;
                    };
                }
                if (value == null) continue;
                i += 1;
                if (i == line.words.len) return line.values(init, word, value.?);
                try line.used.put(arena, word, line.words[i]);
            } else if (line.topic != null) {
                try line.args.append(arena, word);
            } else {
                const topic = commands.parse(word) orelse return .{};
                line.topic = topic;
                try flags.addTopic(arena, topic);
            }
        }
        const dashed = mem.startsWith(u8, line.word.text, "-");
        if (line.topic) |topic| {
            if (!dashed) {
                const found = line.positional(init, topic) catch |err| switch (err) {
                    error.OutOfMemory => return err,
                    else => Result{},
                };
                if (found.items.len != 0 or line.word.text.len != 0) return found;
            }
            var visible: Flags = .{};
            if (view) |extra| {
                try visible.addPage(arena, extra.page);
                _ = visible.map.orderedRemove(extra.flag);
                if (line.has("--follow")) _ = visible.map.orderedRemove("--follow");
            } else try visible.addTopic(arena, topic);
            return visible.candidates(arena);
        }
        if (line.has("--help")) return .{ .items = &.{.{ .value = "--all", .note = "Show all commands and options" }} };
        return if (dashed) flags.candidates(arena) else line.topics();
    }

    fn topics(line: Line) !Result {
        const items = try line.arena.alloc(Candidate, commands.public_commands.len);
        for (items, commands.public_commands) |*item, cmd| item.* = .{ .value = cmd.path(), .note = help.command(cmd).purpose };
        mem.sort(Candidate, items, {}, Candidate.before);
        return .{ .items = items };
    }

    fn choices(line: Line, text: Str, separators: Str) !Result {
        var items: std.ArrayList(Candidate) = .empty;
        var parts = mem.tokenizeAny(u8, text, separators);
        while (parts.next()) |part| {
            if (mem.findNone(u8, part, "abcdefghijklmnopqrstuvwxyz-") == null) try items.append(line.arena, .{ .value = part });
        }
        return .{ .items = items.items };
    }

    fn values(line: *Line, init: std.process.Init, flag: Str, syntax: Str) !Result {
        const arena = line.arena;
        if (eq(syntax, "VERB")) return line.choices(comptime verbs() ++ " source based-on derived-from", " ");
        for (help.values) |entry| if (eq(entry[0], syntax)) return line.choices(entry[1], " |");
        const kind = syntax[0 .. mem.findAny(u8, syntax, "[@:") orelse syntax.len];
        if (eq(kind, "DIR")) return .{ .mode = .dirs };
        if (eq(kind, "PATH") and !eq(flag, "--remove-file")) return (try Lookup.open(init, line.*)).paths();
        const source = std.meta.stringToEnum(enum { ID, TARGET, TASK, RULE, FACT, NOTE, TAG, SUBJECT, SECTION, PATH, PROJECT, CLAIM, ACTION, HOLD }, kind) orelse
            return line.choices(syntax, "|");
        for ([_]Str{ "--run", "--event" }) |name| if (eq(flag, name)) return .{};
        if (source == .ID and line.topic.? == .recall and !eq(flag, "--id")) return .{};
        var lookup = try Lookup.open(init, line.*);
        defer lookup.close();
        if (eq(flag, "--unlink")) return lookup.links(null);
        inline for (Record.LinkProperties.flag_names) |name| if (eq(flag, "--remove-" ++ name)) return lookup.links(name);
        switch (source) {
            .TARGET => try lookup.records(.{ .current_only = true }),
            .TASK => try lookup.records(.{ .kind = .task, .task_status = if (line.word.text.len == 0) "OPEN" else null }),
            .RULE => try lookup.records(.{ .kind = .rule, .current_only = true }),
            .FACT => try lookup.records(.{ .kind = .fact, .current_only = true }),
            .NOTE => try lookup.records(.{ .kind = .note, .current_only = true }),
            .ID => {
                if (eq(flag, "--id")) try lookup.suggestions(null);
                if (eq(flag, "--into")) {
                    try lookup.records(.{ .kind = .task });
                    try lookup.records(.{ .kind = .fact, .current_only = true });
                } else try lookup.records(.{ .knowledge_only = eq(flag, "--supersedes") });
            },
            .CLAIM => try lookup.claims(),
            .TAG => return lookup.labels(if (eq(flag, "--remove-tag")) (try lookup.subject()).tags else try Index.labels(try lookup.selected(), .tags)),
            .SUBJECT => return lookup.labels(try Index.labels(try lookup.selected(), .subjects)),
            .PATH => return lookup.labels((try lookup.subject()).files),
            .SECTION => {
                const record = try lookup.subject();
                const names = try arena.alloc(Str, record.sections.len);
                for (names, record.sections) |*name, section| name.* = section.heading;
                return lookup.labels(names);
            },
            .PROJECT => return lookup.projects(if (eq(flag, "--connect")) .other else if (eq(flag, "--project")) .all else .connected),
            .ACTION, .HOLD => try lookup.actions(flag),
        }
        return lookup.result();
    }

    fn positional(line: *Line, init: std.process.Init, topic: commands.Command) !Result {
        if (topic == .completion and line.args.items.len == 0) return line.choices(commands.choices(commands.Shell, " "), " ");
        if (topic == .help and line.args.items.len == 0) return line.topics();
        if (line.args.items.len != 0 and topic != .sync) return .{};
        switch (topic) {
            .show, .context, .edit, .remove, .timeline, .sync, .resolve, .task => {},
            .suggestion => if (line.has("--automatic")) return .{},
            .review => for ([_]Str{ "--diff", "--staged", "--commit" }) |flag| if (line.has(flag)) return .{},
            .add => if (!mem.startsWith(u8, line.word.text, "d-")) return .{},
            else => return .{},
        }
        var lookup = try Lookup.open(init, line.*);
        defer lookup.close();
        switch (topic) {
            .show, .edit => {
                try lookup.suggestions(null);
                try lookup.drafts();
                try lookup.records(.{});
            },
            .add => try lookup.drafts(),
            .remove => {
                try lookup.drafts();
                try lookup.records(.{});
            },
            .timeline, .context => try lookup.records(.{}),
            .sync => {
                lookup.slugs = false;
                try lookup.records(.{});
            },
            .resolve => return lookup.labels(try Index.labels(try lookup.selected(), .subjects)),
            .task => |action| switch (action) {
                .finish => try lookup.claims(),
                .reopen => try lookup.records(.{ .kind = .task, .task_status = "CLOSED" }),
                else => if (line.has("--renew") or line.has("--release"))
                    try lookup.claims()
                else if (line.has("--review"))
                    try lookup.phase(.review)
                else
                    try lookup.ready(),
            },
            .suggestion, .review => {
                const sent = line.has("--withdraw") or line.has("--reply");
                try lookup.suggestions(if (sent) .outbox else .inbox);
                if (!sent and !(topic == .suggestion and topic.suggestion == .dismiss)) try lookup.phase(.submitted);
            },
            else => unreachable,
        }
        return lookup.result();
    }
};

fn verbs() Str {
    @setEvalBranchQuota(10000);
    var text: Str = "";
    for (std.enums.values(Record.Relation)) |kind| text = text ++ " " ++ kind.verb();
    return text[1..];
}

const Lookup = struct {
    init: std.process.Init,
    arena: mem.Allocator,
    line: Line,
    project: ?Project,
    busy: bool,
    session: ?Session = null,
    slugs: bool = true,
    replaces: bool = false,
    items: std.ArrayList(Candidate) = .empty,

    fn open(init: std.process.Init, line: Line) !Lookup {
        const root = if (line.used.get("--root")) |path| try expand(init, path) else null;
        var project: ?Project = null;
        var busy = false;
        if (checkout.openUnchecked(init, root, false)) |unchecked| {
            busy = try locked(unchecked);
            if (busy) {
                if (unchecked.meta.statFile(init.io, "state/joined", .{ .follow_symlinks = false })) |_| return error.Busy else |_| {}
                project = unchecked;
            } else {
                unchecked.close();
                project = try checkout.open(init, root, false);
            }
        } else |err| if (err != error.NoProject) return err;
        return .{ .init = init, .arena = line.arena, .line = line, .project = project, .busy = busy };
    }

    fn close(lookup: *Lookup) void {
        if (lookup.session) |session| session.close();
        if (lookup.project) |p| p.close();
    }

    fn expand(init: std.process.Init, path: Str) !Str {
        if (!mem.startsWith(u8, path, "~/")) return path;
        return Io.Dir.path.join(init.arena.allocator(), &.{ init.environ_map.get("HOME") orelse return path, path[2..] });
    }

    fn locked(p: Project) !bool {
        const file = p.meta.openFile(p.io, "state/state.lock", .{ .lock = .shared, .lock_nonblocking = true, .follow_symlinks = false }) catch |err| switch (err) {
            error.WouldBlock => return true,
            error.FileNotFound => return false,
            else => return err,
        };
        file.close(p.io);
        return false;
    }

    fn selected(lookup: Lookup) !Project {
        return lookup.project orelse error.NoProject;
    }

    fn client(lookup: *Lookup) !?Session {
        if (lookup.busy) return null;
        if (lookup.session == null) lookup.session = try Session.open(lookup.init, try lookup.selected(), lookup.line.used.get("--agent"), null);
        return lookup.session;
    }

    fn joined(session: Session) !bool {
        return try session.state.setting("url") != null;
    }

    fn registry(lookup: Lookup) !Registry {
        return checkout.registry(lookup.init, lookup.project, false);
    }

    fn subject(lookup: Lookup) !Record {
        if (lookup.line.args.items.len == 0) return error.MissingRecord;
        const p = try lookup.selected();
        return p.read(try p.resolve(lookup.line.args.items[0]));
    }

    fn add(lookup: *Lookup, id: Str, slug: ?Str, label: Str, title: Str) !void {
        const word = lookup.line.word.text;
        const name = if (lookup.slugs) slug else null;
        var value = id;
        if (word.len != 0 and !startsWith(id, word)) {
            if (name != null and startsWith(name.?, word)) value = name.? else if (word.len < title_min or !hasWord(title, word)) return;
        }
        if (!mem.startsWith(u8, value, word)) lookup.replaces = true;
        try lookup.items.append(lookup.arena, .{ .value = value, .note = try lookup.arena.print("{s}  {s}", .{ label, title }) });
    }

    fn result(lookup: Lookup) Result {
        const items = lookup.items.items;
        if (lookup.line.word.text.len == 0 and items.len > list_limit) return .{};
        return .{ .mode = if (lookup.replaces) .menu else .words, .items = items };
    }

    fn labels(lookup: Lookup, names: []const Str) !Result {
        var seen: std.StringArrayHashMapUnmanaged(void) = .empty;
        for (names) |name| if (name.len != 0) try seen.put(lookup.arena, name, {});
        const items = try lookup.arena.alloc(Candidate, seen.count());
        for (items, seen.keys()) |*item, name| item.* = .{ .value = name };
        return .{ .items = items };
    }

    fn records(lookup: *Lookup, filter: Index.Filter) !void {
        var recent = filter;
        recent.descending = true;
        for (try Index.list(try lookup.selected(), recent)) |rec| try lookup.add(rec.id, rec.slug, @tagName(rec.type), rec.title);
    }

    fn phase(lookup: *Lookup, expected: lorebin.Workflow.Phase) !void {
        var flows: Index.Workflows = .empty;
        for (try Index.list(try lookup.selected(), .{ .kind = .task, .task_status = "OPEN", .descending = true, .workflows = &flows })) |rec| {
            const flow = flows.get(rec.id) orelse continue;
            if (flow.phase() == expected) try lookup.add(rec.id, rec.slug, @tagName(rec.type), rec.title);
        }
    }

    fn ready(lookup: *Lookup) !void {
        const session = try lookup.client();
        if (session == null or try joined(session.?)) return lookup.records(.{ .kind = .task, .task_status = "OPEN" });
        const reply = try session.?.query(.{ .list = .{ .ready = true, .descending = true } });
        for (reply.items) |rec| try lookup.add(rec.id, rec.slug, @tagName(rec.type), rec.title);
    }

    fn claims(lookup: *Lookup) !void {
        const session = try lookup.client() orelse return;
        if (try joined(session)) return;
        const reply = try session.query(.{ .list = .{ .mine = true, .descending = true } });
        for (reply.claims) |claim| {
            for (reply.items) |rec| if (eq(rec.id, claim.task)) try lookup.add(claim.id, null, "claim", rec.title);
        }
    }

    fn suggestions(lookup: *Lookup, box: ?Suggestion.Box) !void {
        const session = try lookup.client() orelse return;
        if (try joined(session)) return;
        if (try session.shared()) {
            const reply = try session.query(.{ .suggestions = .{ .box = box, .descending = true } });
            for (reply.suggestions) |item| try lookup.add(item.id, null, @tagName(item.kind), item.title);
            return;
        }
        const reg = try lookup.registry();
        defer reg.close();
        for (try Suggestion.list(reg, (try lookup.selected()).id, .{ .box = box })) |item| try lookup.add(item.id, item.slug, @tagName(item.type), item.title);
    }

    fn drafts(lookup: *Lookup) !void {
        const session = try lookup.client() orelse return;
        for (try Drafts.list(session.state, null)) |item| try lookup.add(item.id, null, "draft", item.title);
    }

    fn links(lookup: *Lookup, comptime property: ?Str) !Result {
        var ids: std.ArrayList(Str) = .empty;
        for ((try lookup.subject()).links) |link| {
            if (property) |name| if (!@field(link.properties, name)) continue;
            if (Project.isId(link.target)) try ids.append(lookup.arena, link.target);
        }
        try lookup.records(.{ .ids = ids.items });
        return lookup.result();
    }

    fn actions(lookup: *Lookup, flag: Str) !void {
        const record = try lookup.subject();
        if (eq(flag, "--release")) {
            const hold = Standing.decision(record.actions) orelse return;
            return if (eq(hold.action, "hold")) lookup.add(hold.id, null, hold.action, hold.get("reason") orelse "");
        }
        for (record.actions) |action| {
            if (eq(flag, "--assessment")) {
                if (!eq(action.action, "assess") or Standing.withdrawn(record.actions, action.id)) continue;
                try lookup.add(action.id, null, action.get("judgment") orelse "", action.get("note") orelse "");
            } else if (action.completed == null and (eq(flag, "--cancel") or (action.started != null) == eq(flag, "--complete"))) {
                try lookup.add(action.id, null, action.action, if (action.due) |due| try lookup.arena.print("due {s}", .{due}) else "");
            }
        }
    }

    fn projects(lookup: Lookup, choice: enum { all, connected, other }) !Result {
        const word = lookup.line.word.text;
        if (choice == .other and (mem.startsWith(u8, word, ".") or mem.startsWith(u8, word, "~") or mem.findScalar(u8, word, '/') != null)) return .{ .mode = .dirs };
        const connections: Connections = if (choice == .all) .{} else try Connections.load(try lookup.selected());
        const reg = try lookup.registry();
        defer reg.close();
        const names = try reg.slugs();
        var found: std.StringArrayHashMapUnmanaged(Candidate) = .empty;
        for (try reg.list()) |entry| {
            if (!entry.available or found.contains(entry.id)) continue;
            const connection = connections.find(entry.id);
            if (choice == .connected and connection == null) continue;
            if (choice == .other and (connection != null or eq(entry.id, lookup.project.?.id))) continue;
            const uses: ?Str = if (connection) |item| item.uses else null;
            try found.put(lookup.arena, entry.id, .{ .value = names.forCheckout(entry.id, entry.path) orelse entry.id, .note = uses orelse entry.path });
        }
        mem.sort(Candidate, found.values(), {}, Candidate.before);
        return .{ .items = found.values() };
    }

    fn paths(lookup: Lookup) !Result {
        const p = try lookup.selected();
        defer p.close();
        const word = lookup.line.word.text;
        const base = word[0..if (mem.findScalarLast(u8, word, '/')) |at| at + 1 else 0];
        if (Io.Dir.path.isAbsolute(word) or mem.startsWith(u8, word, "~")) return .{};
        var parts = mem.splitScalar(u8, base, '/');
        while (parts.next()) |part| if (eq(part, "..")) return .{};
        const dir = try p.root.openDir(p.io, if (base.len == 0) "." else base, .{ .iterate = true });
        defer dir.close(p.io);
        var items: std.ArrayList(Candidate) = .empty;
        var it = dir.iterate();
        while (try it.next(p.io)) |entry| {
            if (entry.name[0] == '.' and !mem.startsWith(u8, word[base.len..], ".")) continue;
            const kind = if (entry.kind == .sym_link) (dir.statFile(p.io, entry.name, .{}) catch continue).kind else entry.kind;
            try items.append(lookup.arena, .{ .value = try lookup.arena.print("{s}{s}{s}", .{ base, entry.name, if (kind == .directory) "/" else "" }) });
        }
        mem.sort(Candidate, items.items, {}, Candidate.before);
        return .{ .mode = .paths, .items = items.items };
    }
};

const bash_script =
    \\_lorebin() {
    \\  local mode='' value note i IFS=$'\n'
    \\  local -a notes
    \\  notes=()
    \\  COMPREPLY=()
    \\  {
    \\    read -r mode
    \\    while IFS=$'\t' read -r value note; do
    \\      COMPREPLY+=("$value")
    \\      notes+=("$note")
    \\    done
    \\  } < <(command lorebin completion bash --line "${COMP_LINE:0:COMP_POINT}" 2>/dev/null)
    \\  case $mode in
    \\    dirs) compopt -o dirnames || COMPREPLY=($(compgen -d -- "${COMP_WORDS[COMP_CWORD]}")) ;;
    \\    paths) [[ ${COMPREPLY[0]} == */ ]] && compopt -o nospace ;;
    \\    *) compopt -o nosort ;;
    \\  esac 2>/dev/null
    \\  if ((${#COMPREPLY[@]} > 1)) && [[ $COMP_TYPE != 37 && $COMP_TYPE != 42 ]]; then
    \\    for i in "${!notes[@]}"; do
    \\      [[ -n ${notes[i]} ]] && COMPREPLY[i]+="  ${notes[i]}"
    \\    done
    \\  fi
    \\  return 0
    \\}
    \\complete -F _lorebin lorebin
    \\
;

const zsh_script =
    \\_lorebin() {
    \\  local mode ret=1
    \\  local -a lines
    \\  lines=("${(@f)$(command lorebin completion zsh --line "${(j: :)words[1,CURRENT-1]} $QIPREFIX$PREFIX" 2>/dev/null)}")
    \\  mode=$lines[1]
    \\  lines[1]=()
    \\  case $mode in
    \\    dirs) _files -/ ;;
    \\    paths)
    \\      compadd -S '' -- ${(M)lines:#*/} && ret=0
    \\      compadd -- ${lines:#*/} && ret=0
    \\      return ret
    \\      ;;
    \\    menu)
    \\      (($#lines > 1)) && compstate[insert]=menu
    \\      _describe -V lorebin lines -U
    \\      ;;
    \\    *) _describe -V lorebin lines ;;
    \\  esac
    \\}
    \\compdef _lorebin lorebin
    \\
;

const fish_script =
    \\function __lorebin_complete
    \\    set -l lines (command lorebin completion fish --line (commandline -cp | string collect) 2>/dev/null)
    \\    set -l mode "$lines[1]"
    \\    set -e lines[1]
    \\    if test "$mode" = dirs
    \\        __fish_complete_directories (commandline -ct)
    \\    else if set -q lines[1]
    \\        printf '%s\n' $lines
    \\    end
    \\end
    \\complete -c lorebin -f -k -a '(__lorebin_complete)'
    \\
;

test "a partly typed line keeps quoted words together and marks where the shell inserts text" {
    const testing = std.testing;
    var scratch = std.heap.ArenaAllocator.init(testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const cases = [_]struct { Str, []const Str, Word }{
        .{ "lorebin ", &.{}, .{} },
        .{ "A=1 lorebin show  x", &.{"show"}, .{ .text = "x" } },
        .{ "lorebin add 'two words' \"a\\\" b\" --ty", &.{ "add", "two words", "a\" b" }, .{ .text = "--ty" } },
        .{ "lorebin edit x --append \"Next s", &.{ "edit", "x", "--append" }, .{ .text = "Next s", .quote = .double } },
        .{ "lorebin list --tag Next\\ s", &.{ "list", "--tag" }, .{ .text = "Next s" } },
        .{ "lorebin list --tag area:c", &.{ "list", "--tag" }, .{ .text = "area:c", .cut = 5 } },
    };
    for (cases) |case| {
        const line = try Line.parse(arena, case[0]);
        try testing.expectEqualDeep(case[1], line.words);
        try testing.expectEqualDeep(case[2], line.word);
    }
}

test "bash receives quoted text and keeps the typed word when several titles match" {
    const testing = std.testing;
    var scratch = std.heap.ArenaAllocator.init(testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const values = [_]Candidate{ .{ .value = "area:$(id)" }, .{ .value = "area:cli tool" }, .{ .value = "other" } };
    const plain = try (Word{ .text = "area:", .cut = 5 }).insertion(arena, .{ .items = &values });
    try testing.expectEqual(2, plain.items.len);
    try testing.expectEqualStrings("\\$\\(id\\)", plain.items[0].value);
    try testing.expectEqualStrings("cli\\ tool", plain.items[1].value);
    const quoted = try (Word{ .text = "area:", .quote = .double }).insertion(arena, .{ .items = &values });
    try testing.expectEqual(1, quoted.items.len);
    try testing.expectEqualStrings("area:cli tool", quoted.items[0].value);
    const same = [_]Candidate{ .{ .value = "b12" }, .{ .value = "b7x" } };
    const menu = try (Word{ .text = "flags" }).insertion(arena, .{ .mode = .menu, .items = &same });
    try testing.expectEqualStrings(" ", menu.items[2].value);
    const single = try (Word{ .text = "flags" }).insertion(arena, .{ .mode = .menu, .items = same[0..1] });
    try testing.expectEqual(1, single.items.len);
}

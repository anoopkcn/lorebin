const std = @import("std");
const lorebin = @import("lorebin");
const Output = @import("Output.zig");
const List = Output.List;
const terminal = Output.terminal;
const arguments = @import("arguments.zig");
const Args = arguments.Args;
const Io = std.Io;
const Dir = Io.Dir;
const mem = std.mem;
const Str = []const u8;
const Env = std.process.Environ.Map;
const windows = @import("builtin").os.tag == .windows;
const separators = if (windows) "/\\" else "/";
const skill_path = [_]Str{ "skills", "lorebin", "SKILL.md" };
const Json = std.json.Value;
const settings_limit = 1024 * 1024;
const owner = "lorebin";

const stub = @embedFile("skill.md");
pub const guide: Str = @embedFile("guide.md");

pub const Agent = enum { codex, claude, pi, antigravity, opencode };
pub const Action = enum { setup, status, remove };
pub const Options = struct {
    root: ?Str,
    project: bool = false,
    agents: std.EnumSet(Agent) = .empty,
    dry_run: bool = false,
    hook: bool = true,
};

const Location = struct {
    agents: []const Agent,
    directory: Str,
    override: ?Str = null,
};

const personal = [_]Location{
    .{ .agents = &.{ .codex, .pi, .opencode }, .directory = ".agents" },
    .{ .agents = &.{.claude}, .directory = ".claude", .override = "CLAUDE_CONFIG_DIR" },
    .{ .agents = &.{.antigravity}, .directory = ".gemini/config" },
};
const project = [_]Location{
    .{ .agents = &.{ .codex, .pi, .antigravity, .opencode }, .directory = ".agents" },
    .{ .agents = &.{.claude}, .directory = ".claude" },
};

const Hook = struct {
    agent: Agent,
    personal: Str,
    project: Str,
    override: ?Str = null,
    file: Str = "hooks.json",
    command: Str = "lorebin skill --hook 2>/dev/null || true",
    windows: ?Str = null,
    status: ?Str = null,
    named: bool = false,
};
const hooks = [_]Hook{
    .{ .agent = .claude, .personal = ".claude", .project = ".claude", .override = "CLAUDE_CONFIG_DIR", .file = "settings.json" },
    .{ .agent = .codex, .personal = ".codex", .project = ".codex", .override = "CODEX_HOME", .windows = "lorebin skill --hook", .status = "Checking for Lorebin records" },
    .{ .agent = .antigravity, .personal = ".gemini/config", .project = ".agents", .command = "lorebin skill --hook --agent antigravity", .named = true },
};

const State = enum { missing, current, outdated, unsafe };
const Change = enum { none, install, upgrade, remove, conflict };
const Step = struct {
    agents: []const Agent,
    path: Str,
    state: State,
    change: Change,
    hook: bool = false,
};

const Report = struct {
    action: Action,
    project: bool,
    dry_run: bool,
    conflict: bool,
    steps: []const Step,

    fn changeLabel(report: Report, comptime action: Str, completed: Str) struct { Str, Io.Terminal.Color } {
        if (report.conflict) return .{ "skipped", .dim };
        if (report.dry_run) return .{ "would " ++ action, .yellow };
        return .{ completed, .green };
    }

    pub fn print(report: Report, arena: mem.Allocator, list: *List) !void {
        if (report.conflict) {
            try terminal.line(list.term, .red, "No changes made.", .{});
        } else if (report.dry_run) {
            try terminal.line(list.term, .yellow, "Dry run.", .{});
        }
        list.key_width = 0;
        const names = try arena.alloc(Str, report.steps.len);
        for (report.steps, names) |step, *name| {
            var agents: [std.enums.values(Agent).len]Str = undefined;
            for (step.agents, 0..) |agent, i| agents[i] = @tagName(agent);
            name.* = try mem.concat(arena, u8, &.{ try mem.join(arena, ",", agents[0..step.agents.len]), if (step.hook) " hook" else "" });
            list.measure(name.*);
        }
        var blocked = false;
        var review = false;
        for (report.steps, names) |step, name| {
            if (step.hook and step.change == .conflict) blocked = true;
            if (step.hook and (step.change == .install or step.change == .upgrade) and step.agents[0] == .codex) review = true;
            const label: Str, const color: Io.Terminal.Color = switch (step.change) {
                .none => .{ @tagName(step.state), switch (step.state) {
                    .current => .green,
                    .missing, .outdated => .yellow,
                    .unsafe => .red,
                } },
                .conflict => .{ if (step.hook) "unsupported file" else "unsafe path", .red },
                .install => report.changeLabel("install", "installed"),
                .upgrade => report.changeLabel("upgrade", "upgraded"),
                .remove => report.changeLabel("remove", "removed"),
            };
            try list.item(name, label, color, step.path);
        }
        if (blocked) try terminal.line(list.term, .yellow, "Lorebin only adds a hook to a regular file that holds a JSON object. Pass --no-hook to leave it alone.", .{});
        if (review and !report.conflict and !report.dry_run) try terminal.line(list.term, .yellow, "Codex skips a new or changed hook until you approve it. Start Codex and review it with /hooks.", .{});
    }
};

fn setting(env: *const Env, key: Str) ?Str {
    const value = env.get(key) orelse return null;
    return if (value.len > 0) value else null;
}

fn exists(io: Io, path: Str, executable: bool) bool {
    Dir.cwd().access(io, path, .{ .execute = executable }) catch return false;
    return true;
}

fn detected(init: std.process.Init, home: ?Str, agent: Agent) !bool {
    const env = init.environ_map;
    const arena = init.arena.allocator();
    const variable: ?Str = switch (agent) {
        .codex => "CODEX_HOME",
        .claude => "CLAUDE_CONFIG_DIR",
        .pi => "PI_CODING_AGENT_DIR",
        .antigravity => null,
        .opencode => "OPENCODE_CONFIG_DIR",
    };
    if (variable) |key| if (setting(env, key) != null) return true;
    const dirs: []const Str = switch (agent) {
        .codex => &.{".codex"},
        .claude => &.{".claude"},
        .pi => &.{".pi/agent"},
        .antigravity => &.{ ".gemini/antigravity", ".gemini/antigravity-cli", ".gemini/config" },
        .opencode => &.{ ".config/opencode", ".local/share/opencode" },
    };
    if (home) |base| for (dirs) |dir| {
        if (exists(init.io, try Dir.path.join(arena, &.{ base, dir }), false)) return true;
    };
    var paths = mem.tokenizeScalar(u8, env.get("PATH") orelse "", Dir.path.delimiter);
    while (paths.next()) |path| {
        if (try onPath(init, path, @tagName(agent))) return true;
        if (agent == .antigravity and try onPath(init, path, "agy")) return true;
    }
    return false;
}

fn onPath(init: std.process.Init, path: Str, name: Str) !bool {
    const arena = init.arena.allocator();
    const base = try Dir.path.join(arena, &.{ path, name });
    if (!windows) return exists(init.io, base, true);
    for ([_]Str{ ".exe", ".cmd", ".bat", ".com" }) |ext| {
        if (exists(init.io, try mem.concat(arena, u8, &.{ base, ext }), false)) return true;
    }
    return false;
}

fn projectRoot(arena: mem.Allocator, io: Io, root: ?Str) !Str {
    const cwd = try Dir.cwd().realPathFileAlloc(io, root orelse ".", arena);
    if (root != null) return cwd;
    var path: Str = cwd;
    while (true) {
        for ([_]Str{ ".lorebin", ".git" }) |marker| {
            if (exists(io, try Dir.path.join(arena, &.{ path, marker }), false)) return path;
        }
        path = Dir.path.dirname(path) orelse return cwd;
    }
}

pub fn manage(init: std.process.Init, action: Action, options: Options) !Report {
    const arena = init.arena.allocator();
    const home = setting(init.environ_map, "HOME") orelse if (windows) setting(init.environ_map, "USERPROFILE") else null;
    const base = if (options.project) try projectRoot(arena, init.io, options.root) else home;
    var agents = options.agents;
    var guessed = false;
    if (agents.count() == 0) {
        if (action == .setup) {
            for (std.enums.values(Agent)) |agent| {
                if (try detected(init, home, agent)) agents.insert(agent);
            }
            guessed = agents.count() == 0;
            if (guessed) agents.insert(.codex);
        } else agents = .full;
    }

    var steps: std.ArrayList(Step) = .empty;
    var conflict = false;
    const locations: []const Location = if (options.project) &project else &personal;
    locations_loop: for (locations) |loc| {
        if (agents.intersectWith(.initMany(loc.agents)).count() == 0) continue;
        const custom = if (loc.override) |key| setting(init.environ_map, key) else null;
        const config = custom orelse try Dir.path.join(arena, &.{ base orelse return error.MissingHome, loc.directory });
        const path = try Dir.path.join(arena, &([_]Str{config} ++ skill_path));
        for (steps.items) |*step| {
            if (mem.eql(u8, step.path, path)) {
                step.agents = try mem.concat(arena, Agent, &.{ step.agents, loc.agents });
                continue :locations_loop;
            }
        }
        const state = try probe(arena, init.io, base, path, null);
        try steps.append(arena, .{ .agents = loc.agents, .path = path, .state = state, .change = decide(action, state) });
    }
    if (options.hook and !guessed) for (&hooks) |*hook| {
        if (!agents.contains(hook.agent)) continue;
        const custom = if (options.project) null else if (hook.override) |key| setting(init.environ_map, key) else null;
        const directory = if (options.project) hook.project else hook.personal;
        const config = custom orelse try Dir.path.join(arena, &.{ base orelse return error.MissingHome, directory });
        const path = try Dir.path.join(arena, &.{ config, hook.file });
        const state = try probe(arena, init.io, base, path, hook);
        try steps.append(arena, .{ .agents = (&hook.agent)[0..1], .path = path, .state = state, .change = decide(action, state), .hook = true });
    };
    for (steps.items) |step| {
        if (step.change == .conflict) conflict = true;
    }
    if (!conflict and !options.dry_run) for (steps.items) |step| {
        const hook = if (step.hook) for (&hooks) |*hook| {
            if (hook.agent == step.agents[0]) break hook;
        } else unreachable else null;
        if (step.change != .none) _ = try visit(arena, init.io, base, step.path, hook, step.change);
    };
    return .{ .action = action, .project = options.project, .dry_run = options.dry_run, .conflict = conflict, .steps = steps.items };
}

fn probe(arena: mem.Allocator, io: Io, base: ?Str, path: Str, hook: ?*const Hook) !State {
    return visit(arena, io, base, path, hook, .none) catch |err| switch (err) {
        error.FileNotFound => State.missing,
        error.NotDir, error.SymLinkLoop => State.unsafe,
        else => return err,
    };
}

fn decide(action: Action, state: State) Change {
    return switch (action) {
        .status => .none,
        .setup => switch (state) {
            .missing => .install,
            .current => .none,
            .outdated => .upgrade,
            .unsafe => .conflict,
        },
        .remove => switch (state) {
            .missing => .none,
            .current, .outdated => .remove,
            .unsafe => .conflict,
        },
    };
}

fn child(io: Io, parent: Dir, name: Str, create: bool) !Dir {
    if (create) parent.createDir(io, name, .default_dir) catch |err| {
        if (err != error.PathAlreadyExists) return err;
    };
    return parent.openDir(io, name, .{ .follow_symlinks = false });
}

fn inspect(io: Io, dir: Dir) !State {
    const stat = dir.statFile(io, "SKILL.md", .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => return .missing,
        else => return err,
    };
    if (stat.kind != .file) return .unsafe;
    if (stat.size != stub.len) return .outdated;
    var buf: [stub.len]u8 = undefined;
    const file = try dir.openFile(io, "SKILL.md", .{ .follow_symlinks = false });
    defer file.close(io);
    const n = try file.readPositionalAll(io, &buf, 0);
    return if (mem.eql(u8, buf[0..n], stub)) .current else .outdated;
}

fn openConfig(io: Io, base: ?Str, config: Str, create: bool) !Dir {
    const root = mem.trimEnd(u8, base orelse "", separators);
    const tail = mem.cutPrefix(u8, config, root) orelse "";
    if (base != null and tail.len != 0 and Dir.path.isSep(tail[0])) {
        var dir = try Dir.cwd().openDir(io, base.?, .{});
        errdefer dir.close(io);
        var parts = mem.tokenizeAny(u8, tail, separators);
        while (parts.next()) |part| {
            const next = try child(io, dir, part, create);
            dir.close(io);
            dir = next;
        }
        return dir;
    }
    if (create) try Dir.cwd().createDirPath(io, config);
    return Dir.cwd().openDir(io, config, .{ .follow_symlinks = false });
}

fn visit(arena: mem.Allocator, io: Io, base: ?Str, path: Str, hook: ?*const Hook, change: Change) !State {
    const create = change == .install;
    if (hook) |spec| {
        const config = try openConfig(io, base, Dir.path.dirname(path) orelse return error.BadPathName, create);
        defer config.close(io);
        return configure(arena, io, config, Dir.path.basename(path), spec, change);
    }
    var config_path = path;
    for (skill_path) |_| config_path = Dir.path.dirname(config_path) orelse return error.BadPathName;
    const config = try openConfig(io, base, config_path, create);
    defer config.close(io);
    const parent = try child(io, config, "skills", create);
    defer parent.close(io);
    const dir = try child(io, parent, "lorebin", create);
    defer dir.close(io);
    const state = try inspect(io, dir);
    switch (change) {
        .none => return state,
        .install, .upgrade => {
            var file = try dir.createFileAtomic(io, "SKILL.md", .{ .replace = true });
            defer file.deinit(io);
            try file.file.writeStreamingAll(io, stub);
            try file.replace(io);
        },
        .remove => {
            try dir.deleteFile(io, "SKILL.md");
            parent.deleteDir(io, "lorebin") catch |err| if (err != error.DirNotEmpty) return err;
        },
        .conflict => unreachable,
    }
    return state;
}

fn runs(entry: Json) bool {
    const command = if (entry == .object) entry.object.get("command") orelse return false else return false;
    if (command != .string) return false;
    return mem.startsWith(u8, command.string, "lorebin skill --hook") or mem.startsWith(u8, command.string, "lorebin skill hook");
}

fn configure(arena: mem.Allocator, io: Io, config: Dir, name: Str, hook: *const Hook, change: Change) !State {
    var root: Json = .{ .object = .empty };
    var permissions: Io.File.Permissions = .default_file;
    const present = if (config.statFile(io, name, .{ .follow_symlinks = false })) |stat| present: {
        if (stat.kind != .file or stat.size > settings_limit) return .unsafe;
        const file = try config.openFile(io, name, .{ .follow_symlinks = false });
        defer file.close(io);
        const buf = try arena.alloc(u8, stat.size + 1);
        const n = try file.readPositionalAll(io, buf, 0);
        if (n != stat.size) return error.SkillChanged;
        if (mem.trim(u8, buf[0..n], " \t\r\n").len != 0) {
            root = std.json.parseFromSliceLeaky(Json, arena, buf[0..n], .{ .parse_numbers = false }) catch |err| switch (err) {
                error.OutOfMemory => return err,
                else => return .unsafe,
            };
        }
        permissions = stat.permissions;
        break :present true;
    } else |err| switch (err) {
        error.FileNotFound => false,
        else => return err,
    };
    if (root != .object) return .unsafe;
    var entry: std.json.ObjectMap = .empty;
    try entry.put(arena, "type", .{ .string = "command" });
    try entry.put(arena, "command", .{ .string = hook.command });
    if (hook.windows) |command| try entry.put(arena, "commandWindows", .{ .string = command });
    if (hook.status) |message| {
        try entry.put(arena, "timeout", .{ .number_string = "5" });
        try entry.put(arena, "statusMessage", .{ .string = message });
    }
    var entries: std.json.Array = .init(arena);
    try entries.append(.{ .object = entry });
    var group: std.json.ObjectMap = .empty;
    try group.put(arena, if (hook.named) "SessionStart" else "hooks", .{ .array = entries });
    const wanted: Json = .{ .object = if (hook.named) group else entry };
    var found: ?struct { usize, usize } = null;
    var installed: ?Json = null;
    if (hook.named) {
        installed = root.object.get(owner);
    } else if (root.object.get("hooks")) |events| {
        if (events != .object) return .unsafe;
        if (events.object.get("SessionStart")) |groups| {
            if (groups != .array) return .unsafe;
            groups_loop: for (groups.array.items, 0..) |item, i| {
                const commands = if (item == .object) item.object.get("hooks") orelse continue else continue;
                if (commands != .array) continue;
                for (commands.array.items, 0..) |command, j| {
                    if (!runs(command)) continue;
                    found = .{ i, j };
                    installed = command;
                    break :groups_loop;
                }
            }
        }
    }
    const state: State = if (installed) |value|
        if (mem.eql(u8, try std.json.Stringify.valueAlloc(arena, value, .{}), try std.json.Stringify.valueAlloc(arena, wanted, .{}))) .current else .outdated
    else
        .missing;
    switch (change) {
        .none => return state,
        .install, .upgrade => if (hook.named) {
            try root.object.put(arena, owner, wanted);
        } else if (found) |slot| {
            const i, const j = slot;
            root.object.getPtr("hooks").?.object.getPtr("SessionStart").?.array.items[i].object.getPtr("hooks").?.array.items[j] = wanted;
        } else {
            const events = try root.object.getOrPutValue(arena, "hooks", .{ .object = .empty });
            const groups = try events.value_ptr.object.getOrPutValue(arena, "SessionStart", .{ .array = .init(arena) });
            try groups.value_ptr.array.append(.{ .object = group });
        },
        .remove => {
            if (hook.named) {
                _ = root.object.orderedRemove(owner);
            } else {
                const i, const j = found orelse return error.SkillChanged;
                const events = &root.object.getPtr("hooks").?.object;
                const groups = &events.getPtr("SessionStart").?.array;
                const commands = &groups.items[i].object.getPtr("hooks").?.array;
                _ = commands.orderedRemove(j);
                if (commands.items.len == 0) _ = groups.orderedRemove(i);
                if (groups.items.len == 0) _ = events.orderedRemove("SessionStart");
                if (events.count() == 0) _ = root.object.orderedRemove("hooks");
            }
            if (root.object.count() == 0) {
                try config.deleteFile(io, name);
                return state;
            }
        },
        .conflict => unreachable,
    }
    const text = try std.json.Stringify.valueAlloc(arena, root, .{ .whitespace = .indent_2 });
    var file = try config.createFileAtomic(io, name, .{ .replace = present, .permissions = permissions });
    defer file.deinit(io);
    try file.file.writeStreamingAll(io, text);
    try file.file.writeStreamingAll(io, "\n");
    if (present) try file.replace(io) else try file.link(io);
    return state;
}

fn waiting(init: std.process.Init, path: Str) !Str {
    const arena = init.arena.allocator();
    try init.environ_map.put("LOREBIN_READ_ONLY", "1");
    var p = try lorebin.storage.Project.openUnchecked(arena, init.io, path, false);
    defer p.close();
    p.observing = true;
    const state = try lorebin.storage.State.open(p);
    defer state.close();
    if (try state.setting("url") != null or try state.setting("hosted") != null) return "";
    const registry = try lorebin.storage.Registry.open(init, p, false, null);
    defer registry.close();
    const counts = try lorebin.storage.Suggestion.counts(registry, p.id);
    const answers = try lorebin.storage.Suggestion.countNewAnswers(registry, state);
    if (counts.inbox + counts.requests + answers == 0) return "";
    const review = if (counts.inbox == 0) "" else try arena.print(" {d} suggestion{s} waiting for review.", .{ counts.inbox, if (counts.inbox == 1) "" else "s" });
    const reply = if (counts.requests == 0) "" else try arena.print(" {d} sent suggestion{s} waiting for a reply.", .{ counts.requests, if (counts.requests == 1) "" else "s" });
    const answered = if (answers == 0) "" else if (answers == 1) " 1 sent suggestion has an answer." else try arena.print(" {d} sent suggestions have an answer.", .{answers});
    return mem.concat(arena, u8, &.{ review, reply, answered, " Check lorebin list --needs-me and tell the user." });
}

pub fn notice(init: std.process.Init, agent: ?Agent) !Str {
    const arena = init.arena.allocator();
    const io = init.io;
    const structured = agent == .antigravity;
    var start: Str = ".";
    if (structured and !try Io.File.stdin().isTty(io)) {
        var stdin = Io.File.stdin().readerStreaming(io, &.{});
        const input = try stdin.interface.allocRemaining(arena, .limited(settings_limit));
        const Session = struct { cwd: Str = "." };
        if (std.json.parseFromSliceLeaky(Session, arena, input, .{ .ignore_unknown_fields = true })) |session| start = session.cwd else |_| {}
    }
    var path: Str = try Dir.cwd().realPathFileAlloc(io, start, arena);
    while (!exists(io, try Dir.path.join(arena, &.{ path, ".lorebin" }), false)) {
        path = Dir.path.dirname(path) orelse return if (structured) "{}\n" else "";
    }
    if (!exists(io, try Dir.path.join(arena, &.{ path, ".lorebin", "id" }), false)) return if (structured) "{}\n" else "";
    const text = try mem.concat(arena, u8, &.{
        "This project has a .lorebin directory, so load the lorebin skill for bugs, patch reviews and substantial changes, and before running any lorebin command. " ++
            "Run lorebin context with the reported symptom before reading code. " ++
            "Before changing behavior, run lorebin recall --type rule with the area being changed. " ++
            "Follow the rules that apply, or ask the user before departing from one. " ++
            "Skip these steps only for edits that do not change behavior, such as typos.",
        waiting(init, path) catch "",
    });
    if (!structured) return mem.concat(arena, u8, &.{ text, "\n" });
    const steps = [_]struct { systemMessage: struct { systemMessage: Str } }{.{ .systemMessage = .{ .systemMessage = text } }};
    return mem.concat(arena, u8, &.{ try std.json.Stringify.valueAlloc(arena, .{ .injectSteps = &steps }, .{}), "\n" });
}

pub fn run(init: std.process.Init, args: *Args, root: ?Str, out: Output) !void {
    const action = try args.action(enum { show, setup, remove, status, hook }, .show);
    if (action == .hook or action == .show) {
        const agent = if (action == .hook) try args.once("--agent") else null;
        const reader = if (agent) |name| std.meta.stringToEnum(Agent, name) orelse return error.InvalidInput else null;
        try args.done();
        const text = if (action == .hook) try notice(init, reader) else guide;
        return if (out.json) out.result(text) else out.term.writer.writeAll(text);
    }
    var options: Options = .{ .root = root };
    options.project = args.remove("--project") != null;
    options.dry_run = args.remove("--dry-run") != null;
    options.hook = args.remove("--no-hook") == null;
    while (try args.option("--agent")) |name| {
        options.agents.insert(std.meta.stringToEnum(Agent, name) orelse return error.InvalidInput);
    }
    try args.done();
    if ((root != null and !options.project) or (options.dry_run and action == .status)) return error.InvalidInput;

    const report = try manage(init, std.meta.stringToEnum(Action, @tagName(action)).?, options);
    try out.render(init.arena.allocator(), report);
    if (report.conflict) return error.SkillConflict;
}

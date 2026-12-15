const std = @import("std");
const List = @import("List.zig");
const terminal = @import("terminal.zig");
const Io = std.Io;
const Dir = Io.Dir;
const mem = std.mem;
const Str = []const u8;
const Env = std.process.Environ.Map;
const windows = @import("builtin").os.tag == .windows;
const separators = if (windows) "/\\" else "/";
const skill_path = [_]Str{ "skills", "lorebin", "SKILL.md" };

const skill = mem.cut(u8, @embedFile("skill.md"), "\n---\n") orelse @compileError("Missing skill front matter");
pub const guide = mem.trimStart(u8, skill[1], "\n");
pub const topics = [_]Str{ "records", "handoff", "suggestions", "connections", "query" };

pub fn topic(name: Str) ?Str {
    inline for (topics) |key| {
        if (mem.eql(u8, name, key)) return @embedFile(key ++ ".md");
    }
    return null;
}

const legacy_stubs = [_]Str{ @embedFile("stub-v0.md"), @embedFile("stub-v1.md"), @embedFile("stub-v2.md") };
const stub = skill[0] ++ "\n" ++
    \\metadata:
    \\  lorebin-stub: "3"
    \\---
    \\
    \\Follow the guide from `lorebin skill show`. Reuse it for the same version.
    \\
    \\Use `lorebin help COMMAND` for syntax.
    \\
;
const max_stub_len = blk: {
    var len: usize = stub.len;
    for (legacy_stubs) |old| len = @max(len, old.len);
    break :blk len;
};

pub const Agent = enum { codex, claude, pi, antigravity, opencode };
pub const Action = enum { setup, status, remove };
pub const Options = struct {
    root: ?Str,
    project: bool = false,
    agents: std.EnumSet(Agent) = .empty,
    dry_run: bool = false,
    force: bool = false,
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

const State = enum { missing, current, outdated, unmanaged, unsafe };
const Change = enum { none, install, upgrade, replace, remove, conflict };
const Step = struct {
    agents: []const Agent,
    path: Str,
    state: State,
    change: Change,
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

    pub fn print(report: Report, output: List) !void {
        var list = output;
        if (report.conflict) {
            try terminal.line(list.term, .red, "No changes made.", .{});
        } else if (report.dry_run) {
            try terminal.line(list.term, .yellow, "Dry run.", .{});
        }
        list.key_width = 0;
        for (report.steps) |step| {
            var width = step.agents.len - 1;
            for (step.agents) |agent| width += @tagName(agent).len;
            list.key_width = @max(list.key_width, width);
        }
        for (report.steps) |step| {
            var buffer: [64]u8 = undefined;
            var names = Io.Writer.fixed(&buffer);
            for (step.agents, 0..) |agent, i| {
                if (i != 0) try names.writeByte(',');
                try names.writeAll(@tagName(agent));
            }
            const label: Str, const color: Io.Terminal.Color = switch (step.change) {
                .none => .{ @tagName(step.state), switch (step.state) {
                    .current => .green,
                    .missing, .outdated, .unmanaged => .yellow,
                    .unsafe => .red,
                } },
                .conflict => .{ if (step.state == .unsafe) "unsafe path" else "unmanaged file", .red },
                .install => report.changeLabel("install", "installed"),
                .upgrade => report.changeLabel("upgrade", "upgraded"),
                .replace => report.changeLabel("replace", "replaced"),
                .remove => report.changeLabel("remove", "removed"),
            };
            try list.item(names.buffered(), label, color, step.path);
        }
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
    if (agents.count() == 0) {
        if (action == .setup) {
            for (std.enums.values(Agent)) |agent| {
                if (try detected(init, home, agent)) agents.insert(agent);
            }
            if (agents.count() == 0) agents.insert(.codex);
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
        const state = visit(init.io, base, path, .none) catch |err| switch (err) {
            error.FileNotFound => State.missing,
            error.NotDir, error.SymLinkLoop => State.unsafe,
            else => return err,
        };
        const change: Change = switch (action) {
            .status => .none,
            .setup => switch (state) {
                .missing => .install,
                .current => .none,
                .outdated => .upgrade,
                .unmanaged => if (options.force) .replace else .conflict,
                .unsafe => .conflict,
            },
            .remove => switch (state) {
                .missing => .none,
                .current, .outdated => .remove,
                .unmanaged, .unsafe => .conflict,
            },
        };
        if (change == .conflict) conflict = true;
        try steps.append(arena, .{ .agents = loc.agents, .path = path, .state = state, .change = change });
    }
    if (!conflict and !options.dry_run) for (steps.items) |step| {
        if (step.change != .none) _ = try visit(init.io, base, step.path, step.change);
    };
    return .{ .action = action, .project = options.project, .dry_run = options.dry_run, .conflict = conflict, .steps = steps.items };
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
    for (legacy_stubs) |old| {
        if (stat.size == old.len) break;
    } else if (stat.size != stub.len) return .unmanaged;
    const file = try dir.openFile(io, "SKILL.md", .{ .follow_symlinks = false });
    defer file.close(io);
    var buf: [max_stub_len + 1]u8 = undefined;
    const n = try file.readPositionalAll(io, &buf, 0);
    if (mem.eql(u8, buf[0..n], stub)) return .current;
    for (legacy_stubs) |old| {
        if (mem.eql(u8, buf[0..n], old)) return .outdated;
    }
    return .unmanaged;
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

fn visit(io: Io, base: ?Str, path: Str, change: Change) !State {
    const create = change == .install;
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
        .install, .upgrade, .replace => {
            const expected: State = switch (change) {
                .install => .missing,
                .upgrade => .outdated,
                .replace => .unmanaged,
                else => unreachable,
            };
            if (state != expected) return error.SkillChanged;
            const replace = change != .install;
            var file = try dir.createFileAtomic(io, "SKILL.md", .{ .replace = replace });
            defer file.deinit(io);
            try file.file.writeStreamingAll(io, stub);
            if (replace) try file.replace(io) else try file.link(io);
        },
        .remove => {
            if (state != .current and state != .outdated) return error.SkillChanged;
            try dir.deleteFile(io, "SKILL.md");
            parent.deleteDir(io, "lorebin") catch |err| if (err != error.DirNotEmpty) return err;
        },
        .conflict => unreachable,
    }
    return state;
}

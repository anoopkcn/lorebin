//! Install a small pointer to the guide so upgrades take effect with the binary.
const std = @import("std");
const Io = std.Io;
const Dir = Io.Dir;
const mem = std.mem;
const Str = []const u8;
const Env = std.process.Environ.Map;

pub const guide: Str = @embedFile("skill.md");
const header_end = (mem.find(u8, guide, "\n---\n") orelse @compileError("Missing skill front matter")) + "\n---\n".len;
const stub = guide[0..header_end] ++
    "\n<!-- Managed by lorebin skill setup. -->\n\nRun `lorebin skill show` and follow the instructions it prints.\n";

/// Names accepted by --agent.
pub const Agent = enum { codex, claude, pi, antigravity, hermes, opencode };
/// Operations on the installed skill files.
pub const Action = enum { setup, status, remove };
/// An empty selection enables detection for setup and lists every location otherwise.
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
    .{ .agents = &.{.hermes}, .directory = ".hermes", .override = "HERMES_HOME" },
};
const project = [_]Location{
    .{ .agents = &.{ .codex, .pi, .antigravity, .hermes, .opencode }, .directory = ".agents" },
    .{ .agents = &.{.claude}, .directory = ".claude" },
};

const State = enum { missing, managed, unmanaged, unsafe };
const Change = enum { none, install, replace, remove, conflict };
const Step = struct {
    agents: []const Agent,
    path: Str,
    state: State,
    change: Change,

    fn label(step: Step, report: Report) Str {
        if (step.change == .none) return @tagName(step.state);
        if (step.change == .conflict) return if (step.state == .unsafe) "unsafe path" else "unmanaged file";
        if (report.conflict) return "skipped";
        return switch (step.change) {
            .install => if (report.dry_run) "would install" else "installed",
            .replace => if (report.dry_run) "would replace" else "replaced",
            .remove => if (report.dry_run) "would remove" else "removed",
            .none, .conflict => unreachable,
        };
    }
};

const Report = struct {
    action: Action,
    project: bool,
    dry_run: bool,
    conflict: bool,
    steps: []const Step,

    /// Lists every agent that shares a path and flags plans that cannot be applied.
    pub fn print(report: Report, writer: *Io.Writer) !void {
        if (report.conflict) try writer.writeAll("No changes made.\n") else if (report.dry_run) try writer.writeAll("Dry run.\n");
        for (report.steps) |step| {
            for (step.agents, 0..) |agent, i| {
                if (i != 0) try writer.writeByte(',');
                try writer.writeAll(@tagName(agent));
            }
            try writer.print("  {s}  {s}\n", .{ step.label(report), step.path });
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
        .hermes => "HERMES_HOME",
        .opencode => "OPENCODE_CONFIG_DIR",
    };
    if (variable) |key| if (setting(env, key) != null) return true;
    const dirs: []const Str = switch (agent) {
        .codex => &.{".codex"},
        .claude => &.{".claude"},
        .pi => &.{".pi/agent"},
        .antigravity => &.{ ".gemini/antigravity", ".gemini/antigravity-cli", ".gemini/config" },
        .hermes => &.{".hermes"},
        .opencode => &.{ ".config/opencode", ".local/share/opencode" },
    };
    if (home) |base| for (dirs) |dir| {
        if (exists(init.io, try Dir.path.join(arena, &.{ base, dir }), false)) return true;
    };
    var paths = mem.tokenizeScalar(u8, env.get("PATH") orelse "", ':');
    while (paths.next()) |path| {
        if (exists(init.io, try Dir.path.join(arena, &.{ path, @tagName(agent) }), true)) return true;
        if (agent == .antigravity and exists(init.io, try Dir.path.join(arena, &.{ path, "agy" }), true)) return true;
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

/// Checks all selected locations before applying any changes. Filesystem failures propagate.
pub fn manage(init: std.process.Init, action: Action, options: Options) !Report {
    const arena = init.arena.allocator();
    const home = setting(init.environ_map, "HOME");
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
        const path = try Dir.path.join(arena, &.{ config, skill_path });
        // Profile overrides can point more than one agent at the same file.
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
                .managed => .none,
                .unmanaged => if (options.force) .replace else .conflict,
                .unsafe => .conflict,
            },
            .remove => switch (state) {
                .missing => .none,
                .managed => .remove,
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
    if (stat.size != stub.len) return .unmanaged;
    const file = try dir.openFile(io, "SKILL.md", .{ .follow_symlinks = false });
    defer file.close(io);
    var buf: [stub.len + 1]u8 = undefined;
    const n = try file.readPositionalAll(io, &buf, 0);
    return if (mem.eql(u8, buf[0..n], stub)) .managed else .unmanaged;
}

const skill_path = "skills/lorebin/SKILL.md";

fn openConfig(io: Io, base: ?Str, config: Str, create: bool) !Dir {
    // Walk from the project or home directory so a symlink cannot redirect a write.
    const root = mem.trimEnd(u8, base orelse "", "/");
    const tail = mem.cutPrefix(u8, config, root) orelse "";
    if (base != null and mem.startsWith(u8, tail, "/")) {
        var dir = try Dir.cwd().openDir(io, base.?, .{});
        errdefer dir.close(io);
        var parts = mem.tokenizeScalar(u8, tail, '/');
        while (parts.next()) |part| {
            const next = try child(io, dir, part, create);
            dir.close(io);
            dir = next;
        }
        return dir;
    }
    // An explicit profile directory can live outside HOME.
    if (create) try Dir.cwd().createDirPath(io, config);
    return Dir.cwd().openDir(io, config, .{ .follow_symlinks = false });
}

fn visit(io: Io, base: ?Str, path: Str, change: Change) !State {
    const create = change == .install;
    const config = try openConfig(io, base, mem.cutSuffix(u8, path, "/" ++ skill_path).?, create);
    defer config.close(io);
    const parent = try child(io, config, "skills", create);
    defer parent.close(io);
    const dir = try child(io, parent, "lorebin", create);
    defer dir.close(io);
    const state = try inspect(io, dir);
    switch (change) {
        .none => return state,
        .install, .replace => {
            const replace = change == .replace;
            if (state != (if (replace) State.unmanaged else State.missing)) return error.SkillChanged;
            var file = try dir.createFileAtomic(io, "SKILL.md", .{ .replace = replace });
            defer file.deinit(io);
            try file.file.writeStreamingAll(io, stub);
            if (replace) try file.replace(io) else try file.link(io);
        },
        .remove => {
            if (state != .managed) return error.SkillChanged;
            try dir.deleteFile(io, "SKILL.md");
            parent.deleteDir(io, "lorebin") catch |err| if (err != error.DirNotEmpty) return err;
        },
        .conflict => unreachable,
    }
    return state;
}

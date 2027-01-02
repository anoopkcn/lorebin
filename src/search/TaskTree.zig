const TaskTree = @This();
const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const Catalog = @import("../storage/Catalog.zig");
const Project = @import("../storage/Project.zig");
const Record = @import("../model/Record.zig");
const Edge = @import("retrieval.zig").Edge;
const Index = @import("Index.zig");
const sync = @import("sync.zig");
const Str = []const u8;

pub const Match = struct {
    record: Record.Summary,
    depth: usize,
    via: ?Edge,
    repeated: bool,
};

matches: []const Match,
omitted: usize,

pub const Options = struct {
    root: ?Str = null,
    all: bool = false,
    effects: bool = false,
    depth: usize = std.math.maxInt(usize),
    limit: usize = std.math.maxInt(usize),
};

const Task = struct {
    record: Record.Summary,
    children: std.ArrayList(usize) = .empty,
    active: bool,
    has_parent: bool = false,
    seen: bool = false,
};

const Tasks = std.StringArrayHashMapUnmanaged(Task);

fn connect(arena: mem.Allocator, tasks: *Tasks, source: Str, target: Str, effects: bool) !void {
    const from = tasks.getIndex(source) orelse return;
    const to = tasks.getIndex(target) orelse return;
    if (!tasks.values()[from].active) return;
    const parent, const child = if (effects) .{ to, from } else .{ from, to };
    try tasks.values()[parent].children.append(arena, child);
    tasks.values()[child].has_parent = true;
}

fn indexed(db: *sql.sqlite3, arena: mem.Allocator, tasks: *Tasks, effects: bool) !void {
    const stmt = try sqlite.prepare(db,
        \\SELECT r.id, l.target FROM records r JOIN links l USING(doc)
        \\WHERE l.kind='REQUIRES' ORDER BY r.id, l.position
    );
    defer _ = sql.sqlite3_finalize(stmt);
    while (try sqlite.step(stmt)) {
        try connect(arena, tasks, try sqlite.column(stmt, 0), try sqlite.column(stmt, 1), effects);
    }
}

fn load(project: Project, options: Options) !Tasks {
    const arena = project.arena;
    var view: sync.Read = .{ .project = project };
    defer view.close();
    const records = try Index.listIn(&view, .{ .kind = .task, .descending = true });
    var tasks: Tasks = .empty;
    for (records) |record| {
        const open = mem.eql(u8, record.status.?, "OPEN");
        const selected = options.root != null and mem.eql(u8, options.root.?, record.id);
        const active = options.all or open or selected;
        if (!active and record.disposition == null) continue;
        try tasks.put(arena, record.id, .{ .record = record, .active = active });
    }
    if (options.root) |id| if (!tasks.contains(id)) return error.ExpectedTask;
    if (tasks.count() == 0) return tasks;
    view.run(void, indexed, .{ arena, &tasks, options.effects }) catch |err| {
        if (!sync.canFallback(err)) return err;
        for (tasks.values()) |*task| {
            task.has_parent = false;
            task.children.clearRetainingCapacity();
        }
        const catalog = try Catalog.load(project);
        for (catalog.records.values()) |rec| {
            for (rec.links) |link| {
                if (link.kind == .REQUIRES) try connect(arena, &tasks, rec.summary.id, link.target, options.effects);
            }
        }
    };
    return tasks;
}

pub fn read(project: Project, options: Options) !TaskTree {
    const arena = project.arena;
    const tasks = try load(project, options);
    var matches: std.ArrayList(Match) = .empty;
    for (tasks.values()) |*task| {
        if (options.root) |id| {
            if (!mem.eql(u8, task.record.id, id)) continue;
        } else if (!task.active or task.has_parent) continue;
        try matches.append(arena, .{ .record = task.record, .depth = 0, .via = null, .repeated = false });
        task.seen = true;
    }
    var pos: usize = 0;
    while (pos < matches.items.len) : (pos += 1) {
        const parent = matches.items[pos];
        if (parent.repeated or parent.depth == options.depth) continue;
        const id = parent.record.id;
        for (tasks.getPtr(id).?.children.items) |index| {
            const child = &tasks.values()[index];
            const edge: Edge = .{
                .source = if (options.effects) child.record.id else id,
                .relation = "requires",
                .target = if (options.effects) id else child.record.id,
            };
            try matches.append(arena, .{ .record = child.record, .depth = parent.depth + 1, .via = edge, .repeated = child.seen });
            child.seen = true;
        }
    }
    const shown = @min(matches.items.len, options.limit);
    return .{ .matches = matches.items[0..shown], .omitted = matches.items.len - shown };
}

const std = @import("std");
const Record = @import("Record.zig");
const Timeline = Record.Timeline;
const Action = Timeline.Action;
const Str = []const u8;
const Allocator = std.mem.Allocator;

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

pub fn legacyAction(arena: Allocator, value: Str) !Action {
    var json = try std.json.parseFromSliceLeaky(std.json.Value, arena, value, .{});
    if (json != .object or json.object.contains("statement")) return error.InvalidInput;
    const revision = json.object.get("revision") orelse return error.InvalidInput;
    _ = json.object.orderedRemove("revision");
    try json.object.put(arena, "statement", revision);
    const action = try Action.parse(arena, try std.json.Stringify.valueAlloc(arena, json, .{}));
    if (Record.Standing.protected(action.action) or eq(action.action, "metadata")) return error.InvalidInput;
    return action;
}

fn render(arena: Allocator, record: Record, actions: []const Action) !Str {
    var text: std.ArrayList(u8) = .empty;
    var start: usize = 0;
    var index: usize = 0;
    for (record.properties) |prop| {
        const old, const new = if (eq(prop.key, "DEPENDS-ON"))
            .{ prop.key, "REQUIRES" }
        else if (eq(prop.key, "ACTION")) blk: {
            const action = actions[index];
            index += 1;
            break :blk .{ prop.value, try action.encode(arena) };
        } else continue;
        const pos = @intFromPtr(old.ptr) - @intFromPtr(record.text.ptr);
        try text.appendSlice(arena, record.text[start..pos]);
        try text.appendSlice(arena, new);
        start = pos + old.len;
    }
    const body = @intFromPtr(record.sections[0].text.ptr) - @intFromPtr(record.text.ptr);
    try text.appendSlice(arena, record.text[start..body]);
    const nl: Str = if (std.mem.find(u8, record.text, "\r\n") != null) "\r\n" else "\n";
    for (actions[index..]) |action| {
        if (text.getLast() != '\n') try text.appendSlice(arena, nl);
        try text.appendSlice(arena, "- ACTION: ");
        try text.appendSlice(arena, try action.encode(arena));
        try text.appendSlice(arena, nl);
    }
    try text.appendSlice(arena, record.text[body..]);
    return text.items;
}

pub fn rebind(arena: Allocator, previous: Record, text: Str) !Record {
    const id = previous.summary.id;
    const updated = try Record.parseStored(arena, id, text, null);
    const actions = try arena.dupe(Action, updated.actions);
    for (actions) |*action| {
        if (action.statement.eql(previous.statement)) action.statement = updated.statement;
    }
    return Record.parseStored(arena, id, try render(arena, updated, actions), null);
}

fn importedClosure(arena: Allocator, id: Str, revision: Str, now: Str) !Action {
    var a = Action.event(try arena.print("import-{s}", .{id}), "close", .init(revision), .{ .at = now, .actor = "import" });
    try a.put(arena, "result", "unknown");
    try a.put(arena, "reason", "The task was closed before import. The original closure time and outcome are unknown.");
    return a;
}

pub fn convert(arena: Allocator, old: Record, content: Str, now: Str) !Record {
    const id = old.summary.id;
    var human = false;
    var closed = false;
    var actions: std.ArrayList(Action) = .empty;
    for (old.properties) |prop| {
        if (eq(prop.key, "REVIEW")) human = eq(prop.value, "human");
    }
    var publication: usize = 0;
    if (old.actions.len == 0 or !eq(old.actions[0].action, "create")) {
        try actions.append(arena, try Timeline.creation(arena, old, null));
    }
    for (old.actions) |action| {
        var a = action;
        if (eq(a.action, "create") and eq(a.id, "create")) a.id = id;
        if (a.publishes()) publication = actions.items.len;
        if (eq(a.action, "close")) {
            try a.put(arena, "result", "unknown");
            closed = true;
        } else if (eq(a.action, "review_passed") or (eq(a.action, "approve") and human)) {
            try a.put(arena, "result", "completed");
            closed = true;
        } else if (eq(a.action, "reopen")) {
            if (!closed) try actions.append(arena, try importedClosure(arena, id, a.statement.bytes, now));
            closed = false;
        }
        try actions.append(arena, a);
    }
    if (old.taskHasStatus("CLOSED") and !closed) {
        try actions.append(arena, try importedClosure(arena, id, content, now));
    }
    const provisional = try Record.parseStored(arena, id, try render(arena, old, actions.items), null);
    var published: Str = id;
    for (actions.items, 0..) |*a, i| {
        if (a.publishes()) published = a.id;
        const rev = a.statement.bytes;
        if (i == publication or (i > publication and eq(rev, content))) {
            a.statement = provisional.statement;
        } else {
            const key = try arena.print("{s}/{s}/{s}", .{ id, published, rev });
            a.statement = .init(try Record.revision(arena, key));
        }
    }
    return Record.parseStored(arena, id, try render(arena, old, actions.items), null);
}

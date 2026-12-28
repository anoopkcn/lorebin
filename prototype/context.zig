const std = @import("std");
const Store = @import("Store.zig");
const model = @import("model.zig");
const search = @import("search.zig");
const eq = @import("db").eq;
const Str = model.Str;
const Item = model.Item;

const Issue = struct { kind: Str, id: Str, detail: Str };
const Summary = struct { id: Str, title: Str, kind: model.Kind };
const Assessment = struct { claim: Str, standing: Str };
const State = struct {
    store: Store,
    query: model.Query,
    work: ?Store.Entry = null,
    queue: std.ArrayList(Str) = .empty,
    needs: std.ArrayList(Item) = .empty,
    effects: std.ArrayList(Summary) = .empty,
    issues: std.ArrayList(Issue) = .empty,
    assessments: std.ArrayList(Assessment) = .empty,
    checks: std.StringHashMapUnmanaged(bool) = .empty,

    fn enqueue(self: *State, id: Str) !void {
        for (self.queue.items) |other| if (eq(id, other)) return;
        try self.queue.append(self.store.arena, id);
    }

    fn issue(self: *State, kind: Str, id: Str, detail: Str) !void {
        for (self.issues.items) |other| {
            if (eq(kind, other.kind) and eq(id, other.id) and eq(detail, other.detail)) return;
        }
        try self.issues.append(self.store.arena, .{ .kind = kind, .id = id, .detail = detail });
    }

    fn scope(self: *State, files: []const Str) !void {
        for (files) |file| {
            const ids = try self.store.strings(
                \\SELECT a.id FROM active a JOIN files f ON f.id=a.id
                \\WHERE path=? AND (a.kind='decision' OR ?=1) ORDER BY a.id
            , .{ file, @as(i64, @intFromBool(self.work == null)) });
            for (ids) |id| {
                try self.enqueue(id);
                if (self.work == null) try self.affected(id);
            }
        }
    }

    fn check(self: *State, item: Item) !bool {
        if (self.checks.get(item.id)) |valid| return valid;
        const before = self.issues.items.len;
        for (item.conditions) |expected| {
            const key = std.mem.sliceTo(expected, '=');
            for (self.query.conditions) |actual| {
                if (!eq(key, std.mem.sliceTo(actual, '='))) continue;
                if (!eq(expected, actual)) try self.issue("changed_condition", item.id, expected);
                break;
            } else try self.issue("missing_condition", item.id, expected);
        }
        if (item.checkpoint != null or item.kind == .observation) {
            for (item.files) |file| {
                const hash = try model.fingerprint(self.store.arena, self.store.io, file);
                if (hash == null or try self.store.changed(item.id, file, hash.?)) try self.issue("changed_file", item.id, file);
            }
        }
        const valid = self.issues.items.len == before;
        try self.checks.put(self.store.arena, item.id, valid);
        return valid;
    }

    fn assess(self: *State, claim: Store.Entry) !void {
        var consistent = false;
        var contrary = false;
        var stale = false;
        var inconclusive = false;
        for (claim.item.links) |link| {
            if (link.kind != .evidence) continue;
            const observation = (try self.store.get(link.target)).?;
            const replaced = try self.store.number("SELECT 1 FROM replacements WHERE dst=?", .{link.target}) != null;
            if (observation.version > claim.version or replaced or !try self.check(observation.item)) {
                stale = true;
                try self.issue("stale_evidence", claim.item.id, link.target);
                continue;
            }
            switch (link.judgment orelse .inconclusive) {
                .consistent => consistent = true,
                .contrary => contrary = true,
                .inconclusive => inconclusive = true,
            }
        }
        const standing: Str = if (contrary and consistent) "mixed" else if (contrary) "contrary" else if (stale) "stale" else if (consistent) "supported" else if (inconclusive) "inconclusive" else "unassessed";
        if (contrary or (inconclusive and !consistent)) try self.issue(standing, claim.item.id, claim.item.title);
        try self.assessments.append(self.store.arena, .{ .claim = claim.item.id, .standing = standing });
    }

    fn inspect(self: *State, entry: Store.Entry) !void {
        const item = entry.item;
        const id = item.id;
        const s = self.store;
        const replacements = try s.strings("SELECT src FROM replacements WHERE dst=? ORDER BY src", .{id});
        for (replacements) |next| {
            try self.issue("superseded", id, next);
            try self.enqueue(next);
        }
        if (replacements.len != 0) return;
        if (item.kind == .decision and !item.approved) return self.issue("unapproved", id, item.title);
        if (self.work) |root| {
            if (entry.version > root.version and item.kind == .decision) try self.issue("new_decision", id, item.title);
        }
        if (self.work == null or !eq(self.work.?.item.id, id)) try self.needs.append(s.arena, item);
        const applicable = try self.check(item);
        if (item.kind == .claim) {
            if (applicable) {
                try self.assess(entry);
            } else {
                try self.assessments.append(s.arena, .{ .claim = id, .standing = "unknown" });
            }
        }
        for (item.links) |link| {
            switch (link.kind) {
                .supersedes, .conflicts_with => continue,
                .requires, .depends_on, .evidence => try self.enqueue(link.target),
            }
            const dependency = (try s.get(link.target)).?;
            if (link.kind == .requires and dependency.item.outcome != .completed) try self.issue("blocked", id, link.target);
            if (link.kind == .depends_on and dependency.version > entry.version) try self.issue("revised", id, link.target);
        }
        const conflicting = try s.strings(
            \\SELECT id FROM active WHERE id IN (SELECT dst FROM links WHERE src=?1 AND rel='conflicts_with'
            \\ UNION SELECT src FROM links WHERE dst=?1 AND rel='conflicts_with') ORDER BY id
        , .{id});
        try self.conflicts(id, conflicting);
        if (item.kind == .decision and item.subject != null) {
            const alternatives = try s.strings(
                \\SELECT id FROM active a WHERE kind='decision' AND data->>'subject'=? AND id!=?2
                \\AND (data->>'title'!=?3 OR data->>'text'!=?4)
                \\AND (NOT EXISTS (SELECT 1 FROM files WHERE id=a.id)
                \\ OR NOT EXISTS (SELECT 1 FROM files WHERE id=?2)
                \\ OR EXISTS (SELECT 1 FROM files x JOIN files y ON x.path=y.path WHERE x.id=a.id AND y.id=?2))
                \\ORDER BY id
            , .{ item.subject, id, item.title, item.text });
            try self.conflicts(id, alternatives);
        }
    }

    fn conflicts(self: *State, id: Str, ids: []const Str) !void {
        for (ids) |other| {
            if (std.mem.lessThan(u8, id, other)) try self.issue("conflict", id, other);
            try self.enqueue(other);
        }
    }

    fn affected(self: *State, id: Str) !void {
        const ids = try self.store.strings(
            \\WITH RECURSIVE impact(id) AS (SELECT ? UNION SELECT src FROM impact
            \\ JOIN links ON dst=impact.id JOIN active a ON a.id=src WHERE rel IN ('requires','depends_on','evidence'))
            \\SELECT id FROM impact WHERE id!=?1 ORDER BY id
        , .{id});
        next: for (ids) |key| {
            for (self.effects.items) |other| if (eq(key, other.id)) continue :next;
            try self.effects.append(self.store.arena, try summary(self.store, key));
        }
    }

    fn status(self: State, matches: []const search.Hit) Str {
        for (self.issues.items) |alert| if (eq(alert.kind, "blocked")) return "blocked";
        if (self.issues.items.len != 0) return "review";
        if (self.work) |root| {
            if (root.item.kind != .task) return "found";
            return if (root.item.outcome != .open) "closed" else "resume";
        }
        return if (matches.len == 0 and self.needs.items.len == 0) "no_match" else "found";
    }
};

fn summary(store: Store, id: Str) !Summary {
    const item = (try store.get(id)).?.item;
    return .{ .id = id, .kind = item.kind, .title = item.title };
}

pub fn read(store: Store, query: model.Query) !Str {
    var state: State = .{ .store = store, .query = query };
    var search_text = query.question;
    if (query.task) |key| {
        state.work = try store.get(key) orelse return error.UnknownTask;
        if (state.work.?.item.kind != .task) return error.NotTask;
    } else if (query.question.len != 0) {
        if (try store.get(query.question)) |entry| {
            state.work = entry;
            search_text = "";
        }
    } else if (query.files.len == 0) {
        const ids = try store.strings("SELECT id FROM active WHERE kind='task' AND data->>'outcome'='open' ORDER BY id", .{});
        if (ids.len != 1) {
            var choices: std.ArrayList(Summary) = .empty;
            for (ids) |id| try choices.append(store.arena, try summary(store, id));
            return store.json(.{
                .version = store.version,
                .status = @as(Str, if (ids.len == 0) "idle" else "choose"),
                .choices = choices.items,
                .matches = state.needs.items,
                .issues = state.issues.items,
            });
        }
        state.work = try store.get(ids[0]);
    }
    if (state.work) |entry| {
        const root = entry.item;
        try state.enqueue(root.id);
        try state.scope(root.files);
        if (root.kind == .task and root.outcome == .open and root.checkpoint == null) try state.issue("missing_checkpoint", root.id, root.title);
        try state.affected(root.id);
    }
    try state.scope(query.files);
    var index: usize = 0;
    while (index < state.queue.items.len) : (index += 1) {
        try state.inspect((try store.get(state.queue.items[index])).?);
    }
    const matches = try search.find(store, search_text);
    return store.json(.{
        .version = store.version,
        .status = state.status(matches.items),
        .work = if (state.work) |entry| entry.item else null,
        .needs = state.needs.items,
        .effects = state.effects.items,
        .assessments = state.assessments.items,
        .issues = state.issues.items,
        .matches = matches.items,
        .weak = matches.weak,
    });
}

const std = @import("std");
const Project = @import("../storage/Project.zig");
const Record = @import("../model/Record.zig");
const Timeline = Record.Timeline;
const model = Record.model;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const diagnostic = @import("../model/diagnostics.zig").diagnostic;
const sync = @import("sync.zig");
const index = @import("Index.zig");
const Catalog = @import("../storage/Catalog.zig");
const Replacements = @import("../engine/Replacements.zig");
const ReplacementRows = sync.ReplacementRows;
const Str = []const u8;

pub const attention = struct {
    const Condition = model.Condition;

    pub const Item = struct {
        record: *const Record,
        action: Timeline.Action,
        state: Timeline.Readiness,
    };

    const Query = struct {
        arena: std.mem.Allocator,
        now: Str,
        context: []const Condition,
        items: std.ArrayList(Item) = .empty,
        changes_only: bool,

        fn consider(q: *Query, rec: *const Record, a: Timeline.Action, closed: bool) !void {
            const state = a.readiness(q.now, q.context, closed);
            if (!state.ready and !state.overdue) return;
            try q.items.append(q.arena, .{ .record = rec, .action = a, .state = state });
        }

        fn indexed(db: *sql.sqlite3, query: Query, view: *sync.Read) ![]const Item {
            var q = query;
            const watched = "p.watch IN (SELECT json_extract(value,'$.name') FROM json_each(?1))";
            const due = "(p.watch IS NULL AND ((p.due IS NULL AND p.prerequisite IS NULL) OR t.status='CLOSED')) OR p.due<=?2";
            const base =
                \\SELECT r.id, r.revision, c.markdown, p.position, t.status='CLOSED'
                \\FROM plans p JOIN records r ON r.doc=p.doc JOIN content c ON c.doc=p.doc
                \\LEFT JOIN records t ON t.id=p.prerequisite AND t.kind='task'
                \\WHERE
            ;
            const order = " ORDER BY r.id,p.position";
            const stmt = try sqlite.prepare(db, if (q.changes_only) base ++ " " ++ watched ++ order else base ++ " " ++ watched ++ " OR " ++ due ++ order);
            defer _ = sql.sqlite3_finalize(stmt);
            try sqlite.bind(stmt, 1, try std.json.Stringify.valueAlloc(q.arena, q.context, .{}));
            if (!q.changes_only) try sqlite.bind(stmt, 2, q.now);
            var history: ?Replacements = null;
            var last: ?*const Record = null;
            while (try sqlite.step(stmt)) {
                if (history == null) history = view.replacements orelse try ReplacementRows.readLinks(db, q.arena);
                const id = try sqlite.column(stmt, 0);
                if (history.?.forId(id).len != 0) continue;
                if (last == null or !std.mem.eql(u8, last.?.summary.id, id)) {
                    const rec = try q.arena.create(Record);
                    rec.* = try Record.parseStored(q.arena, try q.arena.dupe(u8, id), try sqlite.copyColumn(q.arena, stmt, 2), try sqlite.copyColumn(q.arena, stmt, 1));
                    last = rec;
                }
                const i = std.math.cast(usize, sql.sqlite3_column_int64(stmt, 3)) orelse return error.CorruptIndex;
                if (i >= last.?.actions.len) return error.CorruptIndex;
                try q.consider(last.?, last.?.actions[i], sql.sqlite3_column_int(stmt, 4) != 0);
            }
            return q.items.items;
        }
    };

    pub fn select(p: Project, conditions: []const Condition) ![]const Item {
        var view: sync.Read = .{ .project = p };
        defer view.close();
        return load(&view, conditions, false);
    }

    fn load(view: *sync.Read, conditions: []const Condition, changes_only: bool) ![]const Item {
        const p = view.project;
        var q = Query{ .arena = p.arena, .now = try Record.timestamp(p.arena, p.io), .context = conditions, .changes_only = changes_only };
        return view.run([]const Item, Query.indexed, .{ q, view }) catch |err| {
            if (!sync.canFallback(err)) return err;
            const catalog = try Catalog.load(p);
            const history = try Replacements.fromRecords(catalog.arena, catalog.records);
            for (catalog.records.values()) |rec| {
                if (history.forId(rec.summary.id).len != 0) continue;
                for (rec.actions) |a| {
                    if (a.period() != .future or !a.statement.eql(rec.statement)) continue;
                    var closed = false;
                    if (a.trigger) |trigger| if (trigger == .closed) {
                        if (catalog.records.get(trigger.closed)) |task| closed = task.taskHasStatus("CLOSED");
                    };
                    try q.consider(rec, a, closed);
                }
            }
            return q.items.items;
        };
    }

    pub const Notice = struct {
        id: Str,
        action_id: Str,
        action: Str,
        title: Str,
        reason: Str,
    };

    pub fn notices(p: Project, conditions: []const Condition, subject: ?Str, file: ?Str, limit: usize) ![]const Notice {
        var view: sync.Read = .{ .project = p };
        defer view.close();
        return noticesIn(&view, conditions, subject, file, limit);
    }

    pub fn noticesIn(view: *sync.Read, conditions: []const Condition, subject: ?Str, file: ?Str, limit: usize) ![]const Notice {
        if (conditions.len == 0 or limit == 0) return &.{};
        const p = view.project;
        var result: std.ArrayList(Notice) = .empty;
        for (try load(view, conditions, true)) |item| {
            if (!item.state.ready or item.state.current == null) continue;
            const rec = item.record;
            if (subject) |name| if (!Record.model.within(rec.subject orelse "", name)) continue;
            if (file) |path| if (!Record.contains(rec.files, path)) continue;
            try result.append(p.arena, .{
                .id = rec.summary.id,
                .action_id = item.action.id,
                .action = item.action.action,
                .title = rec.summary.title,
                .reason = try item.state.reason(p.arena, item.action),
            });
            if (result.items.len >= limit) break;
        }
        return result.items;
    }
};

pub const measurements = struct {
    const eq = sqlite.eq;

    pub const Query = struct {
        subject: Str,
        producer: Str,
        run: Str,
        metric: Str,
        event: ?Str,
        from: ?Str,
        to: ?Str,
        conditions: []const model.Condition,
    };

    const Source = struct { id: Str, revision: Str, event: Str, value: f64, unit: ?Str };
    const Status = enum { unknown, conflict, resolved };
    const Point = struct {
        value: ?f64 = null,
        unit: ?Str = null,
        conflict: bool = false,
        missing: bool = false,
        fn add(point: *Point, item: Source, duration: bool) void {
            var v = item.value;
            if (duration) {
                if (eq(item.unit orelse "", "utc_s")) v *= 1000 else if (!eq(item.unit orelse "", "utc_ms")) {
                    point.missing = true;
                    return;
                }
                if (@abs(v) > 9007199254740991 or @trunc(v) != v) {
                    point.missing = true;
                    return;
                }
            }
            if (point.value) |known| {
                if (!duration and !eq(item.unit orelse "", point.unit orelse "")) point.missing = true else if (v != known) point.conflict = true;
            } else {
                point.value = v;
                point.unit = item.unit;
            }
        }
    };

    pub const Result = struct {
        project: ?Str,
        query: Query,
        sources: []const Source,
        status: Status = .unknown,
        value: ?f64 = null,
        unit: ?Str = null,
    };

    fn candidates(db: *sql.sqlite3, arena: std.mem.Allocator, q: Query) ![]const Str {
        const replacements = try ReplacementRows.readLinks(db, arena);
        const stmt = try sqlite.prepare(db,
            \\SELECT r.id FROM properties AS a JOIN properties AS b USING(doc) JOIN records AS r USING(doc)
            \\WHERE a.name='PRODUCER' AND a.value=? AND b.name='RUN' AND b.value=? AND r.subject=?
            \\ORDER BY r.id
        );
        defer _ = sql.sqlite3_finalize(stmt);
        try sqlite.bindAll(stmt, .{ q.producer, q.run, q.subject });
        var ids: std.ArrayList(Str) = .empty;
        while (try sqlite.step(stmt)) {
            const id = try sqlite.column(stmt, 0);
            if (replacements.isLatest(id)) try ids.append(arena, try arena.dupe(u8, id));
        }
        return ids.items;
    }

    pub fn read(p: Project, q: Query) !Result {
        const duration = q.event == null;
        if (duration and (q.from == null or q.to == null or eq(q.from.?, q.to.?)) or !duration and (q.from != null or q.to != null)) return error.InvalidInput;
        const ids = sync.query([]const Str, p, candidates, .{ p.arena, q }) catch |err| blk: {
            if (!sync.canFallback(err)) return err;
            var all: std.ArrayList(Str) = .empty;
            for (try index.list(p, .{ .kind = .note, .current_only = true })) |item| try all.append(p.arena, item.id);
            break :blk all.items;
        };
        var points = [_]Point{ .{}, .{} };
        var sources: std.ArrayList(Source) = .empty;
        var conditions: ?[]const model.Condition = null;
        var ambiguous = false;
        for (ids) |id| {
            const rec = try p.read(id);
            if (rec.summary.type != .note or rec.summary.disposition != null or !eq(rec.subject orelse "", q.subject) or model.compare(q.conditions, rec.conditions) != .matches) continue;
            const obs = rec.content.execution;
            if (!eq(obs.run orelse "", q.run) or !eq(obs.producer orelse "", q.producer)) continue;
            const event = obs.event orelse continue;
            const slot: usize = if (eq(event, q.event orelse q.from.?)) 0 else if (duration and eq(event, q.to.?)) 1 else continue;
            const entry = rec.content.data.value.object.get(q.metric) orelse continue;
            const m = model.Data.metric(q.metric, entry) orelse continue;
            if (conditions) |previous| {
                if (previous.len != rec.conditions.len or model.compare(previous, rec.conditions) != .matches) ambiguous = true;
            } else conditions = rec.conditions;
            const source = Source{ .id = id, .revision = rec.summary.revision, .event = event, .value = m.value, .unit = m.unit };
            try sources.append(p.arena, source);
            points[slot].add(source, duration);
        }
        var result = Result{ .query = q, .sources = sources.items, .project = p.id };
        if (ambiguous) return result;
        if (points[0].conflict or points[1].conflict) {
            result.status = .conflict;
            return result;
        }
        if (points[0].missing or points[1].missing) return result;
        const first = points[0].value orelse return result;
        if (duration) {
            const last = points[1].value orelse return result;
            if (last < first or last - first > 9007199254740991) return result;
            result.value = (last - first) / 1000;
            result.unit = "s";
        } else {
            result.value = first;
            result.unit = points[0].unit;
        }
        result.status = .resolved;
        return result;
    }
};

pub const sql_query = struct {
    const Result = struct {
        columns: []const Str,
        rows: []const []const std.json.Value,

        pub fn print(result: Result, writer: *std.Io.Writer) !void {
            for (result.columns, 0..) |name, i| {
                if (i != 0) try writer.writeByte('\t');
                try writer.print("{f}", .{std.zig.fmtString(name)});
            }
            try writer.writeByte('\n');
            for (result.rows) |row| {
                for (row, 0..) |cell, i| {
                    if (i != 0) try writer.writeByte('\t');
                    switch (cell) {
                        .null => try writer.writeAll("NULL"),
                        .string => |s| try writer.print("{f}", .{std.zig.fmtString(s)}),
                        .integer => |n| try writer.print("{d}", .{n}),
                        .float => |f| try writer.print("{d}", .{f}),
                        else => unreachable,
                    }
                }
                try writer.writeByte('\n');
            }
        }
    };

    pub fn run(project: Project, text: Str) !Result {
        if (std.mem.findScalar(u8, text, 0) != null or !std.unicode.utf8ValidateSlice(text))
            return invalid("Expected UTF-8 SQL without NUL bytes.");
        const db = sync.openSnapshot(project) catch |err| switch (err) {
            error.FileNotFound, error.NotDir, error.SymLinkLoop, error.CorruptIndex, error.IndexFailed => return error.NoQueryIndex,
            else => return err,
        };
        defer _ = sql.sqlite3_close(db);
        return read(db, project.arena, try sqlite.Partition.get(db).?.qualify(project.arena, text));
    }

    const Scope = struct {
        part: *const sqlite.Partition,
        foreign: std.ArrayList(Str) = .empty,

        fn init(db: *sql.sqlite3, arena: std.mem.Allocator) !Scope {
            var scope = Scope{ .part = sqlite.Partition.get(db).? };
            const q = try sqlite.prepare(db, "SELECT name FROM sqlite_schema WHERE type IN ('table','view')");
            defer _ = sql.sqlite3_finalize(q);
            while (try sqlite.step(q)) {
                const name = try sqlite.column(q, 0);
                if (!std.mem.startsWith(u8, name, scope.part.prefix)) try scope.foreign.append(arena, try arena.dupe(u8, name));
            }
            return scope;
        }
    };

    fn authorize(context: ?*anyopaque, action: c_int, name: [*c]const u8, arg: [*c]const u8, schema: [*c]const u8, _: [*c]const u8) callconv(.c) c_int {
        switch (action) {
            sql.SQLITE_READ => {
                const scope: *const Scope = @ptrCast(@alignCast(context.?));
                if (name == null) return sql.SQLITE_DENY;
                const table = std.mem.span(name);
                if (std.ascii.startsWithIgnoreCase(table, scope.part.prefix)) return sql.SQLITE_OK;
                if (schema == null and !std.ascii.startsWithIgnoreCase(table, "sqlite_")) {
                    for (scope.foreign.items) |other| if (std.ascii.eqlIgnoreCase(table, other)) return sql.SQLITE_DENY;
                    return sql.SQLITE_OK;
                }
            },
            sql.SQLITE_SELECT, sql.SQLITE_RECURSIVE, sql.SQLITE_FUNCTION => return sql.SQLITE_OK,
            sql.SQLITE_PRAGMA => {
                const pragma = std.mem.span(name);
                for ([_]Str{ "table_list", "table_info", "table_xinfo", "index_list", "index_info", "index_xinfo", "foreign_key_list" }) |allowed| {
                    if (std.ascii.eqlIgnoreCase(pragma, allowed)) return sql.SQLITE_OK;
                }
                if (arg == null) for ([_]Str{ "database_list", "data_version", "schema_version", "user_version", "query_only" }) |allowed| {
                    if (std.ascii.eqlIgnoreCase(pragma, allowed)) return sql.SQLITE_OK;
                };
            },
            else => {},
        }
        return sql.SQLITE_DENY;
    }

    fn invalid(message: Str) error{InvalidQuery} {
        diagnostic(.red, "lorebin query: {s}", .{message});
        return error.InvalidQuery;
    }

    fn sqlError(db: *sql.sqlite3, rc: c_int) error{ InvalidQuery, IndexFailed, OutOfMemory } {
        return switch (rc) {
            sql.SQLITE_AUTH, sql.SQLITE_READONLY => invalid("Only read-only queries and supported metadata pragmas are allowed."),
            sql.SQLITE_CORRUPT, sql.SQLITE_NOTADB, sql.SQLITE_IOERR, sql.SQLITE_BUSY, sql.SQLITE_LOCKED => error.IndexFailed,
            sql.SQLITE_NOMEM => error.OutOfMemory,
            else => invalid(std.mem.span(sql.sqlite3_errmsg(db))),
        };
    }

    fn read(db: *sql.sqlite3, arena: std.mem.Allocator, text: [:0]const u8) !Result {
        const expected = "Expected one read-only SQL statement.";
        try sqlite.exec(db, "PRAGMA query_only = ON");
        var scope = try Scope.init(db, arena);
        try sqlite.check(sql.sqlite3_set_authorizer(db, authorize, &scope));
        defer _ = sql.sqlite3_set_authorizer(db, null, null);
        var prepared: ?*sql.sqlite3_stmt = null;
        var tail: [*c]const u8 = null;
        const prep = sql.sqlite3_prepare_v2(db, text.ptr, -1, &prepared, &tail);
        if (prep != sql.SQLITE_OK) return sqlError(db, prep);
        const stmt = prepared orelse return invalid(expected);
        defer _ = sql.sqlite3_finalize(stmt);
        const count = sql.sqlite3_column_count(stmt);
        var extra: ?*sql.sqlite3_stmt = null;
        defer _ = sql.sqlite3_finalize(extra);
        if (sql.sqlite3_stmt_readonly(stmt) == 0 or count == 0 or
            sql.sqlite3_prepare_v2(db, tail, -1, &extra, null) != sql.SQLITE_OK or extra != null)
            return invalid(expected);
        const columns = try arena.alloc(Str, @intCast(count));
        for (columns, 0..) |*name, i| {
            const ptr = sql.sqlite3_column_name(stmt, @intCast(i)) orelse return error.OutOfMemory;
            name.* = try arena.dupe(u8, scope.part.logicalName(std.mem.span(ptr)));
        }
        var rows: std.ArrayList([]const std.json.Value) = .empty;
        while (true) {
            const rc = sql.sqlite3_step(stmt);
            if (rc == sql.SQLITE_DONE) break;
            if (rc != sql.SQLITE_ROW) return sqlError(db, rc);
            const row = try arena.alloc(std.json.Value, columns.len);
            for (row, 0..) |*cell, i| cell.* = try value(arena, stmt, @intCast(i));
            try rows.append(arena, row);
        }
        return .{ .columns = columns, .rows = rows.items };
    }

    fn value(arena: std.mem.Allocator, stmt: *sql.sqlite3_stmt, i: c_int) !std.json.Value {
        switch (sql.sqlite3_column_type(stmt, i)) {
            sql.SQLITE_NULL => return .null,
            sql.SQLITE_INTEGER => return .{ .integer = sql.sqlite3_column_int64(stmt, i) },
            sql.SQLITE_FLOAT => {
                const f = sql.sqlite3_column_double(stmt, i);
                if (std.math.isFinite(f)) return .{ .float = f };
            },
            sql.SQLITE_BLOB => {
                const ptr = sql.sqlite3_column_blob(stmt, i) orelse return .{ .string = "X''" };
                const bytes = @as([*]const u8, @ptrCast(ptr))[0..@intCast(sql.sqlite3_column_bytes(stmt, i))];
                return .{ .string = try arena.print("X'{X}'", .{bytes}) };
            },
            else => {},
        }
        const bytes = try sqlite.column(stmt, i);
        if (!std.unicode.utf8ValidateSlice(bytes)) return .{ .string = try arena.print("X'{X}'", .{bytes}) };
        return .{ .string = try arena.dupe(u8, bytes) };
    }
};

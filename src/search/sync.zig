const std = @import("std");
const Io = std.Io;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const Project = @import("../storage/Project.zig");
const Catalog = @import("../storage/Catalog.zig");
const Changes = @import("Changes.zig");
const index = @import("Index.zig");
const Str = []const u8;

pub fn canFallback(err: anyerror) bool {
    return switch (err) {
        error.OutOfMemory, error.InvalidRecord, error.Ambiguous => false,
        else => true,
    };
}

fn exists(io: Io, dir: Io.Dir, name: Str) !bool {
    _ = dir.statFile(io, name, .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return err,
    };
    return true;
}

pub fn refresh(project: Project, ids: []const Str) !Changes.Summary {
    if (project.readOnly()) return error.ReadOnly;
    var selected: std.StringArrayHashMapUnmanaged(void) = .empty;
    for (ids) |id| {
        if (!Project.isId(id)) return error.InvalidInput;
        try selected.put(project.arena, id, {});
    }
    return reconcile(project, .sync, selected.keys());
}

pub fn query(comptime T: type, project: Project, comptime read: anytype, args: anytype) !T {
    return run(T, project, true, read, args) catch |err| {
        if (project.readOnly()) {
            switch (err) {
                error.FileNotFound, error.IndexFailed, error.CorruptIndex => {},
                else => return err,
            }
            const db = try index.begin(":memory:", .create);
            defer _ = sql.sqlite3_close(db);
            _ = try populate(db, project);
            try sqlite.exec(db, "PRAGMA query_only=ON");
            return @call(.auto, read, .{db} ++ args);
        }
        switch (err) {
            error.FileNotFound, error.IndexFailed => _ = try reconcile(project, .ensure, &.{}),
            error.CorruptIndex => _ = try reconcile(project, .rebuild, &.{}),
            else => return err,
        }
        return run(T, project, false, read, args);
    };
}

fn run(comptime T: type, project: Project, check_pending: bool, comptime read: anytype, args: anytype) !T {
    const cache = try project.meta.openDir(project.io, "cache", .{ .follow_symlinks = false });
    defer cache.close(project.io);
    if (check_pending and try exists(project.io, cache, "index.pending")) return error.IndexFailed;
    const db = try index.begin(try index.indexPath(project, cache), .read_only);
    defer _ = sql.sqlite3_close(db);
    return @call(.auto, read, .{db} ++ args);
}

const Mode = enum { sync, ensure, rebuild };

fn reconcile(project: Project, mode: Mode, ids: []const Str) !Changes.Summary {
    return update(project, mode, ids) catch |err| switch (err) {
        error.CorruptIndex => if (mode == .rebuild) err else update(project, .rebuild, &.{}),
        else => err,
    };
}

fn update(project: Project, mode: Mode, ids: []const Str) !Changes.Summary {
    const cache = try project.meta.createDirPathOpen(project.io, "cache", .{ .open_options = .{ .follow_symlinks = false } });
    defer cache.close(project.io);
    const lock = Project.lockFile(project.io, cache, "index.lock") catch |err| switch (err) {
        error.AccessDenied, error.ReadOnlyFileSystem, error.PermissionDenied => null,
        else => return err,
    };
    defer if (lock) |file| file.close(project.io);
    if (mode == .rebuild) {
        if (lock == null) return error.IndexFailed;
        for ([_]Str{ "index.sqlite", "index.sqlite-journal", "index.sqlite-wal", "index.sqlite-shm" }) |name| {
            cache.deleteFile(project.io, name) catch |err| if (err != error.FileNotFound) return err;
        }
    }

    const pending = try exists(project.io, cache, "index.pending");
    const path = try index.indexPath(project, cache);
    const opened = try index.open(path, if (lock == null) .read_only else .create);
    const db = opened.db;
    defer _ = sql.sqlite3_close(db);
    const complete = !opened.created and !pending;
    if (mode == .ensure and complete) return .{};
    var current = project;
    current.records = try project.openRecords();
    defer if (current.records) |dir| dir.close(project.io);
    const summary = if (opened.created)
        try populate(db, current)
    else
        try refreshExisting(db, current, if (pending) &.{} else ids);
    try sqlite.exec(db, "COMMIT");
    if (pending and lock != null) try cache.deleteFile(project.io, "index.pending");
    return summary;
}

fn refreshExisting(db: *sql.sqlite3, project: Project, ids: []const Str) !Changes.Summary {
    const changes = if (ids.len != 0)
        try Changes.targeted(db, project, ids)
    else blk: {
        var loader = try Catalog.scan(project, .search);
        break :blk try Changes.detect(db, &loader);
    };
    try index.apply(db, project.arena, changes);
    return changes.summary;
}

fn populate(db: *sql.sqlite3, project: Project) !Changes.Summary {
    const Batches = Catalog.Batches;
    var first = try Batches.init(project);
    defer first.deinit();
    var second: Batches = .{ .project = project, .ids = &.{} };
    defer second.deinit();
    if (first.ids.len > Batches.size) {
        first.batch_size = Batches.size / 2;
        second.batch_size = first.batch_size;
    }
    var current = &first;
    var next = &second;
    var pending = try current.next(.search);
    var summary: Changes.Summary = .{};
    while (pending) |batch| {
        next.ids = current.ids;
        var loading = if (next.ids.len != 0) project.io.async(Batches.next, .{ next, .search }) else null;
        defer if (loading) |*task| {
            _ = task.cancel(project.io) catch {};
        };
        try index.apply(db, current.scratch.allocator(), .{ .put = batch });
        summary.added += batch.len;
        pending = if (loading) |*task| try task.await(project.io) else null;
        std.mem.swap(*Batches, &current, &next);
    }
    return summary;
}

pub const Save = struct {
    project: Project,
    cache: Io.Dir,
    lock: Io.File,
    indexed: bool,
    owns_marker: bool,

    pub fn begin(project: Project) !Save {
        const io = project.io;
        const cache = try project.meta.createDirPathOpen(io, "cache", .{ .open_options = .{ .follow_symlinks = false } });
        errdefer cache.close(io);
        const lock = try Project.lockFile(io, cache, "index.lock");
        errdefer lock.close(io);
        const indexed = try exists(io, cache, "index.sqlite");
        const owns_marker = indexed and !try exists(io, cache, "index.pending");
        if (owns_marker) {
            const file = try cache.createFile(io, "index.pending", .{ .exclusive = true });
            file.close(io);
        }
        return .{ .project = project, .cache = cache, .lock = lock, .indexed = indexed, .owns_marker = owns_marker };
    }

    pub fn close(save: Save) void {
        save.lock.close(save.project.io);
        save.cache.close(save.project.io);
    }

    pub fn clearMarker(save: Save) !void {
        if (save.owns_marker) try save.cache.deleteFile(save.project.io, "index.pending");
    }

    pub fn finish(save: Save, change: index.Change) !void {
        if (!save.indexed) return;
        const db = try index.begin(try index.indexPath(save.project, save.cache), .existing);
        defer _ = sql.sqlite3_close(db);
        try index.updateRecord(db, save.project.arena, change);
        try sqlite.exec(db, "COMMIT");
        try save.clearMarker();
    }
};

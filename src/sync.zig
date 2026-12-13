const std = @import("std");
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Project = @import("Project.zig");
const Record = @import("Record.zig");
const Catalog = @import("Catalog.zig");
const Changes = @import("Changes.zig");
const index = @import("index.zig");
const Str = []const u8;

pub const Policy = enum {
    automatic,
    cached,

    pub fn canFallback(policy: Policy, err: anyerror) bool {
        if (policy == .cached) return false;
        return switch (err) {
            error.OutOfMemory, error.InvalidRecord, error.Ambiguous => false,
            else => true,
        };
    }
};

pub fn refresh(project: Project) !Changes.Summary {
    const snapshot = reconcile(project, false) catch |err| switch (err) {
        error.CorruptIndex => try reconcile(project, true),
        else => return err,
    };
    defer _ = sql.sqlite3_close(snapshot.db);
    return snapshot.summary;
}

pub fn query(comptime T: type, project: Project, policy: Policy, comptime read: anytype, args: anytype) !T {
    return run(T, project, policy, false, read, args) catch |err| {
        if (policy == .cached) return switch (err) {
            error.FileNotFound, error.NotDir, error.SymLinkLoop, error.CorruptIndex, error.IndexFailed => error.NoCachedIndex,
            else => err,
        };
        if (err == error.CorruptIndex) return run(T, project, policy, true, read, args);
        return err;
    };
}

fn run(comptime T: type, project: Project, policy: Policy, rebuild: bool, comptime read: anytype, args: anytype) !T {
    const db = switch (policy) {
        .automatic => (try reconcile(project, rebuild)).db,
        .cached => try index.begin(try index.cachePath(project), .read_only),
    };
    defer _ = sql.sqlite3_close(db);
    return @call(.auto, read, .{db} ++ args);
}

const Snapshot = struct { db: *sql.sqlite3, summary: Changes.Summary };

fn reconcile(project: Project, rebuild: bool) !Snapshot {
    const cache = try project.meta.createDirPathOpen(project.io, "cache", .{ .open_options = .{ .follow_symlinks = false } });
    defer cache.close(project.io);
    const lock = Project.lockFile(project.io, cache, "index.lock") catch |err| switch (err) {
        error.AccessDenied, error.ReadOnlyFileSystem, error.PermissionDenied => null,
        else => return err,
    };
    defer if (lock) |file| file.close(project.io);
    if (rebuild) {
        if (lock == null) return error.IndexFailed;
        for ([_]Str{ "index.sqlite", "index.sqlite-journal", "index.sqlite-wal", "index.sqlite-shm" }) |name| {
            cache.deleteFile(project.io, name) catch |err| if (err != error.FileNotFound) return err;
        }
    }

    const db = try index.begin(try index.indexPath(project, cache), if (lock == null) .read_only else .create);
    errdefer _ = sql.sqlite3_close(db);
    var current = project;
    current.records = try project.openRecords();
    defer if (current.records) |dir| dir.close(project.io);
    var loader = try Catalog.scan(current, .search);
    const changes = try Changes.detect(db, &loader);
    try index.apply(db, project.arena, changes);
    try sqlite.exec(db, "COMMIT; BEGIN");
    return .{ .db = db, .summary = changes.summary };
}

pub fn saved(project: Project, record: Record) !void {
    const cache = project.meta.openDir(project.io, "cache", .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => return,
        else => return err,
    };
    defer cache.close(project.io);
    const lock = try Project.lockFile(project.io, cache, "index.lock");
    defer lock.close(project.io);
    _ = cache.statFile(project.io, "index.sqlite", .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => return,
        else => return err,
    };
    const db = try index.begin(try index.indexPath(project, cache), .existing);
    defer _ = sql.sqlite3_close(db);
    try index.replace(db, project.arena, record);
    try sqlite.exec(db, "COMMIT");
}

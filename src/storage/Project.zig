const Project = @This();
const std = @import("std");
const terminal = @import("../model/diagnostics.zig");
const diagnostic = terminal.diagnostic;
const Io = std.Io;
const Dir = Io.Dir;
const mem = std.mem;
const Record = @import("../model/Record.zig");
const Registry = @import("Registry.zig");
const sync = @import("../search/sync.zig");
const Str = []const u8;
const Identity = @import("../model/Identity.zig");
pub const id_len = Identity.id_len;
pub const project_id_len = Identity.project_id_len;
pub const suggestion_id_len = Identity.suggestion_id_len;
pub const qualified_len = Identity.qualified_len;
pub const isId = Identity.isId;
pub const isIdPrefix = Identity.isIdPrefix;
pub const isProjectId = Identity.isProjectId;
pub const isSuggestionId = Identity.isSuggestionId;
pub const claim_prefix = Identity.claim_prefix;
pub const isClaimId = Identity.isClaimId;
pub const qualified = Identity.qualified;
const alphabet = Identity.alphabet;

arena: mem.Allocator,
io: Io,
path: Str,
id: Str,
root: Dir,
meta: Dir,
records: ?Dir = null,
access: ?Access = null,
observing: bool = false,

pub fn checkout(p: Project) @import("Checkout.zig") {
    return .{ .arena = p.arena, .io = p.io, .path = p.path, .root = p.root, .meta = p.meta, .id = p.id, .environment = if (p.access) |a| a.environment else null };
}

pub fn readOnlyEnv(env: *const std.process.Environ.Map) bool {
    const value = env.get("LOREBIN_READ_ONLY") orelse return false;
    return !std.mem.eql(u8, value, "0");
}

pub fn readOnly(p: Project) bool {
    if (p.observing) return true;
    const a = p.access orelse return false;
    return readOnlyEnv(a.environment) or a.environment.contains("LOREBIN_OBSERVE");
}

pub const Access = struct {
    environment: *const std.process.Environ.Map,
    check: *const fn (Project, *const std.process.Environ.Map) anyerror!void,
};

pub fn open(arena: mem.Allocator, io: Io, selected: ?Str, create: bool) !Project {
    return openWith(arena, io, selected, create, null);
}

pub fn openWith(arena: mem.Allocator, io: Io, selected: ?Str, create: bool, access: ?Access) !Project {
    var p = try openUnchecked(arena, io, selected, create);
    errdefer p.close();
    p.access = access;
    const flags = try @import("State.zig").flags(p);
    if (flags.pending) {
        const state = try @import("State.zig").open(p);
        defer state.close();
        try @import("Writer.zig").recover(state, null);
    }
    if (!flags.joined) return p;
    const handler = access orelse return error.AccessDenied;
    try handler.check(p, handler.environment);
    return p;
}

pub fn openUnchecked(arena: mem.Allocator, io: Io, selected: ?Str, create: bool) !Project {
    var path: Str = try Dir.cwd().realPathFileAlloc(io, selected orelse ".", arena);
    while (true) {
        const root = try Dir.openDirAbsolute(io, path, .{ .iterate = true });
        errdefer root.close(io);
        if (create) try root.createDirPath(io, ".lorebin");
        const meta = root.openDir(io, ".lorebin", .{ .follow_symlinks = false }) catch |err| switch (err) {
            error.FileNotFound => {
                if (selected != null) return error.NoProject;
                path = Dir.path.dirname(path) orelse return error.NoProject;
                root.close(io);
                continue;
            },
            else => return err,
        };
        errdefer meta.close(io);
        if (create) try meta.createDirPath(io, "records");
        const id = try readId(arena, io, meta, path, "id") orelse blk: {
            if (!create) return error.MissingProjectId;
            const candidate = try randomId(arena, io, "p-", project_id_len);
            writeAtomic(io, meta, "id", try arena.print("{s}\n", .{candidate}), null) catch |err| switch (err) {
                error.PathAlreadyExists => break :blk try readId(arena, io, meta, path, "id") orelse return error.MissingProjectId,
                else => return err,
            };
            break :blk candidate;
        };
        var project: Project = .{ .arena = arena, .io = io, .path = path, .root = root, .meta = meta, .id = id };
        project.records = try project.openRecords();
        return project;
    }
}

pub fn openRecords(p: Project) !?Dir {
    return p.meta.openDir(p.io, "records", .{ .iterate = true, .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => null,
        else => return err,
    };
}

pub fn close(p: Project) void {
    if (p.records) |records| records.close(p.io);
    Dir.closeMany(p.io, &.{ p.meta, p.root });
}

fn checkedOutBranch(arena: mem.Allocator, io: Io, root: Str) !?Str {
    var git: Str = try Dir.path.join(arena, &.{ root, ".git" });
    const limit: Io.Limit = .limited(4096);
    if (Dir.cwd().readFileAlloc(io, git, arena, limit)) |text| {
        const target = mem.cutPrefix(u8, mem.trimEnd(u8, text, "\r\n"), "gitdir: ") orelse return null;
        git = try Dir.path.resolve(arena, &.{ root, target });
    } else |err| if (err != error.IsDir) return null;
    const head = try Dir.cwd().readFileAlloc(io, try Dir.path.join(arena, &.{ git, "HEAD" }), arena, limit);
    const branch = mem.cutPrefix(u8, mem.trimEnd(u8, head, "\r\n"), "ref: refs/heads/") orelse return null;
    return if (branch.len == 0 or branch[0] == '.') null else branch;
}

pub fn gitBranch(arena: mem.Allocator, io: Io, root: Str) ?Str {
    if (checkedOutBranch(arena, io, root) catch null) |branch| return branch;
    const result = std.process.run(arena, io, .{
        .argv = &.{ "git", "-C", root, "symbolic-ref", "--quiet", "HEAD" },
        .stdout_limit = .limited(4096),
        .timeout = .{ .duration = .{ .clock = .awake, .raw = .fromSeconds(3) } },
    }) catch return null;
    if (!result.term.success()) return null;
    return mem.cutPrefix(u8, mem.trimEnd(u8, result.stdout, "\r\n"), "refs/heads/");
}

fn readId(arena: mem.Allocator, io: Io, meta: Dir, path: Str, name: Str) !?Str {
    const file = meta.openFile(io, name, .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
    defer file.close(io);
    var buf: [64]u8 = undefined;
    const bytes = buf[0..try file.readPositionalAll(io, &buf, 0)];
    const id = mem.trimEnd(u8, bytes, "\r\n");
    if (bytes.len == buf.len or !isProjectId(id)) {
        diagnostic(.red, "Invalid project ID in {s}/.lorebin/{s}.", .{ path, name });
        return error.InvalidRecord;
    }
    return try arena.dupe(u8, id);
}

pub fn readProjectId(p: Project, name: Str) !?Str {
    return readId(p.arena, p.io, p.meta, p.path, name);
}

pub fn isProjectRef(value: Str) bool {
    return isProjectId(value) or Record.validSlug(value);
}

pub fn fork(p: *Project) !void {
    const lock = try p.lockWrite(null);
    defer lock.close(p.io);
    const parent = try p.readProjectId("id") orelse return error.MissingProjectId;
    if (!mem.eql(u8, p.id, parent)) return error.GenerationChanged;
    const id = try randomId(p.arena, p.io, "p-", project_id_len);
    try writeAtomic(p.io, p.meta, "forked-from", try p.arena.print("{s}\n", .{parent}), .default_file);
    try writeAtomic(p.io, p.meta, "id", try p.arena.print("{s}\n", .{id}), .default_file);
    p.id = id;
}

fn randomId(arena: mem.Allocator, io: Io, comptime prefix: Str, comptime len: usize) !Str {
    const id = try arena.alloc(u8, len);
    errdefer arena.free(id);
    @memcpy(id[0..prefix.len], prefix);
    const digits = id[prefix.len..];
    try io.randomSecure(digits);
    for (digits) |*c| c.* = alphabet[c.* & 31];
    return id;
}

pub fn newId(arena: mem.Allocator, io: Io) !Str {
    return randomId(arena, io, "", id_len);
}

pub fn newSuggestionId(arena: mem.Allocator, io: Io) !Str {
    return randomId(arena, io, "s-", suggestion_id_len);
}

fn reserve(records: Dir, arena: mem.Allocator, io: Io, first: Str) !Str {
    var id = first;
    while (true) {
        records.createDir(io, id, .default_dir) catch |err| switch (err) {
            error.PathAlreadyExists => {
                id = try newId(arena, io);
                continue;
            },
            else => return err,
        };
        return id;
    }
}

pub fn createRecord(p: Project, registry: ?Registry, title: Str, kind: Record.Kind, properties: Str) !Record.Summary {
    return p.publish(registry, null, try Record.render(p.arena, p.io, title, kind, properties));
}

pub fn publish(p: Project, registry: ?Registry, reserved: ?Str, text: Str) !Record.Summary {
    const records = p.records orelse try p.meta.createDirPathOpen(p.io, "records", .{ .open_options = .{ .follow_symlinks = false } });
    defer if (p.records == null) records.close(p.io);
    const id = reserved orelse try reserve(records, p.arena, p.io, try newId(p.arena, p.io));
    if (reserved != null) records.createDir(p.io, id, .default_dir) catch |err| if (err != error.PathAlreadyExists) return err;
    errdefer if (reserved == null) records.deleteDir(p.io, id) catch {};
    const dir = try records.openDir(p.io, id, .{ .follow_symlinks = false });
    defer dir.close(p.io);
    var current = p;
    current.records = records;
    const lock = try current.lockWrite(id);
    defer lock.close(p.io);
    if (reserved != null) return current.save(registry, dir, try Record.parseStored(p.arena, id, text, null), null);
    const rec = try Record.parse(p.arena, id, text, null);
    return current.save(registry, dir, try @import("Records.zig").prepare(current, "local", null, rec, null), null);
}

pub fn lockSlug(p: Project, registry: ?Registry, id: Str, slug: Str) !Io.File {
    const guard = if (@import("builtin").os.tag == .windows) try p.lockInDataDir("slugs.lock") else try p.meta.openFile(p.io, "id", .{ .lock = .exclusive, .follow_symlinks = false });
    errdefer guard.close(p.io);
    const owner = for (try p.byReference(slug)) |record| {
        if (!mem.eql(u8, record.id, id) and mem.eql(u8, record.slug orelse "", slug)) break record.id;
    } else if (registry != null) try registry.?.suggestionBySlug(p.id, slug, id) else null;
    if (owner) |other| {
        diagnostic(.red, "Slug '{s}' is already used by {s}.", .{ slug, other });
        return error.Ambiguous;
    }
    return guard;
}

pub fn validateLinks(p: Project, record: Record) !void {
    if (record.invalidTaskStatus()) {
        diagnostic(.red, "Only a task can be OPEN or CLOSED.", .{});
        return error.InvalidInput;
    }
    for (record.unknown) |field| {
        if (field.retiredLink()) |reason| {
            diagnostic(.red, "{s}.", .{reason});
            return error.InvalidInput;
        }
    }
    for (record.links) |link| {
        if (record.summary.state == .suggested and isId(link.target) and !try p.hasRecord(link.target)) return error.MissingRecord;
        if (link.kind.typed() == null) continue;
        if (mem.eql(u8, link.target, record.summary.id)) {
            diagnostic(.red, "The '{s}' link requires two different memories.", .{link.kind.verb()});
            return error.InvalidInput;
        }
        const target = try p.read(link.target);
        if (record.domain().issue(link, target.domain())) |reason| {
            diagnostic(.red, "{s}. Received {t} -> {t} ({s}).", .{ reason, record.summary.type, target.summary.type, link.target });
            return error.InvalidInput;
        }
        if (link.kind != .EXTENDS) continue;
        const reason = try record.domain().exceptionIssue(record.content.data, target.domain(), target.content.data, p.arena) orelse continue;
        if (try p.savedException(record, link.target)) continue;
        diagnostic(.red, "{s} ({s}).", .{ reason, link.target });
        return error.InvalidInput;
    }
}

fn savedException(p: Project, record: Record, target: Str) !bool {
    const prior = try p.readIfPresent(record.summary.id) orelse return false;
    if (!mem.eql(u8, prior.content.data.bytes, record.content.data.bytes) or !prior.domain().same(record.domain())) return false;
    for (prior.links) |link| if (link.kind == .EXTENDS and mem.eql(u8, link.target, target)) return true;
    return false;
}

fn save(p: Project, registry: ?Registry, dir: Dir, record: Record, permissions: ?Io.File.Permissions) !Record.Summary {
    const id = record.summary.id;
    try p.validateLinks(record);
    const guard = if (record.summary.slug) |slug| try p.lockSlug(registry, id, slug) else null;
    defer if (guard) |file| file.close(p.io);
    const writer = sync.Save.begin(p);
    defer if (writer) |w| w.close() else |_| {};
    errdefer if (writer) |w| w.clearMarker() catch {} else |_| {};
    try writeAtomic(p.io, dir, "RECORD.md", record.text, permissions);
    const result = if (writer) |w| w.finish(.{ .put = record }) else |err| err;
    result catch |err| {
        diagnostic(.plain, "Saved {s}, but the index update failed ({t}). Run 'lorebin sync' to retry.", .{ id, err });
    };
    return record.summary;
}

pub fn writeAtomic(io: Io, dir: Dir, name: Str, text: Str, permissions: ?Io.File.Permissions) !void {
    var file = try dir.createFileAtomic(
        io,
        name,
        if (permissions) |perms| .{ .replace = true, .permissions = perms } else .{ .replace = false },
    );
    defer file.deinit(io);
    try file.file.writeStreamingAll(io, text);
    if (permissions != null) try file.replace(io) else try file.link(io);
}

fn byId(_: void, a: Str, b: Str) bool {
    return mem.lessThan(u8, a, b);
}

pub fn hasRecord(p: Project, id: Str) !bool {
    return try p.statRecord(id) != null;
}

pub fn statRecord(p: Project, id: Str) !?Io.File.Stat {
    const records = p.records orelse return null;
    const io = p.io;
    const dir = records.openDir(io, id, .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound, error.NotDir, error.SymLinkLoop => return null,
        else => return err,
    };
    defer dir.close(io);
    const stat = dir.statFile(io, "RECORD.md", .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound, error.NotDir, error.SymLinkLoop => return null,
        else => return err,
    };
    return if (stat.kind == .file) stat else null;
}

pub fn ids(p: Project) ![]const Str {
    var list: std.ArrayList(Str) = .empty;
    const records = p.records orelse return &.{};
    var buffer: [64 * 1024]u8 align(@alignOf(usize)) = undefined;
    var reader: Dir.Reader = .init(records, &buffer);
    var entries: [256]Dir.Entry = undefined;
    while (true) {
        const n = try reader.read(p.io, &entries);
        if (n == 0 and reader.state == .finished) break;
        for (entries[0..n]) |entry| {
            if (entry.kind != .directory) continue;
            if (isId(entry.name)) {
                try list.append(p.arena, try p.arena.dupe(u8, entry.name));
            } else if (try p.hasRecord(entry.name)) {
                diagnostic(.red, "Invalid record ID in .lorebin/records/{s}.", .{entry.name});
                return error.InvalidRecord;
            }
        }
    }
    mem.sort(Str, list.items, {}, byId);
    return list.items;
}

fn byReference(p: Project, ref: Str) ![]const Record.Summary {
    return @import("../search/Index.zig").list(p, .{ .ref = ref });
}

pub const Reference = struct { project: ?Str = null, ref: Str };

pub fn splitReference(value: Str) !Reference {
    const at = mem.findScalar(u8, value, '/') orelse return .{ .ref = value };
    if (!isProjectRef(value[0..at]) or at + 1 == value.len) return error.InvalidInput;
    return .{ .project = value[0..at], .ref = value[at + 1 ..] };
}

pub fn resolve(p: Project, ref: Str) !Str {
    var view: sync.Read = .{ .project = p };
    defer view.close();
    return @import("../search/Index.zig").resolve(&view, ref);
}

pub fn prerequisiteCompleted(p: Project, id: Str) !bool {
    const dependency = p.read(id) catch |err| switch (err) {
        error.FileNotFound, error.MissingRecord, error.NotDir, error.SymLinkLoop, error.IsDir => return false,
        else => return err,
    };
    return dependency.taskCompleted();
}

pub fn readIfPresent(p: Project, id: Str) !?Record {
    return p.read(id) catch |err| switch (err) {
        error.MissingRecord, error.FileNotFound => null,
        else => return err,
    };
}

pub fn read(p: Project, id: Str) !Record {
    return Record.parseStored(p.arena, id, try p.readText(id), null);
}

pub fn readText(p: Project, id: Str) !Str {
    if (!isId(id) or p.records == null) return error.MissingRecord;
    const dir = try p.records.?.openDir(p.io, id, .{ .follow_symlinks = false });
    defer dir.close(p.io);
    const file = try dir.openFile(p.io, "RECORD.md", .{ .follow_symlinks = false });
    defer file.close(p.io);
    var buffer: [read_buffer_len]u8 = undefined;
    return readAll(p.arena, p.io, file, &buffer);
}

pub const read_buffer_len = 64 * 1024;

pub fn statListed(p: Project, id: Str) !?Io.File.Stat {
    var path: [32]u8 = undefined;
    const stat = p.records.?.statFile(p.io, std.fmt.bufPrint(&path, "{s}/RECORD.md", .{id}) catch unreachable, .{ .follow_symlinks = false }) catch |err| switch (err) {
        error.FileNotFound, error.NotDir, error.SymLinkLoop => return null,
        else => |e| return e,
    };
    return if (stat.kind == .file) stat else null;
}

pub fn readListed(p: Project, id: Str, buffer: *[read_buffer_len]u8) ![]u8 {
    var path: [32]u8 = undefined;
    const file = try p.records.?.openFile(p.io, std.fmt.bufPrint(&path, "{s}/RECORD.md", .{id}) catch unreachable, .{ .follow_symlinks = false });
    defer file.close(p.io);
    return readAll(p.arena, p.io, file, buffer);
}

fn readAll(arena: mem.Allocator, io: Io, file: Io.File, buffer: []u8) ![]u8 {
    var len: usize = 0;
    while (len < buffer.len) {
        len += file.readStreaming(io, &.{buffer[len..]}) catch |err| switch (err) {
            error.EndOfStream => return arena.dupe(u8, buffer[0..len]),
            else => |e| return e,
        };
    }
    var list: std.ArrayList(u8) = try .initCapacity(arena, 2 * buffer.len);
    list.appendSliceAssumeCapacity(buffer);
    var reader = file.readerStreaming(io, &.{});
    try reader.interface.appendRemaining(arena, &list, .unlimited);
    return list.items;
}

fn lockInDataDir(p: Project, name: Str) !Io.File {
    const cache = try p.checkout().directory(true);
    defer cache.close(p.io);
    return lockFile(p.io, cache, name);
}

pub fn lockWrite(p: Project, id: ?Str) !Io.File {
    if (p.readOnly()) return error.ReadOnly;
    if (@import("builtin").os.tag != .windows) {
        const dir = if (id != null) p.records.? else p.meta;
        return dir.openFile(p.io, id orelse ".", .{ .lock = .exclusive, .follow_symlinks = false });
    }

    return p.lockInDataDir(try p.arena.print("{s}.lock", .{id orelse "records"}));
}

pub fn lockFile(io: Io, cache: Dir, name: Str) !Io.File {
    return cache.createFile(io, name, .{ .exclusive = true, .lock = .exclusive }) catch |err| switch (err) {
        error.PathAlreadyExists => cache.openFile(io, name, .{ .follow_symlinks = false, .lock = .exclusive }),
        else => return err,
    };
}

pub fn update(p: Project, registry: ?Registry, id: Str, revision: ?Str, edits: []const Record.Edit) !Record.Summary {
    const lock = try p.lockWrite(id);
    defer lock.close(p.io);
    const prior = try p.read(id);
    if (revision) |expected| if (!mem.eql(u8, prior.summary.revision, expected)) return error.StaleRevision;
    const changed = try p.revised(prior, edits);
    if (mem.eql(u8, changed.text, prior.text)) return prior.summary;
    const record = try @import("Records.zig").prepare(p, "local", prior, changed, null);
    return p.saveExisting(registry, record);
}

pub fn replaceRecord(p: Project, registry: ?Registry, record: Record, base: Str) !void {
    const id = record.summary.id;
    const lock = try p.lockWrite(id);
    defer lock.close(p.io);
    const prior = try p.read(id);
    if (!mem.eql(u8, prior.summary.revision, base)) return error.StaleRevision;
    _ = try p.saveExisting(registry, record);
}

fn saveExisting(p: Project, registry: ?Registry, record: Record) !Record.Summary {
    const id = record.summary.id;
    const dir = try p.records.?.openDir(p.io, id, .{ .follow_symlinks = false });
    defer dir.close(p.io);
    const stat = try dir.statFile(p.io, "RECORD.md", .{ .follow_symlinks = false });
    return p.save(registry, dir, record, stat.permissions);
}

pub fn revised(p: Project, record: Record, edits: []const Record.Edit) !Record {
    const changed = try p.prepareUpdate(record, edits);
    if (!mem.eql(u8, record.text, changed.text)) try @import("Catalog.zig").validateEdit(p, record, changed);
    return changed;
}

pub fn prepareUpdate(p: Project, record: Record, edits: []const Record.Edit) !Record {
    const id = record.summary.id;
    var current = record;
    for (edits) |edit| {
        const text = try current.edited(p.arena, edit);
        if (!mem.eql(u8, text, current.text)) current = try Record.parse(p.arena, id, text, "");
    }
    if (mem.eql(u8, current.text, record.text)) return record;
    if (!mem.eql(u8, record.summary.created, current.summary.created)) {
        diagnostic(.red, "CREATED cannot be changed.", .{});
        return error.InvalidRecord;
    }
    const now = try Record.timestamp(p.arena, p.io);
    const time = if (mem.lessThan(u8, now, record.summary.updated)) record.summary.updated else now;
    const text = try current.edited(p.arena, .{ .field = .{ .key = "UPDATED", .value = time } });
    return Record.parse(p.arena, id, text, null);
}

test "record, suggestion and project IDs have distinct formats" {
    const testing = std.testing;
    const id = try newId(testing.allocator, testing.io);
    defer testing.allocator.free(id);
    const suggestion = try newSuggestionId(testing.allocator, testing.io);
    defer testing.allocator.free(suggestion);
    const project = try randomId(testing.allocator, testing.io, "p-", project_id_len);
    defer testing.allocator.free(project);
    try testing.expect(isId(id) and !isId(suggestion) and !isId(project));
    try testing.expect(isSuggestionId(suggestion) and !isSuggestionId(id));
    try testing.expect(isProjectId(project) and !isProjectId(suggestion));
    try testing.expect(!isId("0123456789iu") and !isId("0123456789AZ"));
    try testing.expect(!isId("20261212-aaaaaaaaaa"));
    try testing.expect(qualified("p-7mx4p9q2v8dk3nfw/k7mx4p9q2v8d") != null);
    try testing.expect(qualified("p-7mx4p9q2v8dk3nfw/k7mx") == null);
}

test "an occupied ID is left intact and creation retries with fresh randomness" {
    const testing = std.testing;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = testing.io;
    const id = try newId(testing.allocator, io);
    defer testing.allocator.free(id);
    try tmp.dir.createDir(io, id, .default_dir);
    const other = try reserve(tmp.dir, testing.allocator, io, id);
    defer testing.allocator.free(other);
    try testing.expect(isId(other) and !mem.eql(u8, id, other));
    try tmp.dir.access(io, id, .{});
}

pub const Worktree = struct {
    admin: Str,
    primary: Str,

    pub fn detect(arena: mem.Allocator, io: Io, path: Str) !?Worktree {
        const git = try Dir.path.join(arena, &.{ path, ".git" });
        const text = Dir.cwd().readFileAlloc(io, git, arena, .limited(4096)) catch |err| switch (err) {
            error.FileNotFound, error.IsDir, error.AccessDenied, error.PermissionDenied => return null,
            else => return err,
        };
        const target = mem.cutPrefix(u8, mem.trimEnd(u8, text, "\r\n"), "gitdir: ") orelse return null;
        const admin = try Dir.path.resolveAlloc(arena, &.{ path, target });
        const trees = Dir.path.dirname(admin) orelse return null;
        if (!mem.eql(u8, Dir.path.basename(trees), "worktrees")) return null;
        const common = Dir.path.dirname(trees) orelse return null;
        const primary = Dir.path.dirname(common) orelse return null;
        if (!mem.eql(u8, Dir.path.basename(common), ".git")) return null;
        const backlink = try Dir.path.join(arena, &.{ admin, "gitdir" });
        const contents = Dir.cwd().readFileAlloc(io, backlink, arena, .limited(4096)) catch return null;
        const linked = try Dir.path.resolveAlloc(arena, &.{ admin, mem.trimEnd(u8, contents, "\r\n") });
        if (!mem.eql(u8, linked, git)) return null;
        return .{ .admin = admin, .primary = primary };
    }
};

pub fn isLinkedWorktree(p: Project) !bool {
    return try Worktree.detect(p.arena, p.io, p.path) != null;
}

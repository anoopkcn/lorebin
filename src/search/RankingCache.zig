const Cache = @This();
const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const Project = @import("../storage/Project.zig");
const Record = @import("../model/Record.zig");
const metadata = @import("metadata.zig");
const Query = @import("ContextQuery.zig");
const retrieval = @import("retrieval.zig");
const index = @import("Index.zig");
const leads = @import("leads.zig");
const linked = @import("linked.zig");
const Str = []const u8;
const Hash = std.crypto.hash.Blake3;
const Digest = [32]u8;
const max_bytes = 8192;
const max_shown = 16;
const min_omitted = 1024;

const Entry = struct {
    id: Str,
    focus: u64,
    overlap: f64,
    missing_pair: bool,
    missing_focus: bool,
};

const LeadRef = struct { id: Str, seed: Str };

const Plan = struct {
    matches: []const Entry,
    omitted: usize,
    unmatched: []const usize,
    leads: []const LeadRef,
};

project: Project,
db: *sql.sqlite3,
text: Str,
budget: retrieval.RecallBudget,
key: Digest,
name: Str,

pub fn init(db: *sql.sqlite3, project: Project, request: index.Query) !?Cache {
    const budget = request.budget.recall;
    if (!budget.reuse_ranking or budget.connected or budget.limit > max_shown or
        request.multi_project or request.max_hits != null or
        request.kind != null or request.tag != null or request.status != null) return null;
    const generation = try sqlite.prepare(db, "SELECT hex(token) FROM generation WHERE EXISTS(SELECT 1 FROM records WHERE doc > ?)");
    defer _ = sql.sqlite3_finalize(generation);
    try sqlite.check(sql.sqlite3_bind_int64(generation, 1, min_omitted));
    if (!try sqlite.step(generation)) return null;
    var hash = Hash.init(.{});
    hash.update("recall-4");
    hash.update(try sqlite.column(generation, 0));
    hash.update(mem.asBytes(&budget.limit));
    hash.update(mem.asBytes(&budget.max_bytes));
    hash.update(mem.asBytes(&budget.expand));
    hash.update(request.text.?);
    var key: Digest = undefined;
    hash.final(&key);
    return .{
        .project = project,
        .db = db,
        .text = request.text.?,
        .budget = budget,
        .key = key,
        .name = try project.arena.print("recall-{x}", .{key[0] % 64}),
    };
}

fn checksum(cache: Cache, body: Str) Digest {
    var hash = Hash.init(.{});
    hash.update(&cache.key);
    hash.update(body);
    var bytes: Digest = undefined;
    hash.final(&bytes);
    return bytes;
}

pub fn save(cache: Cache, ranked: retrieval.Ranked) !void {
    const p = cache.project;
    if (p.readOnly() or ranked.omitted < min_omitted or ranked.correction != null or ranked.linked.len != 0) return;
    const n = @min(ranked.order.len, cache.budget.limit);
    if (n == 0) return;
    var entries: [max_shown]Entry = undefined;
    for (entries[0..n], ranked.order[0..n]) |*entry, candidate| {
        if (!candidate.matched_text or candidate.conflicts_with != null or candidate.superseded_by.len != 0) return;
        entry.* = .{
            .id = candidate.id,
            .focus = candidate.locations.focus,
            .overlap = candidate.overlap,
            .missing_pair = candidate.missing_pair,
            .missing_focus = candidate.missing_focus,
        };
    }
    const refs = try p.arena.alloc(LeadRef, ranked.leads.len);
    for (refs, ranked.leads) |*item, lead| {
        if (lead.record.conflicts_with != null) return;
        item.* = .{ .id = lead.record.id, .seed = lead.seed };
    }
    const unmatched = try p.arena.alloc(usize, ranked.unmatched.len);
    if (unmatched.len > 0) {
        const query = try Query.parse(p.arena, cache.text);
        for (unmatched, ranked.unmatched) |*i, word| {
            for (query.terms.items, 0..) |term, j| {
                if (mem.eql(u8, word, term.raw)) {
                    i.* = j;
                    break;
                }
            } else return;
        }
    }
    const plan = Plan{
        .matches = entries[0..n],
        .omitted = ranked.omitted + ranked.order.len - n,
        .unmatched = unmatched,
        .leads = refs,
    };
    const body = try std.json.Stringify.valueAlloc(p.arena, plan, .{});
    const bytes = try mem.concat(p.arena, u8, &.{ &cache.checksum(body), body });
    if (bytes.len > max_bytes) return;
    const dir = try p.meta.openDir(p.io, "cache", .{ .follow_symlinks = false });
    defer dir.close(p.io);
    try Project.writeAtomic(p.io, dir, cache.name, bytes, if (@hasDecl(std.Io.File.Permissions, "fromMode")) .fromMode(0o600) else .default_file);
}

fn record(cache: Cache, rows: metadata.Rows, stmt: *sql.sqlite3_stmt, id: Str) !*const Record {
    try sqlite.check(sql.sqlite3_reset(stmt));
    try sqlite.bind(stmt, 1, id);
    if (!try sqlite.step(stmt)) return error.CorruptIndex;
    const r = try cache.project.arena.create(Record);
    r.* = try rows.read(cache.project.arena, sql.sqlite3_column_int64(stmt, 0), true);
    if (Record.isUnapproved(r.summary.status)) return error.CorruptIndex;
    return r;
}

pub fn load(cache: Cache) !?retrieval.Ranked {
    const p = cache.project;
    const dir = try p.meta.openDir(p.io, "cache", .{ .follow_symlinks = false });
    defer dir.close(p.io);
    const stat = try dir.statFile(p.io, cache.name, .{ .follow_symlinks = false });
    const offset = @sizeOf(Digest);
    if (stat.kind != .file or stat.size <= offset or stat.size > max_bytes) return null;
    const file = try dir.openFile(p.io, cache.name, .{ .follow_symlinks = false });
    defer file.close(p.io);
    var buf: [max_bytes]u8 = undefined;
    const len = try file.readPositionalAll(p.io, &buf, 0);
    if (len != stat.size) return null;
    const body = buf[offset..len];
    if (!mem.eql(u8, buf[0..offset], &cache.checksum(body))) return null;
    const arena = p.arena;
    const plan = try std.json.parseFromSliceLeaky(Plan, arena, body, .{ .allocate = .alloc_always });
    if (plan.matches.len == 0 or plan.matches.len > cache.budget.limit or plan.leads.len > linked.max_matches or
        plan.omitted > std.math.maxInt(usize) - plan.matches.len) return null;
    const query = try Query.parse(arena, cache.text);
    var scorer = try Query.Scorer.init(query, try index.ftsApi(cache.db));
    defer scorer.deinit();
    scorer.explain = false;
    const unmatched = try arena.alloc(Str, plan.unmatched.len);
    for (unmatched, plan.unmatched) |*word, i| {
        if (i >= query.terms.items.len) return null;
        word.* = query.terms.items[i].raw;
    }
    const rows = try metadata.Rows.init(cache.db, metadata.selects);
    defer rows.deinit();
    const stmt = try sqlite.prepare(cache.db, "SELECT doc FROM records WHERE id = ?");
    defer _ = sql.sqlite3_finalize(stmt);
    const order = try arena.alloc(*retrieval.Candidate, plan.matches.len);
    for (order, plan.matches) |*slot, entry| {
        const rec = try cache.record(rows, stmt, entry.id);
        const candidate = try arena.create(retrieval.Candidate);
        candidate.* = .loaded(rec);
        candidate.matched_text = true;
        candidate.locations = (try scorer.score(rec.*)).locations;
        candidate.locations.focus = entry.focus;
        candidate.overlap = entry.overlap;
        candidate.missing_pair = entry.missing_pair;
        candidate.missing_focus = entry.missing_focus;
        slot.* = candidate;
    }
    const restored = try arena.alloc(leads.Lead, plan.leads.len);
    for (restored, plan.leads) |*lead, item| {
        for (order) |seed| {
            if (!mem.eql(u8, seed.id, item.seed)) continue;
            const rec = try cache.record(rows, stmt, item.id);
            lead.* = try leads.restore(cache.db, arena, seed, cache.budget.max_bytes, rec);
            break;
        } else return null;
    }
    return .{ .order = order, .omitted = plan.omitted, .unmatched = unmatched, .leads = restored };
}

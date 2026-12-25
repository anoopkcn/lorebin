const std = @import("std");
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("../storage/sqlite.zig");
const index = @import("Index.zig");
const sync = @import("sync.zig");
const metadata = @import("metadata.zig");
const source = @import("source.zig");
const Project = @import("../storage/Project.zig");
const TestProject = @import("../testing/TestProject.zig");
const Record = @import("../model/Record.zig");
const ContextQuery = @import("ContextQuery.zig");
const Replacements = @import("../engine/Replacements.zig");
const ReplacementRows = @import("ReplacementRows.zig");
const Passage = @import("retrieval.zig").Passage;
const identifiers = @import("identifiers.zig");
const history = @import("history.zig");
const diff = @import("diff.zig");
const evidence = @import("../storage/evidence.zig");
const memory = @import("recall.zig");
const Str = []const u8;

const Match = struct {
    record: Record.Summary,
    passage: Passage,
    identifier: ?identifiers.Evidence = null,
    edited_identifier: bool = false,
    git: ?history.Source = null,
    file: ?Str = null,
    check: ?evidence.Assessment = null,
    context: memory.Context = .{ .passages = &.{}, .omitted = false },

    locations: ?[]const Citation = null,
    omitted_locations: usize = 0,
    findings: ?Passage = null,

    fn cite(match: *Match, arena: mem.Allocator, names: Occurrences, candidates: Candidates, files: []const Str) !void {
        var citations: std.ArrayList(Citation) = .empty;
        var seen: std.StringHashMapUnmanaged(void) = .empty;
        for (candidates.items) |candidate| {
            if (!mem.eql(u8, candidate.record.id, match.record.id)) continue;
            const name = candidate.evidence.name;
            if ((try seen.getOrPut(arena, name)).found_existing) continue;
            const via = candidate.evidence.via;
            const locations = names.get(name).?.items;
            const start = citations.items.len;
            const prioritize = candidate.edited and via == null;
            for ([_]bool{ true, false }) |edited| {
                if (edited and !prioritize) continue;
                for (locations) |at| {
                    if (citations.items.len == 64) break;
                    if ((prioritize and at.edited and at.associated(files)) != edited) continue;
                    try citations.append(arena, .{
                        .path = at.path,
                        .line = at.line,
                        .side = at.side,
                        .name = name,
                        .record_id = if (via) |original| original.id else candidate.record.id,
                        .record_line = if (via) |original| original.line else candidate.passage.line,
                    });
                }
            }
            match.omitted_locations += locations.len - (citations.items.len - start);
        }
        match.locations = citations.items;
    }

    pub fn jsonStringify(match: Match, writer: *std.json.Stringify) !void {
        try writer.beginObject();
        try writeFields(writer, .{
            .record = match.record,
            .kind = match.record.type,
            .passages = match.context.passages,
            .omitted_context = match.context.omitted,
            .check = match.check,
            .file = match.file,
            .identifier = match.identifier,
            .git = match.git,
        });
        if (match.locations) |locations| try writeFields(writer, .{
            .locations = locations,
            .edited_identifier = match.edited_identifier,
            .omitted_locations = match.omitted_locations,
            .findings = match.findings,
        });
        try writer.endObject();
    }
};

fn writeFields(writer: *std.json.Stringify, fields: anytype) !void {
    inline for (@typeInfo(@TypeOf(fields)).@"struct".field_names) |key| {
        try writer.objectField(key);
        try writer.write(@field(fields, key));
    }
}

const Matches = std.StringArrayHashMapUnmanaged(Match);

pub const Result = struct {
    empty_store: bool = false,
    path: Str,
    line: usize,
    history: history.Trace,
    matches: []Match,
    omitted: usize,
};

const Options = memory.Options;

pub fn recallLine(project: Project, env: *const std.process.Environ.Map, line: source.Line, options: Options) !Result {
    const trace = try history.trace(project, env, line);
    var bases: std.ArrayList(evidence.Baseline) = .empty;
    const result = try sync.query(Result, project, searchRows, .{ project.arena, line, trace, options, &bases });
    const checks = try evidence.assess(project, env, bases.items, options.comparison);
    for (result.matches, checks) |*match, check| match.check = check;
    return result;
}

const Records = struct {
    arena: mem.Allocator,
    rows: metadata.Rows,
    lookup: *sql.sqlite3_stmt,
    replacements: Replacements,
    budget: usize,

    fn init(db: *sql.sqlite3, arena: mem.Allocator, budget: usize) !Records {
        const rows = try metadata.Rows.init(db, metadata.selects);
        errdefer rows.deinit();
        const replacements = try ReplacementRows.read(db, arena);
        return .{
            .arena = arena,
            .rows = rows,
            .lookup = try sqlite.prepare(db, "SELECT doc FROM records WHERE id = ?"),
            .replacements = replacements,
            .budget = budget,
        };
    }

    fn deinit(records: Records) void {
        records.rows.deinit();
        _ = sql.sqlite3_finalize(records.lookup);
    }

    fn read(records: Records, id: Str) !Record {
        try sqlite.check(sql.sqlite3_reset(records.lookup));
        try sqlite.bind(records.lookup, 1, id);
        if (!try sqlite.step(records.lookup)) return error.CorruptIndex;
        return records.rows.read(records.arena, sql.sqlite3_column_int64(records.lookup, 0), false);
    }

    fn passage(records: Records, record: Record) !Passage {
        var fallback: ?Passage = null;
        for (record.sections) |section| {
            const fact = std.ascii.eqlIgnoreCase(section.baseHeading(), "Resolution") or
                std.ascii.eqlIgnoreCase(section.baseHeading(), "Findings");
            var paragraphs = section.paragraphs();
            while (paragraphs.next()) |text| {
                const fits = section.heading.len + text.len <= records.budget;
                if (fallback == null or (fits and fallback.?.size() > records.budget))
                    fallback = try Passage.fromRecord(records.arena, &record, section.heading, text);
                if (!fits) continue;
                if (fact) return Passage.fromRecord(records.arena, &record, section.heading, text);
                break;
            }
        }
        return fallback orelse Passage.fromRecord(records.arena, &record, "", record.summary.title);
    }

    fn addLink(records: Records, matches: *Matches, link: history.Source) !void {
        const current = records.replacements.forId(link.id);
        for (if (current.len == 0) &[_]Str{link.id} else current) |id| {
            const entry = try matches.getOrPut(records.arena, id);
            if (!entry.found_existing or entry.value_ptr.passage.size() > records.budget) {
                const record = try records.read(id);
                entry.value_ptr.* = .{ .record = record.summary, .passage = try records.passage(record) };
            }
            if (entry.value_ptr.git == null) entry.value_ptr.git = link;
        }
    }

    fn collect(records: Records, db: *sql.sqlite3, query: identifiers.Query, path: Str, candidates: *Candidates, scan: ?*Scan) !void {
        const arena = records.arena;
        var scorer = try ContextQuery.Scorer.init(query.context, try index.ftsApi(db));
        defer scorer.deinit();
        const stmt = try sqlite.prepare(db, "SELECT rowid FROM docs WHERE docs MATCH ?");
        defer _ = sql.sqlite3_finalize(stmt);
        try sqlite.bind(stmt, 1, try query.expression());
        const start = candidates.items.len;
        var scanned: usize = 0;
        while (try sqlite.step(stmt)) {
            if (scan) |work| {
                if (scanned == 32) {
                    work.truncated = true;
                    break;
                }
                scanned += 1;
            }
            const doc = sql.sqlite3_column_int64(stmt, 0);
            const record = if (scan) |work| try work.read(records, doc) orelse break else try records.rows.read(arena, doc, false);
            if (Record.isUnapproved(record.summary.status)) continue;
            const current = records.replacements.forId(record.summary.id);
            const budget = if (current.len == 0) records.budget else std.math.maxInt(usize);
            var best = try identifiers.bestPassage(query, &scorer, record, path, budget) orelse continue;
            if (scan) |work| for (work.locations) |at| {
                if (!at.associated(record.files)) continue;
                best.same_file = true;
                if (at.edited and best.kind == .exact) best.edited = true;
                if (best.edited or best.kind != .exact) break;
            };
            if (current.len == 0) try candidates.append(arena, best);
            for (current) |id| {
                const newer = try records.read(id);
                var candidate = best;
                candidate.evidence.via = .{ .id = record.summary.id, .line = best.passage.line };
                candidate.record = newer.summary;
                candidate.passage = try records.passage(newer);
                candidate.fits = candidate.passage.size() <= records.budget;
                try candidates.append(arena, candidate);
            }
        }
        if (scan != null) {
            const hits = candidates.items[start..];
            for (hits) |*candidate| candidate.frequency = hits.len;
        }
    }

    fn addFiles(records: Records, db: *sql.sqlite3, matches: *Matches, paths: []const Str, limit: usize) !usize {
        const arena = records.arena;
        const stmt = try sqlite.prepare(db,
            \\SELECT r.id, r.status, f.path FROM files f JOIN records r ON r.doc = f.doc
            \\WHERE f.path IN (SELECT value FROM json_each(?))
            \\ORDER BY r.kind = 'task', r.updated DESC, r.id, f.path
        );
        defer _ = sql.sqlite3_finalize(stmt);
        try sqlite.bind(stmt, 1, try std.json.Stringify.valueAlloc(arena, paths, .{}));
        var seen: std.StringHashMapUnmanaged(void) = .empty;
        var added: usize = 0;
        while (try sqlite.step(stmt)) {
            if (Record.isUnapproved(try sqlite.optionalColumn(stmt, 1))) continue;
            const original = try sqlite.copyColumn(arena, stmt, 0);
            const current = records.replacements.forId(original);
            for (if (current.len == 0) &[_]Str{original} else current) |id| {
                if (matches.contains(id) or (try seen.getOrPut(arena, id)).found_existing) continue;
                if (seen.count() > limit) continue;
                const record = try records.read(id);
                const primary = try memory.selectPassage(arena, &.loaded(&record), records.budget, null) orelse continue;
                try matches.put(arena, id, .{
                    .record = record.summary,
                    .passage = primary,
                    .file = try sqlite.copyColumn(arena, stmt, 2),
                });
                added += 1;
            }
        }
        return seen.count() - added;
    }

    fn select(records: Records, db: *sql.sqlite3, candidates: Candidates, resolved: history.Trace, options: Options, paths: []const Str, comptime before: anytype) !Selection {
        const arena = records.arena;
        mem.sort(identifiers.Candidate, candidates.items, {}, before);
        var matches: Matches = .empty;
        for (candidates.items) |candidate| {
            const entry = try matches.getOrPut(arena, candidate.record.id);
            if (entry.found_existing) continue;
            entry.value_ptr.* = .{
                .record = candidate.record,
                .passage = candidate.passage,
                .identifier = candidate.evidence,
                .edited_identifier = candidate.edited and candidate.evidence.via == null,
            };
        }
        if (resolved.status == .found) {
            try records.addLink(&matches, .{ .id = resolved.reference.?, .relation = .subject });
            for (resolved.sources) |link| try records.addLink(&matches, link);
        }
        const omitted = if (paths.len > 0) try records.addFiles(db, &matches, paths, options.limit) else 0;
        var remaining = options.max_bytes;
        var selected: std.ArrayList(Match) = .empty;
        for ([_]bool{ true, false }) |linked| {
            for (matches.values()) |*match| {
                if (selected.items.len == options.limit) break;
                if ((match.git != null) != linked or match.passage.size() > remaining) continue;
                match.record = records.replacements.annotate(match.record);
                try selected.append(arena, match.*);
                remaining -= match.passage.size();
            }
        }
        return .{ .matches = selected.items, .omitted = omitted + matches.count() - selected.items.len, .remaining = remaining };
    }
};

const Candidates = std.ArrayList(identifiers.Candidate);
const Selection = struct { matches: []Match, omitted: usize, remaining: usize };

fn searchRows(db: *sql.sqlite3, arena: mem.Allocator, line: source.Line, trace: history.Trace, options: Options, bases: *std.ArrayList(evidence.Baseline)) !Result {
    bases.clearRetainingCapacity();
    const resolved = try history.follow(db, arena, trace);
    const query = try identifiers.Query.parse(arena, line.text);
    var result: Result = .{ .path = line.path, .line = line.number, .history = resolved, .matches = &.{}, .omitted = 0 };
    if (query.names.items.len == 0 and resolved.status != .found) return result;
    const records = try Records.init(db, arena, options.max_bytes);
    defer records.deinit();
    var candidates: Candidates = .empty;
    if (query.names.items.len > 0) try records.collect(db, query, line.path, &candidates, null);
    var selection = try records.select(db, candidates, resolved, options, &.{}, identifiers.Candidate.before);
    result.matches = selection.matches;
    result.omitted = selection.omitted;
    for (result.matches) |*match| {
        const record = try records.read(match.record.id);
        match.context = try .collect(arena, record, match.passage, &selection.remaining, .review);
        try bases.append(arena, try .fromRecord(arena, record));
    }
    return result;
}

const Scan = struct {
    cached: std.AutoHashMapUnmanaged(i64, Record) = .empty,
    remaining: usize = 512,
    bytes: usize = 8 * 1024 * 1024,
    truncated: bool = false,
    locations: []const diff.Location = &.{},

    fn read(scan: *Scan, records: Records, doc: i64) !?Record {
        if (scan.remaining == 0 or scan.bytes == 0) {
            scan.truncated = true;
            return null;
        }
        scan.remaining -= 1;
        const entry = try scan.cached.getOrPut(records.arena, doc);
        if (!entry.found_existing) entry.value_ptr.* = try records.rows.read(records.arena, doc, false);
        scan.bytes -|= entry.value_ptr.text.len;
        return entry.value_ptr.*;
    }
};

const Citation = struct {
    path: Str,
    line: usize,
    side: diff.Side,
    name: Str,
    record_id: Str,
    record_line: usize,
};

const Warning = struct { id: Str, reason: Str };

pub const Review = struct {
    empty_store: bool = false,
    mode: diff.Mode,
    commit: ?diff.Commit,
    history: ?history.Trace,
    files: []const diff.File,
    skipped: diff.Skipped,
    matches: []Match = &.{},
    warnings: []const Warning = &.{},
    omitted: usize = 0,
};

pub fn changes(project: Project, env: *const std.process.Environ.Map, target: diff.Target, options: Options) !Review {
    const snapshot = try diff.read(project, env, target);
    const result: Review = .{
        .mode = snapshot.mode,
        .commit = snapshot.commit,
        .history = if (snapshot.commit) |commit| history.fromSubject(commit.hash, commit.subject) else null,
        .files = snapshot.files,
        .skipped = snapshot.skipped,
    };
    if (snapshot.lines.len == 0 and result.history == null and snapshot.files.len == 0) return result;
    var bases: std.ArrayList(evidence.Baseline) = .empty;
    var review_result = try sync.query(Review, project, reviewRows, .{ project.arena, result, snapshot.lines, options, &bases });
    if (bases.items.len == 0) return review_result;
    var comparison = options.comparison;
    comparison.staged = target == .staged;
    const checks = try evidence.assess(project, env, bases.items, comparison);
    var warnings: std.ArrayList(Warning) = .empty;
    for (review_result.matches, checks) |*match, check| {
        match.check = check;
        if (check.changed) |reason| try warnings.append(project.arena, .{ .id = check.id, .reason = reason });
    }
    review_result.warnings = warnings.items;
    return review_result;
}

const Occurrences = std.StringArrayHashMapUnmanaged(std.ArrayList(diff.Location));
pub const max_review_names = 64;

fn reviewOrder(_: void, a: identifiers.Candidate, b: identifiers.Candidate) bool {
    if (a.fits != b.fits) return a.fits;
    if (a.same_file != b.same_file) return a.same_file;
    if (a.edited != b.edited) return a.edited;
    if (a.kind != b.kind) return @backingInt(a.kind) < @backingInt(b.kind);
    if (a.frequency != b.frequency) return a.frequency < b.frequency;
    if (a.fact != b.fact) return a.fact;
    return identifiers.Candidate.before({}, a, b);
}

fn occurrences(arena: mem.Allocator, lines: []const diff.Line, skipped: *diff.Skipped) !Occurrences {
    var names: Occurrences = .empty;
    var scratch = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer scratch.deinit();
    for (lines) |line| {
        _ = scratch.reset(.retain_capacity);
        const query = try identifiers.Query.forReview(scratch.allocator(), line.text, max_review_names + 1, line.edit);
        for (query.names.items) |name| {
            const raw = query.context.terms.items[name.start].raw;
            if (names.count() >= max_review_names and !names.contains(raw)) {
                skipped.identifiers = true;
                continue;
            }
            const entry = try names.getOrPut(arena, raw);
            if (!entry.found_existing) entry.value_ptr.* = .empty;
            var at = line.at;
            at.edited = name.edited;
            try entry.value_ptr.append(arena, at);
        }
    }
    return names;
}

fn reviewRows(db: *sql.sqlite3, arena: mem.Allocator, initial: Review, lines: []const diff.Line, options: Options, bases: *std.ArrayList(evidence.Baseline)) !Review {
    bases.clearRetainingCapacity();
    var result = initial;
    const names = try occurrences(arena, lines, &result.skipped);
    if (result.history) |trace| result.history = try history.follow(db, arena, trace);
    const resolved = result.history orelse history.Trace{};
    var paths: std.StringArrayHashMapUnmanaged(void) = .empty;
    if (initial.mode != .commit) {
        for (result.files) |file| {
            if (file.skipped != null) continue;
            if (file.old_path) |path| try paths.put(arena, path, {});
            if (file.new_path) |path| try paths.put(arena, path, {});
        }
    }
    if (paths.count() == 0 and names.count() == 0 and resolved.status != .found) return result;
    const records = try Records.init(db, arena, options.max_bytes);
    defer records.deinit();
    var scan: Scan = .{};
    var candidates: Candidates = .empty;
    for (names.keys(), names.values()) |name, locations| {
        const query = try identifiers.Query.identifier(arena, name);
        scan.locations = locations.items;
        try records.collect(db, query, locations.items[0].path, &candidates, &scan);
    }
    result.skipped.candidates = scan.truncated;
    var selection = try records.select(db, candidates, resolved, options, paths.keys(), reviewOrder);
    for (selection.matches) |*match| {
        const record = try records.read(match.record.id);
        try match.cite(arena, names, candidates, record.files);
        match.context = try .collect(arena, record, match.passage, &selection.remaining, if (match.edited_identifier) .edited else .review);
        if (initial.mode != .commit) try bases.append(arena, try .fromRecord(arena, record));
        if (match.record.type != .task or selection.remaining == 0) continue;
        var best: usize = 0;
        for (record.sections) |section| {
            if (!std.ascii.eqlIgnoreCase(section.baseHeading(), "Findings") or mem.eql(u8, section.heading, match.passage.heading)) continue;
            var paragraphs = section.paragraphs();
            while (paragraphs.next()) |text| {
                if (section.heading.len + text.len > selection.remaining) continue;
                var score: usize = 0;
                var words = mem.tokenizeAny(u8, record.summary.title, " \t.,:()");
                while (words.next()) |word| {
                    if (word.len >= 4 and !ContextQuery.common(word) and std.ascii.findIgnoreCase(text, word) != null) score += 1;
                }
                if (score > best) {
                    best = score;
                    match.findings = try Passage.fromRecord(arena, &record, section.heading, text);
                }
            }
            if (match.findings) |extra| {
                selection.remaining -= extra.size();
                break;
            }
        }
    }
    result.matches = selection.matches;
    result.omitted = selection.omitted;
    return result;
}

fn search(project: Project, file: Str, number: usize, max_bytes: usize) ![]const Match {
    const line = try source.readLine(project, file, number);
    const options: Options = .{ .max_bytes = max_bytes, .limit = std.math.maxInt(usize) };
    var bases: std.ArrayList(evidence.Baseline) = .empty;
    return (try sync.query(Result, project, searchRows, .{ project.arena, line, history.Trace{}, options, &bases })).matches;
}

test "rank exact names, spelling variants and pairs of whole words in a single passage" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    try project.root.writeFile(io, .{ .sub_path = "code.zig", .data = "const HTTPServerLimit = 3;\r\nconst max_cache_rows = 5;\nconst invoice_rows = 7;" });
    const file = "- FILES: code.zig\n\n";
    _ = try project.createRecord(null, "Common terms", .fact, file ++ "HTTP is sufficient.\n\nThe server is ready.\n\nThe limit changed.\n");
    _ = try project.createRecord(null, "Other code", .fact, file ++ "The max_bytes option controls cache_size and rows.\n");
    const words = try project.createRecord(null, "Keep memory bounded", .fact, file ++ "Earlier attempts failed.\n\n## Findings\n\nThe cache holds too many rows.\n");
    const plan = try project.createRecord(null, "Collect examples", .task, "\n## Next step\n\nMeasure max_cache_rows.\n");
    const variant = try project.createRecord(null, "Related code", .fact, file ++ "Use http_server_limit to cap concurrency.\n");
    const exact = try project.createRecord(null, "Thread count", .fact, "\nThe HTTPServerLimit setting prevents saturation.\n");
    const hits = try search(project, "code.zig", 1, 8000);
    try testing.expectEqual(2, hits.len);
    try testing.expectEqualStrings(exact.id, hits[0].record.id);
    try testing.expectEqualStrings("HTTPServerLimit", hits[0].identifier.?.terms[0]);
    try testing.expectEqualStrings(variant.id, hits[1].record.id);
    try testing.expectEqualStrings("http_server_limit", hits[1].identifier.?.terms[0]);
    const split = try search(project, "code.zig", 2, 8000);
    try testing.expectEqual(2, split.len);
    try testing.expectEqualStrings(words.id, split[0].record.id);
    try testing.expectEqualStrings(plan.id, split[1].record.id);
    try testing.expectEqualStrings("max_cache_rows", split[0].identifier.?.name);
    try testing.expectEqualDeep(@as([]const Str, &.{ "cache", "rows" }), split[0].identifier.?.terms);
    try testing.expectEqualStrings("Findings", split[0].passage.heading);
    try testing.expectEqualStrings("The cache holds too many rows.", split[0].passage.text);
    try testing.expectEqual(13, split[0].passage.line);
    try testing.expectEqual(0, (try search(project, "code.zig", 3, 8000)).len);
}

test "lines without compound identifiers match whole dotted calls and quoted commands" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    try project.root.writeFile(io, .{ .sub_path = "code", .data = "let data = store.read(key);\nrun(\"list-files\");\nstore.count(key);\nlist-files\nstore.read(max_rows);" });
    const note = try project.createRecord(null, "Call and command", .fact, "\nUse Store.read with list-files.\n");
    _ = try project.createRecord(null, "Unrelated", .fact, "\nRestore.read and list-files-all differ. Store count and list files.\n");
    for ([_]Str{ "store.read", "list-files" }, 1..) |name, line| {
        const hits = try search(project, "code", line, 8000);
        try testing.expectEqual(1, hits.len);
        try testing.expectEqualStrings(note.id, hits[0].record.id);
        try testing.expectEqualStrings(name, hits[0].identifier.?.name);
    }
    for (3..6) |line| try testing.expectEqual(0, (try search(project, "code", line, 8000)).len);
}

test "line evidence follows current replacements, orders ties and shares one byte budget" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    const alloc = project.arena;
    try project.root.writeFile(io, .{ .sub_path = "code", .data = "flushCache();" });
    const old = try project.createRecord(null, "Original", .fact, "\nUse flushCache before every write.\n");
    const middle = try project.createRecord(null, "Intermediate", .fact, try alloc.print("- QUALIFIES: {s}+supersedes\n\nAnother plan.\n", .{old.id}));
    const current = try project.createRecord(null, "Latest", .fact, try alloc.print("- QUALIFIES: {s}+supersedes\n\nWait until shutdown.\n", .{middle.id}));
    const body = "Call flushCache on exit.";
    const record = "# Stable\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n\n## Findings\n\n" ++ body ++ "\n";
    for ([_]Str{ "bbbbbbbbbbbb", "aaaaaaaaaaaa" }) |id| _ = try project.publish(null, id, try TestProject.published(project.arena, id, record));
    const hits = try search(project, "code", 1, 8000);
    try testing.expectEqual(3, hits.len);
    try testing.expectEqualStrings("aaaaaaaaaaaa", hits[0].record.id);
    try testing.expectEqualStrings("bbbbbbbbbbbb", hits[1].record.id);
    try testing.expectEqualStrings(current.id, hits[2].record.id);
    try testing.expectEqualStrings(old.id, hits[2].identifier.?.via.?.id);
    try testing.expectEqualStrings("Wait until shutdown.", hits[2].passage.text);
    try testing.expectEqualDeep(hits, try search(project, "code", 1, 8000));
    const size = "Findings".len + body.len;
    const one = try search(project, "code", 1, size);
    try testing.expectEqual(1, one.len);
    try testing.expectEqualStrings(hits[0].record.id, one[0].record.id);
    try testing.expectEqual(0, (try search(project, "code", 1, 1)).len);
    try testing.expectEqual(0, (try search(project, "code", 1, 0)).len);
}

test "retain exact names with short or repeated parts" {
    const testing = std.testing;
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    try project.root.writeFile(io, .{ .sub_path = "code", .data = "xAxis\nrow_row\nrows_in\nloading" });
    _ = try project.createRecord(null, "Generic", .fact, "\nA row appears in multiple rows. The axis has no label.\n");
    _ = try project.createRecord(null, "Precise", .fact, "\nReverse xAxis to change direction.\n");
    try testing.expectEqual(1, (try search(project, "./code", 1, 8000)).len);
    for (2..5) |line| try testing.expectEqual(0, (try search(project, "code", line, 8000)).len);
}

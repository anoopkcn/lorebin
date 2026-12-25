const Doctor = @This();
const std = @import("std");
const mem = std.mem;
const Catalog = @import("Catalog.zig");
const Project = @import("Project.zig");
const Registry = @import("Registry.zig");
const Record = @import("../model/Record.zig");
const Replacements = @import("../engine/Replacements.zig");
const Resolution = @import("../engine/Resolution.zig");
const evidence = @import("evidence.zig");
const verification = @import("verification.zig");
const Merge = @import("Merge.zig");
const model = Record.model;
const Str = []const u8;
const Env = *const std.process.Environ.Map;
const Ids = std.StringHashMapUnmanaged(void);

pub const Level = enum { fix, review, improve };
pub const Kind = enum {
    invalid_record,
    unresolved_merge,
    invalid_link,
    missing_target,
    project_unavailable,
    invalid_field,
    invalid_status,
    invalid_handoff,
    duplicate_slug,
    cycle,
    rule_conflict,
    contradiction,
    contrary,
    unavailable,
    violation,
    superseded_assumption,
    different_data,
    stale,
    possible_duplicate,
    competing_successors,
    rule_overlap,
    incomplete_scope,
    approval_changed,
    lost_claim,
    lost_evidence,
    divergent_edit,
    missing_evidence,
    untested_fact,
    missing_rationale,
    missing_result,
    unknown_field,

    pub fn level(kind: Kind) Level {
        return switch (kind) {
            .invalid_record, .unresolved_merge, .invalid_link, .missing_target, .project_unavailable, .invalid_field, .invalid_status, .invalid_handoff, .duplicate_slug, .cycle, .rule_conflict => .fix,
            .missing_evidence, .untested_fact, .missing_rationale, .missing_result, .unknown_field => .improve,
            else => .review,
        };
    }

    fn action(kind: Kind) Str {
        return switch (kind) {
            .invalid_record => "Correct the record and run doctor again.",
            .unresolved_merge => "Compare the two timelines and resolve the merge before rerunning doctor.",
            .missing_target => "Check the target ID and restore the missing record or correct the link.",
            .project_unavailable => "Check which checkout supplies the referenced project.",
            .invalid_link => "Check both record types, the target ID and the link properties.",
            .invalid_field => "Correct the field in the record and run doctor again.",
            .invalid_status => "Remove the task status from this memory.",
            .invalid_handoff => "Clear the Next step or reopen the task if work remains.",
            .duplicate_slug => "Give each record a unique slug using its full ID.",
            .cycle => "Trace the links and remove the edge that introduces the cycle.",
            .rule_conflict => "Ask the owner to approve a single successor for the competing rules.",
            .contradiction => "Test both claims under the same conditions and assess the observations against each statement.",
            .contrary => "Check the observation's scope and reproduce the comparison.",
            .unavailable => "Check the cited observation and its replacements.",
            .violation => "Reproduce the violation and compare the implementation with the approved rule.",
            .superseded_assumption => "Check whether the replacement still justifies the rule.",
            .different_data => "Compare the field names and types expected by callers.",
            .stale => "Repeat the check under the changed conditions and record the result.",
            .possible_duplicate => "Compare scope, evidence and existing work before consolidating anything.",
            .competing_successors => "Compare both replacements and decide which claims are current.",
            .incomplete_scope => "Run resolve for the contexts you use before relying on these rules.",
            .rule_overlap => "Review the competing values in this context and approve an explicit exception if needed.",
            .approval_changed => "Confirm that the exception still applies to the current base approval.",
            .lost_claim => "Check whether the merge should retain a current claim.",
            .lost_evidence => "Review the changes to the observations before relying on the claim.",
            .divergent_edit => "Compare both parent timelines and account for each missing change.",
            .missing_evidence => "Record an observation and assess it against this claim.",
            .untested_fact => "Design a repeatable test of the claim.",
            .missing_rationale => "Record why the project adopted the rule.",
            .missing_result => "Link the result note to the completed test task.",
            .unknown_field => "Check the field name or keep it as project metadata.",
        };
    }
};

pub const Counts = struct {
    fix: usize = 0,
    review: usize = 0,
    improve: usize = 0,

    pub fn get(counts: Counts, level: Level) usize {
        return switch (level) {
            .fix => counts.fix,
            .review => counts.review,
            .improve => counts.improve,
        };
    }
};

const Investigation = struct { id: Str, title: Str };
const Detail = struct {
    id: Str,
    title: Str,
    type: Record.Kind,
    statement: Str,
    subject: ?Str,
    conditions: []const model.Condition,
    data: model.Data,
    run: ?Catalog.Run,
    assessments: []const Record.Standing.Assessment,
};

pub const Finding = struct {
    level: Level,
    kind: Kind,
    records: []const Str,
    reason: Str,
    action: Str,
    path: Str,
    line: usize,
    target: ?Str,
    evidence: []const Detail,
    investigations: []const Investigation,
    check: ?evidence.Report,
    context: []const model.Condition,
};

pub const Report = struct {
    checked: usize,
    checks_deferred: bool,
    counts: Counts,
    merge: Merge.Status,
    findings: []const Finding,
    omitted: usize,
};

pub const Issue = struct {
    id: Str,
    kind: Kind,
    reason: Str,
    target: ?Str = null,
    line: usize = 1,
    check: ?evidence.Report = null,
    related: []const Str = &.{},
    context: []const model.Condition = &.{},

    pub fn at(id: Str, link: Record.Link, kind: Kind, reason: Str) Issue {
        return .{ .id = id, .kind = kind, .line = link.line, .reason = reason, .target = link.target };
    }

    fn affected(item: Issue, ids: Ids) bool {
        if (item.kind == .stale or ids.contains(item.id) or ids.contains(item.target orelse "")) return true;
        for (item.related) |id| if (ids.contains(id)) return true;
        return false;
    }
};

project: Project,
records: Catalog.Graph,
history: Replacements,
assessments: std.StringHashMapUnmanaged([]const Record.Standing.Assessment) = .empty,
work: std.StringHashMapUnmanaged(std.StringArrayHashMapUnmanaged(void)) = .empty,
issues: std.ArrayList(Issue),

pub fn diagnose(refs: *Registry.References, options: evidence.Options, limit: ?usize) !Report {
    const project = refs.local;
    const arena = project.arena;
    const env = refs.init.environ_map;
    const scan = try Catalog.inspect(refs);
    var d = Doctor{ .project = project, .records = scan.records, .history = scan.history, .issues = scan.issues };
    const checks: Checks = if (scan.incomplete) .{ .merge = .unavailable, .focus = null } else try d.check(env, options);
    var counts: Counts = .{};
    var findings: std.ArrayList(Finding) = .empty;
    var omitted: usize = 0;
    for (std.enums.values(Level)) |level| {
        for (d.issues.items) |item| {
            if (item.kind.level() != level) continue;
            if (checks.focus) |ids| if (!item.affected(ids)) continue;
            switch (level) {
                .fix => counts.fix += 1,
                .review => counts.review += 1,
                .improve => counts.improve += 1,
            }
            if (findings.items.len >= (limit orelse std.math.maxInt(usize))) {
                omitted += 1;
                continue;
            }
            try findings.append(arena, try d.describe(item));
        }
    }
    return .{
        .checked = d.records.count() + if (scan.incomplete) scan.issues.items.len else 0,
        .checks_deferred = scan.incomplete,
        .counts = counts,
        .merge = checks.merge,
        .findings = findings.items,
        .omitted = omitted,
    };
}

const Checks = struct { merge: Merge.Status, focus: ?Ids };

fn check(d: *Doctor, env: Env, options: evidence.Options) !Checks {
    const project = d.project;
    const arena = project.arena;
    var bases: std.ArrayList(evidence.Baseline) = .empty;
    for (d.records.keys(), d.records.values()) |id, record| {
        if (record.unapproved or !d.history.isLatest(id)) continue;
        if (record.baseline) |base| try bases.append(arena, base);
        if (record.open) for (record.links) |link| {
            if (link.kind != .TESTS and link.kind != .IMPLEMENTS and !link.kind.isSource()) continue;
            const entry = try d.work.getOrPutValue(arena, link.target, .empty);
            try entry.value_ptr.put(arena, id, {});
        };
    }
    try d.review();
    try d.compare();
    const merge = try Merge.check(d, env);
    const changes = try evidence.changedWithRevision(project, env, bases.items, options);
    for (changes.reports) |changed| {
        try d.add(.{ .id = changed.id, .kind = .stale, .reason = try changed.warning(arena), .check = changed });
    }
    return .{ .merge = merge, .focus = if (changes.since) |hash| try d.focusOn(env, hash) else null };
}

fn focusOn(d: Doctor, env: Env, hash: Str) !Ids {
    const p = d.project;
    const changed = try verification.runGit(p, env, &.{ "git", "-c", "core.fsmonitor=false", "diff", "--relative", "--no-ext-diff", "--no-textconv", "--no-renames", "--name-only", "-z", hash, "--", "." }, 8 * 1024 * 1024) orelse return error.GitDiffFailed;
    const added = try verification.runGit(p, env, &.{ "git", "-c", "core.fsmonitor=false", "ls-files", "-z", "--others", "--exclude-standard", "--", "." }, 8 * 1024 * 1024) orelse return error.GitDiffFailed;
    var ids: Ids = .empty;
    var paths: Ids = .empty;
    for ([_]Str{ changed, added }) |output| {
        var names = mem.tokenizeScalar(u8, output, 0);
        while (names.next()) |name| {
            try paths.put(p.arena, name, {});
            if (mem.cutPrefix(u8, name, ".lorebin/records/")) |relative| try ids.put(p.arena, mem.sliceTo(relative, '/'), {});
        }
    }
    var affected = try ids.clone(p.arena);
    for (d.records.keys(), d.records.values()) |id, rec| {
        for (rec.files) |file| {
            if (paths.contains(file)) try affected.put(p.arena, id, {});
        }
        if (rec.baseline) |base| for (base.inputs) |input| {
            if (paths.contains(input)) try affected.put(p.arena, id, {});
        };
        for (rec.links) |link| {
            if (ids.contains(link.target)) try affected.put(p.arena, id, {});
            if (ids.contains(id)) try affected.put(p.arena, link.target, {});
        }
        for (d.assessments.get(id) orelse &.{}) |row| {
            if (ids.contains(mem.sliceTo(row.note, '@'))) try affected.put(p.arena, id, {});
        }
    }
    return affected;
}

pub fn add(d: *Doctor, item: Issue) !void {
    try d.issues.append(d.project.arena, item);
}

fn describe(d: Doctor, item: Issue) !Finding {
    const arena = d.project.arena;
    var ids: std.StringArrayHashMapUnmanaged(void) = .empty;
    try ids.put(arena, item.id, {});
    if (item.target) |target| if (Project.isId(target) or Project.qualified(target) != null) {
        try ids.put(arena, target, {});
    };
    for (item.related) |id| try ids.put(arena, id, {});
    var details: std.ArrayList(Detail) = .empty;
    for (ids.keys()) |id| {
        const rec = d.records.get(id) orelse continue;
        try details.append(arena, .{
            .id = id,
            .title = rec.title,
            .type = rec.domain.kind,
            .statement = rec.statement,
            .subject = rec.domain.subject,
            .conditions = rec.domain.conditions,
            .data = try model.Data.parse(arena, rec.data),
            .run = rec.run,
            .assessments = d.assessments.get(id) orelse &.{},
        });
    }
    var tasks: std.ArrayList(Investigation) = .empty;
    if (d.work.get(item.id)) |links| {
        outer: for (links.keys()) |task| {
            for (ids.keys()[1..]) |id| {
                const other = d.work.get(id) orelse continue :outer;
                if (!other.contains(task)) continue :outer;
            }
            try tasks.append(arena, .{ .id = task, .title = d.records.get(task).?.title });
        }
    }
    return .{
        .level = item.kind.level(),
        .kind = item.kind,
        .records = ids.keys(),
        .reason = item.reason,
        .action = item.kind.action(),
        .path = try arena.print(".lorebin/records/{s}/RECORD.md", .{item.id}),
        .line = item.line,
        .target = item.target,
        .evidence = details.items,
        .investigations = tasks.items,
        .check = item.check,
        .context = item.context,
    };
}

fn review(d: *Doctor) !void {
    const project = d.project;
    const records = d.records;
    const history = d.history;
    const arena = project.arena;
    var reader: @import("Decisions.zig").Reader = .{ .project = project, .history = history };
    const Flags = struct {
        has_evidence: bool = false,
        tested: bool = false,
        is_test_task: bool = false,
        has_result_note: bool = false,
    };
    const flags = try arena.alloc(Flags, records.count());
    @memset(flags, .{});
    for (records.keys(), records.values(), 0..) |id, record, i| {
        if (record.unapproved or record.inactive or history.forId(id).len != 0) continue;
        if (record.assessed) try d.assessments.put(arena, id, try reader.read(try project.read(id), &.{}));
        for (d.assessments.get(id) orelse &.{}) |row| {
            const note = mem.sliceTo(row.note, '@');
            if (row.standing == .unavailable) try d.add(.{ .id = id, .kind = .unavailable, .target = note, .reason = "Cannot establish whether the assessment is current" });
            if (row.standing != .current or row.judgment == .inconclusive or row.applicability == .elsewhere) continue;
            if (row.applicability == .here or record.domain.conditions.len == 0) flags[i].tested = true;
            flags[i].has_evidence = true;
            if (row.judgment == .contrary) try d.add(.{ .id = id, .kind = .contrary, .target = note, .reason = "A reviewer recorded a contrary observation. Check its scope." });
        }
        for (record.links) |link| {
            if (link.kind.isSource()) flags[i].has_evidence = true;
            const j = records.getIndex(link.target) orelse continue;
            const other = &records.values()[j];
            if (other.unapproved or other.inactive or i == j or record.domain.issue(link, other.domain) != null) continue;
            if (link.kind == .SUPPORTS) {
                if (link.properties.revision) |rev| if (!mem.eql(u8, rev, other.statement)) continue;
            }
            if (link.kind == .TESTS) flags[i].is_test_task = true;
            if (history.forId(link.target).len != 0) {
                if (link.kind == .ASSUMES) try d.add(.{ .id = id, .kind = .superseded_assumption, .reason = "Rule assumes a superseded fact", .target = link.target });
                continue;
            }
            if (link.properties.contradicts) {
                const listed = j < i and for (other.links) |back| {
                    if (back.properties.contradicts and mem.eql(u8, back.target, id)) break true;
                } else false;
                if (!listed) try d.add(.{ .id = id, .kind = .contradiction, .reason = "Contradicts another current memory", .target = link.target });
            }
            switch (link.kind) {
                .SUPPORTS => flags[j].has_evidence = true,
                .TESTS => {
                    if (record.completed) flags[j].tested = true;
                },
                .PRODUCES => flags[i].has_result_note = true,
                .SOURCE => if (record.report and record.domain.kind == .note and other.domain.kind == .task) {
                    flags[j].has_result_note = true;
                },
                .ASSESSES => if (record.violation) {
                    try d.add(.{ .id = id, .kind = .violation, .reason = "Note reports a violation of the rule", .target = link.target });
                },
                else => {},
            }
        }
    }
    for (records.keys(), records.values(), flags) |id, record, flag| {
        if (record.unapproved or record.inactive or history.forId(id).len != 0) continue;
        switch (record.domain.kind) {
            .fact => {
                if (!record.evidence and !flag.has_evidence) try d.add(.{ .id = id, .kind = .missing_evidence, .reason = "Fact has no evidence section, supporting link or current comparison" });
                if (!record.verified and !flag.tested) try d.add(.{ .id = id, .kind = .untested_fact, .reason = "Fact has no recorded verification, completed test task or comparison in scope" });
            },
            .rule => if (!record.rationale) try d.add(.{ .id = id, .kind = .missing_rationale, .reason = "Rule has no rationale section" }),
            .task => if (record.completed and flag.is_test_task and !record.has_result and !flag.has_result_note) try d.add(.{ .id = id, .kind = .missing_result, .reason = "Completed test task has no linked result note" }),
            .note => {},
        }
    }
    var defaults: std.StringHashMapUnmanaged(Str) = .empty;
    for (records.keys(), records.values()) |id, record| {
        if (record.unapproved or record.inactive or history.forId(id).len != 0 or record.choice() == null) continue;
        const entry = try defaults.getOrPutValue(arena, record.domain.subject.?, id);
        if (record.precedes(records.get(entry.value_ptr.*).?)) entry.value_ptr.* = id;
    }
    for (records.keys(), records.values()) |id, record| {
        if (record.unapproved or record.inactive or history.forId(id).len != 0 or record.choice() == null) continue;
        const target = defaults.get(record.domain.subject.?).?;
        const default = records.get(target).?;
        if (record.domain.same(default.domain) or record.extends(target) and record.domain.overrides(default.domain)) continue;
        const data = try model.Data.parse(arena, record.data);
        if (data.empty() or try data.difference(try model.Data.parse(arena, default.data), arena) == null) continue;
        try d.add(.{ .id = id, .kind = .different_data, .reason = "Rule data has different fields or types from another rule on this subject", .target = target });
    }
}

fn compare(d: *Doctor) !void {
    const arena = d.project.arena;
    var duplicates: std.StringArrayHashMapUnmanaged(std.ArrayList(Str)) = .empty;
    var rules: std.StringArrayHashMapUnmanaged(std.ArrayList(Str)) = .empty;
    for (d.records.keys(), d.records.values()) |id, rec| {
        if (rec.unapproved) continue;
        const successors = d.history.forId(id);
        if (rec.domain.kind != .rule and successors.len > 1) {
            var active: std.ArrayList(Str) = .empty;
            for (successors) |next| {
                if (!d.records.get(next).?.inactive) try active.append(arena, next);
            }
            if (active.items.len > 1) try d.add(.{ .id = id, .kind = .competing_successors, .related = active.items, .reason = "Several current records replace the same memory" });
        }
        if (rec.domain.kind == .rule) {
            const subject = rec.domain.subject orelse continue;
            const group = try rules.getOrPutValue(arena, subject, .empty);
            try group.value_ptr.append(arena, id);
            continue;
        }
        if (rec.inactive or !d.history.isLatest(id)) continue;
        const name = switch (rec.domain.kind) {
            .note => try std.json.Stringify.valueAlloc(arena, rec.run orelse continue, .{}),
            .task => if (rec.open) rec.title else continue,
            .fact => rec.title,
            .rule => unreachable,
        };
        const key = try comparisonKey(arena, rec.domain, name);
        const group = try duplicates.getOrPutValue(arena, key, .empty);
        try group.value_ptr.append(arena, id);
    }
    for (duplicates.values()) |group| {
        if (group.items.len < 2) continue;
        const first = d.records.get(group.items[0]).?;
        try d.add(.{ .id = group.items[0], .related = group.items[1..], .kind = .possible_duplicate, .reason = if (first.domain.kind == .note) "Multiple notes identify the same run and event" else "Matching titles in the same scope may describe the same memory" });
    }
    for (rules.keys(), rules.values()) |subject, group| {
        if (group.items.len > 1) try d.checkRules(subject, group.items);
    }
}

pub fn comparisonKey(arena: mem.Allocator, domain: Record.Domain, name: Str) !Str {
    const conditions = try arena.dupe(model.Condition, domain.conditions);
    mem.sort(model.Condition, conditions, {}, struct {
        fn less(_: void, a: model.Condition, b: model.Condition) bool {
            return mem.lessThan(u8, a.name, b.name);
        }
    }.less);
    const normalized = if (domain.kind == .note) name else try std.ascii.allocLowerString(arena, name);
    return std.json.Stringify.valueAlloc(arena, .{ domain.kind, domain.subject, conditions, normalized }, .{});
}

fn checkRules(d: *Doctor, subject: Str, ids: []const Str) !void {
    var scratch = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer scratch.deinit();
    var p = d.project;
    p.arena = scratch.allocator();
    var rules: Replacements.Records = .empty;
    var names: std.StringArrayHashMapUnmanaged(void) = .empty;
    var values: Ids = .empty;
    var scopes: std.StringArrayHashMapUnmanaged(*const Record) = .empty;
    for (ids) |id| {
        const rule = try p.arena.create(Record);
        rule.* = try p.read(id);
        try rules.put(p.arena, id, rule);
        if (!d.history.isLatest(id)) continue;
        _ = try scopes.getOrPutValue(p.arena, try comparisonKey(p.arena, rule.domain(), ""), rule);
        for (rule.conditions) |condition| {
            try names.put(p.arena, condition.name, {});
            try values.put(p.arena, condition.value, {});
        }
    }
    if (names.count() == 0) return;
    var other: Str = "other";
    var suffix: usize = 0;
    while (values.contains(other)) {
        suffix += 1;
        other = try p.arena.print("other-{d}", .{suffix});
    }
    var trial = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer trial.deinit();
    var seen: Ids = .empty;
    var remaining_evaluations: usize = 1_000_000;
    for (scopes.values(), 0..) |a, i| {
        pair: for (scopes.values()[0 .. i + 1]) |b| {
            if (a != b and (model.compare(a.conditions, b.conditions) != .unknown or model.compare(b.conditions, a.conditions) != .unknown)) continue;
            if (rules.count() > remaining_evaluations) {
                try d.add(.{ .id = ids[0], .related = ids[1..], .kind = .incomplete_scope, .reason = try d.project.arena.print("Too many overlapping scopes to check every pair for {s}", .{subject}) });
                return;
            }
            remaining_evaluations -= rules.count();
            _ = trial.reset(.retain_capacity);
            const arena = trial.allocator();
            const ctx = try arena.alloc(model.Condition, names.count());
            for (ctx, names.keys()) |*c, name| c.* = .{ .name = name, .value = other };
            for ([_]*const Record{ a, b }) |r| for (r.conditions) |c| {
                ctx[names.getIndex(c.name).?] = c;
            };
            const selected = try Resolution.evaluateOrdered(arena, .{ .subject = subject, .conditions = ctx }, rules, d.history);
            const kind: Kind = switch (selected.outcome) {
                .conflict => .rule_overlap,
                .review, .unavailable => .approval_changed,
                else => continue,
            };
            var affected: std.ArrayList(Str) = .empty;
            for (selected.candidates.keys(), selected.candidates.values()) |id, candidate| {
                if (!candidate.relevant(selected.outcome)) continue;
                if (kind == .rule_overlap and d.history.conflicts.contains(id)) continue :pair;
                try affected.append(arena, id);
            }
            if (affected.items.len != 0) try d.ruleFinding(subject, kind, affected.items, ctx, &seen);
        }
    }
}

fn ruleFinding(d: *Doctor, subject: Str, kind: Kind, ids: []const Str, ctx: []const model.Condition, seen: *Ids) !void {
    const arena = d.project.arena;
    const key = try mem.join(arena, "/", ids);
    if ((try seen.getOrPut(arena, key)).found_existing) return;
    const conditions = try arena.dupe(model.Condition, ctx);
    for (conditions) |*c| {
        c.name = try arena.dupe(u8, c.name);
        c.value = try arena.dupe(u8, c.value);
    }
    const reason = if (kind == .rule_overlap) "Conflicting rules overlap for" else "Check the base approval for";
    try d.add(.{ .id = ids[0], .related = try arena.dupe(Str, ids[1..]), .kind = kind, .reason = try arena.print("{s} {s}", .{ reason, subject }), .context = conditions });
}

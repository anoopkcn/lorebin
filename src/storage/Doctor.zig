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
const Records = @import("Records.zig");
const Standing = Record.Standing;
const model = Record.model;
const Str = []const u8;
const Env = *const std.process.Environ.Map;
const Ids = std.StringHashMapUnmanaged(void);

pub const MergeStatus = enum { current, pending, committed, unavailable };
const Run = struct { producer: Str, run: Str, event: ?Str };

const Node = struct {
    title: Str,
    open: bool,
    baseline: ?evidence.Baseline,
    run: ?Run,
    files: []const Str,
    statement: Str,
    domain: Record.Domain,
    data: Str,
    unapproved: bool,
    inactive: bool,
    assessed: bool,
    from_suggestion: bool,
    slug: ?Str,
    slug_line: usize,
    stale_lines: []const usize,
    links: []const Record.Link,
    invalid_status_line: ?usize,
    completed: bool,
    evidence: bool,
    rationale: bool,
    verified: bool,
    has_result: bool,
    report: bool,
    violation: bool,
    unknown: []const Record.UnknownField,
    created: Str,

    fn choice(node: Node) ?Str {
        return if (node.domain.kind == .rule and node.domain.subject != null) node.data else null;
    }

    fn precedes(node: Node, other: Node) bool {
        const a = node.domain.conditions.len;
        const b = other.domain.conditions.len;
        return a < b or a == b and mem.lessThan(u8, node.created, other.created);
    }

    fn extends(node: Node, target: Str) bool {
        for (node.links) |link| if (link.kind == .EXTENDS and mem.eql(u8, link.target, target)) return true;
        return false;
    }

    fn fromRecord(arena: mem.Allocator, record: *const Record) !Node {
        var stale_lines: std.ArrayList(usize) = .empty;
        const closed = record.taskHasStatus("CLOSED");
        if (closed) {
            for (record.sections, 0..) |section, i| {
                if (!std.ascii.eqlIgnoreCase(section.baseHeading(), "Next step") or record.sectionBody(i).len == 0) continue;
                try stale_lines.append(arena, mem.countScalar(u8, record.text[0..section.start], '\n') + 1);
            }
        }
        const links = try arena.dupe(Record.Link, record.links);
        for (links) |*link| {
            link.target = try arena.dupe(u8, link.target);
            if (link.properties.revision) |rev| link.properties.revision = try arena.dupe(u8, rev);
        }
        const unknown = try arena.dupe(Record.UnknownField, record.unknown);
        for (unknown) |*field| {
            field.key = try arena.dupe(u8, field.key);
            field.value = try arena.dupe(u8, field.value);
        }
        const has_result = for (record.actions) |action| {
            const end = action.completed orelse continue;
            if (end.outcome != .cancelled and action.get("note") != null) break true;
        } else false;
        const report = for (record.properties) |prop| {
            if (Record.isClaimField(prop.key)) break true;
        } else false;
        const compliance = record.content.data.value.object.get("compliance");
        const files = try arena.alloc(Str, record.files.len);
        for (files, 0..) |*file, i| file.* = try arena.dupe(u8, record.files[i]);
        const execution = record.content.execution;
        return .{
            .title = try arena.dupe(u8, record.summary.title),
            .open = record.taskHasStatus("OPEN"),
            .baseline = if (record.verified != null and record.summary.disposition == null) try .fromRecord(arena, record.*) else null,
            .files = files,
            .run = if (record.summary.type == .note and execution.producer != null) .{
                .producer = try arena.dupe(u8, execution.producer.?),
                .run = try arena.dupe(u8, execution.run.?),
                .event = if (execution.event) |event| try arena.dupe(u8, event) else null,
            } else null,
            .invalid_status_line = if (record.invalidTaskStatus()) record.status_line else null,
            .completed = record.taskCompleted(),
            .evidence = if (record.content.evidence) |s| s.len != 0 else false,
            .rationale = if (record.content.rationale) |s| s.len != 0 else false,
            .verified = record.verified != null,
            .has_result = has_result,
            .report = report,
            .violation = if (compliance) |v| v == .string and mem.eql(u8, v.string, "violation") else false,
            .statement = try arena.dupe(u8, record.statement.bytes),
            .domain = try record.domain().copy(arena),
            .data = if (!record.content.data.empty()) try arena.dupe(u8, record.content.data.bytes) else "{}",
            .unapproved = Record.isUnapproved(record.summary.status),
            .inactive = record.summary.disposition == .withdrawn or record.summary.disposition == .paused,
            .assessed = record.hasAssessments(),
            .from_suggestion = record.suggestion != null,
            .slug = if (record.summary.slug) |slug| try arena.dupe(u8, slug) else null,
            .slug_line = record.slug_line,
            .stale_lines = stale_lines.items,
            .links = links,
            .unknown = unknown,
            .created = try arena.dupe(u8, record.summary.created),
        };
    }
};

const Graph = std.StringArrayHashMapUnmanaged(Node);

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
    run: ?Run,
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
    merge: MergeStatus,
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
records: Graph,
history: Replacements,
assessments: std.StringHashMapUnmanaged([]const Record.Standing.Assessment) = .empty,
work: std.StringHashMapUnmanaged(std.StringArrayHashMapUnmanaged(void)) = .empty,
issues: std.ArrayList(Issue),

pub fn diagnose(refs: *Registry.References, options: evidence.Options, limit: ?usize) !Report {
    const project = refs.local;
    const arena = project.arena;
    const env = refs.init.environ_map;
    const scan = try inspect(refs);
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

const Checks = struct { merge: MergeStatus, focus: ?Ids };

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
    const merge = try checkMerge(d, env);
    const changes = try evidence.changedWithRevision(project, env, bases.items, options);
    for (changes.reports) |changed| {
        try d.add(.{ .id = changed.id, .kind = .stale, .reason = try changed.warning(arena), .check = changed });
    }
    return .{ .merge = merge, .focus = if (changes.since) |hash| try d.focusOn(env, hash) else null };
}

fn focusOn(d: Doctor, env: Env, hash: Str) !Ids {
    const p = d.project;
    const changed = try evidence.runGit(p, env, &.{ "git", "-c", "core.fsmonitor=false", "diff", "--relative", "--no-ext-diff", "--no-textconv", "--no-renames", "--name-only", "-z", hash, "--", "." }, 8 * 1024 * 1024) orelse return error.GitDiffFailed;
    const added = try evidence.runGit(p, env, &.{ "git", "-c", "core.fsmonitor=false", "ls-files", "-z", "--others", "--exclude-standard", "--", "." }, 8 * 1024 * 1024) orelse return error.GitDiffFailed;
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
    var reader: Records.AssessmentReader = .{ .project = project, .history = history };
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

fn comparisonKey(arena: mem.Allocator, domain: Record.Domain, name: Str) !Str {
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

const Visit = enum { unseen, visiting, finished };

fn checkField(arena: mem.Allocator, records: Graph, id: Str, field: Record.UnknownField) !Issue {
    if (field.retiredLink()) |reason| return .{ .kind = .invalid_field, .id = id, .line = field.line, .reason = reason };
    if (field.correction()) |name|
        return .{ .kind = .invalid_field, .id = id, .line = field.line, .reason = try arena.print("unknown field '{s}', did you mean '{s}'?", .{ field.key, name }) };
    var values = mem.tokenizeAny(u8, field.value, ", \t");
    while (values.next()) |value| {
        const target = mem.sliceTo(value, '@');
        if (records.contains(target))
            return .{ .kind = .invalid_field, .id = id, .line = field.line, .reason = try arena.print("unknown link '{s}' to", .{field.key}), .target = target };
    }
    return .{ .id = id, .kind = .unknown_field, .line = field.line, .reason = try arena.print("Lorebin does not use the field '{s}'", .{field.key}) };
}

const Inspection = struct { records: Graph, issues: std.ArrayList(Issue), history: Replacements, incomplete: bool = false };

fn inspect(refs: *Registry.References) !Inspection {
    const arena = refs.local.arena;
    var issues: std.ArrayList(Issue) = .empty;
    var problems: std.ArrayList(Catalog.ParseIssue) = .empty;
    var batches = try Catalog.Batches.init(refs.local);
    defer batches.deinit();
    batches.problems = &problems;
    var records: Graph = .empty;
    try records.ensureTotalCapacity(arena, batches.ids.len);
    while (try batches.next(.catalog)) |batch| {
        for (batch) |item| {
            records.putAssumeCapacityNoClobber(item.record.summary.id, try .fromRecord(arena, item.record));
        }
    }
    for (problems.items) |problem| {
        try issues.append(arena, .{
            .id = problem.id,
            .kind = if (problem.conflict) .unresolved_merge else .invalid_record,
            .reason = problem.reason,
            .line = problem.line,
        });
    }
    if (issues.items.len != 0) return .{ .records = records, .issues = issues, .history = .{}, .incomplete = true };
    const Check = struct { source: Str, link: Record.Link, id: Str };
    var projects: std.StringArrayHashMapUnmanaged(std.ArrayList(Check)) = .empty;
    var slugs: std.StringHashMapUnmanaged(Str) = .empty;
    var history: Replacements.Graph = .{};
    for (records.keys(), records.values()) |id, *record| {
        if (record.invalid_status_line) |line| try issues.append(arena, .{ .id = id, .line = line, .kind = .invalid_status, .reason = "only a task can be OPEN or CLOSED" });
        if (record.slug) |slug| {
            const entry = try slugs.getOrPut(arena, slug);
            if (!entry.found_existing) {
                entry.value_ptr.* = id;
            } else {
                try issues.append(arena, .{
                    .id = id,
                    .line = record.slug_line,
                    .kind = .duplicate_slug,
                    .reason = "duplicate slug",
                    .target = slug,
                    .related = try arena.dupe(Str, &.{entry.value_ptr.*}),
                });
            }
        }
        for (record.unknown) |field| {
            try issues.append(arena, try checkField(arena, records, id, field));
        }
        for (record.stale_lines) |line| {
            try issues.append(arena, .{ .id = id, .line = line, .kind = .invalid_handoff, .reason = "closed task has a nonempty Next step" });
        }
        for (record.links) |link| {
            if (link.kind == .ORIGIN and record.from_suggestion) continue;
            const target = records.getPtr(link.target);
            if (target) |other| {
                if (link.kind.typed() != null and mem.eql(u8, id, link.target) and !link.properties.supersedes and link.kind != .REQUIRES) {
                    try issues.append(arena, .at(id, link, .invalid_link, "A link requires two different memories"));
                } else if (record.domain.issue(link, other.domain)) |reason| {
                    try issues.append(arena, .at(id, link, .invalid_link, reason));
                } else if (link.properties.supersedes and !record.unapproved)
                    try history.add(arena, id, link.target, record.domain.kind);
            }
            if (link.properties.supersedes and record.unapproved)
                try issues.append(arena, .at(id, link, .invalid_link, "unapproved record cannot supersede"));
            if (target != null) continue;
            const ref = Project.qualified(link.target) orelse {
                const malformed = mem.findScalar(u8, link.target, '/') != null or mem.startsWith(u8, link.target, "p-");
                try issues.append(arena, .at(id, link, if (malformed) .invalid_link else .missing_target, if (malformed) "invalid qualified reference" else "missing target"));
                continue;
            };
            if (link.kind != .SOURCE and link.kind != .ORIGIN) {
                const reason = try arena.print("The '{s}' link must be local", .{link.kind.verb()});
                try issues.append(arena, .at(id, link, .invalid_link, reason));
            } else if (mem.eql(u8, refs.local.id, ref.project)) {
                if (!records.contains(ref.id)) try issues.append(arena, .at(id, link, .missing_target, "missing target"));
            } else {
                const group = try projects.getOrPut(arena, ref.project);
                if (!group.found_existing) group.value_ptr.* = .empty;
                try group.value_ptr.append(arena, .{ .source = id, .link = link, .id = ref.id });
            }
        }
    }
    var replacements = try history.resolve(arena);
    var choices: Replacements.Choices = .{};
    for (records.keys(), records.values()) |id, *record| {
        if (record.unapproved) continue;
        if (replacements.forId(id).len == 0) for (record.links) |link| {
            if (link.kind != .EXTENDS or replacements.forId(link.target).len != 0) continue;
            const base = records.get(link.target) orelse continue;
            if (base.unapproved or record.choice() == null or base.choice() == null) continue;
            const reason = try record.domain.exceptionIssue(try model.Data.parse(arena, record.data), base.domain, try model.Data.parse(arena, base.data), arena) orelse continue;
            try issues.append(arena, .at(id, link, .invalid_link, reason));
        };
        if (!record.inactive) try choices.add(arena, &replacements, id, record.domain, record.choice() orelse continue);
    }
    for (records.keys()) |id| {
        const other = replacements.conflicts.get(id) orelse continue;
        if (mem.lessThan(u8, id, other) and mem.eql(u8, replacements.conflicts.get(other).?, id)) continue;
        try issues.append(arena, .{ .id = id, .kind = .rule_conflict, .reason = "competing current rule", .target = other });
    }
    for (projects.keys(), projects.values()) |id, checks| {
        const project = refs.external(id) catch |err| {
            const reason: Str = switch (err) {
                error.Ambiguous => "ambiguous project",
                error.ProjectUnavailable => "project unavailable",
                else => return err,
            };
            for (checks.items) |item| try issues.append(arena, .at(item.source, item.link, .project_unavailable, reason));
            continue;
        };
        defer project.close();
        for (checks.items) |item| {
            if (!try project.hasRecord(item.id)) try issues.append(arena, .at(item.source, item.link, .missing_target, "missing target"));
        }
    }
    const marks = try arena.alloc(Visit, records.count());
    const stack = try arena.alloc(Frame, records.count());
    for (std.enums.values(Catalog.Cycle)) |kind| {
        @memset(marks, .unseen);
        for (marks, 0..) |mark, i| {
            if (mark == .unseen) try visit(arena, records, i, kind, marks, stack, &issues);
        }
    }
    return .{ .records = records, .issues = issues, .history = replacements };
}

const Frame = struct { index: usize, next: usize = 0 };

fn visit(arena: mem.Allocator, records: Graph, root: usize, kind: Catalog.Cycle, marks: []Visit, stack: []Frame, issues: *std.ArrayList(Issue)) !void {
    var depth: usize = 1;
    stack[0] = .{ .index = root };
    marks[root] = .visiting;
    while (depth != 0) {
        const frame = &stack[depth - 1];
        const i = frame.index;
        const links = records.values()[i].links;
        if (frame.next == links.len) {
            marks[i] = .finished;
            depth -= 1;
            continue;
        }
        const link = links[frame.next];
        frame.next += 1;
        if (!kind.matches(link)) continue;
        const j = records.getIndex(link.target) orelse continue;
        if (kind == .REQUIRES and records.values()[j].domain.kind != .task) continue;
        switch (marks[j]) {
            .visiting => try issues.append(arena, .{ .kind = .cycle, .id = records.keys()[i], .line = link.line, .target = link.target, .reason = try arena.print("cycle in {s} links", .{kind.verb()}) }),
            .unseen => {
                marks[j] = .visiting;
                stack[depth] = .{ .index = j };
                depth += 1;
            },
            .finished => {},
        }
    }
}

const Files = std.StringArrayHashMapUnmanaged(Str);

fn checkMerge(d: *Doctor, env: Env) !MergeStatus {
    var scratch = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer scratch.deinit();
    var p = d.project;
    p.arena = scratch.allocator();
    const before = d.issues.items.len;
    return compareMerge(p, env, d) catch |err| {
        d.issues.shrinkRetainingCapacity(before);
        return switch (err) {
            error.OutOfMemory, error.Canceled => return err,
            else => .unavailable,
        };
    };
}

fn compareMerge(p: Project, env: Env, d: *Doctor) !MergeStatus {
    const output = try evidence.runGit(p, env, &.{ "git", "rev-parse", "--git-path", "MERGE_HEAD", "--revs-only", "HEAD", "HEAD^1", "HEAD^2", "HEAD^3" }, 8192) orelse return .current;
    var lines = mem.tokenizeAny(u8, output, "\r\n");
    const path = lines.next() orelse return .current;
    const head = evidence.commitHash(lines.next() orelse return .current) orelse return .unavailable;
    const pending = p.root.readFileAlloc(p.io, path, p.arena, .limited(512)) catch |err| switch (err) {
        error.FileNotFound => null,
        else => return err,
    };
    const left = if (pending != null) head else lines.next() orelse return .current;
    const right = if (pending) |text| evidence.commitHash(mem.trimEnd(u8, text, "\r\n")) orelse return .unavailable else lines.next() orelse return .current;
    if (pending == null and lines.next() != null) return .unavailable;
    if (pending == null) {
        const changes = try evidence.runGit(p, env, &.{ "git", "-c", "core.fsmonitor=false", "status", "--porcelain=v1", "--no-renames", "-z", "--", ".lorebin/id", ".lorebin/records" }, 8192) orelse return .unavailable;
        if (changes.len != 0) return .current;
    }
    const bases = try evidence.runGit(p, env, &.{ "git", "merge-base", "--all", left, right }, 256) orelse return .unavailable;
    const base = evidence.commitHash(mem.trimEnd(u8, bases, "\r\n")) orelse return .unavailable;
    var trees: [3]Files = @splat(.empty);
    var blobs: Files = .empty;
    for ([_]Str{ base, left, right }, &trees) |commit, *tree| {
        const listing = try evidence.runGit(p, env, &.{ "git", "ls-tree", "-rz", commit, "--", ".lorebin/id", ".lorebin/records" }, 8 * 1024 * 1024) orelse return .unavailable;
        var entries = mem.tokenizeScalar(u8, listing, 0);
        while (entries.next()) |entry| {
            const meta, const name = mem.cutScalar(u8, entry, '\t') orelse return .unavailable;
            const key = if (mem.eql(u8, name, ".lorebin/id")) "id" else blk: {
                const relative = mem.cutPrefix(u8, name, ".lorebin/records/") orelse continue;
                const id = mem.cutSuffix(u8, relative, "/RECORD.md") orelse continue;
                if (!Project.isId(id)) return .unavailable;
                break :blk id;
            };
            const hash = evidence.commitHash(mem.cutPrefix(u8, meta, "100644 blob ") orelse return .unavailable) orelse return .unavailable;
            try tree.put(p.arena, key, hash);
            try blobs.put(p.arena, hash, "");
        }
        if (!tree.contains("id")) return .unavailable;
    }
    try readBlobs(p, env, &blobs);
    var views: [3]MergeView = undefined;
    var parsed: std.StringHashMapUnmanaged(*const Record) = .empty;
    for (&views, trees) |*view, tree| {
        const project_id = blobs.get(tree.get("id").?).?;
        if (!mem.eql(u8, mem.trimEnd(u8, project_id, "\r\n"), p.id)) return .unavailable;
        view.* = .{};
        for (tree.keys(), tree.values()) |id, hash| {
            if (!Project.isId(id)) continue;
            const slot = try parsed.getOrPut(p.arena, hash);
            if (!slot.found_existing or !mem.eql(u8, slot.value_ptr.*.summary.id, id)) {
                const bytes = blobs.get(hash).?;
                const rec = try p.arena.create(Record);
                rec.* = try Record.parseHistory(p.arena, id, bytes, try Record.revision(p.arena, bytes), .empty);
                slot.value_ptr.* = rec;
            }
            try view.records.put(p.arena, id, slot.value_ptr.*);
        }
        view.history = try Replacements.fromRecords(p.arena, view.records);
    }
    try checkMergeChanges(d, p.arena, views);
    return if (pending != null) .pending else .committed;
}

fn readBlobs(p: Project, env: Env, blobs: *Files) !void {
    const io = p.io;
    const local = try evidence.gitEnvironment(p, env);
    var child = try std.process.spawn(io, .{
        .argv = &.{ "git", "cat-file", "--batch" },
        .cwd = .{ .dir = p.root },
        .environ_map = &local,
        .stdin = .pipe,
        .stdout = .pipe,
        .stderr = .ignore,
    });
    defer child.kill(io);
    var buffers: std.Io.File.MultiReader.Buffer(1) = undefined;
    var stream: std.Io.File.MultiReader = undefined;
    stream.init(p.arena, io, buffers.toStreams(), &.{child.stdout.?});
    defer stream.deinit();
    const reader = stream.reader(0);
    const timeout: std.Io.Timeout = .{ .duration = .{ .clock = .awake, .raw = .fromSeconds(3) } };
    var remaining: usize = 16 * 1024 * 1024;
    for (blobs.keys(), blobs.values()) |hash, *data| {
        var request: [65]u8 = undefined;
        try child.stdin.?.writeStreamingAll(io, try std.fmt.bufPrint(&request, "{s}\n", .{hash}));
        const end = while (true) {
            if (mem.findScalar(u8, reader.buffered(), '\n')) |end| break end;
            if (reader.bufferedLen() > 128) return error.InvalidObject;
            try stream.fill(4096, timeout);
        };
        const line = mem.cutPrefix(u8, reader.buffered()[0..end], hash) orelse return error.InvalidObject;
        const len = try std.fmt.parseUnsigned(usize, mem.cutPrefix(u8, line, " blob ") orelse return error.InvalidObject, 10);
        if (len > remaining) return error.GitOutputTooLong;
        remaining -= len;
        reader.toss(end + 1);
        while (reader.bufferedLen() <= len) try stream.fill(4096, timeout);
        if (reader.buffered()[len] != '\n') return error.InvalidObject;
        data.* = try p.arena.dupe(u8, reader.buffered()[0..len]);
        reader.toss(len + 1);
    }
    child.stdin.?.close(io);
    child.stdin = null;
    if (!(try child.wait(io)).success()) return error.InvalidObject;
}

const MergeView = struct {
    records: Replacements.Records = .empty,
    history: Replacements = .{},

    fn current(v: MergeView, id: Str) ?*const Record {
        const rec = v.records.get(id) orelse return null;
        if (!v.history.isLatest(id) or rec.summary.disposition != null or Record.isUnapproved(rec.summary.status)) return null;
        return rec;
    }

    fn contrary(v: MergeView, arena: mem.Allocator, id: Str) !bool {
        const fact = v.current(id) orelse return false;
        if (fact.summary.type != .fact) return false;
        for (fact.actions) |action| {
            if (!mem.eql(u8, action.action, "assess") or Standing.withdrawn(fact.actions, action.id)) continue;
            const note = v.current(Standing.pin(action.get("note").?).?.id) orelse continue;
            if (note.summary.type != .note) continue;
            const result = try Standing.inspect(arena, .fromRecord(fact.*, false), action, false, .fromRecord(note.*, false), false, &.{});
            if (result.judgment == .contrary and result.standing == .current and result.applicability == .here) return true;
        }
        return false;
    }
};

fn checkMergeChanges(d: *Doctor, arena: mem.Allocator, views: [3]MergeView) !void {
    const original, const left, const right = views;
    var groups: std.StringArrayHashMapUnmanaged(std.ArrayList(Str)) = .empty;
    for (left.records.keys(), left.records.values()) |id, a| {
        if (original.records.contains(id)) continue;
        const b = right.records.get(id) orelse continue;
        if (!mem.eql(u8, a.summary.revision, b.summary.revision)) {
            try d.add(.{ .id = try d.project.arena.dupe(u8, id), .kind = .divergent_edit, .reason = "Both branches introduced different records under the same ID" });
        }
    }
    for (original.records.keys(), original.records.values()) |id, rec| {
        if (rec.summary.type == .fact and original.current(id) != null) {
            const key = try comparisonKey(arena, rec.domain(), rec.summary.title);
            const group = try groups.getOrPutValue(arena, key, .empty);
            try group.value_ptr.append(arena, id);
        }
        const a = left.records.get(id);
        const b = right.records.get(id);
        if (recordChanged(rec, a) and recordChanged(rec, b) and (a != null or b != null)) {
            var p = d.project;
            p.arena = arena;
            const reason: ?Str = if (a == null or b == null)
                "One branch edited a record that the other branch deleted"
            else if (!d.records.contains(id))
                "The merge removed a record that both branches edited"
            else if (recordChanged(a.?, b))
                try compareTimelines(arena, rec, a.?, b.?, try p.read(id))
            else
                null;
            if (reason) |text| try d.add(.{ .id = try d.project.arena.dupe(u8, id), .kind = .divergent_edit, .reason = text });
        }
        const current = d.records.get(id) orelse continue;
        if (current.domain.kind != .fact or current.inactive or !d.history.isLatest(id) or !rec.hasAssessments()) continue;
        for (d.assessments.get(id) orelse &.{}) |row| {
            if (row.judgment == .contrary and row.standing == .current and row.applicability == .here) break;
        } else {
            if (try original.contrary(arena, id) and try left.contrary(arena, id) and try right.contrary(arena, id)) {
                try d.add(.{ .id = try d.project.arena.dupe(u8, id), .kind = .lost_evidence, .reason = "Both branches retained contrary evidence. No contrary assessment still applies here." });
            }
        }
    }
    for (groups.values()) |group| {
        if (group.items.len < 2) continue;
        var a = false;
        var b = false;
        for (group.items) |id| {
            a = a or left.current(id) != null;
            b = b or right.current(id) != null;
            if (d.records.get(id)) |rec| if (!rec.unapproved and !rec.inactive and d.history.isLatest(id)) break;
        } else {
            if (!a or !b) continue;
            const ids = try d.project.arena.alloc(Str, group.items.len);
            for (ids, group.items) |*dest, id| dest.* = try d.project.arena.dupe(u8, id);
            try d.add(.{ .id = ids[0], .related = ids[1..], .kind = .lost_claim, .reason = "Each branch kept a matching fact. The merge leaves none of those facts current." });
        }
    }
}

fn recordChanged(original: *const Record, other: ?*const Record) bool {
    return !mem.eql(u8, original.summary.revision, (other orelse return true).summary.revision);
}

fn compareTimelines(arena: mem.Allocator, base: *const Record, left: *const Record, right: *const Record, combined: Record) !?Str {
    var original: std.StringHashMapUnmanaged(Str) = .empty;
    var merged: std.StringHashMapUnmanaged(Str) = .empty;
    for (base.actions) |action| try original.put(arena, action.id, try action.encode(arena));
    for (combined.actions) |action| try merged.put(arena, action.id, try action.encode(arena));
    for ([_]*const Record{ left, right }) |parent| {
        for (parent.actions) |action| {
            const saved = merged.get(action.id) orelse return "A timeline action from one branch is missing after the merge";
            const proposed = try action.encode(arena);
            if (mem.eql(u8, saved, proposed) or mem.eql(u8, original.get(action.id) orelse "", proposed)) continue;
            return "The merged timeline differs from an action changed on one branch";
        }
    }
    return null;
}

test "a failed last batch rolls back the index and cross-batch references survive a retry" {
    const testing = std.testing;
    const TestProject = @import("../TestProject.zig");
    const index = @import("../search/Index.zig");
    const sync = @import("../search/sync.zig");
    const source = @import("../search/source.zig");
    var tmp: TestProject = undefined;
    const project = try tmp.open();
    defer tmp.close();
    const io = project.io;
    const arena = project.arena;
    const records = project.records.?;
    const first = "000000000000";
    const last = "zzzzzzzzzzzz";
    const header = "# Check\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n";
    for (0..Catalog.Batches.size) |i| {
        const id = try arena.print("{d:0>12}", .{i});
        try records.createDir(io, id, .default_dir);
        try records.writeFile(io, .{
            .sub_path = try arena.print("{s}/RECORD.md", .{id}),
            .data = try TestProject.published(arena, id, if (i == 0) header ++ "- REQUIRES: " ++ last ++ "\n- SLUG: check\n" else header),
        });
    }
    try records.createDir(io, last, .default_dir);
    try records.writeFile(io, .{ .sub_path = last ++ "/RECORD.md", .data = "# Broken\n" });
    try testing.expectError(error.InvalidRecord, sync.refresh(project, &.{}));
    try testing.expect(index.cached(project, &.{first}) == null);
    try records.writeFile(io, .{
        .sub_path = last ++ "/RECORD.md",
        .data = try TestProject.published(arena, last, header ++ "- REQUIRES: " ++ first ++ "\n- SLUG: check\n"),
    });
    try testing.expectEqual(Catalog.Batches.size + 1, (try sync.refresh(project, &.{last})).added);
    var refs: Registry.References = .{ .init = undefined, .local = project, .registry = null };
    const issues = (try inspect(&refs)).issues.items;
    try testing.expectEqual(2, issues.len);
    try testing.expectEqualStrings("duplicate slug", issues[0].reason);
    try testing.expectEqualStrings(first, issues[0].related[0]);
    try testing.expectEqualStrings("cycle in requires links", issues[1].reason);
    try testing.expectEqualStrings(first, issues[1].target.?);
    const hits = try source.scan(project, .{ .id = last });
    try testing.expectEqual(1, hits.len);
    try testing.expectEqualStrings(first, hits[0].id.?);
    try testing.expectEqualStrings("- REQUIRES: " ++ last, hits[0].text);
    try testing.expectEqualStrings((try project.read(first)).summary.revision, hits[0].revision);
}

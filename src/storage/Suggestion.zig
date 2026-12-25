const Suggestion = @This();
const std = @import("std");
const diagnostic = @import("../model/diagnostics.zig").diagnostic;
const mem = std.mem;
const sql = @import("sqlite");
const sqlite = @import("sqlite.zig");
const Project = @import("Project.zig");
const State = @import("State.zig");
const Writer = @import("Writer.zig");
const Record = @import("../model/Record.zig");
const Registry = @import("Registry.zig");
const Str = []const u8;

const SuggestionState = Record.model.SuggestionState;
pub const Status = SuggestionState.Status;
pub const Box = SuggestionState.Box;

fn boxFilter(box: Box) Str {
    return switch (box) {
        .inbox => "recipient = ?1",
        .outbox => "sender = ?1 AND sender != recipient",
    };
}

id: Str,
state: SuggestionState,
sender_name: ?Str = null,
source: ?Str,
type: Record.Kind,
title: Str,
reason: ?Str = null,
properties: Str = "",
body: ?Str = null,
slug: ?Str = null,
local_tags: []const Str = &.{},
evidence: ?[]const Evidence = null,
request: ?Str = null,

const Evidence = struct { project: Str, section: Str, text: Str, event: Event };
const fields = "id, sender, recipient, source, kind, title, status, reason, record_id, properties, slug, tags, " ++
    \\CASE WHEN status = 'pending' THEN (
    \\  SELECT CASE WHEN event = 'changes_requested' THEN body END FROM suggestion_events
    \\  WHERE suggestion = suggestions.id AND (sender = recipient OR event != 'review')
    \\  ORDER BY sequence DESC LIMIT 1
    \\) END
;
const from = " FROM suggestions LEFT JOIN suggestion_metadata ON suggestion = id AND project = ?1";
const either_box = "(sender = ?1 OR recipient = ?1)";
const active = "status IN ('pending','accepting')";

fn select(r: Registry, mode: enum { summary, full, reservation }, where: Str) !*sql.sqlite3_stmt {
    const query = try r.arena.printSentinel("SELECT " ++ fields ++ ", {s}, sender_name{s}" ++ from ++ " WHERE {s}", .{
        if (mode == .summary) "NULL" else "body",
        if (mode == .reservation) ", checkout, merge_revision, source_is_origin" else "",
        where,
    }, 0);
    return sqlite.prepare(r.db, query);
}

pub fn formatSender(arena: mem.Allocator, id: Str, name: ?Str) !Str {
    return if (name) |label| arena.print("{s} ({s})", .{ label, id }) else id;
}

pub fn senderLabel(s: Suggestion, project: Project) !Str {
    if (s.sender_name == null and s.state.isLocal()) {
        if (try Registry.Slugs.checkoutName(project.arena, project.path)) |name|
            return project.arena.print("{s} (local project, {s})", .{ name, s.state.sender });
    }
    return formatSender(project.arena, s.state.sender, s.sender_name);
}

fn localSource(s: Suggestion, project: Str) ?Str {
    if (!mem.eql(u8, s.state.sender, project)) return null;
    const source = s.source orelse return null;
    const ref = Project.qualified(source) orelse return source;
    return if (mem.eql(u8, ref.project, project)) ref.id else null;
}

fn read(r: Registry, stmt: *sql.sqlite3_stmt) !Suggestion {
    const arena = r.arena;
    var tags: std.ArrayList(Str) = .empty;
    var items = mem.tokenizeScalar(u8, try sqlite.copyOptionalColumn(arena, stmt, 11) orelse "", ',');
    while (items.next()) |tag| try tags.append(arena, tag);
    return .{
        .id = try sqlite.copyColumn(arena, stmt, 0),
        .source = try sqlite.copyOptionalColumn(arena, stmt, 3),
        .type = std.meta.stringToEnum(Record.Kind, try sqlite.column(stmt, 4)) orelse return error.CorruptIndex,
        .title = try sqlite.copyColumn(arena, stmt, 5),
        .state = .{
            .sender = try sqlite.copyColumn(arena, stmt, 1),
            .recipient = try sqlite.copyColumn(arena, stmt, 2),
            .status = std.meta.stringToEnum(Status, try sqlite.column(stmt, 6)) orelse return error.CorruptIndex,
            .record_id = try sqlite.copyOptionalColumn(arena, stmt, 8),
        },
        .reason = try sqlite.copyOptionalColumn(arena, stmt, 7),
        .properties = try sqlite.copyColumn(arena, stmt, 9),
        .slug = try sqlite.copyOptionalColumn(arena, stmt, 10),
        .local_tags = tags.items,
        .request = try sqlite.copyOptionalColumn(arena, stmt, 12),
        .body = try sqlite.copyOptionalColumn(arena, stmt, 13),
        .sender_name = try sqlite.copyOptionalColumn(arena, stmt, 14),
    };
}

pub const Counts = struct { inbox: usize, outbox: usize };

pub fn counts(r: Registry, project: Str) !Counts {
    const stmt = try sqlite.prepare(r.db, comptime "SELECT count(*) FILTER (WHERE " ++ boxFilter(.inbox) ++
        "), count(*) FILTER (WHERE " ++ boxFilter(.outbox) ++ ") FROM suggestions WHERE " ++ either_box ++ " AND " ++ active);
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bind(stmt, 1, project);
    if (!try sqlite.step(stmt)) return error.CorruptIndex;
    return .{ .inbox = @intCast(sql.sqlite3_column_int64(stmt, 0)), .outbox = @intCast(sql.sqlite3_column_int64(stmt, 1)) };
}

pub const ListFilter = struct {
    box: Box,
    status: ?Status = null,
    all: bool = false,
    kind: ?Record.Kind = null,
    include_body: bool = false,
};

pub fn list(r: Registry, project: Str, selection: ListFilter) ![]const Suggestion {
    const scope = boxFilter(selection.box);
    const status: Str = if (selection.status != null)
        " AND status = ?2"
    else if (selection.all)
        ""
    else
        " AND " ++ active;
    const kind: Str = if (selection.kind != null) " AND kind = ?3" else "";
    const where = try r.arena.print("{s}{s}{s} ORDER BY suggestions.rowid DESC", .{ scope, status, kind });
    const stmt = try select(r, if (selection.include_body) .full else .summary, where);
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bind(stmt, 1, project);
    if (selection.status) |v| try sqlite.bind(stmt, 2, @tagName(v));
    if (selection.kind) |v| try sqlite.bind(stmt, 3, @tagName(v));
    var rows: std.ArrayList(Suggestion) = .empty;
    while (try sqlite.step(stmt)) try rows.append(r.arena, try read(r, stmt));
    return rows.items;
}

pub fn get(r: Registry, project: Str, box: ?Box, ref: Str) !Suggestion {
    const match: Str = if (Project.isSuggestionId(ref)) "id = ?2" else "(slug = ?2 OR substr(id, 1, length(?2)) = ?2)";
    const scope = if (box) |b| boxFilter(b) else either_box;
    const stmt = try select(r, .full, try r.arena.print("{s} AND {s} LIMIT 2", .{ match, scope }));
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ project, ref });
    if (!try sqlite.step(stmt)) return error.NoSuggestion;
    const item = try read(r, stmt);
    if (try sqlite.step(stmt)) {
        diagnostic(.red, "Multiple suggestions match '{s}'. Use the full ID.", .{ref});
        return error.Ambiguous;
    }
    return item;
}

pub fn asRecord(s: *const Suggestion, project: Project) !Record {
    var text = std.Io.Writer.Allocating.init(project.arena);
    try s.writeSubmission(&text.writer, .draft);
    var record = try Record.parseInState(project.arena, s.id, text.written(), "", .{ .suggested = s.state });
    record.summary.slug = s.slug;
    return record;
}

pub const View = struct {
    item: *const Suggestion,
    box: Box,
    record: ?*const Record = null,

    pub fn jsonStringify(v: View, writer: *std.json.Stringify) !void {
        try writer.beginObject();
        try writer.objectField("state");
        try writer.write(Record.State{ .suggested = v.item.state });
        try writer.objectField("box");
        try writer.write(v.box);
        inline for (@typeInfo(SuggestionState).@"struct".field_names) |name| {
            try writer.objectField(name);
            try writer.write(@field(v.item.state, name));
        }
        inline for (@typeInfo(Suggestion).@"struct".field_names) |name| {
            if (comptime mem.eql(u8, name, "state")) continue;
            try writer.objectField(name);
            try writer.write(@field(v.item, name));
        }
        if (v.record) |record| {
            inline for (.{ "subject", "conditions", "content", "files", "tags", "links" }) |name| {
                try writer.objectField(name);
                try writer.write(@field(record, name));
            }
        }
        try writer.endObject();
    }
};

pub fn view(s: *const Suggestion, project: Str) View {
    return .{ .item = s, .box = s.state.boxFor(project) };
}

fn checkRecipient(r: Registry, p: Project, recipient: Str) !void {
    if (mem.eql(u8, p.id, recipient)) return;
    for (try r.projectIds(p)) |target| {
        if (mem.eql(u8, target, recipient)) return;
    }
    return error.NotConnected;
}

pub const Event = enum { submitted, edited, review, changes_requested, follow_up, accepted, dismissed, withdrawn };

pub const Entry = struct {
    sequence: usize,
    timestamp: ?Str,
    event: Event,
    project: Str,
    reviewer: ?Str,
    section: ?Str,
    title: ?Str,
    text: ?Str,
    reason: ?Str,
    record_id: ?Str,
    branch: ?Str,
    commit: ?Str,
    revision: ?Str,
};

const Context = struct {
    branch: ?Str = null,
    commit: ?Str = null,
    revision: ?Str = null,

    fn capture(p: Project) Context {
        const result = std.process.run(p.arena, p.io, .{
            .argv = &.{ "git", "rev-parse", "HEAD", "--symbolic-full-name", "HEAD" },
            .cwd = .{ .dir = p.root },
            .stdout_limit = .limited(4096),
            .timeout = .{ .duration = .{ .clock = .awake, .raw = .fromSeconds(3) } },
        }) catch return .{};
        if (!result.term.success()) return .{ .branch = Project.gitBranch(p.arena, p.io, p.path) };
        var lines = mem.tokenizeAny(u8, result.stdout, "\r\n");
        const commit = lines.next();
        return .{ .commit = commit, .branch = mem.cutPrefix(u8, lines.next() orelse "", "refs/heads/") };
    }

    fn save(ctx: Context, r: Registry, id: Str, project: Str, event: Event, review: ?Review) !void {
        const section = if (review) |entry| entry.section else null;
        const text = if (review) |entry| mem.trimEnd(u8, entry.text, "\r\n") else null;
        const reviewer = if (review) |entry| entry.reviewer else null;
        try r.write(
            \\INSERT INTO suggestion_events(suggestion, project, event, section, body, reviewer, branch, commit_id, revision)
            \\VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING
        , .{ id, project, @tagName(event), section, text, reviewer, ctx.branch, ctx.commit, ctx.revision });
    }
};

const visible_events = " FROM suggestion_events WHERE suggestion = ?1 AND (project = ?2 OR event != 'review')";

pub fn withHistory(r: Registry, project: Str, ref: Str) !struct { Suggestion, []const Entry } {
    try sqlite.exec(r.db, "BEGIN");
    errdefer sqlite.exec(r.db, "ROLLBACK") catch {};
    const item = try get(r, project, null, ref);
    const entries = try item.history(r, project);
    try sqlite.exec(r.db, "COMMIT");
    return .{ item, entries };
}

pub fn history(s: Suggestion, r: Registry, project: Str) ![]const Entry {
    const stmt = try sqlite.prepare(r.db,
        \\SELECT event, timestamp, project, reviewer, section, body,
        \\       CASE WHEN project = ?2 THEN branch END,
        \\       CASE WHEN project = ?2 THEN commit_id END,
        \\       CASE WHEN project = ?2 THEN revision END
    ++ visible_events ++ " ORDER BY sequence");
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ s.id, project });
    var entries: std.ArrayList(Entry) = .empty;
    while (try sqlite.step(stmt)) {
        const event = std.meta.stringToEnum(Event, try sqlite.column(stmt, 0)) orelse return error.CorruptIndex;
        const body = try sqlite.copyOptionalColumn(r.arena, stmt, 5);
        const version: ?Content = switch (event) {
            .submitted, .edited => if (body) |text| Content.parse(text) catch return error.CorruptIndex else null,
            else => null,
        };
        try entries.append(r.arena, .{
            .sequence = entries.items.len + 1,
            .event = event,
            .timestamp = try sqlite.copyOptionalColumn(r.arena, stmt, 1),
            .project = try sqlite.copyColumn(r.arena, stmt, 2),
            .reviewer = try sqlite.copyOptionalColumn(r.arena, stmt, 3),
            .section = try sqlite.copyOptionalColumn(r.arena, stmt, 4),
            .title = if (version) |v| v.title else null,
            .text = if (version) |v| v.body else if (event == .submitted) s.body else body,
            .reason = if (event == .dismissed or event == .withdrawn) s.reason else null,
            .record_id = if (event == .accepted) s.state.record_id else null,
            .branch = try sqlite.copyOptionalColumn(r.arena, stmt, 6),
            .commit = try sqlite.copyOptionalColumn(r.arena, stmt, 7),
            .revision = try sqlite.copyOptionalColumn(r.arena, stmt, 8),
        });
    }
    return entries.items;
}

pub fn loadEvidence(s: *Suggestion, r: Registry, project: Str) !void {
    const stmt = try sqlite.prepare(r.db, "SELECT project, section, body, event" ++ visible_events ++ " AND event IN ('review','changes_requested','follow_up') ORDER BY sequence");
    defer _ = sql.sqlite3_finalize(stmt);
    try sqlite.bindAll(stmt, .{ s.id, project });
    var entries: std.ArrayList(Evidence) = .empty;
    while (try sqlite.step(stmt)) try entries.append(r.arena, .{
        .project = try sqlite.copyColumn(r.arena, stmt, 0),
        .section = try sqlite.copyColumn(r.arena, stmt, 1),
        .text = try sqlite.copyColumn(r.arena, stmt, 2),
        .event = std.meta.stringToEnum(Event, try sqlite.column(stmt, 3)) orelse return error.CorruptIndex,
    });
    s.evidence = entries.items;
}

pub const Review = struct {
    text: Str,
    section: Str,
    reviewer: ?Str = null,
};

pub fn respond(r: Registry, p: Project, ref: Str, event: Event, review: Review) !Suggestion {
    const box: Box = switch (event) {
        .review, .changes_requested => .inbox,
        .follow_up => .outbox,
        else => unreachable,
    };
    const ctx = Context.capture(p);
    try sqlite.exec(r.db, "BEGIN IMMEDIATE");
    errdefer sqlite.exec(r.db, "ROLLBACK") catch {};
    const here = p.id;
    const item = try get(r, here, box, ref);
    if (item.state.status != .pending) return error.NotPending;
    try checkRecipient(r, p, item.state.recipient);
    try ctx.save(r, item.id, here, event, review);
    return finishEdit(r, here, item.id);
}

fn finishEdit(r: Registry, here: Str, id: Str) !Suggestion {
    var item = try get(r, here, null, id);
    try sqlite.exec(r.db, "COMMIT");
    item.body = null;
    return item;
}

pub const Content = struct {
    title: Str,
    body: Str,

    fn same(a: Content, b: Content) bool {
        return mem.eql(u8, a.title, b.title) and mem.eql(u8, a.body, b.body);
    }

    pub fn markdown(c: Content, arena: mem.Allocator) !Str {
        return arena.print("# {s}\n\n{s}", .{ c.title, c.body });
    }

    fn parse(text: Str) !Content {
        if (!mem.startsWith(u8, text, "# ")) return error.InvalidInput;
        const line, const rest = mem.cutScalar(u8, text[2..], '\n') orelse .{ text[2..], "" };
        const title = mem.trim(u8, line, " \t\r");
        if (title.len == 0 or mem.findScalar(u8, title, '\r') != null) return error.InvalidInput;
        const body = mem.cutPrefix(u8, rest, "\r\n") orelse mem.cutPrefix(u8, rest, "\n") orelse rest;
        return .{ .title = title, .body = body };
    }

    pub fn fromEditor(c: Content, text: Str) !Content {
        var result = try parse(text);
        result.body = mem.trimEnd(u8, result.body, "\r\n");
        if (mem.eql(u8, result.body, mem.trimEnd(u8, c.body, "\r\n"))) result.body = c.body;
        return result;
    }
};

pub fn content(s: Suggestion) Content {
    return .{ .title = s.title, .body = s.body.? };
}

pub fn checkEditable(s: Suggestion) !void {
    if (!s.state.isLocal()) return error.ExternalSuggestion;
    if (s.state.status != .pending) return error.NotPending;
}

fn saveContent(item: Suggestion, r: Registry, updated: Suggestion, ctx: Context) !void {
    const fingerprint = try updated.digest(r.arena);
    if (try matching(r, item.state.sender, fingerprint)) |other| {
        diagnostic(.red, "The edited suggestion matches {s}. The original was left unchanged.", .{other.id});
        return error.PossibleDuplicate;
    }
    try r.write(
        \\UPDATE suggestion_events SET section = 'Revision 1', body = ?
        \\WHERE suggestion = ? AND event = 'submitted' AND body IS NULL
    , .{ try item.content().markdown(r.arena), item.id });
    try r.write(
        \\INSERT INTO suggestion_events(suggestion, project, event, section, body, branch, commit_id)
        \\SELECT ?1, ?2, 'edited', 'Revision ' || (count(*) + 2), ?3, ?4, ?5
        \\FROM suggestion_events WHERE suggestion = ?1 AND event = 'edited'
    , .{ item.id, item.state.sender, try updated.content().markdown(r.arena), ctx.branch, ctx.commit });
    try r.write("UPDATE suggestions SET title = ?, body = ?, fingerprint = ? WHERE id = ?", .{ updated.title, updated.body, fingerprint, item.id });
}

pub fn edit(s: Suggestion, r: Registry, p: Project, replacement: ?Content, edits: []const Record.Edit) !Suggestion {
    var updated = s;
    if (replacement) |change| {
        updated.title = change.title;
        updated.body = change.body;
    }
    const changed = if (replacement) |change| !s.content().same(change) else false;
    if (changed) try p.validateLinks(try updated.asRecord(p));
    const ctx = if (changed) Context.capture(p) else Context{};
    try sqlite.exec(r.db, "BEGIN IMMEDIATE");
    errdefer sqlite.exec(r.db, "ROLLBACK") catch {};
    const here = p.id;
    var item = try get(r, here, null, s.id);
    const id = item.id;
    if (replacement != null) {
        try item.checkEditable();
        if (!item.content().same(s.content())) return error.StaleSuggestion;
        if (changed) try item.saveContent(r, updated, ctx);
    }
    if (edits.len == 0) return finishEdit(r, here, id);
    var tags: std.StringArrayHashMapUnmanaged(void) = .empty;
    for (item.local_tags) |tag| try tags.put(r.arena, tag, {});
    var guard: ?std.Io.File = null;
    defer if (guard) |file| file.close(p.io);
    for (edits) |change| {
        const field = change.field;
        if (mem.eql(u8, field.key, "SLUG")) {
            if (field.value) |slug| guard = try p.lockSlug(r, id, slug);
            item.slug = field.value;
        } else {
            const tag = field.value.?;
            if (field.action == .add) try tags.put(r.arena, tag, {}) else _ = tags.orderedRemove(tag);
        }
    }
    try r.write(
        \\INSERT INTO suggestion_metadata(project, suggestion, slug, tags) VALUES (?, ?, ?, ?)
        \\ON CONFLICT(project, suggestion) DO UPDATE SET slug = excluded.slug, tags = excluded.tags
    , .{ here, id, item.slug, try mem.join(r.arena, ",", tags.keys()) });
    return finishEdit(r, here, id);
}

fn writeSubmission(s: Suggestion, writer: *std.Io.Writer, format: enum { draft, record, quote }) !void {
    if (format == .draft) try writer.print("# {s}\n\n- TYPE: {t}\n", .{ s.title, s.type });
    if (format == .quote) try writer.print("{s}\n", .{s.title});
    if (s.state.isLocal()) {
        if (s.source) |id| try writer.print("- SOURCE: {s}\n", .{id});
    } else {
        try writer.print("- ORIGIN: {s}/{s}\n", .{ s.state.sender, s.source orelse return error.CorruptIndex });
    }
    if (format != .draft) if (s.sender_name) |name| try writer.print("- SENDER: {s}\n", .{name});
    if (format == .record) try writer.print("- SUGGESTION: {s}\n", .{s.id});
    try writer.writeAll(s.properties);
    const body = s.body orelse "";
    if (body.len != 0) try writer.print("\n{s}\n", .{mem.trimEnd(u8, body, "\r\n")});
}

fn markdown(s: Suggestion, project: Project) !Str {
    const arena = project.arena;
    var properties = std.Io.Writer.Allocating.init(arena);
    try s.writeSubmission(&properties.writer, .record);
    return Record.render(arena, project.io, s.title, s.type, properties.written());
}

pub const Preview = struct {
    id: Str,
    record: Record.Summary,
    root: Str,
    branch: ?Str,
    commit: ?Str,
    text: Str,
    revision: Str,
};

pub fn preview(s: Suggestion, r: Registry, p: Project, record: Record) !Preview {
    return try s.previewIfMissing(r, p, record) orelse error.SuggestionConflict;
}

fn previewIfMissing(s: Suggestion, r: Registry, p: Project, record: Record) !?Preview {
    const arena = p.arena;
    const heading = try arena.print("Suggestion {s}", .{s.id});
    for (record.sections) |section| {
        if (section.level == 2 and mem.eql(u8, section.heading, heading)) return null;
    }
    if (s.state.status == .accepted) return error.SuggestionConflict;
    if (record.summary.type != .fact and record.summary.type != .task) return error.RuleTarget;
    if (record.summary.type == .task) try record.workflow.?.checkEditable();
    try record.checkNewSection();
    var report = std.Io.Writer.Allocating.init(arena);
    try s.writeSubmission(&report.writer, .quote);
    const replies = try sqlite.prepare(r.db, "SELECT section, body FROM suggestion_events WHERE suggestion = ? AND event = 'follow_up' ORDER BY sequence");
    defer _ = sql.sqlite3_finalize(replies);
    try sqlite.bind(replies, 1, s.id);
    while (try sqlite.step(replies)) {
        try report.writer.print("\n{s}\n\n{s}\n", .{ try sqlite.column(replies, 0), try sqlite.column(replies, 1) });
    }
    const nl: Str = if (mem.find(u8, record.text, "\r\n") != null) "\r\n" else "\n";
    var addition = std.Io.Writer.Allocating.init(arena);
    if (!mem.endsWith(u8, record.text, "\n")) try addition.writer.writeAll(nl);
    try addition.writer.print("{s}## {s}{s}{s}", .{ nl, heading, nl, nl });
    var lines = mem.splitScalar(u8, mem.trimEnd(u8, report.written(), "\r\n"), '\n');
    while (lines.next()) |raw| {
        const line = mem.trimEnd(u8, raw, "\r");
        if (line.len == 0) try addition.writer.writeByte('>') else try addition.writer.print("> {s}", .{line});
        try addition.writer.writeAll(nl);
    }
    const text = addition.written();
    const ctx = Context.capture(p);
    const revision = try Record.revision(arena, try mem.join(arena, "\x00", &.{
        p.id, try Registry.stamp(p), ctx.branch orelse "", ctx.commit orelse "", record.summary.id, record.summary.revision, text,
    }));
    return .{
        .id = s.id,
        .record = record.summary,
        .root = p.path,
        .branch = ctx.branch,
        .commit = ctx.commit,
        .text = text,
        .revision = revision,
    };
}

pub fn digest(suggestion: Suggestion, arena: mem.Allocator) !Str {
    const parts = [_]Str{
        suggestion.state.sender, suggestion.state.recipient, suggestion.source orelse "", @tagName(suggestion.type), suggestion.title, suggestion.body.?, suggestion.properties,
    };
    return Record.revision(arena, try mem.join(arena, "\x00", if (suggestion.properties.len == 0) parts[0..6] else &parts));
}

fn matching(r: Registry, sender: Str, fingerprint: Str) !?Suggestion {
    const lookup = try select(r, .full, "fingerprint = ? ORDER BY suggestions.rowid DESC LIMIT 1");
    defer _ = sql.sqlite3_finalize(lookup);
    try sqlite.bindAll(lookup, .{ sender, fingerprint });
    return if (try sqlite.step(lookup)) try read(r, lookup) else null;
}

pub fn send(r: Registry, p: Project, suggestion: Suggestion, resubmit: bool) !Suggestion {
    try p.validateLinks(try suggestion.asRecord(p));
    const fingerprint = try suggestion.digest(r.arena);
    var ctx = Context.capture(p);
    if (suggestion.localSource(p.id)) |id| {
        const record = p.read(id) catch null;
        if (record) |item| ctx.revision = item.summary.revision;
    }
    try sqlite.exec(r.db, "BEGIN IMMEDIATE");
    errdefer sqlite.exec(r.db, "ROLLBACK") catch {};
    try checkRecipient(r, p, suggestion.state.recipient);

    if (try matching(r, suggestion.state.sender, fingerprint)) |previous| {
        if (previous.state.status != .withdrawn and !(previous.state.status == .dismissed and resubmit)) {
            try sqlite.exec(r.db, "COMMIT");
            return previous;
        }
    }

    var item = suggestion;
    item.sender_name = (try r.slugs()).forCheckout(item.state.sender, p.path) orelse try Registry.Slugs.checkoutName(r.arena, p.path);
    while (true) {
        try r.write("INSERT INTO suggestions(id,sender,recipient,source,kind,title,body,fingerprint,properties,sender_name) VALUES (?,?,?,?,?,?,?,?,?,?) ON CONFLICT(id) DO NOTHING", .{
            item.id, item.state.sender, item.state.recipient, item.source, @tagName(item.type), item.title, item.body.?, fingerprint, item.properties, item.sender_name,
        });
        if (sql.sqlite3_changes(r.db) != 0) break;
        item.id = try Project.newSuggestionId(r.arena, r.io);
    }
    try ctx.save(r, item.id, item.state.sender, .submitted, null);
    try sqlite.exec(r.db, "COMMIT");
    return item;
}

pub fn finish(r: Registry, p: Project, id: Str, box: Box, reason: ?Str) !Suggestion {
    const project = p.id;
    const ctx = Context.capture(p);
    try sqlite.exec(r.db, "BEGIN IMMEDIATE");
    errdefer sqlite.exec(r.db, "ROLLBACK") catch {};
    const update = try r.arena.printSentinel("UPDATE suggestions SET status = ?2, reason = ?3 WHERE status = 'pending' AND id = ?4 AND {s}", .{boxFilter(box)}, 0);
    const event: Event = if (box == .inbox) .dismissed else .withdrawn;
    try r.write(update, .{ project, @tagName(event), reason, id });
    const result = try get(r, project, box, id);
    if (sql.sqlite3_changes(r.db) == 0) return error.NotPending;
    try ctx.save(r, id, project, event, null);
    try sqlite.exec(r.db, "COMMIT");
    return result;
}

pub const Target = struct { id: Str, revision: Str };

fn checkAcceptance(s: Suggestion, state: State, p: Project) !void {
    if (try state.acceptance() == .disabled) return error.AcceptanceDisabled;
    if (s.localSource(p.id)) |source| {
        if (!try p.hasRecord(source)) return error.MissingRecord;
    }
}

fn localSourceUnavailable(s: Suggestion, r: Registry, p: Project) !bool {
    const source = s.localSource(p.id) orelse return false;
    if (try p.hasRecord(source)) return false;
    for (try r.worktrees(p)) |other| {
        const peer = try r.checkout(p.id, other.path, other.key) orelse continue;
        defer peer.close();
        if (try peer.hasRecord(source)) return false;
    }
    return true;
}

fn withOrigin(s: Suggestion, p: Project) !Suggestion {
    const source = s.localSource(p.id) orelse return error.CorruptIndex;
    var detached = s;
    detached.source = null;
    detached.properties = try p.arena.print("- ORIGIN: {s}/{s}\n{s}", .{ s.state.sender, source, s.properties });
    return detached;
}

fn prepareMerge(s: Suggestion, r: Registry, p: Project, expected: Str, actor: ?Str) !Writer.Reservation {
    const record = try p.read(s.state.record_id.?);
    if (record.summary.disposition == .paused or record.summary.disposition == .withdrawn) return error.ActionEnded;
    const plan = if (s.state.status == .pending)
        try s.preview(r, p, record)
    else
        try s.previewIfMissing(r, p, record) orelse return .{ .acknowledge = record.recordRevision() };
    if (!mem.eql(u8, plan.revision, expected)) {
        if (s.state.status == .pending) return error.StaleMerge;
        diagnostic(.red, "Record {s} or its Git state changed after reservation. Retry 'lorebin accept {s}' in the original checkout with the reviewed branch, commit and record contents.", .{ record.summary.id, s.id });
        return error.StaleReservation;
    }
    const text = try mem.concat(p.arena, u8, &.{ record.text, plan.text });
    const rec = try Record.parse(p.arena, record.summary.id, text, null);
    return .{ .append = .{ .record = try s.recordAcceptance(p, rec, actor, true), .base = record.recordRevision() } };
}

fn prepareCreation(s: Suggestion, publication: Suggestion, project: Project, actor: ?Str) !Writer.Reservation {
    const id = s.state.record_id.?;
    if (try project.hasRecord(id)) {
        const existing = project.read(id) catch |err| if (err == error.InvalidRecord) return error.SuggestionConflict else return err;
        if (!mem.eql(u8, existing.suggestion orelse "", s.id)) return error.SuggestionConflict;
        return .{ .acknowledge = existing.recordRevision() };
    }
    if (s.state.status == .accepted) return error.MissingRecord;
    if (s.state.status == .accepting) try project.validateLinks(try publication.asRecord(project));
    const rec = try Record.parse(project.arena, id, try publication.markdown(project), null);
    return .{ .create = try s.recordAcceptance(project, rec, actor, false) };
}

pub fn checkType(s: Suggestion, expected: ?Record.Kind) !void {
    if (expected) |kind| {
        if (s.type != kind) {
            diagnostic(.red, "Suggestion {s} has type {t}. Expected {t}. Check it with 'lorebin show {s}'.", .{ s.id, s.type, kind, s.id });
            return error.SuggestionType;
        }
    }
}

pub const Acceptance = struct {
    actor: ?Str = null,
    expected: ?Record.Kind = null,
    into: ?Target = null,
    reviewed: ?Content = null,
};

fn recordAcceptance(s: Suggestion, p: Project, rec: Record, actor: ?Str, merge: bool) !Record {
    var event = if (merge)
        try Record.Timeline.edit(p.arena, rec, try Project.newId(p.arena, p.io), .{ .at = try Record.timestamp(p.arena, p.io), .actor = actor })
    else
        try Record.Timeline.creation(p.arena, rec, actor);
    event.source = if (Project.qualified(s.source orelse "")) |ref|
        .{ .project_id = ref.project, .record_id = ref.id }
    else
        .{ .project_id = s.state.sender, .name = s.sender_name, .record_id = s.source };
    try event.put(p.arena, "suggestion", s.id);
    try @import("Decisions.zig").bindBases(p, rec, &event);
    return rec.withAction(p.arena, event);
}

pub fn accept(r: Registry, state: State, id: Str, options: Acceptance) !Suggestion {
    try Writer.recover(state, r);
    const p = state.project;
    const into = options.into;
    const lock = try p.lockWrite(null);
    defer lock.close(p.io);
    if (!mem.eql(u8, p.id, try p.readProjectId("id") orelse "")) return error.WrongCheckout;
    var project = p;
    const opened = if (project.records == null) try project.openRecords() else null;
    defer if (opened) |dir| dir.close(project.io);
    if (opened) |dir| project.records = dir;
    const checkout = try Registry.stamp(project);
    var local = state;
    local.project = project;
    const writer = Writer.init(local, r);
    var guard: ?std.Io.File = null;
    defer if (guard) |file| file.close(p.io);
    var s, const publication, const effect = blk: {
        try sqlite.exec(r.db, "BEGIN IMMEDIATE");
        errdefer sqlite.exec(r.db, "ROLLBACK") catch {};
        var merge_revision: ?Str = null;
        var source_is_origin = false;
        var row = row_blk: {
            const stmt = try select(r, .reservation, "id = ?2 AND recipient = ?1");
            defer _ = sql.sqlite3_finalize(stmt);
            try sqlite.bindAll(stmt, .{ project.id, id });
            if (!try sqlite.step(stmt)) return error.NoSuggestion;
            if (try sqlite.optionalColumn(stmt, 15)) |key| {
                if (!mem.eql(u8, checkout, key)) return error.WrongCheckout;
            }
            merge_revision = try sqlite.copyOptionalColumn(r.arena, stmt, 16);
            source_is_origin = sql.sqlite3_column_int(stmt, 17) != 0;
            break :row_blk try read(r, stmt);
        };
        try row.checkType(options.expected);
        if (options.reviewed) |reviewed| if (!reviewed.same(row.content())) return error.StaleSuggestion;
        if (row.state.status == .pending) source_is_origin = try row.localSourceUnavailable(r, project);
        const submission = if (source_is_origin) try row.withOrigin(project) else row;
        switch (row.state.status) {
            .dismissed, .withdrawn => return error.NotPending,
            .pending => {
                try submission.checkAcceptance(state, project);
                if (row.type == .rule and into == null and options.expected == null) return error.RuleApproval;
                if (into == null) try project.validateLinks(try submission.asRecord(project));
                const reserved = if (into) |target| target.id else while (true) {
                    const candidate = try Project.newId(project.arena, project.io);
                    if (!try project.hasRecord(candidate)) break candidate;
                };
                if (into) |target| merge_revision = target.revision;
                try r.write("UPDATE suggestions SET status = 'accepting', record_id = ?, checkout = ?, merge_revision = ?, source_is_origin = ? WHERE id = ?", .{ reserved, checkout, merge_revision, @intFromBool(source_is_origin), id });
                row.state.record_id = reserved;
            },
            .accepting, .accepted => if (into) |target| {
                if (!mem.eql(u8, row.state.record_id orelse "", target.id) or !mem.eql(u8, merge_revision orelse "", target.revision))
                    return error.SuggestionConflict;
            },
        }
        const target_id = row.state.record_id orelse return error.CorruptIndex;
        if (!Project.isId(target_id)) return error.CorruptIndex;
        const effect = if (merge_revision) |expected| prepare: {
            if (!try project.hasRecord(target_id)) return error.MissingRecord;
            guard = try project.lockWrite(target_id);
            break :prepare try row.prepareMerge(r, project, expected, options.actor);
        } else try row.prepareCreation(submission, project, options.actor);
        try effect.check(writer);
        try sqlite.exec(r.db, "COMMIT");
        break :blk .{ row, submission, effect };
    };
    const record_id = s.state.record_id.?;
    const revision = if (effect == .acknowledge) effect.acknowledge else published: {
        try local.exec("BEGIN IMMEDIATE");
        errdefer local.rollback();
        var reply = staged: {
            errdefer if (effect == .append and s.state.status == .pending) r.write("UPDATE suggestions SET status = 'pending', record_id = NULL, checkout = NULL, merge_revision = NULL WHERE id = ?", .{id}) catch {};
            try publication.checkAcceptance(state, project);
            break :staged try writer.stageReserved(effect);
        };
        if (guard) |file| {
            file.close(p.io);
            guard = null;
        }
        try writer.commit(&reply, null);
        break :published Record.RecordRevision.init(reply.record.?.revision);
    };
    if (s.state.status != .accepted) {
        errdefer diagnostic(.yellow, "Record {s} exists. Retry 'lorebin accept {s}' in this checkout to finish the registry update.", .{ record_id, id });
        var ctx = Context.capture(project);
        ctx.revision = revision.bytes;
        try sqlite.exec(r.db, "BEGIN IMMEDIATE");
        errdefer sqlite.exec(r.db, "ROLLBACK") catch {};
        try r.write("UPDATE suggestions SET status = 'accepted' WHERE id = ?", .{id});
        try ctx.save(r, id, project.id, .accepted, null);
        try sqlite.exec(r.db, "COMMIT");
        s.state.status = .accepted;
        s.request = null;
    }
    return s;
}

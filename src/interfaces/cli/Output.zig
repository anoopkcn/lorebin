pub const json_version = 4;
const lorebin = @import("lorebin");
const Output = @This();
const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const Color = Io.Terminal.Color;
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const ShortIds = lorebin.storage.ShortIds;
const Record = lorebin.Record;
const Passage = lorebin.search.retrieval.Passage;
const Assessment = lorebin.storage.evidence.Assessment;
const Suggestion = lorebin.storage.Suggestion;
const Str = []const u8;

pub const terminal = struct {
    pub const id_color: Color = .cyan;
    pub const title_color: ?Color = null;
    pub threadlocal var capture: ?*Io.Writer = null;
    pub var color_allowed = false;

    fn print(t: Io.Terminal, color: ?Color, comptime fmt: Str, args: anytype) !void {
        if (t.mode == .no_color or color == null) return t.writer.print(fmt, args);
        try t.setColor(color.?);
        try t.writer.print(fmt, args);
        try t.setColor(.reset);
    }

    pub fn write(t: Io.Terminal, color: ?Color, text: Str) !void {
        try print(t, color, "{s}", .{text});
    }

    pub fn line(t: Io.Terminal, color: ?Color, comptime fmt: Str, args: anytype) !void {
        try print(t, color, fmt, args);
        try t.writer.writeByte('\n');
    }

    pub const Key = struct {
        text: Str,
        unique: ?usize = null,

        fn write(key: Key, t: Io.Terminal) !void {
            const end = key.unique orelse key.text.len;
            try terminal.write(t, id_color, key.text[0..end]);
            if (end < key.text.len) try terminal.write(t, .dim, key.text[end..]);
        }
    };

    pub fn idAndTitle(t: Io.Terminal, id: Str, title: Str) !void {
        try write(t, id_color, id);
        try t.writer.writeAll("  ");
        try line(t, title_color, "{s}", .{title});
    }

    fn lockStderr(buffer: []u8) Io.Terminal {
        var t = std.debug.lockStderr(buffer).terminal();
        if (!color_allowed or !(Io.File.stderr().isTty(std.Options.debug_io) catch false)) t.mode = .no_color;
        return t;
    }

    pub fn diagnostic(color: Color, comptime fmt: Str, args: anytype) void {
        if (capture) |w| return w.print(fmt ++ "\n", args) catch {};
        var buffer: [256]u8 = undefined;
        const t = lockStderr(&buffer);
        defer std.debug.unlockStderr();
        line(t, color, fmt, args) catch {};
    }

    pub fn diagnosticCandidate(id: Str, title: Str) void {
        if (capture) |w| return w.print("{s}  {s}\n", .{ id, title }) catch {};
        var buffer: [256]u8 = undefined;
        const t = lockStderr(&buffer);
        defer std.debug.unlockStderr();
        idAndTitle(t, id, title) catch {};
    }

    pub fn wrapped(term: Io.Terminal, columns: usize, indent: usize, text: Str, color: ?Color) !void {
        const w = term.writer;
        var lines = mem.splitScalar(u8, text, '\n');
        var first = true;
        while (lines.next()) |part| {
            var rest = mem.trimEnd(u8, part, "\r");
            while (true) {
                if (!first and rest.len != 0) try w.splatByteAll(' ', indent);
                first = false;
                const end = if (columns > indent) lineEnd(rest, indent, columns) else rest.len;
                try write(term, color, rest[0..end]);
                try w.writeByte('\n');
                if (end == rest.len) break;
                rest = mem.trimStart(u8, rest[end..], " \t");
                if (rest.len == 0) break;
            }
        }
    }

    pub fn titleWidth(title: Str, columns: usize) usize {
        if (columns < 48) return columns;
        const end = lineEnd(title, 0, columns);
        return if (end < title.len and title.len - end < 16) columns - 16 else columns;
    }

    fn glyph(text: Str, pos: usize, col: usize) struct { len: usize, width: usize } {
        const c = text[pos];
        const n = std.unicode.utf8ByteSequenceLength(c) catch 1;
        const len: usize = if (n <= text.len - pos) n else 1;
        const cp = if (len == 1) c else std.unicode.utf8Decode(text[pos..][0..len]) catch c;
        return .{ .len = len, .width = switch (cp) {
            '\t' => 8 - col % 8,
            0x300...0x36f, 0x200d, 0xfe00...0xfe0f => 0,
            0x1100...0x115f, 0x2e80...0xa4cf, 0xac00...0xd7a3, 0xf900...0xfaff, 0xff01...0xff60, 0x1f300...0x1faff, 0x20000...0x3fffd => 2,
            else => 1,
        } };
    }

    pub fn endColumn(text: Str, start: usize) usize {
        var col = start;
        var pos: usize = 0;
        while (pos < text.len) {
            const g = glyph(text, pos, col);
            col += g.width;
            pos += g.len;
        }
        return col;
    }

    pub fn lineEnd(text: Str, indent: usize, columns: usize) usize {
        var col = indent;
        var pos: usize = 0;
        var boundary: usize = 0;
        var split_path = true;
        while (pos < text.len) {
            const c = text[pos];
            if (c == ' ' or c == '\t') {
                boundary = pos;
                split_path = false;
            }
            const g = glyph(text, pos, col);
            col += g.width;
            if (col > columns) {
                if (boundary != 0) return boundary;
                return if (pos == 0) g.len else pos;
            }
            pos += g.len;
            if (split_path and (c == '/' or c == '\\') and pos > 1) boundary = pos;
        }
        return pos;
    }

    pub fn age(arena: mem.Allocator, now: u64, timestamp: ?Str) !Str {
        const at = timestamp orelse return "";
        if (!Record.validTimestamp(at)) return "";
        const elapsed = (now -| lorebin.Check.timestampMillis(at)) / std.time.ms_per_s;
        if (elapsed < 60) return "now";
        if (elapsed < 3600) return arena.print("{d}m ago", .{elapsed / 60});
        if (elapsed < 86400) return arena.print("{d}h ago", .{elapsed / 3600});
        return arena.print("{d}d ago", .{elapsed / 86400});
    }

    pub fn metadata(t: Io.Terminal, columns: usize, after_id: enum { spaced, dotted }, id: Key, fields: []const ?Str) !void {
        var used: usize = 0;
        if (columns != 0 and id.text.len > columns) {
            try wrapped(t, columns, 0, id.text, id_color);
        } else {
            try id.write(t);
            used = id.text.len;
        }
        for (fields, 0..) |part, i| {
            const text = part orelse continue;
            if (text.len == 0) continue;
            const space = i == 0 and after_id == .spaced;
            const gap: usize = if (space) 2 else 3;
            if (used > 0 and columns != 0 and used + gap + text.len > columns) {
                try t.writer.writeByte('\n');
                used = 0;
            } else if (used > 0) {
                try write(t, .dim, if (space) "  " else " · ");
                used += gap;
            }
            if (columns != 0 and text.len > columns) {
                try wrapped(t, columns, 0, text, .dim);
                used = 0;
            } else {
                try write(t, .dim, text);
                used += text.len;
            }
        }
        if (used != 0) try t.writer.writeByte('\n');
    }
};

pub const diagnostic = terminal.diagnostic;
pub const diagnosticCandidate = terminal.diagnosticCandidate;

pub const List = struct {
    term: Io.Terminal,
    columns: usize = 0,
    key_width: usize = Project.id_len,
    table_column: ?usize = null,
    short_ids: ?ShortIds = null,
    spaced: bool = false,
    started: bool = false,
    shared_paths: bool = false,
    layout: enum { details, compact } = .details,

    const label_width: usize = 16;

    fn itemId(entry: anytype) Str {
        if (@TypeOf(entry) == Suggestion.View) return entry.item.id;
        return if (@hasField(@TypeOf(entry), "id")) entry.id else entry.record.id;
    }

    pub fn abbreviate(self: *List, project: Project, registry: ?Registry, items: anytype) void {
        var keys: [64]Str = undefined;
        const displayed = if (items.len <= keys.len) blk: {
            for (items, 0..) |entry, i| keys[i] = itemId(entry);
            break :blk keys[0..items.len];
        } else null;
        self.short_ids = ShortIds.load(project, registry, displayed) catch null;
        if (self.short_ids != null) self.key_width = 0;
        for (items) |entry| self.measure(itemId(entry));
    }

    pub fn displayKey(self: List, id: Str) terminal.Key {
        const ids = self.short_ids orelse return .{ .text = id };
        return .{ .text = ids.shorten(id), .unique = ids.uniqueLen(id) };
    }

    pub fn measure(self: *List, id: Str) void {
        self.key_width = @max(self.key_width, self.displayKey(id).text.len);
    }

    pub fn recordLabel(kind: Record.Kind, status: ?Str) Str {
        if (kind != .task) return @tagName(kind);
        return if (mem.eql(u8, status.?, "CLOSED")) "closed task" else "open task";
    }

    pub fn dispositionLabel(buf: []u8, kind: Record.Kind, disposition: Record.Standing.Disposition) !Str {
        if (kind == .task and disposition == .unavailable) return "closed task, outcome unknown";
        return std.fmt.bufPrint(buf, "{t} {t}", .{ disposition, kind });
    }

    pub fn recordTitle(self: *List, id: Str, kind: Record.Kind, status: ?Str, title: Str, slug: ?Str) !void {
        try self.header(id, recordLabel(kind, status), if (kind == .task) statusColor(status.?) else null, title, slug);
    }

    pub fn header(self: *List, id: Str, label: Str, color: ?Color, title: Str, slug: ?Str) !void {
        if (self.layout == .compact) return self.row(.item, self.displayKey(id), label, color, title, slug);
        try self.item(id, label, color, null);
        try self.titleField(title);
        if (slug) |name| try self.idField("Slug", name);
    }

    fn statusColor(status: Str) ?Color {
        if (std.ascii.eqlIgnoreCase(status, "OPEN")) return .yellow;
        for ([_]Str{ "CLOSED", "APPROVED", "ACCEPTED" }) |label| {
            if (std.ascii.eqlIgnoreCase(status, label)) return .green;
        }
        for ([_]Str{ "WITHDRAWN", "REJECTED", "DISMISSED" }) |label| {
            if (std.ascii.eqlIgnoreCase(status, label)) return .dim;
        }
        return if (Record.isUnapproved(status)) .yellow else null;
    }

    pub fn record(self: *List, s: Record.Summary) !void {
        if (s.disposition) |d| {
            var label: [48]u8 = undefined;
            return self.header(s.id, try dispositionLabel(&label, s.type, d), .yellow, s.title, s.slug);
        }
        try self.recordTitle(s.id, s.type, s.status, s.title, s.slug);
        if (s.conflicts_with) |id| try self.warningField("Conflicts with", id, terminal.id_color);
        if (s.type != .task) {
            if (s.status) |status| try self.statusField(status);
        }
    }

    pub fn typeCounts(self: List, heading: ?Str, counts: Record.Counts, kinds: []const Record.Kind) !void {
        var buf: [256]u8 = undefined;
        var line = Io.Writer.fixed(&buf);
        var start: usize = 0;
        var indent: usize = 0;
        if (heading) |text| {
            try terminal.write(self.term, .bold, text);
            try self.term.writer.writeAll("  ");
            indent = text.len + 2;
        }
        for (kinds) |kind| {
            const n = counts.get(kind);
            const end = line.end;
            if (end != 0) try line.writeAll(" · ");
            const next_start = line.end;
            try line.print("{d} {t}{s}", .{ n, kind, if (n == 1) "" else "s" });
            if (end != 0 and self.columns != 0 and terminal.endColumn(line.buffered()[start..], indent) > self.columns) {
                try terminal.line(self.term, .dim, "{s}", .{line.buffered()[start..end]});
                try self.term.writer.splatByteAll(' ', indent);
                start = next_start;
            }
        }
        try terminal.line(self.term, .dim, "{s}", .{line.buffered()[start..]});
    }

    pub fn details(self: *List, arena: mem.Allocator, summary: Record.Summary, data: anytype) !void {
        try self.record(summary);
        try self.contentDetails(arena, summary, data, true);
    }

    fn contentDetails(self: *List, arena: mem.Allocator, summary: Record.Summary, data: anytype, sections: bool) !void {
        if (data.subject) |name| try self.field("Subject", name);
        for (data.conditions) |c| try self.field("Context", try arena.print("{s}={s}", .{ c.name, c.value }));
        const content = data.content;
        if (content.execution.command) |command| try self.field("Command", command);
        const metrics = try content.data.displayMetrics(arena, summary.type);
        if (metrics.len > 0) {
            var values = Io.Writer.Allocating.init(arena);
            for (metrics, 0..) |metric, i| {
                if (i != 0) try values.writer.writeByte(' ');
                try values.writer.print("{s}={d}{s}", .{ metric.name, metric.value, metric.unit orelse "" });
            }
            try self.field(if (metrics.len == 1) "Metric" else "Metrics", values.written());
        } else if (!content.data.empty()) try self.field("Data", content.data.bytes);
        if (!sections) return;
        if (content.recheck) |text| try self.field("Recheck", text);
        if (content.rationale) |text| try self.field("Rationale", text);
    }

    pub fn pathTemplate(self: List) !void {
        try self.term.writer.writeByte('\n');
        try self.field("Paths", ".lorebin/records/<ID>/RECORD.md");
    }

    pub fn passages(self: List, summary: Record.Summary, items: []const Passage, truncated: bool) !void {
        for (items, 0..) |p, i| {
            const title = p.line == 1 and mem.eql(u8, p.text, summary.title);
            const label = if (summary.type == .task and p.heading.len == 0) "Task" else p.heading;
            if (self.shared_paths and i == 0) {
                var buf: [32]u8 = undefined;
                if (!title and label.len == 0) {
                    try self.field(std.fmt.bufPrint(&buf, "Line {d}", .{p.line}) catch unreachable, p.text);
                    continue;
                }
                try self.field("Line", std.fmt.bufPrint(&buf, "{d}", .{p.line}) catch unreachable);
            }
            if (!title) try self.passage(label, p.text);
        }
        if (truncated) try self.warningField("More context", "Use show ID --full before relying on this passage.", null);
    }

    pub fn assessment(self: List, arena: mem.Allocator, check: Assessment) !void {
        try self.field("Verification", try check.describe(arena));
        if (check.changed) |reason| try self.warningField("Recheck", reason, null);
        if (check.unknown) |reason| try self.field("Unknown", reason);
    }

    pub fn links(self: List, arena: mem.Allocator, items: []const Record.Link) !void {
        for (items) |link| switch (link.kind) {
            inline else => |kind| try self.idField(kind.name(.label), try link.display(arena)),
        };
    }

    pub fn replacements(self: List, ids: []const Str) !void {
        for (ids) |id| try self.warningField("Superseded by", id, terminal.id_color);
    }

    pub fn correction(self: List, fix: lorebin.search.retrieval.Correction) !void {
        try terminal.line(self.term, .yellow, "Spelling: {s} -> {s}", .{ fix.from, fix.to });
    }

    pub const weak_notice = "Weak matches: these records may cover the topic without answering the question.";

    pub fn unmatchedWords(arena: mem.Allocator, words: []const Str) !Str {
        const text = try mem.join(arena, ", ", words);
        return lorebin.search.recall.excerpt(arena, text, 120, .start);
    }

    pub fn weak(self: *List) !void {
        try terminal.line(self.term, .yellow, weak_notice, .{});
        try self.term.writer.writeByte('\n');
    }

    pub fn textLeads(self: *List, arena: mem.Allocator, leads: []const lorebin.search.recall.Lead, brief: bool) !void {
        for (leads) |lead| {
            if (brief) {
                try self.item(lead.record.id, @tagName(lead.record.type), null, null);
            } else try self.record(lead.record);
            try self.field("Text lead", try arena.print("Words from {s} ({s})", .{ lead.seed, try mem.join(arena, ", ", lead.terms) }));
            if (lead.passage) |p| try self.passages(lead.record, &.{p}, false);
        }
    }

    pub fn notice(self: *List, arena: mem.Allocator, n: lorebin.search.attention.Notice) !void {
        try self.field("Check", try arena.print("{s}  {s} · {s} · {s} · {s}", .{ n.id, n.title, n.action, n.reason, n.action_id }));
    }

    pub fn omitted(self: List, count: usize, unit: enum { record, match, passage }, adjustable: bool) !void {
        if (count == 0) return;
        if (self.started) try self.term.writer.writeByte('\n');
        const plural: Str = if (count == 1) "" else if (unit == .match) "es" else "s";
        try terminal.line(self.term, .dim, "{d} {t}{s} omitted.{s}", .{ count, unit, plural, if (adjustable) " Use --limit or --max-bytes to show more." else "" });
    }

    const SuggestionView = enum { brief, full, history };

    pub fn suggestion(self: *List, s: Suggestion, box: Suggestion.Box, view: SuggestionView, sender: Str) !void {
        var buf: [32]u8 = undefined;
        const label = std.fmt.bufPrint(&buf, "{t} {t}", .{ s.state.status, s.type }) catch unreachable;
        if (self.layout == .compact) self.table_column = self.key_width + label.len + 6;
        try self.header(s.id, label, switch (s.state.status) {
            .pending, .accepting => .yellow,
            .accepted => .green,
            .dismissed, .withdrawn => .dim,
        }, s.title, s.slug);
        if (view != .brief or (box == .inbox and !s.state.isLocal())) try self.idField("From", sender);
        if (box == .outbox) try self.idField("To", s.state.recipient);
        if (view != .history or s.state.status == .accepting) {
            if (s.reason) |reason| try self.field("Reason", reason);
            if (s.state.record_id) |id| try self.idField("Record", id);
            if (s.outcome) |outcome| try self.field("Outcome", outcome);
        }
        if (view == .brief) {
            if (s.request) |text| try self.field("Request", text);
        }
    }

    pub fn suggestionDetails(self: *List, project: Project, s: Suggestion, draft: Record, view: SuggestionView) !void {
        try self.suggestion(s, s.state.boxFor(project.id), view, try s.senderLabel(project));
        try self.contentDetails(project.arena, draft.summary, draft, view != .full);
        try self.links(project.arena, draft.links);
        if (draft.files.len != 0) try self.field("Files", try mem.join(project.arena, ", ", draft.files));
        if (draft.tags.len != 0) try self.field("Tags", try mem.join(project.arena, ", ", draft.tags));
        for (s.local_tags) |tag| try self.field("Local tag", tag);
        if (view == .full) {
            const body = mem.trimEnd(u8, s.body orelse "", "\r\n");
            if (body.len != 0) try self.term.writer.print("\n{s}\n", .{body});
            for (s.evidence orelse &.{}) |entry| {
                try self.term.writer.writeByte('\n');
                try self.field(switch (entry.event) {
                    .changes_requested => "Request",
                    .follow_up => "Follow-up",
                    else => "Review",
                }, entry.section);
                try self.term.writer.print("\n{s}\n", .{entry.text});
            }
        }
    }

    pub fn history(self: *List, entries: []const Suggestion.Entry) !void {
        self.key_width = "2000-01-01T00:00:00.000Z".len;
        self.spaced = true;
        for (entries) |entry| {
            const label: Str, const color: ?Color = switch (entry.event) {
                .submitted => .{ "submitted", .yellow },
                .edited => .{ "edited", .yellow },
                .review => .{ "review", null },
                .changes_requested => .{ "request", .yellow },
                .follow_up => .{ "follow-up", null },
                .accepted => .{ "accepted", .green },
                .dismissed, .withdrawn => .{ @tagName(entry.event), .dim },
            };
            try self.row(.event, .{ .text = entry.timestamp orelse "Time unknown" }, label, color, entry.project, null);
            if (entry.title) |title| try self.field("Title", title);
            if (entry.reviewer) |name| try self.field("Reviewer", name);
            if (entry.record_id) |id| try self.idField("Record", id);
            if (entry.reason) |reason| try self.field("Reason", reason);
            if (entry.text) |text| {
                if (text.len != 0) try self.passage(entry.section orelse "Submission", mem.trimEnd(u8, text, "\r\n"));
            }
            if (entry.branch) |branch| try self.field("Branch", branch);
            if (entry.commit) |commit| try self.idField("Commit", commit);
            if (entry.revision) |rev| try self.idField("Revision", rev);
        }
    }

    pub fn item(self: *List, id: Str, label: Str, color: ?Color, title: ?Str) !void {
        try self.row(.item, self.displayKey(id), label, color, title, null);
    }

    pub fn typedRow(self: *List, key: terminal.Key, kind: Record.Kind, title: Str, slug: ?Str) !void {
        try self.row(.listed, key, @tagName(kind), null, title, slug);
    }

    pub fn recordRow(self: *List, s: Record.Summary) !void {
        const state = s.disposition orelse return self.typedRow(self.displayKey(s.id), s.type, s.title, s.slug);
        var label: [48]u8 = undefined;
        try self.row(.listed, self.displayKey(s.id), try dispositionLabel(&label, s.type, state), .yellow, s.title, s.slug);
    }

    fn stackTitle(self: List, column: usize) bool {
        return self.columns != 0 and self.columns < column + 16;
    }

    fn row(self: *List, kind: enum { item, listed, event }, key: terminal.Key, label: Str, color: ?Color, title: ?Str, slug: ?Str) !void {
        self.key_width = @max(self.key_width, key.text.len);
        const w = self.term.writer;
        const used = self.key_width + 4 + label.len;
        const column = if (kind == .listed) used + 2 else @max(used + 2, self.table_column orelse self.key_width + 4 + label_width);
        const stacked = self.stackTitle(column);
        if (self.started and (self.spaced or stacked)) try w.writeByte('\n');
        self.started = true;
        if (kind == .event) try terminal.write(self.term, .dim, key.text) else try key.write(self.term);
        const width = if (stacked and kind != .listed) key.text.len else self.key_width;
        const split = self.columns != 0 and width + 4 + label.len > self.columns;
        if (split) try w.writeByte('\n');
        try w.splatByteAll(' ', if (split) 2 else width - key.text.len + 2);
        try w.writeByte('[');
        try terminal.write(self.term, color, label);
        try w.writeByte(']');
        const text = title orelse return w.writeByte('\n');
        if (stacked) try w.writeAll("\n  ") else try w.splatByteAll(' ', column - used);
        const indent = if (stacked) 2 else column;
        const tint = if (kind == .event) terminal.id_color else terminal.title_color;
        const name = slug orelse return self.value(indent, text, tint);
        var rest = text;
        while (true) {
            const end = if (self.columns > indent) terminal.lineEnd(rest, indent, self.columns) else rest.len;
            try terminal.write(self.term, tint, rest[0..end]);
            if (end == rest.len) break;
            try w.writeByte('\n');
            try w.splatByteAll(' ', indent);
            rest = mem.trimStart(u8, rest[end..], " \t");
        }
        const col = terminal.endColumn(rest, indent);
        var lead: Str = " · ";
        if (self.columns > indent and terminal.endColumn(name, terminal.endColumn(lead, col)) > self.columns) {
            try w.writeByte('\n');
            try w.splatByteAll(' ', indent);
            lead = "· ";
        }
        try terminal.write(self.term, .dim, lead);
        try terminal.write(self.term, terminal.id_color, name);
        try w.writeByte('\n');
    }

    pub fn field(self: List, label: Str, text: Str) !void {
        try self.detail(label, text, .bold, null);
    }

    pub fn idField(self: List, label: Str, text: Str) !void {
        try self.detail(label, text, .bold, terminal.id_color);
    }

    pub fn titleField(self: List, title: Str) !void {
        try self.detail("Title", title, .bold, terminal.title_color);
    }

    pub fn statusField(self: List, status: Str) !void {
        try self.detail("Status", status, .bold, statusColor(status));
    }

    pub fn warningField(self: List, label: Str, text: Str, color: ?Color) !void {
        try self.detail(label, text, .yellow, color);
    }

    fn detail(self: List, label: Str, text: Str, label_color: Color, color: ?Color) !void {
        const w = self.term.writer;
        const aligned = self.table_column != null and !self.stackTitle(self.table_column.?);
        const margin = if (aligned) self.key_width + 2 else 2;
        try w.splatByteAll(' ', margin);
        try terminal.write(self.term, if (aligned and label_color == .bold) .dim else label_color, label);
        try w.writeByte(':');
        if (self.columns != 0 and self.columns < 32) {
            try w.writeAll("\n  ");
            return self.value(2, text, color);
        }
        const used = margin + label.len + 1;
        const column = if (aligned) self.table_column.? else if (self.columns != 0 and self.columns < 48) 0 else label_width + 4;
        const indent = @max(used + 1, column);
        try w.splatByteAll(' ', indent - used);
        try self.value(indent, text, color);
    }

    pub fn passage(self: List, heading: Str, text: Str) !void {
        const label = mem.trimEnd(u8, heading, ":");
        if (label.len != 0 and label.len < label_width and mem.max(u8, label) < 128) {
            return self.field(label, text);
        }
        if (heading.len != 0) try self.field("Section", heading);
        try self.field("Passage", text);
    }

    fn value(self: List, indent: usize, text: Str, color: ?Color) !void {
        try terminal.wrapped(self.term, self.columns, indent, text, color);
    }
};

columns: usize = 0,
term: Io.Terminal,
tty: bool,
json: bool,
quiet: bool = false,

pub fn init(io: Io, env: *const std.process.Environ.Map, writer: *Io.Writer, json: bool) !Output {
    terminal.color_allowed = !json and !env.contains("NO_COLOR") and
        !mem.eql(u8, env.get("TERM") orelse "", "dumb");
    const stdout = Io.File.stdout();
    const tty = !json and try stdout.isTty(io);
    var color = tty and terminal.color_allowed;
    if (color and @import("builtin").os.tag == .windows) stdout.enableAnsiEscapeCodes(io) catch {
        color = false;
    };
    return .{
        .term = .{ .writer = writer, .mode = if (color) .escape_codes else .no_color },
        .tty = tty,
        .columns = if (tty) terminalWidth(io) catch 0 else 0,
        .json = json,
    };
}

fn terminalWidth(io: Io) !usize {
    const file = Io.File.stdout();
    if (@import("builtin").os.tag == .windows) {
        var info = std.os.windows.CONSOLE.USER_IO.GET_SCREEN_BUFFER_INFO;
        if (try info.operate(io, file) != .SUCCESS) return 0;
        return @intCast(@max(0, info.Data.dwWindowSize.X));
    }
    var size: std.posix.winsize = std.mem.zeroes(std.posix.winsize);
    const op = try io.operate(.{ .device_io_control = .{
        .file = file,
        .code = std.posix.T.IOCGWINSZ,
        .arg = &size,
    } });
    return if (op.device_io_control < 0) 0 else size.col;
}

pub fn writeJson(out: Output, value: anytype) !void {
    try std.json.Stringify.value(value, .{}, out.term.writer);
    try out.term.writer.writeByte('\n');
}

pub fn result(out: Output, value: anytype) !void {
    try out.writeJson(.{ .version = json_version, .result = value });
}

pub fn helpPage(out: Output, value: Str) !void {
    if (out.json) return out.result(value);
    const w = out.term.writer;
    if (out.term.mode == .no_color) return w.writeAll(value);
    var lines = mem.splitScalar(u8, value, '\n');
    while (lines.next()) |line| {
        const row = mem.trimStart(u8, line, " ");
        if (row.len == line.len) {
            try terminal.write(out.term, if (mem.endsWith(u8, line, ":")) .bold else null, line);
        } else {
            const end = mem.find(u8, row, "  ") orelse if (mem.startsWith(u8, row, "-")) row.len else 0;
            try w.writeAll(line[0 .. line.len - row.len]);
            if (end != 0) try terminal.write(out.term, .cyan, row[0..end]);
            try w.writeAll(row[end..]);
        }
        if (lines.index != null) try w.writeByte('\n');
    }
}

pub fn saved(out: Output, summary: anytype) !void {
    if (out.json) return out.result(summary);
    try out.printId(summary.id);
}

pub fn list(out: Output) List {
    return .{ .term = out.term, .columns = out.columns };
}

pub fn render(out: Output, arena: mem.Allocator, data: anytype) !void {
    if (out.json) return out.result(data);
    var rows = out.list();
    return data.print(arena, &rows);
}

pub fn location(out: Output, path: Str, line: usize, color: ?Io.Terminal.Color, text: Str) !void {
    try terminal.write(out.term, .bold, path);
    try out.term.writer.print(":{d}: ", .{line});
    try terminal.write(out.term, color, text);
    try out.term.writer.writeByte('\n');
}

pub fn printId(out: Output, key: Str) !void {
    try out.term.writer.print("{s}\n", .{key});
}

pub fn titleMatch(out: Output, project: ?Str, id: Str, title: Str) !void {
    var buf: [Project.qualified_len]u8 = undefined;
    const key = if (project) |p| try std.fmt.bufPrint(&buf, "{s}/{s}", .{ p, id }) else id;
    try terminal.idAndTitle(out.term, key, title);
}

pub fn projectInfo(out: Output, project: Project, registry: ?Registry) !void {
    const parent = try project.readProjectId("forked-from");
    const slug = if (registry != null)
        (try registry.?.slugs()).forCheckout(project.id, project.path)
    else
        null;
    if (out.json) return out.result(.{ .id = project.id, .slug = slug, .path = project.path, .forked_from = parent });
    var rows = out.list();
    try rows.item(project.id, "project", null, null);
    try rows.field("Path", project.path);
    if (slug) |name| try rows.idField("Slug", name);
    if (parent) |id| try rows.idField("Forked from", id);
}

test "title view styles full local and qualified IDs without wrapping the titles" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    const out: Output = .{ .term = .{ .writer = &w, .mode = .escape_codes }, .tty = true, .json = false };
    try out.titleMatch(null, "gtkhc87kpdgg", "Collect versions");
    const title = "Investigate how to connect several projects across multiple checkouts";
    try out.titleMatch("p-h905zp1km64f8d3w", "k7mx4p9q2v8d", title);
    try std.testing.expectEqualStrings(
        "\x1b[36mgtkhc87kpdgg\x1b[0m  Collect versions\n" ++
            "\x1b[36mp-h905zp1km64f8d3w/k7mx4p9q2v8d\x1b[0m  " ++ title ++ "\n",
        w.buffered(),
    );
}

test "a terminal list aligns slugs and wrapped titles across mixed labels and ID lengths" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var rows: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 40, .key_width = 0 };
    const records = [_]Record.Summary{
        mem.zeroInit(Record.Summary, .{ .id = "zs7s", .type = .fact, .title = "Investigate slow builds", .slug = "slow-builds" }),
        mem.zeroInit(Record.Summary, .{ .id = "d56r7", .type = .rule, .title = "Use a cache", .slug = "lru" }),
    };
    for (records) |entry| rows.measure(entry.id);
    for (records) |entry| try rows.typedRow(.{ .text = entry.id }, entry.type, entry.title, entry.slug);
    try std.testing.expectEqualStrings(
        \\zs7s   [fact]  Investigate slow builds
        \\               · slow-builds
        \\d56r7  [rule]  Use a cache · lru
        \\
    , w.buffered());
}

test "group counts share the heading line and wrap below the first count" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var rows: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 80 };
    const kinds: []const Record.Kind = &.{ .note, .fact, .rule };
    try rows.typeCounts("Records", .initDefault(0, .{ .note = 3, .fact = 1 }), kinds);
    rows.columns = 26;
    try rows.typeCounts("Records", .initDefault(0, .{ .note = 3, .fact = 1 }), kinds);
    try std.testing.expectEqualStrings(
        \\Records  3 notes · 1 fact · 0 rules
        \\Records  3 notes · 1 fact
        \\         0 rules
        \\
    , w.buffered());
}

test "type counts include zeros and wrap between types in a narrow terminal" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var rows: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 100 };
    const counts = Record.Counts.initDefault(0, .{ .task = 2, .rule = 1, .note = 3, .fact = 1 });
    try rows.typeCounts(null, counts, std.enums.values(Record.Kind));
    try rows.typeCounts(null, .initFill(0), std.enums.values(Record.Kind));
    try rows.typeCounts(null, .initDefault(0, .{ .fact = 1, .rule = 2 }), std.enums.values(Record.Kind));
    rows.columns = 17;
    try rows.typeCounts(null, counts, std.enums.values(Record.Kind));
    try std.testing.expectEqualStrings(
        \\2 tasks · 3 notes · 1 fact · 1 rule
        \\0 tasks · 0 notes · 0 facts · 0 rules
        \\0 tasks · 0 notes · 1 fact · 2 rules
        \\2 tasks · 3 notes
        \\1 fact · 1 rule
        \\
    , w.buffered());
}

test "record details align file names and multiline text" {
    var buf: [1024]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var rows: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 80 };
    try rows.record(.{
        .id = "5q9xdm994nrp",
        .type = .task,
        .status = "OPEN",
        .title = "0.10 - Record the revision and conditions of a verification",
        .slug = "evidence-capture",
        .path = "",
        .created = "",
        .updated = "",
        .revision = "",
    });
    try rows.field("Files", "src/Record.zig, src/verification.zig, src/index.zig, tests/cli.sh, build.zig");
    try rows.field("Objective", "Let a maintainer record exactly what they tested. Keep a plain date.\r\n\r\n  Indented text.");
    try rows.warningField("Unresolved", "gtkhc87kpdgg", terminal.id_color);
    try std.testing.expectEqualStrings(
        \\5q9xdm994nrp  [open task]
        \\  Title:            0.10 - Record the revision and conditions of a verification
        \\  Slug:             evidence-capture
        \\  Files:            src/Record.zig, src/verification.zig, src/index.zig,
        \\                    tests/cli.sh, build.zig
        \\  Objective:        Let a maintainer record exactly what they tested. Keep a
        \\                    plain date.
        \\
        \\                      Indented text.
        \\  Unresolved:       gtkhc87kpdgg
        \\
    , w.buffered());
}

test "show puts values below the labels when the terminal is very narrow" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var rows: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 24 };
    try rows.recordTitle("gtkhc87kpdgg", .task, "OPEN", "Check the file locations", null);
    try rows.field("Next step", "Try again.");
    try std.testing.expectEqualStrings(
        \\gtkhc87kpdgg
        \\  [open task]
        \\  Title:
        \\  Check the file
        \\  locations
        \\  Next step:
        \\  Try again.
        \\
    , w.buffered());
}

test "short IDs highlight the unique part and dim the rest without changing the columns" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var rows: List = .{ .term = .{ .writer = &w, .mode = .escape_codes }, .key_width = 5 };
    try rows.typedRow(.{ .text = "k7mx", .unique = 2 }, .fact, "Limit rows", null);
    try rows.typedRow(.{ .text = "k8mxa", .unique = 5 }, .fact, "Limit files", null);
    try terminal.metadata(rows.term, 40, .spaced, .{ .text = "k7mx", .unique = 2 }, &.{"fact"});
    try std.testing.expectEqualStrings(
        "\x1b[36mk7\x1b[0m\x1b[2mmx\x1b[0m   [fact]  Limit rows\n" ++
            "\x1b[36mk8mxa\x1b[0m  [fact]  Limit files\n" ++
            "\x1b[36mk7\x1b[0m\x1b[2mmx\x1b[0m\x1b[2m  \x1b[0m\x1b[2mfact\x1b[0m\n",
        w.buffered(),
    );
}

test "narrow terminals stack plain titles and keep status colors" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var rows: List = .{ .term = .{ .writer = &w, .mode = .escape_codes }, .columns = 40, .layout = .compact };
    try rows.recordTitle("gtkhc87kpdgg", .task, "OPEN", "Move the JUPITER environment's bytecode cache off scratch", null);
    try rows.passage("Reason", "Stale");
    try std.testing.expectEqualStrings(
        "\x1b[36mgtkhc87kpdgg\x1b[0m  [\x1b[33mopen task\x1b[0m]\n" ++
            "  Move the JUPITER environment's\n" ++
            "  bytecode cache off scratch\n" ++
            "  \x1b[1mReason\x1b[0m: Stale\n",
        w.buffered(),
    );
}

test "history highlights the outcome and project ID separately from the timestamp" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var rows: List = .{ .term = .{ .writer = &w, .mode = .escape_codes } };
    const entry = mem.zeroInit(Suggestion.Entry, .{
        .sequence = 1,
        .timestamp = "2026-12-01T00:00:00.000Z",
        .event = .accepted,
        .project = "p-h905zp1km64f8d3w",
    });
    try rows.history(&.{entry});
    try std.testing.expectEqualStrings(
        "\x1b[2m2026-12-01T00:00:00.000Z\x1b[0m  [\x1b[32maccepted\x1b[0m]        \x1b[36mp-h905zp1km64f8d3w\x1b[0m\n",
        w.buffered(),
    );
}

test "status fields highlight known states and leave custom values plain" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    const rows: List = .{ .term = .{ .writer = &w, .mode = .escape_codes }, .columns = 40 };
    for ([_]Str{ "OPEN", "CLOSED", "In review", "Research" }) |status| try rows.statusField(status);
    try std.testing.expectEqualStrings(
        "  \x1b[1mStatus\x1b[0m: \x1b[33mOPEN\x1b[0m\n" ++
            "  \x1b[1mStatus\x1b[0m: \x1b[32mCLOSED\x1b[0m\n" ++
            "  \x1b[1mStatus\x1b[0m: \x1b[33mIn review\x1b[0m\n" ++
            "  \x1b[1mStatus\x1b[0m: Research\n",
        w.buffered(),
    );
}

test "long search headings and multiline passages keep their text" {
    var buf: [512]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    const rows: List = .{ .term = .{ .writer = &w, .mode = .no_color } };
    try rows.passage("Findings (2026-12-14)", "First line\n  Indented line");
    try std.testing.expectEqualStrings(
        \\  Section:          Findings (2026-12-14)
        \\  Passage:          First line
        \\                      Indented line
        \\
    , w.buffered());
}

test "wraps at the margin without splitting a UTF-8 character" {
    try std.testing.expectEqual("café".len, terminal.lineEnd("café!", 0, 4));
    try std.testing.expectEqual("東京".len, terminal.lineEnd("東京駅", 0, 4));
    try std.testing.expectEqual("e\u{301}".len, terminal.lineEnd("e\u{301}x", 0, 1));
    try std.testing.expectEqual(4, terminal.lineEnd("test words", 0, 4));
    try std.testing.expectEqual(4, terminal.lineEnd("testing", 0, 4));
}

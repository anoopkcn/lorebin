pub const json_version = 4;
const lorebin = @import("lorebin");
const Output = @This();
const std = @import("std");
const Io = std.Io;
const mem = std.mem;
const Project = lorebin.storage.Project;
const Registry = lorebin.storage.Registry;
const ShortIds = lorebin.storage.ShortIds;
const Record = lorebin.Record;
const Passage = lorebin.search.retrieval.Passage;
const Assessment = lorebin.storage.evidence.Assessment;
const Suggestion = lorebin.storage.Suggestion;
const Str = []const u8;

pub const terminal = struct {
    pub const Style = enum { id, kind, dim, green, yellow, red, match };
    pub threadlocal var capture: ?*Io.Writer = null;
    pub var color_allowed = false;

    fn apply(t: Io.Terminal, style: Style) !void {
        switch (style) {
            .kind, .dim, .green, .yellow => try t.setColor(.dim),
            .match => if (t.mode == .escape_codes) return t.writer.writeAll("\x1b[4m"),
            else => {},
        }
        try t.setColor(switch (style) {
            .id => .cyan,
            .kind => .magenta,
            .green => .green,
            .yellow => .yellow,
            .red => .red,
            .dim, .match => return,
        });
    }

    pub fn print(t: Io.Terminal, style: ?Style, comptime fmt: Str, args: anytype) !void {
        if (t.mode == .no_color or style == null) return t.writer.print(fmt, args);
        try apply(t, style.?);
        try t.writer.print(fmt, args);
        try t.setColor(.reset);
    }

    pub fn write(t: Io.Terminal, style: ?Style, text: Str) !void {
        if (text.len != 0) try print(t, style, "{s}", .{text});
    }

    pub fn line(t: Io.Terminal, style: ?Style, comptime fmt: Str, args: anytype) !void {
        try print(t, style, fmt, args);
        try t.writer.writeByte('\n');
    }

    pub const Key = struct {
        text: Str,
        unique: ?usize = null,

        pub fn write(key: Key, t: Io.Terminal) !void {
            const end = key.unique orelse key.text.len;
            try terminal.write(t, .id, key.text[0..end]);
            try terminal.write(t, .dim, key.text[end..]);
        }
    };

    pub fn writeKind(t: Io.Terminal, label: Str) !void {
        if (t.mode != .no_color) return write(t, .kind, label);
        try t.writer.print("[{s}]", .{label});
    }

    fn kindWidth(t: Io.Terminal, label: Str) usize {
        return if (t.mode == .no_color) label.len + 2 else label.len;
    }

    fn lockStderr(buffer: []u8) Io.Terminal {
        var t = std.debug.lockStderr(buffer).terminal();
        if (!color_allowed or !(Io.File.stderr().isTty(std.Options.debug_io) catch false)) t.mode = .no_color;
        return t;
    }

    pub fn diagnostic(style: ?Style, comptime fmt: Str, args: anytype) void {
        if (capture) |w| return w.print(fmt ++ "\n", args) catch {};
        var buffer: [256]u8 = undefined;
        const t = lockStderr(&buffer);
        defer std.debug.unlockStderr();
        line(t, style, fmt, args) catch {};
    }

    pub fn diagnosticRow(id: Str, label: Str, title: Str) void {
        if (capture) |w| return w.print("{s} [{s}] {s}\n", .{ id, label, title }) catch {};
        var buffer: [256]u8 = undefined;
        var rows: List = .{ .term = lockStderr(&buffer) };
        defer std.debug.unlockStderr();
        rows.row(.{ .text = id }, label, title, null) catch {};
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

    pub fn moment(arena: mem.Allocator, seconds: i64) !Str {
        const time: std.time.epoch.EpochSeconds = .{ .secs = @intCast(@max(0, seconds)) };
        const day = time.getEpochDay().calculateYearDay();
        const month = day.calculateMonthDay();
        const clock = time.getDaySeconds();
        return date(arena, try arena.print("{d:0>4}-{d:0>2}-{d:0>2}T{d:0>2}:{d:0>2}:00.000Z", .{ day.year, month.month.numeric(), month.day_index + 1, clock.getHoursIntoDay(), clock.getMinutesIntoHour() }), .minute);
    }

    pub fn date(arena: mem.Allocator, at: Str, precision: enum { day, minute }) !Str {
        const timed = Record.validTimestamp(at);
        if (!timed and !lorebin.storage.evidence.validDate(at)) return at;
        const months = [_]Str{ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };
        const month = try std.fmt.parseUnsigned(usize, at[5..7], 10);
        const day = try std.fmt.parseUnsigned(u8, at[8..10], 10);
        const text = try arena.print("{d} {s} {s}", .{ day, months[month - 1], at[0..4] });
        if (!timed or precision == .day) return text;
        return arena.print("{s}, {s} UTC", .{ text, at[11..16] });
    }
};

pub const diagnostic = terminal.diagnostic;
pub const diagnosticRow = terminal.diagnosticRow;

pub const List = struct {
    term: Io.Terminal,
    columns: usize = 0,
    key_width: usize = 0,
    indent: usize = 0,
    prefix: Str = "",
    dim_details: bool = false,
    short_ids: ?ShortIds = null,
    shortened: ?[]const Str = null,
    spaced: bool = false,
    started: bool = false,

    const label_width: usize = 14;

    fn itemId(entry: anytype) Str {
        if (@TypeOf(entry) == Str) return entry;
        if (@TypeOf(entry) == Suggestion.View) return entry.item.id;
        return if (@hasField(@TypeOf(entry), "id")) entry.id else entry.record.id;
    }

    pub fn abbreviate(self: *List, project: Project, registry: ?Registry, items: anytype) void {
        const keys = project.arena.alloc(Str, items.len) catch return;
        for (items, keys) |entry, *key| key.* = itemId(entry);
        self.abbreviateIds(project, registry, keys);
        for (keys) |key| self.measure(key);
    }

    pub fn abbreviateIds(self: *List, project: Project, registry: ?Registry, ids: []const Str) void {
        var keys: std.ArrayList(Str) = .empty;
        for (ids) |id| {
            if (Project.isId(id) or Project.isSuggestionId(id)) keys.append(project.arena, id) catch return;
        }
        self.shortened = if (keys.items.len <= 64) keys.items else null;
        self.short_ids = ShortIds.load(project, registry, self.shortened) catch return;
    }

    pub fn displayKey(self: List, id: Str) terminal.Key {
        const ids = self.short_ids orelse return .{ .text = id };
        if (!Project.isId(id) and !Project.isSuggestionId(id)) return .{ .text = id };
        if (self.shortened) |keys| if (!Record.contains(keys, id)) return .{ .text = id };
        return .{ .text = ids.shorten(id), .unique = ids.uniqueLen(id) };
    }

    pub fn reference(self: List, arena: mem.Allocator, text: Str) !Str {
        const id, const hash = mem.cutScalar(u8, text, '@') orelse return self.displayKey(text).text;
        if (self.short_ids == null) return text;
        return arena.print("{s}@{s}", .{ self.displayKey(id).text, hash[0..@min(12, hash.len)] });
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

    pub fn summaryLabel(buf: []u8, s: Record.Summary) !Str {
        return if (s.disposition) |state| dispositionLabel(buf, s.type, state) else recordLabel(s.type, s.status);
    }

    pub fn header(self: *List, id: Str, label: Str, title: ?Str, slug: ?Str) !void {
        try self.row(self.displayKey(id), label, title, null);
        if (slug) |name| try self.idField("Slug", name);
    }

    pub fn record(self: *List, s: Record.Summary) !void {
        var label: [48]u8 = undefined;
        try self.header(s.id, try summaryLabel(&label, s), s.title, s.slug);
        if (s.type != .task) if (s.status) |status| try self.field("Status", status);
        if (s.conflicts_with) |other| try self.idField("Conflicts with", self.displayKey(other).text);
    }

    pub fn found(self: *List, arena: mem.Allocator, s: Record.Summary) !void {
        try self.record(s);
        if (s.updated.len != 0) try self.field("Updated", try terminal.date(arena, s.updated, .day));
    }

    pub fn typeCounts(self: List, title: Str, counts: Record.Counts, kinds: []const Record.Kind) !void {
        try self.term.writer.print("{s} ", .{title});
        var total: usize = 0;
        for (kinds) |kind| total += counts.get(kind);
        if (total == 0) return terminal.line(self.term, .dim, "empty", .{});
        var buf: [256]u8 = undefined;
        var text = Io.Writer.fixed(&buf);
        var start: usize = 0;
        const indent = title.len + 1;
        for (kinds) |kind| {
            const n = counts.get(kind);
            const end = text.end;
            if (end != 0) try text.writeAll(" · ");
            const next_start = text.end;
            try text.print("{d} {t}{s}", .{ n, kind, if (n == 1) "" else "s" });
            if (end != 0 and self.columns != 0 and terminal.endColumn(text.buffered()[start..], indent) > self.columns) {
                try terminal.line(self.term, .dim, "{s}", .{text.buffered()[start..end]});
                try self.term.writer.splatByteAll(' ', indent);
                start = next_start;
            }
        }
        try terminal.line(self.term, .dim, "{s}", .{text.buffered()[start..]});
    }

    pub fn details(self: *List, arena: mem.Allocator, summary: Record.Summary, data: anytype) !void {
        try self.record(summary);
        try self.contentDetails(arena, summary, data, true);
    }

    pub fn contentDetails(self: *List, arena: mem.Allocator, summary: Record.Summary, data: anytype, sections: bool) !void {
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

    pub fn passages(self: List, summary: Record.Summary, items: []const Passage) !void {
        for (items) |p| {
            if (p.line == 1 and mem.eql(u8, p.text, summary.title)) continue;
            try self.passage(p.heading, p.text);
        }
    }

    pub fn moreContext(self: List, arena: mem.Allocator, id: Str) !void {
        try self.advice("More context", try arena.print("Run 'lorebin show {s} --full' before relying on this.", .{self.displayKey(id).text}));
    }

    pub fn assessment(self: List, arena: mem.Allocator, check: Assessment) !void {
        try self.field("Verification", try check.describe(arena));
        if (check.changed) |reason| try self.field("Changed", reason);
        if (check.unknown) |reason| try self.field("Unknown", reason);
    }

    pub fn links(self: List, arena: mem.Allocator, items: []const Record.Link) !void {
        for (items) |link| switch (link.kind) {
            inline else => |kind| try self.linkField(arena, kind.name(.label), link),
        };
    }

    fn linkField(self: List, arena: mem.Allocator, label: Str, link: Record.Link) !void {
        const key = self.displayKey(link.target);
        if (link.properties.revision == null or key.text.len == link.target.len)
            return self.idField(label, try link.properties.describe(arena, key.text));
        _ = try self.startField(label);
        try terminal.write(self.term, .id, key.text);
        try self.term.writer.writeAll(" at a fixed revision\n");
    }

    pub fn replacements(self: List, ids: []const Str) !void {
        for (ids) |id| try self.idField("Superseded by", self.displayKey(id).text);
    }

    pub fn correction(self: List, fix: lorebin.search.retrieval.Correction) !void {
        try terminal.line(self.term, .dim, "Spelling: {s} -> {s}", .{ fix.from, fix.to });
    }

    pub const weak_notice = "Weak matches: these records may cover the topic without answering the question.";

    pub fn unmatchedWords(arena: mem.Allocator, words: []const Str) !Str {
        const text = try mem.join(arena, ", ", words);
        return lorebin.search.recall.excerpt(arena, text, 120, .start);
    }

    pub fn textLeads(self: *List, arena: mem.Allocator, leads: []const lorebin.search.recall.Lead, brief: bool) !void {
        for (leads) |lead| {
            if (brief) {
                try self.header(lead.record.id, @tagName(lead.record.type), null, null);
            } else try self.record(lead.record);
            try self.field("Text lead", try arena.print("Words from {s} ({s})", .{ lead.seed, try mem.join(arena, ", ", lead.terms) }));
            if (lead.passage) |p| try self.passages(lead.record, &.{p});
        }
    }

    pub fn notice(self: *List, arena: mem.Allocator, n: lorebin.search.attention.Notice) !void {
        try self.field("Check", try arena.print("{s} {s} · {s} · {s} · {s}", .{ n.id, n.title, n.action, n.reason, n.action_id }));
    }

    pub const more_advice = "Use --limit or --max-bytes to show more.";

    pub fn uncheckedNote(results: usize) Str {
        return switch (results) {
            0 => "",
            1 => "This result has no recorded check.",
            2 => "Neither result has a recorded check.",
            else => "None of these results has a recorded check.",
        };
    }

    pub fn omitted(self: List, count: usize, unit: enum { record, match, passage }, adjustable: bool) !void {
        if (count == 0) return;
        if (self.started) try self.term.writer.writeByte('\n');
        const plural: Str = if (count == 1) "" else if (unit == .match) "es" else "s";
        if (adjustable) return terminal.line(self.term, .dim, "{d} more. {s}", .{ count, more_advice });
        try terminal.line(self.term, .dim, "{d} more {t}{s}.", .{ count, unit, plural });
    }

    const SuggestionView = enum { brief, full, history };

    pub fn suggestion(self: *List, s: Suggestion, box: Suggestion.Box, view: SuggestionView, sender: Str) !void {
        var buf: [32]u8 = undefined;
        const label = std.fmt.bufPrint(&buf, "{t} {t}", .{ s.state.status, s.type }) catch unreachable;
        try self.header(s.id, label, s.title, s.slug);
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

    pub fn history(self: *List, arena: mem.Allocator, entries: []const Suggestion.Entry) !void {
        try self.heading("History", null);
        self.indent = 2;
        var width: usize = 0;
        for (entries) |entry| width = @max(width, eventLabel(entry.event).len);
        for (entries) |entry| {
            const w = self.term.writer;
            const label = eventLabel(entry.event);
            try w.splatByteAll(' ', self.indent);
            try w.writeAll(label);
            try w.splatByteAll(' ', width + 1 - label.len);
            try w.writeAll(if (entry.timestamp) |at| try terminal.date(arena, at, .minute) else "Time unknown");
            try terminal.write(self.term, .dim, " · ");
            try terminal.line(self.term, .id, "{s}", .{entry.project});
            if (entry.title) |title| try self.field("Title", title);
            if (entry.reviewer) |reviewer| try self.field("Reviewer", reviewer);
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

    fn eventLabel(event: Suggestion.Event) Str {
        return switch (event) {
            .changes_requested => "request",
            .follow_up => "follow-up",
            inline else => |tag| @tagName(tag),
        };
    }

    pub fn typedRow(self: *List, key: terminal.Key, kind: Record.Kind, title: Str, slug: ?Str) !void {
        try self.row(key, @tagName(kind), title, slug);
    }

    pub fn recordRow(self: *List, s: Record.Summary) !void {
        var label: [48]u8 = undefined;
        const kind = if (s.disposition) |state| try dispositionLabel(&label, s.type, state) else @tagName(s.type);
        try self.row(self.displayKey(s.id), kind, s.title, s.slug);
    }

    pub fn row(self: *List, key: terminal.Key, label: Str, title: ?Str, slug: ?Str) !void {
        if (self.started and self.spaced) try self.term.writer.writeByte('\n');
        self.started = true;
        try self.margin(self.indent);
        try self.rowAfter(self.indent, key, label, title, slug);
    }

    fn margin(self: List, column: usize) !void {
        try terminal.write(self.term, .dim, self.prefix);
        try self.term.writer.splatByteAll(' ', column - terminal.endColumn(self.prefix, 0));
    }

    pub fn wrapped(self: List, indent: usize, text: Str, style: ?terminal.Style) !void {
        const w = self.term.writer;
        var lines = mem.splitScalar(u8, text, '\n');
        var first = true;
        while (lines.next()) |part| {
            var rest = mem.trimEnd(u8, part, "\r");
            while (true) {
                if (!first and rest.len != 0) try self.margin(indent);
                first = false;
                const end = if (self.columns > indent) terminal.lineEnd(rest, indent, self.columns) else rest.len;
                try terminal.write(self.term, style, rest[0..end]);
                try w.writeByte('\n');
                if (end == rest.len) break;
                rest = mem.trimStart(u8, rest[end..], " \t");
                if (rest.len == 0) break;
            }
        }
    }

    fn writeSpan(self: List, column: usize, right: usize, text: Str, style: ?terminal.Style) !usize {
        var rest = text;
        while (true) {
            var end = if (right > column) terminal.lineEnd(rest, column, right) else rest.len;
            if (style == .id and end < rest.len) {
                if (mem.findScalarLast(u8, rest[0..end], '-')) |dash| end = dash + 1;
            }
            try terminal.write(self.term, if (self.dim_details) .dim else style, rest[0..end]);
            if (end == rest.len) return terminal.endColumn(rest, column);
            try self.term.writer.writeByte('\n');
            try self.margin(column);
            rest = mem.trimStart(u8, rest[end..], " \t");
        }
    }

    pub fn rowAfter(self: *List, used: usize, key: terminal.Key, label: Str, title: ?Str, slug: ?Str) !void {
        self.key_width = @max(self.key_width, key.text.len);
        const w = self.term.writer;
        try key.write(self.term);
        const kind = terminal.kindWidth(self.term, label);
        var column = used + self.key_width + 1 + kind;
        if (self.columns != 0 and column > self.columns) {
            try w.writeByte('\n');
            try self.margin(self.indent + 2);
            column = self.indent + 2 + kind;
        } else try w.splatByteAll(' ', self.key_width - key.text.len + 1);
        if (self.columns != 0 and column > self.columns) {
            const border: usize = @intFromBool(self.term.mode == .no_color);
            if (border != 0) try w.writeByte('[');
            _ = try self.writeSpan(self.indent + 2 + border, self.columns - border, label, .kind);
            if (border != 0) try w.writeByte(']');
        } else if (self.dim_details) {
            try terminal.write(self.term, .dim, label);
        } else try terminal.writeKind(self.term, label);
        const text = title orelse return w.writeByte('\n');
        column += 1;
        if (self.columns != 0 and self.columns < column + 16) {
            column = self.indent + 2;
            try w.writeByte('\n');
            try self.margin(column);
        } else try w.writeByte(' ');
        const tag = slug orelse return self.wrapped(column, text, if (self.dim_details) .dim else null);
        const end = try self.writeSpan(column, self.columns, text, null);
        if (self.columns > column and terminal.endColumn(tag, terminal.endColumn(" · ", end)) > self.columns) {
            try w.writeByte('\n');
            if (column + 2 + tag.len > self.columns) column = self.indent + 2;
            try self.margin(column);
            try terminal.write(self.term, .dim, "· ");
            _ = try self.writeSpan(column + 2, self.columns, tag, .id);
            return w.writeByte('\n');
        }
        try terminal.write(self.term, .dim, " · ");
        try terminal.write(self.term, if (self.dim_details) .dim else .id, tag);
        try w.writeByte('\n');
    }

    pub fn page(self: *List, arena: mem.Allocator, id: Str, label: Str, title: Str, about: struct { state: ?Str = null, slug: ?Str = null, created: Str = "", updated: Str = "" }) !void {
        try self.row(.{ .text = id }, label, title, null);
        if (about.state) |state| try terminal.write(self.term, .dim, state);
        if (about.slug) |slug| {
            if (about.state != null) try terminal.write(self.term, .dim, " · ");
            try terminal.write(self.term, .id, slug);
        }
        if (about.state != null or about.slug != null) try self.term.writer.writeByte('\n');
        if (about.created.len == 0) return;
        const created = try terminal.date(arena, about.created, .day);
        const updated = try terminal.date(arena, about.updated, .day);
        if (about.updated.len == 0 or mem.eql(u8, created, updated)) return self.hint(try arena.print("Created {s}", .{created}));
        try self.hint(try arena.print("Created {s}, updated {s}", .{ created, updated }));
    }

    pub fn heading(self: List, text: Str, style: ?terminal.Style) !void {
        try self.term.writer.writeByte('\n');
        try self.wrapped(0, text, style);
    }

    pub fn section(self: List, title: Str, text: ?Str) !void {
        const content = text orelse return;
        if (content.len == 0) return;
        try self.heading(title, null);
        try self.line(content, null);
    }

    pub fn line(self: List, text: Str, style: ?terminal.Style) !void {
        try self.margin(self.indent + 2);
        try self.wrapped(self.indent + 2, text, style);
    }

    pub fn hint(self: List, text: Str) !void {
        try self.wrapped(0, text, .dim);
    }

    pub fn field(self: List, label: Str, text: Str) !void {
        try self.detail(label, text, null);
    }

    pub fn property(self: List, label: Str, text: Str) !void {
        try terminal.write(self.term, .dim, label);
        const column = @max(label.len + 1, label_width - 2);
        try self.term.writer.splatByteAll(' ', column - label.len);
        try self.wrapped(column, text, null);
    }

    pub fn idField(self: List, label: Str, text: Str) !void {
        try self.detail(label, text, .id);
    }

    pub fn advice(self: List, label: Str, text: Str) !void {
        try self.detail(label, text, .dim);
    }

    fn detail(self: List, label: Str, text: Str, style: ?terminal.Style) !void {
        const column = try self.startField(label);
        try self.wrapped(column, text, style);
    }

    pub fn startField(self: List, label: Str) !usize {
        const start = self.indent + 2;
        try self.margin(start);
        try terminal.write(self.term, .dim, label);
        if (self.columns != 0 and self.columns < 32) {
            try self.term.writer.writeByte('\n');
            try self.margin(start);
            return start;
        }
        const used = start + label.len;
        const column = if (self.columns != 0 and self.columns < 48) 0 else start + label_width;
        const end = @max(used + 1, column);
        try self.term.writer.splatByteAll(' ', end - used);
        return end;
    }

    pub fn passage(self: List, title: Str, text: Str) !void {
        const label = mem.trimEnd(u8, title, ":");
        if (label.len != 0 and label.len < label_width and mem.max(u8, label) < 128) return self.field(label, text);
        if (title.len != 0) try self.field("Section", title);
        try self.field("Passage", text);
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
            try w.writeAll(line);
        } else {
            const end = mem.find(u8, row, "  ") orelse if (mem.startsWith(u8, row, "-")) row.len else 0;
            try w.writeAll(line[0 .. line.len - row.len]);
            if (end != 0) try terminal.write(out.term, .id, row[0..end]);
            try w.writeAll(row[end..]);
        }
        if (lines.index != null) try w.writeByte('\n');
    }
}

pub fn saved(out: Output, verb: Str, summary: Record.Summary) !void {
    if (out.json) return out.result(summary);
    try out.receipt(verb, .green, summary.id, @tagName(summary.type), summary.title);
}

pub fn receipt(out: Output, verb: Str, style: terminal.Style, id: Str, label: Str, title: Str) !void {
    if (!out.tty or out.quiet) return out.printId(id);
    try out.announce(verb, style, id, label, title);
}

pub fn receiptId(out: Output, verb: Str, id: Str) !void {
    if (out.tty and !out.quiet) {
        try terminal.write(out.term, .green, verb);
        try out.term.writer.writeByte(' ');
        try terminal.write(out.term, .id, id);
        return out.term.writer.writeByte('\n');
    }
    try out.printId(id);
}

pub fn announce(out: Output, verb: Str, style: terminal.Style, id: Str, label: Str, title: Str) !void {
    var rows = out.list();
    try terminal.write(out.term, style, verb);
    try out.term.writer.writeByte(' ');
    try rows.rowAfter(verb.len + 1, .{ .text = id }, label, title, null);
}

pub fn list(out: Output) List {
    return .{ .term = out.term, .columns = out.columns };
}

pub fn render(out: Output, arena: mem.Allocator, data: anytype) !void {
    if (out.json) return out.result(data);
    var rows = out.list();
    return data.print(arena, &rows);
}

pub fn location(out: Output, path: Str, line: usize, style: ?terminal.Style, text: Str) !void {
    try out.term.writer.print("{s}:{d}: ", .{ path, line });
    try terminal.write(out.term, style, text);
    try out.term.writer.writeByte('\n');
}

pub fn printId(out: Output, key: Str) !void {
    try out.term.writer.print("{s}\n", .{key});
}

pub fn projectInfo(out: Output, project: Project, registry: ?Registry) !void {
    const parent = try project.readProjectId("forked-from");
    const slug = if (registry != null)
        (try registry.?.slugs()).forCheckout(project.id, project.path)
    else
        null;
    if (out.json) return out.result(.{ .id = project.id, .slug = slug, .path = project.path, .forked_from = parent });
    var rows = out.list();
    try rows.header(project.id, "project", project.path, slug);
    if (parent) |id| try rows.idField("Forked from", id);
}

test "a terminal list aligns slugs and wrapped titles across mixed types and ID lengths" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var rows: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 36 };
    const records = [_]Record.Summary{
        mem.zeroInit(Record.Summary, .{ .id = "zs7s", .type = .fact, .title = "Investigate slow builds", .slug = "slow-builds" }),
        mem.zeroInit(Record.Summary, .{ .id = "d56r7", .type = .rule, .title = "Use a cache", .slug = "lru" }),
    };
    for (records) |entry| rows.measure(entry.id);
    for (records) |entry| try rows.typedRow(.{ .text = entry.id }, entry.type, entry.title, entry.slug);
    try std.testing.expectEqualStrings(
        \\zs7s  [fact] Investigate slow builds
        \\             · slow-builds
        \\d56r7 [rule] Use a cache · lru
        \\
    , w.buffered());
}

test "a long status and slug wrap inside the tree margin" {
    var buf: [512]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var rows: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 22, .indent = 3, .prefix = "│  │" };
    try w.writeAll("├─ ");
    try rows.rowAfter(3, .{ .text = "z7vb" }, "closed task, outcome unknown", "Measure throughput", "training-throughput");
    try std.testing.expectEqualStrings(
        \\├─ z7vb
        \\│  │ [closed task,
        \\│  │  outcome unknown]
        \\│  │ Measure
        \\│  │ throughput
        \\│  │ · training-
        \\│  │   throughput
        \\
    , w.buffered());
}

test "dimming the title and wrapping slug preserves the short ID highlight" {
    var buf: [512]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var rows: List = .{ .term = .{ .writer = &w, .mode = .escape_codes }, .columns = 20, .dim_details = true };
    const key: terminal.Key = .{ .text = "aftr", .unique = 2 };
    try rows.row(key, "task", "Evaluate the model on recordings", "dictation-recordings");
    try std.testing.expectEqualStrings(
        "\x1b[36maf\x1b[0m\x1b[2mtr\x1b[0m \x1b[2mtask\x1b[0m\n" ++
            "  \x1b[2mEvaluate the model\x1b[0m\n" ++
            "  \x1b[2mon recordings\x1b[0m\n" ++
            "  \x1b[2m· \x1b[0m\x1b[2mdictation-\x1b[0m\n" ++
            "    \x1b[2mrecordings\x1b[0m\n",
        w.buffered(),
    );
    w.end = 0;
    rows.columns = 80;
    try rows.row(key, "task", "Evaluate", "dictation");
    try std.testing.expectEqualStrings("\x1b[36maf\x1b[0m\x1b[2mtr\x1b[0m \x1b[2mtask\x1b[0m \x1b[2mEvaluate\x1b[0m\x1b[2m · \x1b[0m\x1b[2mdictation\x1b[0m\n", w.buffered());
}

test "only a terminal without color puts brackets around the type" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var rows: List = .{ .term = .{ .writer = &w, .mode = .escape_codes }, .key_width = 5 };
    try rows.typedRow(.{ .text = "k7mx", .unique = 2 }, .fact, "Limit rows", "rows");
    try rows.typedRow(.{ .text = "k8mxa", .unique = 5 }, .fact, "Limit files", null);
    rows.term.mode = .no_color;
    try rows.typedRow(.{ .text = "k8mxa", .unique = 5 }, .fact, "Limit files", null);
    try std.testing.expectEqualStrings(
        "\x1b[36mk7\x1b[0m\x1b[2mmx\x1b[0m  \x1b[2m\x1b[35mfact\x1b[0m Limit rows\x1b[2m · \x1b[0m\x1b[36mrows\x1b[0m\n" ++
            "\x1b[36mk8mxa\x1b[0m \x1b[2m\x1b[35mfact\x1b[0m Limit files\n" ++
            "k8mxa [fact] Limit files\n",
        w.buffered(),
    );
}

test "group counts share the heading line, wrap below the first count and call a group empty" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var rows: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 80 };
    const kinds: []const Record.Kind = &.{ .note, .fact, .rule };
    try rows.typeCounts("Records", .initDefault(0, .{ .note = 3, .fact = 1 }), kinds);
    try rows.typeCounts("Inbox", .initFill(0), kinds);
    rows.columns = 26;
    try rows.typeCounts("Records", .initDefault(0, .{ .note = 3, .fact = 1 }), kinds);
    try std.testing.expectEqualStrings(
        \\Records 3 notes · 1 fact · 0 rules
        \\Inbox empty
        \\Records 3 notes · 1 fact
        \\        0 rules
        \\
    , w.buffered());
}

test "an entry aligns every value below its title and keeps multiline text" {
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
    try rows.idField("Conflicts with", "gtkhc87kpdgg");
    try rows.passage("Findings (2026-12-14)", "First line\n  Indented line");
    try std.testing.expectEqualStrings(
        \\5q9xdm994nrp [open task] 0.10 - Record the revision and conditions of a
        \\                         verification
        \\  Slug          evidence-capture
        \\  Files         src/Record.zig, src/verification.zig, src/index.zig,
        \\                tests/cli.sh, build.zig
        \\  Objective     Let a maintainer record exactly what they tested. Keep a plain
        \\                date.
        \\
        \\                  Indented text.
        \\  Conflicts with gtkhc87kpdgg
        \\  Section       Findings (2026-12-14)
        \\  Passage       First line
        \\                  Indented line
        \\
    , w.buffered());
}

test "an entry puts titles and values on their own lines when the terminal is very narrow" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var rows: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 24 };
    try rows.header("gtkhc87kpdgg", "open task", "Check the file locations", null);
    try rows.field("Next step", "Try again.");
    try std.testing.expectEqualStrings(
        \\gtkhc87kpdgg [open task]
        \\  Check the file
        \\  locations
        \\  Next step
        \\  Try again.
        \\
    , w.buffered());
}

test "labels and advice are gray while content keeps the normal color" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    const rows: List = .{ .term = .{ .writer = &w, .mode = .escape_codes }, .columns = 80 };
    try rows.field("Passage", "Stale");
    try rows.idField("Slug", "lru");
    try rows.advice("Next", "Run it again.");
    try std.testing.expectEqualStrings(
        "  \x1b[2mPassage\x1b[0m       Stale\n" ++
            "  \x1b[2mSlug\x1b[0m          \x1b[36mlru\x1b[0m\n" ++
            "  \x1b[2mNext\x1b[0m          \x1b[2mRun it again.\x1b[0m\n",
        w.buffered(),
    );
}

test "a page repeats the row with the full ID, then the state, slug and dates" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var buf: [512]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var rows: List = .{ .term = .{ .writer = &w, .mode = .no_color }, .columns = 80 };
    try rows.page(arena.allocator(), "vh41wf5wky2j", "task", "Check flags", .{
        .state = "Closed",
        .slug = "cli-help",
        .created = "2026-12-16T09:00:00.000Z",
        .updated = "2026-12-22T09:00:00.000Z",
    });
    try rows.section("Objective", "List the flags.");
    rows.spaced = true;
    try rows.page(arena.allocator(), "hws2adagd8h5", "rule", "Accept ls", .{ .created = "2026-12-29T03:24:00.000Z", .updated = "2026-12-29T03:25:00.000Z" });
    try std.testing.expectEqualStrings(
        \\vh41wf5wky2j [task] Check flags
        \\Closed · cli-help
        \\Created 16 Dec 2026, updated 22 Dec 2026
        \\
        \\Objective
        \\  List the flags.
        \\
        \\hws2adagd8h5 [rule] Accept ls
        \\Created 29 Dec 2026
        \\
    , w.buffered());
}

test "a write names the result in a terminal and prints only the ID when piped or quiet" {
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var out: Output = .{ .term = .{ .writer = &w, .mode = .escape_codes }, .tty = true, .json = false };
    try out.receipt("Added", .green, "gtkhc87kpdgg", "rule", "Cap imports");
    out.quiet = true;
    try out.receipt("Added", .green, "gtkhc87kpdgg", "rule", "Cap imports");
    out.quiet = false;
    out.tty = false;
    try out.receipt("Added", .green, "gtkhc87kpdgg", "rule", "Cap imports");
    try std.testing.expectEqualStrings(
        "\x1b[2m\x1b[32mAdded\x1b[0m \x1b[36mgtkhc87kpdgg\x1b[0m \x1b[2m\x1b[35mrule\x1b[0m Cap imports\n" ++
            "gtkhc87kpdgg\ngtkhc87kpdgg\n",
        w.buffered(),
    );
}

test "suggestion history shows each event with its time and project" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var buf: [256]u8 = undefined;
    var w = Io.Writer.fixed(&buf);
    var rows: List = .{ .term = .{ .writer = &w, .mode = .no_color } };
    var entry = mem.zeroInit(Suggestion.Entry, .{
        .sequence = 1,
        .timestamp = "2026-12-01T00:00:00.000Z",
        .event = .accepted,
        .project = "p-h905zp1km64f8d3w",
    });
    const accepted = entry;
    entry.event = .changes_requested;
    entry.section = "Changes";
    entry.text = "Add a test.";
    try rows.history(arena.allocator(), &.{ entry, accepted });
    try std.testing.expectEqualStrings(
        \\
        \\History
        \\  request  1 Dec 2026, 00:00 UTC · p-h905zp1km64f8d3w
        \\    Changes       Add a test.
        \\  accepted 1 Dec 2026, 00:00 UTC · p-h905zp1km64f8d3w
        \\
    , w.buffered());
}

test "dates name the month and keep the time only when asked" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const at = "2026-12-02T06:13:59.000Z";
    try std.testing.expectEqualStrings("2 Dec 2026", try terminal.date(a, at, .day));
    try std.testing.expectEqualStrings("2 Dec 2026, 06:13 UTC", try terminal.date(a, at, .minute));
    try std.testing.expectEqualStrings("2 Dec 2026", try terminal.date(a, "2026-12-02", .minute));
    try std.testing.expectEqualStrings("later", try terminal.date(a, "later", .day));
    try std.testing.expectEqualStrings("1 Jan 1970, 01:01 UTC", try terminal.moment(a, 3661));
}

test "wraps at the margin without splitting a UTF-8 character" {
    try std.testing.expectEqual("café".len, terminal.lineEnd("café!", 0, 4));
    try std.testing.expectEqual("東京".len, terminal.lineEnd("東京駅", 0, 4));
    try std.testing.expectEqual("e\u{301}".len, terminal.lineEnd("e\u{301}x", 0, 1));
    try std.testing.expectEqual(4, terminal.lineEnd("test words", 0, 4));
    try std.testing.expectEqual(4, terminal.lineEnd("testing", 0, 4));
}

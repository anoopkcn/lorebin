const std = @import("std");
const mem = std.mem;
const Record = @import("model/Record.zig");
const Workflow = @import("model/Workflow.zig");
const Str = []const u8;

pub const Overview = struct {
    items: struct {
        tasks: []const Row = &.{},
        suggestions: []const Row = &.{},
        drafts: []const Row = &.{},
        records: []const Row = &.{},
        counts: struct { tasks: usize = 0, suggestions: usize = 0, drafts: usize = 0, records: usize = 0 } = .{},
    } = .{},
    summary: ?struct {
        records: Record.Counts = .initFill(0),
    } = null,

    pub const Options = @import("engine/Command.zig").Overview;

    pub const Group = struct { heading: Str, rows: []Row, total: usize, counts: ?Record.Counts, kinds: []const Record.Kind };

    pub fn inbox(overview: Overview, arena: mem.Allocator, r: Options) !Group {
        const rows = try mem.concat(arena, Row, &.{ overview.items.tasks, overview.items.suggestions });
        mem.sort(Row, rows, r.descending, Row.inboxOrder);
        return .{
            .heading = "Inbox",
            .rows = limited(rows, r),
            .total = overview.items.counts.tasks + overview.items.counts.suggestions,
            .counts = if (overview.summary) |summary| summary.records else null,
            .kinds = std.enums.values(Record.Kind),
        };
    }

    pub fn limited(rows: []Row, r: Options) []Row {
        return rows[0..@min(rows.len, r.limit orelse rows.len)];
    }

    pub const Row = struct {
        id: Str,
        short_id: ?Str = null,
        unique_len: ?usize = null,
        title: Str,
        slug: ?Str = null,
        type: Record.Kind,
        timestamp: ?Str,
        status: ?Str = null,
        workflow: ?Workflow = null,
        actor: ?Str = null,
        action_id: ?Str = null,
        action: ?Str = null,
        reason: ?Str = null,
        instructions: ?Str = null,
        ready: ?bool = null,
        sender: ?Str = null,
        sender_name: ?Str = null,
        record_id: ?Str = null,
        direction: ?enum { received, sent } = null,

        pub fn jsonStringify(row: Row, writer: *std.json.Stringify) !void {
            try writer.beginObject();
            inline for (@typeInfo(Row).@"struct".field_names) |name| {
                if (comptime mem.eql(u8, name, "unique_len")) continue;
                try writer.objectField(name);
                try writer.write(@field(row, name));
            }
            try writer.endObject();
        }

        pub fn newer(_: void, a: Row, b: Row) bool {
            return mem.order(u8, a.timestamp orelse "", b.timestamp orelse "") == .gt;
        }

        pub fn inboxOrder(descending: bool, a: Row, b: Row) bool {
            return switch (mem.order(u8, a.timestamp orelse "", b.timestamp orelse "")) {
                .lt => !descending,
                .gt => descending,
                .eq => !descending and a.direction != null and b.direction == null,
            };
        }
    };
};

pub const Acceptance = enum { manual, automatic, disabled };

pub const Policy = struct {
    acceptance: Acceptance,
    checks: Str,
    offline: Str,
    delegation: Delegation,

    pub const Delegation = struct {
        from: ?Str = null,
        kind: ?Record.Kind = null,
        require: enum { none, metric, command, subject } = .none,
    };
};

pub const Removal = struct {
    pub const Reference = struct { id: ?Str, path: Str, line: usize };
    id: Str,
    title: Str,
    revision: Str,
    dry_run: bool,
    removed: bool = false,
    references: []const Reference,
    attachments: []const Str = &.{},
    replaces: []const Str = &.{},

    pub fn blocked(report: Removal) bool {
        return report.references.len != 0 or report.replaces.len != 0;
    }
};

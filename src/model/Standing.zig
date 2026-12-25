const std = @import("std");
const Record = @import("Record.zig");
const Action = Record.Timeline.Action;
const Str = []const u8;

pub const Disposition = enum { cancelled, unconfirmed };
pub const WorkResult = enum { completed, cancelled };

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

fn taskDisposition(closed: bool, actions: []const Action) !?Disposition {
    var result: ?WorkResult = null;
    for (actions) |a| {
        if (eq(a.action, "reopen")) result = null;
        if (!eq(a.action, "close") and !eq(a.action, "approve") and !eq(a.action, "review_passed")) continue;
        if (a.completed == null or a.completed.?.outcome != .succeeded) return error.InvalidInput;
        if (a.data.object.get("result")) |value| {
            if (value != .string) return error.InvalidInput;
            result = std.meta.stringToEnum(WorkResult, value.string) orelse return error.InvalidInput;
            if (result == .cancelled and !eq(a.action, "close")) return error.InvalidInput;
        } else result = null;
    }
    if (!closed) return null;
    return switch (result orelse return .unconfirmed) {
        .completed => null,
        .cancelled => .cancelled,
    };
}

pub fn validate(kind: Record.Kind, status: ?Str, actions: []const Action) !?Disposition {
    if (kind == .task) return taskDisposition(eq(status orelse "", "CLOSED"), actions);
    return null;
}

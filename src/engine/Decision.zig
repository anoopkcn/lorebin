const std = @import("std");
const Record = @import("../model/Record.zig");
const Str = []const u8;

pub const Authority = union(enum) {
    unclaimed,
    attempt: Str,

    pub fn require(authority: Authority, active: ?Str) !void {
        switch (authority) {
            .unclaimed => if (active != null) return error.AlreadyClaimed,
            .attempt => |id| if (!std.mem.eql(u8, active orelse return error.StaleAttempt, id)) return error.StaleAttempt,
        }
    }
};

pub const Recovery = enum { create, replace, remove, done };

pub fn recover(base: ?Record.RecordRevision, current: ?Record.RecordRevision, target: ?Record.RecordRevision) !Recovery {
    if (current) |actual| {
        if (target) |desired| if (desired.eql(actual)) return .done;
        if (base == null or !base.?.eql(actual)) return error.PendingConflict;
        return if (target == null) .remove else .replace;
    }
    if (target == null) return .done;
    if (base != null) return error.PendingConflict;
    return .create;
}

test "a claimed record requires its live attempt" {
    const testing = std.testing;
    const owner: Authority = .{ .attempt = "a" };
    try owner.require("a");
    try testing.expectError(error.StaleAttempt, owner.require("b"));
    try testing.expectError(error.StaleAttempt, owner.require(null));
    try testing.expectError(error.AlreadyClaimed, Authority.require(.unclaimed, "a"));
    try Authority.require(.unclaimed, null);
}

test "recovery distinguishes prior publication, safe replay and conflicts" {
    const testing = std.testing;
    const old = Record.RecordRevision.init("old");
    const next = Record.RecordRevision.init("new");
    try testing.expectEqual(.create, try recover(null, null, next));
    try testing.expectEqual(.replace, try recover(old, old, next));
    try testing.expectEqual(.remove, try recover(old, old, null));
    try testing.expectEqual(.done, try recover(old, null, null));
    try testing.expectEqual(.done, try recover(null, next, next));
    try testing.expectEqual(.done, try recover(old, next, next));
    try testing.expectError(error.PendingConflict, recover(null, old, next));
    try testing.expectError(error.PendingConflict, recover(old, null, next));
    try testing.expectError(error.PendingConflict, recover(old, next, null));
}

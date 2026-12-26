const std = @import("std");
const Command = @import("engine/Command.zig");
const Eligibility = @import("engine/Eligibility.zig");
const Record = @import("model/Record.zig");
const TaskState = @import("model/Workflow.zig").TaskState;
const Overview = @import("Overview.zig");
const Policy = @import("storage/State.zig").Policy;
const Str = []const u8;

pub const endpoint = "/v3/project";

pub const Cursor = struct { generation: Str, sequence: i64 };
pub const Sync = struct { project: ?Str = null, since: ?Cursor = null };
pub const Request = union(enum) {
    snapshot: Sync,
    execute: struct {
        project: Str,
        generation: Str,
        key: Str,
        read_only: bool = false,
        action: Command.Action,
    },
};

pub const Snapshot = struct {
    pub const Document = struct { id: Str, body: Str, revision: Str };

    project: Str,
    generation: Str,
    authority: Str,
    actor: Str,
    grant: Str,
    sequence: i64,
    expires: i64,
    documents: []const Document,
    removed: []const Str,
};

pub const Reply = struct {
    pub const Report = struct { id: Str, claim: Str, revision: Str, check: enum { recorded, passed, failed } };
    pub const Suggestion = struct { id: Str, actor: Str, status: Str, title: Str, kind: Record.Kind, record: ?Str, body: ?Str = null };
    pub const Event = struct { actor: Str, event: Str, message: ?Str, section: ?Str, created: i64 };

    overview: ?Overview = null,
    history: []const Event = &.{},
    policy: ?Policy = null,
    id: ?Str = null,
    empty: bool = false,
    claim: ?Eligibility.Claim = null,
    actions: Eligibility.Actions = .{},
    record: ?Record.Summary = null,
    body: ?Str = null,
    assessments: []const Record.Standing.Assessment = &.{},
    items: []const Record.Summary = &.{},
    suggestions: []const Suggestion = &.{},
    claims: []const Eligibility.Claim = &.{},
    reports: []const Report = &.{},
    workflows: []const TaskState = &.{},
    archived: []const Str = &.{},
    generation: ?Str = null,
    project: ?Str = null,
    actor: ?Str = null,
    request_id: ?Str = null,
    authority: ?Str = null,
    removal: ?@import("storage/Writer.zig").Removal.Report = null,
};

pub const Response = union(enum) {
    reply: Reply,
    snapshot: struct { data: Snapshot, digest: Str },
    failure: Str,
};

test "only the selected command and its routing data cross the wire" {
    const testing = std.testing;
    var scratch = std.heap.ArenaAllocator.init(testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const actions = [_]Command.Action{
        .{ .mutation = .{ .update = .{ .id = "record", .revision = .init("base"), .text = "body" } } },
        .{ .query = .{ .list = .{ .blocked = true, .limit = 2, .tag = "debug" } } },
        .{ .query = .policy },
        .{ .process = true },
    };
    for (actions) |action| {
        const request: Request = .{ .execute = .{ .project = "test", .generation = "one", .key = "retry", .action = action } };
        const bytes = try std.json.Stringify.valueAlloc(arena, request, .{});
        try testing.expect(std.mem.find(u8, bytes, "lease") == null);
        try testing.expectEqualDeep(request, try std.json.parseFromSliceLeaky(Request, arena, bytes, .{}));
    }
    try testing.expectError(error.UnknownField, std.json.parseFromSliceLeaky(Request, arena,
        \\{"op":"snapshot"}
    , .{}));
    try testing.expectError(error.UnknownField, std.json.parseFromSliceLeaky(Command.Mutation, arena,
        \\{"claim":{"message":"unrelated"}}
    , .{}));
    try testing.expectError(error.MissingField, std.json.parseFromSliceLeaky(Command.Mutation, arena,
        \\{"update":{"id":"record","text":"unguarded"}}
    , .{}));
}

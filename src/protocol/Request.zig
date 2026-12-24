const Request = @This();
const std = @import("std");
const Record = @import("../model/Record.zig");
const Command = @import("../engine/Command.zig");
const Revision = Record.RecordRevision;
const Str = []const u8;

fn eq(a: Str, b: Str) bool {
    return std.mem.eql(u8, a, b);
}

pub const Operation = enum { timeline, change_action, claim, renew, release, report, finish, create, update, reopen, accept_work, request_changes, suggest, accept, dismiss, withdraw, suggestions, review, request, reply, events, policy, process, list, overview, status, inspect, snapshot, history, remove };

op: Operation,
change: ?Record.Timeline.Change = null,
context: []const Record.model.Condition = &.{},
project: ?Str = null,
generation: ?Str = null,
key: ?Str = null,
id: ?Str = null,
revision: ?Str = null,
text: ?Str = null,
message: ?Str = null,
passed: ?bool = null,
lease: u32 = Command.default_lease,
ready: bool = false,
mine: bool = false,
all: bool = false,
box: ?Record.model.SuggestionState.Box = null,
limit: ?usize = null,
tag: ?Str = null,
file: ?Str = null,
descending: bool = false,
updated: bool = false,
status: ?Str = null,
ref: ?Str = null,
section: ?Str = null,
kind: ?Record.Kind = null,
dry_run: bool = false,
conditions: ?Record.SectionText = null,
verified: ?Str = null,
after: ?i64 = null,
commit: ?Str = null,
blocked: bool = false,
needs_me: bool = false,
review: bool = false,
compact: bool = false,

pub fn jsonStringify(request: Request, writer: *std.json.Stringify) !void {
    try writer.beginObject();
    inline for (@typeInfo(Request).@"struct".field_names) |name| {
        const value = @field(request, name);
        const omit = if (comptime eq(name, "commit"))
            value == null
        else if (comptime eq(name, "blocked") or eq(name, "needs_me") or eq(name, "review") or eq(name, "compact"))
            !value
        else
            false;
        if (!omit) {
            try writer.objectField(name);
            try writer.write(value);
        }
    }
    try writer.endObject();
}

pub fn encode(action: Command.Action) Request {
    return switch (action) {
        .query => |q| .from(q),
        .mutation => |m| .from(m),
        .process => |dry| .{ .op = .process, .dry_run = dry },
    };
}

pub fn digest(r: Request, arena: std.mem.Allocator) !Str {
    var normalized = r;
    if (r.text) |text| {
        if (std.mem.find(u8, text, "\n- CREATED: ")) |pos| {
            const after = std.mem.findPos(u8, text, pos + 1, "\n- UPDATED: ") orelse pos;
            const tail = std.mem.findScalarPos(u8, text, after + 1, '\n') orelse text.len;
            normalized.text = try std.mem.concat(arena, u8, &.{ text[0..pos], text[tail..] });
        }
    }
    return Record.revision(arena, try std.json.Stringify.valueAlloc(arena, normalized, .{}));
}

pub fn validate(r: Request) !void {
    if (r.lease == 0 or r.lease > 86400 or r.limit == 0) return error.InvalidInput;
    if (r.op == .reopen and r.text != null) return error.InvalidInput;
}

pub fn decode(r: Request) !Command.Action {
    try r.validate();
    switch (r.op) {
        .process => return .{ .process = r.dry_run },
        .snapshot => return error.InvalidInput,
        .policy => return .{ .query = .policy },
        inline else => |op| {
            const name = @tagName(op);
            const query = @hasField(Command.Query, name);
            const T = if (query) Command.Query else Command.Mutation;
            const P = @FieldType(T, name);
            var payload: P = undefined;
            inline for (@typeInfo(P).@"struct".field_names) |key| {
                const F = @FieldType(P, key);
                const value = @field(r, key);
                @field(payload, key) = if (F == Revision)
                    Revision.init(value orelse return error.StaleRevision)
                else if (F == ?Revision)
                    if (value) |bytes| Revision.init(bytes) else null
                else if (F == @TypeOf(value))
                    value
                else
                    value orelse return error.InvalidInput;
            }
            const action = @unionInit(T, name, payload);
            return if (query) .{ .query = action } else .{ .mutation = action };
        },
    }
}

pub fn from(action: anytype) Request {
    comptime {
        if (@TypeOf(action) != Command.Query and @TypeOf(action) != Command.Mutation) @compileError("expected a query or mutation");
    }
    switch (action) {
        inline else => |payload, op| {
            var r: Request = .{ .op = @field(Operation, @tagName(op)) };
            const P = @TypeOf(payload);
            if (P != void) inline for (@typeInfo(P).@"struct".field_names) |key| {
                const value = @field(payload, key);
                @field(r, key) = if (@TypeOf(value) == Revision)
                    value.bytes
                else if (@TypeOf(value) == ?Revision)
                    if (value) |rev| rev.bytes else null
                else
                    value;
            };
            return r;
        },
    }
}

pub fn routed(r: Request, route: Command.Route) Request {
    var packet = r;
    packet.key = route.key;
    packet.project = route.project;
    packet.generation = route.generation;
    return packet;
}

test "wire command and query round trips retain guards and filters" {
    const testing = std.testing;
    const update: Command.Mutation = .{ .update = .{ .id = "record", .revision = .{ .bytes = "base" }, .text = "body" } };
    const r = from(update).routed(.{ .generation = "one", .key = "retry" });
    try testing.expectEqualDeep(update, (try r.decode()).mutation);
    try testing.expectEqualStrings("retry", r.key.?);
    try testing.expectEqualStrings("one", r.generation.?);
    const list: Command.Query = .{ .list = .{ .blocked = true, .limit = 2, .tag = "debug" } };
    try testing.expectEqualDeep(list, (try from(list).decode()).query);
    try testing.expectError(error.StaleRevision, (Request{ .op = .update, .id = "record", .text = "missing guard" }).decode());
    try testing.expectError(error.InvalidInput, (Request{ .op = .report, .id = "attempt" }).decode());
    try testing.expectError(error.InvalidInput, (Request{ .op = .claim, .lease = 0 }).decode());
}

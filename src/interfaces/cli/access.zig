const std = @import("std");
const lorebin = @import("lorebin");
const Args = @import("arguments.zig").Args;
const Str = []const u8;
const Map = std.process.Environ.Map;

pub const Write = enum {
    add,
    @"add.draft",
    @"add.inbox",
    @"add.to",
    edit,
    @"edit.draft",
    link,
    unlink,
    remove,
    claim,
    @"claim.renew",
    @"claim.release",
    report,
    finish,
    reopen,
    accept,
    @"accept.automatic",
    dismiss,
    @"dismiss.withdraw",
    review,
    @"review.request",
    @"review.reply",
    @"timeline.plan",
    @"timeline.start",
    @"timeline.complete",
    @"timeline.cancel",
    @"timeline.assess",
    @"timeline.hold",
    @"timeline.release",
    @"timeline.withdraw",
    @"timeline.verify",
    @"project.init",
    @"project.join",
    @"project.leave",
    @"project.connect",
    @"project.disconnect",
    @"project.scope",
    @"project.discover",
    @"project.prefer",
    @"project.forget",
    @"project.fork",
    @"policy.set",
    @"policy.grant",
    @"policy.revoke",
    @"draft.submit",
    @"draft.discard",
    @"skill.setup",
    @"skill.remove",
    serve,
    sync,
    @"sync.upgrade",

    pub fn revision(op: Write) bool {
        if (std.mem.startsWith(u8, @tagName(op), "timeline.")) return true;
        return switch (op) {
            .edit, .@"edit.draft", .link, .unlink, .remove, .reopen, .finish => true,
            else => false,
        };
    }

    pub fn requestId(op: Write) bool {
        return switch (op) {
            .claim, .@"claim.renew", .@"claim.release", .report, .finish, .reopen => true,
            else => false,
        };
    }
};

pub fn modes(arena: std.mem.Allocator, command: Str) ![]const Write {
    var names: std.ArrayList(Write) = .empty;
    for (std.enums.values(Write)) |op| {
        if (std.mem.eql(u8, std.mem.sliceTo(@tagName(op), '.'), command)) try names.append(arena, op);
    }
    return names.items;
}

fn authorize(env: *const Map, op: Write) !void {
    if (lorebin.Project.readOnlyEnv(env)) return error.ReadOnly;
    const list = env.get("LOREBIN_ALLOW_WRITES") orelse return;
    var it = std.mem.splitScalar(u8, list, ',');
    while (it.next()) |item| if (std.mem.eql(u8, std.mem.trim(u8, item, " \t"), @tagName(op))) return;
    return error.UnauthorizedOperation;
}

fn operation(args: Args) ?Write {
    const dry = args.flagIndex("--dry-run") != null;
    return switch (args.topic) {
        .version, .help, .review, .completion, .recall, .list, .show, .resolve, .doctor, .query => null,
        .skill => if (dry) null else if (args.flagIndex("--setup") != null) .@"skill.setup" else if (args.flagIndex("--remove") != null) .@"skill.remove" else null,
        .add => if (args.flagIndex("--to") != null) .@"add.to" else if (args.flagIndex("--inbox") != null) .@"add.inbox" else if (args.flagIndex("--draft") != null) .@"add.draft" else .add,
        .edit => if (args.flagIndex("--draft") != null) .@"edit.draft" else .edit,
        inline .link, .unlink, .remove => |_, tag| if (dry) null else @field(Write, @tagName(tag)),
        .project => |op| switch (op) {
            .show, .status, .list, .connections => null,
            .scope => if (args.values.items.len == 0) null else .@"project.scope",
            inline else => |v| @field(Write, "project." ++ @tagName(v)),
        },
        .task => |op| switch (op) {
            .list => null,
            .renew => .@"claim.renew",
            .release => .@"claim.release",
            inline else => |v| @field(Write, @tagName(v)),
        },
        .suggestion => |op| switch (op) {
            .list, .history => null,
            .accept => if (args.flagIndex("--into") != null and args.flagIndex("--preview") != null) null else .accept,
            .process => if (dry) null else .@"accept.automatic",
            .request => .@"review.request",
            .reply => .@"review.reply",
            .withdraw => .@"dismiss.withdraw",
            inline else => |v| @field(Write, @tagName(v)),
        },
        .draft => |op| switch (op) {
            .list => null,
            .edit => unreachable,
            inline else => |v| @field(Write, "draft." ++ @tagName(v)),
        },
        .policy => |op| switch (op) {
            .show => null,
            inline else => |v| @field(Write, "policy." ++ @tagName(v)),
        },
        .timeline => blk: {
            if (args.flagIndex("--verify") != null) break :blk .@"timeline.verify";
            inline for (std.enums.values(@FieldType(lorebin.Record.Timeline.Change, "operation"))) |op| {
                if (args.flagIndex("--" ++ @tagName(op)) != null) break :blk @field(Write, "timeline." ++ @tagName(op));
            }
            break :blk null;
        },
        .sync => if (args.flagIndex("--upgrade") == null) .sync else if (dry) null else .@"sync.upgrade",
        .serve => .serve,
    };
}

pub fn check(env: *Map, args: Args) !void {
    const restricted = env.get("LOREBIN_ALLOW_WRITES") != null;
    const name = operation(args) orelse {
        if (restricted) try env.put("LOREBIN_OBSERVE", "1");
        return;
    };
    try authorize(env, name);
    if (!restricted) return;
    if (name.requestId() and (args.key == null or args.key.?.len == 0)) return error.RequestIdRequired;
    if (name.revision() and args.flagIndex("--revision") == null) return error.RevisionRequired;
}

pub fn actions(init: std.process.Init, original: lorebin.Eligibility.Actions) !lorebin.Eligibility.Actions {
    const env = init.environ_map;
    if (!lorebin.Project.readOnlyEnv(env) and env.get("LOREBIN_ALLOW_WRITES") == null) return original;
    var result: lorebin.Eligibility.Actions = .{ .blocked_actions = original.blocked_actions };
    for (original.available_actions) |action| {
        const op: Write = switch (action) {
            .renew => .@"claim.renew",
            .release => .@"claim.release",
            .request_changes => .@"review.request",
            inline else => |v| @field(Write, @tagName(v)),
        };
        try result.add(init.arena.allocator(), action, if (authorize(env, op)) null else |err| @errorName(err));
    }
    return result;
}

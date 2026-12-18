const std = @import("std");
const Str = []const u8;

pub const Work = enum { add, list, inspect, claim, renew, report, release, finish, reopen };
pub const Record = enum { list, edit, history, verify, remove };
pub const Proposal = enum { list, send, edit, history, review, request, reply, accept, dismiss, withdraw, process };
pub const Draft = enum { list, edit, submit, discard };
pub const Project = enum { show, list, join, leave, connections, connect, disconnect, scope, discover, prefer, forget, fork, upgrade };
pub const Policy = enum { show, set, grant, revoke };

pub const Command = union(enum) {
    remember,
    recall,
    search,
    show,
    resolve,
    explain,
    status,
    work: Work,
    proposal: Proposal,
    draft: Draft,
    record: Record,
    init,
    project: Project,
    policy: Policy,
    serve,
    sync,
    doctor,
    review,
    ref,
    query,
    skill,
    help,
    version,

    pub fn path(cmd: Command) Str {
        return switch (cmd) {
            inline else => |action, tag| if (@TypeOf(action) == void) @tagName(tag) else switch (action) {
                inline else => |a| @tagName(tag) ++ " " ++ @tagName(a),
            },
        };
    }

    pub fn isWork(cmd: Command, action: Work) bool {
        return cmd == .work and cmd.work == action;
    }
};

pub const Name = std.meta.Tag(Command);

pub fn choices(comptime E: type, comptime separator: Str) Str {
    comptime var result: Str = "";
    inline for (std.enums.values(E), 0..) |value, i| result = result ++ (if (i == 0) "" else separator) ++ @tagName(value);
    return result;
}

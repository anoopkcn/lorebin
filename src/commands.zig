const std = @import("std");
const Str = []const u8;

pub const Task = enum { list, claim, renew, report, release, finish, reopen };
pub const Show = enum { item, handoff, history, references, evidence, explain, impact };
pub const Suggestion = enum { list, history, review, request, reply, accept, dismiss, withdraw, process };
pub const Draft = enum { list, edit, submit, discard };
pub const Project = enum { show, init, status, list, join, leave, connections, connect, disconnect, scope, discover, prefer, forget, fork, upgrade };
pub const Policy = enum { show, set, grant, revoke };

pub const Command = union(enum) {
    add,
    recall,
    list: enum { overview, records },
    show: Show,
    edit,
    remove,
    link,
    unlink,
    resolve,
    timeline,
    task: Task,
    suggestion: Suggestion,
    draft: Draft,
    project: Project,
    policy: Policy,
    serve,
    sync,
    doctor,
    review,
    query,
    skill,
    completion,
    help,
    version,

    pub fn path(cmd: Command) Str {
        return switch (cmd) {
            .task => |action| @tagName(action),
            .suggestion => |action| @tagName(action),
            .help => "--help",
            .version => "--version",
            else => @tagName(cmd),
        };
    }
};

pub const public_commands: []const Command = &.{
    .add,
    .{ .list = .overview },
    .{ .show = .item },
    .edit,
    .link,
    .unlink,
    .remove,
    .recall,
    .{ .suggestion = .accept },
    .{ .suggestion = .dismiss },
    .review,
    .{ .draft = .submit },
    .{ .task = .claim },
    .{ .task = .report },
    .{ .task = .finish },
    .{ .task = .reopen },
    .resolve,
    .timeline,
    .{ .project = .show },
    .{ .policy = .show },
    .serve,
    .sync,
    .doctor,
    .query,
    .skill,
    .completion,
};

pub fn parse(name: Str) ?Command {
    for (public_commands) |cmd| if (std.mem.eql(u8, cmd.path(), name)) return cmd;
    return null;
}

pub fn choices(comptime E: type, comptime separator: Str) Str {
    return choicesExcept(E, separator, null);
}

pub fn choicesExcept(comptime E: type, comptime separator: Str, comptime excluded: ?E) Str {
    comptime var result: Str = "";
    inline for (std.enums.values(E)) |value| {
        if (value != excluded) result = result ++ (if (result.len == 0) "" else separator) ++ @tagName(value);
    }
    return result;
}

pub const short_flags = [_]struct { Str, Str }{
    .{ "-h", "--help" },
    .{ "-v", "--version" },
    .{ "-a", "--append" },
    .{ "-n", "--limit" },
    .{ "-m", "--message" },
    .{ "-r", "--reverse" },
    .{ "-b", "--brief" },
    .{ "-f", "--file" },
    .{ "-t", "--type" },
};

pub fn longFlag(arg: Str) Str {
    for (short_flags) |flag| if (std.mem.eql(u8, arg, flag[0])) return flag[1];
    return arg;
}

pub const Shell = enum { bash, zsh, fish };
pub const TaskStatus = enum { open, closed };

const Relation = @import("Record.zig").Relation;

pub const creation_links = [_]Relation{
    .SOURCE,     .@"BASED-ON", .@"DERIVED-FROM", .@"CONSTRAINED-BY", .CONTRADICTS,
    .SUPERSEDES, .EXTENDS,     .@"DEPENDS-ON",
};

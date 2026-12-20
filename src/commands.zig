const std = @import("std");
const skill = @import("skill.zig");
const Str = []const u8;

pub const Work = enum { add, list, inspect, claim, renew, report, release, finish, reopen };
pub const Record = enum { list, edit, history, verify, remove };
pub const Proposal = enum { list, send, edit, history, review, request, reply, accept, dismiss, withdraw, process };
pub const Draft = enum { list, edit, submit, discard };
pub const Project = enum { show, list, join, leave, connections, connect, disconnect, scope, discover, prefer, forget, fork, upgrade };
pub const Policy = enum { show, set, grant, revoke };

pub const Command = union(enum) {
    add,
    remember,
    recall,
    search,
    list,
    show,
    edit,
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
    completion,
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

fn completeGroup(w: *std.Io.Writer, fish: bool, group: Str, actions: Str) !void {
    if (fish) {
        try w.print("complete -c lorebin -n '__fish_seen_subcommand_from {s}' -a '{s}'\n", .{ group, actions });
    } else {
        try w.print(" {s}) choices='{s}' ;;\n", .{ group, actions });
    }
}

pub fn completion(arena: std.mem.Allocator, shell: Str) !Str {
    const names = comptime choices(Name, " ");
    var result = std.Io.Writer.Allocating.init(arena);
    const w = &result.writer;
    const fish = std.mem.eql(u8, shell, "fish");
    const zsh = std.mem.eql(u8, shell, "zsh");
    if (fish) {
        try w.print("complete -c lorebin -n '__fish_use_subcommand' -a '{s}'\n", .{names});
    } else {
        if (!zsh and !std.mem.eql(u8, shell, "bash")) return error.InvalidInput;
        try w.writeAll(if (zsh) "_lorebin() {\n local topic=$words[2] choices\n case $topic in\n" else "_lorebin() {\n local topic=\u{24}{COMP_WORDS[1]} choices\n case \"$topic\" in\n");
    }
    inline for (std.enums.values(Name)) |tag| {
        const name = @tagName(tag);
        const Action = @FieldType(Command, name);
        if (Action != void) try completeGroup(w, fish, name, comptime choices(Action, " "));
    }
    try completeGroup(w, fish, "skill", comptime choices(skill.Action, " ") ++ " show hook");
    if (!fish) {
        try w.print(" *) choices='{s}' ;;\n esac\n", .{names});
        try w.writeAll(if (zsh) " compadd -- \u{24}{=choices}\n}\ncompdef _lorebin lorebin\n" else " COMPREPLY=( $(compgen -W \"$choices\" -- \"\u{24}{COMP_WORDS[COMP_CWORD]}\") )\n}\ncomplete -F _lorebin lorebin\n");
    }
    return result.written();
}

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

const Relation = @import("Record.zig").Relation;

pub const creation_links = [_]Relation{
    .SOURCE,     .@"BASED-ON", .@"DERIVED-FROM", .@"CONSTRAINED-BY", .CONTRADICTS,
    .SUPERSEDES, .OVERRIDES,   .@"DEPENDS-ON",
};

pub fn completion(arena: std.mem.Allocator, shell: Str) !Str {
    const names = comptime blk: {
        var text: Str = "";
        for (public_commands) |cmd| text = text ++ cmd.path() ++ " ";
        break :blk text ++ "--help --version";
    };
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
    try completeGroup(w, fish, "recall", "--broad --similar --id --file --line --subject --context --producer --run --metric --event --from --to --local --worktrees --connected --depth --project --global --type --status --tag --brief --titles --full --limit --max-bytes --tool --dependency");
    try completeGroup(w, fish, "list", "--context --tool --dependency --inbox --outbox --records --all --ready --mine --blocked --needs-me --drafts --status --type --tag --file --limit --updated --reverse");
    const add_links = comptime blk: {
        @setEvalBranchQuota(5000);
        var flags: Str = " --link --origin";
        for (creation_links) |kind| flags = flags ++ " --" ++ kind.name(.option);
        break :blk flags;
    };
    try completeGroup(w, fish, "add", "--data --context --type --review --require-check --tag --slug --message --inbox --draft --to" ++ add_links);
    try completeGroup(w, fish, "edit", "--title --append --replace --revision --draft --data --context --add-tag --remove-tag --add-file --remove-file");
    const link_args = comptime blk: {
        @setEvalBranchQuota(5000);
        var args: Str = "--dry-run --revision";
        for (std.enums.values(Relation)) |kind| {
            if (kind != .ORIGIN) args = args ++ " " ++ kind.name(.option);
        }
        break :blk args;
    };
    try completeGroup(w, fish, "link", link_args);
    try completeGroup(w, fish, "unlink", link_args);
    try completeGroup(w, fish, "show", "--brief --full --handoff --history --references --evidence --explain --impact --relation --revision --format --depth --limit --context --tool --dependency");
    try completeGroup(w, fish, "doctor", "--advice --stale --since --limit --tool --dependency");
    try completeGroup(w, fish, "timeline", "--verify --input --plan --due --changed --closed --data --start --complete --cancel --outcome --note --context --tool --dependency --revision");
    try completeGroup(w, fish, "claim", "--review --lease --tag --renew --release --reason");
    try completeGroup(w, fish, "review", "--request --reply --message --stdin --section --reviewer --revision --diff --staged --commit --limit --max-bytes --tool --dependency");
    try completeGroup(w, fish, "accept", "--automatic --dry-run --type --revision --into --preview");
    try completeGroup(w, fish, "dismiss", "--withdraw --message");
    try completeGroup(w, fish, "project", "--init --status --list --join --leave --connections --connect --disconnect --scope --discover --prefer --forget --fork --upgrade");
    try completeGroup(w, fish, "policy", "--acceptance --checks --offline --grant --revoke --role");
    try completeGroup(w, fish, "draft", "--submit --inbox --discard");
    try completeGroup(w, fish, "skill", "--setup --status --remove --hook --agent --project --dry-run");
    if (!fish) {
        try w.print(" *) choices='{s}' ;;\n esac\n", .{names});
        try w.writeAll(if (zsh) " compadd -- \u{24}{=choices}\n}\ncompdef _lorebin lorebin\n" else " COMPREPLY=( $(compgen -W \"$choices\" -- \"\u{24}{COMP_WORDS[COMP_CWORD]}\") )\n}\ncomplete -F _lorebin lorebin\n");
    }
    return result.written();
}

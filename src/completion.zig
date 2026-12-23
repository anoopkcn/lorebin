const std = @import("std");
const commands = @import("commands.zig");
const help = @import("help.zig");
const Relation = @import("Record.zig").Relation;
const mem = std.mem;
const Str = []const u8;
const Flags = std.StringArrayHashMapUnmanaged(?Str);

fn collect(flags: *Flags, arena: mem.Allocator, syntax: Str) !void {
    var words = mem.tokenizeAny(u8, syntax, " []");
    while (words.next()) |word| {
        const name = mem.trimEnd(u8, word, ")");
        if (!mem.startsWith(u8, name, "--")) continue;
        const value = if (words.peek()) |next| switch (next[0]) {
            '-', '|', '(' => null,
            else => mem.trimEnd(u8, next, ")"),
        } else null;
        try flags.put(arena, name, value);
    }
}

fn collectPage(flags: *Flags, arena: mem.Allocator, page: help.Page) !void {
    try collect(flags, arena, page.usage);
    for (page.options) |option| try collect(flags, arena, option[0]);
}

fn withGlobals(flags: *Flags, arena: mem.Allocator, page: help.Page) !Str {
    for (page.globals) |option| try collect(flags, arena, option[0]);
    return mem.join(arena, " ", flags.keys());
}

fn verbs(comptime include_origin: bool) Str {
    return comptime blk: {
        @setEvalBranchQuota(10000);
        var text: Str = "";
        for (std.enums.values(Relation)) |kind| {
            if (kind != .ORIGIN or include_origin) text = text ++ " " ++ kind.verb();
        }
        break :blk text[1..];
    };
}

fn candidates(arena: mem.Allocator, value: Str) !Str {
    if (mem.eql(u8, value, "VERB")) return verbs(true);
    for (help.values) |entry| {
        if (mem.eql(u8, entry[0], value)) return mem.replaceOwned(u8, arena, entry[1], " | ", " ");
    }
    var items: std.ArrayList(Str) = .empty;
    var parts = mem.splitScalar(u8, value, '|');
    while (parts.next()) |part| {
        if (part.len > 0 and mem.findNone(u8, part, "abcdefghijklmnopqrstuvwxyz-") == null)
            try items.append(arena, part);
    }
    return mem.join(arena, " ", items.items);
}

fn branch(w: *std.Io.Writer, fish: bool, pattern: Str, words: Str) !void {
    if (fish) {
        try w.print("            case '{s}'\n                set choices '{s}'\n", .{ pattern, words });
    } else {
        try w.print("      {s}) choices='{s}' ;;\n", .{ pattern, words });
    }
}

pub fn generate(arena: mem.Allocator, shell: commands.Shell) !Str {
    var result = std.Io.Writer.Allocating.init(arena);
    const w = &result.writer;
    const fish = shell == .fish;
    try w.writeAll(switch (shell) {
        .fish => fish_start,
        .bash => "_lorebin() {\n  COMPREPLY=()\n  local -a input=(\"${COMP_WORDS[@]:1:COMP_CWORD-1}\")\n" ++ shell_start,
        .zsh => "_lorebin() {\n  local -a input=(\"${words[@]:1:$((CURRENT-2))}\")\n" ++ shell_start,
    });
    var topics = std.Io.Writer.Allocating.init(arena);
    var root: Flags = .empty;
    for (help.root_options) |option| try collect(&root, arena, option[0]);
    var names: std.ArrayList(Str) = .empty;
    for (commands.public_commands) |cmd| {
        const topic = cmd.path();
        try names.append(arena, topic);
        var flags: Flags = .empty;
        const page = help.command(cmd);
        try collectPage(&flags, arena, page);
        if (help.extra(cmd)) |other| {
            var scoped: Flags = .empty;
            try collectPage(&scoped, arena, other.page);
            for (scoped.keys(), scoped.values()) |name, value| try flags.put(arena, name, value);
            _ = scoped.orderedRemove(other.flag);
            if (fish) {
                try w.print("            case '{s}:{s}'\n                set view $word\n", .{ topic, other.flag });
            } else {
                try w.print("      {s}:{s}) view=$word ;;\n", .{ topic, other.flag });
            }
            try branch(&topics.writer, fish, try arena.print("{s}:{s}*", .{ topic, other.flag }), try withGlobals(&scoped, arena, other.page));
        }
        for (flags.keys(), flags.values()) |name, arg| {
            const value = arg orelse continue;
            const options = try candidates(arena, value);
            try branch(w, fish, try arena.print("{s}:{s}", .{ topic, name }), if (options.len == 0) " " else options);
        }
        const words = try withGlobals(&flags, arena, page);
        switch (cmd) {
            .link, .unlink => try branch(&topics.writer, fish, try arena.print("{s}:1", .{topic}), try arena.print("{s} {s}", .{ words, verbs(false) })),
            .completion => try branch(&topics.writer, fish, "completion:0", try arena.print("{s} {s}", .{ words, commands.choices(commands.Shell, " ") })),
            else => {},
        }
        try branch(&topics.writer, fish, try arena.print("{s}:*", .{topic}), words);
    }
    for (root.keys(), root.values()) |name, arg| {
        if (arg != null) try branch(w, fish, try arena.print("*:{s}", .{name}), " ");
    }
    try names.appendSlice(arena, root.keys());
    try w.writeAll(if (fish) fish_topics else shell_topics);
    try branch(w, fish, ":0", try mem.join(arena, " ", names.items));
    try w.writeAll(topics.written());
    try w.writeAll(switch (shell) {
        .fish => fish_end,
        .bash => shell_end ++ "  COMPREPLY=( $(compgen -W \"$choices\" -- \"${COMP_WORDS[COMP_CWORD]}\") )\n}\ncomplete -F _lorebin lorebin\n",
        .zsh => shell_end ++ "  compadd -- ${=choices}\n}\ncompdef _lorebin lorebin\n",
    });
    return result.written();
}

fn aliases(comptime fish: bool) Str {
    comptime var text: Str = "";
    inline for (commands.short_flags) |flag| {
        text = text ++ if (fish)
            "            case " ++ flag[0] ++ "\n                set word " ++ flag[1] ++ "\n"
        else
            "      " ++ flag[0] ++ ") word=" ++ flag[1] ++ " ;;\n";
    }
    return text;
}

const shell_aliases = aliases(false);
const fish_aliases = aliases(true);

const shell_start =
    \\  local topic='' word choices='' pos=0 help='' view=''
    \\  for word in "${input[@]}"; do
    \\    [[ $word == -- ]] && return 0
    \\    if [[ -n $choices ]]; then choices=''; continue; fi
    \\    case $word in
    \\
++ shell_aliases ++
    \\    esac
    \\    case $word in
    \\      --version) return 0 ;;
    \\      --help) help=1 ;;
    \\      --*) ;;
    \\      *) if [[ -z $topic ]]; then topic=$word; else pos=$((pos+1)); fi ;;
    \\    esac
    \\    case "$topic:$word" in
    \\
;

const shell_topics =
    \\    esac
    \\  done
    \\  if [[ -z $choices ]]; then
    \\    case "$topic:$view$pos" in
    \\
;

const shell_end =
    \\    esac
    \\    if [[ -z $topic && -n $help ]]; then choices='--all'; fi
    \\  fi
    \\
;

const fish_start =
    \\function __lorebin_complete
    \\    set -l topic ''
    \\    set -l choices ''
    \\    set -l pos 0
    \\    set -l help ''
    \\    set -l view ''
    \\    for word in (commandline -opc)[2..-1]
    \\        test "$word" = --; and return
    \\        if test -n "$choices"
    \\            set choices ''
    \\            continue
    \\        end
    \\        switch "$word"
    \\
++ fish_aliases ++
    \\        end
    \\        switch "$word"
    \\            case --version
    \\                return
    \\            case --help
    \\                set help 1
    \\            case '--*'
    \\            case '*'
    \\                if test -z "$topic"
    \\                    set topic "$word"
    \\                else
    \\                    set pos (math $pos + 1)
    \\                end
    \\        end
    \\        switch "$topic:$word"
    \\
;

const fish_topics =
    \\        end
    \\    end
    \\    if test -z "$choices"
    \\        switch "$topic:$view$pos"
    \\
;

const fish_end =
    \\        end
    \\        if test -z "$topic"; and test -n "$help"
    \\            set choices --all
    \\        end
    \\    end
    \\    string split -n ' ' -- "$choices"
    \\end
    \\complete -c lorebin -f -a '(__lorebin_complete)'
    \\
;

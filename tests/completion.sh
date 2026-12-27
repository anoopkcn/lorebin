set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export LC_ALL=C

"$bin" --help --all >reference
awk '
    /^Values:/ {exit}
    /^  [a-z]/ {key = $1}
    /^  / {usage[key] = usage[key] " " $0}
    END {
        for (cmd in usage) {
            if (cmd ~ /:$/) continue
            print cmd
            print usage[cmd] > (cmd ".usage")
            for (group in usage)
                if (group ~ /:$/ && index(usage[cmd], "[" substr(group,1,length(group)-1) " options]"))
                    print usage[group] > (cmd ".usage")
        }
    }
' reference >commands

globals() {
    awk '/^Global options:/ {show=1} show {sub(/^  -[a-z], /, "  ")} show && /^  --/ {print $1}'
}

{ cat commands; globals <reference; } | sort -u >root
common=$("$bin" recall --help | globals)
verbs=$(awk '
    /^  From \/ To/ {table=1; next}
    table && /^  (rule|note|fact|task) / {$1=""; print}
' reference)
while read -r cmd; do
    {
        grep -Eo -- '--[a-z-]+' "$cmd.usage" || :
        "$bin" "$cmd" --help | globals
        if test "$cmd" = completion; then echo 'bash zsh fish' | tr ' ' '\n'; fi
    } | sort -u >"$cmd.expected"
done <commands

suggest() {
    case "$shell" in
        bash) bash -c '
            . ./script
            COMP_WORDS=(lorebin "$@" "")
            COMP_CWORD=$(($# + 1))
            _lorebin
            printf "%s\n" "${COMPREPLY[@]}"
        ' bash "$@" ;;
        zsh) zsh -f -c '
            compdef() { :; }
            compadd() { shift; printf "%s\n" "$@"; }
            . ./script
            words=(lorebin "$@" "")
            CURRENT=${#words[@]}
            _lorebin
        ' zsh "$@" ;;
        fish) fish -N -c 'source ./script; complete -C "lorebin $argv "' -- "$@" ;;
    esac
}

compare() {
    expected=$1
    shift
    suggest "$@" >actual
    sed '/^$/d' actual | sort >sorted
    diff -u "$expected" sorted || { echo "Failed to complete lorebin $* in $shell" >&2; exit 1; }
}

expect() {
    printf '%s\n' "$1" | tr ' ' '\n' | sed '/^$/d' | sort >expected
    shift
    compare expected "$@"
}

for shell in bash zsh fish; do
    "$bin" completion "$shell" >script
    "$bin" completion "$shell" --json | jq -j .result | cmp - script
    test "$(grep -Ec 'search|remember|work add|record edit|skill setup|--propos|--suggest|--sent|--both|--depends-on|--add-assumes|--infer-link|--impact|--explain' script)" = 0
    if test "$shell" != bash; then command -v "$shell" >/dev/null || continue; fi
    "$shell" -n script
    compare root
    while read -r cmd; do
        compare "$cmd.expected" --root list "$cmd"
    done <commands
    expect '--all' --help
    expect '--all' -h
    expect '' -v
    expect '' add --
    expect '' add --tag
    expect 'task note fact rule' --agent recall add --type
    expect 'task note fact rule' add -t
    expect '' add -m
    expect '' list -n
    expect 'human independent both' add --review
    expect 'task note' policy --type
    expect 'none metric command subject' policy --acceptance automatic --require
    expect 'local connected' project --scope
    expect 'markdown' show ID --format
    expect 'open closed' recall --status
    expect 'pending accepting accepted dismissed withdrawn' list --inbox --status
    expect 'pending accepting accepted dismissed withdrawn' list --status accepted --status
    expect 'succeeded failed' timeline ID --complete ACTION --outcome
    expect 'passed failed' add TITLE --claim CLAIM --check
    expect 'codex claude pi antigravity opencode' skill --agent
    expect "$common --tool --dependency" show ID --evidence
    expect "$common --tool --dependency --since --limit --all" doctor
    expect "$common --file --type --id --limit --local --worktrees --connected --project --global" recall --similar
    filters="$verbs source based-on derived-from"
    expect "$filters" show ID --relation
    expect "$common --brief --depth --limit --follow --leads --relation --context --tool --dependency" show ID --trace
    expect 'reasons effects' show ID --trace --follow
    expect "$filters" show --trace ID --brief --depth 1 --relation
    expect "$filters" edit SOURCE --unlink TARGET --relation
    expect '' edit SOURCE --link
    compare edit.expected edit SOURCE --link TARGET
done

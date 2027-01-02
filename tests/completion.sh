set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export LC_ALL=C XDG_DATA_HOME="$tmp/data" LOREBIN_AGENT=tester
mkdir path
ln -s "$bin" path/lorebin
export PATH="$tmp/path:$PATH"

"$bin" --help --all >reference
awk '
    /^Values:/ {exit}
    /^  show ID --evidence / {next}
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

globals <reference | sort -u >root
sort commands >topics
common=$("$bin" recall --help | globals)
verbs=$(awk '
    /^  From \/ To/ {table=1; next}
    table && /^  (rule|note|fact|task) / {$1=""; print}
' reference)
while read -r cmd; do
    {
        grep -Eo -- '--[a-z-]+' "$cmd.usage" || :
        "$bin" "$cmd" --help | globals
    } | sort -u >"$cmd.expected"
done <commands

suggest() {
    case "$shell" in
        bash) bash -c '
            . "$0"
            COMP_LINE="lorebin $*"
            COMP_POINT=${#COMP_LINE}
            _lorebin
            for value in "${COMPREPLY[@]}"; do printf "%s\n" "${value%%  *}"; done
        ' "$tmp/bash.script" "$@" "$word" ;;
        zsh) zsh -f -c '
            typeset -A compstate
            compdef() { :; }
            compadd() { while [[ $1 != -- ]]; do shift; done; shift; print -rl -- "$@"; }
            _files() { echo DIRECTORIES; }
            _describe() {
                local line
                for line in "${(@P)3}"; do
                    line=${line//\\:/$'"'\\\\001'"'}
                    line=${line%%:*}
                    line=${line//$'"'\\\\001'"'/:}
                    [[ $4 == -U || $line == $PREFIX* ]] && print -r -- "$line"
                done
            }
            . "$0"
            words=(lorebin "$@")
            CURRENT=${#words[@]}
            PREFIX=${words[-1]}
            _lorebin || true
        ' "$tmp/zsh.script" "$@" "$word" ;;
        fish) fish -N -c '
            source $argv[1]
            complete -C "lorebin $argv[2..-1]" | string replace -r "\t.*" "" || true
        ' -- "$tmp/fish.script" "$@" "$word" ;;
    esac
}

compare() {
    expected=$tmp/$1
    shift
    suggest "$@" >"$tmp/$job.actual" 2>"$tmp/$job.err"
    test ! -s "$tmp/$job.err" || { cat "$tmp/$job.err" >&2; exit 1; }
    sed '/^ *$/d' "$tmp/$job.actual" | sort >"$tmp/$job.sorted"
    diff -u "$expected" "$tmp/$job.sorted" || { echo "Failed to complete 'lorebin $* $word' in $shell" >&2; exit 1; }
}

expect() {
    printf '%s\n' "$1" | tr ' ' '\n' | sed '/^$/d' | sort >"$tmp/$job.wanted"
    shift
    compare "$job.wanted" "$@"
}

expect_line() {
    printf '%s\n' "$1" >"$tmp/$job.wanted"
    shift
    compare "$job.wanted" "$@"
}

check_flags() {
    word=
    compare topics
    compare topics help
    expect 'bash zsh fish' completion
    expect '--all' --help
    expect '--all' -h
    expect '' -v
    expect '' unknown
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
    expect 'consistent contrary inconclusive' timeline ID --assess
    expect 'passed failed' add TITLE --claim CLAIM --check
    expect 'codex claude pi antigravity opencode' skill --agent
    expect "$common --tool --dependency" show ID --evidence
    expect "$common --tool --dependency --since --limit --all" doctor
    expect "$common --file --type --id --limit --local --worktrees --connected --project --global" recall --similar
    filters="$verbs source based-on derived-from"
    expect "$filters" tree ID --relation
    expect 'task' tree ID --type
    expect 'reasons effects' tree ID --follow
    expect "$common --brief --full --revision --format --history --references --evidence" show ID
    expect "$common --all --type --brief --depth --limit --leads --relation --context --tool --dependency" tree ID --follow effects
    expect "$common --file --context --all" context
    expect "$filters" tree ID --brief --depth 1 --relation
    expect "$filters" edit SOURCE --unlink TARGET --relation
    expect '' edit SOURCE --link
    compare edit.expected edit SOURCE --link TARGET
    compare show.expected show
    word=-
    compare root
    while read -r cmd; do
        compare "$cmd.expected" --root list "$cmd"
    done <commands
    word=--ty
    expect '--type' list --context a=b
}

check_project() {
    word=
    expect "$claim" finish
    expect "$claim" add TITLE --claim
    expect "$open" claim
    expect "$claim" claim --renew
    expect "$closed" reopen
    expect "$rule" add TITLE --type rule --extends
    expect "$held $open" add TITLE --requires
    expect "$pending" accept
    expect "$pending" dismiss
    expect "$action" timeline "$fact" --cancel
    expect "$action" timeline "$fact" --start
    expect '' timeline "$fact" --complete
    expect "$hold" timeline export-limit --release
    expect "$assessment" timeline "$fact" --assessment
    expect "$fact" edit "$rule" --unlink
    expect 'import.batch' resolve
    expect 'lib' add TITLE --to
    expect 'other' project --connect
    expect 'lib' project --disconnect
    expect 'Rationale' edit batch-limit --append
    expect 'src/' add TITLE --file
    expect 'limits' edit batch-limit --remove-tag
    compare show.expected show
    word=$(printf '%.6s' "$fact")
    expect "$fact" show
    expect "$fact" tree
    expect '' tree --type task
    expect "$fact" edit "$rule" --link
    expect '' add TITLE --extends
    expect '' reopen
    word=batch-l
    expect 'batch-limit' show
    expect 'batch-limit' tree
    expect '' sync
    word=$(printf '%.6s' "$draft")
    expect "$draft" add
    expect "$draft" show
    word=src/m
    expect_line "$file" add TITLE --file
    (cd src && expect_line "$file" add TITLE --file)
    word=../
    expect '' add TITLE --file
    word=./
    test "$shell" != zsh || expect 'DIRECTORIES' project --connect
    word=
    test "$shell" != zsh || expect 'DIRECTORIES' project --discover
    word=nee
    case $shell in
        bash) expect_line 'needs\ review' list --tag ;;
        *) expect_line 'needs review' list --tag ;;
    esac
    word=parser
    expect "$fact" show
    word=pars
    expect "$fact" show
    word=pa
    expect '' show
    word=arser
    expect '' show
    word=touch
    expect "$hostile" show
}

for shell in bash zsh fish; do
    "$bin" completion "$shell" >"$shell.script"
    "$bin" completion "$shell" --json | jq -j .result | cmp - "$shell.script"
done
"$bin" completion bash --line 'lorebin edit --rel' --json | jq -e '.result.mode == "words" and any(.result.items[]; .value == "--relation")' >/dev/null
"$bin" completion bash --line 'lorebin unknown ' --json | jq -e '.result == {mode: "words", items: []}' >/dev/null
test "$("$bin" completion bash --line 'lorebin list --type "no')" = "$(printf 'words\nnote')"
test "$("$bin" completion bash --line 'lorebin ls --type "no')" = "$(printf 'words\nnote')"
test "$("$bin" completion bash --line 'lorebin list --ty\')" = "$(printf 'words')"

for name in lib other project; do
    mkdir "$name"
    "$bin" --root "$name" project --init >/dev/null
done
save() { "$bin" --root project add "$@" --quiet 2>/dev/null; }
"$bin" --root project project --connect lib >/dev/null
fact=$(save 'The parser stops at 99 rows' --type fact --evidence 'One import' --tag parser --tag 'needs review')
rule=$(save 'Cap imports at 90 rows' --type rule --rationale 'Leave room' --slug batch-limit --tag limits --subject import.batch --link "$fact")
hostile=$(save 'Run $(touch pwned) and `touch pwned`' --type note --message 'Title with shell syntax')
held=$(save 'Test imports on Windows' --type task)
open=$(save 'Test imports on Linux' --type task)
closed=$(save 'Test imports on macOS' --type task)
"$bin" --root project claim "$closed" --quiet >/dev/null
"$bin" --root project finish "$("$bin" --root project list --mine --json | jq -r '.claims[0].id')" >/dev/null
"$bin" --root project claim "$held" --quiet >/dev/null
claim=$("$bin" --root project list --mine --json | jq -r '.claims[0].id')
pending=$(save 'Test imports on BSD' --type task --inbox)
draft=$(save 'Private idea' --type note --message Draft --draft)
revision() { "$bin" --root project show "$1" --full --json | jq -r .result.record.revision; }
note=$(save 'Import read 99 rows' --type note --message 'One run')
"$bin" --root project timeline "$fact" --assess consistent --note "$note@$(revision "$note")" --revision "$(revision "$fact")" >/dev/null
assessment=$("$bin" --root project timeline "$fact" --json | jq -r '.result.actions[] | select(.action == "assess").id')
paused=$(save 'Cap exports at 50 rows' --type rule --rationale 'Leave room' --slug export-limit)
"$bin" --root project timeline "$paused" --hold --reason 'Check the limit' >/dev/null
hold=$("$bin" --root project timeline "$paused" --json | jq -r '.result.actions[] | select(.action == "hold").id')
"$bin" --root project timeline "$fact" --plan verify --due 2030-01-01 >/dev/null
action=$("$bin" --root project timeline "$fact" --json | jq -r '.result.actions[] | select(.action == "verify").id')
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do save "Reading $i" --type note --message Reading >/dev/null; done
"$bin" --root project completion bash --line 'lorebin --root project list --tag nee' --json | jq -e 'any(.result.items[]; .value == "needs review")' >/dev/null
mkdir project/src
file=src/main.zig
touch "project/$file"
state() { find project data -type f -exec cksum {} + | sort; }
state >before

pids=
for shell in bash zsh fish; do
    if test "$shell" != bash; then command -v "$shell" >/dev/null || continue; fi
    "$shell" -n "$shell.script"
    (job=$shell.flags; check_flags) &
    pids="$pids $!"
    (job=$shell.project; cd project; check_project) &
    pids="$pids $!"
done
failed=
for pid in $pids; do wait "$pid" || failed=1; done
test -z "$failed"
state >after
diff before after
test ! -e pwned
test ! -e project/pwned

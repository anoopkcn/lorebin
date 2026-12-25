#!/bin/sh
set -eu
bin=$(realpath "$1")
sh "$(dirname "$0")/first-session.sh" "$bin"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

(
    cd "$tmp"
    export XDG_DATA_HOME="$tmp/data"
    case "$bin" in *.exe) export XDG_DATA_HOME="$(cygpath -w "$tmp/data")" ;; esac
    set -x
    "$bin" project --init
    id=$("$bin" add "Check record writes")
    file=".lorebin/records/$id/RECORD.md"
    grep -Fxq -- '- STATUS: OPEN' "$file"

    echo 'Found the smokeprobe marker.' | "$bin" edit "$id" --append Findings --stdin
    grep -Fxq 'Found the smokeprobe marker.' "$file"
    "$bin" finish "$("$bin" claim "$id")"
    grep -Fxq -- '- STATUS: CLOSED' "$file"

    "$bin" recall --broad smokeprobe >matches
    grep -Fq "$id  closed task" matches
    grep -Fxq "Check record writes" matches
    grep -Fq 'Found the smokeprobe marker.' matches
    grep -Fxq '1 result shown' matches

    echo 'First writer.' | "$bin" edit "$id" --append Findings --stdin &
    first=$!
    echo 'Second writer.' | "$bin" edit "$id" --append Findings --stdin
    wait "$first"
    grep -Fxq 'First writer.' "$file"
    grep -Fxq 'Second writer.' "$file"
    "$bin" recall --broad writer --full >matches
    grep -Fq 'First writer.' matches
    grep -Fq 'Second writer.' matches
    printf '\n## Resolution\n\nExternal change.\n' >>"$file"
    test -z "$("$bin" recall --broad external)"
    "$bin" sync
    "$bin" recall --broad external >matches
    grep -Fq 'External change.' matches

    claim_slug() {
        "$bin" add "Slug contention" --type fact --slug single-owner >"$1" 2>"$1.err" || test "$?" -eq 4
    }
    claim_slug first &
    first=$!
    claim_slug second
    wait "$first"
    test "$(cat first second | wc -l)" -eq 1
    grep -q 'already used by' first.err second.err
    "$bin" show single-owner --full | grep -Fxq -- '- SLUG: single-owner'

    mkdir src
    task=$("$bin" add "Exercise scoped rules" --file src/sample.zig)
    "$bin" add "Use batches of 16" --type rule --subject sender.batch --data '{"limit":16}' --slug batch-default
    "$bin" add "Priority lane" --type rule --subject sender.batch --context lane=priority --data '{"limit":4}' --extends batch-default
    "$bin" resolve sender.batch --context lane=priority | grep -q '^sender.batch  \[resolved\]        {"limit":4}$'
    "$bin" show batch-default --trace | grep -q 'Priority lane'

    printf '%s\n' 'flushCache();' >src/cache.zig
    note=$("$bin" add "Flush on exit" --type fact --message "Call flushCache on exit.")
    "$bin" recall --line 'src\cache.zig:1' >matches
    grep -Fq "$note" matches
    grep -Fq 'Call flushCache on exit.' matches
    "$bin" recall --line src/cache.zig:1 | cmp - matches

    policy=$("$bin" add "Keep backups" --type rule)
    for record in "$id" "$note" "$policy"; do
        echo "$record" | grep -Eq '^[0-9a-hjkmnp-tv-z]{12}$'
    done
    "$bin" add "Expire backups" --type rule --supersedes "$policy"
    suggestion=$("$bin" add --inbox "Check backups")
    "$bin" list --inbox | grep -Fq "$suggestion"
    "$bin" review "$suggestion" --message "Reproduce locally."
    "$bin" show "$suggestion" --history | grep -Fq 'Reproduce locally.'
    "$bin" dismiss "$suggestion"
    test "$("$bin" list --inbox --quiet)" = "$task"
    "$bin" doctor

    case "$bin" in
        *.exe)
            "$bin" recall --broad --file 'src\sample.zig' >matches
            grep -Fq "$task" matches
            other=$("$bin" add "Check path separators" --file 'src\other.zig')
            grep -Fxq -- '- FILES: src/other.zig' ".lorebin/records/$other/RECORD.md"
            ;;
    esac

    "$bin" skill --setup --agent codex --project
    test -f .agents/skills/lorebin/SKILL.md
    "$bin" skill --remove --agent codex --project
    test ! -f .agents/skills/lorebin/SKILL.md
)

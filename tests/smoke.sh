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
    "$bin" init
    id=$("$bin" new "Check record writes")
    file=".lorebin/records/$id/RECORD.md"
    grep -Fxq -- '- STATUS: OPEN' "$file"

    echo 'Found the smokeprobe marker.' | "$bin" edit "$id" --append Findings --stdin
    grep -Fxq 'Found the smokeprobe marker.' "$file"
    "$bin" edit --status closed "$id"
    grep -Fxq -- '- STATUS: CLOSED' "$file"

    "$bin" search smokeprobe >matches
    grep -Fxq "$id  [closed task]     Check record writes" matches
    grep -Fq 'Found the smokeprobe marker.' matches

    echo 'First writer.' | "$bin" edit "$id" --append Findings --stdin &
    first=$!
    echo 'Second writer.' | "$bin" edit "$id" --append Findings --stdin
    wait "$first"
    grep -Fxq 'First writer.' "$file"
    grep -Fxq 'Second writer.' "$file"
    "$bin" search writer >matches
    grep -Fq 'First writer.' matches
    grep -Fq 'Second writer.' matches
    printf '\n## Resolution\n\nExternal change.\n' >>"$file"
    test -z "$("$bin" search external)"
    "$bin" sync
    "$bin" search external >matches
    grep -Fq 'External change.' matches

    claim_slug() {
        "$bin" new "Slug contention" --type note --slug single-owner >"$1" 2>"$1.err" || test "$?" -eq 4
    }
    claim_slug first &
    first=$!
    claim_slug second
    wait "$first"
    test "$(cat first second | wc -l)" -eq 1
    grep -q 'already used by' first.err second.err
    "$bin" show single-owner --full | grep -Fxq -- '- SLUG: single-owner'

    mkdir src
    echo '// TODO: Check concurrent conversion' >src/sample.zig
    cp src/sample.zig src/two,parts.zig
    code=0
    "$bin" todo --apply >out 2>err || code=$?
    test "$code" -eq 2
    test ! -s out
    grep -Fq 'src/two,parts.zig' err
    cmp src/sample.zig src/two,parts.zig
    "$bin" todo --file src/sample.zig --apply &
    first=$!
    "$bin" todo --file src/sample.zig --apply
    wait "$first"
    open=$("$bin" list --type task)
    task=${open%% *}
    test "$open" = "$task  [open task]       Check concurrent conversion"
    grep -Fq "TASK($task)" src/sample.zig
    grep -Fxq -- '- FILES: src/sample.zig' ".lorebin/records/$task/RECORD.md"

    printf '%s\n' 'flushCache();' >src/cache.zig
    note=$("$bin" new "Flush on exit" --type note -m "Call flushCache on exit.")
    "$bin" why 'src\cache.zig:1' >matches
    grep -Fq "$note" matches
    grep -Fq 'Call flushCache on exit.' matches
    "$bin" why --file src/cache.zig --line 1 | cmp - matches

    policy=$("$bin" new "Keep backups" -t decision)
    for record in "$id" "$note" "$policy"; do
        echo "$record" | grep -Eq '^[0-9a-hjkmnp-tv-z]{12}$'
    done
    "$bin" new "Expire backups" -t decision --supersedes "$policy"
    proposal=$("$bin" suggestion new "Check backups")
    "$bin" suggestion list | grep -Fq "$proposal"
    "$bin" suggestion review "$proposal" -m "Reproduce locally."
    "$bin" suggestion history "$proposal" | grep -Fq 'Reproduce locally.'
    "$bin" suggestion dismiss "$proposal"
    test -z "$("$bin" suggestion list)"
    "$bin" doctor

    case "$bin" in
        *.exe)
            "$bin" search --file 'src\sample.zig' >matches
            grep -Fq "$task" matches
            other=$("$bin" new "Check path separators" --file 'src\other.zig')
            grep -Fxq -- '- FILES: src/other.zig' ".lorebin/records/$other/RECORD.md"
            "$bin" todo --file 'src\sample.zig'
            ;;
    esac

    "$bin" skill setup --agent codex --project
    test -f .agents/skills/lorebin/SKILL.md
    "$bin" skill remove --agent codex --project
    test ! -f .agents/skills/lorebin/SKILL.md
)

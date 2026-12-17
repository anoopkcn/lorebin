#!/bin/sh
set -efu
bin=$(realpath "$1")
fixture=tests/ranking/locations
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export LC_ALL=C XDG_DATA_HOME="$tmp/data"

for root in "$tmp/first" "$tmp/second"; do
    mkdir -p "$root/.lorebin"
    cp -R tests/ranking/.lorebin/records "$root/.lorebin/"
    cp -R "$fixture/records/." "$root/.lorebin/records/"
    cp -R "$fixture/src" "$root/"
    "$bin" --root "$root" doctor
    "$bin" --root "$root" sync >/dev/null
done

print_row() {
    printf '%-18s  %-15s  %-15s  %-4s  %-7s  %s\n' "$@"
}

printf '\nSource locations with an 8,000-byte passage budget\n'
print_row Location Query Expected Rank Passage 'Unsupported records'
test -s "$fixture/cases.tsv"
while IFS="$(printf '\t')" read -r location identifier target related; do
    file=${location%:*}
    line=${location##*:}
    name=$(awk -v line="$line" 'NR == line && $1 == "const" { sub(/:$/, "", $2); print $2 }' "$tmp/first/$file")
    if [ "$name" != "$identifier" ]; then
        echo "Expected $identifier at $location" >&2
        exit 1
    fi
    for ref in "$target" $related; do
        if [ "$ref" = - ]; then continue; fi
        record="$tmp/first/.lorebin/records/${ref%:*}/RECORD.md"
        text=$(sed -n "${ref#*:}p" "$record")
        if [ -z "$text" ]; then
            echo "Missing passage at $ref" >&2
            exit 1
        fi
        jq -cn --arg ref "$ref" --arg text "$text" '{($ref): $text}'
    done >"$tmp/evidence"

    for query in 'file only' "$name" "$(printf '%s' "$name" | tr _ ' ')" recall; do
        set -- --file "$file"
        if [ "$query" != 'file only' ]; then set -- "$@" -- "$query"; fi
        for root in "$tmp/first" "$tmp/second"; do
            if [ "$query" = recall ]; then
                "$bin" --root "$root" recall --json --max-bytes 8000 --line "$location" >"$root/result"
            else
                "$bin" --root "$root" search --local --json --max-bytes 8000 "$@" >"$root/result"
            fi
        done
        if ! cmp "$tmp/first/result" "$tmp/second/result"; then
            echo "Search results differ for $location ($query)" >&2
            exit 1
        fi
        jq -er --arg target "$target" --slurpfile evidence "$tmp/evidence" '
            ($evidence | add // {}) as $expected |
            .result.matches | map(.record.id as $id | {
                id: $id,
                hits: [.passages[] | "\($id):\(.line)" as $ref | select($expected[$ref] == .text) | $ref]
            }) |
            (map(.id) | index($target | split(":")[0])) as $rank |
            (map(select(.hits == []) | .id)) as $unsupported |
            [
                if $target == "-" then "-" elif $rank then $rank + 1 else "miss" end,
                if $target == "-" then "-" elif any(.[]; .hits | index($target)) then "yes" else "no" end,
                if $unsupported == [] then "0" else "\($unsupported | length)  \($unsupported | join(", "))" end
            ] | @tsv
        ' "$tmp/first/result" >"$tmp/score"
        IFS="$(printf '\t')" read -r rank passage unsupported <"$tmp/score"
        print_row "$location" "$query" "$target" "$rank" "$passage" "$unsupported"
        if [ "$query" = recall ]; then
            if [ "$target" = - ]; then
                test "$unsupported" = 0
            else
                test "$passage" = yes && test "$rank" -le 3 || exit 1
            fi
        fi
    done
done <"$fixture/cases.tsv"

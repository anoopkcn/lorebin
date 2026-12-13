#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export LC_ALL=C XDG_DATA_HOME="$tmp/data"
mkdir "$tmp/.lorebin"
cp -R tests/ranking/.lorebin/records "$tmp/.lorebin/"
"$bin" --root "$tmp" doctor
"$bin" --root "$tmp" sync >/dev/null

while IFS="$(printf '\t')" read -r origin target file query; do
    set -- --root "$tmp" search --local --cached --max-bytes 8000 --json
    if [ "$file" != - ]; then set -- "$@" --file "$file"; fi
    if [ "$query" != - ]; then set -- "$@" -- "$query"; fi
    "$bin" "$@" >"$tmp/result"
    if [ "$target" = - ]; then
        rank=$(jq -er '.result.matches | length' "$tmp/result")
    else
        test -f "$tmp/.lorebin/records/$target/RECORD.md"
        rank=$(jq -er --arg target "$target" '.result.matches | map(.record.id) | (index($target) // -1) + 1' "$tmp/result")
    fi
    printf '%s\t%s\t%s\t%s\t%s\n' "$rank" "$target" "$origin" "$file" "$query"
done <tests/ranking/queries.tsv >"$tmp/ranks"

awk -F '\t' '
    BEGIN { print "Rank  Expected record      Query source    File  Query" }
    $2 == "-" {
        negatives++
        if (!$1) empty++
        printf "%d matches  %s  %s\n", $1, $4, $5
        next
    }
    {
        total++
        if ($1 > 0) reciprocal += 1 / $1
        if ($1 > 0 && $1 <= 3) top++
        printf "%-4s  %s  %-14s  %s  %s\n", ($1 ? $1 : "miss"), $2, $3, $4, $5
    }
    END {
        if (!total || !negatives) exit 1
        printf "Top three: %d/%d (%.1f%%)\n", top, total, 100 * top / total
        printf "Mean reciprocal rank: %.4f\n", reciprocal / total
        printf "Expected empty: %d/%d\n", empty, negatives
    }
' "$tmp/ranks"

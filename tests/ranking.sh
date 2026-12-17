#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export LC_ALL=C XDG_DATA_HOME="$tmp/data"
mkdir "$tmp/.lorebin" "$tmp/search" "$tmp/brief" "$tmp/show" "$tmp/summary" "$tmp/recall"
cp -R tests/ranking/.lorebin/records "$tmp/.lorebin/"
"$bin" --root "$tmp" doctor
"$bin" --root "$tmp" sync >/dev/null
"$bin" skill show >"$tmp/guide"

number=0
while IFS="$(printf '\t')" read -r origin target file query; do
    number=$((number+1))
    set --
    if [ "$file" != - ]; then set -- "$@" --file "$file"; fi
    if [ "$query" != - ]; then set -- "$@" -- "$query"; fi
    "$bin" --root "$tmp" search --local --json "$@" >"$tmp/result"
    "$bin" --root "$tmp" search --local --brief "$@" >"$tmp/titles"
    "$bin" --root "$tmp" recall --json "$@" >"$tmp/memory"
    if [ "$target" = - ]; then
        rank=$(jq -er '.result.matches | length' "$tmp/result")
        brief=$(wc -l <"$tmp/titles")
        recall=$(jq -er '.result | select(.empty_store == false) | .matches | length' "$tmp/memory")
    else
        test -f "$tmp/.lorebin/records/$target/RECORD.md"
        rank=$(jq -er --arg target "$target" '.result.matches | map(.record.id) | (index($target) // -1) + 1' "$tmp/result")
        brief=$(awk -v id="$target" '$1 == id { rank = NR } END { print rank + 0 }' "$tmp/titles")
        recall=$(jq -er --arg target "$target" '.result.matches | map(.record.id) | (index($target) // -1) + 1' "$tmp/memory")
        "$bin" --root "$tmp" recall "$@" >"$tmp/recall/$number"
        mv "$tmp/titles" "$tmp/brief/$number"
        "$bin" --root "$tmp" search --local "$@" >"$tmp/search/$number"
        "$bin" --root "$tmp" show "$target" >"$tmp/show/$number"
        "$bin" --root "$tmp" show "$target" --brief >"$tmp/summary/$number"
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%d\t%d\n' "$rank" "$target" "$origin" "$file" "$query" "$brief" "$recall"
done <tests/ranking/queries.tsv >"$tmp/ranks"

awk -F '\t' '
    BEGIN { print "Rank  Brief  Recall  Expected record  Query source    File  Query" }
    $2 == "-" {
        negatives++
        if (!$1) empty++
        if (!$6) brief_empty++
        if (!$7) recall_empty++
        printf "%d matches, %d brief, %d recall  %s  %s\n", $1, $6, $7, $4, $5
        next
    }
    {
        total++
        if ($1 > 0) reciprocal += 1 / $1
        if ($1 > 0 && $1 <= 3) top++
        if ($6) found++
        if ($7) recalled++
        printf "%-4s  %-5s  %-6s  %s  %-14s  %s  %s\n", ($1 ? $1 : "miss"), ($6 ? $6 : "miss"), ($7 ? $7 : "miss"), $2, $3, $4, $5
    }
    END {
        if (!total || !negatives) exit 1
        printf "Top three: %d/%d (%.1f%%)\n", top, total, 100 * top / total
        printf "Mean reciprocal rank: %.4f\n", reciprocal / total
        printf "Expected empty: %d/%d\n", empty, negatives
        printf "Brief search: %d/%d found, %d/%d expected empty\n", found, total, brief_empty, negatives
        printf "Recall: %d/%d found, %d/%d expected empty\n", recalled, total, recall_empty, negatives
    }
' "$tmp/ranks"

report_tokens() {
    label=$1
    shift
    if test -n "${LOREBIN_TOKEN_COUNTER:-}"; then
        "$LOREBIN_TOKEN_COUNTER" "$@" >"$tmp/counts"
    else
        for path do
            echo "$(( ($(wc -c <"$path") + 3) / 4 ))"
        done >"$tmp/counts"
    fi
    jq -ers --arg label "$label" --argjson n "$#" '
        if length != $n or any(type != "number" or . < 0) then error("Invalid token counts") else
        sort | "\($label): \((.[(($n-1)/2 | floor)] + .[($n/2 | floor)]) / 2) median, \(max) max" end
    ' "$tmp/counts"
}

if test -n "${LOREBIN_TOKEN_COUNTER:-}"; then
    echo "Output tokens measured with $LOREBIN_TOKEN_COUNTER"
else
    echo "Estimated output tokens at four bytes per token"
fi
report_tokens "search" "$tmp/search/"*
report_tokens "search --brief" "$tmp/brief/"*
report_tokens "recall" "$tmp/recall/"*
report_tokens "show" "$tmp/show/"*
report_tokens "show --brief" "$tmp/summary/"*
report_tokens "skill show" "$tmp/guide"

sh tests/ranking/locations.sh "$bin"
if command -v git >/dev/null; then
    sh tests/ranking/reviews.sh "$bin"
fi

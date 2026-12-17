#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export LC_ALL=C XDG_DATA_HOME="$tmp/data"
fixture=tests/ranking/reviews
locations=tests/ranking/locations
awk -F '\t' '{print $2 "\t" $3 ($4 == "-" ? "" : " " $4)}' "$locations/cases.tsv" >"$tmp/cases"
cat "$fixture/cases.tsv" >>"$tmp/cases"

for root in "$tmp/first" "$tmp/second"; do
    git init -q "$root"
    records="$root/.lorebin/records"
    mkdir -p "$records"
    cp -R "$locations/records/." "$records/"
    while IFS="$(printf '\t')" read -r id passage; do
        file="$records/$id/RECORD.md"
        if [ ! -f "$file" ]; then
            mkdir "$records/$id"
            printf '# Excerpt\n\n- TYPE: finding\n- CREATED: 2026-12-12T00:00:00.000Z\n\n## Findings\n' >"$file"
        fi
        printf '\n%s\n' "$passage" >>"$file"
    done <"$fixture/records.tsv"
    "$bin" --root "$root" doctor
    "$bin" --root "$root" sync >/dev/null
    "$bin" --root "$root" list --all --json | jq -e '.result | length == 11' >/dev/null
    while IFS="$(printf '\t')" read -r names expected; do
        for ref in $expected; do
            if [ "$ref" = - ]; then continue; fi
            test -n "$(sed -n "${ref#*:}p" "$records/${ref%:*}/RECORD.md")"
        done
        : >"$root/probe"
        git -C "$root" add probe
        printf '%s\n' "$names" >"$root/probe"
        for mode in line diff staged; do
            case "$mode" in
                line) set -- recall --line probe:1 ;;
                diff) set -- review --diff ;;
                staged) git -C "$root" add probe; set -- review --staged ;;
            esac
            "$bin" --root "$root" "$@" --limit 3 --max-bytes 8000 --json >"$root/result"
            jq -ce --arg names "$names" --arg mode "$mode" --arg expected "$expected" '
                select(.result.matches | type == "array") |
                { $mode, $names, expected: ($expected | split(" ") - ["-"]),
                  found: [.result.matches[] | "\(.record.id):\(.passages[0].line)"] }
            ' "$root/result"
        done
    done <"$tmp/cases" >"$root/scores"
done
cmp "$tmp/first/scores" "$tmp/second/scores"
printf '\nIdentifier reviews with three records and 8,000 bytes\n'
jq -rs '
    def ratio($n; $d): if $d == 0 then "-" else ($n * 1000 / $d | round / 10 | tostring) + "%" end;
    group_by(.mode)[] |
    .[0].mode as $mode |
    (.[] | [$mode, .names, (.found | join(" "))] | @tsv),
    (map(.found - .expected | length) | add) as $extra |
    (map(.expected - .found | length) | add) as $missed |
    (map(.found | length) | add) as $returned |
    ($returned - $extra) as $hits |
    map(select(.expected == [])) as $empty |
    "\($mode): \($hits) relevant, \($extra) unrelated, \($missed) missed, precision \(ratio($hits; $returned)), recall \(ratio($hits; $hits + $missed)), empty \($empty | map(select(.found == [])) | length)/\($empty | length)"
' "$tmp/first/scores"

#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export XDG_DATA_HOME="$tmp/data"
"$bin" init >/dev/null

problems() {
    code=0
    "$bin" doctor --json >issues || code=$?
    test "$code" = 2
}

old=$("$bin" remember "Keep backups for 14 days" -t decision)
"$bin" sync >/dev/null
other=$("$bin" remember "Discard backups after one week" -t decision)
test "$(grep -Ec 'DECISION-(KEY|SCOPE)' ".lorebin/records/$other/RECORD.md")" = 0
"$bin" query 'PRAGMA table_info(records)' --json | jq -e '
    .result.rows | length > 0 and all(.[1] != "decision_key" and .[1] != "decision_scope")
' >/dev/null
note=$("$bin" remember "Measure disk usage" -t finding)
"$bin" remember "Count snapshots" -t finding --supersedes "$note" >/dev/null
"$bin" remember "Count bytes" -t finding --supersedes "$note" >/dev/null
left=$("$bin" remember "Keep backups for 7 days" -t decision --supersedes "$old")
"$bin" doctor
right=$("$bin" remember "Keep backups for 30 days" -t decision --supersedes "$old")
problems
jq -e --arg left "$left" --arg right "$right" '
    .result | length == 1 and (.[0] | (.reason | contains("competing current decision")) and
    ((.target == $left and (.path | contains($right))) or (.target == $right and (.path | contains($left)))))
' issues >/dev/null
file=".lorebin/records/$right/RECORD.md"
cp "$file" approved
printf -- '- STATUS: Draft\n' >>"$file"
problems
jq -e '[.result[].reason] == ["unapproved record cannot supersede"]' issues >/dev/null
"$bin" sync >/dev/null
"$bin" show "$old" --json | jq -e --arg left "$left" '.result.superseded_by == [$left]' >/dev/null
"$bin" show "$left" --json | jq -e '.result.record | has("conflicts_with") | not' >/dev/null
cp approved "$file"
printf '\nThe backupRetention rule covers every snapshot.\n' >>"$file"
problems
jq -e '.result | length == 1 and (.[0].reason | contains("competing current decision"))' issues >/dev/null
"$bin" sync >/dev/null
next=$("$bin" remember "Keep backups for 10 days" -t decision --supersedes "$left")
problems
jq -e --arg next "$next" --arg right "$right" '
    .result | length == 1 and (.[0] | (.target == $next and (.path | contains($right))) or
        (.target == $right and (.path | contains($next))))
' issues >/dev/null
"$bin" show "$old" --json | jq -e --arg next "$next" --arg right "$right" '
    .result.superseded_by == ([$next,$right] | sort)' >/dev/null
"$bin" list -t decision --json | jq -e --arg next "$next" --arg right "$right" '
    .result | map(select(.conflicts_with)) | length == 2 and
    all((.id == $next and .conflicts_with == $right) or (.id == $right and .conflicts_with == $next))
' >/dev/null
"$bin" show "$right" --brief --json | jq -e --arg next "$next" '.result.record.conflicts_with == $next' >/dev/null
"$bin" search backupRetention --limit 1 --json | jq -e --arg next "$next" '.result.matches[0].record.conflicts_with == $next' >/dev/null
printf 'backupRetention();\n' >policy.zig
"$bin" recall --line policy.zig:1 -n 1 | grep -Eq "Conflicts with: +$next"
"$bin" recall --line policy.zig:1 --json | jq -e --arg next "$next" '.result.matches[0].record.conflicts_with == $next' >/dev/null
merged=$("$bin" remember "Keep backups for 21 days" -t decision --supersedes "$next" --supersedes "$right")
"$bin" doctor
"$bin" list -t decision --json | jq -e --arg merged "$merged" --arg other "$other" '
    .result | all(has("conflicts_with") | not) and (map(.id) | sort == ([$merged,$other] | sort))' >/dev/null
"$bin" show "$old" --json | jq -e --arg merged "$merged" '.result.superseded_by == [$merged]' >/dev/null
"$bin" recall --line policy.zig:1 --json | jq -e --arg merged "$merged" '
    .result.matches[0].record | .id == $merged and (has("conflicts_with") | not)
' >/dev/null

evidence=$("$bin" remember "Review the proposed policy" -t finding --source "$other")
file=".lorebin/records/$other/RECORD.md"
sed 's/^- TYPE: decision$/- TYPE: finding/' "$file" >reclassified
cp reclassified "$file"
"$bin" sync "$other" >/dev/null
"$bin" list -t finding --json | jq -e --arg id "$other" '.result | any(.id == $id and .type == "finding")' >/dev/null
"$bin" list -t decision --json | jq -e --arg id "$other" '.result | all(.id != $id)' >/dev/null
"$bin" show "$evidence" --json | jq -e --arg id "$other" '
    .result.links | any(.kind == "SOURCE" and .target == $id)
' >/dev/null
"$bin" doctor

first=$("$bin" remember 'First choice' -t decision --subject sender.limit --value 8 --file settings)
second=$("$bin" remember 'Same choice' -t decision --subject sender.limit --value 8)
"$bin" recall --brief --file settings --json | jq -e '.result.matches[0].record.conflicts_with == null' >/dev/null
third=$("$bin" remember 'Alternative' -t decision --subject sender.limit --value 4)
"$bin" recall --brief --file settings --limit 1 --json >indexed
jq -e --arg third "$third" '.result.matches[0].record.conflicts_with == $third' indexed >/dev/null
"$bin" search 'Same choice' --json | jq -e --arg second "$second" --arg third "$third" '.result.matches | any(.record.id == $second and .record.conflicts_with == $third)' >/dev/null
"$bin" show "$third" --json | jq -e --arg first "$first" --arg second "$second" '.result.record.conflicts_with | . == $first or . == $second' >/dev/null
mv .lorebin/cache old-index
: >.lorebin/cache
"$bin" recall --brief --file settings --limit 1 --json | cmp - indexed
mv .lorebin/cache blocked
printf -- '- STATUS: Draft\n' >>".lorebin/records/$third/RECORD.md"
"$bin" sync >/dev/null
"$bin" recall --brief --file settings --json | jq -e '.result.matches[0].record.conflicts_with == null' >/dev/null
"$bin" doctor

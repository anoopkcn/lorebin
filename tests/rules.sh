#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export XDG_DATA_HOME="$tmp/data"
"$bin" project --init >/dev/null

problems() {
    code=0
    "$bin" doctor --json >issues || code=$?
    test "$code" = 2
}

old=$("$bin" add "Keep backups for 14 days" --type rule)
other=$("$bin" add "Discard backups after one week" --type rule)
note=$("$bin" add "Measure disk usage" --type fact)
"$bin" add "Count snapshots" --type fact --supersedes "$note" >/dev/null
"$bin" add "Count bytes" --type fact --supersedes "$note" >/dev/null
left=$("$bin" add "Keep backups for 7 days" --type rule --supersedes "$old")
"$bin" doctor
right=$("$bin" add "Keep backups for 30 days" --type rule --supersedes "$old")
problems
jq -e --arg left "$left" --arg right "$right" '
    .result.findings | map(select(.level=="fix")) | length == 1 and (.[0] | (.reason | contains("competing current rule")) and
    ((.target == $left and (.path | contains($right))) or (.target == $right and (.path | contains($left)))))
' issues >/dev/null
file=".lorebin/records/$right/RECORD.md"
cp "$file" approved
printf -- '- STATUS: Draft\n' >>"$file"
problems
jq -e '[.result.findings[] | select(.level=="fix") | .reason] == ["unapproved record cannot supersede"]' issues >/dev/null
"$bin" sync >/dev/null
"$bin" show "$old" --json | jq -e --arg left "$left" '.result.superseded_by == [$left]' >/dev/null
"$bin" show "$left" --json | jq -e '.result.record | has("conflicts_with") | not' >/dev/null
cp approved "$file"
printf '\nThe backupRetention rule covers every snapshot.\n' >>"$file"
problems
jq -e '.result.findings | map(select(.level=="fix")) | length == 1 and (.[0].reason | contains("competing current rule"))' issues >/dev/null
"$bin" sync >/dev/null
next=$("$bin" add "Keep backups for 10 days" --type rule --supersedes "$left")
problems
jq -e --arg next "$next" --arg right "$right" '
    .result.findings | map(select(.level=="fix")) | length == 1 and (.[0] | (.target == $next and (.path | contains($right))) or
        (.target == $right and (.path | contains($next))))
' issues >/dev/null
"$bin" show "$old" --json | jq -e --arg next "$next" --arg right "$right" '
    .result.superseded_by == ([$next,$right] | sort)' >/dev/null
"$bin" list --records --type rule --json | jq -e --arg next "$next" --arg right "$right" '
    .result | map(select(.conflicts_with)) | length == 2 and
    all((.id == $next and .conflicts_with == $right) or (.id == $right and .conflicts_with == $next))
' >/dev/null
"$bin" show "$right" --brief --json | jq -e --arg next "$next" '.result.record.conflicts_with == $next' >/dev/null
"$bin" recall --broad backupRetention --limit 1 --json | jq -e --arg next "$next" '.result.matches[0].record.conflicts_with == $next' >/dev/null
printf 'backupRetention();\n' >policy.zig
"$bin" recall --line policy.zig:1 --limit 1 | grep -Eq "Conflicts with +$next"
"$bin" recall --line policy.zig:1 --json | jq -e --arg next "$next" '.result.matches[0].record.conflicts_with == $next' >/dev/null
merged=$("$bin" add "Keep backups for 21 days" --type rule --supersedes "$next" --supersedes "$right")
"$bin" doctor
"$bin" list --records --type rule --json | jq -e --arg merged "$merged" --arg other "$other" '
    .result | all(has("conflicts_with") | not) and (map(.id) | sort == ([$merged,$other] | sort))' >/dev/null
"$bin" show "$old" --json | jq -e --arg merged "$merged" '.result.superseded_by == [$merged]' >/dev/null
"$bin" recall --line policy.zig:1 --json | jq -e --arg merged "$merged" '
    .result.matches[0].record | .id == $merged and (has("conflicts_with") | not)
' >/dev/null

evidence=$("$bin" add "Review the suggested policy" --type fact --source "$other")
file=".lorebin/records/$other/RECORD.md"
sed 's/^- TYPE: rule$/- TYPE: fact/' "$file" >reclassified
cp reclassified "$file"
"$bin" sync "$other" >/dev/null
"$bin" list --records --type fact --json | jq -e --arg id "$other" '.result | any(.id == $id and .type == "fact")' >/dev/null
"$bin" list --records --type rule --json | jq -e --arg id "$other" '.result | all(.id != $id)' >/dev/null
"$bin" show "$evidence" --json | jq -e --arg id "$other" '
    .result.links | any(.kind == "SOURCE" and .target == $id)
' >/dev/null
"$bin" doctor

first=$("$bin" add 'First choice' --type rule --subject sender.limit --data '{"limit":8}' --file settings)
second=$("$bin" add 'Same choice' --type rule --subject sender.limit --data '{"limit":8}')
"$bin" recall --brief --file settings --json | jq -e '.result.matches[0].record.conflicts_with == null' >/dev/null
third=$("$bin" add 'Alternative' --type rule --subject sender.limit --data '{"limit":4}')
"$bin" recall --brief --file settings --limit 1 --json >indexed
jq -e --arg third "$third" '.result.matches[0].record.conflicts_with == $third' indexed >/dev/null
"$bin" recall --broad 'Same choice' --json | jq -e --arg second "$second" --arg third "$third" '.result.matches | any(.record.id == $second and .record.conflicts_with == $third)' >/dev/null
"$bin" show "$third" --json | jq -e --arg first "$first" --arg second "$second" '.result.record.conflicts_with | . == $first or . == $second' >/dev/null
mv "$XDG_DATA_HOME/lorebin/index.sqlite" old-index
mkdir "$XDG_DATA_HOME/lorebin/index.sqlite"
"$bin" recall --brief --file settings --limit 1 --json | cmp - indexed
mv "$XDG_DATA_HOME/lorebin/index.sqlite" blocked
printf -- '- STATUS: Draft\n' >>".lorebin/records/$third/RECORD.md"
"$bin" sync >/dev/null
"$bin" recall --brief --file settings --json | jq -e '.result.matches[0].record.conflicts_with == null' >/dev/null
"$bin" doctor

long=$("$bin" add "Rotate archive keys" --type rule --rationale "Leaks happen." --message "Rotate archive keys every week.

Skip the rotation during a release freeze.

## Recovery

Keep the previous key for one day.")
short=$("$bin" add "Sign archive bundles" --type rule --rationale "Trust." --message "Sign archive bundles with the team key.")
"$bin" show "$long" >whole
for text in 'Rotate archive keys every week.' 'Skip the rotation during a release freeze.' '  Keep the previous key for one day.' '  Leaks happen.'; do
    grep -Fxq "$text" whole
done
"$bin" show "$long" --brief | grep -Fq 'Skip the rotation during a release freeze. ...'
"$bin" show "$short" --brief | grep -Fxq 'Sign archive bundles with the team key.'
"$bin" recall --brief "rotate archive keys" --type rule --json | jq -e --arg long "$long" --arg short "$short" '
    .result.matches | map({(.record.id): .omitted_context}) | add | .[$long] == true and .[$short] == false' >/dev/null
"$bin" recall --brief "sign archive bundles" --type rule --limit 1 >only
grep -Fq "$short" only
test "$(grep -c 'More context' only)" = 0

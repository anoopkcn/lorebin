set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_DATA_HOME="$tmp/data" LC_ALL=C
mkdir "$HOME" "$tmp/project"
cd "$tmp/project"

reject() {
    code=0
    "$bin" "$@" >out 2>err || code=$?
    test "$code" = 2
    test ! -s out
}

mkdir "$tmp/grammar"
(
    cd "$tmp/grammar"
    "$bin" project --init >/dev/null
    for kind in task fact note; do
        "$bin" add "From $kind" --type "$kind" --slug "from-$kind" >/dev/null
        "$bin" add "To $kind" --type "$kind" --slug "to-$kind" >/dev/null
    done
    "$bin" add "Base" --type rule --slug to-rule --subject csv >/dev/null
    "$bin" add "Specific" --type rule --slug from-rule --subject csv --context ram=low >/dev/null
    "$bin" skill >guide
    grep -Fxq '| From / To | rule | task | fact | note |' guide
    while read -r from verbs; do
        set -- $verbs
        grep -Fxq "| $from | $1 | $2 | $3 | $4 |" guide
        for to in rule task fact note; do
            "$bin" link "from-$from" "to-$to" --json | jq -e --arg v "$1" '.result | .relation==$v and .changed' >/dev/null
            "$bin" show "from-$from" --relation "$1" --json | jq -e --arg slug "to-$to" '.result.matches | map(.record.slug)==[$slug]' >/dev/null
            "$bin" unlink "from-$from" "to-$to" --json | jq -e --arg v "$1" '.result | .relation==$v and .changed' >/dev/null
            shift
        done
        "$bin" show "from-$from" --full --json | jq -e '.result.links==[]' >/dev/null
    done <<'MATRIX'
rule extends mandates assumes governs
task implements requires tests produces
fact informs guides qualifies explains
note assesses prompts supports revisits
MATRIX
    "$bin" add "Unrelated" --type rule --slug other-rule --subject storage >/dev/null
    reject link from-rule overrides to-rule
    reject link from-note corroborates to-note
    reject link from-note qualifies to-fact
    reject link from-fact extends to-rule
    reject link from-task revisits to-note
    "$bin" link from-rule other-rule >/dev/null
    "$bin" link from-fact to-fact >/dev/null
    "$bin" link from-note to-note >/dev/null
    for link in other-rule/from-rule from-fact/to-fact from-note/to-note; do
        "$bin" show "${link%/*}" --impact --json | jq -e --arg slug "${link#*/}" '.result.matches | any(.record.slug==$slug and .depth==1)' >/dev/null
    done
    "$bin" doctor --advice --json | jq -e '.result | .issues==[] and all(.advice[]; .kind!="contradiction")' >/dev/null
    "$bin" doctor
)

"$bin" project --init >/dev/null
note=$("$bin" add 'Peak memory' --type note --slug peak)
fact=$("$bin" add 'Rows stay live' --type fact --slug retained)
task=$("$bin" add 'Trace allocations' --slug trace --link retained)
rule=$("$bin" add 'Limit batch size' --type rule --slug batches --subject csv --data '{"limit":1000}' --link retained)
"$bin" resolve csv --json >resolved
"$bin" recall csv --limit 2 --json | jq -e --arg r "$rule" --arg f "$fact" '.result.matches | map(.record.id)==[$r,$f]' >/dev/null
"$bin" show peak --full --json >before
"$bin" link peak trace --dry-run --json | jq -e --arg n "$note" --arg t "$task" '
    .result | .source==$n and .relation=="prompts" and .target==$t and .dry_run and (.changed|not)' >/dev/null
reject link peak
reject link peak trace --unknown
reject link peak trace --dry-run --dry-run
reject link peak typo trace
reject link peak origin trace
reject link peak produces trace
reject link peak produces trace --dry-run
reject link peak peak
reject link batches peak --revision x --revision y
reject unlink peak trace
reject show peak --infer-link trace
reject show retained --explain --reverse
reject add 'Old dependency flag' --depends-on trace
reject add 'Old rule flag' --type rule --assumes retained
reject edit batches --add-assumes retained
reject edit batches --remove-assumes retained
reject edit peak --add-supports retained
reject edit peak --remove-source trace
reject show peak --relation typo
grep -Fq "Unknown link verb 'typo'" err
reject add 'Bad dependency' --requires peak
grep -Fq "'requires' link expects task -> task" err
grep -q 'task -> note' err
reject link batches assumes peak
grep -Fq "'assumes' link expects rule -> fact" err
reject add 'Bad suggestion' --type rule --requires trace --inbox
reject link trace produces batches
reject link peak requires trace
reject link peak revisits peak
reject link peak contradicts peak
"$bin" show peak --full --json | cmp - before
"$bin" doctor --json | jq -e '.result == []' >/dev/null
"$bin" doctor --advice --json | jq -e '
    .result | .issues == [] and (.advice | map(.kind) | sort) == ["missing_evidence","missing_rationale","untested_fact"]' >/dev/null

rev=$(jq -r .result.record.revision before)
test "$("$bin" link peak trace --revision "$rev")" = "$note prompts $task"
"$bin" show peak --full --json >linked
"$bin" link "$note" "$task" --json | jq -e '.result.changed==false' >/dev/null
"$bin" unlink peak trace --dry-run | grep -Fq "$note prompts $task (would remove)"
code=0
"$bin" unlink peak trace --revision "$rev" >out 2>err || code=$?
test "$code" = 5
"$bin" show peak --full --json | cmp - linked
test "$("$bin" link peak contradicts trace --quiet)" = "$note"
reject unlink peak trace
grep -q 'VERB' err
"$bin" unlink peak contradicts trace >/dev/null
"$bin" show peak --relation prompts --json | jq -e '.result.matches | length==1' >/dev/null
"$bin" link peak retained >/dev/null
work=$("$bin" add 'Split the import' --link batches --slug split)
"$bin" show retained --impact --json >impact
jq -e --arg f "$fact" --arg r "$rule" --arg t "$task" --arg w "$work" '
    .result.matches | length == 4 and
    any(.record.id==$r and .depth==1 and .via=={source:$r,relation:"assumes",target:$f}) and
    any(.record.id==$t and .depth==1 and .via.relation=="tests") and
    any(.record.id==$w and .depth==2 and .via.relation=="implements")' impact >/dev/null
"$bin" show retained --relation assumes --json | jq -e --arg r "$rule" '.result.matches | map(.record.id)==[$r]' >/dev/null
"$bin" show retained --impact --relation assumes --json | jq -e '.result.matches | length==2' >/dev/null
"$bin" show batches --explain --json | jq -e --arg n "$note" '.result.matches | any(.record.id==$n and .depth==2 and .via.relation=="supports")' >/dev/null
"$bin" show trace --explain | grep -Fq "$note prompts $task"
"$bin" list --ready --json | jq -e --arg id "$task" '.result | any(.id==$id)' >/dev/null
reject edit split --add-dependency trace
reject edit split --add-requires trace
reject link split depends-on trace
"$bin" link split trace >/dev/null
reject edit split --remove-dependency trace
reject edit split --remove-requires trace
"$bin" show split --format markdown | grep -Fxq -- "- DEPENDS-ON: $task"
"$bin" list --blocked --json | jq -e --arg w "$work" '.result | any(.id==$w)' >/dev/null
next=$("$bin" add 'Ship' --requires split --slug ship)
reject link trace ship --dry-run
reject link trace ship
grep -q 'cycle' err
"$bin" unlink ship split >/dev/null
"$bin" link ship requires split >/dev/null
"$bin" show ship --relation requires --json | jq -e --arg w "$work" '.result.matches | map(.record.id)==[$w]' >/dev/null
"$bin" link ship trace --dry-run --json | jq -e '.result.relation=="requires"' >/dev/null
"$bin" show ship --explain --depth 1 | grep -Eq "^  Requires: +$work$"

claim=$("$bin" claim trace)
"$bin" finish "$claim" >/dev/null
"$bin" add 'Planning context' --type note --source trace >/dev/null
reported=$("$bin" add 'Trace allocations again' --link retained)
claim=$("$bin" claim "$reported")
"$bin" report "$claim" --check passed >/dev/null
"$bin" finish "$claim" >/dev/null
"$bin" doctor --advice --json | jq -e '.result.advice | map(.kind) | sort == ["missing_rationale","missing_result"]' >/dev/null
second=$("$bin" add 'Repeat measurement' --type note --slug repeat --link peak --link batches --data '{"compliance":"violation"}')
"$bin" link trace repeat >/dev/null
"$bin" link retained batches >/dev/null
"$bin" link retained split >/dev/null
"$bin" link retained peak >/dev/null
"$bin" link batches split >/dev/null
"$bin" link batches repeat >/dev/null
"$bin" edit batches --replace Rationale --message 'Bound memory' >/dev/null
"$bin" add 'Rows are released immediately' --type fact --contradicts retained --slug streams >/dev/null
"$bin" link peak contradicts trace >/dev/null
"$bin" doctor --advice --json | jq -e --arg r "$rule" --arg n "$second" '
    .result.issues == [] and (.result.advice | any(.kind=="contradiction") and
    any(.kind=="violation" and .id==$n and .target==$r) and all(.kind!="missing_result" and .kind!="missing_rationale"))' >/dev/null
"$bin" link streams supersedes retained >/dev/null
"$bin" doctor --advice --json | jq -e --arg r "$rule" --arg f "$fact" '
    .result.advice | any(.kind=="superseded_assumption" and .id==$r and .target==$f) and (map(select(.kind=="contradiction")) | length==1)' >/dev/null
"$bin" resolve csv --json | jq -e --slurpfile b resolved '.result | .status=="resolved" and .data==$b[0].result.data' >/dev/null

"$bin" add 'Limit small machines to 100 rows' --type rule --slug small --subject csv --context ram=low --data '{"limit":100}' >/dev/null
"$bin" link small batches --dry-run --json | jq -e '.result.relation=="extends"' >/dev/null
"$bin" resolve csv --context ram=low --json | jq -e '.result.status=="conflict"' >/dev/null
"$bin" link batches small >/dev/null
"$bin" resolve csv --context ram=low --json | jq -e '.result.status=="conflict"' >/dev/null
"$bin" unlink batches small >/dev/null
"$bin" link small batches >/dev/null
"$bin" resolve csv --context ram=low --json | jq -e '.result | .status=="resolved" and .data.limit==100' >/dev/null
"$bin" edit batches --context ram=low >/dev/null
"$bin" resolve csv --context ram=low --json | jq -e '.result.status=="conflict"' >/dev/null
"$bin" edit batches --remove-context ram >/dev/null
"$bin" resolve csv --context ram=low --json | jq -e '.result | .status=="resolved" and .data.limit==100' >/dev/null
"$bin" show batches --impact --relation extends --json | jq -e '.result.matches | length==2 and .[1].record.slug=="small"' >/dev/null

rev=$("$bin" show repeat --json | jq -r .result.record.revision)
citation=$("$bin" add 'Original measurement' --type fact --file src/csv.zig)
"$bin" link "$citation" based-on "repeat@$rev" >/dev/null
"$bin" recall --broad Original --local --json | jq -e --arg n "$second" '.result.matches | any(.record.id==$n)' >/dev/null
"$bin" show "$citation" --explain --depth 1 --json | jq -e '.result.matches | length==2' >/dev/null
"$bin" edit repeat --title 'Corrected measurement' >/dev/null
latest=$("$bin" show repeat --json | jq -r .result.record.revision)
"$bin" link "$citation" based-on "repeat@$latest" >/dev/null
reject unlink "$citation" repeat
"$bin" unlink "$citation" based-on "repeat@$latest" >/dev/null
"$bin" unlink "$citation" "repeat@$rev" --dry-run | grep -Fq "$second@$rev"
"$bin" show "$citation" --explain --json >pinned
"$bin" show "$citation" --explain | grep -Fq "$second@$rev"
"$bin" recall --broad Original --local --json >results
"$bin" recall --brief --file src/csv.zig --json >recalled
jq -e --arg id "$citation" '.result.matches | map(.record.id)==[$id]' recalled >/dev/null
jq -e --arg id "$citation" '.result.matches | map(.record.id)==[$id]' results >/dev/null
jq -e --arg rev "$rev" '.result.matches | length==1 and .[0].links[0].revision==$rev' pinned >/dev/null
"$bin" show repeat --impact --json >impact
jq -e --arg id "$citation" '.result.matches | all(.record.id!=$id)' impact >/dev/null
"$bin" show repeat --revision "$rev" --format markdown | grep -Fxq '# Repeat measurement'
mv .lorebin/cache "$tmp/old-cache"
: >.lorebin/cache
"$bin" show "$citation" --explain --json | cmp - pinned
"$bin" recall --brief --file src/csv.zig --json | cmp - recalled
"$bin" show repeat --impact --json | cmp - impact
mv .lorebin/cache "$tmp/blocked"
"$bin" sync >/dev/null
"$bin" recall --broad Original --local --json | cmp - results
"$bin" show repeat --impact --json | cmp - impact
"$bin" link "$citation" based-on repeat --json | jq -e '.result.changed' >/dev/null
reject unlink "$citation" based-on repeat
"$bin" unlink "$citation" based-on "repeat@$rev" >/dev/null
"$bin" show "$citation" --full --json | jq -e --arg id "$second" '.result.links | length==1 and .[0].target==$id and .[0].revision==null' >/dev/null

status_file=".lorebin/records/$note/RECORD.md"
cp "$status_file" original
printf -- '- STATUS: CLOSED\n' >>"$status_file"
if "$bin" doctor --json >issues; then exit 1; fi
jq -e --argjson line "$(wc -l <"$status_file")" '.result | length==1 and .[0].line==$line and (.[0].reason|contains("CLOSED"))' issues >/dev/null
mv original "$status_file"
file=".lorebin/records/$next/RECORD.md"
printf -- '- REQUIRES: %s\n' "$note" >>"$file"
printf -- '- ASSUMES: %s\n' "$fact" >>".lorebin/records/$work/RECORD.md"
if "$bin" doctor --advice --json >issues; then exit 1; fi
jq -e '.result.issues | length==2 and all(.line>1) and any(.reason|contains("assumes")) and any(.reason|contains("requires"))' issues >/dev/null
"$bin" unlink split assumes retained >/dev/null
"$bin" unlink ship requires peak >/dev/null
"$bin" doctor

mkdir "$tmp/sources"
cd "$tmp/sources"
"$bin" project --init >/dev/null
root=$("$bin" add 'Measured loss' --type note)
near=$("$bin" add 'Loss review' --type fact --source "$root")
far=$("$bin" add 'Unrelated follow-up' --type fact --source "$near")
rule=$("$bin" add 'Limit from the review' --type rule --link "$near")
found() {
    want=$1
    shift
    "$bin" show "$@" --json | jq -e --argjson want "$want" '.result.matches | map(.record.id) | sort == ($want | sort)' >/dev/null
}
ids() { printf '%s\n' "$@" | jq -R . | jq -sc .; }
found "$(ids "$root" "$near")" "$root" --impact
found "$(ids "$root" "$near" "$far")" "$root" --impact --relation source
found "$(ids "$far" "$near")" "$far" --explain
found "$(ids "$rule" "$near")" "$rule" --explain
claim=$("$bin" add 'Loss is confirmed' --type fact)
"$bin" link "$root" supports "$claim" >/dev/null
"$bin" link "$claim" qualifies "$near" >/dev/null
found "$(ids "$root" "$near" "$claim" "$rule")" "$root" --impact
"$bin" show "$root" --impact --json >traced
mv .lorebin/cache "$tmp/sources-index"
: >.lorebin/cache
"$bin" show "$root" --impact --json | cmp - traced

mkdir "$tmp/linked"
cd "$tmp/linked"
"$bin" project --init >/dev/null
note=$("$bin" add 'Canary lost 195 parcels' --type note --message 'The label printer skipped parcels heavier than nine kilos.')
fact=$("$bin" add 'Printer drops heavy parcels' --type fact --message 'The scale reports overflow above nine kilos.')
rule=$("$bin" add 'Weigh parcels by hand above nine kilos' --type rule --message 'Staff type the weight for every heavy parcel.')
task=$("$bin" add 'Buy a bigger scale')
origin=$("$bin" add 'Meeting minutes' --type note)
"$bin" link "$rule" "$fact" >/dev/null
"$bin" link "$note" "$fact" >/dev/null
"$bin" link "$fact" "$task" >/dev/null
"$bin" link "$rule" source "$origin" >/dev/null
question='Why do staff weigh heavy parcels by hand'
"$bin" recall "$question" --limit 1 --json >recalled
jq -e --arg r "$rule" --arg f "$fact" --arg n "$note" --arg t "$task" '
    .result | (.matches | map(.record.id)) == [$r] and (.linked | map(.record.id) | sort) == ([$f,$n,$t] | sort) and
    any(.linked[]; .record.id==$f and .via=={source:$r,relation:"assumes",target:$f})' recalled >/dev/null
"$bin" recall "$question" --limit 1 >output
grep -Fxq "  Via:              $rule assumes $fact" output
"$bin" recall "$question" --type rule --json | jq -e '.result | has("linked") | not' >/dev/null
"$bin" unlink "$rule" "$fact" >/dev/null
"$bin" recall "$question" --limit 1 --json | jq -e --arg r "$rule" '.result | (.matches | map(.record.id)) == [$r] and (has("linked") | not)' >/dev/null

mkdir "$tmp/weak"
cd "$tmp/weak"
"$bin" project --init >/dev/null
i=0
while [ $i -lt 40 ]; do
    i=$((i + 1))
    record=$(printf '%012d' $i)
    mkdir ".lorebin/records/$record"
    state=dry
    [ $i -gt 4 ] || state=damp
    printf '# Shelf report %d\n\n- TYPE: note\n- CREATED: 2026-01-01T00:00:00.000Z\n- UPDATED: 2026-01-01T00:00:00.000Z\n\nThe kitchen shelf was %s.\n' $i $state >".lorebin/records/$record/RECORD.md"
done
kept=$("$bin" add 'Collision recordings stay for 400 days' --type rule --message 'Lidar and camera data from any robot contact is archived.')
"$bin" sync >/dev/null
unrelated='Which plaster primer suits damp kitchen painting'
known='How many days do robot collision recordings stay archived'
"$bin" recall "$unrelated" --json | jq -e '.result | .weak and (.matches | length) > 0' >/dev/null
"$bin" recall "$unrelated" >output
grep -q '^Weak matches: ' output
"$bin" recall "$unrelated" --titles --json | jq -e '.result.weak' >/dev/null
"$bin" recall "$known" --json | jq -e --arg id "$kept" '.result | (.weak | not) and .matches[0].record.id==$id' >/dev/null
"$bin" recall "$known" >output
if grep -q 'Weak matches' output; then exit 1; fi
"$bin" recall "$unrelated" --type note --json | jq -e '.result.weak | not' >/dev/null
"$bin" recall 'kitchen' --json | jq -e '.result.weak | not' >/dev/null

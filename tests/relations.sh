set -eu
. "$(dirname "$0")/fixture.sh"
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

mkdir "$tmp/leads"
(
    cd "$tmp/leads"
    "$bin" project --init >/dev/null
    start=$("$bin" add 'Amber turbine inspection' --type fact)
    note=$("$bin" add 'Turbine incident' --type note --message 'Amber turbine valves stuck.')
    task=$("$bin" add 'Turbine repairs' --type task --message 'Order amber turbine valves.')
    old=$("$bin" add 'Amber turbine data' --type note)
    "$bin" add 'Correction' --type note --supersedes "$old" >/dev/null
    question='Which turbine valves failed?'
    reject show "$start" --leads "$question"
    reject show "$start" --trace --leads "$question"
    reject show "$start" --trace --follow reasons --leads "$question" --quiet
    reject show "$start" --trace --follow reasons --leads ' '
    reasons() {
        "$bin" show "$start" --trace --follow reasons --leads "$question" "$@"
    }
    "$bin" show "$start" --trace --follow reasons --json >plain
    reasons --json >expanded
    jq -e --slurpfile plain plain --arg seed "$start" --arg note "$note" '
        del(.result.leads)==$plain[0] and (.result.leads | length==1 and
        .[0].record.id==$note and .[0].seed==$seed and .[0].terms==["Amber","turbine"] and
        .[0].passage.text=="Amber turbine valves stuck." and (.[0]|has("via")|not))' expanded >/dev/null
    reasons >text
    grep -Fq "Words from $start (Amber, turbine)" text
    reasons --brief >brief
    grep -Fq 'Text lead' brief
    if grep -Fq 'Turbine incident' brief; then exit 1; fi
    reasons --brief --json | jq -e '.result.leads[0].passage==null' >/dev/null
    reasons --limit 1 --json | jq -e '.result | (.matches|length)==1 and .leads==[]' >/dev/null
    "$bin" show "$start" --trace --follow effects --leads "$question" --json | jq -e --arg task "$task" '
        .result.leads | map(.record.id)==[$task]' >/dev/null
    "$bin" show "$start" --trace --follow reasons --leads unrelated --json | jq -e '.result.leads==[]' >/dev/null
    mv .lorebin/cache "$tmp/leads-cache"
    reasons --read-only --json | cmp - expanded
    test ! -e .lorebin/cache
    "$bin" sync >/dev/null
    wrong=$("$bin" add 'Amber turbine delivery' --type note)
    "$bin" link "$start" source "$wrong" >/dev/null
    reasons --json | jq -e --arg wrong "$wrong" --arg note "$note" '
        .result | .matches[1].record.id==$wrong and (.leads | map(.record.id)==[$note])' >/dev/null
    "$bin" link "$note" "$start" >/dev/null
    reasons --limit 2 --json | jq -e --arg note "$note" '
        .result | .matches[1].record.id==$note and .leads==[]' >/dev/null
    reasons --json | jq -e --arg note "$note" '.result.leads | all(.record.id!=$note)' >/dev/null
)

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
    for from in rule task fact note; do
        for to in rule task fact note; do
            verb=$("$bin" link "from-$from" "to-$to" --dry-run --json | jq -er '.result.relation')
            "$bin" show "from-$from" --full --json | jq -e '.result.links==[]' >/dev/null
            "$bin" link "from-$from" "to-$to" --json | jq -e --arg v "$verb" '.result | .relation==$v and .changed' >/dev/null
            "$bin" show "from-$from" --relation "$verb" --json | jq -e --arg slug "to-$to" '.result.matches | map(.record.slug)==[$slug]' >/dev/null
            case "$verb" in
                requires|extends|assumes|implements|tests|revisits) forward=reasons; reverse=effects ;;
                supports|informs|produces|mandates|governs|guides|explains|assesses|prompts|qualifies) forward=effects; reverse=reasons ;;
                *) exit 1 ;;
            esac
            "$bin" show "from-$from" --trace --follow "$forward" --json | jq -e --arg slug "to-$to" '.result.matches[1].record.slug==$slug' >/dev/null
            "$bin" show "to-$to" --trace --follow "$reverse" --json | jq -e --arg slug "from-$from" '.result.matches[1].record.slug==$slug' >/dev/null
            "$bin" show "from-$from" --trace --follow "$reverse" --json | jq -e '.result.matches|length==1' >/dev/null
            "$bin" unlink "from-$from" "to-$to" --json | jq -e --arg v "$verb" '.result | .relation==$v and .changed' >/dev/null
        done
        "$bin" show "from-$from" --full --json | jq -e '.result.links==[]' >/dev/null
    done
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
        "$bin" show "${link%/*}" --trace --json | jq -e --arg slug "${link#*/}" '.result.matches | any(.record.slug==$slug and .depth==1)' >/dev/null
    done
    "$bin" doctor --json | jq -e '.result | .counts.fix == 0 and all(.findings[]; .kind!="contradiction")' >/dev/null
    reject link from-note to-note --contradicts
    reject link from-rule to-fact --contradicts
    reject link from-task to-task --supersedes
    reject link from-rule to-rule --supersedes
    reject link from-task to-fact --constraint
    reject link from-fact to-rule --constraint
    reject link from-fact to-fact --contradicts --constraint
    reject link from-rule to-fact --constraint --constraint
    reject add "Not a fact" --type note --contradicts to-fact
    reject add "Not a rule" --type task --constraint to-fact
    reject add "Old constraint flag" --type rule --constrained-by to-fact
    "$bin" link from-fact to-fact --contradicts --dry-run --json | jq -e '
        .result | .relation=="qualifies" and .properties=={contradicts:true} and .dry_run and (.changed|not)' >/dev/null
    "$bin" show from-fact --full --json | jq -e '.result.links[0].properties=={}' >/dev/null
    "$bin" link from-fact to-fact --contradicts >/dev/null
    "$bin" link from-fact to-fact --contradicts --json | jq -e '.result.already_linked' >/dev/null
    "$bin" link from-fact to-fact --json | jq -e '.result | .already_linked and .properties.contradicts' >/dev/null
    for id in from-fact to-fact; do
        "$bin" show "$id" --trace --json | jq -e '
            .result.matches | length==2 and .[1].via.relation=="qualifies" and .[1].via.properties.contradicts' >/dev/null
        for follow in reasons effects; do
            "$bin" show "$id" --trace --follow "$follow" --json | jq -e '.result.matches[1].via.properties.contradicts' >/dev/null
        done
    done
    "$bin" doctor --json | jq -e '[.result.findings[]|select(.kind=="contradiction")]|length==1' >/dev/null
    "$bin" link from-fact to-fact --supersedes >/dev/null
    "$bin" show from-fact --full --json | jq -e '
        .result.links | length==1 and .[0].kind=="QUALIFIES" and .[0].properties=={contradicts:true,supersedes:true}' >/dev/null
    "$bin" show to-fact --json | jq -e '.result.superseded_by|length==1' >/dev/null
    reject link to-fact from-fact --supersedes
    "$bin" unlink from-fact to-fact --supersedes >/dev/null
    "$bin" show to-fact --json | jq -e '.result.superseded_by==[]' >/dev/null
    "$bin" show from-fact --full --json | jq -e '.result.links[0].properties=={contradicts:true}' >/dev/null
    "$bin" unlink from-fact to-fact --contradicts >/dev/null
    reject unlink from-fact to-fact --contradicts
    "$bin" link from-note to-note --supersedes --json | jq -e '
        .result | .relation=="revisits" and .properties.supersedes' >/dev/null
    reject link to-note from-note --supersedes
    "$bin" link from-rule to-fact --constraint --json | jq -e '
        .result | .relation=="assumes" and .properties=={constraint:true}' >/dev/null
    "$bin" link from-task from-rule >/dev/null
    "$bin" link to-task from-task >/dev/null
    "$bin" link to-fact source to-note >/dev/null
    "$bin" show to-fact --trace --json >trace
    jq -e '.result.matches | length==5 and all(.depth<=2) and
        any(.record.slug=="from-fact" and .depth==1) and
        any(.record.slug=="from-rule" and .via.properties.constraint and .via.relation=="assumes") and
        any(.record.slug=="from-task" and .depth==2) and all(.record.slug!="to-note")' trace >/dev/null
    "$bin" show to-fact --trace >compact
    grep -Eq '\[rule\] +1 step +← assumes \(constraint\)$' compact
    grep -Eq '\[open task\] +2 steps +← implements$' compact
    grep -Fq 'Context: unknown' compact
    "$bin" show to-fact --trace --brief >brief
    grep -Eq '^[a-z0-9]+ +\[fact\] +Starting memory$' brief
    grep -Eq '(├|└)── [a-z0-9]+ +\[task\] +2 steps$' brief
    "$bin" show -b to-fact --trace | cmp - brief
    "$bin" show to-fact --trace --brief --json >brief-json
    jq -e --slurpfile full trace '
        .result.matches == ($full[0].result.matches | map({record,depth,via,applicability,superseded_by}))' brief-json >/dev/null
    "$bin" show --brief --trace to-fact --limit 2 --json | jq -e '.result.omitted==3 and (.result.matches|length)==2' >/dev/null
    reject show to-fact --trace --brief --brief
    reject show to-fact --trace --full
    jq -r '.result.matches[].record.id' trace >ids
    "$bin" show to-fact --trace --quiet | cmp - ids
    "$bin" show to-fact --trace --brief --quiet | cmp - ids
    "$bin" show to-fact --trace --depth 3 --json | jq -e '.result.matches|any(.record.slug=="to-task" and .depth==3)' >/dev/null
    "$bin" show to-fact --trace --relation assumes --json | jq -e '.result.matches|length==2' >/dev/null
    "$bin" show to-fact --trace --depth 0 --json | jq -e '.result.matches|length==1' >/dev/null
    "$bin" show to-fact --trace --limit 2 --json | jq -e '.result.omitted==3' >/dev/null
    mv .lorebin/cache "$tmp/grammar-cache"
    : >.lorebin/cache
    "$bin" show to-fact --trace --json | cmp - trace
    mv .lorebin/cache "$tmp/grammar-blocked"
    "$bin" sync >/dev/null
    "$bin" show to-fact --trace --json | cmp - trace
    rev=$("$bin" timeline to-fact --json | jq -r .result.statement)
    generation=$("$bin" timeline to-fact --json | jq -r .result.record_revision)
    code=0
    "$bin" link from-note "to-fact@$generation" >out 2>err || code=$?
    test "$code" = 5
    test ! -s out
    "$bin" link from-note supports "to-fact@$rev" --dry-run --json | jq -e --arg rev "$rev" '.result.properties.revision==$rev' >/dev/null
    "$bin" link from-note "to-fact@$rev" --json | jq -e --arg rev "$rev" '
        .result | .relation=="supports" and .properties.revision==$rev' >/dev/null
    "$bin" link from-note "to-fact@$rev" --json | jq -e '.result.already_linked' >/dev/null
    "$bin" show to-fact --trace --json | jq -e --arg rev "$rev" '.result.matches|any(.via.properties.revision==$rev)' >/dev/null
    "$bin" edit to-fact --add-tag reviewed >/dev/null
    "$bin" timeline to-fact --verify >/dev/null
    "$bin" show to-fact --trace --json | jq -e --arg rev "$rev" '.result.matches|any(.via.properties.revision==$rev)' >/dev/null
    "$bin" edit to-fact --title "Revised fact" >/dev/null
    "$bin" show to-fact --trace --json | jq -e '.result.matches|all(.record.slug!="from-note")' >/dev/null
    "$bin" unlink from-note "to-fact@$rev" >/dev/null
    old=$("$bin" add "Old" --type fact)
    new=$("$bin" add "New" --type fact)
    printf -- '- QUALIFIES: %s+supersedes\n' "$old" >>".lorebin/records/$new/RECORD.md"
    "$bin" sync "$new" >/dev/null
    "$bin" show "$old" --trace --json | jq -e '
        .result.matches[1].via | .relation=="qualifies" and .properties=={supersedes:true}' >/dev/null
    "$bin" show "$old" --trace | grep -Fxq "Superseded by: $new"
    "$bin" show "$old" --trace --follow effects --json | jq -e --arg id "$new" '.result.matches[1].record.id==$id' >/dev/null
    "$bin" show "$new" --trace --follow reasons --json | jq -e --arg id "$old" '.result.matches[1].record.id==$id' >/dev/null
    "$bin" show "$new" --trace --follow effects --json | jq -e '.result.matches|length==1' >/dev/null
    reject link "$old" "$new" --supersedes
    "$bin" link "$new" "$old" --contradicts >/dev/null
    "$bin" show "$new" --full --json | jq -e '
        .result.links | length==1 and .[0].kind=="QUALIFIES" and .[0].properties=={contradicts:true,supersedes:true}' >/dev/null
    "$bin" add "Newer" --type fact --link "$new" --supersedes "$new" --contradicts "$new" --slug newer >/dev/null
    "$bin" show newer --full --json | jq -e '
        .result.links | length==1 and .[0].properties=={contradicts:true,supersedes:true}' >/dev/null
    reject link "$old" newer --supersedes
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
reject show retained --impact
reject show retained --explain
reject show retained --trace --reverse
reject show retained --follow reasons
grep -Fq 'Use --follow with --trace.' err
reject show retained --relation assumes --follow effects
reject show retained --trace --follow
reject show retained --trace --follow both
grep -Fq 'Use --follow reasons or --follow effects' err
reject show retained --trace --follow reasons --follow effects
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
"$bin" doctor --json | jq -e '
    .result | .counts.fix == 0 and (.findings | map(.kind) | sort) == ["missing_evidence","missing_rationale","untested_fact"]' >/dev/null

rev=$(jq -r .result.record.revision before)
test "$("$bin" link peak trace --revision "$rev")" = "$note prompts $task"
"$bin" show peak --full --json >linked
"$bin" link "$note" "$task" --json | jq -e '.result.changed==false' >/dev/null
"$bin" unlink peak trace --dry-run | grep -Fq "$note prompts $task (would remove)"
code=0
"$bin" unlink peak trace --revision "$rev" >out 2>err || code=$?
test "$code" = 5
"$bin" show peak --full --json | cmp - linked
reject link peak contradicts trace
reject link peak trace --contradicts
for verb in contradicts supersedes constrained-by; do
    reject link retained "$verb" retained
    reject unlink peak "$verb" trace
    reject show retained --relation "$verb"
done
"$bin" link peak source trace >/dev/null
reject unlink peak trace
grep -q 'VERB' err
"$bin" unlink peak source trace >/dev/null
"$bin" show peak --relation prompts --json | jq -e '.result.matches | length==1' >/dev/null
"$bin" link peak retained >/dev/null
work=$("$bin" add 'Split the import' --link batches --slug split)
"$bin" show retained --trace --json >impact
jq -e --arg f "$fact" --arg r "$rule" --arg t "$task" --arg w "$work" '
    .result.matches | length == 5 and
    any(.record.slug=="peak" and .depth==1 and .via.relation=="supports") and
    any(.record.id==$r and .depth==1 and .via=={source:$r,relation:"assumes",target:$f}) and
    any(.record.id==$t and .depth==1 and .via.relation=="tests") and
    any(.record.id==$w and .depth==2 and .via.relation=="implements")' impact >/dev/null
"$bin" show retained --relation assumes --json | jq -e --arg r "$rule" '.result.matches | map(.record.id)==[$r]' >/dev/null
"$bin" show retained --trace --relation assumes --json | jq -e '.result.matches | length==2' >/dev/null
"$bin" show batches --trace --json | jq -e --arg n "$note" '.result.matches | any(.record.id==$n and .depth==2 and .via.relation=="supports")' >/dev/null
"$bin" show trace --trace | grep -Eq "$note +\[note\] +1 step +← prompts$"
"$bin" list --ready --json | jq -e --arg id "$task" '.result | any(.id==$id)' >/dev/null
reject edit split --add-dependency trace
reject edit split --add-requires trace
reject link split depends-on trace
"$bin" link split trace >/dev/null
reject edit split --remove-dependency trace
reject edit split --remove-requires trace
"$bin" show split --format markdown | grep -Fxq -- "- REQUIRES: $task"
"$bin" list --blocked --json | jq -e --arg w "$work" '.result | any(.id==$w)' >/dev/null
next=$("$bin" add 'Ship' --requires split --slug ship)
reject link trace ship --dry-run
reject link trace ship
grep -q 'cycle' err
"$bin" unlink ship split >/dev/null
"$bin" link ship requires split >/dev/null
"$bin" show ship --relation requires --json | jq -e --arg w "$work" '.result.matches | map(.record.id)==[$w]' >/dev/null
"$bin" link ship trace --dry-run --json | jq -e '.result.relation=="requires"' >/dev/null
"$bin" show ship --trace --depth 1 | grep -Eq "$work +\[open task\] +1 step +→ requires$"

claim=$("$bin" claim trace)
"$bin" finish "$claim" >/dev/null
"$bin" add 'Planning context' --type note --source trace >/dev/null
reported=$("$bin" add 'Trace allocations again' --link retained)
claim=$("$bin" claim "$reported")
"$bin" report "$claim" --check passed >/dev/null
"$bin" finish "$claim" >/dev/null
"$bin" doctor --json | jq -e '.result.findings | map(.kind) | sort == ["missing_rationale","missing_result"]' >/dev/null
second=$("$bin" add 'Repeat measurement' --type note --slug repeat --link peak --link batches --data '{"compliance":"violation"}')
"$bin" link trace repeat >/dev/null
"$bin" link retained batches >/dev/null
"$bin" link retained split >/dev/null
"$bin" link retained peak >/dev/null
"$bin" link batches split >/dev/null
"$bin" link batches repeat >/dev/null
"$bin" edit batches --replace Rationale --message 'Bound memory' >/dev/null
"$bin" add 'Rows are released immediately' --type fact --contradicts retained --slug streams >/dev/null
"$bin" doctor --json | jq -e --arg r "$rule" --arg n "$second" '
    .result.counts.fix == 0 and (.result.findings | any(.kind=="contradiction") and
    any(.kind=="violation" and .records[0]==$n and .target==$r) and all(.kind!="missing_result" and .kind!="missing_rationale"))' >/dev/null
"$bin" link streams retained --supersedes >/dev/null
"$bin" doctor --json | jq -e --arg r "$rule" --arg f "$fact" '
    .result.findings | any(.kind=="superseded_assumption" and .records[0]==$r and .target==$f) and all(.kind!="contradiction")' >/dev/null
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
"$bin" resolve csv --context ram=low --json | jq -e '.result.status=="review"' >/dev/null
"$bin" edit batches --remove-context ram >/dev/null
"$bin" resolve csv --context ram=low --json | jq -e '.result.status=="review"' >/dev/null
"$bin" edit small --title 'Approve the 100 row limit again' >/dev/null
"$bin" resolve csv --context ram=low --json | jq -e '.result | .status=="resolved" and .data.limit==100' >/dev/null
"$bin" show batches --trace --relation extends --json | jq -e '.result.matches | length==2 and .[1].record.slug=="small"' >/dev/null

rev=$("$bin" show repeat --json | jq -r .result.record.revision)
citation=$("$bin" add 'Original measurement' --type fact --file src/csv.zig)
"$bin" link "$citation" based-on "repeat@$rev" >/dev/null
"$bin" recall --broad Original --local --json | jq -e --arg n "$second" '.result.matches | any(.record.id==$n)' >/dev/null
"$bin" show "$citation" --trace --relation based-on --depth 1 --json | jq -e '.result.matches | length==2' >/dev/null
"$bin" show "$citation" --trace --follow reasons --depth 1 --json | jq -e --arg rev "$rev" '.result.matches[1].via.properties.revision==$rev' >/dev/null
"$bin" edit repeat --title 'Corrected measurement' >/dev/null
latest=$("$bin" show repeat --json | jq -r .result.record.revision)
"$bin" link "$citation" based-on "repeat@$latest" >/dev/null
reject unlink "$citation" repeat
"$bin" unlink "$citation" based-on "repeat@$latest" >/dev/null
"$bin" unlink "$citation" "repeat@$rev" --dry-run | grep -Fq "$second@$rev"
"$bin" show "$citation" --trace --relation based-on --json >pinned
"$bin" show "$citation" --trace --follow reasons --json | cmp - pinned
"$bin" show "$citation" --full | grep -Fq "$second@$rev"
"$bin" recall --broad Original --local --json >results
"$bin" recall --brief --file src/csv.zig --json >recalled
jq -e --arg id "$citation" '.result.matches | map(.record.id)==[$id]' recalled >/dev/null
jq -e --arg id "$citation" '.result.matches | map(.record.id)==[$id]' results >/dev/null
jq -e --arg rev "$rev" '.result.matches | length==1 and .[0].links[0].revision==$rev' pinned >/dev/null
"$bin" show repeat --trace --relation based-on --json >impact
jq -e --arg id "$citation" '.result.matches | all(.record.id!=$id)' impact >/dev/null
"$bin" show repeat --revision "$rev" --format markdown | grep -Fxq '# Repeat measurement'
mv .lorebin/cache "$tmp/old-cache"
: >.lorebin/cache
"$bin" show "$citation" --trace --relation based-on --json | cmp - pinned
"$bin" show "$citation" --trace --follow reasons --json | cmp - pinned
"$bin" recall --brief --file src/csv.zig --json | cmp - recalled
"$bin" show repeat --trace --relation based-on --json | cmp - impact
mv .lorebin/cache "$tmp/blocked"
"$bin" sync >/dev/null
"$bin" recall --broad Original --local --json | cmp - results
"$bin" show repeat --trace --relation based-on --json | cmp - impact
"$bin" link "$citation" based-on repeat --json | jq -e '.result.changed' >/dev/null
reject unlink "$citation" based-on repeat
"$bin" unlink "$citation" based-on "repeat@$rev" >/dev/null
"$bin" show "$citation" --full --json | jq -e --arg id "$second" '.result.links | length==1 and .[0].target==$id and .[0].revision==null' >/dev/null

status_file=".lorebin/records/$note/RECORD.md"
cp "$status_file" original
printf -- '- STATUS: CLOSED\n' >>"$status_file"
if "$bin" doctor --json >issues; then exit 1; fi
jq -e --argjson line "$(wc -l <"$status_file")" '.result.findings | map(select(.level=="fix")) | length==1 and .[0].line==$line and (.[0].reason|contains("CLOSED"))' issues >/dev/null
mv original "$status_file"
file=".lorebin/records/$next/RECORD.md"
printf -- '- REQUIRES: %s\n' "$note" >>"$file"
printf -- '- ASSUMES: %s\n' "$fact" >>".lorebin/records/$work/RECORD.md"
if "$bin" doctor --json >issues; then exit 1; fi
jq -e '.result.findings | map(select(.level=="fix")) | length==2 and all(.line>1) and any(.reason|contains("assumes")) and any(.reason|contains("requires"))' issues >/dev/null
"$bin" unlink split assumes retained >/dev/null
"$bin" unlink ship requires peak >/dev/null
"$bin" doctor

mkdir "$tmp/invalid-replacements"
(
    cd "$tmp/invalid-replacements"
    "$bin" project --init >/dev/null
    old=$("$bin" add 'First result' --type fact --subject csv --context ram=low)
    other=$("$bin" add 'Other conditions' --type fact --subject csv --context ram=high)
    wrong=$("$bin" add 'Wrong verb' --type fact --subject csv --context ram=low)
    sample=$("$bin" add 'First sample' --subject csv --producer reader --run r1 --event end --metric rows=1)
    latest=$("$bin" add 'Corrected sample' --subject csv --producer reader --run r1 --event end --metric rows=2 --supersedes "$sample")
    unrelated=$("$bin" add 'Different subject' --type note --subject storage)
    printf -- '- REVISITS: %s+supersedes\n' "$latest" >>".lorebin/records/$unrelated/RECORD.md"
    printf -- '- QUALIFIES: %s+supersedes\n' "$old" >>".lorebin/records/$other/RECORD.md"
    printf -- '- EXTENDS: %s+supersedes\n' "$old" >>".lorebin/records/$wrong/RECORD.md"
    "$bin" sync >/dev/null
    reject edit "$other" --title Changed
    if "$bin" doctor --json >issues; then exit 1; fi
    jq -e '.result.findings | map(select(.level=="fix")) | length==3 and any(.reason|contains("subject and conditions")) and any(.reason|contains("rule -> rule"))' issues >/dev/null
    check_replacements() {
        "$bin" show "$old" --json | jq -e '.result.superseded_by==[]' >/dev/null
        "$bin" recall --subject csv --producer reader --run r1 --event end --metric rows --json |
            jq -e --arg id "$latest" '.result | .value==2 and [.sources[].id]==[$id]' >/dev/null
    }
    check_replacements
    mv .lorebin/cache "$tmp/invalid-replacements-index"
    : >.lorebin/cache
    check_replacements
)

mkdir "$tmp/tree"
(
    cd "$tmp/tree"
    "$bin" project --init >/dev/null
    root=$("$bin" add 'Limit batches' --type rule)
    budget=$("$bin" add 'Memory budget' --type fact)
    trial=$("$bin" add 'Batch trial' --type note)
    split=$("$bin" add 'Split the input')
    result=$("$bin" add 'Peak memory' --type note)
    "$bin" link "$root" "$budget" >/dev/null
    "$bin" link "$root" "$trial" >/dev/null
    "$bin" link "$budget" "$split" >/dev/null
    "$bin" link "$trial" "$split" >/dev/null
    "$bin" link "$split" "$result" >/dev/null
    cat >expected <<TREE
$root          [rule]     Starting memory
│
├── $budget      [fact]     1 step
│   └── $split  [task]     2 steps
│
└── $trial      [note]     1 step
TREE
    "$bin" show "$root" --trace --brief | cmp - expected
    "$bin" show "$root" --trace >details
    grep -Eq "^├── $budget +\[fact\] +1 step +→ assumes$" details
    grep -Fxq '│   Memory budget' details
    grep -Eq "^│   └── $split +\[open task\] +2 steps +→ guides$" details
    grep -Fxq '│       Split the input' details
    test "$(grep -Fc "$split" details)" = 1
    "$bin" show "$root" -b --trace --depth 3 | grep -Eq "^│       └── $result  \[note\]     3 steps$"
    "$bin" show "$root" -b --trace --depth 0 | grep -Fxq "$root  [rule]     Starting memory"
    "$bin" show "$root" --trace --brief --limit 2 >limited
    grep -Fxq "└── $budget  [fact]     1 step" limited
    grep -Fxq '2 records omitted.' limited
    "$bin" show "$split" --trace --brief --relation guides | grep -Fxq "└── $budget  [fact]     1 step"
    mv .lorebin/cache "$tmp/tree-index"
    : >.lorebin/cache
    "$bin" show "$root" --trace --brief | cmp - expected
    "$bin" show "$root" --trace | cmp - details
)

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
found "$(ids "$root")" "$root" --trace
found "$(ids "$root" "$near")" "$root" --trace --relation source --depth 1
found "$(ids "$root" "$near" "$far")" "$root" --trace --relation source
found "$(ids "$root" "$near")" "$root" --trace --follow effects --depth 5
found "$(ids "$far" "$near")" "$far" --trace --follow reasons --depth 5
found "$(ids "$rule" "$near" "$root")" "$rule" --trace --follow reasons
found "$(ids "$rule" "$near")" "$rule" --trace --follow reasons --relation assumes
found "$(ids "$rule" "$near")" "$rule" --trace --follow reasons --depth 1
found "$(ids "$root")" "$root" --trace --follow effects --depth 0
found "$(ids "$root")" "$root" --trace --follow effects --relation supports
"$bin" show "$root" --trace --follow effects --json | jq -e --arg r "$root" --arg n "$near" '
    .result.matches[1].via=={source:$n,relation:"source",target:$r}' >/dev/null
found "$(ids "$root" "$near" "$far")" "$root" --trace --follow effects --relation source
found "$(ids "$root")" "$root" --trace --follow reasons --relation source
found "$(ids "$far")" "$far" --trace
found "$(ids "$far" "$near" "$root")" "$far" --trace --relation source
found "$(ids "$rule" "$near")" "$rule" --trace
claim=$("$bin" add 'Loss is confirmed' --type fact)
"$bin" link "$root" supports "$claim" >/dev/null
"$bin" link "$claim" qualifies "$near" >/dev/null
found "$(ids "$root" "$claim")" "$root" --trace --follow effects --depth 1
found "$(ids "$near" "$claim")" "$near" --trace --follow reasons --depth 1
found "$(ids "$near" "$rule")" "$near" --trace --follow effects
found "$(ids "$root" "$near" "$claim")" "$root" --trace
found "$(ids "$root" "$near" "$claim" "$rule")" "$root" --trace --depth 3
"$bin" show "$root" --trace --depth 3 --json >traced
mv .lorebin/cache "$tmp/sources-index"
: >.lorebin/cache
"$bin" show "$root" --trace --depth 3 --json | cmp - traced

mkdir "$tmp/assessments"
cd "$tmp/assessments"
"$bin" project --init >/dev/null
limit=$("$bin" add 'Printer loses labels' --type fact)
rule=$("$bin" add 'Print five labels per batch' --type rule --link "$limit")
sample=$("$bin" add 'Five labels printed correctly' --type note --link "$rule")
later=$("$bin" add 'Test another printer' --type note --link "$sample")
found "$(ids "$rule" "$sample" "$limit")" "$rule" --trace --follow reasons
found "$(ids "$sample" "$rule" "$later")" "$sample" --trace --follow effects
found "$(ids "$rule")" "$rule" --trace --follow effects --relation assesses
found "$(ids "$rule")" "$rule" --trace --follow effects --depth 0
found "$(ids "$rule" "$sample")" "$rule" --trace --follow effects --depth 4
"$bin" show "$limit" --trace --follow effects --depth 4 --json >observed
jq -e --arg rule "$rule" --arg note "$sample" '
    .result.matches | length==3 and .[2].depth==2 and .[2].record.id==$note and
    .[2].via=={source:$note,relation:"assesses",target:$rule}' observed >/dev/null
mv .lorebin/cache "$tmp/assessments-index"
: >.lorebin/cache
"$bin" show "$limit" --trace --follow effects --depth 4 --json | cmp - observed
mv .lorebin/cache "$tmp/assessments-blocked"
summary=$("$bin" add 'Printer review' --type note --source "$rule")
found "$(ids "$rule" "$sample" "$summary")" "$rule" --trace --follow effects
task=$("$bin" add 'Split the print job' --type task --link "$rule")
found "$(ids "$rule" "$task")" "$rule" --trace --follow effects

mkdir "$tmp/branches"
cd "$tmp/branches"
"$bin" project --init >/dev/null
base=$("$bin" add 'Older log' --type note)
log=$("$bin" add 'System log' --type note --based-on "$base")
rev=$("$bin" show "$log" --json | jq -r .result.record.revision)
sample=$("$bin" add 'Measured sample' --type note)
summary=$("$bin" add 'Summary' --type note --source "$log@$rev" --source "$sample")
run=$("$bin" add 'Repeat run' --type note --based-on "$sample")
report=$("$bin" add 'Report' --type note --based-on "$run")
root=$("$bin" add 'Conclusion' --type fact --based-on "$summary" --based-on "$report")
"$bin" show "$root" --trace --follow reasons --depth 4 --json >branches
jq -e --arg s "$sample" --arg r "$run" --arg l "$log" --arg rev "$rev" '
    .result.matches | length==6 and map(.depth)==[0,1,1,2,3,2] and
    .[4].record.id==$s and .[4].via=={source:$r,relation:"based-on",target:$s} and
    .[5].record.id==$l and .[5].via.relation=="source" and .[5].via.properties.revision==$rev' branches >/dev/null
"$bin" show "$root" --trace --follow reasons --depth 4 --brief --limit 5 --json | jq -e --arg s "$sample" '
    .result | .omitted==1 and .matches[4].record.id==$s' >/dev/null
"$bin" show "$root" --trace --follow reasons --depth 4 >tree
grep -Fq '→ source' tree
grep -Fq 'Measured sample' tree
mv .lorebin/cache "$tmp/branches-index"
: >.lorebin/cache
"$bin" show "$root" --trace --follow reasons --depth 4 --json | cmp - branches
mv .lorebin/cache "$tmp/branches-blocked"
"$bin" edit "$log" --title 'Corrected log' >/dev/null
found "$(ids "$summary" "$sample")" "$summary" --trace --follow reasons
mv .lorebin/cache "$tmp/updated-index"
: >.lorebin/cache
found "$(ids "$summary" "$sample")" "$summary" --trace --follow reasons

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

log=$("$bin" add 'Printer log' --type note)
"$bin" link "$note" based-on "$log" >/dev/null
"$bin" link "$log" derived-from "$origin" >/dev/null
found "$(ids "$rule" "$fact" "$note")" "$rule" --trace --follow reasons
found "$(ids "$rule")" "$rule" --trace --follow effects
found "$(ids "$fact" "$rule" "$task")" "$fact" --trace --follow effects
found "$(ids "$fact" "$note")" "$fact" --trace --follow reasons --depth 1
found "$(ids "$fact")" "$fact" --trace --follow reasons --relation assumes
found "$(ids "$fact" "$rule")" "$fact" --trace --follow effects --relation assumes
found "$(ids "$origin" "$log" "$note")" "$origin" --trace --follow effects
found "$(ids "$note")" "$note" --trace --follow effects --depth 0
"$bin" show "$rule" --trace --follow reasons --depth 4 --json >reasons
jq -e --arg rule "$rule" --arg fact "$fact" --arg note "$note" --arg log "$log" --arg origin "$origin" '
    .result.matches | map(.record.id)==[$rule,$fact,$note,$log,$origin] and map(.depth)==[0,1,2,3,4] and
    .[1].via=={source:$rule,relation:"assumes",target:$fact} and
    .[2].via=={source:$note,relation:"supports",target:$fact} and
    .[3].via.relation=="based-on" and .[4].via.relation=="derived-from"' reasons >/dev/null
"$bin" show "$fact" --trace --follow effects --brief --limit 2 --json >effects
jq -e '.result | .omitted==1 and (.matches|length)==2' effects >/dev/null
mv .lorebin/cache "$tmp/linked-index"
: >.lorebin/cache
"$bin" show "$rule" --trace --follow reasons --depth 4 --json | cmp - reasons
"$bin" show "$fact" --trace --follow effects --brief --limit 2 --json | cmp - effects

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
    printf '# Shelf report %d\n\n- TYPE: note\n- CREATED: 2026-01-01T00:00:00.000Z\n- UPDATED: 2026-01-01T00:00:00.000Z\n\nThe kitchen shelf was %s.\n' $i $state | write_fixture ".lorebin/records/$record/RECORD.md"
done
kept=$("$bin" add 'Collision recordings stay for 400 days' --type rule --message 'Lidar and camera data from any robot contact is archived.')
"$bin" sync >/dev/null
unrelated='Which plaster primer suits damp kitchen painting'
known='How many days do robot collision recordings stay archived'
"$bin" recall "$unrelated" --json | jq -e '.result | .weak and (.matches | length) > 0' >/dev/null
"$bin" recall "$unrelated" --expand --json | jq -e '.result | .weak and (has("leads")|not)' >/dev/null
"$bin" recall "$unrelated" >output
grep -q '^Weak matches: ' output
"$bin" recall "$unrelated" --titles --json | jq -e '.result.weak' >/dev/null
"$bin" recall "$known" --json | jq -e --arg id "$kept" '.result | (.weak | not) and .matches[0].record.id==$id' >/dev/null
"$bin" recall "$unrelated" --type note --json | jq -e '.result.weak | not' >/dev/null

hinge=$("$bin" add 'Kitchen shelf hinge repair' --type note --message 'Keep spare parts in parts.md.')
varnish=$("$bin" add 'Kitchen shelf varnish drying time' --type note --message 'Allow three days.')
scattered='kitchen shelf hinge varnish warranty'
"$bin" recall "$scattered" --expand --limit 3 --json | jq -e --arg hinge "$hinge" --arg varnish "$varnish" '
    .result | .weak and (has("leads") | not) and (.matches | map(.record.id) | contains([$hinge, $varnish]))' >/dev/null
"$bin" recall "$scattered" --titles --json | jq -e '.result.weak' >/dev/null
"$bin" recall "$scattered" --type note --json | jq -e '.result.weak | not' >/dev/null
"$bin" recall 'kitchen shelf hinge hinges varnish warranty' --json | jq -e '.result.weak' >/dev/null
"$bin" recall 'kitchen shelf hinges repair warranty' --json | jq -e --arg hinge "$hinge" '
    .result | (.weak | not) and .matches[0].record.id==$hinge' >/dev/null
"$bin" recall 'kitchen shelf parts.md varnish warranty' --json | jq -e '.result.weak | not' >/dev/null
"$bin" recall 'kitchen shelf hinge varnish robot warranty' --json | jq -e '.result.weak | not' >/dev/null
"$bin" recall 'kitchen shelf hinges varnish' --json | jq -e '.result.weak | not' >/dev/null

shift=$("$bin" add 'Workshop tasks' --type note --message 'To send a message when the shift changes, contact the duty manager.' --file ops.md)
channel='How do I send a Slack message when the shift changes'
"$bin" recall "$channel" --json | jq -e --arg id "$shift" '
    .result | .weak and .unmatched==["Slack"] and .matches[0].record.id==$id' >/dev/null
"$bin" recall "$channel" --titles --json | jq -e '.result | .weak and .unmatched==["Slack"]' >/dev/null
"$bin" recall "$channel" --titles >titles 2>notice
grep -q '^Unmatched words: Slack$' notice
"$bin" recall "$channel" --brief >output
grep -q '^Unmatched words: Slack$' output
"$bin" recall "$channel" --type note --json | jq -e '.result | (.weak | not) and (has("unmatched") | not)' >/dev/null
"$bin" recall 'How do I send a message when the shift changes' --json | jq -e '.result | (.weak | not) and (has("unmatched") | not)' >/dev/null
"$bin" recall "$channel in ops.md" --json | jq -e '.result | (.weak | not) and .unmatched==["Slack"]' >/dev/null

service=$("$bin" add 'Service schedule' --type note --message 'Inspect the kitchen shelf. Replace the brackets on the door.')
"$bin" add 'Waterproof paint' --type note --message 'The kitchen shelf needs a new weather seal for each hinge.' >/dev/null
"$bin" recall 'kitchen shelf inspect damaged brackets' --expand --json | jq -e --arg id "$service" '
    .result | .weak and .unmatched==["damaged"] and .matches[0].record.id==$id and (.leads | length)>0' >/dev/null
"$bin" recall 'kitchen shelf weather seal insurance' --json | jq -e '.result | (.weak | not) and .unmatched==["insurance"]' >/dev/null
"$bin" recall 'kitchen shelf hinge repair accidental damage' --json | jq -e '
    .result | (.weak | not) and .unmatched==["accidental","damage"]' >/dev/null
"$bin" recall 'kitchen shelf hinge repair warranty warranties' --json | jq -e '
    .result | (.weak | not) and .unmatched==["warranty"]' >/dev/null
"$bin" recall 'kitchen shelf hinge repair double-sided' --json | jq -e '.result.unmatched==["double-sided"]' >/dev/null

exporter=$("$bin" add 'Inventory export' --type note --message 'Use --inventory for a shelf inventory export. The output is in JSON by default. HTML files are input only.')
"$bin" recall 'Can I export the shelf inventory using JSON output?' --json | jq -e --arg id "$exporter" '
    .result | (.weak | not) and .matches[0].record.id==$id' >/dev/null
"$bin" recall 'Can I export the shelf inventory using HTML output?' --json | jq -e --arg id "$exporter" '
    .result | .weak and .matches[0].record.id==$id' >/dev/null
"$bin" recall 'How do I conveniently export shelf inventory with --inventory?' --json | jq -e --arg id "$exporter" '
    .result | (.weak | not) and .unmatched==["conveniently"] and .matches[0].record.id==$id' >/dev/null
"$bin" recall 'How do I export shelf inventory with --inventory and --email?' --expand --json | jq -e --arg id "$exporter" '
    .result | .weak and .unmatched==["--email"] and .matches[0].record.id==$id' >/dev/null
"$bin" recall 'Can I export the shelf inventory with --inventory using HTML output?' --json | jq -e --arg id "$exporter" '
    .result | .weak and .matches[0].record.id==$id' >/dev/null
"$bin" recall 'Can I export the shelf inventory using JSON only?' --json | jq -e --arg id "$exporter" '
    .result | (.weak | not) and .matches[0].record.id==$id' >/dev/null

catalog=$("$bin" add 'Catalog snapshot' --type fact --message '## Export options

Use the nightly export command to save the catalog snapshot as JSON
Lines.')
question='Can I export the catalog snapshot as JSON Lines?'
for mode in '' --expand; do
    "$bin" recall --local $mode "$question" --json | jq -e --arg id "$catalog" '
        .result | (.weak | not) and (.unmatched | length)==0 and .matches[0].record.id==$id' >/dev/null
    "$bin" recall --local $mode "$question" >output
    if grep -q '^Weak matches: ' output; then exit 1; fi
done
for examples in 'JSON.\nLines are numbered.' 'JSON\n\nLines are numbered.' '- JSON\n- Lines are numbered' '1) JSON\n2) Lines are numbered'; do
    "$bin" edit "$catalog" --replace 'Export options' --message "$(printf '%b' "$examples")" >/dev/null
    "$bin" recall --local "$question" --json | jq -e --arg id "$catalog" '
        .result | .weak and (.unmatched | length)==0 and .matches[0].record.id==$id' >/dev/null
done

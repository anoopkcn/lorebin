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
    reject tree "$start" --leads "$question"
    reject tree "$start" --follow reasons --leads "$question" --quiet
    reject tree "$start" --follow reasons --leads ' '
    reasons() {
        "$bin" tree "$start" --follow reasons --leads "$question" "$@"
    }
    "$bin" tree "$start" --follow reasons --json >plain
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
    "$bin" tree "$start" --follow effects --leads "$question" --json | jq -e --arg task "$task" '
        .result.leads | map(.record.id)==[$task]' >/dev/null
    "$bin" tree "$start" --follow reasons --leads unrelated --json | jq -e '.result.leads==[]' >/dev/null
    mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/leads-cache"
    reasons --read-only --json | cmp - expanded
    test ! -e .lorebin/cache
    "$bin" sync >/dev/null
    wrong=$("$bin" add 'Amber turbine delivery' --type note)
    "$bin" edit "$start" --source "$wrong" >/dev/null
    reasons --json | jq -e --arg wrong "$wrong" --arg note "$note" '
        .result | .matches[1].record.id==$wrong and (.leads | map(.record.id)==[$note])' >/dev/null
    "$bin" edit "$note" --link "$start" >/dev/null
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
            verb=$("$bin" edit "from-$from" --link "to-$to" --dry-run --json | jq -er '.links[0].relation')
            "$bin" show "from-$from" --full --json | jq -e '.result.links==[]' >/dev/null
            target=$("$bin" edit "from-$from" --link "to-$to" --json | jq -er --arg v "$verb" '.links[0] | select(.relation==$v and .changed) | .target')
            "$bin" tree "from-$from" --depth 1 --relation "$verb" --json | jq -e --arg slug "to-$to" '.result.matches[1:] | map(.record.slug)==[$slug]' >/dev/null
            case "$verb" in
                requires|extends|assumes|implements|tests|revisits) forward=reasons; reverse=effects ;;
                supports|informs|produces|mandates|governs|guides|explains|assesses|prompts|qualifies) forward=effects; reverse=reasons ;;
                *) exit 1 ;;
            esac
            "$bin" context "from-$from" --json | jq -e --arg target "$target" --arg direction "$forward" --arg verb "$verb" '
                .result | (if $direction=="reasons" then [.needs,.effects] else [.effects,.needs] end) |
                .[0][0].id==$target and .[0][0].via.relation==$verb and .[1]==[]' >/dev/null
            "$bin" tree "to-$to" --follow "$reverse" --json | jq -e --arg slug "from-$from" '.result.matches[1].record.slug==$slug' >/dev/null
            "$bin" edit "from-$from" --unlink "to-$to" --json | jq -e --arg v "$verb" '.links[0] | .relation==$v and .changed' >/dev/null
        done
        "$bin" show "from-$from" --full --json | jq -e '.result.links==[]' >/dev/null
    done
    "$bin" add "Unrelated" --type rule --slug other-rule --subject storage >/dev/null
    reject edit from-rule --overrides to-rule
    reject edit from-note --corroborates to-note
    reject edit from-note --extends to-fact
    reject edit from-fact --extends to-rule
    reject edit from-task --requires to-note
    "$bin" edit from-rule --link other-rule >/dev/null
    "$bin" edit from-fact --link to-fact >/dev/null
    "$bin" edit from-note --link to-note >/dev/null
    for link in other-rule/from-rule from-fact/to-fact from-note/to-note; do
        "$bin" tree "${link%/*}" --json | jq -e --arg slug "${link#*/}" '.result.matches | any(.record.slug==$slug and .depth==1)' >/dev/null
    done
    "$bin" doctor --json | jq -e '.result | .counts.fix == 0 and all(.findings[]; .kind!="contradiction")' >/dev/null
    reject edit from-note --contradicts to-note
    reject edit from-rule --contradicts to-fact
    reject edit from-task --supersedes to-task
    reject edit from-rule --supersedes to-rule
    reject edit from-task --constraint to-fact
    reject edit from-fact --constraint to-rule
    reject edit from-fact --contradicts to-fact --constraint to-fact
    reject add "Not a fact" --type note --contradicts to-fact
    reject add "Not a rule" --type task --constraint to-fact
    reject add "Old constraint flag" --type rule --constrained-by to-fact
    "$bin" edit from-fact --contradicts to-fact --dry-run --json | jq -e '
        .dry_run and .changed and .links==[{operation:"link",relation:"qualifies",target:.links[0].target,properties:{contradicts:true},changed:true}]' >/dev/null
    "$bin" show from-fact --full --json | jq -e '.result.links[0].properties=={}' >/dev/null
    "$bin" edit from-fact --contradicts to-fact >/dev/null
    "$bin" edit from-fact --contradicts to-fact --json | jq -e '.changed==false and .links[0].changed==false' >/dev/null
    "$bin" edit from-fact --link to-fact --json | jq -e '.links[0] | .changed==false and .properties.contradicts' >/dev/null
    for id in from-fact to-fact; do
        "$bin" tree "$id" --json | jq -e '
            .result.matches | length==2 and .[1].via.relation=="qualifies" and .[1].via.properties.contradicts' >/dev/null
        for follow in reasons effects; do
            "$bin" tree "$id" --follow "$follow" --json | jq -e '.result.matches[1].via.properties.contradicts' >/dev/null
        done
    done
    "$bin" doctor --json | jq -e '[.result.findings[]|select(.kind=="contradiction")]|length==1' >/dev/null
    "$bin" edit from-fact --supersedes to-fact >/dev/null
    "$bin" show from-fact --full --json | jq -e '
        .result.links | length==1 and .[0].kind=="QUALIFIES" and .[0].properties=={contradicts:true,supersedes:true}' >/dev/null
    "$bin" show to-fact --json | jq -e '.result.superseded_by|length==1' >/dev/null
    reject edit to-fact --supersedes from-fact
    "$bin" edit from-fact --remove-supersedes to-fact >/dev/null
    "$bin" show to-fact --json | jq -e '.result.superseded_by==[]' >/dev/null
    "$bin" show from-fact --full --json | jq -e '.result.links[0].properties=={contradicts:true}' >/dev/null
    "$bin" edit from-fact --remove-contradicts to-fact >/dev/null
    reject edit from-fact --remove-contradicts to-fact
    "$bin" edit from-note --supersedes to-note --json | jq -e '
        .links[0] | .relation=="revisits" and .properties.supersedes' >/dev/null
    reject edit to-note --supersedes from-note
    "$bin" edit from-rule --constraint to-fact --json | jq -e '
        .links[0] | .relation=="assumes" and .properties=={constraint:true}' >/dev/null
    "$bin" edit from-task --link from-rule >/dev/null
    "$bin" edit to-task --link from-task >/dev/null
    "$bin" edit to-fact --source to-note >/dev/null
    "$bin" tree to-fact --json >trace
    jq -e '.result.matches | length==5 and all(.depth<=2) and
        any(.record.slug=="from-fact" and .depth==1) and
        any(.record.slug=="from-rule" and .via.properties.constraint and .via.relation=="assumes") and
        any(.record.slug=="from-task" and .depth==2) and all(.record.slug!="to-note")' trace >/dev/null
    "$bin" tree to-fact >compact
    grep -Eq '^(├|└)── assumed by \(constraint\)$' compact
    grep -Eq '^(│| )   (├|└)── implemented by$' compact
    grep -Eq ' Context +unknown$' compact
    "$bin" tree to-fact --brief >brief
    grep -Eq '^[a-z0-9]+ \[fact\]$' brief
    grep -Eq '^(│| )   (├|└)── [a-z0-9]+ \[task\]$' brief
    "$bin" tree -b to-fact | cmp - brief
    "$bin" tree to-fact --brief --json >brief-json
    jq -e --slurpfile full trace '
        .result.matches == ($full[0].result.matches | map({record,depth,via,applicability,superseded_by}))' brief-json >/dev/null
    "$bin" tree --brief to-fact --limit 2 --json | jq -e '.result.omitted==3 and (.result.matches|length)==2' >/dev/null
    reject tree to-fact --brief --brief
    reject tree to-fact --full
    jq -r '.result.matches[].record.id' trace >ids
    "$bin" tree to-fact --quiet | cmp - ids
    "$bin" tree to-fact --brief --quiet | cmp - ids
    "$bin" tree to-fact --depth 3 --json | jq -e '.result.matches|any(.record.slug=="to-task" and .depth==3)' >/dev/null
    "$bin" tree to-fact --relation assumes --json | jq -e '.result.matches|length==2' >/dev/null
    "$bin" tree to-fact --depth 0 --json | jq -e '.result.matches|length==1' >/dev/null
    "$bin" tree to-fact --limit 2 --json | jq -e '.result.omitted==3' >/dev/null
    mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/grammar-cache"
    mkdir "$XDG_DATA_HOME/lorebin/index.sqlite"
    "$bin" tree to-fact --json | cmp - trace
    mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/grammar-blocked"
    "$bin" sync >/dev/null
    "$bin" tree to-fact --json | cmp - trace
    rev=$("$bin" timeline to-fact --json | jq -r .result.statement)
    generation=$("$bin" timeline to-fact --json | jq -r .result.record_revision)
    code=0
    "$bin" edit from-note --link "to-fact@$generation" >out 2>err || code=$?
    test "$code" = 5
    test ! -s out
    "$bin" edit from-note --link "to-fact@$rev" --dry-run --json | jq -e --arg rev "$rev" '.links[0].properties.revision==$rev' >/dev/null
    "$bin" edit from-note --link "to-fact@$rev" --json | jq -e --arg rev "$rev" '
        .links[0] | .relation=="supports" and .properties.revision==$rev' >/dev/null
    "$bin" edit from-note --link "to-fact@$rev" --json | jq -e '.links[0].changed==false' >/dev/null
    "$bin" tree to-fact --json | jq -e --arg rev "$rev" '.result.matches|any(.via.properties.revision==$rev)' >/dev/null
    "$bin" edit to-fact --add-tag reviewed >/dev/null
    "$bin" timeline to-fact --verify >/dev/null
    "$bin" tree to-fact --json | jq -e --arg rev "$rev" '.result.matches|any(.via.properties.revision==$rev)' >/dev/null
    "$bin" edit to-fact --title "Revised fact" >/dev/null
    "$bin" tree to-fact --json | jq -e '.result.matches|all(.record.slug!="from-note")' >/dev/null
    "$bin" edit from-note --unlink "to-fact@$rev" >/dev/null
    old=$("$bin" add "Old" --type fact)
    new=$("$bin" add "New" --type fact)
    printf -- '- QUALIFIES: %s+supersedes\n' "$old" >>".lorebin/records/$new/RECORD.md"
    "$bin" sync "$new" >/dev/null
    "$bin" tree "$old" --json | jq -e '
        .result.matches[1].via | .relation=="qualifies" and .properties=={supersedes:true}' >/dev/null
    "$bin" tree "$old" | grep -Fq "│ Superseded by $new"
    "$bin" tree "$old" --follow effects --json | jq -e --arg id "$new" '.result.matches[1].record.id==$id' >/dev/null
    "$bin" tree "$new" --follow reasons --json | jq -e --arg id "$old" '.result.matches[1].record.id==$id' >/dev/null
    "$bin" tree "$new" --follow effects --json | jq -e '.result.matches|length==1' >/dev/null
    reject edit "$old" --supersedes "$new"
    "$bin" edit "$new" --contradicts "$old" >/dev/null
    "$bin" show "$new" --full --json | jq -e '
        .result.links | length==1 and .[0].kind=="QUALIFIES" and .[0].properties=={contradicts:true,supersedes:true}' >/dev/null
    "$bin" add "Newer" --type fact --link "$new" --supersedes "$new" --contradicts "$new" --slug newer >/dev/null
    "$bin" show newer --full --json | jq -e '
        .result.links | length==1 and .[0].properties=={contradicts:true,supersedes:true}' >/dev/null
    reject edit "$old" --supersedes newer
    "$bin" doctor
    "$bin" edit from-fact --contradicts to-fact --supersedes to-fact >/dev/null
    "$bin" edit from-fact --remove-contradicts to-fact --remove-supersedes to-fact >out 2>err
    test "$(cat out)" = "$("$bin" show from-fact --json | jq -r .result.record.id)"
    test "$(grep -c '(updated)' err)" = 2
    "$bin" show from-fact --full --json | jq -e '.result.links | length==1 and .[0].properties=={}' >/dev/null
    "$bin" edit from-fact --supersedes to-fact >/dev/null
    "$bin" edit from-fact --unlink to-fact --link to-fact >/dev/null
    "$bin" show from-fact --full --json | jq -e '.result.links | length==1 and .[0].properties=={}' >/dev/null
    before=$("$bin" show from-task --json | jq -r .result.record.revision)
    "$bin" edit from-task --title "Changed" --unlink from-rule --link to-fact --source to-note --dry-run >out 2>&1
    grep -Eq '^Would update [a-z0-9]+ \[task\] Changed$' out
    test "$(grep -Ec '^  (Would remove  implements|Would add     tests|Would add     source) [a-z0-9]+ [A-Z]' out)" = 3
    LOREBIN_READ_ONLY=1 "$bin" edit from-task --title "Changed" --dry-run --json | jq -e '.changed and .dry_run and .links==[]' >/dev/null
    test "$before" = "$("$bin" show from-task --json | jq -r .result.record.revision)"
    count=$("$bin" timeline from-task --json | jq '.result.actions | length')
    "$bin" edit from-task --title "Changed" --append Findings --message "Seen" --unlink from-rule --link to-fact --source to-note >/dev/null
    "$bin" show from-task --full --json | jq -e '.result | .record.title=="Changed" and (.links | map(.kind) | sort)==["SOURCE","TESTS"]' >/dev/null
    test "$("$bin" timeline from-task --json | jq '.result.actions | length')" = "$((count + 1))"
    before=$("$bin" show from-task --json | jq -r .result.record.revision)
    draft=$("$bin" edit from-task --unlink to-note --draft)
    test "$before" = "$("$bin" show from-task --json | jq -r .result.record.revision)"
    reject edit "$draft" --link to-note
    reject edit "$draft" --title "Preview" --dry-run
    "$bin" add "$draft" >/dev/null
    "$bin" show from-task --full --json | jq -e '.result.links | map(.kind)==["TESTS"]' >/dev/null
    pending=$("$bin" add "Pending" --inbox)
    reject edit "$pending" --link to-note
    reject edit "$pending" --title "Preview" --dry-run
    "$bin" show "$pending" --json | jq -e '.result.title=="Pending"' >/dev/null
    code=0
    LOREBIN_ALLOW_WRITES=add "$bin" edit from-task --source to-note >out 2>err || code=$?
    test "$code" = 4
    LOREBIN_ALLOW_WRITES=add "$bin" edit from-task --source to-note --dry-run | grep -Eq '^  Would add     source [a-z0-9]+ '
    code=0
    LOREBIN_ALLOW_WRITES=edit "$bin" edit from-task --source to-note >out 2>err || code=$?
    test "$code" = 2
    says() {
        expected=$1
        shift
        "$bin" "$@" >out 2>err
        printf '%s\n' "$expected" | cmp - err
    }
    "$bin" add 'Slow import' --type note --slug slow >/dev/null
    "$bin" add 'Two rows fit' --type fact --slug two >/dev/null
    says 'Task "Speed up imports" produces note "Slow import"' add 'Speed up imports' --slug speed --link slow
    test "$(cat out)" = "$("$bin" show speed --json | jq -r .result.record.id)"
    "$bin" edit speed --unlink slow --dry-run >out 2>err
    test ! -s err
    grep -Eq '^  Would remove  produces [a-z0-9]+ Slow import$' out
    says 'Task "Speed up imports" produces note "Slow import" (removed)' edit speed --unlink slow
    says 'Note "Slow import" prompts task "Speed up imports"' edit slow --link speed
    says 'Note "Slow import" prompts task "Speed up imports" (already linked)' edit slow --link speed
    says 'Task "Retry imports" is based on note "Slow import"' add 'Retry imports' --based-on slow
    says 'Note "Slow import" cites task "Speed up imports"' edit slow --source speed --draft
    says 'Rule "Cap rows" assumes fact "Two rows fit" (constraint)' add 'Cap rows' --type rule --constraint two --inbox
    claim=$("$bin" claim speed)
    says 'Note "Import run" supports fact "Two rows fit"' add 'Import run' --claim "$claim" --link two
    "$bin" add 'Quiet link' --link slow --quiet >out 2>err
    "$bin" edit two --link slow --quiet >>out 2>>err
    "$bin" add 'Structured link' --link slow --json 2>>err | jq -e '.result.title=="Structured link"' >/dev/null
    test ! -s err
    LOREBIN_ALLOW_WRITES=edit "$bin" add 'Blocked link' --link slow >out 2>err && exit 1
    test "$(grep -c 'produces' err)" = 0
    for old in link unlink; do
        code=0
        "$bin" "$old" from-task to-note >out 2>err || code=$?
        test "$code" = 2
        grep -Fq "lorebin edit SOURCE --$old TARGET" err
    done
)

"$bin" project --init >/dev/null
note=$("$bin" add 'Peak memory' --type note --slug peak)
fact=$("$bin" add 'Rows stay live' --type fact --slug retained)
task=$("$bin" add 'Trace allocations' --slug trace --link retained)
rule=$("$bin" add 'Limit batch size' --type rule --slug batches --subject csv --data '{"limit":1000}' --link retained)
"$bin" resolve csv --json >resolved
"$bin" recall csv --limit 2 --json | jq -e --arg r "$rule" --arg f "$fact" '.result.matches | map(.record.id)==[$r,$f]' >/dev/null
"$bin" show peak --full --json >before
"$bin" edit peak --link trace --dry-run --json | jq -e --arg n "$note" --arg t "$task" '
    .result.id==$n and .dry_run and (.links[0] | .relation=="prompts" and .target==$t)' >/dev/null
reject edit peak --link
reject edit peak --link trace --unknown
reject edit peak --link trace --dry-run --dry-run
reject edit peak --link trace --relation prompts
reject edit peak --unlink trace --relation typo
reject edit peak --origin trace
reject edit peak --requires trace
reject edit peak --requires trace --dry-run
reject edit peak --dry-run
reject edit peak --link trace --draft --dry-run
reject edit peak --link peak
reject edit batches --link peak --revision x --revision y
reject edit peak --unlink trace
reject show peak --infer-link trace
reject show retained --impact
reject show retained --explain
reject show retained --trace
grep -Fq 'lorebin tree ID' err
reject show retained --follow reasons
reject show retained --depth 1
reject show retained --leads query
reject show retained --relation assumes
reject show retained --context driver=2
reject show retained --limit 2
reject tree retained --trace
reject tree retained --reverse
reject show retained --history --follow reasons
reject tree retained --follow
reject tree retained --follow both
grep -Fq 'Use --follow reasons or --follow effects' err
reject tree retained --follow reasons --follow effects
reject add 'Old dependency flag' --depends-on trace
reject add 'Old rule flag' --type rule --assumes retained
reject edit batches --add-assumes retained
reject edit batches --remove-assumes retained
reject edit peak --add-supports retained
reject edit peak --remove-source trace
reject tree peak --relation typo
grep -Fq "Unknown link verb 'typo'" err
reject add 'Bad dependency' --requires peak
grep -Fq "'requires' link expects task -> task" err
grep -q 'task -> note' err
reject edit batches --requires peak
grep -Fq "'requires' link expects task -> task" err
reject add 'Bad suggestion' --type rule --requires trace --inbox
reject edit trace --extends batches
reject edit peak --supersedes peak
reject edit peak --contradicts peak
"$bin" show peak --full --json | cmp - before
"$bin" doctor --json | jq -e '
    .result | .counts.fix == 0 and (.findings | map(.kind) | sort) == ["missing_evidence","missing_rationale","untested_fact"]' >/dev/null

rev=$(jq -r .result.record.revision before)
test "$("$bin" edit peak --link trace --revision "$rev" 2>err)" = "$note"
grep -Eq '^Note "[^"]+" prompts task "[^"]+"$' err
test "$("$bin" edit peak --add-tag trace)" = "$note"
test "$("$bin" edit peak --remove-tag trace)" = "$note"
"$bin" show peak --full --json >linked
"$bin" edit "$note" --link "$task" --json | jq -e '.changed==false and .links[0].changed==false' >/dev/null
"$bin" edit peak --unlink trace --dry-run | grep -Fq "  Would remove  prompts $task "
code=0
"$bin" edit peak --unlink trace --revision "$rev" >out 2>err || code=$?
test "$code" = 5
"$bin" show peak --full --json | cmp - linked
reject edit peak --contradicts trace
for verb in contradicts supersedes constrained-by; do
    reject edit retained "--$verb" retained
    reject edit peak --unlink trace --relation "$verb"
    reject tree retained --relation "$verb"
done
"$bin" edit peak --source trace >/dev/null
reject edit peak --unlink trace
grep -q 'VERB' err
"$bin" edit peak --unlink trace --relation source >/dev/null
"$bin" tree peak --depth 1 --relation prompts --json | jq -e '.result.matches[1:] | length==1' >/dev/null
"$bin" edit peak --link retained >/dev/null
work=$("$bin" add 'Split the import' --link batches --slug split)
"$bin" tree retained --json >impact
jq -e --arg f "$fact" --arg r "$rule" --arg t "$task" --arg w "$work" '
    .result.matches | length == 5 and
    any(.record.slug=="peak" and .depth==1 and .via.relation=="supports") and
    any(.record.id==$r and .depth==1 and .via=={source:$r,relation:"assumes",target:$f}) and
    any(.record.id==$t and .depth==1 and .via.relation=="tests") and
    any(.record.id==$w and .depth==2 and .via.relation=="implements")' impact >/dev/null
"$bin" tree retained --depth 1 --relation assumes --json | jq -e --arg r "$rule" '.result.matches[1:] | map(.record.id)==[$r]' >/dev/null
"$bin" tree retained --relation assumes --json | jq -e '.result.matches | length==2' >/dev/null
"$bin" tree batches --json | jq -e --arg n "$note" '.result.matches | any(.record.id==$n and .depth==2 and .via.relation=="supports")' >/dev/null
"$bin" tree trace | grep -A1 '── prompted by$' | grep -Fq "$note [note] "
"$bin" list --ready --json | jq -e --arg id "$task" '.result | any(.id==$id)' >/dev/null
reject edit split --add-dependency trace
reject edit split --add-requires trace
reject edit split --depends-on trace
"$bin" edit split --link trace >/dev/null
reject edit split --remove-dependency trace
reject edit split --remove-requires trace
"$bin" show split --format markdown | grep -Fxq -- "- REQUIRES: $task"
"$bin" list --blocked --json | jq -e --arg w "$work" '.result | any(.id==$w)' >/dev/null
next=$("$bin" add 'Ship' --requires split --slug ship)
reject edit trace --link ship --dry-run
reject edit trace --link ship
grep -q 'cycle' err
"$bin" edit ship --unlink split >/dev/null
"$bin" edit ship --requires split >/dev/null
"$bin" tree ship --depth 1 --relation requires --json | jq -e --arg w "$work" '.result.matches[1:] | map(.record.id)==[$w]' >/dev/null
"$bin" edit ship --link trace --dry-run --json | jq -e '.links[0].relation=="requires"' >/dev/null
"$bin" tree ship --depth 1 | grep -Fq "└── $work [task] Split the import"

claim=$("$bin" claim trace)
"$bin" finish "$claim" >/dev/null
"$bin" add 'Planning context' --type note --source trace >/dev/null
reported=$("$bin" add 'Trace allocations again' --link retained)
claim=$("$bin" claim "$reported")
"$bin" add "Check result" --claim "$claim" --check passed >/dev/null
"$bin" finish "$claim" >/dev/null
"$bin" doctor --json | jq -e '.result.findings | map(.kind) | sort == ["missing_rationale","missing_result"]' >/dev/null
second=$("$bin" add 'Repeat measurement' --type note --slug repeat --link peak --link batches --data '{"compliance":"violation"}')
"$bin" edit trace --link repeat >/dev/null
"$bin" edit retained --link batches >/dev/null
"$bin" edit retained --link split >/dev/null
"$bin" edit retained --link peak >/dev/null
"$bin" edit batches --link split >/dev/null
"$bin" edit batches --link repeat >/dev/null
"$bin" edit batches --replace Rationale --message 'Bound memory' >/dev/null
"$bin" add 'Rows are released immediately' --type fact --contradicts retained --slug streams >/dev/null
"$bin" doctor --json | jq -e --arg r "$rule" --arg n "$second" '
    .result.counts.fix == 0 and (.result.findings | any(.kind=="contradiction") and
    any(.kind=="violation" and .records[0]==$n and .target==$r) and all(.kind!="missing_result" and .kind!="missing_rationale"))' >/dev/null
"$bin" edit streams --supersedes retained >/dev/null
"$bin" doctor --json | jq -e --arg r "$rule" --arg f "$fact" '
    .result.findings | any(.kind=="superseded_assumption" and .records[0]==$r and .target==$f) and all(.kind!="contradiction")' >/dev/null
"$bin" resolve csv --json | jq -e --slurpfile b resolved '.result | .status=="resolved" and .data==$b[0].result.data' >/dev/null

"$bin" add 'Limit small machines to 100 rows' --type rule --slug small --subject csv --context ram=low --data '{"limit":100}' >/dev/null
"$bin" edit small --link batches --dry-run --json | jq -e '.links[0].relation=="extends"' >/dev/null
"$bin" resolve csv --context ram=low --json | jq -e '.result.status=="conflict"' >/dev/null
"$bin" edit batches --link small >/dev/null
"$bin" resolve csv --context ram=low --json | jq -e '.result.status=="conflict"' >/dev/null
"$bin" edit batches --unlink small >/dev/null
"$bin" edit small --link batches >/dev/null
"$bin" resolve csv --context ram=low --json | jq -e '.result | .status=="resolved" and .data.limit==100' >/dev/null
"$bin" edit batches --context ram=low >/dev/null
"$bin" resolve csv --context ram=low --json | jq -e '.result.status=="review"' >/dev/null
"$bin" edit batches --remove-context ram >/dev/null
"$bin" resolve csv --context ram=low --json | jq -e '.result.status=="review"' >/dev/null
"$bin" edit small --title 'Approve the 100 row limit again' >/dev/null
"$bin" resolve csv --context ram=low --json | jq -e '.result | .status=="resolved" and .data.limit==100' >/dev/null
"$bin" tree batches --relation extends --json | jq -e '.result.matches | length==2 and .[1].record.slug=="small"' >/dev/null

rev=$("$bin" show repeat --json | jq -r .result.record.revision)
citation=$("$bin" add 'Original measurement' --type fact --file src/csv.zig)
"$bin" edit "$citation" --based-on "repeat@$rev" >/dev/null
"$bin" recall --broad Original --local --json | jq -e --arg n "$second" '.result.matches | any(.record.id==$n)' >/dev/null
"$bin" tree "$citation" --relation based-on --depth 1 --json | jq -e '.result.matches | length==2' >/dev/null
"$bin" tree "$citation" --follow reasons --depth 1 --json | jq -e --arg rev "$rev" '.result.matches[1].via.properties.revision==$rev' >/dev/null
"$bin" edit repeat --title 'Corrected measurement' >/dev/null
latest=$("$bin" show repeat --json | jq -r .result.record.revision)
"$bin" edit "$citation" --based-on "repeat@$latest" >/dev/null
reject edit "$citation" --unlink repeat
"$bin" edit "$citation" --unlink "repeat@$latest" --relation based-on >/dev/null
"$bin" edit "$citation" --unlink "repeat@$rev" --dry-run | grep -Fq "  Would remove  based-on $second@$rev "
"$bin" tree "$citation" --relation based-on --json >pinned
"$bin" tree "$citation" --follow reasons --json | cmp - pinned
"$bin" show "$citation" --full | grep -Fq "$second@$rev"
"$bin" recall --broad Original --local --json >results
"$bin" recall --brief --file src/csv.zig --json >recalled
jq -e --arg id "$citation" '.result.matches | map(.record.id)==[$id]' recalled >/dev/null
jq -e --arg id "$citation" '.result.matches | map(.record.id)==[$id]' results >/dev/null
jq -e --arg rev "$rev" '.result.matches | length==1 and .[0].links[0].revision==$rev' pinned >/dev/null
"$bin" tree repeat --relation based-on --json >impact
jq -e --arg id "$citation" '.result.matches | all(.record.id!=$id)' impact >/dev/null
"$bin" show repeat --revision "$rev" --format markdown | grep -Fxq '# Repeat measurement'
mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/old-cache"
mkdir "$XDG_DATA_HOME/lorebin/index.sqlite"
"$bin" tree "$citation" --relation based-on --json | cmp - pinned
"$bin" tree "$citation" --follow reasons --json | cmp - pinned
"$bin" recall --brief --file src/csv.zig --json | cmp - recalled
"$bin" tree repeat --relation based-on --json | cmp - impact
mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/blocked"
"$bin" sync >/dev/null
"$bin" recall --broad Original --local --json | cmp - results
"$bin" tree repeat --relation based-on --json | cmp - impact
"$bin" edit "$citation" --based-on repeat --json | jq -e '.changed' >/dev/null
reject edit "$citation" --unlink repeat --relation based-on
"$bin" edit "$citation" --unlink "repeat@$rev" --relation based-on >/dev/null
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
"$bin" edit split --unlink retained --relation assumes >/dev/null
"$bin" edit ship --unlink peak --relation requires >/dev/null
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
    mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/invalid-replacements-index"
    mkdir "$XDG_DATA_HOME/lorebin/index.sqlite"
    check_replacements
    rmdir "$XDG_DATA_HOME/lorebin/index.sqlite"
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
    "$bin" edit "$root" --link "$budget" >/dev/null
    "$bin" edit "$root" --link "$trial" >/dev/null
    "$bin" edit "$budget" --link "$split" >/dev/null
    "$bin" edit "$trial" --link "$split" >/dev/null
    "$bin" edit "$split" --link "$result" >/dev/null
    cat >expected <<TREE
$root [rule]
├── $budget [fact]
│   └── $split [task]
└── $trial [note]
TREE
    "$bin" tree "$root" --brief | cmp - expected
    "$bin" tree "$root" >details
    grep -A1 -Fx "├── assumes" details | grep -Fxq "│   $budget [fact] Memory budget"
    grep -A1 -Fx "│   └── guides" details | grep -Fxq "│       $split [task] Split the input"
    "$bin" tree "$split" --follow reasons --json >reasons
    test "$(grep -Fc "$split" details)" = 1
    "$bin" tree "$root" -b --depth 3 | grep -Fxq "│       └── $result [note]"
    "$bin" tree "$root" -b --depth 0 | grep -Fxq "$root [rule]"
    "$bin" tree "$root" --brief --limit 2 >limited
    grep -Fxq "└── $budget [fact]" limited
    grep -Fxq '2 more records.' limited
    "$bin" tree "$split" --brief --relation guides | grep -Fxq "└── $budget [fact]"
    mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/tree-index"
    mkdir "$XDG_DATA_HOME/lorebin/index.sqlite"
    "$bin" tree "$root" --brief | cmp - expected
    "$bin" tree "$root" | cmp - details
    "$bin" tree "$split" --follow reasons --json | cmp - reasons
    rmdir "$XDG_DATA_HOME/lorebin/index.sqlite"
)

mkdir "$tmp/tasks"
(
    cd "$tmp/tasks"
    "$bin" project --init >/dev/null
    "$bin" tree | grep -Fxq 'No matching tasks.'
    "$bin" tree --quiet >empty
    test ! -s empty
    rule=$("$bin" add 'Keep every row' --type rule)
    sample=$("$bin" add 'Choose a sample')
    data=$("$bin" add 'Prepare data' --requires "$sample")
    parser=$("$bin" add 'Write parser' --requires "$data" --link "$rule")
    check=$("$bin" add 'Check rows' --requires "$data")
    ship=$("$bin" add 'Ship' --slug release --requires "$parser" --requires "$check")
    other=$("$bin" add 'Separate task' --source "$ship")
    cat >expected <<TREE
$ship [task] Ship · release
├── $parser [task] Write parser
│   └── $data [task] Prepare data
│       └── $sample [task] Choose a sample
└── $check [task] Check rows
    └── $data [shared task] Prepare data
TREE
    "$bin" tree release -t task | cmp - expected
    "$bin" tree release -t task --brief | grep -Fxq "    └── $data [shared task]"
    "$bin" tree "$data" -t task --follow effects --brief | grep -Fxq "    └── $ship [shared task]"
    "$bin" tree --read-only >forest
    grep -Fxq "$other [task] Separate task" forest
    grep -Fv "$other" forest | cmp - expected
    "$bin" tree --depth 0 --quiet | sort >roots
    printf '%s\n' "$ship" "$other" | sort | cmp - roots
    "$bin" tree release --type task --quiet >ids
    test "$(wc -l <ids)" -eq 5
    test "$(grep -c "$data" ids)" = 1
    "$bin" tree release --type task --json >all
    jq -e --arg p "$check" --arg d "$data" '.result.matches |
        map(.depth)==[0,1,1,2,2,3] and
        [.[] | select(.repeated) | .via]==[{source:$p,relation:"requires",target:$d}]' all >/dev/null
    "$bin" tree release -t task --depth 1 -n 2 --json |
        jq -e '.result | .omitted==1 and (.matches | map(.depth))==[0,1]' >/dev/null
    "$bin" tree "$data" --type task --follow effects --depth 1 | grep -q '── required by$'
    "$bin" tree "$parser" --depth 1 | grep -q '── implements$'
    "$bin" tree "$rule" --depth 1 | grep -q '── implemented by$'
    "$bin" tree "$rule" --json | jq -e --arg rule "$rule" --arg parser "$parser" '
        .result.matches | .[0].record.id==$rule and any(.record.id==$parser and .depth==1)' >/dev/null
    reject tree "$rule" --type task
    reject tree --type note
    reject tree --follow effects
    reject tree release --type task --relation extends
    reject tree release --depth -1
    reject tree release --limit 0
    reject tree release --brief --brief
    reject tree release other
    mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/tasks-index"
    mkdir "$XDG_DATA_HOME/lorebin/index.sqlite"
    "$bin" tree | cmp - forest
    "$bin" tree release -t task --json | cmp - all
    rmdir "$XDG_DATA_HOME/lorebin/index.sqlite"
    "$bin" finish "$("$bin" claim "$sample")" >/dev/null
    "$bin" tree --json | jq -e --arg id "$sample" '.result.matches | all(.record.id!=$id)' >/dev/null
    "$bin" tree --all | grep -Fq "└── $sample [closed task] Choose a sample"
    "$bin" tree --all --brief | grep -Fxq "    └── $data [shared task]"
    "$bin" tree release --type task --all | grep -Fq "└── $sample [closed task] Choose a sample"
    "$bin" finish "$("$bin" claim "$data")" --result cancelled --message 'Sample unavailable' >/dev/null
    "$bin" tree | grep -Fq "$data [cancelled task] Prepare data"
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
    "$bin" tree "$@" --json | jq -e --argjson want "$want" '.result.matches | map(.record.id) | sort == ($want | sort)' >/dev/null
}
ids() { printf '%s\n' "$@" | jq -R . | jq -sc .; }
found "$(ids "$root")" "$root"
found "$(ids "$root" "$near")" "$root" --relation source --depth 1
found "$(ids "$root" "$near" "$far")" "$root" --relation source
found "$(ids "$root" "$near")" "$root" --follow effects --depth 5
found "$(ids "$far" "$near")" "$far" --follow reasons --depth 5
found "$(ids "$rule" "$near" "$root")" "$rule" --follow reasons
found "$(ids "$rule" "$near")" "$rule" --follow reasons --relation assumes
found "$(ids "$rule" "$near")" "$rule" --follow reasons --depth 1
found "$(ids "$root")" "$root" --follow effects --depth 0
found "$(ids "$root")" "$root" --follow effects --relation supports
"$bin" tree "$root" --follow effects --json | jq -e --arg r "$root" --arg n "$near" '
    .result.matches[1].via=={source:$n,relation:"source",target:$r}' >/dev/null
found "$(ids "$root" "$near" "$far")" "$root" --follow effects --relation source
found "$(ids "$root")" "$root" --follow reasons --relation source
found "$(ids "$far")" "$far"
found "$(ids "$far" "$near" "$root")" "$far" --relation source
found "$(ids "$rule" "$near")" "$rule"
claim=$("$bin" add 'Loss is confirmed' --type fact)
"$bin" edit "$root" --link "$claim" >/dev/null
"$bin" edit "$claim" --link "$near" >/dev/null
found "$(ids "$root" "$claim")" "$root" --follow effects --depth 1
found "$(ids "$near" "$claim")" "$near" --follow reasons --depth 1
found "$(ids "$near" "$rule")" "$near" --follow effects
found "$(ids "$root" "$near" "$claim")" "$root"
found "$(ids "$root" "$near" "$claim" "$rule")" "$root" --depth 3
"$bin" tree "$root" --depth 3 --json >traced
mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/sources-index"
mkdir "$XDG_DATA_HOME/lorebin/index.sqlite"
"$bin" tree "$root" --depth 3 --json | cmp - traced

rmdir "$XDG_DATA_HOME/lorebin/index.sqlite"
mkdir "$tmp/assessments"
cd "$tmp/assessments"
"$bin" project --init >/dev/null
limit=$("$bin" add 'Printer loses labels' --type fact)
rule=$("$bin" add 'Print five labels per batch' --type rule --link "$limit")
sample=$("$bin" add 'Five labels printed correctly' --type note --link "$rule")
later=$("$bin" add 'Test another printer' --type note --link "$sample")
found "$(ids "$rule" "$sample" "$limit")" "$rule" --follow reasons
found "$(ids "$sample" "$rule" "$later")" "$sample" --follow effects
found "$(ids "$rule")" "$rule" --follow effects --relation assesses
found "$(ids "$rule")" "$rule" --follow effects --depth 0
found "$(ids "$rule" "$sample")" "$rule" --follow effects --depth 4
"$bin" tree "$limit" --follow effects --depth 4 --json >observed
jq -e --arg rule "$rule" --arg note "$sample" '
    .result.matches | length==3 and .[2].depth==2 and .[2].record.id==$note and
    .[2].via=={source:$note,relation:"assesses",target:$rule}' observed >/dev/null
mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/assessments-index"
mkdir "$XDG_DATA_HOME/lorebin/index.sqlite"
"$bin" tree "$limit" --follow effects --depth 4 --json | cmp - observed
mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/assessments-blocked"
summary=$("$bin" add 'Printer review' --type note --source "$rule")
found "$(ids "$rule" "$sample" "$summary")" "$rule" --follow effects
task=$("$bin" add 'Split the print job' --type task --link "$rule")
found "$(ids "$rule" "$task")" "$rule" --follow effects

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
"$bin" tree "$root" --follow reasons --depth 4 --json >branches
jq -e --arg s "$sample" --arg r "$run" --arg l "$log" --arg rev "$rev" '
    .result.matches | length==6 and map(.depth)==[0,1,1,2,3,2] and
    .[4].record.id==$s and .[4].via=={source:$r,relation:"based-on",target:$s} and
    .[5].record.id==$l and .[5].via.relation=="source" and .[5].via.properties.revision==$rev' branches >/dev/null
"$bin" tree "$root" --follow reasons --depth 4 --brief --limit 5 --json | jq -e --arg s "$sample" '
    .result | .omitted==1 and .matches[4].record.id==$s' >/dev/null
"$bin" tree "$root" --follow reasons --depth 4 >tree
grep -Fq "── cites@$rev" tree
grep -Fq 'Measured sample' tree
mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/branches-index"
mkdir "$XDG_DATA_HOME/lorebin/index.sqlite"
"$bin" tree "$root" --follow reasons --depth 4 --json | cmp - branches
mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/branches-blocked"
"$bin" edit "$log" --title 'Corrected log' >/dev/null
found "$(ids "$summary" "$sample")" "$summary" --follow reasons
mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/updated-index"
mkdir "$XDG_DATA_HOME/lorebin/index.sqlite"
found "$(ids "$summary" "$sample")" "$summary" --follow reasons

rmdir "$XDG_DATA_HOME/lorebin/index.sqlite"
mkdir "$tmp/linked"
cd "$tmp/linked"
"$bin" project --init >/dev/null
note=$("$bin" add 'Canary lost 195 parcels' --type note --message 'The label printer skipped parcels heavier than nine kilos.')
fact=$("$bin" add 'Printer drops heavy parcels' --type fact --message 'The scale reports overflow above nine kilos.')
rule=$("$bin" add 'Weigh parcels by hand above nine kilos' --type rule --message 'Staff type the weight for every heavy parcel.')
task=$("$bin" add 'Buy a bigger scale')
origin=$("$bin" add 'Meeting minutes' --type note)
"$bin" edit "$rule" --link "$fact" >/dev/null
"$bin" edit "$note" --link "$fact" >/dev/null
"$bin" edit "$fact" --link "$task" >/dev/null
"$bin" edit "$rule" --source "$origin" >/dev/null
question='Why do staff weigh heavy parcels by hand'
"$bin" recall "$question" --limit 1 --json >recalled
jq -e --arg r "$rule" --arg f "$fact" --arg n "$note" --arg t "$task" '
    .result | (.matches | map(.record.id)) == [$r] and (.linked | map(.record.id) | sort) == ([$f,$n,$t] | sort) and
    any(.linked[]; .record.id==$f and .via=={source:$r,relation:"assumes",target:$f})' recalled >/dev/null
"$bin" recall "$question" --limit 1 >output
grep -Fxq "  Via           $rule assumes $fact" output
"$bin" recall "$question" --type rule --json | jq -e '.result | has("linked") | not' >/dev/null

log=$("$bin" add 'Printer log' --type note)
"$bin" edit "$note" --based-on "$log" >/dev/null
"$bin" edit "$log" --derived-from "$origin" >/dev/null
found "$(ids "$rule" "$fact" "$note")" "$rule" --follow reasons
found "$(ids "$rule")" "$rule" --follow effects
found "$(ids "$fact" "$rule" "$task")" "$fact" --follow effects
found "$(ids "$fact" "$note")" "$fact" --follow reasons --depth 1
found "$(ids "$fact")" "$fact" --follow reasons --relation assumes
found "$(ids "$fact" "$rule")" "$fact" --follow effects --relation assumes
found "$(ids "$origin" "$log" "$note")" "$origin" --follow effects
found "$(ids "$note")" "$note" --follow effects --depth 0
"$bin" tree "$rule" --follow reasons --depth 4 --json >reasons
jq -e --arg rule "$rule" --arg fact "$fact" --arg note "$note" --arg log "$log" --arg origin "$origin" '
    .result.matches | map(.record.id)==[$rule,$fact,$note,$log,$origin] and map(.depth)==[0,1,2,3,4] and
    .[1].via=={source:$rule,relation:"assumes",target:$fact} and
    .[2].via=={source:$note,relation:"supports",target:$fact} and
    .[3].via.relation=="based-on" and .[4].via.relation=="derived-from"' reasons >/dev/null
"$bin" tree "$fact" --follow effects --brief --limit 2 --json >effects
jq -e '.result | .omitted==1 and (.matches|length)==2' effects >/dev/null
mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/linked-index"
mkdir "$XDG_DATA_HOME/lorebin/index.sqlite"
"$bin" tree "$rule" --follow reasons --depth 4 --json | cmp - reasons
"$bin" tree "$fact" --follow effects --brief --limit 2 --json | cmp - effects

rmdir "$XDG_DATA_HOME/lorebin/index.sqlite"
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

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

"$bin" init >/dev/null
reject remember title --type check --metric ticks=195
grep -Fq -- '--type observation for measurements' err
reject remember title --subject sender..size
reject remember title --when driver
reject remember title --when version=1 --when version=2
reject remember title --type observation --metric cost=nan
grep -Fq -- '--metric NAME=NUMBER' err
reject remember title --type observation --metric ticks=1 --metric ticks=2
grep -Fq 'duplicate METRIC' err
reject remember title --type finding --metric ticks=5720 --verified now --dependency driver=2
grep -Fq -- '--metric requires --type observation' err
reject remember title --type finding --command 'touch unexpected'
grep -Fq -- '--command requires --type observation' err
reject remember title --type work
reject work add title --value 12
grep -Fq -- '--value requires --type decision or --type constraint' err
reject work add title --metric ticks=1
reject resolve sender --when driver=1 --driver 1
"$bin" record list --all --json | jq -e '.result == []' >/dev/null
"$bin" resolve missing --json | jq -e '.result | .status=="unknown" and .value==null' >/dev/null

subject=sender.batch_size
work=$("$bin" work add 'Investigate batching' --slug investigate --subject "$subject" --next 'Measure losses')
obs=$("$bin" remember 'Canary replay' --type observation --subject "$subject" --when driver=2 --command 'touch unexpected' --metric ticks=5720 --metric rejected=0 --slug replay --verified now --dependency driver=2)
"$bin" record edit investigate --add-produces replay >/dev/null
finding=$("$bin" remember 'Large batches drop rows' --subject "$subject" --based-on replay --evidence 'See the canary.' --slug limit)
reject record edit limit --metric ticks=5720
grep -Fq -- '--metric requires --type observation' err
constraint=$("$bin" remember 'No loss' --type constraint --subject "$subject" --value 'rejected=0' --slug lossless)
old=$("$bin" remember 'Old driver' --type decision --subject "$subject" --when driver=1 --value 32)
default=$("$bin" remember 'Normal traffic' --type decision --subject "$subject" --when driver=2 --value 16 --based-on limit --constrained-by lossless --slug normal)
recheck='Review uniform batching after 11 consecutive clean days and operations approval.'
special=$("$bin" remember 'Priority traffic' --type decision --subject "$subject" --when lane=priority --when driver=2 --value 4 --overrides normal --slug priority --rationale "Bound latency." --recheck "$recheck" --file priority.json)
"$bin" remember 'Other subsystem' --subject sender2.batch_size >/dev/null
"$bin" doctor
"$bin" recall --subject sender --limit 20 --json | jq -e '.result.matches | length == 7 and all(.subject == "sender.batch_size")' >/dev/null
"$bin" recall "$subject" --json | jq -e '.result.matches | map(.record.type) | unique == ["constraint","decision","finding","observation","work"]' >/dev/null
"$bin" show replay --json | jq -e '.result.content.observation | .command == "touch unexpected" and .metrics[0].value == 5720' >/dev/null
"$bin" show limit --json | jq -e '.result.content.finding.evidence == "See the canary."' >/dev/null
"$bin" show investigate --full --json | jq -e '.result.content.work.next == "Measure losses"' >/dev/null
"$bin" query 'SELECT path FROM subjects ORDER BY path' --json | jq -e '.result.rows == [["sender.batch_size"],["sender2.batch_size"]]' >/dev/null
"$bin" query "SELECT value FROM metrics WHERE name='ticks'" --json | jq -e '.result.rows == [[5720]]' >/dev/null
"$bin" query "SELECT value FROM properties JOIN records USING(doc) WHERE slug='normal' AND name='VALUE'" --json | jq -e '.result.rows == [["16"]]' >/dev/null
"$bin" query "SELECT count(*) FROM conditions WHERE name='driver'" --json | jq -e '.result.rows == [[4]]' >/dev/null
printf '%s\n' "$work  [open work]       Investigate batching" '  Slug:             investigate' >header
for args in 'record list --type work' 'work list'; do
    "$bin" $args >output 2>diagnostics
    test ! -s diagnostics
    head -n 2 output | cmp - header
done
printf '%s\n' "$work  [open work]" '  Title:            Investigate batching' '  Slug:             investigate' >header
for args in 'recall batching' 'work inspect investigate' 'record verify investigate' 'search --local batching --full' 'explain investigate'; do
    "$bin" $args >output 2>diagnostics
    test ! -s diagnostics
    head -n 3 output | cmp - header
done
"$bin" recall --subject sender --limit 20 >output 2>diagnostics
test ! -s diagnostics
grep -A2 -Fx "$work  [open work]" output | cmp - header
for args in 'show investigate' 'show investigate --brief'; do
    "$bin" $args >output 2>diagnostics
    test ! -s diagnostics
    test "$(head -n 1 output)" = 'Investigate batching'
    grep -Fq "$work · open work · investigate" output
    grep -A1 -Fx 'Next step' output | grep -Fxq '  Measure losses'
done
"$bin" show replay >output
grep -A1 -Fx 'Command' output | grep -Fxq '  touch unexpected'
grep -A1 -Fx 'Metrics' output | grep -Eq '^  ticks +5720 +rejected +0$'
test ! -e unexpected
"$bin" show limit | grep -A1 -Fx 'Evidence' | grep -Fxq '  See the canary.'
"$bin" show lossless | grep -A1 -Fx 'Rule' | grep -Fxq '  rejected=0'
"$bin" show normal >output
grep -A1 -Fx 'Based on' output | grep -Fxq "  $finding"
grep -A1 -Fx 'Constrained by' output | grep -Fxq "  $constraint"
for args in 'explain normal' 'recall sender.batch_size --limit 20' 'resolve sender.batch_size --driver 2 --lane normal'; do
    "$bin" $args >output
    grep -Fxq "  Based on:         $finding" output
    grep -Fxq "  Constrained by:   $constraint" output
done
"$bin" search --local batching --full >output
test "$(grep -Fc 'Passage:          Investigate batching' output)" = 0
"$bin" search --local batching --limit 1 >output
grep -Fq "$work  open work" output
grep -Fq ' · investigate' output
test "$(grep -Fc 'Investigate batching' output)" = 1
"$bin" work finish "$("$bin" work claim investigate)" >/dev/null
"$bin" work list --json | jq -e '.result == []' >/dev/null
"$bin" resolve "$subject" --driver 1 --json | jq -e --arg old "$old" '.result | .value=="32" and .ids==[$old]' >/dev/null
"$bin" resolve "$subject" --driver 2 --lane normal --json | jq -e --arg id "$default" '.result | .value=="16" and .ids==[$id] and .candidates[0].record.id==$id' >/dev/null
"$bin" recall "$subject" --when driver=2 --when lane=normal --limit 3 --json | jq -e --arg decision "$default" --arg why "$finding" --arg measurement "$obs" '
    .result | [.matches[].record.id] == [$decision, $why, $measurement] and .omitted == 4' >/dev/null
"$bin" resolve "$subject" --driver 2 --json | jq -e '.result | .status=="unknown" and .value==null and .missing==["lane"]' >/dev/null
"$bin" recall "$subject" --when driver=2 --limit 1 --json | jq -e --arg id "$special" '
    .result | .matches[0].record.id==$id and (.resolution | .status=="unknown" and .value==null and .missing==["lane"])' >/dev/null
"$bin" recall --subject sender --json | jq -e '.result.resolution == null' >/dev/null
"$bin" recall "$subject" --when driver=2 | grep -Eq '^  Missing context: +lane$'
"$bin" resolve "$subject" --driver 2 | grep -Eq '^  Missing context: +lane$'
"$bin" resolve "$subject" --driver 3 --json | jq -e '.result | .status=="unknown" and .value==null' >/dev/null
"$bin" resolve "$subject" --when driver=2 --when lane=priority --json >resolved
jq -e --arg id "$special" '.result | .status=="resolved" and .ids==[$id] and .value=="4" and any(.candidates[]; .lifecycle=="overridden")' resolved >/dev/null
"$bin" recall "$subject" --when driver=2 --when lane=priority --json | jq -e --slurpfile r resolved --arg id "$default" '
    .result | .resolution == ($r[0].result | del(.candidates)) and any(.matches[]; .record.id==$id and .lifecycle=="overridden")' >/dev/null
"$bin" recall "$subject" --when driver=2 --when lane=priority --limit 1 --json | jq -e --arg id "$special" '
    .result | .resolution.value=="4" and .matches[0].record.id==$id' >/dev/null
for days in 7 11 12; do
    "$bin" resolve "$subject" --driver 2 --lane priority --when cleanDays="$days" --when approval=operations --json | cmp - resolved
done
jq -e --arg rule "$recheck" '.result.candidates | map(select(.content.decision.recheck != null)) | length == 1 and .[0].content.decision == {value:"4", rationale:"Bound latency.", recheck:$rule}' resolved >/dev/null
for args in 'show priority' 'show priority --brief'; do
    "$bin" $args >output
    test "$(grep -Fc "$recheck" output)" = 1
    grep -A1 -Fx 'Reconsider when' output | grep -Fxq "  $recheck"
    grep -A1 -Fx 'Value' output | grep -Fxq '  4'
    grep -A1 -Fx 'Rationale' output | grep -Fxq '  Bound latency.'
done
for args in 'explain priority' 'recall --subject sender.batch_size' 'recall --brief --file priority.json' 'resolve sender.batch_size --driver 2 --lane priority'; do
    "$bin" $args >output
    test "$(grep -Fc "$recheck" output)" = 1
    grep -Fxq "  Reconsider when:  $recheck" output
    grep -Fxq '  Value:            4' output
    grep -Fxq '  Rationale:        Bound latency.' output
done
"$bin" show priority --brief --json | jq -e --arg rule "$recheck" '.result | .summary == "" and .content.decision.recheck == $rule and .content.decision.value == "4" and (.conditions | length) == 2' >/dev/null
"$bin" recall --brief --file priority.json --json | jq -e --arg rule "$recheck" '.result.matches[0] | .content.decision.recheck == $rule and (.omitted_context | not) and all(.passages[]; .text != $rule)' >/dev/null
"$bin" recall --file priority.json --max-bytes 16 --json | jq -e '.result.matches[0] | .omitted_context and .content.decision.recheck == null and .content.decision.value == "4"' >/dev/null
"$bin" recall --file priority.json --max-bytes 16 | grep -q 'More context'
"$bin" explain priority --json >reasons
"$bin" recall "$subject" --when driver=2 --dependency driver=3 --json | jq -e --arg id "$obs" '.result.matches | any(.record.id==$id and .applicability=="matches" and .check.status=="changed")' >/dev/null
"$bin" explain priority --dependency driver=3 --json | jq -e --arg id "$obs" '.result.matches | any(.record.id==$id and .check.status=="changed")' >/dev/null
jq -e --arg w "$work" --arg obs "$obs" --arg f "$finding" --arg c "$constraint" --arg d "$default" --arg p "$special" '.result.matches | map(.record.id) | sort == ([$w,$obs,$f,$c,$d,$p] | sort)' reasons >/dev/null
"$bin" explain investigate --reverse --json | jq -e --arg id "$special" '.result.matches | any(.record.id==$id and .depth==4)' >/dev/null
"$bin" explain priority --depth 0 --json | jq -e '.result.matches|length==1' >/dev/null
"$bin" explain priority --limit 2 --json | jq -e '.result.omitted==4' >/dev/null
"$bin" record edit replay --add-based-on priority >/dev/null
"$bin" explain priority --json | jq -e '.result.matches|length==6' >/dev/null
"$bin" record edit replay --remove-based-on priority >/dev/null
"$bin" recall "$subject" --json >before
"$bin" explain priority --json >reasons
mv .lorebin/cache "$tmp/old-index"
: >.lorebin/cache
"$bin" recall "$subject" --json | cmp - before
"$bin" resolve "$subject" --driver 2 --lane priority --json | cmp - resolved
"$bin" explain priority --json | cmp - reasons
mv .lorebin/cache "$tmp/blocked"
"$bin" sync >/dev/null
"$bin" recall "$subject" --json | cmp - before
"$bin" resolve "$subject" --driver 2 --lane priority --json | cmp - resolved
"$bin" record edit replay --metric ticks=345 --remove-metric rejected --when driver=3 --command 'node replay.cjs' >/dev/null
"$bin" show replay --json | jq -e '.result | .conditions==[{"name":"driver","value":"3"}] and .content.observation.metrics==[{"name":"ticks","value":345}]' >/dev/null
"$bin" query 'SELECT name,value FROM metrics' --json | jq -e '.result.rows==[["ticks",345]]' >/dev/null
"$bin" record edit replay --remove-when driver >/dev/null
"$bin" show replay --json | jq -e '.result.conditions==[]' >/dev/null
"$bin" remember 'Receipt duplicate' --slug receipts --evidence 'This passage exceeds a tiny budget and should stay out of JSON.' >/dev/null
"$bin" recall "Receipt duplicate" --max-bytes 18 --json | jq -e '.result.matches | length==1 and .[0].omitted_context and .[0].content.finding.evidence==null' >/dev/null
reject record edit priority --remove-when lane
reject record edit normal --subject other
reject record edit normal --when driver=1
reject record edit normal --when lane=priority
"$bin" show normal --json | jq -e '.result | .subject=="sender.batch_size" and .conditions==[{"name":"driver","value":"2"}]' >/dev/null
reject remember bad --type decision --subject "$subject" --when driver=1 --overrides normal
reject remember bad --type decision --subject other --when lane=priority --when driver=2 --overrides normal
reject remember bad --type decision --subject "$subject" --when driver=2 --when lane=x --supersedes normal
reject remember bad --type decision --subject "$subject" --constrained-by replay
reject remember bad --type decision --overrides limit
reject remember bad --type observation --rationale unexpected
reject remember bad --type observation --metric value=1e9999
"$bin" doctor
region=$("$bin" remember "Route to Paris" --type decision --subject transport.region --when environment=staging --value paris)
"$bin" resolve transport.region --environment staging --json | jq -e --arg id "$region" '.result | .ids==[$id] and .value=="paris"' >/dev/null
peer=$("$bin" remember 'Another policy' --type decision --subject "$subject" --when driver=2 --when lane=priority --value 8 --overrides normal)
"$bin" recall --brief --file priority.json --limit 1 --json | jq -e --arg peer "$peer" '.result.matches[0].record.conflicts_with == $peer' >/dev/null
"$bin" search --local --file priority.json --limit 1 | grep -Fxq "Conflicts with $peer"
"$bin" show "$peer" --brief --json | jq -e --arg special "$special" '.result.record.conflicts_with == $special' >/dev/null
"$bin" show normal --brief --json | jq -e '.result.record.conflicts_with == null' >/dev/null
"$bin" resolve "$subject" --driver 2 --lane priority --json | jq -e '.result | .status=="conflict" and .value==null and .ids==[]' >/dev/null
"$bin" recall "$subject" --when driver=2 --when lane=priority --limit 1 --json | jq -e --arg a "$special" --arg b "$peer" '
    .result | (.resolution | .status=="conflict" and .value==null and .ids==[]) and
    (.matches[0].record | [.id,.conflicts_with] | sort == ([$a,$b] | sort))' >/dev/null
if "$bin" doctor --json >issues; then exit 1; fi
jq -e '.result | length==1 and .[0].reason=="competing current decision"' issues >/dev/null
merged=$("$bin" remember 'Approved reconciliation' --type decision --subject "$subject" --when driver=2 --when lane=priority --value 6 --overrides normal --supersedes "$peer" --supersedes priority)
"$bin" show "$merged" --brief --json | jq -e '.result.record.conflicts_with == null' >/dev/null
reject record edit priority --add-supersedes "$merged"
reject record edit "$merged" --when lane=normal
"$bin" resolve "$subject" --driver 2 --lane priority --json | jq -e --arg rule "$recheck" '.result | .status=="resolved" and .value=="6" and all(.candidates[]; .content.decision.recheck != $rule or .lifecycle == "superseded")' >/dev/null
"$bin" resolve "$subject" --driver 2 --lane normal | grep -q '^sender.batch_size  \[resolved\]        16$'
measured=$("$bin" remember 'Canary comparison' --metric ticks=5720 --metric rejected=2007 --verified now --dependency driver=2 --file policy.json --scope 'Canary only.' --recheck 'Repeat after upgrades.' -m 'The smoke workload was smaller than the canary. The sender used the same driver for both traces. Detailed workload description.')
"$bin" show "$measured" --json | jq -e '.result.content.observation.metrics == [{"name":"ticks","value":5720},{"name":"rejected","value":2007}]' >/dev/null
choice=$("$bin" remember 'Use the smaller batch' --based-on "$measured" --file policy.json --type decision --value 16 -m 'Require approval for changes.')
"$bin" recall --file policy.json --dependency driver=3 >expanded
grep -Fq 'Detailed workload description.' expanded
"$bin" recall --brief --file policy.json --dependency driver=3 >compact
test "$(wc -c <compact)" -lt "$(wc -c <expanded)"
grep -Fxq '  Metrics:          ticks=5720 rejected=2007' compact
grep -Fq 'driver 2 -> 3' compact
grep -Fq 'Require approval for changes.' compact
grep -Fq "Based on:         $measured" compact
"$bin" recall --brief --file policy.json --dependency driver=3 --json >compact.json
jq -e --arg id "$measured" --arg choice "$choice" '
    .result.matches |
    any(.record.id == $choice and .sources == [$id] and .content.decision.value == "16") and
    any(.record.id == $id and .check.status == "changed" and
        .content.observation.metrics[0].value == 5720 and
        (.passages[0].text | startswith("The smoke workload") and endswith(" ...") and (utf8bytelength <= 100)) and
        [.passages[1:][].text] == ["Canary only.", "Repeat after upgrades."])
' compact.json >/dev/null
"$bin" recall --brief 'Canary comparison' --max-bytes 1 --json | jq -e '.result.matches == []' >/dev/null
reject recall --brief --line policy.json:1
reject recall --brief --subject "$subject"
command=$("$bin" remember 'Replay command' --command 'touch unexpected')
"$bin" show "$command" --json | jq -e '.result.content.observation.command == "touch unexpected"' >/dev/null
literal=$("$bin" remember -- --metric)
"$bin" show "$literal" --json | jq -e '.result.content.finding.claim == "--metric"' >/dev/null
"$bin" doctor
test ! -e unexpected

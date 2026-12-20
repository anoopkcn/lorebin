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

"$bin" project --init >/dev/null
reject add title --type check --metric ticks=195
grep -Fq 'lorebin add --help' err
reject add --type finding title --subject sender..size
reject add --type finding title --when driver
reject add --type finding title --when version=1 --when version=2
reject add title --type observation --metric cost=nan
grep -Fq -- '--metric NAME=NUMBER' err
reject add title --type observation --metric ticks=1 --metric ticks=2
grep -Fq 'duplicate METRIC' err
reject add title --type finding --metric ticks=5720 --verified now --dependency driver=2
grep -Fq -- '--metric requires --type observation' err
reject add title --type finding --command 'touch unexpected'
grep -Fq -- '--command requires --type observation' err
reject add title --type work --type decision
reject add title --value 12
grep -Fq -- '--value requires --type decision or --type constraint' err
reject add title --type work --metric ticks=1
reject resolve sender --driver 1
reject resolve sender --when driver=1 --when driver=1
"$bin" list --records --all --json | jq -e '.result == []' >/dev/null
"$bin" resolve missing --json | jq -e '.result | .status=="unknown" and .value==null' >/dev/null

subject=sender.batch_size
work=$("$bin" add 'Investigate batching' --slug investigate --subject "$subject" --next 'Measure losses')
obs=$("$bin" add 'Canary replay' --type observation --subject "$subject" --when driver=2 --command 'touch unexpected' --metric ticks=5720 --metric rejected=0 --slug replay --verified now --dependency driver=2)
"$bin" edit investigate --add-produces replay >/dev/null
finding=$("$bin" add --type finding 'Large batches drop rows' --subject "$subject" --based-on replay --evidence 'See the canary.' --slug limit)
reject edit limit --metric ticks=5720
grep -Fq -- '--metric requires --type observation' err
constraint=$("$bin" add 'No loss' --type constraint --subject "$subject" --value 'rejected=0' --slug lossless)
old=$("$bin" add 'Old driver' --type decision --subject "$subject" --when driver=1 --value 32)
default=$("$bin" add 'Normal traffic' --type decision --subject "$subject" --when driver=2 --value 16 --based-on limit --constrained-by lossless --slug normal)
recheck='Review uniform batching after 11 consecutive clean days and operations approval.'
special=$("$bin" add 'Priority traffic' --type decision --subject "$subject" --when lane=priority --when driver=2 --value 4 --overrides normal --slug priority --rationale "Bound latency." --recheck "$recheck" --file priority.json)
"$bin" add --type finding 'Other subsystem' --subject sender2.batch_size >/dev/null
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
for args in 'list --ready' 'list --type work'; do
    "$bin" $args >output 2>diagnostics
    test ! -s diagnostics
    test "$(cat output)" = "$work  [work       ]  Investigate batching · investigate · open"
done
printf '%s\n' "$work  [open work]" '  Title:            Investigate batching' '  Slug:             investigate' >header
for args in 'recall batching' 'show --handoff investigate' 'verify investigate' 'search --local batching --full' 'show investigate --explain'; do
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
for args in 'show normal --explain' 'recall sender.batch_size --limit 20' 'resolve sender.batch_size --when driver=2 --when lane=normal'; do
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
"$bin" finish "$("$bin" claim investigate)" >/dev/null
"$bin" list --type work --json | jq -e '.result == []' >/dev/null
"$bin" resolve "$subject" --when driver=1 --json | jq -e --arg old "$old" '.result | .value=="32" and .ids==[$old]' >/dev/null
"$bin" resolve "$subject" --when driver=2 --when lane=normal --json | jq -e --arg id "$default" '.result | .value=="16" and .ids==[$id] and .candidates[0].record.id==$id' >/dev/null
"$bin" recall "$subject" --when driver=2 --when lane=normal --limit 3 --json | jq -e --arg decision "$default" --arg why "$finding" --arg measurement "$obs" '
    .result | [.matches[].record.id] == [$decision, $why, $measurement] and .omitted == 4' >/dev/null
"$bin" resolve "$subject" --when driver=2 --json | jq -e '.result | .status=="unknown" and .value==null and .missing==["lane"]' >/dev/null
"$bin" recall "$subject" --when driver=2 --limit 1 --json | jq -e --arg id "$special" '
    .result | .matches[0].record.id==$id and (.resolution | .status=="unknown" and .value==null and .missing==["lane"])' >/dev/null
"$bin" recall --subject sender --json | jq -e '.result.resolution == null' >/dev/null
"$bin" recall "$subject" --when driver=2 | grep -Eq '^  Missing context: +lane$'
"$bin" resolve "$subject" --when driver=2 | grep -Eq '^  Missing context: +lane$'
"$bin" resolve "$subject" --when driver=3 --json | jq -e '.result | .status=="unknown" and .value==null' >/dev/null
"$bin" resolve "$subject" --when driver=2 --when lane=priority --json >resolved
jq -e --arg id "$special" '.result | .status=="resolved" and .ids==[$id] and .value=="4" and any(.candidates[]; .lifecycle=="overridden")' resolved >/dev/null
"$bin" recall "$subject" --when driver=2 --when lane=priority --json | jq -e --slurpfile r resolved --arg id "$default" '
    .result | .resolution == ($r[0].result | del(.candidates)) and any(.matches[]; .record.id==$id and .lifecycle=="overridden")' >/dev/null
"$bin" recall "$subject" --when driver=2 --when lane=priority --limit 1 --json | jq -e --arg id "$special" '
    .result | .resolution.value=="4" and .matches[0].record.id==$id' >/dev/null
for days in 7 11 12; do
    "$bin" resolve "$subject" --when driver=2 --when lane=priority --when cleanDays="$days" --when approval=operations --json | cmp - resolved
done
jq -e --arg rule "$recheck" '.result.candidates | map(select(.content.decision.recheck != null)) | length == 1 and .[0].content.decision == {value:"4", rationale:"Bound latency.", recheck:$rule}' resolved >/dev/null
for args in 'show priority' 'show priority --brief'; do
    "$bin" $args >output
    test "$(grep -Fc "$recheck" output)" = 1
    grep -A1 -Fx 'Reconsider when' output | grep -Fxq "  $recheck"
    grep -A1 -Fx 'Value' output | grep -Fxq '  4'
    grep -A1 -Fx 'Rationale' output | grep -Fxq '  Bound latency.'
done
for args in 'show priority --explain' 'recall --subject sender.batch_size' 'recall --brief --file priority.json' 'resolve sender.batch_size --when driver=2 --when lane=priority'; do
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
"$bin" show priority --explain --json >reasons
"$bin" recall "$subject" --when driver=2 --dependency driver=3 --json | jq -e --arg id "$obs" '.result.matches | any(.record.id==$id and .applicability=="matches" and .check.status=="changed")' >/dev/null
"$bin" show priority --explain --dependency driver=3 --json | jq -e --arg id "$obs" '.result.matches | any(.record.id==$id and .check.status=="changed")' >/dev/null
jq -e --arg w "$work" --arg obs "$obs" --arg f "$finding" --arg c "$constraint" --arg d "$default" --arg p "$special" '.result.matches | map(.record.id) | sort == ([$w,$obs,$f,$c,$d,$p] | sort)' reasons >/dev/null
"$bin" show investigate --explain --reverse --json | jq -e --arg id "$special" '.result.matches | any(.record.id==$id and .depth==4)' >/dev/null
"$bin" show priority --explain --depth 0 --json | jq -e '.result.matches|length==1' >/dev/null
"$bin" show priority --explain --limit 2 --json | jq -e '.result.omitted==4' >/dev/null
"$bin" edit replay --add-based-on priority >/dev/null
"$bin" show priority --explain --json | jq -e '.result.matches|length==6' >/dev/null
"$bin" edit replay --remove-based-on priority >/dev/null
"$bin" recall "$subject" --json >before
"$bin" show priority --explain --json >reasons
mv .lorebin/cache "$tmp/old-index"
: >.lorebin/cache
"$bin" recall "$subject" --json | cmp - before
"$bin" resolve "$subject" --when driver=2 --when lane=priority --json | cmp - resolved
"$bin" show priority --explain --json | cmp - reasons
mv .lorebin/cache "$tmp/blocked"
"$bin" sync >/dev/null
"$bin" recall "$subject" --json | cmp - before
"$bin" resolve "$subject" --when driver=2 --when lane=priority --json | cmp - resolved
"$bin" edit replay --metric ticks=345 --remove-metric rejected --when driver=3 --command 'node replay.cjs' >/dev/null
"$bin" show replay --json | jq -e '.result | .conditions==[{"name":"driver","value":"3"}] and .content.observation.metrics==[{"name":"ticks","value":345}]' >/dev/null
"$bin" query 'SELECT name,value FROM metrics' --json | jq -e '.result.rows==[["ticks",345]]' >/dev/null
"$bin" edit replay --remove-when driver >/dev/null
"$bin" show replay --json | jq -e '.result.conditions==[]' >/dev/null
"$bin" add --type finding 'Receipt duplicate' --slug receipts --evidence 'This passage exceeds a tiny budget and should stay out of JSON.' >/dev/null
"$bin" recall "Receipt duplicate" --max-bytes 18 --json | jq -e '.result.matches | length==1 and .[0].omitted_context and .[0].content.finding.evidence==null' >/dev/null
reject edit priority --remove-when lane
reject edit normal --subject other
reject edit normal --when driver=1
reject edit normal --when lane=priority
"$bin" show normal --json | jq -e '.result | .subject=="sender.batch_size" and .conditions==[{"name":"driver","value":"2"}]' >/dev/null
reject add bad --type decision --subject "$subject" --when driver=1 --overrides normal
reject add bad --type decision --subject other --when lane=priority --when driver=2 --overrides normal
reject add bad --type decision --subject "$subject" --when driver=2 --when lane=x --supersedes normal
reject add bad --type decision --subject "$subject" --constrained-by replay
reject add bad --type decision --overrides limit
reject add bad --type observation --rationale unexpected
reject add bad --type observation --metric value=1e9999
"$bin" doctor
region=$("$bin" add "Route to Paris" --type decision --subject transport.region --when environment=staging --value paris)
"$bin" resolve transport.region --when environment=staging --json | jq -e --arg id "$region" '.result | .ids==[$id] and .value=="paris"' >/dev/null
peer=$("$bin" add 'Another policy' --type decision --subject "$subject" --when driver=2 --when lane=priority --value 8 --overrides normal)
"$bin" recall --brief --file priority.json --limit 1 --json | jq -e --arg peer "$peer" '.result.matches[0].record.conflicts_with == $peer' >/dev/null
"$bin" search --local --file priority.json --limit 1 | grep -Fxq "Conflicts with $peer"
"$bin" show "$peer" --brief --json | jq -e --arg special "$special" '.result.record.conflicts_with == $special' >/dev/null
"$bin" show normal --brief --json | jq -e '.result.record.conflicts_with == null' >/dev/null
"$bin" resolve "$subject" --when driver=2 --when lane=priority --json | jq -e '.result | .status=="conflict" and .value==null and .ids==[]' >/dev/null
"$bin" recall "$subject" --when driver=2 --when lane=priority --limit 1 --json | jq -e --arg a "$special" --arg b "$peer" '
    .result | (.resolution | .status=="conflict" and .value==null and .ids==[]) and
    (.matches[0].record | [.id,.conflicts_with] | sort == ([$a,$b] | sort))' >/dev/null
if "$bin" doctor --json >issues; then exit 1; fi
jq -e '.result | length==1 and .[0].reason=="competing current decision"' issues >/dev/null
merged=$("$bin" add 'Approved reconciliation' --type decision --subject "$subject" --when driver=2 --when lane=priority --value 6 --overrides normal --supersedes "$peer" --supersedes priority)
"$bin" show "$merged" --brief --json | jq -e '.result.record.conflicts_with == null' >/dev/null
reject edit priority --add-supersedes "$merged"
reject edit "$merged" --when lane=normal
"$bin" resolve "$subject" --when driver=2 --when lane=priority --json | jq -e --arg rule "$recheck" '.result | .status=="resolved" and .value=="6" and all(.candidates[]; .content.decision.recheck != $rule or .lifecycle == "superseded")' >/dev/null
"$bin" resolve "$subject" --when driver=2 --when lane=normal | grep -q '^sender.batch_size  \[resolved\]        16$'
measured=$("$bin" add 'Canary comparison' --metric ticks=5720 --metric rejected=2007 --verified now --dependency driver=2 --file policy.json --scope 'Canary only.' --recheck 'Repeat after upgrades.' --message 'The smoke workload was smaller than the canary. The sender used the same driver for both traces. Detailed workload description.')
"$bin" show "$measured" --json | jq -e '.result.content.observation.metrics == [{"name":"ticks","value":5720},{"name":"rejected","value":2007}]' >/dev/null
choice=$("$bin" add 'Use the smaller batch' --based-on "$measured" --file policy.json --type decision --value 16 --message 'Require approval for changes.')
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
command=$("$bin" add 'Replay command' --command 'touch unexpected')
"$bin" show "$command" --json | jq -e '.result.content.observation.command == "touch unexpected"' >/dev/null
literal=$("$bin" add --type finding -- --metric)
"$bin" show "$literal" --json | jq -e '.result.content.finding.claim == "--metric"' >/dev/null
"$bin" doctor
test ! -e unexpected

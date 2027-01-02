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
reject add --type fact title --subject sender..size
reject add --type fact title --context driver
reject add --type fact title --context version=1 --context version=2
reject add title --type note --metric cost=nan
grep -Fq -- '--metric NAME=NUMBER' err
reject add title --type note --metric ticks=1 --metric ticks=2
grep -Fq 'Duplicate metric' err
reject add title --type fact --metric ticks=5720 --verified now --dependency driver=2
grep -Fq -- '--metric requires --type note' err
reject add title --type fact --data '[]'
reject add title --data '{"key":1,"key":2}'
reject add title --type task --type rule
reject add title --value 12
reject add title --type constraint
reject add title --when env=test
reject add title --type task --metric ticks=1
reject resolve sender --driver 1
reject resolve sender --context driver=1 --context driver=1
"$bin" list --records --all --json | jq -e '.result == []' >/dev/null
"$bin" resolve missing --json | jq -e '.result | .status=="unknown" and .data==null' >/dev/null

subject=sender.batch_size
work=$("$bin" add 'Investigate batching' --slug investigate --subject "$subject" --next 'Measure losses')
obs=$("$bin" add 'Canary replay' --type note --subject "$subject" --context driver=2 --command 'touch unexpected' --metric ticks=5720 --metric rejected=0 --slug replay --verified now --dependency driver=2)
"$bin" edit investigate --link replay >/dev/null
finding=$("$bin" add --type fact 'Large batches drop rows' --subject "$subject" --based-on replay --evidence 'See the canary.' --slug limit)
reject edit limit --data false
constraint=$("$bin" add 'No loss' --type fact --subject "$subject" --data '{"rejected":0}' --slug lossless)
old=$("$bin" add 'Old driver' --type rule --subject "$subject" --context driver=1 --data '{"limit":32}')
default=$("$bin" add 'Normal traffic' --type rule --subject "$subject" --context driver=2 --data '{"limit":16}' --based-on limit --constraint lossless --slug normal)
"$bin" edit replay --link limit >/dev/null
"$bin" edit normal --link limit >/dev/null
recheck='Review uniform batching after 11 consecutive clean days and operations approval.'
special=$("$bin" add 'Priority traffic' --type rule --subject "$subject" --context lane=priority --context driver=2 --data '{"limit":4}' --extends normal --slug priority --rationale "Bound latency." --recheck "$recheck" --file priority.json)
"$bin" add --type fact 'Other subsystem' --subject sender2.batch_size >/dev/null
"$bin" doctor
"$bin" recall --subject sender --limit 20 --json | jq -e '.result.matches | length == 7 and all(.subject == "sender.batch_size")' >/dev/null
"$bin" recall "$subject" --json | jq -e '.result.matches | map(.record.type) | unique == ["fact","note","rule","task"]' >/dev/null
"$bin" show replay --json | jq -e '.result.content | .execution.command == "touch unexpected" and .data.ticks == 5720' >/dev/null
"$bin" show limit --json | jq -e '.result.content.evidence == "See the canary."' >/dev/null
"$bin" show investigate --full --json | jq -e '.result.content.next == "Measure losses"' >/dev/null
"$bin" query 'SELECT path FROM subjects ORDER BY path' --json | jq -e '.result.rows == [["sender.batch_size"],["sender2.batch_size"]]' >/dev/null
"$bin" query "SELECT value FROM metrics WHERE name='ticks'" --json | jq -e '.result.rows == [[5720]]' >/dev/null
"$bin" query "SELECT value FROM properties JOIN records USING(doc) WHERE slug='normal' AND name='DATA'" --json | jq -e '.result.rows == [["{\"limit\":16}"]]' >/dev/null
"$bin" query "SELECT count(*) FROM conditions WHERE name='driver'" --json | jq -e '.result.rows == [[4]]' >/dev/null
for args in 'list --ready' 'list --type task'; do
    "$bin" $args >output 2>diagnostics
    test ! -s diagnostics
    test "$(cat output)" = "$work [task] Investigate batching · investigate"
done
printf '%s\n' "$work [open task] Investigate batching" '  Slug          investigate' >header
for args in 'recall batching' 'show investigate --evidence' 'recall --broad --local batching --full'; do
    "$bin" $args >output 2>diagnostics
    test ! -s diagnostics
    head -n 2 output | cmp - header
done
"$bin" recall --subject sender --limit 20 >output 2>diagnostics
test ! -s diagnostics
grep -A1 -Fx "$work [open task] Investigate batching" output | cmp - header
for args in 'context investigate' 'show investigate' 'show investigate --brief'; do
    "$bin" $args >output 2>diagnostics
    test ! -s diagnostics
    test "$(head -n 2 output)" = "$work [task] Investigate batching
Open · investigate"
    grep -A1 -Fx 'Next step' output | grep -Fxq '  Measure losses'
done
"$bin" show replay >output
grep -A1 -Fx 'Command' output | grep -Fxq '  touch unexpected'
grep -A1 -Fx 'Metrics' output | grep -Eq '^  rejected +0 +ticks +5720$'
test ! -e unexpected
"$bin" show limit | grep -A1 -Fx 'Evidence' | grep -Fxq '  See the canary.'
"$bin" show lossless | grep -A1 -Fx 'Data' | grep -Fxq '  {"rejected":0}'
"$bin" show normal >output
grep -A1 -Fx 'Based on' output | grep -Fxq "  $finding"
grep -A1 -Fx 'Assumes' output | grep -Fxq "  $constraint (constraint)"
"$bin" tree priority --relation extends --depth 1 --json | jq -e --arg id "$default" '
    .result.matches | length == 2 and .[1].record.id == $id and .[1].via.relation == "extends"' >/dev/null
for args in 'recall sender.batch_size --limit 20' 'resolve sender.batch_size --context driver=2 --context lane=normal'; do
    "$bin" $args >output
    grep -Fxq "  Based on      $finding" output
    grep -Fxq "  Assumes       $constraint (constraint)" output
done
"$bin" recall --broad --local batching --full >output
test "$(grep -Ec '^  Passage +Investigate batching$' output)" = 0
"$bin" recall --broad --local batching --limit 1 >output
grep -Fxq "$work [open task] Investigate batching" output
grep -Fxq '  Slug          investigate' output
test "$(grep -Fc 'Investigate batching' output)" = 1
"$bin" finish "$("$bin" claim investigate)" >/dev/null
"$bin" list --type task --json | jq -e '.result == []' >/dev/null
"$bin" resolve "$subject" --context driver=1 --json | jq -e --arg old "$old" '.result | .data.limit==32 and .ids==[$old]' >/dev/null
"$bin" resolve "$subject" --context driver=2 --context lane=normal --json | jq -e --arg id "$default" '.result | .data.limit==16 and .ids==[$id] and .candidates[0].record.id==$id' >/dev/null
"$bin" recall "$subject" --context driver=2 --context lane=normal --limit 4 --json | jq -e --arg decision "$default" --arg why "$finding" --arg constraint "$constraint" --arg measurement "$obs" '
    .result | [.matches[].record.id] == [$decision, $why, $constraint, $measurement] and .omitted == 3' >/dev/null
"$bin" resolve "$subject" --context driver=2 --json | jq -e '.result | .status=="unknown" and .data==null and .missing==["lane"]' >/dev/null
"$bin" recall "$subject" --context driver=2 --limit 1 --json | jq -e --arg id "$special" '
    .result | .matches[0].record.id==$id and (.resolution | .status=="unknown" and .data==null and .missing==["lane"])' >/dev/null
"$bin" recall --subject sender --json | jq -e '.result.resolution == null' >/dev/null
"$bin" recall "$subject" --context driver=2 | grep -Eq '^  Missing +lane$'
"$bin" resolve "$subject" --context driver=2 | grep -Eq '^  Missing +lane$'
"$bin" resolve "$subject" --context driver=3 --json | jq -e '.result | .status=="unknown" and .data==null' >/dev/null
"$bin" resolve "$subject" --context driver=2 --context lane=priority --json >resolved
jq -e --arg id "$special" '.result | .status=="resolved" and .ids==[$id] and .data.limit==4 and any(.candidates[]; .lifecycle=="overridden")' resolved >/dev/null
"$bin" recall "$subject" --context driver=2 --context lane=priority --json | jq -e --slurpfile r resolved --arg id "$default" '
    .result | .resolution == ($r[0].result | del(.candidates)) and any(.matches[]; .record.id==$id and .lifecycle=="overridden")' >/dev/null
"$bin" recall "$subject" --context driver=2 --context lane=priority --limit 1 --json | jq -e --arg id "$special" '
    .result | .resolution.data.limit==4 and .matches[0].record.id==$id' >/dev/null
for days in 7 11 12; do
    "$bin" resolve "$subject" --context driver=2 --context lane=priority --context cleanDays="$days" --context approval=operations --json | cmp - resolved
done
jq -e --arg rule "$recheck" '.result.candidates | map(select(.content.recheck != null)) | length == 1 and (.[0].content | .data.limit==4 and .rationale=="Bound latency." and .recheck==$rule)' resolved >/dev/null
for args in 'show priority' 'show priority --brief'; do
    "$bin" $args >output
    test "$(grep -Fc "$recheck" output)" = 1
    grep -A1 -Fx 'Recheck' output | grep -Fxq "  $recheck"
    grep -A1 -Fx 'Data' output | grep -Fxq '  {"limit":4}'
    grep -A1 -Fx 'Rationale' output | grep -Fxq '  Bound latency.'
done
"$bin" tree normal --relation extends --depth 1 --json | jq -e --arg id "$special" --arg rule "$recheck" '
    .result.matches | any(.record.id == $id and .depth == 1 and .content.recheck == $rule)' >/dev/null
for args in 'recall --subject sender.batch_size' 'recall --brief --file priority.json' 'resolve sender.batch_size --context driver=2 --context lane=priority'; do
    "$bin" $args >output
    test "$(grep -Fc "$recheck" output)" = 1
    grep -Fxq "  Recheck       $recheck" output
    grep -Fxq '  Data          {"limit":4}' output
    grep -Fxq '  Rationale     Bound latency.' output
done
"$bin" show priority --brief --json | jq -e --arg rule "$recheck" '.result | .summary == "" and .content.recheck == $rule and .content.data.limit == 4 and (.conditions | length) == 2' >/dev/null
"$bin" recall --brief --file priority.json --json | jq -e --arg rule "$recheck" '.result.matches[0] | .content.recheck == $rule and (.omitted_context | not) and all(.passages[]; .text != $rule)' >/dev/null
"$bin" recall --file priority.json --max-bytes 16 --json | jq -e '.result.matches[0] | .omitted_context and .content.recheck == null and .content.data.limit == 4' >/dev/null
"$bin" recall --file priority.json --max-bytes 16 | grep -q 'More context'
"$bin" tree priority --depth 4 --json >reasons
"$bin" recall "$subject" --context driver=2 --dependency driver=3 --json | jq -e --arg id "$obs" '.result.matches | any(.record.id==$id and .applicability=="matches" and .check.status=="changed")' >/dev/null
"$bin" tree priority --depth 4 --dependency driver=3 --json | jq -e --arg id "$obs" '.result.matches | any(.record.id==$id and .check.status=="changed")' >/dev/null
jq -e --arg w "$work" --arg obs "$obs" --arg f "$finding" --arg c "$constraint" --arg d "$default" --arg p "$special" '.result.matches | map(.record.id) | sort == ([$w,$obs,$f,$c,$d,$p] | sort)' reasons >/dev/null
"$bin" tree investigate --depth 4 --json | jq -e --arg id "$special" '.result.matches | any(.record.id==$id and .depth==4)' >/dev/null
"$bin" tree priority --depth 0 --json | jq -e '.result.matches|length==1' >/dev/null
"$bin" tree priority --depth 4 --limit 2 --json | jq -e '.result.omitted==4' >/dev/null
"$bin" edit replay --link priority >/dev/null
"$bin" tree priority --depth 4 --json | jq -e '.result.matches|length==6' >/dev/null
"$bin" edit replay --unlink priority >/dev/null
"$bin" recall "$subject" --json >before
"$bin" tree priority --depth 4 --json >reasons
mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/old-index"
mkdir "$XDG_DATA_HOME/lorebin/index.sqlite"
"$bin" recall "$subject" --json | cmp - before
"$bin" resolve "$subject" --context driver=2 --context lane=priority --json | cmp - resolved
"$bin" tree priority --depth 4 --json | cmp - reasons
mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$tmp/blocked"
"$bin" sync >/dev/null
"$bin" recall "$subject" --json | cmp - before
"$bin" resolve "$subject" --context driver=2 --context lane=priority --json | cmp - resolved
"$bin" edit replay --data '{"ticks":345}' --context driver=3 --command 'node replay.cjs' >/dev/null
"$bin" show replay --json | jq -e '.result | .conditions==[{"name":"driver","value":"3"}] and .content.data=={"ticks":345}' >/dev/null
"$bin" query 'SELECT name,value FROM metrics' --json | jq -e '.result.rows==[["ticks",345]]' >/dev/null
"$bin" edit replay --remove-context driver >/dev/null
"$bin" show replay --json | jq -e '.result.conditions==[]' >/dev/null
"$bin" add --type fact 'Receipt duplicate' --slug receipts --evidence 'This passage exceeds a tiny budget and should stay out of JSON.' >/dev/null
"$bin" recall "Receipt duplicate" --max-bytes 18 --json | jq -e '.result.matches | length==1 and .[0].omitted_context and .[0].content.evidence==null' >/dev/null
reject add bad --type rule --subject "$subject" --context driver=2 --context lane=x --supersedes normal
reject add bad --type rule --subject "$subject" --constraint replay
reject add bad --type rule --extends limit
reject add bad --type note --data null
reject add bad --type note --metric value=1e9999
latency=$("$bin" add 'Latency sample' --metric latency=42 --unit ms)
"$bin" show "$latency" --brief | grep -Fxq 'latency=42ms'
"$bin" edit "$latency" --data '{"latency":{"value":42,"unit":"ms","samples":7}}' >/dev/null
"$bin" show "$latency" | grep -Fq '"samples":7'
"$bin" doctor
region=$("$bin" add "Route to Paris" --type rule --subject transport.region --context environment=staging --data '{"region":"paris"}')
"$bin" resolve transport.region --context environment=staging --json | jq -e --arg id "$region" '.result | .ids==[$id] and .data.region=="paris"' >/dev/null
peer=$("$bin" add 'Another policy' --type rule --subject "$subject" --context driver=2 --context lane=priority --data '{"limit":8}' --extends normal)
"$bin" recall --brief --file priority.json --limit 1 --json | jq -e --arg peer "$peer" '.result.matches[0].record.conflicts_with == $peer' >/dev/null
"$bin" recall --broad --local --file priority.json --limit 1 | grep -Fxq "  Conflicts with $peer"
"$bin" show "$peer" --brief --json | jq -e --arg special "$special" '.result.record.conflicts_with == $special' >/dev/null
"$bin" show normal --brief --json | jq -e '.result.record.conflicts_with == null' >/dev/null
"$bin" resolve "$subject" --context driver=2 --context lane=priority --json | jq -e '.result | .status=="conflict" and .data==null and .ids==[]' >/dev/null
"$bin" recall "$subject" --context driver=2 --context lane=priority --limit 1 --json | jq -e --arg a "$special" --arg b "$peer" '
    .result | (.resolution | .status=="conflict" and .data==null and .ids==[]) and
    (.matches[0].record | [.id,.conflicts_with] | sort == ([$a,$b] | sort))' >/dev/null
if "$bin" doctor --json >issues; then exit 1; fi
jq -e '.result.findings | map(select(.level=="fix")) | length==1 and .[0].reason=="competing current rule"' issues >/dev/null
merged=$("$bin" add 'Approved reconciliation' --type rule --subject "$subject" --context driver=2 --context lane=priority --data '{"limit":6}' --extends normal --supersedes "$peer" --supersedes priority)
"$bin" show "$merged" --brief --json | jq -e '.result.record.conflicts_with == null' >/dev/null
reject edit priority --supersedes "$merged"
reject edit "$merged" --context lane=normal
"$bin" resolve "$subject" --context driver=2 --context lane=priority --json | jq -e --arg rule "$recheck" '.result | .status=="resolved" and .data.limit==6 and all(.candidates[]; .content.recheck != $rule or .lifecycle == "superseded")' >/dev/null
"$bin" resolve "$subject" --context driver=2 --context lane=normal | grep -q '^sender.batch_size \[resolved\] {"limit":16}$'
measured=$("$bin" add 'Canary comparison' --metric ticks=5720 --metric rejected=2007 --verified now --dependency driver=2 --file policy.json --scope 'Canary only.' --recheck 'Repeat after upgrades.' --message 'The smoke workload was smaller than the canary. The sender used the same driver for both traces. Detailed workload description.')
"$bin" show "$measured" --json | jq -e '.result.content.data == {"ticks":5720,"rejected":2007}' >/dev/null
choice=$("$bin" add 'Use the smaller batch' --based-on "$measured" --file policy.json --type rule --data '{"limit":16}' --message 'Require approval for changes.')
"$bin" recall --file policy.json --dependency driver=3 >expanded
grep -Fq 'Detailed workload description.' expanded
"$bin" recall --brief --file policy.json --dependency driver=3 >compact
test "$(wc -c <compact)" -lt "$(wc -c <expanded)"
grep -Fxq '  Metrics       rejected=2007 ticks=5720' compact
grep -Fq 'driver 2 -> 3' compact
grep -Fq 'Require approval for changes.' compact
grep -Fxq "  Based on      $measured" compact
"$bin" recall --brief --file policy.json --dependency driver=3 --json >compact.json
jq -e --arg id "$measured" --arg choice "$choice" '
    .result.matches |
    any(.record.id == $choice and .sources == [$id] and .content.data.limit == 16) and
    any(.record.id == $id and .check.status == "changed" and
        .content.data.ticks == 5720 and
        (.passages[0].text | startswith("The smoke workload") and endswith(" ...") and (utf8bytelength <= 100)) and
        [.passages[1:][].text] == ["Canary only.", "Repeat after upgrades."])
' compact.json >/dev/null
"$bin" recall --brief 'Canary comparison' --max-bytes 1 --json | jq -e '.result.matches == []' >/dev/null
reject recall --brief --line policy.json:1
reject recall --brief --subject "$subject"
command=$("$bin" add 'Replay command' --command 'touch unexpected')
"$bin" show "$command" --json | jq -e '.result.content.execution.command == "touch unexpected"' >/dev/null
literal=$("$bin" add --type fact -- --metric)
"$bin" show "$literal" --json | jq -e '.result.record.title == "--metric"' >/dev/null
"$bin" doctor
test ! -e unexpected

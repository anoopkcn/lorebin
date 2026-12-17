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
reject new title
reject ls
reject list --current
reject remember title --type note
reject remember title --type task
reject remember title --subject sender..size
reject remember title --when driver
reject remember title --when version=1 --when version=2
reject remember title --type observation --metric cost=nan
reject remember title --type observation --metric ticks=1 --metric ticks=2
reject remember title --type decision --metric ticks=1
reject remember title --command 'touch unexpected'
reject remember title --type work
reject add title --value 12
reject resolve sender --when driver=1 --driver 1
"$bin" list --all --json | jq -e '.result == []' >/dev/null
"$bin" resolve missing --json | jq -e '.result | .status=="unknown" and .value==null' >/dev/null

subject=sender.batch_size
work=$("$bin" add 'Investigate batching' --slug investigate --subject "$subject" --next 'Measure losses')
obs=$("$bin" remember 'Canary replay' --type observation --subject "$subject" --when driver=2 --command 'touch unexpected' --metric ticks=5720 --metric rejected=0 --slug replay --verified now --dependency driver=2)
test ! -e unexpected
"$bin" edit investigate --add-produces replay >/dev/null
finding=$("$bin" remember 'Large batches drop rows' --subject "$subject" --based-on replay --evidence 'See the canary.' --slug limit)
constraint=$("$bin" remember 'No loss' --type constraint --subject "$subject" --value 'rejected=0' --slug lossless)
old=$("$bin" remember 'Old driver' --type decision --subject "$subject" --when driver=1 --value 32)
default=$("$bin" remember 'Normal traffic' --type decision --subject "$subject" --when driver=2 --value 16 --based-on limit --constrained-by lossless --slug normal)
special=$("$bin" remember 'Priority traffic' --type decision --subject "$subject" --when lane=priority --when driver=2 --value 4 --overrides normal --slug priority --rationale "Bound latency.")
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
for args in 'list --type work' resume 'resume investigate' 'show investigate' 'show investigate --brief' 'verify investigate' 'recall batching' 'search --local batching' 'explain investigate'; do
    "$bin" $args >output 2>diagnostics
    test ! -s diagnostics
    head -n 2 output | cmp - header
done
for args in 'show normal' 'explain normal' 'recall sender.batch_size --limit 20' 'resolve sender.batch_size --driver 2 --lane normal'; do
    "$bin" $args >output
    grep -Fxq "  Based on:         $finding" output
    grep -Fxq "  Constrained by:   $constraint" output
done
"$bin" search --local batching >output
test "$(grep -Fc 'Passage:          Investigate batching' output)" = 0
reject edit investigate --status closed
"$bin" done investigate >/dev/null
"$bin" resume --json | jq -e '.result == []' >/dev/null
"$bin" resolve "$subject" --driver 1 --json | jq -e --arg old "$old" '.result | .value=="32" and .ids==[$old]' >/dev/null
"$bin" resolve "$subject" --driver 2 --lane normal --json | jq -e --arg id "$default" '.result | .value=="16" and .ids==[$id]' >/dev/null
"$bin" resolve "$subject" --driver 2 --json | jq -e '.result | .status=="unknown" and .value==null' >/dev/null
"$bin" resolve "$subject" --driver 3 --json | jq -e '.result | .status=="unknown" and .value==null' >/dev/null
"$bin" resolve "$subject" --when driver=2 --when lane=priority --json >resolved
jq -e --arg id "$special" '.result | .status=="resolved" and .ids==[$id] and .value=="4" and any(.candidates[]; .lifecycle=="overridden")' resolved >/dev/null
"$bin" explain priority --json >reasons
"$bin" explain priority | grep -q 'Bound latency.'
"$bin" recall "$subject" --when driver=2 --dependency driver=3 --json | jq -e --arg id "$obs" '.result.matches | any(.record.id==$id and .applicability=="matches" and .check.status=="changed")' >/dev/null
"$bin" explain priority --dependency driver=3 --json | jq -e --arg id "$obs" '.result.matches | any(.record.id==$id and .check.status=="changed")' >/dev/null
jq -e --arg w "$work" --arg obs "$obs" --arg f "$finding" --arg c "$constraint" --arg d "$default" --arg p "$special" '.result.matches | map(.record.id) | sort == ([$w,$obs,$f,$c,$d,$p] | sort)' reasons >/dev/null
"$bin" explain investigate --reverse --json | jq -e --arg id "$special" '.result.matches | any(.record.id==$id and .depth==4)' >/dev/null
"$bin" explain priority --depth 0 --json | jq -e '.result.matches|length==1' >/dev/null
"$bin" explain priority --limit 2 --json | jq -e '.result.omitted==4' >/dev/null
"$bin" edit replay --add-based-on priority >/dev/null
"$bin" explain priority --json | jq -e '.result.matches|length==6' >/dev/null
"$bin" edit replay --remove-based-on priority >/dev/null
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
"$bin" edit replay --metric ticks=345 --remove-metric rejected --when driver=3 --command 'node replay.cjs' >/dev/null
"$bin" show replay --json | jq -e '.result | .conditions==[{"name":"driver","value":"3"}] and .content.observation.metrics==[{"name":"ticks","value":345}]' >/dev/null
"$bin" query 'SELECT name,value FROM metrics' --json | jq -e '.result.rows==[["ticks",345]]' >/dev/null
"$bin" edit replay --remove-when driver >/dev/null
"$bin" show replay --json | jq -e '.result.conditions==[]' >/dev/null
"$bin" remember 'Receipt duplicate' --slug receipts --evidence 'This passage exceeds a tiny budget and should stay out of JSON.' >/dev/null
"$bin" recall "Receipt duplicate" --max-bytes 18 --json | jq -e '.result.matches | length==1 and .[0].omitted_context and .[0].content.finding.evidence==null' >/dev/null
reject edit priority --remove-when lane
reject edit normal --subject other
reject show normal --evidence
reject edit normal --when driver=1
reject edit normal --when lane=priority
"$bin" show normal --json | jq -e '.result | .subject=="sender.batch_size" and .conditions==[{"name":"driver","value":"2"}]' >/dev/null
reject remember bad --type decision --subject "$subject" --when driver=1 --overrides normal
reject remember bad --type decision --subject other --when lane=priority --when driver=2 --overrides normal
reject remember bad --type decision --subject "$subject" --when driver=2 --when lane=x --supersedes normal
reject remember bad --type decision --subject "$subject" --constrained-by replay
reject remember bad --type decision --overrides limit
reject remember bad --type observation --value 7
reject remember bad --type observation --rationale unexpected
reject remember bad --type observation --metric value=1e9999
"$bin" doctor
region=$("$bin" remember "Route to Paris" --type decision --subject transport.region --when environment=staging --value paris)
"$bin" resolve transport.region --environment staging --json | jq -e --arg id "$region" '.result | .ids==[$id] and .value=="paris"' >/dev/null
peer=$("$bin" remember 'Another policy' --type decision --subject "$subject" --when driver=2 --when lane=priority --value 8 --overrides normal)
"$bin" resolve "$subject" --driver 2 --lane priority --json | jq -e '.result | .status=="conflict" and .value==null and .ids==[]' >/dev/null
if "$bin" doctor --json >issues; then exit 1; fi
jq -e '.result | length==1 and .[0].reason=="competing current decision"' issues >/dev/null
merged=$("$bin" remember 'Approved reconciliation' --type decision --subject "$subject" --when driver=2 --when lane=priority --value 6 --overrides normal --supersedes "$peer" --supersedes priority)
reject edit priority --add-supersedes "$merged"
reject edit "$merged" --when lane=normal
"$bin" resolve "$subject" --driver 2 --lane priority --json | jq -e '.result | .status=="resolved" and .value=="6"' >/dev/null
"$bin" resolve "$subject" --driver 2 --lane normal | grep -q '^sender.batch_size  \[resolved\]        16$'
"$bin" doctor
test ! -e unexpected

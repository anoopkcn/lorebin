set -eu
. "$(dirname "$0")/fixture.sh"
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_DATA_HOME="$tmp/data" GIT_CONFIG_NOSYSTEM=1 LC_ALL=C
mkdir "$HOME"
git init -q "$tmp/project"
cd "$tmp/project"
git config user.name Tester
git config user.email test@example.org
git config commit.gpgsign false
git config core.autocrlf false

reject() {
    expected=$1
    shift
    code=0
    "$bin" "$@" >"$tmp/out" 2>"$tmp/error" || code=$?
    test "$code" = "$expected"
    test ! -s "$tmp/out"
}

"$bin" project --init >/dev/null
printf 'max_attempts = 3\n' >settings
printf '3\n' >limit
git add settings limit .lorebin
git commit -qm 'Set the initial retry limit'

(
    mkdir "$tmp/expand"
    cd "$tmp/expand"
    "$bin" project --init >/dev/null
    "$bin" recall --expand violet --json | jq -e '.result | .empty_store and (has("leads") | not)' >/dev/null
    for flag in --expand --broad --full --titles --connected; do
        reject 2 recall --expand violet "$flag"
    done
    reject 2 recall --expand violet --type note
    reject 2 recall --expand violet --tag report
    reject 2 recall --expand --file settings
    reject 2 recall --expand --subject settings
    reject 2 recall --expand --similar violet
    seed=$("$bin" add 'Violet incident' --type fact --message 'Amber turbine valves stuck.')
    lead=$("$bin" add 'Inspection log' --type note --message 'Amber turbine readings were high.')
    "$bin" add 'Unrelated' --type fact --message 'Turbine blades arrived.' >/dev/null
    old=$("$bin" add 'Amber turbine valves' --type note)
    "$bin" add 'Correction' --type note --supersedes "$old" >/dev/null
    "$bin" recall violet --json >plain
    jq -e '.result | (has("leads") | not) and (has("linked") | not)' plain >/dev/null
    "$bin" recall violet --expand --json >expanded
    jq -e --slurpfile plain plain --arg seed "$seed" --arg lead "$lead" '
        del(.result.leads)==$plain[0] and (.result.leads | length==1 and
        .[0].record.id==$lead and .[0].seed==$seed and .[0].terms==["Amber","turbine"] and
        .[0].passage.text=="Amber turbine readings were high." and (.[0]|has("via")|not))' expanded >/dev/null
    "$bin" recall --local --expand violet >text
    grep -Fq "Words from $seed (Amber, turbine)" text
    "$bin" recall --expand --brief violet --json | jq -e '.result.leads[0] | .record.id and .passage==null' >/dev/null
    "$bin" recall --expand --max-bytes 27 violet --json | jq -e '.result.leads[0] | .record.id and .passage==null' >/dev/null
    "$bin" recall --expand --max-bytes 1 violet --json | jq -e '.result | .matches==[] and (has("leads")|not)' >/dev/null
    mv .lorebin/cache "$tmp/expand-cache"
    "$bin" --read-only recall --expand violet --json | cmp - expanded
    test ! -e .lorebin/cache
    "$bin" sync >/dev/null
    "$bin" edit "$lead" --link "$seed" >/dev/null
    "$bin" recall --expand violet --limit 1 --json | jq -e --arg id "$lead" '
        .result | .linked[0].record.id==$id and (has("leads")|not)' >/dev/null
    for name in north east south west; do
        "$bin" add "$name" --type note --message 'Amber turbine warning.' >/dev/null
    done
    "$bin" recall --expand violet --limit 1 --json | jq -e '
        .result | (.matches|length)==1 and (.linked|length)==1 and (.leads|length)==2 and
        ([.matches[],.linked[],.leads[]] | map(.record.id) | unique | length)==4' >/dev/null
)

"$bin" recall missing --json | jq -e '.version == 4 and (.result | .empty_store and .matches == [] and .omitted == 0)' >/dev/null
"$bin" recall --file settings | grep -q 'No recorded engineering memory'
"$bin" recall --line settings:1 --json | jq -e '.result.empty_store' >/dev/null
"$bin" list --type task | grep -q 'No unfinished work'
reject 2 recall
reject 2 recall --file ../settings
reject 2 recall --line settings:1 --subject sender
reject 2 recall --line settings:1 --context version=2
reject 2 recall --line settings:1 --file settings
reject 2 doctor --now
reject 2 add --type fact elsewhere --file ../settings
reject 2 add --type finding broken --next later
reject 2 add broken --type decision --evidence report
reject 2 add --type fact broken --scope X --scope Y
reject 2 add --type fact broken --input settings
reject 2 show missing --evidence --input settings
test -z "$("$bin" list --records --all)"

finding=$("$bin" add --type fact 'Third attempt recovered uploads' --slug yield --file ./settings \
    --message 'The max_attempts setting allowed 89 of 141 uploads to recover.' \
    --scope 'During the December incident.' --evidence 'Counted replies in the export.' \
    --recheck 'Measure again after retry changes.' --verified now --input settings --dependency sender=1)
reject 4 add --type fact 'Third attempt recovered uploads' --unique
reject 2 show --handoff yield
"$bin" show yield --full | grep -q '^- TYPE: fact$'
"$bin" recall --file settings --dependency sender=1 --json | jq -e --arg id "$finding" '
    .result | (.empty_store | not) and .matches[0].record.id == $id and
    (.matches[0] | .kind == "fact" and .check.status == "unchanged" and
    (.passages | map(.heading) == ["","Applicability","Recheck","Evidence"]) and
    (.passages[0].text | contains("89 of 141")))
' >/dev/null
"$bin" recall December --json | jq -e '.result.matches[0].check | .status == "unknown" and (.unknown | contains("sender"))' >/dev/null
"$bin" recall December --max-bytes 70 --json | jq -e '
    .result.matches[0] | .omitted_context and (.passages[0].text | contains("89 of 141")) and
    ([.passages[] | (.text | utf8bytelength) + (.heading | utf8bytelength)] | add <= 70)
' >/dev/null
"$bin" recall December --max-bytes 70 | grep -q 'More context'
"$bin" recall December --dependency sender=2 | grep -Fq 'sender 1 -> 2'
"$bin" recall uploads --max-bytes 1 --json | jq -e '.result | (.empty_store | not) and .matches == [] and .omitted == 1' >/dev/null
"$bin" recall unrelated --json | jq -e '.result | (.empty_store | not) and .matches == [] and .omitted == 0' >/dev/null
"$bin" recall unrelated | grep -q 'No relevant engineering memory'
"$bin" recall --line settings:1 --dependency sender=1 --json | jq -e --arg id "$finding" '
    .result.matches[0] | .record.id == $id and .git == null and .check.status == "unchanged" and
    .kind == "fact" and (.passages | any(.heading == "Applicability"))
' >/dev/null
"$bin" show yield --evidence --json | jq -e '.result.unknown | any(.name == "sender")' >/dev/null
revision=$("$bin" show yield --json | jq -r .result.record.revision)
"$bin" timeline yield --verify --input settings --revision "$revision" >/dev/null
reject 5 timeline yield --verify --input settings --revision "$revision"
"$bin" show yield --full --json | jq -e '.result.checks | length == 2' >/dev/null

old=$("$bin" add 'Retain the third upload attempt' --type rule --source yield --slug original)
new=$("$bin" add 'Allow two tries' --type rule --supersedes original --source yield --slug replacement)
"$bin" recall retain --json | jq -e --arg old "$old" --arg new "$new" --arg finding "$finding" '
    .result.matches | .[0].record.id == $new and .[0].sources == [$finding] and
    any(.record.id == $old and .superseded_by == [$new]) and
    any(.record.id == $finding and (.passages[0].text | contains("89 of 141")))
' >/dev/null
"$bin" recall retain >"$tmp/recalled"
grep -Fxq "  Superseded by:    $new" "$tmp/recalled"
grep -Fxq "  Source:           $finding" "$tmp/recalled"
grep -Fq "  Path:             .lorebin/records/$new/RECORD.md:" "$tmp/recalled"
"$bin" recall --broad retain --local --json | jq -e --arg old "$old" '.result.matches | all(.record.id != $old)' >/dev/null
other=$("$bin" add 'Try once' --type rule --supersedes original)
"$bin" recall retain --json | jq -e --arg new "$new" --arg other "$other" '
    .result.matches | any(.record.id == $new and .record.conflicts_with == $other) and
    any(.record.id == $other and .record.conflicts_with == $new)
' >/dev/null
merged=$("$bin" add 'Use the negotiated limit' --type rule --supersedes "$other" --supersedes "$new" --source yield)
"$bin" recall retain --limit 1 --json | jq -e --arg id "$merged" '
    .result.matches | length == 1 and .[0].record.id == $id and .[0].record.conflicts_with == null
' >/dev/null
mixed=$("$bin" add 'Use four tries' --type fact --message 'There were 23 recoveries in the earlier rollout.')
latest=$("$bin" add --type fact 'Follow the new retry limit' --supersedes "$mixed")
"$bin" recall recoveries --json | jq -e --arg latest "$latest" '
    .result.matches | .[0].record.id == $latest and
    any(.superseded_by == [$latest] and (.passages[0].text | contains("23 recoveries")))
' >/dev/null

prerequisite=$("$bin" add 'Get the report')
work=$("$bin" add 'Retry investigation' --slug retry --requires "$prerequisite" --next 'Replay a timeout.')
"$bin" edit retry --append Attempts --message 'Purging the cache failed.' >/dev/null
"$bin" edit retry --append Findings --message 'Only timeouts reproduced.' >/dev/null
"$bin" list --type task --json | jq -e --arg work "$work" 'any(.result[]; .id == $work)' >/dev/null
"$bin" show --handoff retry --json | jq -e --arg prerequisite "$prerequisite" '
    .result | .unresolved == [$prerequisite] and .attempts == "Purging the cache failed." and
    .progress == "Only timeouts reproduced." and .next_step == "Replay a timeout."
' >/dev/null
"$bin" show --handoff retry | grep -q 'Purging the cache failed.'
"$bin" finish "$("$bin" claim "$prerequisite")" >/dev/null
"$bin" finish "$("$bin" claim retry)" >/dev/null
reject 2 show --handoff retry
"$bin" list --type task --json | jq -e --arg work "$work" 'all(.result[]; .id != $work)' >/dev/null

probe='The earlier probe at 32 rejected 2007 rows.'
outcome='Smoke passed with rejected=0 and smoke=345.'
rollout=$("$bin" add 'Deploy the gateway' --message "$probe" --file gateway)
"$bin" finish "$("$bin" claim "$rollout")" --message "$outcome" >/dev/null
for query in 'earlier rejected' 'rejected row count'; do
    "$bin" recall "$query" --limit 1 --json | jq -e --arg id "$rollout" --arg probe "$probe" --arg outcome "$outcome" '
        .result.matches[0] | .record.id == $id and (.omitted_context | not) and
        [.passages[].text] == [$probe, $outcome] and [.passages[].heading] == ["", "Resolution"] and
        .passages[0].line < .passages[1].line
    ' >/dev/null
done
"$bin" recall 'earlier rejected' >"$tmp/handoff"
grep -Fq "Task:             $probe" "$tmp/handoff"
grep -Fq "Resolution:       $outcome" "$tmp/handoff"
for query in 'rejected' 'smoke rejected'; do
    "$bin" recall "$query" --json | jq -e --arg probe "$probe" --arg outcome "$outcome" '
        .result.matches[0].passages | map(.text) == [$outcome, $probe]
    ' >/dev/null
done
"$bin" recall 'earlier rejected' --max-bytes "${#probe}" --json | jq -e --arg probe "$probe" '
    .result.matches[0] | .omitted_context and [.passages[].text] == [$probe]
' >/dev/null
"$bin" recall --file gateway --json | jq -e --arg outcome "$outcome" '
    .result.matches[0].passages | map(.text) == [$outcome]
' >/dev/null
"$bin" recall 'earlier rejected' --brief --json | jq -e --arg probe "$probe" '
    .result.matches[0].passages | map(.text) == [$probe]
' >/dev/null

"$bin" add --type fact 'Packet loss' --scope 'Lab only.' --message 'Packet packet packet.

Packet loss reached 12 percent.

The router dropped frames.' >/dev/null
"$bin" recall 'packet loss router' --json | jq -e '
    [.result.matches[0].passages[].text] == ["Packet loss reached 12 percent.", "The router dropped frames.", "Lab only."]
' >/dev/null
"$bin" recall 'packet loss router' --max-bytes 60 --json | jq -e '
    .result.matches[0] | .omitted_context and [.passages[].text] == ["Packet loss reached 12 percent.", "Lab only."]
' >/dev/null
"$bin" recall 'packet loss' --json | jq -e '
    .result.matches[0] | (.omitted_context | not) and [.passages[].text] == ["Packet loss reached 12 percent.", "Lab only."]
' >/dev/null
"$bin" doctor

file_only=$("$bin" add --type fact 'Retry cap' --file limit --message 'Measure failures before lowering the cap.' --verified now --input limit)
git add .lorebin
git commit -qm 'Record the incident'
git clone -q --no-local . "$tmp/fresh"
cd "$tmp/fresh"
export XDG_DATA_HOME="$tmp/fresh-data"
"$bin" sync >/dev/null
"$bin" recall retain --json | jq -e --arg id "$merged" '.result.matches[0].record.id == $id' >/dev/null
printf 'max_attempts = 2\n' >settings
"$bin" recall --file settings --json | jq -e '.result.matches[0].check.status == "changed"' >/dev/null
"$bin" recall --line settings:1 | grep -q 'settings (changed since check)'
"$bin" review --diff --json >"$tmp/review"
jq -e --arg id "$finding" '.result | .mode == "diff" and any(.warnings[]; .id == $id) and any(.matches[]; .check.status == "changed")' "$tmp/review" >/dev/null
git add settings
printf 'max_attempts = 3\n' >settings
"$bin" review --staged --json | jq -e --arg id "$finding" '.result | .mode == "staged" and any(.warnings[]; .id == $id)' >/dev/null
printf '2\n' >limit
"$bin" review --diff --json | jq -e --arg id "$file_only" '
    .result | any(.matches[]; .record.id == $id and .file == "limit" and .identifier == null) and any(.warnings[]; .id == $id)
' >/dev/null
git diff --exit-code -- .lorebin
git diff --cached --exit-code -- .lorebin
test -z "$("$bin" list --inbox --status pending)"
test -z "$("$bin" list --outbox)"

reject 2 add
reject 2 add "Change kind" --type work --next action
reject 2 finish
reject 3 claim no-such-task
"$bin" add "Fix the retry logic" --slug retry-fix --subject sender.retries --based-on yield --file settings --next "Replay one failure." --json >added
fix=$(jq -er '.result | select(.type=="task" and .status=="OPEN") | .id' added)
rev=$(jq -er '.result.revision' added)
docs=$("$bin" add "Update documentation" --requires retry-fix)
"$bin" list --ready --json | jq -e --arg fix "$fix" --arg docs "$docs" 'any(.result[]; .id==$fix) and all(.result[]; .id!=$docs)' >/dev/null
"$bin" edit retry-fix --append Resolution --message "Initial fix." >/dev/null
"$bin" edit retry-fix --append "Next step (second run)" --message "Retry the slow lane." >/dev/null
claim=$("$bin" claim retry-fix)
"$bin" show retry-fix --full --json >before
reject 5 finish "$claim" --revision "$rev"
reject 2 finish "$claim" --message "   "
reject 2 finish "$claim" --message "Conflicting inputs" --stdin
"$bin" show retry-fix --full --json | cmp - before
"$bin" finish "$claim" --message "Fixed exponential backoff calculation" --verified now --input settings --revision "$(jq -r '.result.record.revision' before)" --json |
    jq -e --arg fix "$fix" '.result | .id==$fix and .status=="CLOSED" and .type=="task"' >/dev/null
"$bin" show "$fix" --full --json | jq -e --arg finding "$finding" '
    .result | .record.status=="CLOSED" and .content.next==null and .subject=="sender.retries" and
    any(.links[]; .kind=="BASED-ON" and .target==$finding) and (.checks|length)==1 and
    (.text | contains("Initial fix.") and contains("Fixed exponential backoff calculation") and (contains("Next step") | not))
' >/dev/null
reject 5 finish "$claim" --message "Duplicate resolution"
"$bin" list --ready --json | jq -e --arg docs "$docs" 'any(.result[]; .id==$docs)' >/dev/null
test "$("$bin" finish "$("$bin" claim "$docs")")" = "$docs"
unset VISUAL
printf '%s\n' 'printf "Describe the failure.\n" >"$1"' >editor.sh
edited=$(EDITOR="sh editor.sh" "$bin" add "Investigate memory leak" --edit)
"$bin" show "$edited" --full | grep -q 'Describe the failure.'
printf '%s\n' 'printf "\n## Progress\n\nAnother writer.\n" >>"$RECORD"' 'printf "Stale result.\n" >"$1"' >editor.sh
lease=$("$bin" claim "$edited")
RECORD=".lorebin/records/$edited/RECORD.md" EDITOR="sh editor.sh" reject 5 finish "$lease" --edit
"$bin" show "$edited" --full --json | jq -e '.result | .record.status=="OPEN" and (.text | contains("Another writer.") and (contains("Stale result.") | not))' >/dev/null
"$bin" claim "$lease" --release >/dev/null
printf 'Released the buffer.\n' | "$bin" finish "$("$bin" claim "$edited")" --stdin >/dev/null
"$bin" show "$edited" --full | grep -q 'Released the buffer.'
"$bin" doctor

mkdir "$tmp/replicas"
cd "$tmp/replicas"
"$bin" project --init >/dev/null
snapshot=$("$bin" add 'Successful snapshot on Juniper' --type fact --message "The successful snapshot cluster passed validation.")
replicas=$("$bin" add 'Capacity plan' --type fact --message "juniper had six replicas.")
staging=$("$bin" add 'Canary rollout' --type fact --message "A snapshot cluster came online in staging.")
query="successful snapshot cluster replicas online staging"
"$bin" recall "$query" --limit 1 --json | jq -e --arg first "$snapshot" '
    .result | [.matches[].record.id] == [$first] and .omitted == 2' >/dev/null
"$bin" recall "$query" --limit 2 --json | jq -e --arg first "$snapshot" --arg second "$replicas" '
    .result | [.matches[].record.id] == [$first, $second] and .omitted == 1' >/dev/null
"$bin" recall "$query" --limit 2 --max-bytes 52 --json | jq -e --arg first "$snapshot" '
    .result | [.matches[].record.id] == [$first] and .omitted == 2' >/dev/null
"$bin" add 'Canary' --type fact --message "Juniper was online." >/dev/null
"$bin" recall "$query" --limit 2 --json | jq -e --arg first "$snapshot" --arg second "$staging" '
    .result | [.matches[].record.id] == [$first, $second] and .omitted == 2' >/dev/null

"$bin" recall 'snaphsot replicas' --json | jq -e --arg first "$snapshot" --arg second "$replicas" '
    .result | .correction == {from:"snaphsot", to:"snapshot"} and
    .matches[0].record.id == $first and any(.matches[]; .record.id == $second)' >/dev/null
"$bin" recall 'snaphsot replicas' >paired
grep -Fxq 'Spelling: snaphsot -> snapshot' paired
test "$(grep -c 'Verification:' paired)" = 1
grep -q 'All results unverified' paired
grep -Fq '.lorebin/records/<ID>/RECORD.md' paired
grep -Eq 'Line [0-9]+: +juniper had six replicas.' paired
"$bin" recall snaphsot --limit 1 | grep -Fq ".lorebin/records/$snapshot/RECORD.md:"
"$bin" timeline "$snapshot" --verify --dependency engine=1 >/dev/null
"$bin" recall 'snapshot replicas' --limit 2 --dependency engine=2 >mixed
test "$(grep -c 'Verification:' mixed)" = 2
grep -Fq 'engine 1 -> 2' mixed
"$bin" recall --broad --local --titles repilcas >titles 2>notice
grep -q "$replicas" titles
grep -Fq 'Spelling: repilcas -> replicas' notice
"$bin" recall --broad --local repilcas >preview 2>notice
test ! -s notice
grep -Fxq 'Spelling: repilcas -> replicas' preview
grep -Fxq '  juniper had six replicas.' preview
"$bin" recall --broad --local --titles repilcas --json | jq -e --arg id "$replicas" '
    .result | .correction.to == "replicas" and .matches[0].id == $id' >/dev/null
"$bin" recall 'replica' --json | jq -e '.result | .correction == null and (.matches | length) == 1' >/dev/null
weak='Which storage hosts accept replicas from remote clients?'
"$bin" recall "$weak" --json | jq -e '.result | .empty_store == false and .matches == [] and .omitted == 0' >/dev/null
"$bin" recall "$weak" --brief | grep -Fxq 'No relevant engineering memory found.'
"$bin" recall --broad --local "$weak" --json | jq -e --arg id "$replicas" '.result.matches[0].record.id == $id' >/dev/null
"$bin" recall 'remote storage replicas' --json | jq -e --arg id "$replicas" '.result.matches[0].record.id == $id' >/dev/null
"$bin" recall 'remote storage snapshot replicas' --json | jq -e --arg id "$replicas" 'any(.result.matches[]; .record.id == $id)' >/dev/null
"$bin" recall "remote storage hosts accept $snapshot" --json | jq -e --arg id "$snapshot" '.result.matches[0].record.id == $id' >/dev/null
symbol=$("$bin" add --type fact 'Transport' --message 'Use fetchToken before reconnecting.' --file src/token.zig)
"$bin" recall 'remote storage hosts accept fetchToken' --json | jq -e --arg id "$symbol" '.result.matches[0].record.id == $id' >/dev/null
"$bin" recall "$weak" --file src/token.zig --json | jq -e --arg id "$symbol" '.result.matches[0].record.id == $id' >/dev/null
for literal in 'driver=snaphsot' 'src/snaphsot' 'sender.snaphsot' 'snaphsot1' 'snaphsot_key'; do
    "$bin" recall "$literal" --json | jq -e '.result.correction == null' >/dev/null
done
"$bin" add --type fact 'Marker' --tag first >/dev/null
"$bin" add --type fact 'Market' --tag second >/dev/null
"$bin" recall markes --json | jq -e '.result | .correction == null and .matches == []' >/dev/null
"$bin" recall --broad --local markes --tag first --json | jq -e '.result | .correction.to == "marker" and .matches[0].record.title == "Marker"' >/dev/null
"$bin" add --type fact 'Markes' >/dev/null
"$bin" recall markes --json | jq -e '.result | .correction == null and .matches[0].record.title == "Markes"' >/dev/null
mkdir "$tmp/peer"
"$bin" --root "$tmp/peer" project --init >/dev/null
"$bin" recall --broad --global repilcas --json | jq -e --arg id "$replicas" '
    .result | .correction.to == "replicas" and .matches[0].record.id == $id' >/dev/null
"$bin" --root "$tmp/peer" add --type fact 'Repilcan' >/dev/null
"$bin" recall --broad --global repilcas --json | jq -e '.result | .correction == null and .matches == []' >/dev/null
literal=$("$bin" --root "$tmp/peer" add --type fact 'Repilcas')
"$bin" recall --broad --global repilcas --json | jq -e --arg id "$literal" '
    .result | .correction == null and [.matches[].record.id] == [$id]' >/dev/null

mkdir "$tmp/ranking"
cd "$tmp/ranking"
"$bin" project --init >/dev/null
"$bin" add --type fact 'Lab results' --message 'The crane sensor measured battery voltage.' >/dev/null
site=$("$bin" add --type fact 'Field test' --message 'The coastal crane tested the sensor on Pelican.')
reading=$("$bin" add --type fact 'Meter reading' --message 'Pelican reported a battery voltage of 14.')
query='coastal crane sensor battery voltage'
"$bin" recall "$query" --limit 1 --json | jq -e --arg id "$site" '
    .result | [.matches[].record.id] == [$id] and .omitted == 2' >/dev/null
"$bin" recall "$query" --json | jq -e --arg a "$site" --arg b "$reading" '
    [.result.matches[:2][].record.id] == [$a, $b]' >/dev/null
complete=$("$bin" add --type fact 'Final report' --message 'The coastal crane sensor battery voltage was 14.')
"$bin" recall "$query" --limit 1 --json | jq -e --arg id "$complete" '
    .result.matches[0].record.id == $id' >/dev/null

"$bin" add --type fact 'Audit' --message 'The gateway logged several warnings about the timeout.' >/dev/null
compact=$("$bin" add --type fact 'Configuration' --message 'The gateway timeout is 5 seconds.')
"$bin" recall 'gateway timeout' --limit 1 --json | jq -e --arg id "$compact" '
    .result.matches[0].record.id == $id' >/dev/null

plan=$("$bin" add --type fact 'Design goal' --message 'The museum facade renovation budget is a draft.')
job=$("$bin" add --type fact 'Contract' --message 'The museum renovation was awarded to Bluebell.')
invoice=$("$bin" add --type fact 'Invoice' --message 'Bluebell billed 4000 dollars for the facade.')
query='museum facade renovation budget dollars'
"$bin" recall "$query" --limit 2 --json | jq -e --arg job "$job" --arg invoice "$invoice" '
    [.result.matches[].record.id] | sort == ([$job, $invoice] | sort)' >/dev/null
"$bin" add --type fact 'Paint' --message 'The museum ordered bluebell paint.' >/dev/null
"$bin" recall "$query" --limit 1 --json | jq -e --arg id "$plan" '
    .result.matches[0].record.id == $id' >/dev/null

mkdir "$tmp/changes"
cd "$tmp/changes"
"$bin" project --init >/dev/null
original=$("$bin" add --type fact 'Policy' --message 'The original approved quota for the nightly export was 12 files.')
query='approved nightly export quota'
for phrase in 'has not replaced' 'suggested a rule that supersedes' 'proposed a rule that supersedes' 'never corrected'; do
    "$bin" add --type fact 'Policy' --message "The team $phrase the nightly export quota." >/dev/null
done
"$bin" recall "$query" --limit 1 --json | jq -e --arg id "$original" '.result.matches[0].record.id == $id' >/dev/null
revision=$("$bin" add --type fact 'Policy' --subject export.quota --message 'The team replaced the nightly export quota with a cap of 7 files.')
"$bin" recall "$query" --limit 1 --json | jq -e --arg id "$revision" '
    .result | .matches[0].record.id == $id and .matches[0].superseded_by == [] and .omitted == 5' >/dev/null
"$bin" recall "original $query" --limit 1 --json | jq -e --arg id "$original" '.result.matches[0].record.id == $id' >/dev/null
"$bin" resolve export.quota --json | jq -e '.result | .status == "unknown" and .value == null' >/dev/null
"$bin" add --type fact 'Quota' --message 'The west wing lab scanner may send images to the backup gateway.' >/dev/null
"$bin" add --type fact 'Quota' --message 'The east wing lab scanner may send images to the primary gateway.' >/dev/null
scope=$("$bin" add --type fact 'Quota' --message 'The west wing lab scanner has a primary gateway limit of 80 images.')
"$bin" recall 'How many images may the west wing lab scanner send to the primary gateway?' --limit 1 --json | jq -e --arg id "$scope" '
    .result.matches[0].record.id == $id' >/dev/null

mkdir "$tmp/identifiers"
cd "$tmp/identifiers"
"$bin" project --init >/dev/null
query='orchard router latency percentile'
left=$("$bin" add --type fact 'Deployment' --message 'The orchard router runs image 82fb71.')
right=$("$bin" add --type fact 'Measurement' --message 'Trial T937 measured a latency percentile of 23.')
"$bin" add --type fact 'Target' --message 'The warehouse router has a latency percentile target of 17.' >/dev/null
"$bin" add --type fact 'Catalog' --message 'Image 82fb71 was archived.

Trial T937 is a rerun.' >/dev/null
bridge=$("$bin" add --type fact 'Trial log' --message 'Trial T937 used image 82fb71.')
"$bin" recall "$query" --json | jq -e --arg left "$left" --arg mid "$bridge" --arg right "$right" '
    .result | ([.matches[].record.id] == [$left, $mid, $right]) and .omitted == 1 and
    .matches[1].passages[0].text == "Trial T937 used image 82fb71."' >/dev/null
"$bin" recall "$query" --brief --limit 1 --json | jq -e --arg id "$left" '
    .result | [.matches[].record.id] == [$id] and .omitted == 3' >/dev/null
"$bin" recall "$query" --max-bytes 80 --json | jq -e --arg left "$left" --arg mid "$bridge" '
    .result | [.matches[].record.id] == [$left, $mid] and .omitted == 2' >/dev/null
other=$("$bin" add --type fact 'Another log' --message 'Image 82fb71 was excluded from trial T937.')
"$bin" recall "$query" --limit 10 --json | jq -e '.result.matches | length == 3' >/dev/null
"$bin" add --type fact 'Retraction' --supersedes "$other" --message 'The log was withdrawn.' >/dev/null
"$bin" recall "$query" --json | jq -e --arg id "$bridge" '.result.matches[1].record.id == $id' >/dev/null
"$bin" edit "$bridge" --title 'Log' --append Details --message 'Archived router.' >/dev/null
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14; do
    "$bin" add --type fact "Checklist $i" --message 'Inspect the router.' >/dev/null
done
"$bin" recall "$query" --json | jq -e --arg id "$bridge" '
    .result | .matches[1].record.id == $id and .omitted == 15' >/dev/null
complete=$("$bin" add --type fact 'Audit' --message 'The orchard router latency percentile was 23.')
"$bin" recall "$query" --json | jq -e --arg id "$complete" '.result.matches[0].record.id == $id' >/dev/null

mkdir "$tmp/questions"
cd "$tmp/questions"
"$bin" project --init >/dev/null
weak=$("$bin" add --type fact 'Unrelated transport' --message 'The development server has a timeout.')
"$bin" add --type fact 'Review tests and check the result' --message 'Review existing tests in this repository. Return JSON with an answer.' >/dev/null
worker=$("$bin" add 'Check packet timeout in the current repository' --message 'Review the code and run the existing tests.')
"$bin" finish "$("$bin" claim "$worker")" --message 'Ran the tests.' >/dev/null
message='Network measurements are recorded after a timeout.

Wait for the acknowledgement before retrying sendPacket.'
for i in 1 2; do
    "$bin" add --type fact 'Transport rule' --message "$message" --file src/net.zig >/dev/null
done
guide=$("$bin" add --type fact 'Delivery' --message 'Only one timeout is allowed.' --file src/policy.zig)
request='I need to make a change in this repository. Why does `sendPacket()` timeout in `./src/net.zig:24`?
Review the existing tests, check for regressions and explain the result. Return only JSON.'
"$bin" recall --brief "$request" --json | jq -e --arg weak "$weak" '
    .result | .matches[0].record.title == "Transport rule" and
    (.matches[0].passages[0].text | contains("acknowledgement")) and
    ([.matches[] | select(.record.title == "Transport rule")] | length == 1) and
    all(.matches[]; .record.id != $weak)
' >/dev/null
"$bin" recall 'Why is there a timeout in `.\src\policy.zig:42:2`?' --json | jq -e --arg id "$guide" '
    .result.matches[0].record.id == $id
' >/dev/null
"$bin" recall --broad --local --json 'sendPacket timeout' | jq -e '
    [.result.matches[] | select(.record.title == "Transport rule")] | length == 2
' >/dev/null
"$bin" recall --json sendPacket | jq -e '
    [.result.matches[] | select(.record.title == "Transport rule")] | length == 1
' >/dev/null
source=$("$bin" add 'Background timing' --type fact --message 'This timeout is measured on the server.')
related=$("$bin" add 'Linked timeout' --type fact --source "$source" --message 'Always call sendPacket with a timeout.')
"$bin" recall "$request" --limit 10 --json | jq -e --arg source "$source" --arg related "$related" '
    .result.matches | any(.record.id == $source) and any(.record.id == $related)
' >/dev/null
"$bin" recall "Return only JSON. Why is timeout listed in $source?" --json | jq -e --arg id "$source" '
    .result.matches[0].record.id == $id
' >/dev/null
"$bin" recall "Explain the packet rule. Answer in JSON using $source." --json | jq -e --arg id "$source" '
    .result.matches[0].record.id == $id
' >/dev/null

mkdir "$tmp/terms"
cd "$tmp/terms"
"$bin" project --init >/dev/null
i=0
while [ "$i" -lt 128 ]; do
    id=$(printf '%012d' "$i")
    mkdir ".lorebin/records/$id"
    printf '# Server start %s\n\n- TYPE: fact\n- CREATED: 2026-01-01T00:00:00.000Z\n\nCheck the server start time.\n' "$i" | write_fixture ".lorebin/records/$id/RECORD.md"
    i=$((i + 1))
done
"$bin" sync >/dev/null
weak='server start kubernetes containers'
"$bin" recall "$weak" --json | jq -e '.result | .empty_store == false and .matches == [] and .omitted == 0' >/dev/null
"$bin" recall --broad --local --titles "$weak" --json | jq -e '.result.matches | length > 0' >/dev/null
anchor=$("$bin" add --type fact 'Cluster selection' --file src/runtime.zig --message 'Check the server start time.

Kubernetes containers must use the current runtime.')
for query in "$weak" 'Please help. Why does the server fail to start Kubernetes containers for the current runtime?'; do
    "$bin" recall "$query" --brief --json | jq -e --arg id "$anchor" '
        .result.matches[0] | .record.id == $id and (.passages[0].text | contains("Kubernetes"))
    ' >/dev/null
done
"$bin" recall 'server start timeout src/runtime.zig:17' --json | jq -e --arg id "$anchor" '
    .result.matches[0].record.id == $id
' >/dev/null
"$bin" recall --json "server start kubernetes containers $anchor" | jq -e --arg id "$anchor" '
    .result.matches[0].record.id == $id
' >/dev/null
"$bin" recall 'server start' --limit 1 --json | jq -e '.result.omitted == 128' >/dev/null

mkdir "$tmp/connected"
cd "$tmp/connected"
for dir in harbor foundry indirect; do
    mkdir "$dir"
    "$bin" --root "$dir" project --init >/dev/null
done
here=$(cat harbor/.lorebin/id)
peer=$(cat foundry/.lorebin/id)
other=$(cat indirect/.lorebin/id)
"$bin" --root harbor project --connect "$peer" >/dev/null
"$bin" --root foundry project --connect "$other" >/dev/null
"$bin" --root indirect add --type fact 'Quartz relay' --message 'Private reading.' >/dev/null
"$bin" --root foundry add --type fact 'Quartz relay' --inbox --message 'Pending reading.' >/dev/null
"$bin" --root harbor recall --connected quartz --json | jq -e '.result | .empty_store and .matches == []' >/dev/null
"$bin" --root foundry add 'Parallelism' --type rule --subject relay.parallel --data '{"limit":8}' >/dev/null
i=0
while [ "$i" -lt 64 ]; do
    id=$(printf '%012d' "$i")
    mkdir "foundry/.lorebin/records/$id"
    printf '# Quartz relay\n\n- TYPE: fact\n- CREATED: 2026-01-01T00:00:00.000Z\n\nQuartz relay ran on one replica.\n' | write_fixture "foundry/.lorebin/records/$id/RECORD.md"
    i=$((i + 1))
done
i=1
while [ "$i" -le 128 ]; do
    id=$(printf '9%011d' "$i")
    mkdir "foundry/.lorebin/records/$id"
    accepted=8
    note=standard
    if [ "$i" = 2 ]; then accepted=7; fi
    if [ "$i" = 3 ]; then note=exception; fi
    printf '# Zircon import\n\n- TYPE: note\n- CREATED: 2026-01-01T00:00:00.%03dZ\n- DATA: {"accepted":%s}\n\n- CREATED: %s\n' "$i" "$accepted" "$note" | write_fixture "foundry/.lorebin/records/$id/RECORD.md"
    i=$((i + 1))
done
"$bin" --root foundry sync >/dev/null
"$bin" --root foundry recall zircon --limit 3 --json | jq -e '
    [.result.matches[].content.data.accepted] == [8,8,8]
' >/dev/null
"$bin" --root harbor recall --connected zircon --limit 3 --json | jq -e '
    .result | .coverage.deferred == 112 and .omitted == 125 and .coverage.record_limit_reached and
    [.matches[].record.id] == ["900000000001","900000000003","900000000002"] and
    [.matches[].content.data.accepted] == [8,8,7] and
    .matches[1].passages[0].text == "- CREATED: exception"
' >/dev/null
cd harbor
reject 2 recall --connected
reject 2 recall --connected --subject relay.parallel
reject 2 recall --connected quartz --context release=m6
"$bin" recall --connected --file settings --json | jq -e --arg here "$here" --arg peer "$peer" '
    .result.coverage.searched == [$here, $peer]
' >/dev/null
reject 2 recall --connected --line settings:1
"$bin" recall --connected quartz --json | jq -e --arg peer "$peer" --arg here "$here" '
    .result | .empty_store == false and .coverage.searched == [$here, $peer] and .coverage.skipped == [] and
    (.matches | length == 1) and .matches[0].role == "lead" and .matches[0].project.id == $peer
' >/dev/null
"$bin" recall --connected quartz --titles --type fact --json | jq -e --arg peer "$peer" '
    .result | .coverage.skipped == [] and (.matches | length == 1) and .matches[0].project == $peer
' >/dev/null
local_id=$("$bin" add 'Four replicas' --context release=m6 --subject relay.parallel --metric rejected=0 --message 'Quartz relay shares a quota.')
"$bin" recall quartz --json | jq -e --arg id "$local_id" '
    .result | (has("coverage") | not) and [.matches[].record.id] == [$id] and (.matches[0] | has("role") | not)
' >/dev/null
"$bin" recall --connected quartz --limit 2 --json | jq -e --arg id "$local_id" --arg peer "$peer" --arg here "$here" '
    .result | [.matches[].role] == ["local","lead"] and .matches[0].project.id == $here and
    .matches[0].record.id == $id and .matches[0].conditions[0].value == "m6" and
    .matches[0].content.data.rejected == 0 and .matches[1].project.id == $peer and
    (.matches[1].record.revision | length == 64) and .matches[1].passages[0].text == "Quartz relay ran on one replica."
' >/dev/null
"$bin" recall --connected quartz --limit 1 --json | jq -e --arg id "$local_id" '
    .result | [.matches[].record.id] == [$id] and .omitted > 0 and .coverage.record_limit_reached
' >/dev/null
"$bin" recall --connected quartz --max-bytes 0 --json | jq -e '
    .result | .matches == [] and .omitted >= 2 and .coverage.byte_limit_reached and (.coverage.record_limit_reached | not)
' >/dev/null
"$bin" recall --connected quartz --brief | grep -Fq "$peer/"
"$bin" resolve relay.parallel --json | jq -e '.result.status == "unknown"' >/dev/null
lead=$("$bin" --root ../foundry add 'Cobalt' --verified now --dependency driver=1 --metric size=3 --message 'Abc')
trial=$("$bin" add 'Cobalt' --source "$peer/$lead" --verified now --dependency driver=1 --metric size=2 --message 'Longer')
"$bin" recall --connected cobalt --dependency driver=2 --limit 1 --max-bytes 3 --json | jq -e --arg lead "$lead" '
    .result | [.matches[].record.id] == [$lead] and .matches[0].check.status == "recorded" and
    .omitted == 1 and .coverage.byte_limit_reached and (.coverage.record_limit_reached | not)
' >/dev/null
"$bin" recall --connected cobalt --dependency driver=2 --max-bytes 9 --json | jq -e --arg trial "$trial" --arg lead "$lead" '
    .result | [.matches[].record.id] == [$trial,$lead] and .matches[0].check.status == "changed" and
    [.matches[].passages[].text] == ["Longer","Abc"] and .omitted == 0 and (.coverage.byte_limit_reached | not)
' >/dev/null
"$bin" recall --connected cobalt --max-bytes 8 --json | jq -e --arg trial "$trial" '
    .result | [.matches[].record.id] == [$trial] and .coverage.byte_limit_reached and .omitted == 1
' >/dev/null
copy=$("$bin" add 'Cobalt' --origin "$peer/$lead" --metric size=3 --message 'Abc')
"$bin" recall --connected cobalt --limit 2 --json | jq -e --arg trial "$trial" --arg copy "$copy" --arg lead "$lead" '
    .result | .omitted == 1 and (.matches | length == 2 and any(.[]; .record.id == $trial) and any(.[]; .record.id == $copy or .record.id == $lead))
' >/dev/null
"$bin" recall --connected cobalt --json | jq -e --arg trial "$trial" --arg copy "$copy" --arg lead "$lead" --arg source "$peer/$lead" '
    .result | .omitted == 0 and ([.matches[].record.id] | sort) == ([$copy,$trial,$lead] | sort) and
    any(.matches[]; .record.id == $copy and .origin == $source) and
    any(.matches[]; .record.id == $trial and .sources == [$source] and .origin == null)
' >/dev/null
"$bin" --root ../foundry project --connect "$here" >/dev/null
request=$("$bin" --root ../foundry add 'Measure the importer')
for duration in 18 24; do
    suggestion=$("$bin" --root ../foundry add --to "$here" 'Sapphire import' --source "$request" --metric "seconds=$duration" --message 'Timed the importer.')
    "$bin" accept "$suggestion" --type note >/dev/null
done
"$bin" recall --connected sapphire --json | jq -e --arg source "$peer/$request" '
    .result | .omitted == 0 and ([.matches[].content.data.seconds] | sort) == [18,24] and
    all(.matches[]; .role == "local" and .origin == $source)
' >/dev/null
"$bin" recall --connected sapphire --limit 1 --json | jq -e '
    .result | .omitted == 1 and .coverage.record_limit_reached
' >/dev/null
for size in 8 7 8 8; do
    "$bin" --root ../foundry add 'Garnet reading' --metric "accepted=$size" --message 'Submitted eight rows.' >/dev/null
done
"$bin" recall --connected garnet --limit 2 --json | jq -e '
    .result | .omitted == 2 and ([.matches[].content.data.accepted] | sort) == [7,8]
' >/dev/null
"$bin" recall --connected garnet --limit 4 --json | jq -e '
    .result | .omitted == 0 and ([.matches[].record.id] | unique | length) == 4
' >/dev/null
for release in r3 r2 r3; do
    "$bin" --root ../foundry add "Amethyst import $release" --context "release=$release" --subject import.count --metric accepted=8 --message 'Submitted eight rows.' >/dev/null
done
"$bin" recall --connected 'amethyst r3' --limit 2 --json | jq -e '
    .result | .omitted == 1 and [.matches[].conditions[0].value] == ["r3","r3"]
' >/dev/null
cp -R ../foundry ../alternate
"$bin" --root ../alternate project >/dev/null
"$bin" recall --connected quartz --json 2>"$tmp/error" | jq -e --arg peer "$peer" --arg id "$local_id" '
    .result | [.matches[].record.id] == [$id] and .coverage.skipped == [{project:$peer,reason:"ambiguous"}]
' >/dev/null
"$bin" project --prefer ../alternate >/dev/null
"$bin" recall --connected quartz --json | jq -e '.result.matches[1].project.root | endswith("/alternate")' >/dev/null
mv ../alternate ../offline
"$bin" recall --connected quartz --json 2>"$tmp/error" | jq -e --arg peer "$peer" --arg here "$here" '
    .result.coverage | .searched == [$here] and .skipped == [{project:$peer,reason:"unavailable"}]
' >/dev/null
"$bin" project --disconnect "$peer" >/dev/null
"$bin" recall --connected quartz --json | jq -e --arg here "$here" '
    .result.coverage | .searched == [$here] and .skipped == []
' >/dev/null

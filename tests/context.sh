#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_DATA_HOME="$tmp/data" LOREBIN_AGENT=alice LC_ALL=C
unset LOREBIN_READ_ONLY LOREBIN_ALLOW_WRITES LOREBIN_TOKEN
mkdir "$HOME" "$tmp/project"
cd "$tmp/project"

context_read() {
    "$bin" context --json --read-only "$@" | jq -e '.result'
}

context_reject() {
    if "$bin" context --json "$@" >"$tmp/out" 2>"$tmp/error"; then exit 1; fi
    jq -e '.error.code' "$tmp/error" >/dev/null
}

"$bin" project --init >/dev/null
context_read | jq -e '.status == "idle"' >/dev/null
printf 'a\nb\nc\n' >rows.csv
fact=$("$bin" add 'Three rows fit' --slug fits --type fact --context driver=2)
rule=$("$bin" add 'Limit each batch to three' --slug cap --type rule --subject csv.rows --data '{"rows":3}' --link fits --file rows.csv)
task=$("$bin" add 'Import rows' --slug import-tail --link cap --file rows.csv --verified now --dependency driver=2 --next 'Test a fourth row' --message '## Attempts

Increasing the buffer failed.

## Progress

Three rows passed.')
context_read --context driver=2 >"$tmp/work"
jq -e --arg task "$task" --arg rule "$rule" --arg fact "$fact" '
    .status == "resume" and .issues == [] and .work.id == $task and
    .work.checkpoint.next == "Test a fourth row" and .work.checkpoint.attempts == "Increasing the buffer failed." and
    .work.checkpoint.progress == "Three rows passed." and
    (.needs | map(.id) == [$rule,$fact]) and (.needs | map(.via.relation) == ["implements","assumes"]) and
    .decisions[0].data.rows == 3 and .assessments == [{fact:$fact,comparisons:[]}] and
    (.commands | all(. == null))
' "$tmp/work" >/dev/null
context_read '{"task":"import-tail","conditions":["driver=2"]}' | cmp - "$tmp/work"
context_read "$task" --context driver=2 | cmp - "$tmp/work"
context_read import-tail | jq -e '.status=="review" and any(.issues[]; .kind=="missing_condition")' >/dev/null
context_read import-tail --context driver=3 | jq -e 'any(.issues[]; .kind=="changed_condition")' >/dev/null
context_read fits --context driver=2 | jq -e --arg task "$task" --arg rule "$rule" '
    (.effects | map(.id) == [$rule,$task]) and (.effects | map(.via.relation) == ["assumes","implements"])
' >/dev/null
context_read --file rows.csv --context driver=2 | jq -e --arg task "$task" 'any(.needs[]; .id == $task)' >/dev/null
context_read --file absent | jq -e '.status=="no_match"' >/dev/null
context_read '{"task":"import-tail","conditions":["driver=2"],"question":"Three rows fit"}' |
    jq -e --arg id "$fact" '.work.checkpoint.next != null and any(.matches[]; .record.id==$id)' >/dev/null
"$bin" context import-tail --context driver=2 >"$tmp/plain"
grep -q 'Test a fourth row' "$tmp/plain"
grep -Eq '^Not shown: [0-9]+ records? this task needs\. Use --all to list everything\.$' "$tmp/plain"
if grep -q 'assumes' "$tmp/plain"; then exit 1; fi
"$bin" context import-tail --context driver=2 --all >"$tmp/plain"
grep -q 'Test a fourth row' "$tmp/plain"
grep -q 'assumes' "$tmp/plain"
if grep -q 'Use --all' "$tmp/plain"; then exit 1; fi
test "$("$bin" context cap --quiet)" = "$rule"
for cmd in context recall; do
    "$bin" "$cmd" 'Three rows fit' --json --read-only | jq -S '.result | {matches, linked, unmatched, weak, omitted, correction}' >"$tmp/$cmd"
done
cmp "$tmp/context" "$tmp/recall"
context_reject '{"task":"absent"}'
context_reject '{"task":"fits"}'
context_reject '{"conditions":["x=1","x=2"]}'
context_reject '{"unknown":true}'
context_reject '   '
context_reject --file ../escape
context_reject --tool zig=1
context_reject --dependency driver=2
context_reject --context dependency.driver=3 --context driver=2
context_reject --context tool.zig=2 '{"conditions":["tool.zig=1"]}'
context_reject --context tool.=2
context_reject --bad-flag
context_reject first second

printf 'd\n' >>rows.csv
context_read --context driver=2 | jq -e '.status=="review" and any(.issues[]; .kind=="changed_file")' >/dev/null
printf 'a\nb\nc\n' >rows.csv
next=$("$bin" add 'Publish' --requires "$task" --slug publish --next 'Run import')
context_read | jq -e '.status=="choose" and (.choices | length == 2) and (has("work")|not)' >/dev/null
context_read publish --context driver=2 | jq -e --arg task "$task" '
    .status=="blocked" and any(.issues[]; .kind=="blocked" and .detail==$task)
' >/dev/null
context_read "$task" --context driver=2 | jq -e --arg next "$next" '.effects[0].id==$next' >/dev/null

note=$("$bin" add 'New capacity test' --type note --context driver=2)
"$bin" timeline fits --assess contrary --note "$note" >/dev/null
context_read import-tail --context driver=2 | jq -e --arg note "$note" '
    .status=="review" and any(.issues[]; .kind=="contrary") and any(.needs[]; .id==$note) and
    .assessments[0].comparisons[0].standing=="current" and .decisions[0].data.rows==3
' >/dev/null
context_read import-tail --context driver=3 | jq -e 'all(.issues[]; .kind!="contrary")' >/dev/null
"$bin" edit "$note" --title 'Corrected measurement' >/dev/null
context_read import-tail --context driver=2 | jq -e '
    any(.issues[]; .kind=="stale_evidence") and all(.issues[]; .kind!="contrary") and
    .assessments[0].comparisons[0].standing=="historical"
' >/dev/null

"$bin" add 'Other file' --type rule --file other.csv >/dev/null
"$bin" add 'Only driver one' --type rule --file rows.csv --context driver=1 >/dev/null
context_read import-tail --context driver=2 | jq -e 'all(.issues[]; .kind!="new_decision")' >/dev/null
new=$("$bin" add 'Limit to two' --type rule --subject csv.rows --data '{"rows":2}' --supersedes cap --file rows.csv)
context_read import-tail --context driver=2 | jq -e --arg new "$new" '
    any(.issues[]; .kind=="superseded" and .detail==$new) and
    any(.issues[]; .kind=="new_decision" and .id==$new) and .decisions[0].data.rows==2
' >/dev/null
"$bin" add 'A competing limit' --type rule --subject csv.rows --data '{"rows":4}' >/dev/null
context_read import-tail --context driver=2 | jq -e '
    any(.issues[]; .kind=="conflict") and .decisions[0].status=="conflict" and .decisions[0].data==null
' >/dev/null
context_read fits --context driver=2 | jq -e 'all(.needs[]; .type != "rule")' >/dev/null
base=$("$bin" add 'Normal priority' --type rule --slug priority --subject worker.limit --data '{"max":8}' --message '## Rule

Use the shared pool.')
override=$("$bin" add 'High priority' --type rule --subject worker.limit --data '{"max":2}' --context lane=high --extends priority)
context_read priority | jq -e '.decisions[0].status=="unknown" and .decisions[0].missing==["lane"]' >/dev/null
context_read "$base" --context lane=high | jq -e --arg selected "$override" '
    .work.summary=="Use the shared pool." and .work.lifecycle=="overridden" and
    .decisions[0].ids==[$selected] and .decisions[0].data.max==2
' >/dev/null
context_read priority --context lane=low | jq -e '.decisions[0].data.max==8' >/dev/null
"$bin" add 'Check versions' --slug versions --next 'Run tests' --verified now --input rows.csv --tool zig=1 --dependency @pkg/driver=2 >/dev/null
context_read versions --context tool.zig=1 --context dependency.@pkg/driver=2 >"$tmp/versions"
jq -e '.issues==[]' "$tmp/versions" >/dev/null
context_read '{"task":"versions","conditions":["tool.zig=1","dependency.@pkg/driver=2"]}' | cmp - "$tmp/versions"
context_read versions --context tool.zig=2 | jq -e 'any(.issues[]; .kind=="changed_condition")' >/dev/null
project=$("$bin" project --json | jq -er '.result.id')
context_read '{"task":"project/import-tail","conditions":["driver=2"]}' | jq -e --arg id "$task" '.work.id==$id' >/dev/null
cd "$tmp"
"$bin" context "$project/import-tail" --json | jq -e --arg p "$project" --arg id "$task" '
    .result | .project.id == $p and .work.id == $id and (.commands | all(. == null))
' >/dev/null

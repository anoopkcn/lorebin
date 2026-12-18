#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_DATA_HOME="$tmp/data"
unset LOREBIN_TOKEN LOREBIN_AGENT
mkdir -p "$HOME" "$tmp/local"
cd "$tmp"
local_bin() {
    "$bin" --root local "$@"
}
reject() {
    expected=$1
    shift
    code=0
    "$@" >out 2>err || code=$?
    test "$code" = "$expected"
    test ! -s out
}
local_bin init >/dev/null
test "$(local_bin work)" = "$(local_bin help work)"
test "$(local_bin work list --json | jq -r '.result|length')" = 0
t=$(local_bin work add "First task" --require-check --tag test --request-id create)
test "$t" = "$(local_bin work add "First task" --require-check --tag test --request-id create)"
reject 5 local_bin work add "Different" --request-id create
other=$(local_bin work add "Second task" --depends-on "$t")
reject 4 local_bin work claim "$other"
local_bin work claim --agent alice --request-id alice --tag test --json >one &
one=$!
local_bin work claim --agent bob --request-id bob --tag test --json >two &
two=$!
wait "$one"
wait "$two"
jq -es 'map(.result.empty)|sort == [false,true]' one two >/dev/null
owner=$(jq -r '.result.attempt.actor // empty' one two)
claim=$(jq -r '.result.id // empty' one two)
test "$claim" = "$(local_bin work claim --agent "$owner" --request-id "$owner" --tag test)"
test "$t" = "$(local_bin work list --mine --agent "$owner" --quiet)"
local_bin work list --ready --json | jq -e '.result == [] and .attempts == []' >/dev/null
local_bin work list --tag missing --json | jq -e '.result == [] and .attempts == []' >/dev/null
local_bin work list --tag test --json | jq -e --arg task "$t" '[.result[].id] == [$task] and [.attempts[].task] == [$task]' >/dev/null
local_bin status --json | jq -e '.result | .mode=="standalone" and .open==2 and (.attempts|length)==1' >/dev/null
reject 1 local_bin work renew "$claim" --agent wrong
local_bin work renew "$claim" --agent "$owner" --lease 60 >/dev/null
mv local/.lorebin/cache old-index
local_bin sync >/dev/null
reject 4 local_bin work claim "$t"
local_bin work release "$claim" --agent "$owner" --reason "Switching machines" >/dev/null
local_bin show "$claim" --json | jq -e '.result.attempt.reason=="Switching machines"' >/dev/null
reject 5 local_bin work finish "$claim" --agent "$owner"
short=$(local_bin work claim "$t" --lease 1)
sleep 1
reject 5 local_bin work renew "$short"
active=$(local_bin work claim "$t")
local_bin show "$active" --json | jq -e '.result.attempt.number == 3' >/dev/null
reject 5 local_bin work report "$short" --check passed
reject 4 local_bin record edit "$t" --title "Clobber"
reject 4 local_bin work finish "$active"
local_bin work report "$active" --check failed -m "Import stopped" >/dev/null
reject 4 local_bin work finish "$active"
report=$(local_bin work report "$active" --metric rows=7 --check passed --request-id report)
local_bin show "$report" --format markdown | grep -Fq -- "- ATTEMPT: $active"
local_bin work finish "$active" -m "Seven rows" --request-id finish >finished
test "$report" = "$(local_bin work report "$active" --metric rows=7 --check passed --request-id report)"
test "$t" = "$(local_bin work finish "$active" -m "Seven rows" --request-id finish)"
test "$other" = "$(local_bin work list --ready --quiet)"
rev=$(local_bin record history "$t" --json | jq -er '.result[1].revision')
local_bin show "$t" --revision "$rev" --format markdown | grep -q 'STATUS: OPEN'
reject 2 local_bin show "$active" --revision "$rev"
reject 2 local_bin work inspect "$t" --quiet
reject 3 local_bin show "$t" --revision missing
reject 2 local_bin record edit "$t" --reopen
reject 2 local_bin work reopen "$t" --title "Unexpected change"
reject 5 local_bin work reopen "$t" --revision "$rev"
local_bin work reopen "$t" --request-id reopen >/dev/null
test "$t" = "$(local_bin work reopen "$t" --request-id reopen)"
reject 4 local_bin work claim "$other"
private=$(local_bin record edit "$other" --title "Private" --draft)
local_bin record edit "$other" --title "Newer" >/dev/null
reject 5 local_bin draft submit "$private"
local_bin show "$private" --json | jq -e '.result.title == "Private"' >/dev/null
local_bin draft discard "$private" >/dev/null
retired=$(local_bin remember "Saved revision")
saved=$(local_bin record history "$retired" --quiet)
local_bin show "$retired" --format markdown >before
local_bin record remove "$retired" --revision "$saved" >/dev/null
reject 3 local_bin show "$retired"
test "$saved" = "$(local_bin record history "$retired" --quiet)"
local_bin show "$retired" --revision "$saved" --format markdown | cmp - before
proposal=$(local_bin work add "Proposed" --propose)
reject 2 local_bin proposal process
local_bin policy set acceptance disabled >/dev/null
"$bin" project forget local >/dev/null
local_bin policy show --json | jq -e '.result.acceptance=="disabled"' >/dev/null
reject 2 local_bin proposal accept "$proposal"
test "$proposal" = "$(local_bin proposal list --quiet)"
local_bin policy set acceptance automatic >/dev/null
test "$proposal" = "$(local_bin proposal process --dry-run --quiet)"
local_bin proposal process >/dev/null
test -z "$(local_bin proposal list --quiet)"
draft=$(local_bin remember "Review locally" --draft --metric count=1)
suggestion=$(local_bin draft submit "$draft" --propose)
test "$suggestion" = "$(local_bin proposal list --quiet)"
local_bin proposal dismiss "$suggestion" >/dev/null
measurement() {
    local_bin remember "$1" --subject relay.queue --producer importer --run "$2" --event "$3" --unit "$4" --metric "time=$5"
}
duration() {
    local_bin recall --subject relay.queue --producer importer --run r2 --from start --to end --metric time --json
}
begin=$(measurement "Begin" r2 start utc_s 5)
measurement "Other run" r3 end utc_ms 6100 >/dev/null
duration | jq -e '.result.status=="unknown"' >/dev/null
measurement "End" r2 end utc_ms 6500 >/dev/null
measurement "Report of end" r2 end utc_s 6.5 >/dev/null
duration | jq -e '.result | .status=="resolved" and .value==1.5 and .unit=="s" and (.sources|length)==3' >/dev/null
measurement "Disagreement" r2 end utc_s 7 >/dev/null
duration | jq -e '.result.status=="conflict"' >/dev/null
hash=$(local_bin show "$begin" --json | jq -er .result.record.revision)
cite=$(local_bin remember "Pinned finding" --source "$begin" --source-revision "$hash")
local_bin show "$cite" --full --json | jq -e --arg rev "$hash" '.result.links[0].revision==$rev' >/dev/null
local_bin record edit "$begin" --metric time=6 >/dev/null
reject 5 local_bin remember "Stale" --source "$begin@$hash"
local_bin show "$begin" --revision "$hash" --full --json | jq -e '.result.content.observation | .producer=="importer" and .run=="r2" and .metrics[0].value==5' >/dev/null
local_bin query "SELECT value FROM properties WHERE name='RUN' AND value='r2'" --json | jq -e '.result.rows|length==4' >/dev/null
last=$(local_bin work add "Another available task")
local_bin work claim "$t" >/dev/null
local_bin work claim "$last" >/dev/null
local_bin work list --json | jq -e --arg first "$t" --arg last "$last" '[.attempts[].task] == [.result[].id | select(. == $first or . == $last)]' >/dev/null
local_bin work list --mine --reverse --limit 1 --json | jq -e '(.result | length) == 1 and [.attempts[].task] == [.result[].id]' >/dev/null

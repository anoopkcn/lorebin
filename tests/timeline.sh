#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_DATA_HOME="$tmp/data" LOREBIN_AGENT=planner
mkdir "$HOME" "$tmp/project"
cd "$tmp/project"
run() {
    "$bin" "$@"
}
reject() {
    code=0
    run "$@" >out 2>err || code=$?
    test "$code" = 2 || test "$code" = 4 || test "$code" = 5
    test ! -s out
}
run project --init >/dev/null
for old in work observation finding constraint decision; do
    reject add "Old type" --type "$old"
done
for type in task note fact rule; do
    id=$(run add "Example $type" --type "$type" --context os=macos --data '{"enabled":true,"args":["x",2,null],"peak":{"value":15,"unit":"MiB"}}' --evidence "Run 1")
    run show "$id" --full --json | jq -e --arg type "$type" '
        .result.memory | .type==$type and .data.enabled and .data.args==["x",2,null] and .data.peak.unit=="MiB" and .evidence=="Run 1"
    ' >/dev/null
    run edit "$id" --data '{"changed":true}' >/dev/null
    run timeline "$id" --json | jq -e '.result.actions | map(.action)==["create","edit"]' >/dev/null
done
reject add "Invalid" --data '[1,2]'
reject add "Duplicate" --data '{"enabled":true,"enabled":false}'
run add "One" --type rule --subject client --data '{"limits":{"a":1,"b":2},"enabled":true}' >/dev/null
run add "Two" --type rule --subject client --data '{"enabled":true,"limits":{"b":2,"a":1}}' >/dev/null
run resolve client --json | jq -e '.result | .status=="resolved" and .data=={"enabled":true,"limits":{"a":1,"b":2}}' >/dev/null
fact=$(run add 'Custom Unix socket exchange' --slug socket-http --type fact --subject transport.http --context tool.zig=0.17.1 --tag zig --file client.zig --message "Check std.http.Client.")
run show "$fact" --full --json >before
reject timeline "$fact" --plan verify --data '{"note":"forged"}'
reject timeline "$fact" --verify --tool zig=0.18.0
reject timeline "$fact" --verify
run timeline "$fact" --verify --tool zig=0.17.1 >/dev/null
run show "$fact" --full --json | jq -e --slurpfile b before '
    .result | .memory == $b[0].result.memory and .timeline.actions[-1].action=="verified"
' >/dev/null
run show "$fact" --full --json >before
plan=$(run timeline socket-http --plan verify --changed tool.zig --data '{"why":"check the workaround"}' --request-id plan)
test "$plan" = "$(run timeline socket-http --plan verify --changed tool.zig --data '{"why":"check the workaround"}' --request-id plan)"
record=.lorebin/records/$fact/RECORD.md
cp "$record" saved
test -z "$(run list --needs-me --quiet)"
test -z "$(run list --needs-me --tool zig=0.17.1 --quiet)"
test -z "$(run list --needs-me --tool zig=0.18.0 --tag other --quiet)"
for pass in 1 2; do
    run list --needs-me --tool zig=0.18.0 --type fact --json | jq -e --arg plan "$plan" '
        .result.records | length==1 and .[0].action_id==$plan and .[0].ready and (.[0].reason|contains("0.17.1 to 0.18.0"))
    ' >/dev/null
done
run recall --subject transport.http --tool zig=0.18.0 --json | jq -e --arg plan "$plan" '
    .result | .attention[0].action_id==$plan and .matches[0].applicability=="changed"' >/dev/null
run recall "Unix socket" --tool zig=0.18.0 --json | jq -e --arg plan "$plan" '.result.attention[0].action_id==$plan' >/dev/null
cmp "$record" saved
run show "$fact" --full --json | jq -e --slurpfile b before '
    .result | .memory == $b[0].result.memory and .record.updated == $b[0].result.record.updated and .record.revision != $b[0].result.record.revision
' >/dev/null
reject timeline "$fact" --start "$plan"
reject timeline "$fact" --start "$plan" --tool zig=0.17.1
reject timeline "$fact" --complete "$plan"
run timeline "$fact" --start "$plan" --tool zig=0.18.0 --agent runner >/dev/null
test -z "$(run list --needs-me --tool zig=0.18.0 --quiet)"
reject timeline "$fact" --complete "$plan" --agent another
note=$(run add 'Reproduced on the new version' --type note)
run timeline "$fact" --complete "$plan" --note "$note" --agent runner >/dev/null
reject timeline "$fact" --complete "$plan" --agent runner
run timeline "$fact" --json | jq -e --arg note "$note" '
    .result.actions[-1] | .created.actor=="planner" and .started.actor=="runner" and .completed.outcome=="succeeded" and
    .data.observed=="0.18.0" and (.data.note|startswith($note+"@"))
' >/dev/null
run sync >/dev/null
test -z "$(run list --needs-me --tool zig=0.18.0 --quiet)"
task=$(run add 'Wait for upstream')
next=$(run timeline "$fact" --plan followup --closed "$task")
test -z "$(run list --needs-me --quiet)"
claim=$(run claim "$task")
run timeline "$task" --json | jq -e --arg claim "$claim" '.result.claim | .id==$claim and .actor=="planner"' >/dev/null
run finish "$claim" >/dev/null
run timeline "$task" --json | jq -e '.result | .claim==null and .actions[-1].action=="close"' >/dev/null
test "$fact" = "$(run list --needs-me --quiet)"
run timeline "$fact" --cancel "$next" >/dev/null
reject timeline "$fact" --plan verify --due 2026-02-31
future=$(run timeline "$fact" --plan verify --due 2099-12-01)
reject timeline "$fact" --start "$future"
past=$(run timeline "$fact" --plan verify --due 2020-01-01)
test "$fact" = "$(run list --needs-me --quiet)"
run edit "$fact" --title "Revised claim" >/dev/null
reject timeline "$fact" --start "$past"
test -z "$(run list --needs-me --quiet)"
run timeline "$fact" --cancel "$past" >/dev/null
run timeline "$fact" --cancel "$future" >/dev/null
blocked=$(run add 'Prepare another release')
check=$(run timeline "$fact" --plan verify --closed "$blocked" --due 2020-02-01)
reject timeline "$fact" --start "$check"
run list --needs-me --json | jq -e --arg check "$check" '
    .result.records | length==1 and .[0].action_id==$check and .[0].ready==false and (.[0].reason|contains("overdue"))' >/dev/null
run timeline "$fact" --cancel "$check" >/dev/null
retry=$(run timeline "$fact" --plan verify --changed dependency.http=1)
reject timeline "$fact" --start "$retry" --dependency http=1
run timeline "$fact" --start "$retry" --dependency http=2 --agent worker >/dev/null
run timeline "$fact" --cancel "$retry" --agent editor >/dev/null
run timeline "$fact" --json | jq -e '.result.actions[-1] |
    .started.actor=="worker" and .completed.actor=="editor" and .completed.outcome=="cancelled"' >/dev/null
second=$(run timeline "$fact" --plan verify --changed dependency.http=1)
test "$retry" != "$second"
run sync >/dev/null
test "$fact" = "$(run list --needs-me --dependency http=2 --quiet)"
run timeline "$fact" --start "$second" --dependency http=2 >/dev/null
reject timeline "$fact" --complete "$second" --data '{"observed":"3"}'
reject timeline "$fact" --complete "$second" --note "$task"
run timeline "$fact" --complete "$second" --outcome failed --data '{"error":"network"}' >/dev/null
run timeline "$fact" --json | jq -e '.result.actions[-1] |
    .completed.outcome=="failed" and .data.error=="network" and .data.observed=="2"' >/dev/null
run doctor

#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_DATA_HOME="$tmp/data" LOREBIN_AGENT=owner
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
task=$(run add 'Approve deletion' --require-check)
statement=$(run timeline "$task" --json | jq -r '.result.statement')
run edit "$task" --add-tag authorization >/dev/null
test "$statement" = "$(run timeline "$task" --json | jq -r '.result.statement')"
run edit "$task" --title 'Approve cleanup' >/dev/null
run edit "$task" --title 'Approve deletion' >/dev/null
test "$statement" != "$(run timeline "$task" --json | jq -r '.result.statement')"
dependent=$(run add 'Clean up exports' --requires "$task")
watch=$(run add 'Monitor the decision' --type note)
plan=$(run timeline "$watch" --plan notify --closed "$task")
claim=$(run claim "$task")
reject finish "$claim" --result unknown
reject finish "$claim" --result cancelled --commit abcdef1
run finish "$claim" --result cancelled >/dev/null
run show "$task" --json | jq -e '.result | .record.status=="CLOSED" and .workflow.result=="cancelled" and (.workflow.state | has("cancelled"))' >/dev/null
run timeline "$watch" --start "$plan" >/dev/null
run timeline "$watch" --complete "$plan" >/dev/null
run sync >/dev/null
test "$dependent" = "$(run list --blocked --quiet)"
run show "$dependent" --handoff --json | jq -e --arg task "$task" '.result.unresolved==[$task]' >/dev/null
reject claim "$dependent"
run reopen "$task" >/dev/null
reject claim "$dependent"
claim=$(run claim "$task")
run report "$claim" --check passed >/dev/null
run finish "$claim" --result completed >/dev/null
test "$dependent" = "$(run list --ready --quiet)"
run timeline "$task" --json | jq -e '.result.actions | map(select(.action=="close") | .data.result)==["cancelled","completed"]' >/dev/null
run reopen "$task" >/dev/null
reject claim "$dependent"
run doctor

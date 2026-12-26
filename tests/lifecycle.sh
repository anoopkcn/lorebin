#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
pid=
cleanup() {
    if [ -n "$pid" ]; then
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    fi
    rm -rf "$tmp"
}
trap cleanup EXIT
export HOME="$tmp/home" XDG_DATA_HOME="$tmp/data"
unset LOREBIN_TOKEN LOREBIN_AGENT
mkdir "$HOME" "$tmp/local" "$tmp/host"
cd "$tmp"
reject() {
    code=0
    expected=$1
    shift
    "$@" >out 2>err || code=$?
    test "$code" = "$expected"
    test ! -s out
}
local_bin() {
    "$bin" --root local "$@"
}
task_body() {
    local_bin show "$1" --format markdown
}
local_bin project --init >/dev/null
reject 2 local_bin review
reject 2 local_bin add "Invalid" --review unknown
reject 2 local_bin add "Invalid" --type fact --review human
suggestion=$(local_bin add "Check the plan" --review human --inbox)
reject 4 local_bin claim "$suggestion"
human=$(local_bin accept "$suggestion")
claim=$(local_bin claim "$suggestion")
test "$human" = "$(local_bin finish "$claim" --message "Ready for review")"
test "$human" = "$(local_bin list --needs-me --quiet)"
local_bin show "$suggestion" --handoff --json | jq -e --arg id "$human" '
    .result | .record.id == $id and .available_actions == ["accept","request_changes"] and .workflow.state.submitted.implementer != null' >/dev/null
test -z "$(local_bin list --records --type task --quiet)"
reject 4 local_bin claim "$human"
reject 4 local_bin edit "$human" --title "Switched result"
merged=$(local_bin add "Clarify the plan" --inbox)
reject 4 local_bin accept "$merged" --into "$human" --preview
rev=$(local_bin show "$human" --json | jq -er .result.record.revision)
local_bin review "$suggestion" --request --message "Test Windows line endings" --revision "$rev" >/dev/null
task_body "$human" | grep -q 'Test Windows line endings'
claim=$(local_bin claim "$human")
local_bin finish "$claim" --commit 0abcdef >/dev/null
reject 5 local_bin accept "$human" --revision "$rev"
local_bin accept "$human" --request-id approve >/dev/null
local_bin accept "$human" --request-id approve >/dev/null
test "$human" = "$(local_bin list --records --type task --quiet)"
test "$merged" = "$(local_bin list --needs-me --quiet)"
test "$human" = "$(local_bin reopen "$suggestion")"
task_body "$human" >reopened
test "$(grep -Ec '^- (APPROVED-BY|COMMIT|PHASE|IMPLEMENTER):' reopened)" = 0
grep -q '^- REVIEW: human' reopened
rev=$(local_bin accept "$merged" --into "$human" --preview --json | jq -er .result.revision)
claim=$(local_bin claim "$human")
reject 4 local_bin accept "$merged" --into "$human" --revision "$rev"
local_bin show "$merged" --json | jq -e '.result.status == "pending" and .result.record_id == null' >/dev/null
local_bin claim "$claim" --release >/dev/null
local_bin accept "$merged" --into "$human" --revision "$rev" >/dev/null
claim=$(local_bin claim "$human")
test "$human" = "$(local_bin accept "$merged" --into "$human" --revision "$rev")"
local_bin claim "$claim" --release >/dev/null
reject 4 local_bin claim "$merged"

task=$(local_bin add "Read config" --review independent --tag config)
author_claim=$(local_bin claim "$task" --agent alice)
local_bin finish "$author_claim" --agent alice --commit 1234567 >/dev/null
reject 4 local_bin accept "$task"
reject 4 local_bin claim "$task" --agent alice
local_bin show "$task" --agent alice --json | jq -e '.result.blocked_actions | any(.action=="claim" and .reason=="NotReady")' >/dev/null
local_bin show "$task" --agent bob --json | jq -e '.result.available_actions | index("claim") != null' >/dev/null
test -z "$(local_bin list --ready --tag config --agent alice --quiet)"
test -z "$(local_bin claim --review --agent alice --quiet)"
test -z "$(local_bin claim --tag config --agent bob --quiet)"
test "$task" = "$(local_bin list --ready --tag config --agent bob --quiet)"
review=$(local_bin claim --review --agent bob --json | jq -er '
    .result | select(.workflow.state.review.submission | .implementer=="alice" and .commit=="1234567") | .id')
reject 4 local_bin finish "$review" --agent bob
local_bin add "Check result" --claim "$review" --agent bob --check passed >/dev/null
reject 5 local_bin finish "$review" --agent bob --commit 1234568
local_bin finish "$review" --agent bob --commit 1234567 >/dev/null
local_bin timeline "$task" --json | jq -e '.result.actions[-1] | .action=="review_passed" and .completed.actor=="bob"' >/dev/null

checked=$(local_bin add "Check evidence" --review both --require-check)
submit_checked() {
    lease=$(local_bin claim "$checked" --agent alice)
    evidence=$(local_bin add "Check result" --claim "$lease" --agent alice --check passed)
    local_bin finish "$lease" --agent alice >/dev/null
    local_bin timeline "$checked" --json | jq -e --arg note "$evidence" '.result.actions[-1] | .action=="submit" and (.data.check|startswith($note+"@"))' >/dev/null
}
submit_checked
local_bin edit "$evidence" --title "Edited check" >/dev/null
reject 5 local_bin accept "$checked"
local_bin show "$checked" --json | jq -e '.result.blocked_actions | any(.action=="accept" and .reason=="StaleRevision")' >/dev/null
local_bin review "$checked" --request --message "Rerun the check" >/dev/null
submit_checked
local_bin accept "$checked" >/dev/null
review=$(local_bin claim "$checked" --agent bob)
local_bin add "Check result" --claim "$review" --agent bob --check passed >/dev/null
local_bin edit "$evidence" --title "Edited again" >/dev/null
local_bin show "$review" --agent bob --json | jq -e '.result.blocked_actions | any(.action=="finish" and .reason=="StaleRevision")' >/dev/null
reject 5 local_bin finish "$review" --agent bob
local_bin review "$checked" --request --agent bob --message "Rerun it again" >/dev/null

plain=$(local_bin add "No review")
lease=$(local_bin claim "$plain")
local_bin finish "$lease" --commit 0abcdef >/dev/null
local_bin reopen "$plain" >/dev/null
lease=$(local_bin claim "$plain")
local_bin finish "$lease" >/dev/null
test "$(task_body "$plain" | grep -c '^- COMMIT:')" = 0

host() {
    "$bin" --root host "$@"
}
author() {
    LOREBIN_TOKEN="$author_token" "$bin" --root author "$@"
}
reviewer() {
    LOREBIN_TOKEN="$reviewer_token" "$bin" --root reviewer "$@"
}
export GIT_CONFIG_NOSYSTEM=1
git init -q host
git -C host config user.name Tester
git -C host config user.email test@example.org
git -C host config commit.gpgsign false
git -C host config core.autocrlf false
git -C host commit -qm "Start the config project so workers can share a Git history" --allow-empty
git -C host worktree add -q -b cfg/config ../author
git -C host worktree add -q --detach ../reviewer
host project --init >/dev/null
author_token=$(host policy --grant alice --role worker)
reviewer_token=$(host policy --grant bob --role worker)
"$bin" --root host serve --listen unix:host.sock 2>host.log &
pid=$!
for attempt in 1 2 3 4 5 6 7 8 9 10; do
    if grep -q Serving host.log; then break; fi
    sleep 0.1
done
author project --join unix:host.sock >/dev/null
reviewer project --join unix:host.sock >/dev/null
socket_fact=$(host add "Use the custom socket exchange" --type fact --context tool.zig=0.17.1)
plan=$(host timeline "$socket_fact" --plan verify --changed tool.zig)
reject 1 author timeline "$socket_fact" --plan another
test "$socket_fact" = "$(author list --needs-me --tool zig=0.18.0 --quiet)"
author timeline "$socket_fact" --start "$plan" --tool zig=0.18.0 >/dev/null
reject 1 reviewer timeline "$socket_fact" --cancel "$plan"
author timeline "$socket_fact" --complete "$plan" --outcome failed >/dev/null
host timeline "$socket_fact" --json | jq -e '.result.actions[-1] | .completed.actor=="alice" and .completed.outcome=="failed"' >/dev/null
sample=$(host add "Socket smoke test" --type note --context tool.zig=0.17.1)
policy=$(host add "Use sockets" --type rule --subject client.socket --data '{"enabled":true}')
judgment=$(author timeline "$socket_fact" --assess consistent --note "$sample")
reviewer timeline "$socket_fact" --json | jq -e --arg j "$judgment" '.result.assessments[0] | .id==$j and .standing=="current" and .applicability=="here"' >/dev/null
reject 1 reviewer timeline "$socket_fact" --withdraw --assessment "$judgment"
reject 1 author timeline "$sample" --withdraw
reject 1 author timeline "$policy" --hold
author timeline "$socket_fact" --withdraw --assessment "$judgment" >/dev/null
host timeline "$socket_fact" --json | jq -e '.result.assessments[0].standing=="withdrawn"' >/dev/null
task=$(host add "Load config" --slug config --tag cfg --review both --require-check)
dependent=$(host add "Start CLI" --requires config)
implementation=$(author claim --tag cfg)
reject 1 author finish "$implementation" --result cancelled
reject 4 author finish "$implementation"
printf 'name=demo\r\n' >author/config
git -C author add config
git -C author commit -qm "Add a name to test the config reader"
first=$(git -C author rev-parse HEAD)
author add "Check result" --claim "$implementation" --check passed >/dev/null
author finish "$implementation" --commit "$first" --request-id submit >/dev/null
test "$task" = "$(author finish "$implementation" --commit "$first" --request-id submit)"
reject 5 author finish "$implementation" --commit 1234568 --request-id submit
test "$dependent" = "$(host list --blocked --quiet)"
test -z "$(reviewer list --ready --quiet)"
reject 1 author accept "$task"
host accept config >/dev/null
test "$task" = "$(reviewer list --needs-me --quiet)"
test -z "$(author list --needs-me --quiet)"
reject 4 author claim "$task" --agent forged
reject 4 author claim "$dependent"
reviewer claim "$task" --json >claim.json
review=$(jq -er .result.id claim.json)
git -C reviewer checkout -q --detach "$(jq -er .result.workflow.state.review.submission.commit claim.json)"
test "$(git -C reviewer rev-parse HEAD)" = "$first"
test "$(cat reviewer/config)" != "name=demo"
reviewer add "Check result" --claim "$review" --check failed --message "Carriage return in name" >/dev/null
reject 4 reviewer finish "$review"
reviewer claim "$review" --release --reason "Recheck the config reader" >/dev/null
host show config --format markdown >rework
host timeline "$task" --json | jq -e '
    .result | .actions[-1].action=="edit" and .actions[-1].statement==.statement and
    (.actions[-2] | .action=="request_changes" and .completed.outcome=="failed" and .data.check!=null)
' >/dev/null
grep -q 'Recheck the config reader' rework
test "$(grep -Ec '^- (APPROVED-BY|COMMIT|IMPLEMENTER):' rework)" = 0
test "$task" = "$(host list --ready --quiet)"
implementation=$(author claim config)
reject 4 author finish "$implementation"
author add "Check result" --claim "$implementation" --check passed >/dev/null
printf 'name=demo\n' >author/config
git -C author commit -qam "Use a newline so the config reader gets the exact name"
fixed=$(git -C author rev-parse HEAD)
author finish "$implementation" --commit "$fixed" >/dev/null
reject 4 reviewer claim "$task"
host accept config >/dev/null
reviewer claim --review --json >claim.json
review=$(jq -er .result.id claim.json)
git -C reviewer checkout -q --detach "$(jq -er .result.workflow.state.review.submission.commit claim.json)"
test "$(git -C reviewer rev-parse HEAD)" = "$fixed"
test "$(cat reviewer/config)" = "name=demo"
reject 4 reviewer finish "$review"
reviewer add "Check result" --claim "$review" --check passed >/dev/null
reviewer finish "$review" --message "Both inputs passed" >/dev/null
test "$dependent" = "$(host list --ready --quiet)"
test "$task" = "$(host list --records --type task --quiet)"
host show config --format markdown >closed
grep -q '^- STATUS: CLOSED' closed
host timeline "$task" --json | jq -e --arg fixed "$fixed" '
    .result.actions | map(select(.action=="submit" or .action=="approve" or .action=="review_passed" or .action=="request_changes")) |
    map(.action)==["submit","approve","request_changes","submit","approve","review_passed"] and
    .[0].id!=.[3].id and .[3].data.commit==$fixed and .[5].data.commit==$fixed and
    .[3].id==.[4].data.submission and .[3].id==.[5].data.submission and
    (.[3].statement | length)==64 and .[3].statement==.[4].statement and .[4].statement==.[5].statement and
    .[5].completed.actor=="bob" and .[5].data.message=="Both inputs passed" and .[5].data.check!=null' >/dev/null
grep -q 'Carriage return in name' closed
grep -q 'Recheck the config reader' closed
host show "$task" --history --json | jq -e '
    .workflows[0].workflow.state.completed.reviewed.actor != null and
    .claims[2].status == "released" and
    .claims[2].reason == "Recheck the config reader" and
    .reports[2].claim == .claims[2].id and
    [.reports[].check] == ["passed","passed","failed","passed"]' >/dev/null
suggestion=$(author add "Repeat checks" --inbox)
prefix=$(host list --needs-me --json | jq -er '.result.suggestions[0].short_id')
record=$(host accept "$prefix")
host show "$prefix" --history --json | jq -e --arg id "$record" '.result.record_id == $id' >/dev/null
reviewer sync >/dev/null
test "$record" = "$(reviewer show "$suggestion" --handoff --quiet)"
lease=$(reviewer claim "$suggestion")
test "$record" = "$(reviewer finish "$lease")"
test "$record" = "$(host reopen "$suggestion")"

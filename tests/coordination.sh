#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d /tmp/lorebin-coordination.XXXXXXXX)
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
mkdir -p "$HOME" "$tmp/local" "$tmp/host" "$tmp/east" "$tmp/west" "$tmp/reader"
cd "$tmp"
local_bin() {
    "$bin" --root local "$@"
}
host() {
    "$bin" --root host "$@"
}
east() {
    LOREBIN_TOKEN="$alpha" "$bin" --root east "$@"
}
west() {
    LOREBIN_TOKEN="$beta" "$bin" --root west "$@"
}
reader() {
    LOREBIN_TOKEN="$readonly" "$bin" --root reader "$@"
}
south() {
    LOREBIN_TOKEN="$gamma" "$bin" --root south "$@"
}
reject() {
    expected=$1
    shift
    code=0
    "$@" >out 2>err || code=$?
    test "$code" = "$expected"
    test ! -s out
}
local_bin project --init >/dev/null
test "$(local_bin list --type task --json | jq -r '.result|length')" = 0
for old in status verify done resume suggestion new todo why similar work record proposal remember inbox records version init history ref explain request reply withdraw process renew release; do
    reject 2 local_bin "$old" --help
done
reject 2 local_bin list --records --ready
reject 2 local_bin project acceptance
reject 2 local_bin add "Retired flag" --propose
reject 2 local_bin list --proposals
reject 2 local_bin add "Retired flag" --suggest
reject 2 local_bin report c-0123456789ab --check passed
grep -Fq 'lorebin add TITLE --claim CLAIM' err
reject 2 local_bin add "Retired flag" --check
grep -Fq -- '--unique' err
reject 2 local_bin add "Wrong destination" --outbox
reject 2 local_bin draft --submit d-0123456789ab
grep -Fq 'lorebin add DRAFT' err
reject 3 local_bin add d-0123456789ab
reject 3 local_bin remove d-0123456789ab
reject 2 local_bin add d-cafe
grep -Fq -- '--drafts' err
reject 2 local_bin add d-cafe --type fact
test -z "$(local_bin list --all --quiet)"
for flag in --suggestions --sent --both; do
    reject 2 local_bin list "$flag"
done
reject 2 local_bin add "Repeated flag" --inbox --inbox
reject 2 local_bin list --inbox --inbox
reject 2 local_bin list --outbox --outbox
reject 2 local_bin project --status --list
reject 2 local_bin doctor --advice
reject 2 local_bin doctor --stale
reject 2 local_bin timeline nowhere --verify --plan verify
reject 2 local_bin show nowhere --evidence --now
local_bin --help --all >help
test "$(grep -Ec '^  (status|verify)( |$)' help)" = 0
grep -Fq -- '[--inbox]' help
grep -Fq -- '[--outbox]' help
test "$(grep -Eic 'propos|--suggest|--sent|--both' help)" = 0
reject 2 local_bin add "Retired alias" -e
reject 2 local_bin list -a
reject 2 local_bin policy show
reject 2 local_bin policy --grant dev --role worker --revoke dev
reject 2 local_bin project --join host --leave
reject 2 local_bin project --init --fork
reject 2 local_bin project --list --connections
reject 2 local_bin skill --setup --remove
t=$(local_bin add "First task" --require-check --tag test --request-id create)
test "$t" = "$(local_bin add "First task" --require-check --tag test --request-id create)"
reject 5 local_bin add "Different" --request-id create
other=$(local_bin add "Second task" --requires "$t")
reject 4 local_bin claim "$other"
local_bin claim --agent alice --request-id alice --tag test --json >one &
one=$!
local_bin claim --agent bob --request-id bob --tag test --json >two &
two=$!
wait "$one"
wait "$two"
jq -es 'map(.result.empty)|sort == [false,true]' one two >/dev/null
owner=$(jq -r '.result.claim.actor // empty' one two)
claim=$(jq -r '.result.id // empty' one two)
echo "$claim" | grep -Eq '^c-[0-9a-hjkmnp-tv-z]{12}$'
reject 2 local_bin add "Reserved slug" --slug "$claim"
local_bin show "$t" --json | jq -e --arg id "$claim" '.result | .claim.id == $id and (has("attempt") | not)' >/dev/null
local_bin show "$t" | grep -Fq "claimed by $owner"
local_bin show "$claim" | grep -Fxq "Active, held by $owner"
test "$claim" = "$(local_bin claim --agent "$owner" --request-id "$owner" --tag test)"
test "$t" = "$(local_bin list --mine --agent "$owner" --quiet)"
local_bin list --ready --json | jq -e '.result == [] and .claims == []' >/dev/null
local_bin list --type task --tag missing --json | jq -e '.result == [] and .claims == []' >/dev/null
local_bin list --type task --tag test --json | jq -e --arg task "$t" '[.result[].id] == [$task] and [.claims[].task] == [$task]' >/dev/null
local_bin project --status --json | jq -e '.result | .mode=="standalone" and .open==2 and (.claims|length)==1' >/dev/null
reject 2 local_bin claim "$claim" --renew --release --agent "$owner"
reject 2 local_bin claim "$claim" --release --release --agent "$owner"
reject 2 local_bin claim "$claim" --renew --review --agent "$owner"
grep -Fq 'lorebin claim --help' err
reject 2 local_bin show "$t" --history --references
reject 2 local_bin tree "$t" --full
grep -Fq 'lorebin tree --help' err
reject 1 local_bin claim "$claim" --renew --agent wrong
local_bin claim "$claim" --renew --agent "$owner" --lease 60 >/dev/null
mv "$XDG_DATA_HOME/lorebin/index.sqlite" old-index
local_bin sync >/dev/null
reject 4 local_bin claim "$t"
local_bin claim "$claim" --release --agent "$owner" --reason "Switching machines" >/dev/null
local_bin show "$claim" --json | jq -e '.result.claim.reason=="Switching machines"' >/dev/null
reject 5 local_bin finish "$claim" --agent "$owner"
short=$(local_bin claim "$t" --lease 1)
sleep 1
reject 5 local_bin claim "$short" --renew
active=$(local_bin claim "$t")
local_bin show "$active" --json | jq -e '.result.claim.number == 3' >/dev/null
reject 5 local_bin add "Check result" --claim "$short" --check passed
reject 4 local_bin edit "$t" --title "Clobber"
reject 4 local_bin finish "$active"
failed=$(local_bin add "Check result" --claim "$active" --check failed --message "Import stopped" --subject csv.rows --context os=macos --command "count rows")
local_bin show "$failed" --format markdown >note
grep -Fxq -- '- SUBJECT: csv.rows' note
grep -Fxq -- '- CONTEXT: os=macos' note
grep -Fxq -- '- COMMAND: count rows' note
reject 4 local_bin finish "$active"
finding=$(local_bin add "Seven rows fit" --type fact --claim "$active" --link "$failed" --evidence "Counted rows")
followup=$(local_bin add "Count eight rows" --type task --claim "$active" --require-check)
limit=$(local_bin add "Stop at seven rows" --type rule --claim "$active" --link "$finding")
revision=$(local_bin show "$t" --json | jq -er .result.record.revision)
for saved in "$finding" "$followup" "$limit"; do
    local_bin show "$saved" --format markdown >record
    grep -Fxq -- "- CLAIM: $active" record
    grep -Fxq -- "- SOURCE: $t@$revision" record
    test "$(grep -Ec '^- (PRODUCER|RUN|EVENT):|^- CHECK: (recorded|passed|failed)$' record)" = 0
done
local_bin remove "$followup" >/dev/null
local_bin tree "$finding" --depth 1 --relation explains --json | jq -e --arg note "$failed" '.result.matches[1:] | map(.record.id) == [$note]' >/dev/null
local_bin tree "$limit" --depth 1 --relation assumes --json | jq -e --arg fact "$finding" '.result.matches[1:] | map(.record.id) == [$fact]' >/dev/null
reject 4 local_bin finish "$active"
progress=$(local_bin add "Tried again" --claim "$active" --link "$failed")
local_bin show "$progress" --format markdown >record
grep -Fxq -- '- TYPE: note' record
grep -Fxq -- '- CHECK: recorded' record
grep -Fxq -- "- REVISITS: $failed" record
reject 2 local_bin add "No claim" --check passed
reject 2 local_bin add "No claim" --revision "$revision"
reject 2 local_bin add "Unknown outcome" --claim "$active" --check maybe
reject 2 local_bin add "Wrong type" --type fact --claim "$active" --check passed
reject 2 local_bin add "Two runs" --claim "$active" --producer importer --run r1
reject 2 local_bin add "Suggestion" --claim "$active" --inbox
reject 2 local_bin add "Draft" --claim "$active" --draft
reject 1 local_bin add "Another worker" --claim "$active" --agent mallory
reject 5 local_bin add "Old task" --claim "$active" --revision "$(printf '%064d' 0)"
reject 4 local_bin add "Seven rows fit" --type fact --claim "$active" --unique
report=$(local_bin add "Check result" --claim "$active" --metric rows=7 --check passed --request-id report)
local_bin show "$report" --format markdown | grep -Fq -- "- CLAIM: $active"
local_bin show "$t" --history --json | jq -e --arg report "$report" --arg fact "$finding" '
    (.reports[0] | .id == $report and .check == "passed") and (.reports | any(.id == $fact and .check == "recorded"))' >/dev/null
local_bin finish "$active" --message "Seven rows" --request-id finish >finished
local_bin timeline "$t" --json | jq -e --arg id "$active" '.result.actions[-1].data.claim == $id' >/dev/null
test "$report" = "$(local_bin add "Check result" --claim "$active" --metric rows=7 --check passed --request-id report)"
test "$t" = "$(local_bin finish "$active" --message "Seven rows" --request-id finish)"
test "$other" = "$(local_bin list --ready --quiet)"
rev=$(local_bin show "$t" --history --json | jq -er '.result[1].revision')
local_bin show "$t" --revision "$rev" --format markdown | grep -q 'STATUS: OPEN'
reject 2 local_bin show "$active" --revision "$rev"
reject 3 local_bin show "$t" --revision missing
local_bin show "$t" --revision "$(printf '%.12s' "$rev")" --format markdown | grep -q 'STATUS: OPEN'
local_bin show "$t" --revision "$rev" --json >full
local_bin show "$t" --revision "$(printf '%.12s' "$rev")" --json | cmp - full
reject 2 local_bin show "$t" --revision "$(printf '%.3s' "$rev")"
grep -Fq 'first 4 characters' err
reject 3 local_bin show "$t" --revision "$(printf '%s' "$rev" | cut -c1-12 | tr '0-9a-f' '1-9a-f0')"
reject 2 local_bin edit "$t" --reopen
reject 2 local_bin reopen "$t" --title "Unexpected change"
reject 5 local_bin reopen "$t" --revision "$rev"
local_bin reopen "$t" --request-id reopen >/dev/null
test "$t" = "$(local_bin reopen "$t" --request-id reopen)"
reject 4 local_bin claim "$other"
private=$(local_bin edit "$other" --title "Private" --draft)
local_bin edit "$other" --title "Newer" >/dev/null
reject 5 local_bin add "$private"
local_bin show "$private" --json | jq -e '.result.title == "Private"' >/dev/null
reject 2 local_bin remove "$private" --dry-run
reject 2 local_bin remove "${private%????}"
grep -Fq "lorebin remove $private" err
test "$private" = "$(local_bin list --drafts --quiet)"
reject 4 env LOREBIN_ALLOW_WRITES=remove "$bin" --root local remove "$private"
test "$private" = "$(LOREBIN_ALLOW_WRITES=remove.draft local_bin remove "$private")"
test -z "$(local_bin list --drafts --quiet)"
titled=$(local_bin add --type fact -- d-cafe)
private=$(local_bin edit "$titled" --title "Revised title" --draft)
for form in "$private" "--inbox $private" "$private --inbox"; do
    reject 4 env LOREBIN_ALLOW_WRITES=add,add.draft,add.inbox,edit "$bin" --root local add $form
done
reject 2 local_bin add "$private" --tag extra
suggested_edit=$(local_bin edit "$titled" --title "Inbox title" --draft)
review=$(local_bin add "$suggested_edit" --inbox)
test "$review" = "$(local_bin list --inbox --status pending --quiet)"
local_bin dismiss "$review" >/dev/null
local_bin show "$titled" --json | jq -e '.result.record.title == "d-cafe"' >/dev/null
test "$titled" = "$(LOREBIN_ALLOW_WRITES=add.submit local_bin add "${private%????}")"
local_bin show "$titled" --json | jq -e '.result.record.title == "Revised title"' >/dev/null
test -z "$(local_bin list --drafts --quiet)"
reject 3 local_bin add "$private"
local_bin remove "$titled" >/dev/null
retired=$(local_bin add --type fact "Saved revision")
saved=$(local_bin show "$retired" --history --quiet)
local_bin show "$retired" --format markdown >before
local_bin remove "$retired" --revision "$saved" >/dev/null
reject 3 local_bin show "$retired"
test "$saved" = "$(local_bin show "$retired" --history --quiet)"
local_bin show "$retired" --revision "$saved" --format markdown | cmp - before
suggestion=$(local_bin add "Suggested" --inbox)
reject 2 local_bin accept --automatic
local_bin policy --acceptance disabled >/dev/null
"$bin" project --forget local >/dev/null
local_bin policy --json | jq -e '.result.acceptance=="disabled"' >/dev/null
reject 2 local_bin accept "$suggestion"
test "$suggestion" = "$(local_bin list --inbox --status pending --quiet)"
local_bin policy --acceptance automatic >/dev/null
reject 2 local_bin review "$suggestion" --request --reply --message "Conflicting actions"
reject 2 local_bin dismiss "$suggestion" --withdraw --withdraw
reject 2 local_bin accept "$suggestion" --automatic
test "$suggestion" = "$(local_bin accept --automatic --dry-run --quiet)"
local_bin accept --automatic >/dev/null
test -z "$(local_bin list --inbox --status pending --quiet)"
draft=$(local_bin add "Review locally" --draft --metric count=1)
suggestion=$(local_bin add "$draft" --inbox)
test "$suggestion" = "$(local_bin list --inbox --status pending --quiet)"
local_bin dismiss "$suggestion" >/dev/null
measurement() {
    local_bin add "$1" --subject relay.queue --producer importer --run "$2" --event "$3" --unit "$4" --metric "time=$5"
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
cite=$(local_bin add --type fact "Pinned finding" --source "$begin@$hash")
local_bin show "$cite" --full --json | jq -e --arg rev "$hash" '.result.links[0].revision==$rev' >/dev/null
local_bin edit "$begin" --data '{"time":{"value":6,"unit":"utc_s"}}' >/dev/null
reject 5 local_bin add --type fact "Stale" --source "$begin@$hash"
local_bin show "$begin" --revision "$hash" --full --json | jq -e '.result.content | .execution.producer=="importer" and .execution.run=="r2" and .data.time.value==5' >/dev/null
local_bin query "SELECT value FROM properties WHERE name='RUN' AND value='r2'" --json | jq -e '.result.rows|length==4' >/dev/null
last=$(local_bin add "Another available task")
local_bin claim "$t" >/dev/null
local_bin claim "$last" >/dev/null
local_bin list --type task --json | jq -e --arg first "$t" --arg last "$last" '[.claims[].task] == [.result[].id | select(. == $first or . == $last)]' >/dev/null
local_bin list --mine --reverse --limit 1 --json | jq -e '(.result | length) == 1 and [.claims[].task] == [.result[].id]' >/dev/null
host project --init >/dev/null
task=$(host add "Shared task" --require-check)
alpha=$(host policy --grant alpha --role worker)
beta=$(host policy --grant beta --role editor)
readonly=$(host policy --grant observer --role reader)
port=$((21500 + $$ % 18000))
url="http://127.0.0.1:$port"
listen="127.0.0.1:$port"
start() {
    host_log="$tmp/server.log"
    : >"$host_log"
    "$bin" --root host serve --listen "$listen" "$@" 2>"$host_log" &
    pid=$!
    for attempt in 1 2 3 4 5 6 7 8 9 10; do
        if grep -q Serving "$host_log"; then return; fi
        sleep 0.1
    done
    cat "$host_log"
    exit 1
}
stop() {
    kill "$pid"
    wait "$pid" 2>/dev/null || true
    pid=
}
start
reject 1 "$bin" --root reader project --join "$url"
east project --join "$url" >/dev/null
west project --join "$url" >/dev/null
west project --status --json | jq -e '.result.mode=="joined" and .result.actor=="beta"' >/dev/null
reader project --join "$url" >/dev/null
mirror="reader/.lorebin/records/$task/RECORD.md"
ln "$mirror" unchanged
reader sync >/dev/null
test "$mirror" -ef unchanged
mv "$mirror" missing
mkdir "$mirror"
reject 1 reader sync
rmdir "$mirror"
reader show "$task" >/dev/null
cmp "$mirror" missing
sed 's/Shared task/Edited task/g' missing >"$mirror"
touch -r missing "$mirror"
reject 5 reader sync
grep -q 'Edited task' "$mirror"
mv missing "$mirror"
reader sync >/dev/null
mkdir copy
cp -R host/.lorebin/records copy/records
mkdir copy/.lorebin
mv copy/records copy/.lorebin/
cp host/.lorebin/id copy/.lorebin/id
"$bin" --root copy edit "$task" --title "Unpublished correction" >/dev/null
LOREBIN_TOKEN="$beta" "$bin" --root copy project --join "$url" >/dev/null
"$bin" --root copy list --drafts --json | jq -e '.result[0].title=="Unpublished correction"' >/dev/null
LOREBIN_TOKEN="$beta" "$bin" --root copy show "$task" --json | jq -e '.result.record.title=="Shared task"' >/dev/null
"$bin" --root copy project --leave >/dev/null
"$bin" --root copy show "$task" --json | jq -e '.result.record.title=="Unpublished correction"' >/dev/null
reject 4 env LOREBIN_TOKEN="$beta" "$bin" --root local project --join "$url"
reject 1 reader claim
reject 4 west add --type fact "Restricted derivation" --source "$(cat local/.lorebin/id)/$begin"
reject 1 reader add "Direct write"
east add "Replayed observation" --type note --verified now --unique --request-id observation --json >saved
east add "Replayed observation" --type note --verified now --unique --request-id observation --json | cmp - saved
reject 5 east add "Different observation" --type note --verified now --unique --request-id observation
observation=$(jq -er .result.id saved)
revision=$(jq -er .result.revision saved)
west sync >/dev/null
west edit "$observation" --revision "$revision" --title Revised --request-id revised --json >edited
west edit "$observation" --revision "$revision" --title Revised --request-id revised --json | cmp - edited
reject 5 west edit "$observation" --revision "$revision" --title Changed --request-id revised
west remove "$observation" --request-id removed --json >removed
west remove "$observation" --request-id removed --json | cmp - removed
east add "Replayed observation" --type note --verified now --unique --request-id observation --json | cmp - saved
test ! -e "host/.lorebin/records/$observation"
for type in task note fact rule; do
    added=$(east add "Worker $type" --type "$type")
    reader show "$added" --full --json | jq -e --arg type "$type" '.result.memory.type == $type' >/dev/null
    revision=$(host show "$added" --json | jq -er .result.record.revision)
    if test "$type" = rule; then
        reject 1 east add "Replacement" --type rule --supersedes "$added"
        reject 1 west edit "$added" --title "Changed"
    fi
    host remove "$added" --revision "$revision" >/dev/null
done
reject 1 east policy --grant mallory --role owner
reject 1 east project --fork
east claim --request-id a --agent forged --json >a &
a=$!
west claim --request-id b --json >b &
b=$!
wait "$a"
wait "$b"
jq -es 'map(.result.empty)|sort == [false,true]' a b >/dev/null
if jq -e '.result.empty' a >/dev/null; then
    winner=west
    loser=east
    key=b
    actor=beta
else
    winner=east
    loser=west
    key=a
    actor=alpha
fi
claim=$(jq -er '.result.claim.id' "$key")
test "$actor" = "$(jq -er '.result.claim.actor' "$key")"
reader show "$task" | grep -Fq "claimed by $actor"
reader timeline "$task" --read-only --json | jq -e '.result | .available_actions == [] and (.blocked_actions | any(.reason=="AccessDenied"))' >/dev/null
"$winner" show "$claim" --json | jq -e '.result | .available_actions == ["add","renew","release"] and .blocked_actions == [{"action":"finish","reason":"CheckRequired"}]' >/dev/null
reader list --json | jq -e --arg task "$task" --arg actor "$actor" '
    .result | .tasks == [.tasks[0]] and .tasks[0].id == $task and .tasks[0].status == "claimed" and .tasks[0].actor == $actor
' >/dev/null
reject 1 "$loser" finish "$claim"
reject 4 "$winner" finish "$claim"
limit=$("$winner" add "Rule out the shared limit" --type rule --claim "$claim")
found=$("$winner" add "Ten rows fit" --type fact --claim "$claim" --request-id found)
test "$found" = "$("$winner" add "Ten rows fit" --type fact --claim "$claim" --request-id found)"
if test "$actor" = alpha; then
    reject 1 "$winner" add "Replace the limit" --type rule --claim "$claim" --supersedes "$limit"
fi
followup=$("$winner" add "Count shared rows" --type task --claim "$claim")
report=$("$winner" add "Check result" --claim "$claim" --check passed --metric rows=10 --request-id verified)
stop
host_task="host/.lorebin/records/$task/RECORD.md"
cp -p "$host_task" original-task
sed 's/Shared task/Edited task/g' original-task >"$host_task"
touch -r original-task "$host_task"
reject 5 host serve --listen unix:conflicting.sock
grep -q 'Edited task' "$host_task"
mv original-task "$host_task"
mv "host/.lorebin/records/$report" previous-projection
start
test -s "host/.lorebin/records/$report/RECORD.md"
test "$claim" = "$("$winner" claim --request-id "$key")"
test "$task" = "$("$winner" finish "$claim" --verified now --request-id closed)"
test "$task" = "$("$winner" finish "$claim" --verified now --request-id closed)"
reader show "$task" --format markdown | grep -q 'STATUS: CLOSED'
reader show "$report" --format markdown | grep -Fq -- "- PRODUCER: $actor"
west edit "$found" --append Findings --message "Eleven rows fail." >/dev/null
west reopen "$task" >/dev/null
west edit "$task" --link "$followup" >/dev/null
test "$task" = "$(reader list --blocked --quiet)"
reject 2 west edit "$followup" --link "$task"
grep -Fq cycle err
west edit "$task" --unlink "$followup" >/dev/null
again=$(west claim "$task")
west add "Check result" --claim "$again" --check passed >/dev/null
west finish "$again" >/dev/null
for extra in "$followup" "$found" "$limit"; do
    host remove "$extra" >/dev/null
done
archived=$(west add --type fact "Shared revision")
revision=$(reader show "$archived" --history --quiet)
printf 'Log\n' >"host/.lorebin/records/$archived/log.txt"
west remove "$archived" --revision "$revision" >/dev/null 2>err
grep -Fq log.txt err
test ! -e "host/.lorebin/records/$archived"
reject 3 reader show "$archived"
reader show "$archived" --revision "$revision" --format markdown | grep -q 'Shared revision'
reject 3 reader show "$archived" --revision missing
guidance=$(west add 'Observation about the shared task' --type fact)
reader sync >/dev/null
reject 1 reader edit "$guidance" --link "$task"
west edit "$guidance" --link "$task" --json | jq -e '.links[0] | .relation=="guides" and .changed' >/dev/null
host tree "$guidance" --depth 1 --relation guides --json | jq -e --arg task "$task" '.result.matches[1:] | map(.record.id)==[$task]' >/dev/null
west edit "$guidance" --unlink "$task" >/dev/null
host show "$guidance" --full --json | jq -e '.result.links==[]' >/dev/null
newer=$(west add 'Later observation' --type fact --supersedes "$guidance")
reject 2 west remove "$newer"
grep -Fq "replaced $guidance" err
reject 2 host remove "$newer" --dry-run
west edit "$newer" --unlink "$guidance" >/dev/null
west remove "$newer" >/dev/null
reader sync >/dev/null
west remove "$guidance" >/dev/null
removed="reader/.lorebin/records/$guidance/RECORD.md"
cp "$removed" previous-guidance
printf '\nLocal changes.\n' >>"$removed"
reject 5 reader sync
grep -Fq 'Local changes.' "$removed"
mv previous-guidance "$removed"
reader sync >/dev/null
test ! -f "$removed"
suggested=$(east add --inbox "Review the workflow" --request-id suggest-work --json | jq -er '
    .result | select(.type == "task" and .status == "pending") | .id')
test "$suggested" = "$(east add --inbox "Review the workflow" --request-id suggest-work --quiet)"
west list --inbox --json | jq -e --arg id "$suggested" '.result | any(.id == $id and .kind == "task" and .status == "pending" and .actor == "alpha")' >/dev/null
test "$(west list --inbox)" = "$suggested [task] Review the workflow"
test -z "$(east list --inbox --quiet)"
test "$suggested" = "$(east list --outbox --type task --quiet)"
test -z "$(west list --outbox --quiet)"
west list --type task --json | jq -e '.result | all(.title != "Review the workflow")' >/dev/null
ongoing=$(west add "Check the shared inbox")
west list --inbox --json | jq -e --arg task "$ongoing" --arg suggestion "$suggested" '
    (.result | map(.id) | sort) == ([$task, $suggestion] | sort)' >/dev/null
test "$ongoing" = "$(east list --inbox --quiet)"
test "$ongoing" = "$(reader list --inbox --quiet)"
test "$suggested" = "$(west list --inbox --status pending --quiet)"
west remove "$ongoing" >/dev/null
east dismiss "$suggested" --withdraw >/dev/null
test -z "$(east list --outbox --quiet)"
test -z "$(east list --outbox --all --quiet)"
test "$(east list --status withdrawn)" = "$suggested [task] Review the workflow"
test "$suggested" = "$(west list --inbox --status withdrawn --quiet)"
suggestion=$(east add "Applied delta" --metric delta=3 --inbox)
later=$(east add "Second observation" --metric delta=4 --inbox)
private=$(east add --type fact "Keep in east" --draft)
east show "$private" | grep -Fxq "Private draft"
east show "$private" --format markdown | grep -Fxq '# Keep in east'
west show "$later" | grep -A1 -E "^$later \[note\] " | grep -Fxq "Pending suggestion"
east list --json | jq -e '.result | .suggestions == [] and .drafts == []' >/dev/null
east list --all --json | jq -e --arg draft "$private" '
    .result | [.drafts[].id] == [$draft] and [.suggestions[] | [.status, .direction]] == [["pending","sent"],["pending","sent"]]
' >/dev/null
west list --limit 1 --json | jq -e --arg later "$later" '
    .result | .drafts == [] and .counts.suggestions == 2 and [.suggestions[].id] == [$later] and .suggestions[0].direction == "received"
' >/dev/null
prefix=$(west list --limit 1 --json | jq -er '.result.suggestions[0].short_id')
west show "$prefix" --json | jq -e --arg id "$later" '.result.id == $id' >/dev/null
reject 2 west edit "$prefix"
grep -q 'standalone' err
reject 2 east edit "$suggestion"
reader list --all --json | jq -e '.result | .drafts == [] and .suggestions == [] and .records != []' >/dev/null
east remove "$private" >/dev/null
test "$later" = "$(west list --inbox --limit 1 --quiet)"
test "$suggestion" = "$(west list --inbox --reverse --limit 1 --quiet)"
east dismiss "$later" --withdraw >/dev/null
reject 1 east accept "$suggestion"
west review "$suggestion" --message "Private assessment" >/dev/null
west review "$suggestion" --request --message "Please confirm units" >/dev/null
east review "$suggestion" --reply --message "Counted rows" >/dev/null
east show "$suggestion" --history --json | jq -e '[.result.history[].event]==["suggest","request","reply"]' >/dev/null
west show "$suggestion" --history --json | jq -e '[.result.history[].event]==["suggest","review","request","reply"]' >/dev/null
reader policy --json | jq -e '.result.acceptance=="manual" and .result.grants==null' >/dev/null
accepted=$(west accept "$suggestion" --type note)
reader show "$accepted" --format markdown | grep -Fq '"delta":3'
host policy --acceptance automatic --from alpha --type note --require metric >/dev/null
auto=$(east add "Candidate observation" --metric samples=9 --inbox)
east add "Needs a metric" --type note --inbox >/dev/null
own=$(west add "Other sender" --metric samples=9 --inbox)
east add "Policy suggestion" --type rule --data '{"limit":12}' --inbox >/dev/null
test "$auto" = "$(west accept --automatic --dry-run --quiet)"
test "$auto" = "$(west accept --automatic --quiet)"
west list --status accepted --status withdrawn --limit 3 --json | jq -e --arg a "$auto" --arg b "$later" --arg c "$suggestion" '
    .result | map([.id, .status]) == [[$a,"accepted"],[$b,"withdrawn"],[$c,"accepted"]]' >/dev/null
test "$suggested" = "$(west list --status accepted --status withdrawn --reverse --limit 1 --quiet)"
west list --inbox --json | jq -e '.result | length == 2 and all(.actor == "alpha")' >/dev/null
test "$own" = "$(west list --outbox --quiet)"
test -z "$(east list --inbox --all --quiet)"
west list --all --json | jq -e --arg own "$own" '.result.suggestions | any(.id == $own and .direction == "sent")' >/dev/null
rule=$(east add "Suggested rule" --type rule --inbox)
west list --needs-me --json | jq -e --arg id "$rule" '.result.suggestions | any(.id == $id)' >/dev/null
reject 2 west accept "$rule"
added=$(west accept "$rule" --type rule --quiet)
revision=$(host show "$added" --json | jq -er .result.record.revision)
host remove "$added" --revision "$revision" >/dev/null
host policy --offline 60 >/dev/null
east sync >/dev/null
stop
east show "$task" --format markdown | grep -q 'STATUS: CLOSED'
reject 1 reader show "$task"
reject 1 east claim
reject 1 east add "Offline check" --type note --verified now --request-id offline-check --json
jq -e '.error | .code=="Offline" and .retryable' err >/dev/null
reject 1 east add "Offline suggestion" --type note --inbox --request-id offline-suggestion --json
jq -e '.error | .code=="Offline" and (.retryable | not)' err >/dev/null
draft=$(east add "Offline draft" --metric offline=1 --draft)
east edit "$draft" --title "Offline observation" >/dev/null
reject 1 east add "$draft" --inbox
test "$draft" = "$(east list --drafts --quiet)"
start --restore
reject 5 east add "Replayed observation" --type note --verified now --unique --request-id observation
reject 5 east claim --request-id a
east sync >/dev/null
reject 5 east claim --request-id a
east add "$draft" --inbox >/dev/null
test -z "$(east list --drafts --quiet)"
host policy --revoke alpha >/dev/null
reject 1 east sync
reject 1 east show "$task"
west sync >/dev/null
private=$(west add --type fact "Keep local" --draft)
west project --leave >/dev/null
test "$private" = "$(west list --drafts --quiet)"
test -z "$(west list --records --all --quiet)"
stop
gamma=$(host policy --grant gamma --role worker)
socket_task=$(host add "Socket task" --file input)
mkdir south
reject 2 host serve --listen "unix:$(printf '%0120d' 0)"
reject 1 south project --join unix:host.sock
listen=unix:host.sock
start
test "$(ls -ld host.sock | cut -c1-10)" = "srw-------"
reject 1 host serve --listen unix:host.sock
south project --join unix:host.sock >/dev/null
south project --status --json | jq -e --arg url "unix:$(pwd -P)/host.sock" '.result.mode=="joined" and .result.actor=="gamma" and .result.url==$url' >/dev/null
south claim "$socket_task" --json | jq -e '.result.claim.actor=="gamma"' >/dev/null
stop
test -S host.sock
reject 1 south serve --listen unix:south.sock
test ! -e south.sock
start
south list --mine --json | jq -e --arg task "$socket_task" '.claims[0].task==$task' >/dev/null
echo checked >south/input
claim=$(south list --mine --json | jq -r '.claims[0].id')
south finish "$claim" --verified now --message 'Checked over the socket.' >/dev/null
south show "$socket_task" --full --json | jq -e '
    .result | (.checks[0].observed.files | map(.path) == ["input"]) and (.text | contains("Observed file") | not)
' >/dev/null
stop
rm host.sock
echo keep >host.sock
reject 1 host serve --listen unix:host.sock
test "$(cat host.sock)" = keep
listen=unix
start
test -S "$XDG_DATA_HOME/lorebin/$(cat host/.lorebin/id).sock"
stop

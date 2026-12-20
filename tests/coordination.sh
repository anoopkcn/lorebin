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
local_bin init >/dev/null
test "$(local_bin work)" = "$(local_bin help work)"
test "$(local_bin work list --json | jq -r '.result|length')" = 0
for old in done remove verify resume suggestion new ls todo why similar; do
    reject 2 local_bin "$old" --help
    reject 2 local_bin help "$old"
done
reject 2 local_bin record list --ready
reject 2 local_bin project acceptance
reject 2 local_bin remember "Retired flag" --suggest
reject 2 local_bin help work list extra
reject 2 local_bin help work claim extra
for shell in bash zsh fish; do
    local_bin completion "$shell" >completions
    grep -q 'add remember' completions
    grep -q 'search list show edit' completions
    grep -q 'claim' completions
    grep -q 'setup status remove show' completions
done
local_bin completion bash | bash -n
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
local_bin show "$t" | grep -Fq "claimed by $owner"
local_bin show "$claim" | grep -Fq "active claim #1 · $owner"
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
host init >/dev/null
task=$(host work add "Shared task" --require-check)
alpha=$(host policy grant alpha --role worker)
beta=$(host policy grant beta --role editor)
readonly=$(host policy grant observer --role reader)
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
reject 1 "$bin" --root reader project join "$url"
east project join "$url" >/dev/null
west project join "$url" >/dev/null
west status --json | jq -e '.result.mode=="joined" and .result.actor=="beta"' >/dev/null
reader project join "$url" >/dev/null
mkdir copy
cp -R host/.lorebin/records copy/records
mkdir copy/.lorebin
mv copy/records copy/.lorebin/
cp host/.lorebin/id copy/.lorebin/id
"$bin" --root copy record edit "$task" --title "Unpublished correction" >/dev/null
LOREBIN_TOKEN="$beta" "$bin" --root copy project join "$url" >/dev/null
"$bin" --root copy draft list --json | jq -e '.result[0].title=="Unpublished correction"' >/dev/null
LOREBIN_TOKEN="$beta" "$bin" --root copy show "$task" --json | jq -e '.result.record.title=="Shared task"' >/dev/null
"$bin" --root copy project leave >/dev/null
"$bin" --root copy show "$task" --json | jq -e '.result.record.title=="Unpublished correction"' >/dev/null
reject 4 env LOREBIN_TOKEN="$beta" "$bin" --root local project join "$url"
reject 1 reader work claim
reject 4 west remember "Restricted derivation" --source "$(cat local/.lorebin/id)/$begin"
reject 1 east work add "Direct write"
reject 1 east policy grant mallory --role owner
reject 1 east project fork
east work claim --request-id a --agent forged --json >a &
a=$!
west work claim --request-id b --json >b &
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
claim=$(jq -er '.result.attempt.id' "$key")
test "$actor" = "$(jq -er '.result.attempt.actor' "$key")"
reader show "$task" | grep -Fq "claimed by $actor"
reader list --json | jq -e --arg task "$task" --arg actor "$actor" '
    .result | .work == [.work[0]] and .work[0].id == $task and .work[0].status == "claimed" and .work[0].actor == $actor
' >/dev/null
reject 1 "$loser" work finish "$claim"
reject 4 "$winner" work finish "$claim"
report=$("$winner" work report "$claim" --check passed --metric rows=10 --request-id verified)
stop
mv "host/.lorebin/records/$report" previous-projection
start
test -s "host/.lorebin/records/$report/RECORD.md"
test "$claim" = "$("$winner" work claim --request-id "$key")"
test "$task" = "$("$winner" work finish "$claim" --request-id closed)"
test "$task" = "$("$winner" work finish "$claim" --request-id closed)"
reader show "$task" --format markdown | grep -q 'STATUS: CLOSED'
reader show "$report" --format markdown | grep -Fq -- "- PRODUCER: $actor"
archived=$(west remember "Shared revision")
revision=$(reader record history "$archived" --quiet)
west record remove "$archived" --revision "$revision" >/dev/null
reject 3 reader show "$archived"
reader show "$archived" --revision "$revision" --format markdown | grep -q 'Shared revision'
reject 3 reader show "$archived" --revision missing
proposed=$(east add "Review the workflow" --request-id propose-work --json | jq -er '
    .result | select(.type == "work" and .status == "pending") | .id')
test "$proposed" = "$(east add "Review the workflow" --request-id propose-work --quiet)"
west proposal list --json | jq -e --arg id "$proposed" '.result | any(.id == $id and .kind == "work")' >/dev/null
west work list --json | jq -e '.result | all(.title != "Review the workflow")' >/dev/null
east proposal withdraw "$proposed" >/dev/null
proposal=$(east remember "Applied delta" --metric delta=3 --propose)
later=$(east remember "Second observation" --metric delta=4 --propose)
private=$(east remember "Keep in east" --draft)
east show "$private" | grep -Fq "$private · private draft"
east show "$private" --format markdown | grep -Fxq '# Keep in east'
west show "$later" | grep -Fq "$later · pending proposal · observation"
east list --json | jq -e --arg draft "$private" '
    .result | [.drafts[].id] == [$draft] and [.proposals[].direction] == ["sent","sent"]
' >/dev/null
west list --limit 1 --json | jq -e --arg later "$later" '
    .result | .drafts == [] and .counts.proposals == 2 and [.proposals[].id] == [$later] and .proposals[0].direction == "received"
' >/dev/null
prefix=$(west list -n 1 --json | jq -er '.result.proposals[0].short_id')
west show "$prefix" --json | jq -e --arg id "$later" '.result.id == $id' >/dev/null
reject 2 west edit "$prefix"
grep -q 'standalone' err
reject 2 east edit "$proposal"
reader list --json | jq -e '.result | .drafts == [] and .proposals == [] and .records != []' >/dev/null
east draft discard "$private" >/dev/null
test "$later" = "$(west proposal list --limit 1 --quiet)"
test "$proposal" = "$(west proposal list --reverse --limit 1 --quiet)"
east proposal withdraw "$later" >/dev/null
reject 1 east proposal accept "$proposal"
west proposal review "$proposal" -m "Private assessment" >/dev/null
west proposal request "$proposal" -m "Please confirm units" >/dev/null
east proposal reply "$proposal" -m "Counted rows" >/dev/null
east proposal history "$proposal" --json | jq -e '[.result.history[].event]==["propose","request","reply"]' >/dev/null
west proposal history "$proposal" --json | jq -e '[.result.history[].event]==["propose","review","request","reply"]' >/dev/null
reader policy show --json | jq -e '.result.acceptance=="manual" and .result.grants==null' >/dev/null
accepted=$(west proposal accept "$proposal" --type observation)
reader show "$accepted" --format markdown | grep -Fq 'delta=3'
host policy set acceptance automatic --from alpha --type observation --require metric >/dev/null
auto=$(east remember "Candidate observation" --metric samples=9 --propose)
east remember "Needs a metric" --type observation --propose >/dev/null
west remember "Other sender" --metric samples=9 --propose >/dev/null
east remember "Policy proposal" --type decision --value 12 --propose >/dev/null
test "$auto" = "$(west proposal process --dry-run --quiet)"
test "$auto" = "$(west proposal process --quiet)"
west proposal list --json | jq -e '.result|length==3' >/dev/null
host policy set offline 60 >/dev/null
east sync >/dev/null
stop
east show "$task" --format markdown | grep -q 'STATUS: CLOSED'
reject 1 reader show "$task"
reject 1 east work claim
draft=$(east remember "Offline draft" --metric offline=1 --draft)
east draft edit "$draft" --title "Offline observation" >/dev/null
reject 1 east draft submit "$draft" --propose
test "$draft" = "$(east draft list --quiet)"
start --restore
reject 5 east work claim --request-id a
east sync >/dev/null
reject 5 east work claim --request-id a
east draft submit "$draft" --propose >/dev/null
test -z "$(east draft list --quiet)"
host policy revoke alpha >/dev/null
reject 1 east sync
reject 1 east show "$task"
west sync >/dev/null
private=$(west remember "Keep local" --draft)
west project leave >/dev/null
test "$private" = "$(west draft list --quiet)"
test -z "$(west record list --all --quiet)"
stop
gamma=$(host policy grant gamma --role worker)
socket_task=$(host work add "Socket task")
mkdir south
reject 2 host serve --listen "unix:$(printf '%0120d' 0)"
reject 1 south project join unix:host.sock
listen=unix:host.sock
start
test "$(ls -ld host.sock | cut -c1-10)" = "srw-------"
reject 1 host serve --listen unix:host.sock
south project join unix:host.sock >/dev/null
south status --json | jq -e --arg url "unix:$(pwd -P)/host.sock" '.result.mode=="joined" and .result.actor=="gamma" and .result.url==$url' >/dev/null
south work claim "$socket_task" --json | jq -e '.result.attempt.actor=="gamma"' >/dev/null
stop
test -S host.sock
reject 1 south serve --listen unix:south.sock
test ! -e south.sock
start
south work list --mine --json | jq -e --arg task "$socket_task" '.attempts[0].task==$task' >/dev/null
stop
rm host.sock
echo keep >host.sock
reject 1 host serve --listen unix:host.sock
test "$(cat host.sock)" = keep
listen=unix
start
test -S host/.lorebin/state/serve.sock
stop

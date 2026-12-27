#!/bin/sh
set -eu
. "$(dirname "$0")/fixture.sh"
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export XDG_DATA_HOME="$tmp/data"

for dir in lib app; do
    mkdir "$dir"
    "$bin" --root "$dir" project --init >/dev/null
done
app=$(cat app/.lorebin/id)
hook() {
    (cd "$1" && "$bin" skill --hook)
}
rejects() {
    expected=$1
    shift
    code=0
    "$bin" "$@" >/dev/null 2>&1 || code=$?
    test "$code" = "$expected"
}
outcome() {
    "$bin" --root lib show "$sent" --json | jq -r .result.outcome
}

plain=$(hook app)
notice() {
    test "$(hook lib)" = "$plain $1 Check lorebin list --needs-me and tell the user."
}
"$bin" --root lib project --connect app >/dev/null
source=$("$bin" --root lib add "parse returns null" --type note --message "Changed today.")
sent=$("$bin" --root lib add "Handle null" --to app --source "$source" --message "Check every caller.")
test "$(hook app)" = "$plain 1 suggestion waiting for review. Check lorebin list --needs-me and tell the user."
test "$(hook lib)" = "$plain"
hook app | grep -Fq 'Handle null' && exit 1
test "$("$bin" --root lib list --needs-me)" = "Nothing needs your attention."

"$bin" --root app review "$sent" --message "Private" >/dev/null
test -z "$("$bin" --root lib list --needs-me --quiet)"
"$bin" --root app review "$sent" --request --message "Which callers?" >/dev/null
test "$("$bin" --root lib list --needs-me --quiet)" = "$sent"
test -z "$("$bin" --root lib list --needs-me --type fact --quiet)"
test -z "$("$bin" --root lib list --quiet)"
"$bin" --root lib list --needs-me --json | jq -e --arg id "$sent" '
    .result.suggestions | length == 1 and .[0].id == $id and .[0].direction == "sent"
    and .[0].action == "reply" and .[0].reason == "Which callers?"' >/dev/null
"$bin" --root app list --needs-me --json | jq -e '
    .result.suggestions | length == 1 and .[0].direction == "received" and .[0].action == null' >/dev/null
test "$(hook lib)" = "$plain 1 sent suggestion waiting for a reply. Check lorebin list --needs-me and tell the user."

"$bin" --root lib review "$sent" --reply --message "All in src." >/dev/null
test -z "$("$bin" --root lib list --needs-me --quiet)"
test "$(hook lib)" = "$plain"
test "$(outcome)" = null

"$bin" --root app review "$sent" --request --message "Any tests?" >/dev/null
test "$("$bin" --root lib list --needs-me --quiet)" = "$sent"
task=$("$bin" --root app accept "$sent")
test -z "$("$bin" --root lib list --needs-me --quiet)"
test "$(hook app)" = "$plain"
test "$(outcome)" = open
test "$(hook lib)" = "$plain"
test -z "$("$bin" --root lib list --needs-me --quiet)"
"$bin" --root lib show "$sent" | grep -Fxq "  $app/$task"
claim=$("$bin" --root app claim "$task" --json | jq -r .result.claim.id)
"$bin" --root app finish "$claim" >/dev/null
notice '1 sent suggestion has an answer.'
test "$(hook app)" = "$plain"
"$bin" --root lib list --needs-me --json | jq -e --arg id "$sent" '
    .result.suggestions | length == 1 and .[0].id == $id and .[0].direction == "sent"
    and .[0].action == "read" and .[0].reason == "completed"' >/dev/null
test -z "$("$bin" --root app list --needs-me --quiet)"
"$bin" --root lib show "$sent" --read-only | grep -Fxq '  completed'
(LOREBIN_ALLOW_WRITES=add "$bin" --root lib show "$sent" >/dev/null)
"$bin" --root lib show "$sent" --quiet >/dev/null
"$bin" --root app show "$sent" >/dev/null
test "$("$bin" --root lib list --needs-me --quiet)" = "$sent"
test "$(outcome)" = completed
test "$(hook lib)" = "$plain"
test -z "$("$bin" --root lib list --needs-me --quiet)"
"$bin" --root lib list --outbox --status accepted --json | jq -e '.result[0].outcome == "completed"' >/dev/null
"$bin" --root app show "$sent" --json | jq -e '.result.outcome == null' >/dev/null
mv app away
test "$(outcome)" = null
mv away app
test "$(outcome)" = completed

ask() {
    "$bin" --root lib add "$1" --type "$2" --to app --source "$source" --message "Check it."
}
one=$(ask "Check one" task)
two=$(ask "Check two" task)
fact=$(ask "Input is limited" fact)
withdrawn=$(ask "Check three" task)
"$bin" --root app dismiss "$one" --message "Already done." >/dev/null
"$bin" --root app accept "$fact" >/dev/null
"$bin" --root lib dismiss "$withdrawn" --withdraw >/dev/null
notice '1 sent suggestion has an answer.'
"$bin" --root app dismiss "$two" --message "Out of scope." >/dev/null
notice '2 sent suggestions have an answer.'
"$bin" --root lib list --needs-me --json | jq -e '[.result.suggestions[].reason] | sort == ["Already done.", "Out of scope."]' >/dev/null
"$bin" --root lib show "$one" | grep -Fxq '  Already done.'
test "$("$bin" --root lib list --needs-me --quiet)" = "$two"
"$bin" --root lib show "$two" --full >/dev/null
test "$(hook lib)" = "$plain"

chmod 000 "app/.lorebin/records/$task/RECORD.md"
test "$(id -u)" = 0 || test "$(outcome)" = null
chmod 644 "app/.lorebin/records/$task/RECORD.md"
"$bin" --root lib project --disconnect app >/dev/null
test "$(outcome)" = null

finish_task() {
    dir=$1
    shift
    task=$("$bin" --root "$dir" add "Change $dir" --quiet)
    claim=$("$bin" --root "$dir" claim "$task" --quiet)
    "$bin" --root "$dir" finish "$claim" "$@" 2>reminder
}
"$bin" --root lib project --connect app >/dev/null
finish_task lib >/dev/null
test ! -s reminder
"$bin" --root app project --connect lib -m "Calls parse" --json | jq -e '.result.uses == "Calls parse"' >/dev/null
finish_task lib >/dev/null
grep -Fxq '  app: Calls parse' reminder
grep -Fq -- '--to PROJECT' reminder
finish_task lib --quiet >/dev/null
test ! -s reminder
finish_task lib --json | jq -e --arg app "$app" '
    .result.id and (.dependents | length == 1 and .[0].project == $app and .[0].slug == "app" and .[0].provides == "Calls parse")' >/dev/null
test ! -s reminder
finish_task app --json | jq -e '.dependents == []' >/dev/null
"$bin" --root lib project --connections | grep -Eq '^  Provides: +Calls parse$'
"$bin" --root app project --connections | grep -Eq '^  Uses: +Calls parse$'
"$bin" --root app project --connect lib >/dev/null
"$bin" --root app project --connections --json | jq -e '.result.connections[0].uses == "Calls parse"' >/dev/null
for bad in '' ' ' "$(printf 'two\nlines')" "$(printf '%0201d' 0)"; do
    rejects 2 --root app project --connect lib --message "$bad"
done
rejects 2 --root app project --disconnect lib --message "Calls parse"
rejects 4 --root app project --connect lib --message "Other" --read-only
git init -q app
test -z "$(git -C app status --porcelain -uall .lorebin/connections)"
cp -R app copy
"$bin" --root copy project --connections --json | jq -e '.result | .enabled == [] and (.suggested | length == 1)' >/dev/null
"$bin" --root copy project --connect lib >/dev/null
"$bin" --root copy project --connections --json | jq -e '.result | (.enabled | length == 1) and .suggested == []' >/dev/null
echo broken >app/.lorebin/connections
rejects 2 --root app project --connections
finish_task lib >/dev/null
test ! -s reminder
rm app/.lorebin/connections
"$bin" project --forget copy >/dev/null

"$bin" --root app add "Check locally" --inbox >/dev/null
"$bin" --root app add "Check again" --inbox >/dev/null
test "$(hook app)" = "$plain 2 suggestions waiting for review. Check lorebin list --needs-me and tell the user."
(cd app && XDG_DATA_HOME="$tmp/unused" "$bin" skill --hook >/dev/null)
test ! -e "$tmp/unused"

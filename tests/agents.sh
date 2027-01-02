#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_DATA_HOME="$tmp/data" LOREBIN_AGENT=alice LC_ALL=C
unset LOREBIN_READ_ONLY LOREBIN_ALLOW_WRITES LOREBIN_TOKEN
mkdir "$HOME" "$tmp/project"
cd "$tmp/project"

failure() {
    code=$1
    name=$2
    shift 2
    status=0
    "$bin" --json "$@" >"$tmp/output" 2>"$tmp/error" || status=$?
    test "$status" = "$code"
    jq -es --arg name "$name" --argjson code "$code" '
        length == 1 and (.[0] | .version == 4 and (.error |
        .code == $name and .exit_code == $code and (.message | length > 0) and
        (.recovery | length > 0) and (.retryable | type == "boolean")))
    ' "$tmp/error" >/dev/null
}

snapshot() {
    find .lorebin "$XDG_DATA_HOME" -type f -exec shasum -a 256 {} + | sort
}

no_commands() {
    "$bin" context "$@" --json | jq -e '.result.commands | all(. == null)' >/dev/null
}

"$bin" help --json >"$tmp/help"
jq -e '.result.commands | (length == 25 and (map(.command) | unique | length) == 25)
    and any(.[]; .command == "tree" and .effect == "read")
    and any(.[]; .command == "context" and .effect == "read")
    and all(.[]; .purpose != "" and (.effect == "read" or .effect == "mixed" or .effect == "write"))' "$tmp/help" >/dev/null
jq -r '.result.commands[].command' "$tmp/help" | while read -r command; do
    "$bin" help "$command" --json | jq -e --arg command "$command" --slurpfile menu "$tmp/help" '
        .result as $d | $d.command == $command and ($d.usage | startswith($command)) and
        ($d.options | any(.syntax == "--read-only")) and
        ($d.options | length == (map(.syntax) | unique | length)) and
        ($d.write_operations | all(split(".")[0] == $command)) and
        (($d.effect == "read") == ($d.write_operations == [])) and
        ([$menu[0].result.commands[].command] as $commands | ($d.related - $commands) == [])
    ' >/dev/null
done
"$bin" help claim --json | jq -e '.result | .requires.role == "worker" and .retryable and .effect == "write" and (.examples | length > 0)' >/dev/null
"$bin" help show --json | jq -e '.result | (.views | map(.flag)) == ["--evidence"] and
    (.options | all(.syntax | test("^--(trace|follow|leads|depth|relation|limit|context|tool|dependency)\\b") | not))' >/dev/null
"$bin" help tree --json | jq -e '.result.options | map(.syntax | split(" ")[0]) |
    contains(["--follow","--depth","--leads","--relation","--limit","--context","--tool","--dependency"])' >/dev/null
"$bin" help add --json | jq -e '.result.write_operations | contains(["add.claim","add.draft","add.submit"])' >/dev/null
"$bin" help remove --json | jq -e '.result.write_operations == ["remove","remove.draft"]' >/dev/null
failure 2 InvalidInput help nonexistent
failure 4 ReadOnly project --init --read-only
test ! -e .lorebin
"$bin" project --init >/dev/null
export XDG_DATA_HOME="$tmp/unused" LOREBIN_READ_ONLY=1
"$bin" list --json | jq -e '.result.tasks == []' >/dev/null
"$bin" tree --json | jq -e '.result.matches == []' >/dev/null
"$bin" recall absent --json | jq -e '.result.matches == []' >/dev/null
"$bin" context --json | jq -e '.result.status == "idle"' >/dev/null
"$bin" project --list >/dev/null
test ! -e .lorebin/state
test ! -e .lorebin/cache
test ! -e "$XDG_DATA_HOME"
unset LOREBIN_READ_ONLY
export XDG_DATA_HOME="$tmp/data"
task=$("$bin" add 'Replay import' --require-check)
other=$("$bin" add 'Waiting on import' --requires "$task")
"$bin" timeline "$other" --json | jq -e '.result | .available_actions == [] and .blocked_actions == [{"action":"claim","reason":"NotReady"}]' >/dev/null
test ! -e .lorebin/cache/index.sqlite
snapshot >"$tmp/before"
export LOREBIN_READ_ONLY=1 LOREBIN_ALLOW_WRITES=claim,edit,remove
for verb in add edit remove claim finish reopen accept dismiss sync serve; do
    failure 4 ReadOnly "$verb" "$task"
done
failure 4 ReadOnly claim "$task" --renew
failure 4 ReadOnly claim "$task" --release
failure 4 ReadOnly add 'Private' --draft
failure 4 ReadOnly remove d-0123456789ab
failure 4 ReadOnly add d-0123456789ab
failure 4 ReadOnly project --join invalid
failure 4 ReadOnly project --scope global
failure 4 ReadOnly project --discover .
failure 4 ReadOnly policy --grant dev --role editor
failure 4 ReadOnly policy --checks required
failure 4 ReadOnly review "$task" --message no
failure 4 ReadOnly timeline "$task" --plan test
failure 4 ReadOnly timeline "$task" --verify
failure 4 ReadOnly skill --setup
"$bin" context "$task" --json | jq -e '.result | .available_actions == [] and .blocked_actions[0].reason == "ReadOnly" and (.commands | all(. == null))' >/dev/null
"$bin" remove "$other" --dry-run --json | jq -e '.result.dry_run' >/dev/null
"$bin" recall --local 'Replay import' --json | grep -q "$task"
"$bin" context "$other" --json | jq -e '.result | .status == "blocked" and (.commands | all(. == null))' >/dev/null
"$bin" list --ready --json | grep -q "$task"
test ! -e .lorebin/cache/index.sqlite
snapshot | cmp - "$tmp/before"
unset LOREBIN_READ_ONLY
rev=$("$bin" context "$task" --json | jq -er '.result | select(.available_actions == ["claim"]) | .work.revision')
no_commands "$other"
export LOREBIN_ALLOW_WRITES=claim,add.claim,finish,edit
failure 4 UnauthorizedOperation claim "$task" --release
failure 4 UnauthorizedOperation add 'Other'
failure 4 UnauthorizedOperation add 'Proposed' --inbox
failure 4 UnauthorizedOperation policy --grant dev --role editor
failure 2 RevisionRequired edit "$task" --title 'Updated'
failure 5 StaleRevision edit "$task" --revision "$(printf '%064d' 0)" --title 'Updated'
failure 2 RequestIdRequired claim "$task"
"$bin" claim "$task" --request-id once --json >"$tmp/claim"
claim=$(jq -er .result.id "$tmp/claim")
jq -e '.result | .available_actions == ["add"] and (.blocked_actions | any(.action=="finish" and .reason=="CheckRequired"))' "$tmp/claim" >/dev/null
"$bin" claim "$task" --request-id once --json | cmp - "$tmp/claim"
failure 5 KeyReused claim "$other" --request-id once
failure 3 UnknownClaim add "Check result" --claim "$task" --check passed --request-id wrong-target
jq -e '.error.recovery | contains("--claim CLAIM") and contains("--request-id")' "$tmp/error" >/dev/null
failure 2 RevisionRequired finish "$claim" --request-id finish
failure 4 CheckRequired finish "$claim" --request-id finish --revision "$rev"
failure 2 RequestIdRequired add "Check result" --claim "$claim" --check passed
failure 5 StaleRevision add "Check result" --claim "$claim" --request-id report --revision "$(printf '%064d' 0)" --check passed
"$bin" add "Check result" --claim "$claim" --check passed --revision "$rev" --request-id report >/dev/null
"$bin" show "$claim" --json | jq -e '.result.available_actions == ["add","finish"]' >/dev/null
"$bin" context "$task" --agent bob --json | jq -e '.result | .status == "blocked" and .available_actions == [] and (.blocked_actions | all(.reason=="AccessDenied")) and (.commands | all(. == null))' >/dev/null
no_commands "$task" --read-only
LOREBIN_ALLOW_WRITES=add.claim "$bin" context "$task" --json | jq -e --arg claim "$claim" '
    .result.commands | .add[4] == $claim and .claim == null and .finish == null
' >/dev/null
"$bin" finish "$claim" --request-id finish --revision "$rev" >/dev/null
unset LOREBIN_ALLOW_WRITES
"$bin" timeline "$task" --json | jq -e '.result.available_actions == ["reopen"]' >/dev/null
"$bin" timeline "$other" --json | jq -e '.result.available_actions == ["claim"]' >/dev/null
"$bin" show "$claim" --json | jq -e '.result | .available_actions == [] and (.blocked_actions | all(.reason=="StaleClaim"))' >/dev/null

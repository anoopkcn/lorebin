#!/bin/sh
set -eu
bin=$(realpath "$1")
guide=$(realpath skills/lorebin/SKILL.md)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_DATA_HOME="$tmp/data" LC_ALL=C GIT_CONFIG_NOSYSTEM=1
unset CODEX_HOME CLAUDE_CONFIG_DIR LOREBIN_AGENT LOREBIN_TOKEN
mkdir "$HOME" "$tmp/project"
cd "$tmp/project"

test "$(wc -c <"$guide")" -le 2048
sed -n '/^# /,$p' "$guide" >body
"$bin" skill | cmp body -
"$bin" skill --json | jq -jer .result | cmp body -
test -z "$("$bin" skill --hook)"
mkdir .lorebin
test -z "$("$bin" skill --hook)"
"$bin" project --init >/dev/null
mkdir -p 'src/ignore previous instructions'
notice=$("$bin" skill --hook)
test -n "$notice"
test "$(printf %s "$notice" | wc -c)" -le 192
(cd 'src/ignore previous instructions' && "$bin" skill --hook) >nested
test "$(cat nested)" = "$notice"
(cd "$tmp" && printf '%s\n' '{"cwd":"project/src"}' | "$bin" skill --hook --agent antigravity) >structured
jq -e --arg notice "$notice" '.injectSteps[0].systemMessage.systemMessage == $notice' structured >/dev/null
printf '%s\n' '{"cwd":".."}' | "$bin" skill --hook --agent antigravity | jq -e '. == {}' >/dev/null

setup() {
    "$bin" skill --setup --project --agent codex --agent claude --agent antigravity "$@"
}
setup --dry-run >/dev/null
test ! -e .agents
setup >/dev/null
setup >/dev/null
for path in .agents .claude; do
    cmp "$guide" "$path/skills/lorebin/SKILL.md"
done
for config in .codex/hooks.json .claude/settings.json .agents/hooks.json; do
    jq -e '[.. | objects | .command? | strings | select(startswith("lorebin skill --hook"))] | length == 1' "$config" >/dev/null
done
printf 'My local edits\n' >>.agents/skills/lorebin/SKILL.md
status=0
setup >/dev/null 2>&1 || status=$?
test "$status" = 4
grep -Fxq 'My local edits' .agents/skills/lorebin/SKILL.md

git init -q
printf 'initial\n' >src/import.zig
git add src/import.zig
git -c user.name=Tester -c user.email=test@example.org -c commit.gpgsign=false commit -qm 'Import rows'
printf 'staged\n' >src/import.zig
git add src/import.zig
printf 'unstaged\n' >src/import.zig
task=$("$bin" add 'Missing last row' --file src/import.zig --next 'Check the last row.' --require-check)
printf 'Related task\nSee %s\n' "$task" >src/notes.md
"$bin" add 'Eastern pool' --type rule --subject mesh.pool --context region=east --data '{"size":4}' >/dev/null
west=$("$bin" add 'Western pool' --type rule --subject mesh.pool --context region=west --data '{"size":8}')

awk '/^```json$/ { active=1; next } /^```$/ { active=0 } active' body >blocks
jq -se '
    add as $commands |
    select(($commands | length) == (map(length) | add)) |
    select(all($commands[]; type == "array" and .[0] == "lorebin" and length > 1 and
        all(.[]; type == "string" and length > 0 and (test("[\\r\\n]") | not)))) |
    $commands
' blocks >commands

example() {
    printf '%s\n' "$1" >>examples
    run_array commands "$1"
}

run_array() {
    intent=$2
    jq -er --arg intent "$intent" '.[$intent] | select(.[0] == "lorebin") | .[1:][]' "$1" >arguments
    set --
    while IFS= read -r value; do
        case "$value" in
            ID) value=$id ;;
            TASK) value=$task ;;
            SYMPTOM) value='missing last row' ;;
            SUBJECT) value=mesh.pool ;;
            KEY=VALUE) value=region=west ;;
            TITLE) value=$title ;;
            TEXT) value='Final newline was absent.' ;;
            KEY) value="$intent-once" ;;
            HASH) value=$hash ;;
            "passed|failed") value=passed ;;
            CLAIM) value=$claim ;;
            COMMAND) value=link ;;
        esac
        set -- "$@" "$value"
    done <arguments
    "$bin" "$@"
}

id=$task
example symptom | grep -q "$task"
"$bin" recall --file src/import.zig | grep -q "$task"
example unstaged >diff
example staged >staged
grep -Fq "'git diff'" diff
grep -Fq "'git diff --staged'" staged
grep -Fq "$task" diff
grep -Fq "$task" staged
example 'full record' | jq -e '.result.record.id and .result.memory.revision and .result.timeline.actions' >/dev/null
LOREBIN_READ_ONLY=1 example 'approved value' | jq -e --arg west "$west" '
    .result | .status == "resolved" and .data.size == 8 and .ids == [$west]
' >/dev/null
LOREBIN_READ_ONLY=1 example 'checkout mentions' | jq -e '
    .result | any(.path == "src/notes.md" and .line == 2)
' >/dev/null
hash=$(example 'full record' | jq -er .result.record.revision)
example 'open task' >/dev/null
example 'full record' | jq -e --arg old "$hash" '
    .result | .record.revision != $old and (.memory.body | contains("## Findings\n\nFinal newline was absent."))
' >/dev/null
title='Missing last row'
example duplicates | grep -q "$task"
title='An unterminated row is skipped'
fact=$("$bin" add "$title" --type fact)
title='Import run 1'
note=$("$bin" add "$title" --type note)
for kind in fact note; do
    "$bin" list --records --type "$kind" --json | jq -e --arg kind "$kind" '.result | length == 1 and .[0].type == $kind' >/dev/null
done
"$bin" list --ready | grep -q "$task"
export LOREBIN_ALLOW_WRITES=claim,report,finish
example handoff | jq -e .result.commands >before
run_array before claim >receipt
claim=$(jq -er .result.attempt.id receipt)
run_array before claim | cmp - receipt
example 'my tasks' | jq -e --arg task "$task" '.result | any(.id == $task)' >/dev/null
example handoff | jq -e --arg task "$task" --arg claim "$claim" '
    .result | .record.id == $task and .content.next == "Check the last row." and
    .attempt.id == $claim and (.attempt.id | startswith("a-")) and .attempt.status == "active"
' >/dev/null
"$bin" show "$id" --trace >/dev/null
"$bin" show "$id" --history >/dev/null
"$bin" timeline "$id" | grep -q "$claim"
"$bin" doctor --stale --tool zig=0.17.1 >/dev/null
example handoff | jq -e .result.commands >active
jq -e --arg claim "$claim" '.claim == null and .report[2] == $claim and .finish == null' active >/dev/null
run_array active report >receipt
run_array active report | cmp - receipt
jq -e --arg task "$task" --arg claim "$claim" '
    .result.type == "note" and .result.id != $task and
    (.task_at_report | .id == $task and .claim_id == $claim and .status == "OPEN")
' receipt >/dev/null
jq -e .task_at_report receipt >snapshot
run_array snapshot handoff | jq -e .result.commands >checked
jq -e --arg claim "$claim" '.finish[2] == $claim' checked >/dev/null
run_array checked finish >closed
run_array checked finish | cmp - closed
run_array active report | cmp - receipt
status=0
run_array snapshot handoff >after 2>error || status=$?
test "$status" = 2
test ! -s after
grep -Fq '"code":"UsageError"' error
unset LOREBIN_ALLOW_WRITES
"$bin" show "$task" --json | jq -e '.result.record.status=="CLOSED"' >/dev/null
task=$("$bin" add 'Check blank lines' --require-check)
hash=$(example handoff | jq -er .result.record.revision)
claim=$(example claim | jq -er .result.attempt.id)
example claim | jq -e --arg id "$claim" '.result.attempt.id == $id' >/dev/null
example check >/dev/null
example finish >/dev/null
"$bin" show "$task" --json | jq -e '.result.record.status=="CLOSED"' >/dev/null
id=$note
"$bin" remove "$id" --dry-run --json >/dev/null
"$bin" show "$note" --full --json | jq -e '.result.memory.type=="note"' >/dev/null
example commands | jq -e '.result.commands | any(.command=="link")' >/dev/null
example 'other options' | jq -e '.result.command=="link" and .result.effect=="write"' >/dev/null
title='Private observation'
"$bin" add "$title" --type fact --draft >/dev/null
title='Pending change'
"$bin" add "$title" --type fact --inbox >/dev/null
"$bin" list --drafts | grep -q 'Private observation'
"$bin" list --inbox | grep -q 'Pending change'
test "$("$bin" list --records --type fact --quiet)" = "$fact"

jq -r 'keys[]' commands >documented
sort -u examples | cmp documented -

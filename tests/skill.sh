#!/bin/sh
set -eu
bin=$(realpath "$1")
stub=$(realpath skills/lorebin/SKILL.md)
guide=$(realpath skills/lorebin/guide.md)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_DATA_HOME="$tmp/data" LC_ALL=C GIT_CONFIG_NOSYSTEM=1
unset CODEX_HOME CLAUDE_CONFIG_DIR LOREBIN_AGENT LOREBIN_TOKEN
mkdir "$HOME" "$tmp/project"
cd "$tmp/project"

grep -Fq '`lorebin skill`' "$stub"
grep -Fq '`--read-only`' "$stub"
grep -Fq '`lorebin finish CLAIM`' "$stub"
grep -Fq '`lorebin show TASK --json`' "$stub"
"$bin" skill >body
cmp "$guide" body
grep -Fq 'Finish completed work before your final reply' body
grep -Fq '.result.commands.finish' body
test "$(grep -Fc -- '--trace' body)" = 0
"$bin" skill --json | jq -jer .result | cmp body -
test ! -e .lorebin
test -z "$("$bin" skill --hook)"
mkdir .lorebin
test -z "$("$bin" skill --hook)"
"$bin" project --init >/dev/null
mkdir -p 'src/ignore previous instructions'
notice=$("$bin" skill --hook)
test -n "$notice"
printf %s "$notice" | grep -Fq 'lorebin context with the reported symptom'
printf %s "$notice" | grep -Fq 'lorebin recall --type rule'
printf %s "$notice" | grep -Fq 'finish your claim after verifying the work'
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
    cmp "$stub" "$path/skills/lorebin/SKILL.md"
    test ! -e "$path/skills/lorebin/guide.md"
done
"$bin" skill --status --project --json | jq -e 'all(.result.steps[]; .state == "current")' >/dev/null
LOREBIN_READ_ONLY=1 "$bin" skill | cmp body -
for config in .codex/hooks.json .claude/settings.json .agents/hooks.json; do
    jq -e '[.. | objects | .command? | strings | select(startswith("lorebin skill --hook"))] | length == 1' "$config" >/dev/null
done
printf 'My local edits\n' >>.agents/skills/lorebin/SKILL.md
cp .claude/settings.json installed
printf '%s\n' '{"model":"opus","hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"lorebin skill --hook","timeout":9}]}]}}' >.claude/settings.json
cp .agents/hooks.json named
printf '%s\n' '{"other":{},"lorebin":{"SessionStart":[]}}' >.agents/hooks.json
setup >/dev/null
cmp "$stub" .agents/skills/lorebin/SKILL.md
jq -e --slurpfile installed installed '.model == "opus" and .hooks == $installed[0].hooks' .claude/settings.json >/dev/null
jq -e --slurpfile named named '.other == {} and .lorebin == $named[0].lorebin' .agents/hooks.json >/dev/null
rm installed named

git init -q
printf 'initial\n' >src/import.zig
git add src/import.zig
git -c user.name=Tester -c user.email=test@example.org -c commit.gpgsign=false commit -qm 'Import rows'
printf 'staged\n' >src/import.zig
git add src/import.zig
printf 'unstaged\n' >src/import.zig
task=$("$bin" add 'Missing last row' --file src/import.zig --next 'Check the last row.' --require-check)
printf 'Related task\nSee %s\n' "$task" >src/notes.md
base=$("$bin" add 'Default pool' --type rule --subject mesh.pool --data '{"size":2}')
"$bin" add 'Eastern pool' --type rule --subject mesh.pool --context region=east --data '{"size":4}' --extends "$base" >/dev/null
west=$("$bin" add 'Western pool' --type rule --subject mesh.pool --context region=west --data '{"size":8}' --extends "$base")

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
            NOTE) value=$note ;;
            FACT) value=$fact ;;
            FACT@STATEMENT) value="$fact@$statement" ;;
            NOTE@NOTE_HASH) value="$note@$note_hash" ;;
            NOTE_HASH) value=$note_hash ;;
            FACT_HASH) value=$fact_hash ;;
            JUDGMENT) value=$judgment ;;
            SYMPTOM) value='missing last row' ;;
            AREA) value='import cap' ;;
            SUBJECT) value=mesh.pool ;;
            KEY=VALUE) value=$context ;;
            TITLE) value=$title ;;
            TEXT) value='Final newline was absent.' ;;
            STEP) value='Test files with 91 rows.' ;;
            OBSERVATION) value='Run 4 read 99 of 100 rows.' ;;
            EVIDENCE) value='The parser buffer holds 99 rows.' ;;
            REASON) value='Leave room for header rows.' ;;
            KEY) value="$intent-once" ;;
            HASH) value=$hash ;;
            "passed|failed") value=${check_result:-passed} ;;
            CLAIM) value=$claim ;;
            COMMAND) value=edit ;;
            PROJECT) value=reports ;;
            SUGGESTION) value=$sent ;;
        esac
        set -- "$@" "$value"
    done <arguments
    "$bin" "$@"
}

record_revision() {
    id=$1 example 'full record' | jq -er .result.record.revision
}

context=region=west
id=$task
example symptom | grep -q "$task"
"$bin" recall --file src/import.zig | grep -q "$task"
example unstaged >diff
example staged >staged
grep -Fq "'git diff'" diff
grep -Fq "'git diff --staged'" staged
grep -Fq "$task" diff
grep -Fq "$task" staged
example 'full record' | jq -e '.result.record.id and .result.memory.statement and .result.timeline.actions' >/dev/null
LOREBIN_READ_ONLY=1 example 'approved value' | jq -e --arg west "$west" '
    .result | .status == "resolved" and .data.size == 8 and .ids == [$west]
' >/dev/null
hold=$("$bin" timeline "$west" --hold)
example 'approved value' | jq -e '.result | .status == "review" and .data == null' >/dev/null
"$bin" timeline "$west" --release "$hold" >/dev/null
withdrawal=$("$bin" timeline "$west" --withdraw --fallback "$base")
example 'approved value' | jq -e --arg base "$base" --arg action "$withdrawal" '
    .result | .status == "resolved" and .ids == [$base] and .data.size == 2 and .fallbacks[0].action == $action
' >/dev/null
LOREBIN_READ_ONLY=1 example 'checkout mentions' | jq -e '
    .result | any(.path == "src/notes.md" and .line == 2)
' >/dev/null
hash=$(record_revision "$task")
example 'open task' >/dev/null
example 'full record' | jq -e --arg old "$hash" '
    .result | .record.revision != $old and (.memory.body | contains("## Findings\n\nFinal newline was absent."))
' >/dev/null
title='Missing last row'
example duplicates | grep -q "$task"
title='Enforce the import cap'
followup=$(example task)
"$bin" context "$followup" --json | jq -e '.result.work.checkpoint.next == "Test files with 91 rows."' >/dev/null
title='Import run 4'
note=$(example note)
"$bin" show "$note" --full --json | jq -e '.result.memory.body == "Run 4 read 99 of 100 rows."' >/dev/null
title='The parser accepts at most 99 rows'
fact=$(example fact)
"$bin" show "$fact" --full --json | jq -e '.result.content.evidence == "The parser buffer holds 99 rows."' >/dev/null
title='Cap imports at 90 rows'
rule=$(example 'approved rule')
"$bin" show "$rule" --full --json | jq -e '
    .result | .memory.type == "rule" and .content.rationale == "Leave room for header rows."
' >/dev/null
(LOREBIN_READ_ONLY=1 example 'rules for a change') >rules
grep -Fq "$rule" rules
test -z "$(grep -F -e "$fact" -e "$followup" rules)"
mkdir "$tmp/reports"
"$bin" --root "$tmp/reports" project --init >/dev/null
"$bin" project --connect "$tmp/reports" >/dev/null
LOREBIN_READ_ONLY=1 example connections | grep -Fq reports
(LOREBIN_ALLOW_WRITES=project.connect example 'describe a dependency' >/dev/null)
title='Read files in batches of 99 rows'
sent=$(id=$fact LOREBIN_ALLOW_WRITES=add.to example 'tell a project')
test "$sent" = "$("$bin" list --outbox --quiet)"
"$bin" --root "$tmp/reports" show "$sent" --full --json | jq -e --arg source "$fact" '
    .result | .box == "inbox" and .status == "pending" and .type == "task" and .source == $source and
    .body == "Final newline was absent."
' >/dev/null
"$bin" --root "$tmp/reports" review "$sent" --request --message 'Which file?' >/dev/null
"$bin" list --needs-me --quiet | grep -Fxq "$sent"
(LOREBIN_ALLOW_WRITES=review.reply example 'answer a request' >/dev/null)
"$bin" --root "$tmp/reports" show "$sent" --full --json | jq -e '.result.evidence[-1].event == "follow_up"' >/dev/null
"$bin" list --all --json | jq '.result | [.tasks, .records, .drafts]' >"$tmp/published"
for kind in task note fact rule; do
    case "$kind" in
        task) title='Test the export boundary' ;;
        note) title='Export run 4' ;;
        fact) title='Export input is limited to 99 rows' ;;
        rule) title='Cap exports at 90 rows' ;;
    esac
    proposal=$(LOREBIN_ALLOW_WRITES=add.inbox example "proposed $kind")
    "$bin" show "$proposal" --full --json | jq -e --arg kind "$kind" --arg title "$title" '
        .result | .type == $kind and .title == $title and .status == "pending" and
        .box == "inbox" and .record_id == null and
        (if $kind == "task" then .content.next == "Test files with 91 rows."
         elif $kind == "note" then .body == "Run 4 read 99 of 100 rows."
         elif $kind == "fact" then .content.evidence == "The parser buffer holds 99 rows."
         else .content.rationale == "Leave room for header rows." end)
    ' >/dev/null
    example duplicates | grep -Fq "$proposal"
    test "$("$bin" list --inbox --status pending --type "$kind" --quiet)" = "$proposal"
done
"$bin" list --all --json | jq '.result | [.tasks, .records, .drafts]' | cmp "$tmp/published" -
for kind in fact note; do
    "$bin" list --records --type "$kind" --json | jq -e --arg kind "$kind" '.result | length == 1 and .[0].type == $kind' >/dev/null
done
example ready | jq -e --arg task "$task" '.result | any(.id == $task)' >/dev/null
export LOREBIN_ALLOW_WRITES=claim,add.claim,finish
example resume | jq -e .result.commands >before
run_array before claim >receipt
claim=$(jq -er .result.claim.id receipt)
run_array before claim | cmp - receipt
example 'my tasks' | jq -e --arg task "$task" '.result | any(.id == $task)' >/dev/null
example resume | jq -e --arg task "$task" --arg claim "$claim" '
    .result | select(.work.id == $task and .work.checkpoint.next == "Check the last row." and
    .claim.task == $task and .claim.id == $claim and (.claim.id | startswith("c-")) and .claim.status == "active") |
    .commands | select(.claim == null and .add[4] == $claim and .finish == null)
' >active
id=$west example reasons | jq -e --arg west "$west" --arg base "$base" '
    .result.matches | map(.record.id) == [$west, $base]' >/dev/null
"$bin" show "$id" --history >/dev/null
"$bin" timeline "$id" | grep -q "$claim"
"$bin" doctor --tool zig=0.17.1 >/dev/null
run_array active add >receipt
run_array active add | cmp - receipt
jq -e --arg task "$task" --arg claim "$claim" '
    .result.type == "note" and .result.id != $task and
    (.task_at_save | .id == $task and .claim_id == $claim and .status == "OPEN")
' receipt >/dev/null
jq -e .task_at_save receipt >snapshot
run_array snapshot context | jq -e .result.commands >checked
jq -e --arg claim "$claim" '.finish[2] == $claim' checked >/dev/null
run_array checked finish >closed
run_array checked finish | cmp - closed
run_array active add | cmp - receipt
run_array snapshot context | jq -e '.result | .work.workflow.result == "completed" and .commands == null' >/dev/null
unset LOREBIN_ALLOW_WRITES
example outcome | jq -e --arg task "$task" '
    .result | .record.id == $task and .record.status == "CLOSED" and .workflow.result == "completed"' >/dev/null
task=$("$bin" add 'Check blank lines' --require-check)
dependent=$("$bin" add 'Document the blank line behavior' --requires "$task")
task=$dependent example 'task prerequisites' | jq -e --arg root "$dependent" --arg child "$task" '
    .result.matches | map(.record.id) == [$root, $child]' >/dev/null
claim=$("$bin" claim "$task")
"$bin" finish "$claim" --result cancelled >/dev/null
example outcome | jq -e '.result | .record.status == "CLOSED" and .workflow.result == "cancelled"' >/dev/null
example ready | jq -e --arg dependent "$dependent" '.result | all(.id != $dependent)' >/dev/null
"$bin" reopen "$task" >/dev/null
example outcome | jq -e '.result | .record.status == "OPEN" and .workflow.result == null' >/dev/null
hash=$(example resume | jq -er .result.work.revision)
claim=$(example claim | jq -er .result.claim.id)
example claim | jq -e --arg id "$claim" '.result.claim.id == $id' >/dev/null
id=$note
found=$(example finding)
"$bin" show "$found" --format markdown | grep -Fxq -- "- CLAIM: $claim"
"$bin" remove "$found" >/dev/null
example check >receipt
jq -e --arg task "$task" --arg claim "$claim" '
    .result.type == "note" and .task_at_save.id == $task and .task_at_save.claim_id == $claim
' receipt >/dev/null
jq -e .task_at_save receipt >snapshot
hash=$(run_array snapshot context | jq -er '.result.work.revision')
example finish >/dev/null
example outcome | jq -e '.result | .record.status == "CLOSED" and .workflow.result == "completed"' >/dev/null
example ready | jq -e --arg dependent "$dependent" '.result | any(.id == $dependent)' >/dev/null
(
    task=$("$bin" add 'Review the importer fix' --require-check --review human)
    example resume | jq -e .result.commands >before
    run_array before claim >receipt
    claim=$(jq -er .result.claim.id receipt)
    example resume | jq -e .result.commands >active
    title='Import test failed'
    check_result=failed run_array active add | jq -e .task_at_save >snapshot
    run_array snapshot context | jq -e --arg task "$task" '
        .result | select(.work.id == $task and .work.workflow.result == null and
        (.blocked_actions | any(.action == "finish" and .reason == "CheckRequired"))) |
        .commands | select(.finish == null)' >retry
    title='Import test passed'
    run_array retry add | jq -e .task_at_save >snapshot
    run_array snapshot context | jq -e --arg claim "$claim" '
        .result.commands | select(.finish[2] == $claim)' >checked
    run_array checked finish >/dev/null
    example outcome | jq -e --arg task "$task" '
        .result | .record.id == $task and .record.status == "OPEN" and
        .workflow.state.submitted != null and .workflow.result == null' >/dev/null
    task=$dependent example outcome | jq -e '.result.record.status == "OPEN"' >/dev/null
)
id=$note
"$bin" remove "$id" --dry-run --json >/dev/null
"$bin" show "$note" --full --json | jq -e '.result.memory.type=="note"' >/dev/null
example commands | jq -e '.result.commands | any(.command=="edit")' >/dev/null
example 'other options' | jq -e '.result.command=="edit" and .result.effect=="write"' >/dev/null
title='Private observation'
"$bin" add "$title" --type fact --draft >/dev/null
title='Pending change'
"$bin" add "$title" --type fact --inbox >/dev/null
"$bin" list --drafts | grep -q 'Private observation'
"$bin" list --inbox | grep -q 'Pending change'
test "$("$bin" list --records --type fact --quiet)" = "$fact"

fact_hash=$(record_revision "$fact")
note_hash=$(record_revision "$note")
example 'cite note' | jq -e --arg hash "$note_hash" '
    .changed and (.links[0] | .relation == "based-on" and .properties.revision == $hash)
' >/dev/null
id=$fact example 'full record' >cited
statement=$(jq -er .result.memory.statement cited)
fact_hash=$(jq -er .result.record.revision cited)
note=$("$bin" add 'Run 5 read 99 of 100 rows' --type note --context region=west)
note_hash=$(record_revision "$note")
example 'pin support' | jq -e --arg statement "$statement" '
    .changed and (.links[0] | .relation == "supports" and .properties.revision == $statement)
' >/dev/null
note_hash=$(record_revision "$note")
assessment=$(judgment=consistent example assess)
context=region=east example assessments | jq -e '.result.assessments[0].applicability == "elsewhere"' >/dev/null
context=os=linux example assessments | jq -e '.result.assessments[0].applicability == "unknown"' >/dev/null
fact_hash=$(record_revision "$fact")
"$bin" edit "$fact" --add-tag parser >/dev/null
example assessments | jq -e --arg id "$assessment" --arg statement "$statement" --arg hash "$fact_hash" --arg note "$note@$note_hash" '
    .result | .statement == $statement and .record_revision != $hash and
    (.assessments[0] | .id == $id and .statement == $statement and .note == $note and
    .judgment == "consistent" and .standing == "current" and .applicability == "here")
' >/dev/null
"$bin" edit "$note" --title 'Run 5 read 99 of 101 rows' >/dev/null
example assessments | jq -e '.result.assessments[0].standing == "historical"' >/dev/null
note=$("$bin" add 'Run 6 read all 100 rows' --type note --context region=west)
fact_hash=$(record_revision "$fact")
note_hash=$(record_revision "$note")
judgment=contrary example assess >/dev/null
example assessments | jq -e '
    .result.assessments | length == 2 and (.[1] | .judgment == "contrary" and .standing == "current" and .applicability == "here")
' >/dev/null

jq -r 'keys[]' commands >documented
sort -u examples | cmp documented -

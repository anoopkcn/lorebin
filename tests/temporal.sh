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
fact=$(run add 'Exports take one week' --type fact --subject export.time --context site=studio)
note=$(run add 'Export 24 took four days' --type note --subject export.log --context site=studio)
run timeline "$fact" --json >initial
jq -e '.result | .actions[0].action=="create" and .actions[0].statement==.statement and (.actions[0] | has("revision") | not)' initial >/dev/null
file=".lorebin/records/$fact/RECORD.md"
cp "$file" published
sed '/^- ACTION:/d' published >"$file"
reject show "$fact"
sed 's/"statement":/"revision":/' published >"$file"
reject show "$fact"
cp published "$file"
generation=$(jq -r '.result.record_revision' initial)
version=$(run timeline "$note" --json | jq -r '.result.record_revision')
for name in assess withdraw hold release; do
    reject timeline "$fact" --plan "$name"
done
reject timeline "$note" --assess consistent --note "$note"
reject timeline "$fact" --assess consistent --note "$fact"
reject timeline "$fact" --assess unknown --note "$note"
reject timeline "$fact" --assess contrary
reject timeline "$fact" --hold
first=$(run timeline "$fact" --assess consistent --note "$note@$version" --revision "$generation")
reject timeline "$fact" --withdraw --revision "$generation"
second=$(run timeline "$fact" --assess contrary --note "$note")
run edit "$note" --add-tag sample >/dev/null
run timeline "$note" --verify >/dev/null
run edit "$fact" --slug duration >/dev/null
reject timeline "$fact" --assess consistent --note "$note@$version"
run timeline "$fact" --json | jq -e --slurpfile before initial '
    .result | .statement==$before[0].result.statement and .record_revision!=$before[0].result.record_revision and
    (.assessments | map(.judgment)==["consistent","contrary"] and all(.standing=="current" and .applicability=="here"))
' >/dev/null
run timeline "$fact" --context os=linux --json | jq -e '.result.assessments | all(.applicability=="unknown")' >/dev/null
run timeline "$fact" --context site=lab --json | jq -e '.result.assessments | all(.applicability=="elsewhere")' >/dev/null
run recall --subject export.time --context site=studio --json | jq -e '.result.matches[0].assessments | length==2 and all(.standing=="current")' >/dev/null
run doctor --json | jq -e '.result.findings | map(.kind)==["contrary"]' >/dev/null
run timeline "$fact" --withdraw --assessment "$first" --reason 'Wrong run' >/dev/null
reject timeline "$fact" --withdraw --assessment "$first"
run show "$fact" --full --json | jq -e '.result.timeline.assessments | map(.standing)==["withdrawn","current"]' >/dev/null
run edit "$note" --title 'Export 24 took nine days' >/dev/null
run edit "$note" --title 'Export 24 took four days' >/dev/null
run timeline "$fact" --json | jq -e '.result.assessments | map(.standing)==["withdrawn","historical"] and .[0].reasons==["assessment_withdrawn","note_revised"]' >/dev/null
run timeline "$fact" --withdraw --assessment "$second" >/dev/null
run timeline "$fact" --assess inconclusive --note "$note" >/dev/null
run edit "$fact" --title 'Exports take at most one week' >/dev/null
run timeline "$fact" --json | jq -e '.result.assessments[-1] | .standing=="historical" and .applicability==null' >/dev/null
run timeline "$fact" --assess consistent --note "$note" >/dev/null
corrected=$(run add 'Corrected log' --type note --subject export.log --context site=studio --supersedes "$note")
reject timeline "$fact" --assess contrary --note "$note"
run timeline "$fact" --json | jq -e '.result.assessments[-1].standing=="historical"' >/dev/null
run timeline "$fact" --assess contrary --note "$corrected" >/dev/null
run timeline "$corrected" --withdraw >/dev/null
run timeline "$fact" --json | jq -e '.result.assessments[-1].standing=="historical"' >/dev/null
run timeline "$fact" --withdraw >/dev/null
reject edit "$fact" --title 'New claim'
reject timeline "$fact" --withdraw
run show "$fact" --brief --json | jq -e '.result.record.disposition=="withdrawn"' >/dev/null
test -z "$(run list --records --quiet)"
test 3 = "$(run list --records --all --json | jq '.result | length')"

claim1=$(run add 'Initial duration' --type fact --subject study.time)
reading=$(run add 'Duration from the log' --type note)
comparison=$(run timeline "$claim1" --assess consistent --note "$reading")
assessed=$(run timeline "$claim1" --json | jq -er .result.record_revision)
claim2=$(run add 'Revised duration' --type fact --subject study.time --supersedes "$claim1")
run timeline "$claim2" --withdraw >/dev/null
run timeline "$claim1" --json | jq -e '.result.assessments[0] | .standing=="historical" and .reasons==["fact_replaced"]' >/dev/null
run timeline "$claim1" --withdraw --assessment "$comparison" >/dev/null
run show "$claim1" --json | jq -e --arg next "$claim2" '.result.superseded_by==[$next]' >/dev/null
run show "$claim1" --revision "$assessed" --full --json | jq -e --arg id "$comparison" '
    .result | .superseded_by==null and .timeline.assessments==null and
    (.timeline.actions | last | .id==$id and .action=="assess")
' >/dev/null
run show "$claim1" --revision "$assessed" --brief --json | jq -e '.result.superseded_by==null' >/dev/null
run timeline "$claim2" --json | jq -e '.result | .disposition=="withdrawn" and .assessments==[]' >/dev/null
reject timeline "$claim1" --assess contrary --note "$reading"

base=$(run add 'Keep originals' --type rule --slug originals --subject export.days --data '{"days":14}')
rule=$(run add 'Studio exception' --type rule --subject export.days --context site=studio --data '{"days":7}' --extends "$base")
studio() {
    run resolve export.days --context site=studio --json
}
studio | jq -e '.result.data.days==7' >/dev/null
reject timeline "$rule" --hold --fallback "$fact"
reject timeline "$base" --hold --fallback block
pause=$(run timeline "$rule" --hold)
reject timeline "$rule" --cancel "$pause"
reject timeline "$rule" --hold
reject edit "$rule" --title 'Changed approval'
studio | jq -e '.result | .status=="review" and .data==null' >/dev/null
run resolve export.days --json | jq -e '.result | .status=="unknown" and .missing==["site"]' >/dev/null
run resolve export.days --context site=lab --json | jq -e '.result.data.days==14' >/dev/null
run timeline "$rule" --release "$pause" >/dev/null
pin=$(run timeline "$base" --json | jq -r '.result.statement')
reject timeline "$rule" --hold --fallback "originals@$(run timeline "$base" --json | jq -r '.result.record_revision')"
hold=$(run timeline "$rule" --hold --fallback "originals@$pin")
reject timeline "$rule" --release "$pause"
run sync >/dev/null
studio | jq -e --arg hold "$hold" --arg base "$base" '.result | .ids==[$base] and .data.days==14 and .fallbacks[0].action==$hold' >/dev/null
run edit "$base" --add-tag export >/dev/null
studio | jq -e '.result.data.days==14' >/dev/null
run edit "$base" --data '{"days":10}' >/dev/null
studio | jq -e '.result | .status=="review" and .data==null' >/dev/null
run edit "$base" --data '{"days":14}' >/dev/null
run timeline "$rule" --release "$hold" >/dev/null
studio | jq -e '.result.status=="review"' >/dev/null
reject timeline "$rule" --hold --fallback "$base"
run timeline "$rule" --hold --fallback "$base@$pin" >/dev/null
studio | jq -e '.result.status=="review"' >/dev/null
run timeline "$rule" --withdraw --fallback block >/dev/null
reject timeline "$rule" --release "$hold"
run edit "$base" --data '{"days":9}' >/dev/null
run recall --subject export.days --context site=studio --json | jq -e '.result.resolution.status=="blocked"' >/dev/null
new=$(run add 'Studio default' --type rule --subject export.days --context site=studio --data '{"days":6}' --extends "$base" --supersedes "$rule")
studio | jq -e '.result.data.days==6' >/dev/null
run timeline "$new" --withdraw --fallback "$base" >/dev/null
studio | jq -e '.result.data.days==9' >/dev/null
successor=$(run add 'New retention' --type rule --subject export.days --data '{"days":5}' --supersedes "$base")
run timeline "$successor" --hold >/dev/null
run resolve export.days --context site=lab --json | jq -e '.result | .status=="paused" and .data==null' >/dev/null
run timeline "$successor" --withdraw >/dev/null
reject remove "$successor"
grep -Fq "already withdrawn" err
run resolve export.days --context site=lab --json | jq -e '.result | .status=="withdrawn" and .data==null' >/dev/null

task=$(run add 'Approve deletion' --require-check)
due=$(run timeline "$task" --plan revisit --due 2020-01-01)
statement=$(run timeline "$task" --json | jq -r '.result.statement')
run edit "$task" --add-tag authorization >/dev/null
run edit "$task" --slug approval >/dev/null
run timeline "$task" --verify >/dev/null
run sync >/dev/null
test "$task" = "$(run list --needs-me --type task --quiet)"
test "$statement" = "$(run timeline "$task" --json | jq -r '.result.statement')"
run edit "$task" --title 'Approve cleanup' >/dev/null
run edit "$task" --title 'Approve deletion' >/dev/null
test "$statement" != "$(run timeline "$task" --json | jq -r '.result.statement')"
run sync >/dev/null
test -z "$(run list --needs-me --type task --quiet)"
reject timeline "$task" --start "$due"
run timeline "$task" --cancel "$due" >/dev/null
dependent=$(run add 'Clean up exports' --requires "$task")
dependent_revision=$(run show "$dependent" --json | jq -er .result.record.revision)
file=".lorebin/records/$dependent/RECORD.md"
cp "$file" linked
sed 's/^- REQUIRES:/- DEPENDS-ON:/' linked >"$file"
reject show "$dependent"
cp linked "$file"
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
run context "$dependent" --json | jq -e --arg task "$task" 'any(.result.issues[]; .kind=="blocked" and .detail==$task)' >/dev/null
run show "$dependent" --revision "$dependent_revision" --json | jq -e --arg task "$task" '
    .result | .unresolved==null and (.links | any(.target==$task))
' >/dev/null
reject claim "$dependent"
run reopen "$task" >/dev/null
reject claim "$dependent"
claim=$(run claim "$task")
run add "Check result" --claim "$claim" --check passed >/dev/null
run finish "$claim" --result completed >/dev/null
test "$dependent" = "$(run list --ready --quiet)"
run show "$dependent" --json | jq -e '.result.unresolved==[]' >/dev/null
run show "$dependent" --revision "$dependent_revision" --brief --json | jq -e '
    .result | .unresolved==null and .changed_files==null
' >/dev/null
run timeline "$task" --json | jq -e '.result.actions | map(select(.action=="close") | .data.result)==["cancelled","completed"]' >/dev/null
file=".lorebin/records/$task/RECORD.md"
cp "$file" completed
sed '/"result":"completed"/d' completed >"$file"
reject show "$task"
sed 's/"result":"completed"/"other":"completed"/' completed >"$file"
reject show "$task"
sed 's/"result":"completed"/"result":"unknown"/' completed >"$file"
run sync >/dev/null
run show "$task" --json | jq -e '.result | .record.status=="CLOSED" and .workflow.result=="unknown" and .record.disposition=="unavailable"' >/dev/null
test "$dependent" = "$(run list --blocked --quiet)"
reject claim "$dependent"
plan=$(run timeline "$watch" --plan notify --closed "$task")
run timeline "$watch" --start "$plan" >/dev/null
run reopen "$task" >/dev/null
run show "$task" --json | jq -e '.result | .record.status=="OPEN" and .workflow.result==null' >/dev/null
reject claim "$dependent"
run doctor

observation=$(run add 'Archived measurement' --type note)
point=$(run add 'Observation is repeatable' --type fact)
run timeline "$point" --assess consistent --note "$observation" >/dev/null
mv ".lorebin/records/$observation" archive
run sync >/dev/null
run timeline "$point" --json | jq -e '.result.assessments[0] | .standing=="unavailable" and .applicability==null' >/dev/null
run timeline "$point" --withdraw >/dev/null
run timeline "$point" --json | jq -e '.result.assessments[0] | .standing=="historical" and .reasons==["fact_withdrawn","note_unavailable"]' >/dev/null

old=$(run add 'Old policy' --type rule --subject imported --data '{"enabled":true}')
latest=$(run add 'New policy' --type rule --subject imported --data '{"enabled":true}' --supersedes "$old")
printf -- '- EXTENDS: %s+supersedes\n' "$latest" >>".lorebin/records/$old/RECORD.md"
run sync >/dev/null
run resolve imported --json | jq -e '.result | .status=="conflict" and .data==null' >/dev/null

#!/bin/sh
set -eu

bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_DATA_HOME="$tmp/data" LOREBIN_AGENT=owner GIT_CONFIG_NOSYSTEM=1
mkdir "$HOME" "$tmp/project" "$tmp/merge"
cd "$tmp/project"

run() {
    "$bin" "$@"
}
report() {
    run doctor --json "$@" >"$tmp/report"
}
check() {
    jq -e "$@" "$tmp/report" >/dev/null
}
repository() {
    git init -q -b main
    git config user.name Fixture
    git config user.email fixture@example.invalid
    git config commit.gpgsign false
    run project --init >/dev/null
}
save() {
    git add .lorebin
    git commit -qm "$1"
}

repository
a=$(run add 'Cache expires on restart' --type fact)
b=$(run add 'Cache persists across restarts' --type fact)
run link "$a" "$b" --contradicts >/dev/null
run add 'Test only the first claim' --link "$a" >/dev/null
task=$(run add 'Test a cold start' --link "$a" --link "$b")
save 'Save conflicting claims to check investigation links'
report
check --arg a "$a" --arg b "$b" --arg task "$task" '
    .result | .counts.fix == 0 and .counts.review == 1 and .counts.improve > 0 and
    ([.findings[] | select(.kind=="contradiction")] | length==1 and (
    .[0] | .level=="review" and (.records | sort)==([$a,$b] | sort) and
    (.evidence | length)==2 and [.investigations[].id]==[$task] and (.action | length)>0))'
run doctor --all --json | cmp "$tmp/report" -
run doctor | grep -Fq "$task"
git diff --exit-code HEAD -- .lorebin
report --since HEAD
check '.result.findings==[]'
report --limit 1
check '.result | .findings[0].kind=="contradiction" and .omitted==.counts.improve'
claim=$(run claim "$task" --quiet)
run finish "$claim" --result completed >/dev/null
report --since HEAD
check 'any(.result.findings[]; .kind=="contradiction" and .investigations==[])'
run timeline "$b" --withdraw >/dev/null
report
check 'all(.result.findings[]; .kind!="contradiction")'

run add 'cache expires on restart' --type fact >/dev/null
run add 'Cache expires on restart' --type fact --context os=linux >/dev/null
run add 'Inspect cache' >/dev/null
run add 'Inspect cache' >/dev/null
run add 'Test a cold start' >/dev/null
for title in 'First reading' 'Second reading'; do
    run add "$title" --type note --subject csv.peak --producer csv --run r1 --event end >/dev/null
done
report --since HEAD
check '[.result.findings[] | select(.kind=="possible_duplicate")] | length==3 and all(.records|length==2)'
run add 'First replacement' --type fact --supersedes "$a" >/dev/null
run add 'Other replacement' --type fact --supersedes "$a" >/dev/null
report
check 'any(.result.findings[]; .kind=="competing_successors" and (.records | length)==3)'

x=$(run add 'Linux limit' --type rule --subject csv.rows --context os=linux --data '{"rows":800}')
y=$(run add 'Small worker limit' --type rule --subject csv.rows --context worker=small --data '{"rows":500}')
report
check 'any(.result.findings[]; .kind=="rule_overlap" and (.context|from_entries)=={os:"linux",worker:"small"} and (.evidence|map(.data.rows)|sort)==[500,800])'
run add 'Small Linux limit' --type rule --subject csv.rows --context worker=small --context os=linux --data '{"rows":400}' --extends "$x" --extends "$y" >/dev/null
report
check 'all(.result.findings[]; .kind!="rule_overlap")'
run edit "$x" --data '{"rows":900}' >/dev/null
report
check 'any(.result.findings[]; .kind=="approval_changed")'

printf '%s\n' '<<<<<<< HEAD' >>".lorebin/records/$x/RECORD.md"
sed '/^- ACTION:/d' ".lorebin/records/$y/RECORD.md" >broken
cp broken ".lorebin/records/$y/RECORD.md"
code=0
report || code=$?
test "$code" = 2
check '.result | .checks_deferred and .counts.fix==2 and (.findings|map(.kind)|sort)==["invalid_record","unresolved_merge"] and all(.findings[]; .line>0 and (.path|endswith("/RECORD.md")))'

cd "$tmp/merge"
repository
first=$(run add 'Exports finish in one week' --type fact)
second=$(run add 'Exports finish in one week' --type fact)
fact=$(run add 'Exports take three days' --type fact --subject study.time --context site=studio)
left=$(run add 'Run one took four days' --type note --context site=studio)
right=$(run add 'Run two took six days' --type note --context site=studio)
run timeline "$fact" --assess contrary --note "$left" >/dev/null
run timeline "$fact" --assess contrary --note "$right" >/dev/null
save 'Start both branches with the same claims and observations'
git switch -qc left
run timeline "$first" --withdraw >/dev/null
run timeline "$left" --withdraw >/dev/null
save 'Retain the second claim and observation'
git switch -qc right main
run sync >/dev/null
run timeline "$second" --withdraw >/dev/null
run timeline "$right" --withdraw >/dev/null
save 'Retain the first claim and observation'
git merge -q --no-ff --no-commit left
report
check --arg fact "$fact" '.result | .merge=="pending" and .counts.fix==0 and
    any(.findings[]; .kind=="lost_claim" and (.records|length)==2) and
    any(.findings[]; .kind=="lost_evidence" and .records==[$fact])'
save 'Combine both branches to check the published merge'
report
check '.result | .merge=="committed" and ([.findings[] | select(.level=="review") | .kind] | sort)==["lost_claim","lost_evidence"]'
git diff --exit-code HEAD -- .lorebin
run add 'A local follow-up' >/dev/null
report
check '.result.merge=="current" and all(.result.findings[]; .kind!="lost_claim" and .kind!="lost_evidence")'

mkdir "$tmp/edits"
cd "$tmp/edits"
repository
shared=$(run add 'The export meets the deadline' --type fact)
save 'Share the claim to test concurrent assessments'
git switch -qc left
early=$(run add 'Export finished early' --type note)
run timeline "$shared" --assess consistent --note "$early" >/dev/null
save 'Record the early export for comparison'
git switch -qc right main
run sync >/dev/null
late=$(run add 'Export finished late' --type note)
run timeline "$shared" --assess contrary --note "$late" >/dev/null
save 'Record the late export for comparison'
if git merge -q --no-ff --no-commit left >"$tmp/conflict"; then exit 1; fi
code=0
report || code=$?
test "$code" = 2
check '.result.checks_deferred and .result.findings[0].kind=="unresolved_merge"'
file=".lorebin/records/$shared/RECORD.md"
git show ":2:$file" >"$file"
git add "$file"
report
check --arg id "$shared" '.result.merge=="pending" and any(.result.findings[]; .kind=="divergent_edit" and .records==[$id])'

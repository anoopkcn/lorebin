#!/bin/sh
set -eu

bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_DATA_HOME="$tmp/data"
mkdir -p "$HOME" "$tmp/project"
cd "$tmp/project"
"$bin" project --init >/dev/null

reject() {
    if "$bin" "$@" >out 2>err; then
        echo "expected failure: $*" >&2
        exit 1
    fi
}
warns() {
    want=$1
    shift
    "$bin" "$@" 2>err >/dev/null
    grep -Fq "$want" err
}
silent() {
    "$bin" --quiet "$@" 2>err >/dev/null
    test ! -s err
}
check_findings() {
    "$bin" doctor --json | jq -e "$@" >/dev/null
}

base=$("$bin" add 'Default limit' --type rule --slug default-limit --subject csv.rows --context env=prod --data '{"rows":1000}' --rationale Tested)
for data in '{"row":5}' '{}' '{"rows":5,"extra":1}'; do
    reject add bad --type rule --subject csv.rows --context env=prod --context os=mac --extends default-limit --data "$data"
    grep -Fq "$base" err
done
reject add bad --type rule --subject csv.rows --context env=prod --context os=mac --extends default-limit --data '{"rows":"lots"}'
grep -Fq "sets 'rows' to text, but the rule it extends uses a number" err
silent add 'Mac limit' --type rule --slug mac-limit --subject csv.rows --context env=prod --context os=mac --extends default-limit --data '{"rows":500}' --rationale Tested
reject edit mac-limit --data '{"rows":true}'
silent add 'Log skips' --type rule --subject csv.logging --data '{"level":"warn"}' --link default-limit --rationale Safety
silent add 'Prose only' --type rule --slug prose --subject csv.format --rationale Agreed
silent add 'Prose exception' --type rule --subject csv.format --context os=mac --extends prose --data '{"quote":true}' --rationale Agreed
"$bin" doctor

"$bin" edit default-limit --data '{"limit":1000}' >/dev/null
if "$bin" doctor --json >issues; then exit 1; fi
jq -e --arg base "$base" '.result.findings | map(select(.level=="fix")) | length==1 and .[0].target==$base and (.[0].reason | contains("needs '"'limit'"'"))' issues >/dev/null
silent edit mac-limit --title 'Smaller Mac limit'
"$bin" timeline mac-limit --plan verify --due 2099-01-01 >/dev/null
reject edit mac-limit --data '{"rows":400}'
"$bin" edit mac-limit --data '{"limit":500}' >/dev/null
"$bin" doctor

"$bin" add 'Linux limit' --type rule --subject csv.rows --context env=test --data '{"max":"many"}' --rationale Tested >/dev/null
check_findings '.result | .counts.fix == 0 and ([.findings[] | select(.kind=="different_data")] | length)==1'
"$bin" doctor

reject edit default-limit --link mac-limit
grep -Fq "The 'extends' link would create a cycle" err

silent add 'Rows fit' --type fact --slug rows-fit --evidence Run
peak=$("$bin" add 'Peak' --type note --slug peak-note)
reject edit default-limit --contradicts peak-note
file=".lorebin/records/$base/RECORD.md"
cp "$file" saved-rule
for key in CONTRADICTS SUPERSEDES CONSTRAINED-BY; do
    sed "s/^- TYPE: rule$/- TYPE: rule\\
- $key: $peak/" saved-rule >"$file"
    if "$bin" doctor --json >issues; then exit 1; fi
    jq -e --arg key "$key" '.result.findings | map(select(.level=="fix")) | length==1 and .[0].line==4 and (.[0].reason | contains($key))' issues >/dev/null
    reject edit default-limit --title Changed
    grep -Fq "$key" err
done
cp saved-rule "$file"
silent add 'Rows exceed the budget' --type fact --slug overflow --evidence Run
"$bin" edit rows-fit --contradicts overflow >/dev/null
check_findings '[.result.findings[] | select(.kind=="contradiction")] | length==1'
"$bin" edit overflow --contradicts rows-fit >/dev/null
check_findings '[.result.findings[] | select(.kind=="contradiction")] | length==1'
"$bin" edit rows-fit --unlink overflow >/dev/null
"$bin" edit overflow --unlink rows-fit >/dev/null
check_findings 'all(.result.findings[]; .kind!="contradiction")'

warns "Subject 'csv.row' is new. Did you mean 'csv.rows'?" add 'Near subject' --type note --slug near-note --subject csv.row
silent edit near-note --subject csv.rows
silent add 'Memory' --type fact --slug memory-fact --context worker.memory=256MiB
warns "Context key 'worker.memroy' is new. Did you mean 'worker.memory'?" edit rows-fit --context worker.memroy=512MiB
silent edit rows-fit --title 'Rows still fit'
silent add 'Node one' --type note --context node1=up
silent add 'Node two' --type note --context node2=up
warns "Action 'verfiy' is new. Did you mean 'verify'?" timeline memory-fact --plan verfiy --due 2099-01-01
warns "Context key 'worker.memry' is new. Did you mean 'worker.memory'?" timeline memory-fact --plan verify --changed worker.memry=1
silent timeline memory-fact --plan verify --changed worker.memory
"$bin" add 'Near JSON' --type note --subject csv.rowz --json 2>/dev/null | jq -e '.result.id' >/dev/null
"$bin" doctor

fact=$("$bin" show rows-fit --json | jq -r .result.record.id)
file=.lorebin/records/$fact/RECORD.md
cp "$file" saved
field() {
    awk -v line="$1" '{ print } /^- TYPE:/ { print line }' saved >"$file"
}
field '- PRIORITY: high'
"$bin" doctor
check_findings '.result | .counts.fix == 0 and any(.findings[]; .kind=="unknown_field" and (.reason | contains("PRIORITY")))'
for line in "- OVERRIDES: $base" "- PARENT: $base@abc" '- ASUMES: nothing' '- assumes: nothing' '- SUBJCT: csv'; do
    field "$line"
    if "$bin" doctor >out; then exit 1; fi
    grep -Fq "$file:4: unknown" out
done
grep -Fq "unknown field 'SUBJCT', did you mean 'SUBJECT'?" out
field "- OVERRIDES: $base"
if "$bin" doctor --json >issues; then exit 1; fi
jq -e --arg base "$base" '.result.findings | map(select(.level=="fix")) | length==1 and .[0].target==$base and .[0].line==4' issues >/dev/null
cp saved "$file"
"$bin" doctor

mkdir "$tmp/new"
cd "$tmp/new"
"$bin" project --init >/dev/null
silent add 'First reading' --type note --subject csv.rows
test ! -e "$XDG_DATA_HOME/lorebin/index.sqlite" || rm "$XDG_DATA_HOME/lorebin/index.sqlite"
warns "Subject 'csv.rosw' is new. Did you mean 'csv.rows'?" add 'Second reading' --type note --subject csv.rosw

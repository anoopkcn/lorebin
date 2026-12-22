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
silent() {
    "$bin" "$@" 2>err >/dev/null
    test ! -s err
}
advice() {
    "$bin" doctor --advice --json | jq -e "$@" >/dev/null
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
jq -e --arg base "$base" '.result | length==1 and .[0].target==$base and (.[0].reason | contains("needs '"'limit'"'"))' issues >/dev/null
silent edit mac-limit --title 'Smaller Mac limit'
"$bin" timeline mac-limit --plan verify --due 2099-01-01 >/dev/null
reject edit mac-limit --data '{"rows":400}'
"$bin" edit mac-limit --data '{"limit":500}' >/dev/null
"$bin" doctor

"$bin" add 'Linux limit' --type rule --subject csv.rows --context env=test --data '{"max":"many"}' --rationale Tested >/dev/null
advice '.result | .issues==[] and ([.advice[] | select(.kind=="different_data")] | length)==1'
"$bin" doctor

reject link default-limit mac-limit
grep -Fq "The 'extends' link would create a cycle" err

silent add 'Rows fit' --type fact --slug rows-fit --evidence Run
silent add 'Peak' --type note --slug peak-note
"$bin" link default-limit contradicts peak-note >/dev/null
advice '[.result.advice[] | select(.kind=="contradiction")] | length==1'
"$bin" link peak-note contradicts default-limit >/dev/null
advice '[.result.advice[] | select(.kind=="contradiction")] | length==1'
"$bin" unlink default-limit peak-note >/dev/null
"$bin" unlink peak-note default-limit >/dev/null
advice 'all(.result.advice[]; .kind!="contradiction")'

fact=$("$bin" show rows-fit --json | jq -r .result.record.id)
file=.lorebin/records/$fact/RECORD.md
cp "$file" saved
field() {
    awk -v line="$1" '{ print } /^- TYPE:/ { print line }' saved >"$file"
}
field '- PRIORITY: high'
"$bin" doctor
advice '.result | .issues==[] and any(.advice[]; .kind=="unknown_field" and (.reason | contains("PRIORITY")))'
for line in "- OVERRIDES: $base" "- PARENT: $base@abc" '- ASUMES: nothing' '- assumes: nothing' '- SUBJCT: csv'; do
    field "$line"
    if "$bin" doctor >out; then exit 1; fi
    grep -Fq "$file:4: unknown" out
done
grep -Fq "unknown field 'SUBJCT', did you mean 'SUBJECT'?" out
field "- OVERRIDES: $base"
if "$bin" doctor --json >issues; then exit 1; fi
jq -e --arg base "$base" '.result | length==1 and .[0].target==$base and .[0].line==4' issues >/dev/null
cp saved "$file"
"$bin" doctor

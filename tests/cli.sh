#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"

expect_error() {
    expected=$1
    shift
    code=0
    "$bin" "$@" >out 2>err || code=$?
    test "$code" = "$expected"
    test ! -s out
}

mkdir -p tasks sub
echo untouched >tasks/legacy
expect_error 3 ls
grep -q 'lorebin init' err
"$bin" init
test -z "$("$bin" ls)"
test "$(cat tasks/legacy)" = untouched
id=$("$bin" new "Check versions" --tag bug)
note=$("$bin" new "Evidence" --type note)
"$bin" init
test "$(cd sub && "$bin" ls)" = "$id  Check versions"
expect_error 3 --root sub ls
"$bin" show "${note#*-}" --json | jq -e --arg id "$note" '.version == 1 and .result.record.id == $id' >/dev/null

#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
"$bin" init >/dev/null
for title in alpha beta gamma; do
    id=$("$bin" new "$title")
    printf '%s  %s\n' "$id" "$title"
done >tasks
LC_ALL=C sort tasks >expected
"$bin" ls | cmp - expected
"$bin" ready | cmp - expected
"$bin" ls --json >default.json
jq -er '.result[] | "\(.id)  \(.title)"' default.json | cmp - expected
LC_ALL=C sort -r tasks >reversed
jq -S '.result |= reverse' default.json >reversed.json
"$bin" help >usage
for flag in -r --reverse; do
    "$bin" ls "$flag" | cmp - reversed
    "$bin" ls "$flag" --json | jq -S . | cmp - reversed.json
    code=0
    "$bin" ready "$flag" >out 2>err || code=$?
    test "$code" = 2
    test ! -s out
    grep -Eq -- "(^|[^-[:alnum:]])$flag([^[:alnum:]]|$)" usage
    echo "pass $flag"
done

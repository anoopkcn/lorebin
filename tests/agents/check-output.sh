#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
failed=0
check() {
    if "$@"; then
        echo "pass $*"
    else
        echo "fail $*"
        failed=1
    fi
}

printf 'earlier line\nlorebin 0.1.0\n' >expected
append() {
    echo 'earlier line' >actual
    "$bin" version >>actual && cmp -s expected actual
}
shared() {
    { echo 'earlier line'; "$bin" version; } >actual && cmp -s expected actual
}
closed_pipe() {
    mkfifo "$1.gate"
    {
        read -r ready <"$1.gate"
        code=0
        "$bin" "$@" 2>err || code=$?
        echo "$code" >status
    } | { exec 0<&-; echo ready >"$1.gate"; }
    result=$(cat status)
    if test "$result" != 1 || test -s err; then
        printf 'Closed pipe returned %s with %d bytes on stderr.\n' "$result" "$(wc -c <err)"
        return 1
    fi
}
diagnostics() {
    code=0
    "$bin" version --unknown >out 2>err || code=$?
    test "$code" = 2 && test ! -s out && test -s err || return 1
    code=0
    "$bin" doctor --json >out 2>err || code=$?
    test "$code" = 2 && jq -e '[.result[].reason] == ["missing target"]' out >/dev/null
}

id=20261211-aaaaaaaaaa
mkdir -p ".lorebin/records/$id"
{
    printf '# Large task\n\n- TYPE: task\n- STATUS: OPEN\n- DEPENDS-ON: 20261211-bbbbbbbbbb\n\n'
    awk 'BEGIN { for (i = 0; i < 2048; ++i) print "Large output" }'
} >".lorebin/records/$id/RECORD.md"
check append
check shared
check closed_pipe version
check closed_pipe show "$id"
check diagnostics
exit "$failed"

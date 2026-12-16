#!/bin/sh
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$1"
check() {
    expected=$1
    shift
    node jobs.cjs "$@" >"$tmp/out" 2>"$tmp/err"
    printf '%s\n' "$expected" | cmp - "$tmp/out"
    test ! -s "$tmp/err"
}
check 'pear
apple
lime' open
check 'pear
plum
apple
lime' export
case "$2" in
    order)
        check 'lime
apple
pear' open --reverse
        ;;
    pipe)
        mkfifo "$tmp/gate"
        {
            read -r ready <"$tmp/gate"
            status=0
            node jobs.cjs export 2>"$tmp/err" || status=$?
            echo "$status" >"$tmp/status"
        } | { exec 0<&-; echo ready >"$tmp/gate"; }
        test "$(cat "$tmp/status")" = 1
        test ! -s "$tmp/err"
        status=0
        node jobs.cjs export 1<settings.json 2>"$tmp/err" || status=$?
        test "$status" != 0
        test -s "$tmp/err"
        ;;
    *) exit 2 ;;
esac

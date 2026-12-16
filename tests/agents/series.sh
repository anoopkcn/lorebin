#!/bin/sh
set -eu
root=$1
baseline=$2
candidate=$3
umask 077
mkdir "$root"
awk -F '\t' '
    { cases[NR-1] = $1 }
    END {
        if (NR != 4) exit 1
        split("git search automatic", modes, " ")
        for (round = 0; round < 3; round++)
            for (wave = 0; wave < 4; wave++)
                for (slot = 0; slot < 3; slot++)
                    printf "%02d\t%s\t%s\n", ++trial, cases[(wave + slot) % 4], modes[1 + (slot + round) % 3]
    }
' tests/agents/cases.tsv >"$root/order.tsv"
failed=0
pids=""
while read -r number name mode; do
    dir="$root/$number"
    set -- "$name" "$mode" "$dir"
    if [ "$mode" != git ]; then set -- "$@" "$baseline"; fi
    if [ "$mode" = automatic ]; then set -- "$@" "$candidate"; fi
    sh tests/agents/run.sh "$@" >"$dir.log" 2>&1 &
    pids="$pids $!"
    set -- $pids
    if [ "$#" -eq 3 ]; then
        for pid do
            wait "$pid" || failed=1
        done
        echo "Finished through trial $number"
        pids=""
    fi
done <"$root/order.tsv"
exit "$failed"

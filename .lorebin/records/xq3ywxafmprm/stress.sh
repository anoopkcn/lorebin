#!/bin/sh
# Usage: sh stress.sh LOREBIN_BINARY PROJECT_DIR (a project with at least eight records)
# Eight loops of append, ls and search on one project at once.
B=$1 P=$2
ids=$(ls "$P/.lorebin/records" | head -8)
for id in $ids; do
    (
        for r in $(seq 1 15); do
            echo "Stress line $r from $id." | "$B" --root "$P" append "$id" --section Findings --stdin >/dev/null || echo "append fail $id $?"
            "$B" --root "$P" ls >/dev/null || echo "ls fail $?"
            "$B" --root "$P" search Stress >/dev/null 2>"$P.err.$id" || echo "search fail $? $(cat "$P.err.$id")"
        done
    ) &
done
wait
for id in $ids; do grep -c 'Stress line' "$P/.lorebin/records/$id/RECORD.md"; done | sort | uniq -c
"$B" --root "$P" search Stress --max-bytes 1000000 --json | python3 -c 'import sys,json; r=json.load(sys.stdin)["result"]["matches"]; print("records with Stress:", len(r), "stress lines:", sum(p["text"].count("Stress line") for m in r for p in m["passages"]))'
sqlite3 "$P/.lorebin/cache/index.sqlite" "SELECT (SELECT count(*) FROM docs), (SELECT count(*) FROM stamps), (SELECT count(*) FROM stamps WHERE doc NOT IN (SELECT rowid FROM docs))"

#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export XDG_DATA_HOME="$tmp/data"
data="$XDG_DATA_HOME/lorebin"
cd "$tmp"
git init -qb main primary
cd primary
"$bin" project --init >/dev/null
id=$("$bin" add "Primary note" --type note --slug primary-note)
git add .lorebin
git -c user.name=Tester -c user.email=test@example.org -c commit.gpgsign=false commit -qm "Start worktree test"
git worktree add -qb feature ../topic
"$bin" sync >/dev/null
test "$(ls -A .lorebin)" = "$(printf 'id\nrecords')"
test "$(ls -A "$data")" = "$(printf 'index.sqlite\nlorebin.sqlite')"
cd ../topic
"$bin" sync >/dev/null
"$bin" query 'SELECT title FROM records' | grep -Fxq 'Primary note'
if "$bin" query 'SELECT * FROM i1_records' >/dev/null 2>&1; then exit 1; fi
if "$bin" query 'SELECT count(*) FROM I1_RECORDS' >/dev/null 2>&1; then exit 1; fi
"$bin" query 'WITH q AS (SELECT title FROM "records" LIMIT 1) SELECT count(*) AS records, 1 AS "all tags" FROM q' --json |
    jq -e '.result == {columns:["records","all tags"], rows:[[1,1]]}' >/dev/null
if "$bin" query 'SELECT * FROM partitions' >/dev/null 2>&1; then exit 1; fi
"$bin" edit "$id" --title "Review branch" >/dev/null
"$bin" sync >/dev/null
"$bin" query 'SELECT title FROM records' | grep -Fxq 'Review branch'
cd ../primary
"$bin" query 'SELECT title FROM records' | grep -Fxq 'Primary note'

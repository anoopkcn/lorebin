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
project=$(cat .lorebin/id)
"$bin" project --slug handbook >/dev/null
id=$("$bin" add "Primary note" --type note --slug primary-note)
git add .lorebin
git -c user.name=Tester -c user.email=test@example.org -c commit.gpgsign=false commit -qm "Start worktree test"
git worktree add -qb feature ../topic
git worktree add -qb review ../review
"$bin" sync >/dev/null
test "$(ls -A .lorebin)" = "$(printf 'id\nrecords')"
test "$(ls -A "$data")" = "$(printf 'index.sqlite\nlorebin.sqlite')"
cd ../topic
"$bin" project --json | jq -e '.result.slug == "handbook"' >/dev/null
if LOREBIN_ALLOW_WRITES=add "$bin" add "Implicit draft" >/dev/null 2>&1; then exit 1; fi
draft=$(LOREBIN_ALLOW_WRITES=add.draft "$bin" add "Unsubmitted note" --type note)
edit=$("$bin" edit "$id" --title "Proposed change")
test "$("$bin" list --drafts --quiet | sort)" = "$(printf '%s\n%s\n' "$draft" "$edit" | sort)"
submitted=$("$bin" add "$edit")
new=$("$bin" add "New note" --type note --slug new-note)
pending=$("$bin" add "$new" --inbox)
test -z "$(git status --porcelain --untracked-files=all)"
"$bin" sync >/dev/null
"$bin" query 'SELECT title FROM records' | grep -Fxq 'Primary note'
if "$bin" query 'SELECT * FROM i1_records' >/dev/null 2>&1; then exit 1; fi
if "$bin" query 'SELECT count(*) FROM I1_RECORDS' >/dev/null 2>&1; then exit 1; fi
"$bin" query 'WITH q AS (SELECT title FROM "records" LIMIT 1) SELECT count(*) AS records, 1 AS "all tags" FROM q' --json |
    jq -e '.result == {columns:["records","all tags"], rows:[[1,1]]}' >/dev/null
if "$bin" query 'SELECT * FROM partitions' >/dev/null 2>&1; then exit 1; fi
if "$bin" accept "$submitted" >/dev/null 2>&1; then exit 1; fi
cd ../review
test -z "$("$bin" list --drafts --quiet)"
test "$("$bin" list --inbox --status pending --quiet | sort)" = "$(printf '%s\n%s\n' "$submitted" "$pending" | sort)"
stale=$("$bin" add "$("$bin" edit "$id" --title "Another edit")")
"$bin" edit "$id" --publish --title "Review branch" >/dev/null
"$bin" sync >/dev/null
"$bin" query 'SELECT title FROM records' | grep -Fxq 'Review branch'
branch_revision=$("$bin" show "$id" --json | jq -er .result.record.revision)
git checkout -q --detach
git branch -D review >/dev/null
cd ../primary
"$bin" project --prune --dry-run --json | jq -e '.result.worktrees == []' >/dev/null
test -z "$("$bin" list --drafts --quiet)"
"$bin" query 'SELECT title FROM records' | grep -Fxq 'Primary note'
git worktree remove ../topic
"$bin" project --prune --dry-run --json | jq -e '.result.worktrees | length == 1 and .[0].drafts == 1' >/dev/null
"$bin" project --prune --json | jq -e '.result.worktrees | length == 1 and .[0].drafts == 1' >/dev/null
test "$("$bin" list --drafts --quiet)" = "$draft"
test "$("$bin" accept "$submitted")" = "$id"
test "$("$bin" accept "$submitted")" = "$id"
if "$bin" accept "$stale" >/dev/null 2>&1; then exit 1; fi
"$bin" show "$stale" --json | jq -e '.result.status == "pending"' >/dev/null
grep -Fxq '# Proposed change' ".lorebin/records/$id/RECORD.md"
saved=$("$bin" accept "$pending")
grep -Fxq '# New note' ".lorebin/records/$saved/RECORD.md"
grep -Fxq -- '- SLUG: new-note' ".lorebin/records/$saved/RECORD.md"
auto=$("$bin" --root ../review add "Recover this automatically")
git worktree remove --force ../review
"$bin" list --drafts --quiet | grep -Fxq "$auto"
"$bin" show "$id" --revision "$branch_revision" --format markdown | grep -Fxq '# Review branch'
"$bin" project --list --json | jq -e '.result | length == 1 and .[0].slug == "handbook"' >/dev/null
rm "$data/index.sqlite"
cd ..
mv primary moved
cd moved
test "$(cat .lorebin/id)" = "$project"
"$bin" project --json | jq -e '.result.slug == "handbook"' >/dev/null
if "$bin" project --slug Uppercase >/dev/null 2>&1; then exit 1; fi
mkdir ../other
"$bin" --root ../other project --init >/dev/null
if "$bin" --root ../other project --slug handbook >/dev/null 2>&1; then exit 1; fi
"$bin" project --slug field-guide --json | jq -e '.result.slug == "field-guide"' >/dev/null
"$bin" project --remove-slug --json | jq -e '.result.slug == "moved"' >/dev/null
"$bin" sync >/dev/null
"$bin" recall --broad proposed | grep -Fq "$id"
"$bin" list --drafts --quiet | grep -Fxq "$auto"
"$bin" show "$id" --history --json | jq -e '.result | length >= 2' >/dev/null
test "$(ls -A .lorebin)" = "$(printf 'id\nrecords')"
test "$(ls -A "$data")" = "$(printf 'index.sqlite\nlorebin.sqlite')"

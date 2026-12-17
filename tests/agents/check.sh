#!/bin/sh
set -eu
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sh tests/agents/prepare.sh git "$tmp/git"
sh tests/agents/prepare.sh search "$tmp/search" "$1"
sh tests/agents/prepare.sh automatic "$tmp/automatic" "$1" "${2:-zig-out/bin/lorebin}"
for trial in "$tmp/git" "$tmp/search" "$tmp/automatic"; do
    git -C "$trial/repo" rev-list --all -- .lorebin >"$tmp/history"
    test ! -s "$tmp/history"
    test -z "$(git -C "$trial/repo" remote)"
    if git -C "$trial/repo" cat-file -e '9f0bc667cb86d5a423baba8007fc1928528e41b6^{commit}' 2>/dev/null; then
        echo "The later fix is visible in $trial." >&2
        exit 1
    fi
done
test ! -e "$tmp/git/lookup.sh"
diff -r "$tmp/search/manual/.lorebin/records" "$tmp/automatic/manual/.lorebin/records"
for file in "$tmp"/search/manual/.lorebin/records/*/RECORD.md; do
    id=$(basename "$(dirname "$file")")
    sed 's/^- TYPE: work$/- TYPE: task/' "$tmp/automatic/repo/.lorebin/records/$id/RECORD.md" | cmp - "$file"
done
while IFS="$(printf '\t')" read -r name location query target task; do
    test -n "$(sed -n "${location##*:}p" "$tmp/git/repo/${location%:*}")"
    sh tests/agents/prompt.sh "$tmp/git" "$name" >"$tmp/prompt"
    test "$(head -1 "$tmp/prompt")" = "$task"
    sh "$tmp/search/lookup.sh" search "$query" >"$tmp/result"
    first=$(awk 'NR == 1 { print $1 }' "$tmp/result")
    printf '%s  %s\n' "$name" "${first:--}"
    test "${first:--}" = "$target"
    sh tests/agents/prompt.sh "$tmp/automatic" "$name" >"$tmp/prompt"
    ids=$(tail -1 "$tmp/automatic/lookups.tsv" | cut -f4)
    test "${ids:--}" = "$target"
    if [ "$target" != - ]; then grep -Fq "$target" "$tmp/prompt"; fi
done <tests/agents/cases.tsv
sh "$tmp/search/lookup.sh" full 006jy5vvmyyf >"$tmp/report"
grep -Fxq -- '- STATUS: OPEN' "$tmp/report"
grep -Fxq '## Findings' "$tmp/report"
if grep -Eq '^## (Resolution|Verification)' "$tmp/report"; then exit 1; fi

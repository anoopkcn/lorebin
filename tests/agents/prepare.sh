#!/bin/sh
set -eu
start=6825ff3f34c67cf10e3b5f1ae36e065daf2b3b00
case "${1:-}/$#" in
    git/2) ;;
    search/3|automatic/4)
        if [ "$("$3" version)" != 'lorebin 0.7.5' ]; then
            echo "Supply the Lorebin v0.7.5 executable built for the baseline." >&2
            exit 2
        fi
        ;;
    *)
        echo "Usage: sh tests/agents/prepare.sh git DIR | search DIR BASELINE | automatic DIR BASELINE CANDIDATE" >&2
        exit 2
        ;;
esac
umask 077
mkdir "$2"
trial=$(realpath "$2")
repo="$trial/repo"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export LC_ALL=C HOME="$trial/home" XDG_DATA_HOME="$trial/data" GIT_CONFIG_NOSYSTEM=1 GIT_NO_REPLACE_OBJECTS=1
mkdir "$HOME"
git init -q -b main "$repo"
git fast-export --use-done-feature "$start" -- .gitignore LICENSE README.md build.zig build.zig.zon src tests >"$tmp/history"
sed -E "s@^(commit|reset) $start\$@\\1 refs/heads/main@" "$tmp/history" | git -C "$repo" fast-import --quiet
git -C "$repo" checkout -q
test "$(git -C "$repo" rev-parse HEAD)" = e56bc223b72df543f180d7a90e5ec80c65d2f0e4
test "$(git -C "$repo" for-each-ref --format='%(refname)')" = refs/heads/main
test ! -e "$repo/.git/objects/info/alternates"
git -C "$repo" fsck --full --no-reflogs --unreachable >"$tmp/unreachable"
test ! -s "$tmp/unreachable"
test ! -e "$repo/.lorebin"
if [ "$1" != git ]; then
    cp "$3" "$trial/lorebin"
    cp tests/agents/lookup.sh "$trial/"
    echo '/.lorebin/' >>"$repo/.git/info/exclude"
    git archive "$start" .lorebin/records | tar -xf - -C "$tmp"
    for file in "$tmp"/.lorebin/records/*/RECORD.md; do
        old=$(basename "$(dirname "$file")")
        dir="$trial/manual/.lorebin/records/00${old#*-}"
        mkdir -p "$dir"
        awk -v day="${old%-*}" '
            /^- SOURCE: / { sub(/[0-9]+-/, "00") }
            { print }
            /^- TYPE: task$/ { print "- CREATED: 2026-12-" substr(day, 7) "T00:00:00.000Z" }
        ' "$file" >"$dir/RECORD.md"
        if [ "$1" = automatic ]; then
            copy="$repo/.lorebin/records/00${old#*-}"
            mkdir -p "$copy"
            sed 's/^- TYPE: task$/- TYPE: work/' "$dir/RECORD.md" >"$copy/RECORD.md"
        fi
    done
    "$trial/lorebin" --root "$trial/manual" sync
    "$trial/lorebin" --root "$trial/manual" list --all --json | jq -e '.result | length == 11' >/dev/null
    if [ "$1" = automatic ]; then
        cp "$4" "$trial/candidate"
        "$trial/candidate" --root "$repo" sync >/dev/null
    fi
fi
test -z "$(git -C "$repo" status --porcelain)"
echo "$repo"

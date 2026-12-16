set -eu
umask 077
here=$(dirname "$0")
rev=$(awk -F '\t' -v id="$1" '$1 == id {print $2}' "$here/cases.tsv")
test -n "$rev"
mkdir "$2"
trial=$(realpath "$2")
repo="$trial/repo"
export HOME="$trial/home" XDG_DATA_HOME="$trial/data" GIT_CONFIG_NOSYSTEM=1 GIT_NO_REPLACE_OBJECTS=1
mkdir "$HOME" "$trial/tmp"
git init -q -b main "$repo"
set -- .gitignore LICENSE README.md build.zig build.zig.zon skills src tests/cli.sh tests/skill.sh tests/zenv tests/decisions.sh tests/history.sh tests/first-session.sh tests/changes.sh tests/ranking/locations
git fast-export --use-done-feature "$rev" -- "$@" >"$trial/export"
sed -E "s@^(commit|reset) $rev\$@\\1 refs/heads/main@" "$trial/export" | git -C "$repo" fast-import --quiet
git -C "$repo" checkout -q
git -C "$repo" fsck --full --no-reflogs --unreachable >"$trial/unreachable"
test ! -s "$trial/unreachable"
test "$(git -C "$repo" for-each-ref --format='%(refname)')" = refs/heads/main
test ! -e "$repo/.lorebin"
test ! -e "$repo/tests/agents"
git ls-tree -r "$rev" -- "$@" >"$trial/source"
git -C "$repo" ls-tree -r HEAD | cmp - "$trial/source"
printf '/sample/\n/lorebin\n' >>"$repo/.git/info/exclude"

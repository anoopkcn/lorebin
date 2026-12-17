#!/bin/sh
set -eu
trial=$(dirname "$(realpath "$0")")
export LC_ALL=C HOME="$trial/home" XDG_DATA_HOME="$trial/data"
operation=$1
bin="$trial/lorebin"
root="$trial/manual"
case "$1" in
    search) set -- search --local --brief -- "$2" ;;
    file) set -- search --local --brief --file "$2" ;;
    show) set -- show --brief -- "$2" ;;
    full) set -- show --full -- "$2" ;;
    line) root="$trial/repo"; bin="$trial/candidate"; set -- recall --line "$2" ;;
    review)
        root="$trial/repo"
        bin="$trial/candidate"
        git -C "$trial/repo" diff --no-ext-diff | git hash-object --stdin >"$trial/reviewed"
        set -- review --diff
        ;;
    *) echo "Use search QUERY, file PATH, show ID or full ID." >&2; exit 2 ;;
esac
out=$(mktemp)
trap 'rm -f "$out"' EXIT
status=0
"$bin" --root "$root" "$@" >"$out" 2>&1 || status=$?
ids=$(awk 'length($1) == 12 && $1 ~ /^00[a-z0-9]+$/ { printf "%s%s", sep, $1; sep = " " }' "$out")
printf '%s\t%s\t%d\t%s\n' "$operation" "$status" "$(wc -c <"$out")" "$ids" >>"$trial/lookups.tsv"
cat "$out"
exit "$status"

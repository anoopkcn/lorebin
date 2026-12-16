#!/bin/sh
set -eu
current=$(realpath "$1")
old=$(realpath "$2")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
tmp=$(realpath "$tmp")
export HOME="$tmp/home" XDG_DATA_HOME="$tmp/data" GIT_CEILING_DIRECTORIES="$tmp" LC_ALL=C
mkdir "$HOME" "$tmp/original"
cd "$tmp/original"
registry="$XDG_DATA_HOME/lorebin/registry.sqlite"
index=.lorebin/cache/index.sqlite
records=.lorebin/records
version=$("$old" version)
echo "Checking $version with $("$current" version)"

reject() {
    expected=$1
    shift
    code=0
    "$@" >"$tmp/out" 2>"$tmp/error" || code=$?
    test "$code" = "$expected"
    test ! -s "$tmp/out"
    test -s "$tmp/error"
}

legacy() {
    id=$("$old" new "Read old records" -m 'Keep this text.')
    pending=$("$old" new "Old proposal" --inbox --source "$id" -m 'Keep this proposal.')
    "$old" show "$id" --full --json >"$tmp/record"
    "$old" list --inbox --json >"$tmp/inbox"
    test "$(sqlite3 "$registry" 'PRAGMA user_version')" = 4
    cp "$registry" "$tmp/before"
    cp -R .lorebin "$tmp/snapshot"
    reject 2 "$current" sync
    grep -q 'date-based IDs' "$tmp/error"
    reject 2 "$current" project upgrade
    reject 1 "$current" project list
    grep -q 'date-based' "$tmp/error"
    cmp "$tmp/before" "$registry"
    diff -r "$tmp/snapshot" .lorebin
    "$old" show "$id" --full --json >"$tmp/restored"
    cmp "$tmp/record" "$tmp/restored"
    "$old" list --inbox --json >"$tmp/restored"
    cmp "$tmp/inbox" "$tmp/restored"
    jq -e --arg id "$pending" '.result[0].id == $id' "$tmp/restored" >/dev/null
    echo "The old binary can still read the date-based records and inbox."
}

snapshot() {
    bin=$1
    dest=$2
    mkdir "$dest"
    "$bin" list --all --json >"$dest/list"
    "$bin" list --ready --json >"$dest/ready"
    "$bin" show upgrade --json >"$dest/task"
    "$bin" show "$task" --full --json >"$dest/full"
    "$bin" show "$original" --json >"$dest/replaced"
    "$bin" search --local tourmaline --json >"$dest/search"
    "$bin" query 'SELECT id, title FROM records ORDER BY id' --json >"$dest/query"
    "$bin" show "$proposal" --full --json >"$dest/proposal"
    if test "$bin" = "$old"; then
        "$bin" list --inbox --json >"$dest/inbox"
        "$bin" show "$proposal" --history --json >"$dest/history"
    else
        "$bin" suggestion list --json >"$dest/inbox"
        "$bin" suggestion history "$proposal" --json >"$dest/history"
    fi
    "$bin" project --json >"$dest/project"
    "$bin" project acceptance --json >"$dest/policy"
    "$bin" project scope --json >"$dest/scope"
    "$bin" doctor --json >"$dest/doctor"
    jq -e -s 'length == 14 and all(.[]; .version == 1 and has("result"))' "$dest"/* >/dev/null
}

"$old" init >/dev/null
case "$version" in
    "lorebin 0.4.6") legacy; exit 0 ;;
    "lorebin 0.7.2") schema=11 ;;
    "lorebin 0.7.5"|"lorebin 0.9.0") schema=12 ;;
    *) echo "Unexpected baseline $version" >&2; exit 2 ;;
esac
original=$("$old" new "First choice" -t decision)
replacement=$("$old" new "Current choice" -t decision --supersedes "$original")
note=$("$old" new "Search example" -t note -m 'Find tourmaline here.')
first=$("$old" new "Make a backup")
task=$("$old" new "Check the upgrade" --slug upgrade --source "$note" --depends-on "$first" --file report.txt --tag sample -m 'Read [the attachment](sample.bin).')
file="$records/$task/RECORD.md"
printf '\000\377\001\n' >"$records/$task/sample.bin"
awk '{print} /^- TYPE:/ {print "- CUSTOM: keep"}' "$file" >"$tmp/text"
printf '\n## Unrelated\n\n```text\n## Literal heading\n```\n' >>"$tmp/text"
awk '{printf "%s\r\n", $0}' "$tmp/text" >"$file"
"$old" sync >/dev/null
proposal=$("$old" new "Pending review" --inbox --source "$task" -m 'Keep this proposal.')
"$old" edit "$proposal" --slug proposed --add-tag private --append Review -m 'Keep this review.' >/dev/null
cp -R "$tmp/original" "$tmp/upgrade"
cd "$tmp/upgrade"
"$old" project scope local >/dev/null
"$old" project acceptance manual >/dev/null
snapshot "$old" "$tmp/before"
cp "$registry" "$tmp/registry"
test "$(sqlite3 "$registry" 'PRAGMA user_version')" = 7
test "$(sqlite3 "$index" 'PRAGMA user_version')" = "$schema"
jq -e --arg id "$first" '.result | map(.id) == [$id]' "$tmp/before/ready" >/dev/null
jq -e '.result.policy == "manual"' "$tmp/before/policy" >/dev/null
jq -e '.result.scope == "local"' "$tmp/before/scope" >/dev/null
jq -e --arg id "$replacement" '.result.superseded_by == [$id]' "$tmp/before/replaced" >/dev/null
jq -e --arg id "$note" '.result.matches[0].record.id == $id' "$tmp/before/search" >/dev/null
jq -e '.result.status == "pending" and .result.evidence[0].text == "Keep this review."' "$tmp/before/proposal" >/dev/null

"$current" sync >/dev/null
test "$(sqlite3 "$index" 'PRAGMA user_version')" = 12
snapshot "$current" "$tmp/after"
for path in "$tmp/before"/*; do
    jq -S --argjson schema "$schema" '
        if $schema == 11 then
            walk(if type == "object" and has("created") then .updated //= .created else . end)
        else . end' "$path" >"$tmp/expected"
    jq -S . "$tmp/after/${path##*/}" >"$tmp/actual"
    diff -u "$tmp/expected" "$tmp/actual"
done
cmp "$tmp/original/.lorebin/id" .lorebin/id
diff -r "$tmp/original/$records" "$records"
cmp "$tmp/registry" "$registry"
reject 2 "$current" list --inbox
reject 2 "$current" show "$proposal" --history

sqlite3 "$index" 'PRAGMA user_version = 999'
"$current" sync --json | jq -e '.result.added == 5' >/dev/null
test "$(sqlite3 "$index" 'PRAGMA user_version')" = 12
snapshot "$current" "$tmp/rebuilt"
diff -r "$tmp/after" "$tmp/rebuilt"
for unsupported in 999 0; do
    sqlite3 "$registry" "PRAGMA user_version = $unsupported"
    cp "$registry" "$tmp/unsupported"
    reject 1 "$current" suggestion list
    grep -q 'Unsupported project registry version' "$tmp/error"
    cmp "$tmp/unsupported" "$registry"
    cp "$tmp/registry" "$registry"
done

sed '/^- CREATED:/d' "$tmp/original/$file" >"$file"
reject 2 "$current" sync
grep -q 'missing CREATED' "$tmp/error"
cp "$tmp/original/$file" "$file"
"$current" sync >/dev/null
snapshot "$current" "$tmp/recovered"
diff -r "$tmp/after" "$tmp/recovered"
diff -r "$tmp/original/$records" "$records"
"$old" show "$task" --full --json | jq -ejr '.result.text' | cmp - "$tmp/original/$file"

revision=$(jq -er .result.record.revision "$tmp/after/full")
"$current" edit "$task" --revision "$revision" --append Findings -m 'Read the old sample.' --verified now --tool sample=1 >/dev/null
reject 5 "$current" edit "$task" --revision "$revision" --title 'Stale change'
"$current" show upgrade --full --json | jq -e --arg id "$task" --arg revision "$revision" '
    .result | .record.id == $id and .record.revision != $revision and
    .checks[0].supplied.tools == ["sample=1"] and (.text | contains("Read the old sample."))' >/dev/null
sed '/^- UPDATED:/d' "$tmp/original/$file" >"$tmp/preserved"
sed '/^- UPDATED:/d; /^- VERIFIED:/d; /^## Findings/,$d' "$file" >"$tmp/prefix"
bytes=$(wc -c <"$tmp/preserved")
head -c "$((bytes))" "$tmp/prefix" | cmp - "$tmp/preserved"
cmp "$tmp/original/$records/$task/sample.bin" "$records/$task/sample.bin"
"$current" doctor
"$old" show "$task" --full --json | jq -ejr '.result.text' | cmp - "$file"
"$old" list --inbox --json >"$tmp/pending"
cmp "$tmp/before/inbox" "$tmp/pending"
echo "Records, links, search, attachments, settings, pending review and recovery passed."

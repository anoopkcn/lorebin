#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export LC_ALL=C XDG_DATA_HOME="$tmp/data"
mkdir -p "$tmp/repo/project/src"
cd "$tmp/repo/project"
"$bin" project --init >/dev/null
task=$("$bin" add "Limit the scan" --message 'Stop reading after 2,048 tag rows.')
note=$("$bin" add "Use the tag index" --type finding --source "$task" --message 'A common tag can have many rows. Check the cutoff before scanning.')
path='src/index with spaces.zig'
printf '%s\n' 'const schema_version = 12;' 'const min_hits = 128;' 'const max_tag_rows: usize = 2048;' >"$path"
printf '%s\n' 'return 0;' >src/constant.zig

lookup() {
    "$bin" --root "$1" recall --json --line "$2:$3"
}

check_fallback() {
    jq -e --arg state "$1" --arg note "$note" '
        .result.history.status == $state and .result.history.sources == [] and
        .result.matches[0].record.id == $note and .result.matches[0].passages[0].line == 8
    ' "$tmp/result" >/dev/null
}

lookup . "$path" 3 >"$tmp/result"
check_fallback unavailable
git init -q ..
git config user.name Tester
git config user.email test@example.org
git config commit.gpgsign false
git add .lorebin src
git commit -qm "$task: Add the tag cutoff"
first=$(git rev-parse HEAD)
lookup . "$path" 3 >"$tmp/original"
jq -e --arg commit "$first" --arg task "$task" --arg note "$note" '
    .result.history == {status:"found",commit:$commit,reference:$task,sources:[{id:$note,relation:"cites_task",line:6}]} and
    (.result.matches | map(.record.id) == [$note, $task]) and
    (.result.matches[0] | .git.relation == "cites_task" and .git.line == 6 and
        .identifier.name == "max_tag_rows" and .identifier.terms == ["tag", "rows"] and
        .passages[0].line == 8 and (.passages[0].text | contains("common tag") and contains("cutoff"))) and
    (.result.matches[1] | .git.relation == "subject" and .passages[0].line == 8 and .identifier != null)
' "$tmp/original" >/dev/null
"$bin" recall --line "$path:3" >"$tmp/text"
grep -Fq "$first" "$tmp/text"
grep -Fq "$note:6 cites task $task" "$tmp/text"
grep -Fq "max_tag_rows matched tag, rows" "$tmp/text"
grep -Fq 'A common tag can have many rows' "$tmp/text"
grep -Fq '2,048 tag rows' "$tmp/text"
lookup . src/constant.zig 1 | jq -e --arg task "$task" --arg note "$note" '
    .result.matches | map(.record.id) == [$task, $note] and all(.identifier == null and .git != null) and
    .[0].passages[0].line == 8 and .[1].passages[0].line == 8
' >/dev/null
budget=$(jq '.result.matches[0].passages[0] | (.text | utf8bytelength) + (.heading | utf8bytelength)' "$tmp/original")
"$bin" recall --line "$path:3" --json --max-bytes "$budget" | jq -e --arg note "$note" '
    .result | .omitted == 1 and (.matches | map(.record.id) == [$note])
' >/dev/null
(PATH=/nonexistent lookup . "$path" 3) >"$tmp/result"
check_fallback unavailable
(GIT_DIR="$tmp/unrelated" lookup . "$path" 3) | cmp - "$tmp/original"
cp "$path" untracked
lookup . untracked 3 >"$tmp/result"
check_fallback unavailable
dd if=/dev/zero bs=1048576 count=8 >>"$path" 2>/dev/null
lookup . "$path" 3 >"$tmp/result"
check_fallback unavailable
cp untracked "$path"

renamed='-new [index] file.zig'
git mv -- "$path" "$renamed"
git commit -qm "$task: Rename the index"
jq --arg path "$renamed" '.result.path = $path' "$tmp/original" >"$tmp/renamed"
lookup . "./$renamed" 3 | jq . | cmp - "$tmp/renamed"
git clone -q --no-local --depth=1 .. "$tmp/shallow"
lookup "$tmp/shallow/project" "$renamed" 3 >"$tmp/result"
check_fallback shallow
jq -e '.result.history | .commit == null and .reference == null' "$tmp/result" >/dev/null

printf '%s\n' 'const max_tag_rows: usize = 4096;' >>"$renamed"
lookup . "$renamed" 4 >"$tmp/result"
check_fallback uncommitted
jq -e '.result.history | .commit == null and .reference == null' "$tmp/result" >/dev/null
lookup . "$renamed" 3 | jq . | cmp - "$tmp/renamed"
git commit -qam 'zzzzzzzzzzzz: Change the cutoff'
lookup . "$renamed" 4 >"$tmp/result"
check_fallback unknown_task
jq -e --arg commit "$(git rev-parse HEAD)" '.result.history | .commit == $commit and .reference == "zzzzzzzzzzzz"' "$tmp/result" >/dev/null

printf '%s\n' 'const max_tag_rows: usize = 8192;' >>"$renamed"
git commit -qam "$(printf %.4s "$task"): Try another value" -m "$task: This ID is in the body"
lookup . "$renamed" 5 >"$tmp/result"
check_fallback no_reference
jq -e --arg commit "$(git rev-parse HEAD)" '.result.history | .commit == $commit and .reference == null' "$tmp/result" >/dev/null

extra=$("$bin" add "Earlier result" --type finding --message '$(touch from-record)')
"$bin" edit "$task" --add-source "$extra" >/dev/null
"$bin" add "Follow-up task" --source "$task" >/dev/null
printf '%s\n' 'const max_tag_rows: usize = 1;' >>"$renamed"
git commit -qam "$task: "'$(touch from-subject)'
lookup . "$renamed" 6 >"$tmp/result"
jq -e --arg task "$task" --arg extra "$extra" --arg note "$note" '
    .result | (.history | .reference == $task and
    (.sources | map(.id) == [$extra, $note]) and .sources[0].relation == "cited_by_task") and
    (.matches | map(.record.id) == [$note, $task, $extra] and .[2].identifier == null)
' "$tmp/result" >/dev/null
test ! -e from-subject
test ! -e from-record

printf '%s\n' 'const max_tag_rows: usize = 2;' >>"$renamed"
git commit -qam "$note: A note is not a task"
lookup . "$renamed" 7 >"$tmp/result"
check_fallback unknown_task
jq -e --arg note "$note" '.result.history.reference == $note' "$tmp/result" >/dev/null

latest=$("$bin" add "Revised result" --type finding --supersedes "$extra" --message 'Use the current result.')
other=$("$bin" add "Text match" --type finding --message 'Check max_tag_rows.')
"$bin" recall --json --limit 4 --line "$renamed:6" | jq -e \
    --arg task "$task" --arg extra "$extra" --arg note "$note" --arg latest "$latest" --arg other "$other" '
    .result.matches | map(.record.id) == [$note, $task, $latest, $other] and
    (.[2] | .git.id == $extra and .git.relation == "cited_by_task" and .passages[0].text == "Use the current result.") and
    (.[3] | .git == null and .identifier.name == "max_tag_rows")
' >/dev/null

cp "./$renamed" ../outside
ln -s ../outside link
ln -s .. parent
for bad in ../outside "$tmp/repo/outside" link parent/outside; do
    if lookup . "$bad" 3 >"$tmp/result" 2>"$tmp/err"; then exit 1; fi
    test ! -s "$tmp/result"
done

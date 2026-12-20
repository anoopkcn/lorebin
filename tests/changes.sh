#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export LC_ALL=C XDG_DATA_HOME="$tmp/data"
mkdir -p "$tmp/repo/project/src"
cd "$tmp/repo/project"
"$bin" project --init >/dev/null

reject() {
    expected=$1
    shift
    code=0
    "$bin" review --json "$@" >"$tmp/out" 2>"$tmp/err" || code=$?
    test "$code" -eq "$expected"
    test ! -s "$tmp/out"
}

reject 1 --diff
grep -q 'working tree' "$tmp/err"
reject 1 --staged
reject 1 --commit deadbeef
reject 2 --diff --staged
reject 2 --staged --file code --line 1
reject 2 --diff code:3
reject 2 --commit HEAD --staged
reject 2 --help-me
reject 2 --commit 'HEAD;touch injected'
reject 2 -- '--stat'

git init -q ..
git config user.name Tester
git config user.email test@example.org
git config commit.gpgsign false
git config core.autocrlf false
git config diff.external 'touch external'
git config diff.fake.textconv 'touch textconv'
printf '*.zig diff=fake\n' >.gitattributes
task=$("$bin" add "Limit work" --message 'Avoid repeated scans of large inputs.')
note=$("$bin" add "Check the queue" --type finding --source "$task" --message 'Call flushCache to release the queue and clearQueue to reset it.')
policy=$("$bin" add "Keep the guard" --type decision --message 'Always call checkQuota before writing.')
path='src/a file.zig'
printf 'flushCache();\nfirst\nsecond\nthird\nfourth\nfifth\nlast\n' >"$path"
echo 'checkQuota();' >../outside.zig
git add "$path" ../outside.zig .lorebin .gitattributes
"$bin" review --staged --json | jq -e --arg note "$note" --arg path "$path" '
    .result | .mode == "staged" and .history == null and (.files | length == 2) and
    (.matches | map(.record.id) == [$note]) and .matches[0].locations[0].path == $path
' >/dev/null
git commit -qm "$task: Queue writes" -m 'Use a single flush to reduce disk access.'
root=$(git rev-parse HEAD)
short=$(git rev-parse --short HEAD)
"$bin" review --commit "$short" --json >"$tmp/root"
"$bin" review --commit "$root" --json | cmp - "$tmp/root"
"$bin" review --commit HEAD --json | cmp - "$tmp/root"
jq -e --arg hash "$root" --arg task "$task" --arg note "$note" '
    .result | .mode == "commit" and .warnings == [] and all(.matches[]; .check == null and .passages[0].text != null) and
    .commit.hash == $hash and .commit.parent == null and
    .commit.body == "Use a single flush to reduce disk access." and
    .history.reference == $task and .history.status == "found" and
    (.matches | length == 2 and any(.record.id == $task and .git.relation == "subject") and
        any(.record.id == $note and .git.relation == "cites_task" and .identifier.name == "flushCache"))
' "$tmp/root" >/dev/null
"$bin" review --commit "$root" >"$tmp/text"
grep -Fq 'Use a single flush' "$tmp/text"
grep -Fq "$note" "$tmp/text"
reject 3 --commit 0000000000000000000000000000000000000000
reject 2 --commit HEAD~1
reject 2 --commit
reject 2 --commit HEAD --commit HEAD
reject 2 --diff --commit HEAD
"$bin" review --diff | grep -q 'No changes'
"$bin" review --staged --json | jq -e '.result | .files == [] and .matches == []' >/dev/null
printf 'start\nfirst\nsecond\nthird\nfourth\nfifth\nflushCache();\n' >"$path"
git add "$path"
printf 'start\nfirst\nsecond\ncheckQuota();\nfourth\nfifth\nflushCache();\n' >"$path"
cp ../.git/index "$tmp/index"
cp "$path" "$tmp/worktree"
"$bin" review --staged --json >"$tmp/staged"
"$bin" review --diff --json >"$tmp/diff"
"$bin" review --commit "$short" --json | cmp - "$tmp/root"
cmp ../.git/index "$tmp/index"
cmp "$path" "$tmp/worktree"
jq -e --arg path "$path" --arg note "$note" '
    .result | .mode == "staged" and (.files | length == 1) and .files[0].old_path == $path and
    (.files[0].hunks | map(.old.start) == [1,7] and map(.new.start) == [1,7]) and
    (.matches | map(.record.id) == [$note]) and
    (.matches[0].locations | map(.side) == ["old","new"] and map(.line) == [1,7])
' "$tmp/staged" >/dev/null
jq -e --arg policy "$policy" '
    .result | .mode == "diff" and .files[0].hunks == [{old:{start:4,count:1},new:{start:4,count:1}}] and
    (.matches | map(.record.id) == [$policy]) and .matches[0].locations[0].line == 4
' "$tmp/diff" >/dev/null
"$bin" review --staged --max-bytes 1 --json | jq -e '.result | .matches == [] and .omitted == 1' >/dev/null
"$bin" review --diff | grep -Fq "$path:4"
"$bin" review --staged | grep -Fq "$path:1"
git commit -qm 'Move the flush'
"$bin" review --commit HEAD --json | jq -e --arg note "$note" --arg root "$root" '
    .result | .commit.parent == $root and .history.status == "no_reference" and
    (.matches | map(.record.id) == [$note]) and .matches[0].git == null
' >/dev/null
renamed='src/-new [cache].zig'
git mv "$path" "$renamed"
git add "$renamed"
printf 'before\0after' >binary
git add binary
"$bin" review --staged --json | jq -e --arg a "$path" --arg b "$renamed" --arg policy "$policy" '
    .result | .skipped.files == 1 and (.files | any(.skipped == "binary") and
    any(.old_path == $a and .new_path == $b and .hunks[0].new.start == 4)) and
    .matches[0].record.id == $policy and .matches[0].locations[0].path == $b
' >/dev/null
git commit -qm 'Rename the cache'
git rm -q -- "$renamed"
"$bin" review --staged --limit 1 --json | jq -e --arg path "$renamed" '
    .result | .files[0].new_path == null and .files[0].old_path == $path and
    .files[0].hunks[0].new.count == 0 and (.matches | length == 1) and .omitted == 1 and
    .matches[0].locations[0].side == "old"
' >/dev/null
git commit -qm 'Remove the cache'
git commit -q --allow-empty -m "$task: Explain a change" -m 'Do not execute $(touch injected).'
"$bin" review --commit HEAD --json | jq -e --arg task "$task" '
    .result | .files == [] and .history.reference == $task and .matches[0].git.relation == "subject"
' >/dev/null
test ! -e injected
test ! -e external
test ! -e textconv

limit=$("$bin" add "Worker limit" --file src/Catalog.zig --message '## Findings

The worker queue has four slots.

## Resolution

Set max_tasks to the number of slots.')
"$bin" add "Batch IDs" --type finding --message 'Check IDs before accepting a batch.' >/dev/null
mkdir -p src
printf '%s\n' 'const min_cached = 256;' 'const max_tasks = 4;' >src/Catalog.zig
git add src/Catalog.zig
git commit -qm 'Set the worker limit'
cp src/Catalog.zig "$tmp/catalog"
sed '/^const max_tasks/d' "$tmp/catalog" >src/Catalog.zig
"$bin" review --diff --json | jq -e --arg limit "$limit" '
    .result.matches[0] | .record.id == $limit and .passages[0].line == 15 and
    .locations[0].side == "old" and .locations[0].line == 2 and
    (.findings.text | contains("four slots"))
' >/dev/null
sed 's/^const max_tasks/   const max_tasks/' "$tmp/catalog" >src/Catalog.zig
"$bin" review --diff --json | jq -e '.result | (.files | length == 1) and (.matches | length > 0 and all(.file == "src/Catalog.zig" and .identifier == null and .locations == []))' >/dev/null
printf 'onePart(); twoParts(); threeParts(); fourParts(); fiveParts(); sixParts(); checkQuota();\n' >>src/Catalog.zig
"$bin" review --diff --json | jq -e --arg policy "$policy" '
    .result | (.skipped.identifiers | not) and any(.matches[]; .record.id == $policy)
' >/dev/null
cp "$tmp/catalog" src/Catalog.zig
printf 'const IDs = batch(maxTasks);\n' >>src/Catalog.zig
"$bin" review --diff --limit 10 --max-bytes 20000 --json | jq -e --arg limit "$limit" '
    .result.matches | .[0].record.id == $limit and any(.identifier.name == "IDs")
' >/dev/null
awk 'BEGIN { for (i=0;i<2200;i++) print "const example_" i " = 1;" }' >src/Catalog.zig
"$bin" review --diff --json >"$tmp/large"
"$bin" review --diff --json | cmp - "$tmp/large"
jq -e '.result.skipped | .lines > 0 and .identifiers' "$tmp/large" >/dev/null
test ! -e ../external
test ! -e ../textconv

git clone -q --no-local --depth=1 .. "$tmp/shallow"
"$bin" --root "$tmp/shallow/project" review --commit HEAD --json | jq -e '
    .result | .skipped.patch == "shallow" and .commit.subject == "Set the worker limit" and .files == []
' >/dev/null

printf 'flushCache();\nfirst\nsecond\nthird\nclearQueue();\n' >src/Catalog.zig
git add src/Catalog.zig
git commit -qm 'Prepare two calls'
printf 'start\nfirst\nsecond\nthird\nend\n' >src/Catalog.zig
"$bin" review --diff --json | jq -e --arg note "$note" '
    .result | (.files[0].hunks | length == 2) and
    (.matches | map(select(.identifier != null) | .record.id) == [$note]) and
    (.matches[0].locations | map(.name) | sort == ["clearQueue","flushCache"])
' >/dev/null
git commit -qam 'Replace both calls'
git checkout -qb other
printf 'other\n' >src/Catalog.zig
git commit -qam 'Other branch'
git checkout -q -
printf 'base\n' >src/Catalog.zig
git commit -qam 'First parent'
parent=$(git rev-parse HEAD)
if git merge --no-edit other >"$tmp/merge" 2>&1; then exit 1; fi
for mode in --diff --staged; do
    "$bin" review "$mode" --json | jq -e '.result.skipped.patch == "unmerged"' >/dev/null
done
printf 'flushCache();\n' >src/Catalog.zig
git add src/Catalog.zig
git commit -qm 'Resolve both edits'
"$bin" review --commit HEAD --json | jq -e --arg parent "$parent" --arg note "$note" '
    .result | .commit.parent == $parent and .matches[0].record.id == $note and .matches[0].locations[0].side == "new"
' >/dev/null

ln -s Catalog.zig src/link
git add src/link
git commit -qm 'Add a symlink'
mv src/link "$tmp/link"
echo 'flushCache();' >src/link
echo 'checkQuota();' >src/next
git add src/link src/next
"$bin" review --staged --json | jq -e --arg policy "$policy" '
    .result | .files[0].skipped == "type_change" and .matches[0].record.id == $policy and
    .matches[0].locations[0].path == "src/next"
' >/dev/null

mkdir "$tmp/words"
cd "$tmp/words"
git init -q
"$bin" project --init >/dev/null
"$bin" add "Status" --message 'Reject unknown OPEN/CLOSED task statuses.' >/dev/null
"$bin" add "Workflow" --message 'Find open work and resume it without a separate task list.' >/dev/null
"$bin" add "Coverage" --message 'Run the test. Files must stay intact.' >/dev/null
writer=$("$bin" add "Output" --message 'Use writerStreaming for pipes.')
for names in open_tasks test_files 'open_tasks writerStreaming'; do
    : >probe
    git add probe
    echo "$names" >probe
    for mode in --diff --staged; do
        if [ "$mode" = --staged ]; then git add probe; fi
        "$bin" review "$mode" --json | jq -e --arg names "$names" --arg writer "$writer" '
            .result.matches | map(.record.id) == (if $names | contains("writerStreaming") then [$writer] else [] end)
        ' >/dev/null
    done
done

mkdir "$tmp/qualified"
cd "$tmp/qualified"
git init -q
git config user.name Tester
git config user.email test@example.org
git config commit.gpgsign false
"$bin" project --init >/dev/null
printf 'lookup_table("café +sales.rowid IN (next_batch)");\n' >query
git add query
git commit -qm 'Keep the query plan'
incidental=$("$bin" add 'Name the lookup' --type finding --file query --message 'Use lookup_table for the active database.')
plan=$("$bin" add 'Guard the join order' --type finding --file query --message 'Keep the plus on sales.rowid to avoid a scan.

Recheck rare and common inputs after changing the query.')
"$bin" add 'Other table' --type finding --message 'The unrelated string schema.sales.rowid is longer.' >/dev/null
printf 'lookup_table("café sales.rowid IN (next_batch)");\n' >query
for mode in --diff --staged --commit; do
    set -- "$mode"
    if [ "$mode" = --staged ]; then git add query; fi
    if [ "$mode" = --commit ]; then git commit -qm 'Drop the plus'; set -- "$mode" HEAD; fi
    "$bin" review "$@" --json | jq -e --arg plan "$plan" --arg other "$incidental" '
        .result.matches |
        map(.record.id) == [$plan,$other] and
        .[0].edited_identifier and (.[1].edited_identifier | not) and
        .[0].identifier.name == "sales.rowid" and
        (.[0].locations | map(.side) == ["old","new"] and all(.path == "query" and .line == 1)) and
        (.[0].passages | length == 2 and .[1].line == .[0].line + 2 and (.[1].text | startswith("Recheck rare")))
    ' >/dev/null
    "$bin" review "$@" --limit 1 --max-bytes 60 --json | jq -e --arg plan "$plan" '
        .result.matches[0] | .record.id == $plan and .omitted_context and (.passages | length == 1)
    ' >/dev/null
done

printf 'options = ["--use-cache", "--follow-links"];\n' >flags
git add flags
git commit -qm 'Keep both options'
cache=$("$bin" add 'Reuse' --type finding --file flags --message 'Pass --use-cache for repeated calls.')
links=$("$bin" add 'Follow' --type finding --file flags --message 'Use --follow-links to walk external trees.')
"$bin" add 'Different option' --type finding --message 'Use --follow-links-only for a narrower search.' >/dev/null
printf 'options = ["--use-cache"];\n' >flags
"$bin" review --diff --json | jq -e --arg links "$links" --arg cache "$cache" '
    .result.matches | map(.record.id) == [$links,$cache] and
    .[0].identifier.name == "--follow-links" and .[0].edited_identifier and
    (.[0].locations | length == 1 and .[0].side == "old") and (.[1].edited_identifier | not)
' >/dev/null

printf 'options = ["--use-cache", "--follow-links"];\n' >flags
awk 'BEGIN { for (i=0;i<80;i++) printf "rec.total --use-cache "; print "sales.rowid" }' >query
"$bin" review --diff --json | jq -e --arg plan "$plan" '
    .result | (.skipped.identifiers | not) and
    any(.matches[]; .record.id == $plan and .identifier.name == "sales.rowid" and
        (.locations | map(.side) == ["old","new"]))
' >/dev/null

repeat=$("$bin" add 'Use the right packet' --type finding --file query --message 'Use submitData for this request.')
echo 'doWork(submitData, +submitData)' >query
git add query
echo 'doWork(submitData, submitData)' >query
"$bin" review --diff --json | jq -e --arg id "$repeat" '
    .result.matches[0] | .record.id == $id and .identifier.name == "submitData" and
    .edited_identifier and (.locations | map(.side) == ["old","new"])
' >/dev/null

echo 'doWork(submitData, 1)' >query
echo 'doWork(+submitData, 1)' >other
git add query other
echo 'doWork(submitData, 2)' >query
echo 'doWork(submitData, 1)' >other
"$bin" review --diff --json | jq -e --arg id "$repeat" '
    .result.matches[0] | .record.id == $id and (.edited_identifier | not) and
    (.locations | map(.path) == ["other","other","query","query"])
' >/dev/null

awk 'BEGIN { for (i=0;i<70;i++) print "doWork(submitData, " i ")"; print "doWork(+submitData, last)" }' >query
git add other query
awk 'BEGIN { for (i=0;i<70;i++) print "doWork(submitData, " i+100 ")"; print "doWork(submitData, last)" }' >query
"$bin" review --diff --json | jq -e --arg id "$repeat" '
    .result.matches[0] | .record.id == $id and .edited_identifier and
    (.locations | length == 64) and .omitted_locations == 78 and
    (.locations[:2] | map(.line) == [71,71] and map(.side) == ["old","new"])
' >/dev/null

mkdir "$tmp/metadata"
cd "$tmp/metadata"
git init -q
git config core.autocrlf false
git config diff.autoRefreshIndex true
"$bin" project --init >/dev/null
tab=$(printf 'b\tquery')
for f in a "$tab" c d; do printf 'before\n' >"$f"; done
git add a "$tab" c d
cp .git/index "$tmp/index-before"
touch -t 200001020304 a c
"$bin" review --diff --json | jq -e '.result | .files == [] and .matches == []' >/dev/null
cmp .git/index "$tmp/index-before"
echo 'submitData()' >"$tab"
printf 'binary\0record' >d
"$bin" review --diff --json | jq -e --arg tab "$tab" '
    .result | (.files | map(.new_path) == [$tab,"d"]) and
    .files[0].hunks[0].new.count == 1 and .files[1].skipped == "binary"
' >/dev/null
cmp .git/index "$tmp/index-before"
mv c renamed
git add -N renamed
cp .git/index "$tmp/index-before"
"$bin" review --diff --json | jq -e '
    .result | (.files | length == 3) and any(.files[]; .old_path == "c" and .new_path == "renamed")
' >/dev/null
cmp .git/index "$tmp/index-before"

#!/bin/sh
set -eu
. "$(dirname "$0")/fixture.sh"
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'chmod -R u+rwx "$tmp" 2>/dev/null || true; rm -rf "$tmp"' EXIT
cd "$tmp"
export XDG_DATA_HOME="$tmp/data"

expect_error() {
    expected=$1
    shift
    code=0
    "$bin" "$@" >out 2>err || code=$?
    test "$code" = "$expected"
    test ! -s out
}

expect_problems() {
    code=0
    "$bin" doctor "$@" >issues || code=$?
    test "$code" = 2
}

git_init() {
    git init -q "$@"
    git config user.name Tester
    git config user.email test@example.org
    git config commit.gpgsign false
}

(
    mkdir invalid-id
    cd invalid-id
    export XDG_DATA_HOME="$tmp/invalid-id/data"
    "$bin" project --init >/dev/null
    record=.lorebin/records/not-an-id
    mkdir -p "$record"
    echo "An invalid record path" >"$record/RECORD.md"
    expect_error 2 sync
    grep -Fq "$record" err
    expect_error 2 doctor
    mv "$record/RECORD.md" "$record/attachment.md"
    "$bin" sync >/dev/null
)

menu=$(env -u NO_COLOR TERM=xterm-256color CLICOLOR_FORCE=1 "$bin" --help)
test "$("$bin" --help --json | jq -r .result)" = "$menu"
test "$("$bin" help)" = "$menu"
expect_error 3
grep -Fq 'No Lorebin project found' err
"$bin" --root missing --help --all >reference
"$bin" --help --all --json | jq -j .result | cmp - reference
printf '%s\n' "$menu" | grep -Fq 'lorebin --help --all'
printf '%s\n' "$menu" | grep -Fq 'lorebin --version'
printf '%s\n' "$menu" | grep -Eq '^  add +Create a task'
grep -Fq '  add TITLE' reference
"$bin" add --help >help
"$bin" --root missing add --help | cmp - help
grep -Fq 'default type is task' help
printf '%s\n' "$menu" | grep -Eq '^  edit +Update a memory'
grep -Fq '  edit ID' reference
printf '%s\n' "$menu" | grep -Eq '^  list +Show open tasks and incoming suggestions'
printf '%s\n' "$menu" | grep -Fq "With no command, Lorebin runs 'tree'."
grep -Fq "With no command, Lorebin runs 'tree'." reference
printf '%s\n' "$menu" | grep -Eq '^  doctor +Check project memory'
grep -Fq '  project [--init]' reference
grep -Fq '  doctor' reference
"$bin" edit --help >help
"$bin" --root missing edit --help | cmp - help
grep -Fq 'VISUAL or EDITOR' help
grep -Fq '  recall --similar ' reference
grep -Fq '  show ID --evidence ' reference
grep -Fq '  tree [ID]' reference
test "$(grep -Fc -- '--trace' reference)" = 0
"$bin" tree --help >tree-help
grep -Fq 'One step crosses one link' tree-help
"$bin" tree --brief -h | cmp - tree-help
"$bin" show --help >show-help
test "$(grep -Ec -- '--trace|--follow|--depth|--leads|--relation|--context|--limit|--tool|--dependency' show-help)" = 0
expect_error 2 show --trace --help
grep -Fq 'lorebin tree ID' err
"$bin" doctor --help | grep -Fq '  lorebin doctor --since HEAD'
grep -Fq '  skill ' reference
grep -Fq '  edit SOURCE --link TARGET' reference
grep -Fq -- '--unlink TARGET[@HASH]' reference
grep -Fq -- '--link TARGET' reference
test "$(grep -Ec -- '--add-assumes|--remove-dependency|--infer-link|--explain|--impact' reference)" = 0
grep -Fq '  verification: [--verified ' reference
"$bin" --root missing list --help --json | jq -e '.result | contains("--reverse")' >/dev/null
expect_error 2 search cache
grep -Fq "lorebin context QUERY" err
expect_error 2 search --help
grep -Fq "lorebin context QUERY" err
test "$(grep -Ec '^  search ' reference)" = 0
grep -Fq -- '--broad' reference
grep -Fq -- '--titles' reference
expect_error 2 unknown
expect_error 2 unknown --help
expect_error 2 --help --all --all
"$bin" --help >long
"$bin" -h | cmp - long
"$bin" --help --all >long
"$bin" -h --all | cmp - long
"$bin" --version >long
"$bin" -v | cmp - long
"$bin" project --init -h >help
"$bin" project --help | cmp - help
test ! -e .lorebin
expect_error 2 -x
for command in add list show tree edit remove context recall accept dismiss review timeline claim finish reopen resolve project policy serve sync doctor query skill completion; do
    "$bin" "$command" --help >help
    "$bin" --root missing "$command" --help --json | jq -j .result | cmp - help
    grep -q "lorebin $command" help
done
for view in brief full history references; do
    "$bin" show "--$view" --help >help
    "$bin" --root missing show "--$view" --help | cmp - help
    "$bin" show "--$view" --help --json | jq -j .result | cmp - help
    test "$(grep -Ec -- '--global|--connected|--worktrees' help)" = 0
done
"$bin" show --evidence --help >help
grep -q -- '--tool' help
test "$(grep -Ec -- '--since|--limit' help)" = 0
"$bin" --root missing doctor --help >help
"$bin" doctor --help | cmp - help
"$bin" recall --similar --help >similar-help
"$bin" --root missing recall --similar --help --json | jq -j .result | cmp - similar-help
grep -q -- '--since' help
grep -q -- '--limit' help
test ! -e missing
test ! -e .lorebin

"$bin" edit --help | grep -q '^  -a, --append SECTION'
"$bin" list --help | grep -q '^  -r, --reverse '
test "$("$bin" ls --help)" = "$("$bin" list --help)"
test "$("$bin" help ls)" = "$("$bin" help list)"
mkdir -p short
(
    cd short
    "$bin" project --init >/dev/null
    first=$("$bin" add "Cache note" -t note -f src/cache.zig -m "Cache body")
    "$bin" add "Cache fact" --type fact --file src/cache.zig --message "Cache fact body" >/dev/null
    "$bin" edit "$first" -a Findings -m "Short text"
    "$bin" show "$first" --format markdown >record
    grep -q '^- TYPE: note$' record
    grep -q '^Cache body$' record
    grep -q '^## Findings$' record
    grep -q '^Short text$' record
    "$bin" list --records --reverse --limit 1 --type note --file src/cache.zig --json >long
    "$bin" list --records -r -n 1 -t note -f src/cache.zig --json | cmp - long
    jq -e --arg id "$first" '.result | length == 1 and .[0].id == $id' long >/dev/null
    "$bin" recall --brief --limit 1 cache --json >long
    "$bin" recall -b -n 1 cache --json | cmp - long
    "$bin" show "$first" --brief >long
    "$bin" show "$first" -b | cmp - long
    literal=$("$bin" add -t note -- -m)
    "$bin" show "$literal" --json | jq -e '.result.record.title == "-m"' >/dev/null
    expect_error 2 add "Missing text" -m -t note
    expect_error 2 list -v
    expect_error 2 list -a
)

mkdir -p location/src
(
    cd location
    "$bin" project --init >/dev/null
    printf '%s\r\n' 'flushCache();' 'const solar_azimuth = 42;' >src/cache.zig
    cp src/cache.zig 'src/cache:v2.zig'
    note=$("$bin" add "Flush on exit" --type fact --file src/cache.zig --message "Call flushCache on exit.")
    "$bin" recall --line 'src\cache.zig:1' --json >first
    "$bin" recall --line src/cache.zig:1 --json | cmp - first
    "$bin" recall --line ./src/cache.zig:1 --json | cmp - first
    jq -e --arg note "$note" '
        .version == 4 and (.result | .path == "src/cache.zig" and .line == 1 and
        .history.status == "unavailable" and .omitted == 0 and (.matches | length == 1) and
        (.matches[0] | .record.id == $note and .identifier.name == "flushCache" and
        .identifier.terms == ["flushCache"] and .git == null and .passages[0].text == "Call flushCache on exit."))
    ' first >/dev/null
    "$bin" recall --line 'src/cache:v2.zig:1' --json >colon
    "$bin" recall --line './src/cache:v2.zig:1' --json | cmp - colon
    jq -e '.result.path == "src/cache:v2.zig" and .result.line == 1' colon >/dev/null
    "$bin" recall --line src/cache.zig:2 --json | jq -e '
        .result | .matches == [] and .omitted == 0 and .history.status == "unavailable"
    ' >/dev/null
    "$bin" recall --line src/cache.zig:2 >empty
    grep -Fq 'Git history is unavailable' empty
    grep -Fq 'No matching evidence' empty
    "$bin" recall --line src/cache.zig:1 --max-bytes 1 | grep -Fq 'No matching passage fits'
    "$bin" recall --line src/cache.zig:1 --max-bytes 0 --json | jq -e '.result | .matches == [] and .omitted == 1' >/dev/null
    "$bin" add "Another reference" --type fact --message "Do not forget flushCache." >/dev/null
    "$bin" recall --line src/cache.zig:1 --limit 1 --json | jq -e --arg note "$note" '
        .result | .omitted == 1 and (.matches | map(.record.id) == [$note])
    ' >/dev/null
    for location in src/cache.zig src/cache.zig: src/cache.zig:0 src/cache.zig:-1 src/cache.zig:1_0 src/cache.zig:3 src:1 :1; do
        expect_error 2 recall --json --line "$location"
        grep -Fq 'Invalid source location' err
    done
    expect_error 2 recall --line 'C:\src\cache.zig:1'
    expect_error 2 recall --line '\\server\src\cache.zig:1'
    expect_error 2 recall --line src/cache.zig:1 --line 1
    expect_error 2 recall --line src/cache.zig:1 src/cache.zig:1
    expect_error 2 recall --line src/cache.zig:1 --max-bytes -1
    expect_error 2 recall --line src/cache.zig:1 --limit 0
    expect_error 3 recall --line missing:1
)

mkdir brief
(
    cd brief
    export XDG_DATA_HOME="$tmp/brief-data"
    "$bin" project --init >/dev/null
    expect_error 2 recall --broad --titles
    expect_error 2 recall --broad --titles cache --max-bytes 10
    grep -q -- 'Use --limit' err
    expect_error 2 recall --broad --titles cache --limit 0
    expect_error 2 recall --broad --titles cache --full
    grep -q -- '--brief, --titles or --full' err
    expect_error 2 recall --brief --titles cache
    expect_error 2 recall --broad --similar cache
    expect_error 2 recall --broad --subject cache
    expect_error 2 recall --type note --status open cache
    test -z "$("$bin" recall --broad --titles cache)"
    first=$("$bin" add "Fix cache corruption" --file src/cache --tag io)
    test "$("$bin" recall --broad --titles --file src/cache)" = "$first [task] Fix cache corruption"
    "$bin" finish "$("$bin" claim "$first")" >/dev/null
    for name in alpha beta gamma delta epsilon; do
        "$bin" add "Cache $name" >/dev/null
    done
    "$bin" recall --broad --titles --local cache >titles
    test "$(wc -l <titles)" -eq 5
    "$bin" recall --broad --local cache >preview
    grep -Eq '^[0-9]+ more passages?\. Use --limit or --full to show more\.$' preview
    test "$(grep -Ec '^[^ ]+ \[(open|closed) task\] ' preview)" -eq 5
    test "$(grep -Ec '^  Updated       [0-9]+ [A-Z][a-z]+ [0-9]{4}$' preview)" -eq 5
    if grep -Eq 'Matched|Path|RECORD\.md' preview; then exit 1; fi
    "$bin" recall --broad --local cache --json >ranked
    jq -e '.result.matches | length == 6 and all(keys == ["passages","reasons","record"])' ranked >/dev/null
    jq -r '.result.matches[:5][].record.id' ranked >expected
    awk '/^[^ ]+ \[(open|closed) task\] / {print $1}' preview | cmp - expected
    test "$("$bin" recall --broad --local cache --limit 6 | grep -Ec '^[^ ]+ \[(open|closed) task\] ')" -eq 6
    "$bin" recall --broad --local cache --full >details
    test "$(grep -c '^  Matched  ' details)" -eq 6
    test "$(grep -c '^  Updated  ' details)" -eq 6
    "$bin" recall --broad --local cache --full --limit 2 >details
    test "$(grep -c '^  Matched  ' details)" -eq 2
    grep -Fxq '4 more passages.' details
    "$bin" recall --broad --titles --local cache --limit 6 --json | jq -er '
        .result.matches | select(length == 6 and all(.project == null and (keys == ["id","project","title"]))) | .[:5][] | "\(.id) [task] \(.title)"' | cmp - titles
    "$bin" recall --broad --titles --local cache --tag io --status closed --limit 1 --json |
        jq -e --arg id "$first" '.result.matches | map(.id) == [$id]' >/dev/null
    "$bin" recall cache --type task --status closed --tag io --limit 1 --json |
        jq -e --arg id "$first" '.result.matches | length == 1 and .[0].record.id == $id and .[0].check.id == $id' >/dev/null
    "$bin" recall cache --titles --status open --limit 2 --json |
        jq -e --arg id "$first" '.result.matches | length == 2 and all(.id != $id and .title and (has("passages") | not))' >/dev/null
    test "$("$bin" recall --titles --file src/cache --tag io)" = "$first [task] Fix cache corruption"
    "$bin" recall cache --tag io --status open --json | jq -e '.result | .empty_store == false and .matches == []' >/dev/null
    "$bin" edit "$first" --append Findings --message 'Cache markers changed.' >/dev/null
    "$bin" edit "$first" --append Resolution --message 'Rebuild the cache.' >/dev/null
    "$bin" recall cache --broad --brief --tag io --json |
        jq -e '.result.matches[0] | (.passages | length) == 1 and .record.title == "Fix cache corruption"' >/dev/null
    "$bin" recall cache --full --tag io --json | jq -e '.result.matches[0].passages | length == 2' >/dev/null
    expect_error 2 show "$first" --brief --full
    blocker=$("$bin" add "Collect versions")
    task=$("$bin" add "Compare backup directories" --requires "$blocker")
    body=$(awk 'BEGIN { for (i=0;i<500;i++) printf "abc " }')
    "$bin" edit "$task" --append Objective --message "Goal $body" >/dev/null
    "$bin" edit "$task" --append Findings --message "${body}Last finding." >/dev/null
    "$bin" edit "$task" --append Verification --message "${body}Last check." >/dev/null
    "$bin" edit "$task" --append 'Next step' --message 'Retry on Linux.' >/dev/null
    "$bin" show "$task" --brief --json | jq -e --arg blocker "$blocker" '
        .result | (.objective | startswith("Goal ") and endswith("...") and length < 250)
        and (.progress | startswith("...") and endswith("Last finding.") and length < 490)
        and (.verification | endswith("Last check.") and length < 330)
        and .next_step == "Retry on Linux." and .unresolved == [$blocker]' >/dev/null
    "$bin" show "$task" --brief >summary
    grep -A1 -Fx 'Blocked by' summary | grep -Fxq "  $blocker"
    grep -A1 -Fx 'Next step' summary | grep -Fxq '  Retry on Linux.'
    "$bin" show "$task" --json | jq -e '.result.progress | length > 2000' >/dev/null
    printf '%s [task] Collect versions\nOpen\n' "$blocker" >expected
    "$bin" show "$blocker" --brief | cmp - expected
)

mkdir browse
(
    cd browse
    export XDG_DATA_HOME="$tmp/browse/data"
    "$bin" project --init >/dev/null
    printf 'Inbox empty\n\nRecords empty\n' >expected
    "$bin" list | cmp - expected
    "$bin" | grep -Fxq 'No matching tasks.'
    test "$("$bin" list --tag missing)" = "No matching tasks, suggestions or records."
    test "$("$bin" list --all)" = "No matching items in this project."
    test -z "$("$bin" list --mine)"
    test "$("$bin" list --needs-me)" = "Nothing needs your attention."
    test -z "$("$bin" list --quiet)"
    expect_error 2 list --limit 0
    expect_error 2 list --type draft
    expect_error 2 list --ready --mine
    expect_error 2 list extra
    first=$("$bin" add "First task")
    second=$("$bin" add "Waiting task" --requires "$first")
    suggestion=$("$bin" add --type fact "Suggested change" --inbox)
    draft=$("$bin" add --type fact "Private change" --draft --slug private-change)
    old=$("$bin" add --type fact "Original finding")
    new=$("$bin" add --type fact "Revised finding" --supersedes "$old")
    decision=$("$bin" add "Selected method" --type rule)
    "$bin" list >summary
    "$bin" ls | cmp - summary
    printf '%s [task] Waiting task\n└── %s [task] First task\n' "$second" "$first" >hierarchy
    "$bin" tree | cmp - hierarchy
    "$bin" | cmp - hierarchy
    "$bin" --root . --read-only | cmp - hierarchy
    test "$("$bin" --json)" = "$("$bin" tree --json)"
    test "$("$bin" --quiet)" = "$("$bin" tree --quiet)"
    {
        echo 'Inbox 2 tasks · 0 notes · 1 fact · 0 rules'
        sed -n '2,4p' summary
        printf '\nRecords 0 tasks · 0 notes · 1 fact · 1 rule\n'
        printf '%s   [rule] Selected method\n%s   [fact] Revised finding\n' "$decision" "$new"
    } | cmp - summary
    "$bin" list --limit 1 | sed '/^[^ ]* *\[/d' >limited
    printf '%s\n' 'Inbox 2 tasks · 0 notes · 1 fact · 0 rules' '' '2 more.' '' 'Records 0 tasks · 0 notes · 1 fact · 1 rule' '' '1 more. Use --limit to show more.' | cmp - limited
    grep -Fxq "$first   [task] First task" summary
    grep -Fxq "$second   [task] Waiting task" summary
    grep -Fxq "$suggestion [fact] Suggested change" summary
    "$bin" list --json | jq -e '
        .result | .records == [] and .drafts == [] and
        (.tasks | map(.status) | sort) == ["blocked","ready"] and .suggestions[0].direction == "received"
    ' >/dev/null
    test "$("$bin" list --needs-me)" = "$suggestion [fact] Suggested change"
    test "$("$bin" list --blocked)" = "$second [task] Waiting task"
    test "$("$bin" list --drafts)" = "$draft [fact] Private change · private-change"
    printf '%s\n' "$suggestion" "$second" "$first" >expected
    "$bin" list --inbox | awk '{print $1}' | cmp - expected
    "$bin" list --inbox --quiet | cmp - expected
    "$bin" list --inbox --json | jq -r '.result[].id' | cmp - expected
    test "$("$bin" list --inbox --status pending --quiet)" = "$suggestion"
    test "$("$bin" list --inbox --reverse --limit 1 --quiet)" = "$first"
    test "$("$bin" list --inbox --type task --limit 1 --quiet)" = "$second"
    claim=$("$bin" claim "$first")
    test "$("$bin" list --mine)" = "$first [task] First task"
    "$bin" list --mine --json | jq -e --arg claim "$claim" '.claims | any(.id == $claim)' >/dev/null
    "$bin" claim "$claim" --release >/dev/null
    test "$("$bin" list --drafts --quiet)" = "$draft"
    test "$("$bin" list --blocked --quiet)" = "$second"
    test "$("$bin" list --needs-me --quiet)" = "$suggestion"
    prefix=$(printf '%.6s' "$draft")
    "$bin" show "$prefix" --json | jq -e '.result.title == "Private change"' >/dev/null
    "$bin" edit "$decision" --slug "$prefix" >/dev/null
    expect_error 4 show "$prefix"
    expect_error 4 edit "$prefix"
    "$bin" edit "$draft" --title "Updated private change" >/dev/null
    "$bin" list --records | grep -F "$decision" | grep -Fq "Selected method · $prefix"
    "$bin" list --records --json | jq -e --arg slug "$prefix" '.result | any(.slug == $slug)' >/dev/null
    longer=$("$bin" list --all --json | jq -er '.result.drafts[0].short_id')
    test "$longer" = "$(printf '%.7s' "$draft")"
    "$bin" show "$longer" --json | jq -e '.result.title == "Updated private change"' >/dev/null
    "$bin" show "$(printf '%.6s' "$suggestion")" | grep -q 'Suggested change'
    "$bin" list --all >combined
    test "$(wc -l <combined)" -eq 7
    grep -Fxq "$draft [fact] Updated private change · private-change" combined
    awk 'NR <= 3 {print $1}' combined >expected
    "$bin" list --all --limit 3 | awk '{print $1}' | cmp - expected
    test "$("$bin" list --all --limit 1 --quiet | wc -l)" -eq 4
    "$bin" list --all --limit 1 --json | jq -e '
        .result | .counts == {tasks:2, suggestions:1, drafts:1, records:3} and
        all(.tasks, .suggestions, .drafts, .records; length == 1) and
        .suggestions[0].timestamp != null and .drafts[0].timestamp != null
    ' >/dev/null
    test "$("$bin" list --records --type rule --quiet)" = "$decision"
    test "$("$bin" list --type fact --quiet)" = "$suggestion"
    test "$("$bin" list --records --type fact --quiet)" = "$new"
    "$bin" dismiss "$suggestion" >/dev/null
    test "$("$bin" list --status dismissed)" = "$suggestion [fact] Suggested change"
    test -z "$("$bin" list --status dismissed --type task)"
    expect_error 2 list --status dismissed --status open
    expect_error 2 list --status dismissed --all
    expect_error 2 list --status dismissed --ready
    expect_error 2 list --status dismissed --needs-me
    expect_error 2 list --status dismissed --records
    "$bin" list --inbox --json | jq -e --arg first "$first" --arg second "$second" '
        .result | map(.id) == [$second,$first] and map(.status) == ["blocked","ready"]' >/dev/null
    "$bin" list --json | jq -e '.result | .suggestions == [] and all(.records[]; .type != "task")' >/dev/null
    "$bin" list --all --type fact --json | jq -e --arg old "$old" '
        .result | .suggestions == [] and any(.records[]; .id == $old and .status == "superseded")
    ' >/dev/null
    "$bin" add "Another draft" --draft >/dev/null
    test "$("$bin" list --drafts --limit 1)" = "$draft [fact] Updated private change · private-change"
    test "$("$bin" list --drafts --limit 1 --quiet)" = "$draft"
    expect_error 2 list --drafts --limit 0
)

mkdir activity
(
    cd activity
    export XDG_DATA_HOME="$tmp/activity-data"
    "$bin" project --init >/dev/null
    expect_error 2 list --outbox --updated
    for i in 1 2 3; do
        dir=.lorebin/records/00000000000$i
        mkdir -p "$dir"
        printf '# Check %s\n\n- TYPE: task\n- STATUS: OPEN\n- CREATED: 2000-01-0%sT00:00:00.000Z\n- FILES: main.zig\n' "$i" "$i" | write_fixture "$dir/RECORD.md"
    done
    old=000000000001
    file=.lorebin/records/$old/RECORD.md
    "$bin" show "$old" >summary
    cat <<'END' | cmp - summary
000000000001 [task] Check 1
Open
Created 1 Jan 2000

Files
  main.zig
END
    printf '%s\n' '- UPDATED: 2000-01-03T00:00:00.000Z' >>.lorebin/records/000000000002/RECORD.md
    "$bin" sync >/dev/null
    "$bin" list --type task --updated --json | jq -e '
        .result | map(.title) == ["Check 3","Check 2","Check 1"] and all(.[0,2]; .updated == .created)' >/dev/null
    cp "$file" before
    "$bin" edit "$old" --add-file main.zig >/dev/null
    cmp before "$file"
    "$bin" edit "$old" --append Findings --message "Reproduced." >/dev/null
    updated=$("$bin" show "$old" --json | jq -er '.result.record | select(.updated > .created) | .updated')
    grep -Fxq -- "- UPDATED: $updated" "$file"
    "$bin" show "$old" | grep -Eq "^Created 1 Jan 2000, updated [0-9]+ [A-Z][a-z]+ $(printf '%s' "$updated" | cut -c1-4)$"
    "$bin" query "SELECT updated FROM records WHERE id = '$old'" | grep -Fxq "$updated"
    "$bin" recall --broad Reproduced --json | jq -e --arg time "$updated" '.result.matches[0].record.updated == $time' >/dev/null
    cp "$file" before
    expect_error 2 reopen "$old"
    cmp before "$file"
    check_activity() {
        "$bin" list --limit 1 --json | jq -e '.result.tasks[0] | (.short_id // .id) == "000000000003"' >/dev/null
        "$bin" list --updated --limit 1 --json | jq -e '.result.tasks[0].title == "Check 1"' >/dev/null
        "$bin" list --limit 1 --json | jq -e '.result.tasks[0].title == "Check 3"' >/dev/null
        "$bin" list --type task --json | jq -e '.result | map(.title) == ["Check 3","Check 2","Check 1"]' >/dev/null
        "$bin" list --type task --updated --ready --file main.zig --limit 2 --json | jq -e '.result | map(.title) == ["Check 1","Check 3"]' >/dev/null
        "$bin" list --type task --updated --reverse --limit 2 --json | jq -e '.result | map(.title) == ["Check 2","Check 3"]' >/dev/null
        test "$("$bin" list --type task --updated --limit 1)" = "$old [task] Check 1"
        "$bin" list --type task --updated --limit 1 --json | jq -e --arg time "$updated" '.result[0].updated == $time' >/dev/null
    }
    check_activity
    test -z "$("$bin" recall --broad --titles updated)"
    "$bin" recall --broad 'updated reproduced' --json | jq -e --arg id "$old" '
        .result.matches | map(.record.id) == [$id] and .[0].reasons == ["term reproduced (Findings)"]' >/dev/null
    "$bin" finish "$("$bin" claim "$old")" --message 'Updated the fixture.' >/dev/null
    "$bin" list --type task --updated --limit 1 --json | jq -e '.result[0].title == "Check 3"' >/dev/null
    "$bin" list --records --all --updated --limit 1 --json | jq -e --arg id "$old" '.result[0].id == $id' >/dev/null
    "$bin" list --inbox --updated --json | jq -e '.result | map(.title) == ["Check 3","Check 2"]' >/dev/null
    "$bin" list --updated --json | jq -e '.result | .counts.tasks == 2 and .records == []' >/dev/null
    "$bin" list --all --updated --limit 1 --json | jq -e --arg id "$old" '.result.records[0] | .id == $id and .status == "closed"' >/dev/null
    "$bin" recall --broad updated --json | jq -e --arg id "$old" '
        .result.matches | map(.record.id) == [$id] and (.[0].passages | any(.text == "Updated the fixture."))' >/dev/null
    "$bin" reopen "$old" >/dev/null
    updated=$("$bin" show "$old" --json | jq -er '.result.record.updated')
    mv "$XDG_DATA_HOME/lorebin/index.sqlite" saved-cache
    mkdir "$XDG_DATA_HOME/lorebin/index.sqlite"
    check_activity
)

mkdir commands
(
    cd commands
    export XDG_DATA_HOME="$tmp/command-data"
    "$bin" project --init >/dev/null
    parent=$("$bin" add "Check cache" --slug verify-cache --file src/cache --tag check --tag other --message "Initial text")
    child=$("$bin" add "Repair cache" --slug repair --requires verify-cache --source verify-cache)
    echo "$parent" | grep -Eq '^[0-9a-hjkmnp-tv-z]{12}$'
    short=$(printf '%.6s' "$parent")
    created=$("$bin" show "$short" --json | jq -er --arg id "$parent" '.result.record | select(.id == $id) | .created')
    echo "$created" | grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}Z$'
    file=".lorebin/records/$parent/RECORD.md"
    grep -Fxq -- "- CREATED: $created" "$file"
    grep -Fxq -- "- UPDATED: $created" "$file"
    "$bin" query "SELECT created FROM records WHERE slug = 'verify-cache'" | grep -Fxq "$created"
    child_file=".lorebin/records/$child/RECORD.md"
    grep -Fxq -- "- SOURCE: $parent" "$child_file"
    grep -Fxq -- "- REQUIRES: $parent" "$child_file"
    "$bin" show verify-cache --references --json | jq -e --arg id "$child" '.result | any(.id == $id)' >/dev/null
    expect_error 4 add "Duplicate" --slug verify-cache
    expect_error 4 edit repair --title "Partial failure" --slug verify-cache
    expect_error 2 add "Bad slug" --slug Bad_slug
    expect_error 2 edit repair --slug "$parent"
    expect_error 2 add --inbox "Queued slug" --slug queued
    expect_error 2 add "Multiple inputs" --stdin --message "Body" </dev/null
    expect_error 2 edit repair --append Findings --replace Progress --message "No"
    expect_error 2 edit repair --slug renamed --remove-slug
    expect_error 2 list --records --limit 0
    grep -Fxq '# Repair cache' "$child_file"
    "$bin" edit verify-cache --title "Inspect cache" --slug inspect-cache --add-tag tested --remove-tag other \
        --add-file src/b --remove-file src/cache --append "Next step" --message "Try again." >/dev/null
    expect_error 3 show verify-cache
    "$bin" show inspect-cache --json | jq -e '
        .result | .next_step == "Try again." and .record.title == "Inspect cache" and .files == ["src/b"] and .tags == ["check","tested"]' >/dev/null
    "$bin" list --type task --file src/b --tag tested --reverse --limit 1 --json | jq -e '.result | map(.slug) == ["inspect-cache"]' >/dev/null
    "$bin" edit inspect-cache --replace "Next step" --message "Retest." >/dev/null
    rev=$("$bin" show inspect-cache --json | jq -er '.result | select(.next_step == "Retest.") | .record.revision')
    "$bin" finish "$("$bin" claim inspect-cache)" --message "Passed." --verified 2026-12-14 --revision "$rev" >/dev/null
    "$bin" show inspect-cache --json | jq -e '
        .result | .progress == "Passed." and .verified == "2026-12-14" and .next_step == null and .record.status == "CLOSED"' >/dev/null
    "$bin" list --ready --json | jq -e --arg id "$child" '.result | any(.id == $id)' >/dev/null
    "$bin" recall --broad cache --tag tested --type task --status closed --limit 1 --json | jq -e --arg id "$parent" '
        .result.matches | map(.record.id) == [$id]' >/dev/null
    "$bin" recall --broad cache --status open --limit 1 --json | jq -e --arg id "$child" '.result.matches | map(.record.id) == [$id]' >/dev/null
    "$bin" reopen inspect-cache >/dev/null
    "$bin" edit inspect-cache --remove-slug >/dev/null
    "$bin" edit repair --unlink "$parent" --relation source >/dev/null
    "$bin" edit repair --unlink "$parent" --relation requires >/dev/null
    "$bin" show repair --json | jq -e '.result.links == []' >/dev/null
    "$bin" edit repair --source "$parent" >/dev/null
    "$bin" edit repair --link "$parent" >/dev/null
    "$bin" edit repair --source "$parent" >/dev/null
    test "$(grep -c 'SOURCE' "$child_file")" = 1
    printf '%s\n' '- SLUG: repair' >>".lorebin/records/$("$bin" add "Copied")/RECORD.md"
    expect_problems
    grep -q 'duplicate slug repair' issues
    "$bin" sync >/dev/null
    expect_error 4 show repair
    "$bin" edit "$child" --slug restored >/dev/null
    "$bin" doctor

    expect_error 2 edit "$child" --slug c-0123456789ab
    expect_error 2 edit "$child" --slug a-0123456789ab
    legacy=$("$bin" add "Existing name" --slug older-name)
    legacy_file=".lorebin/records/$legacy/RECORD.md"
    sed 's/^- SLUG: older-name$/- SLUG: c-0123456789ab/' "$legacy_file" >changed
    cat changed >"$legacy_file"
    "$bin" sync >/dev/null
    test "$legacy" = "$("$bin" show c-0123456789ab --quiet)"
    "$bin" edit c-0123456789ab --slug clear-name >/dev/null
    test "$legacy" = "$("$bin" show clear-name --quiet)"

    unset VISUAL
    printf '%s\n' 'printf "\n## Findings\n\nEditor text.\n" >>"$1"' >editor.sh
    export EDITOR="sh editor.sh"
    note=$("$bin" add "Editor test" --type fact --edit)
    "$bin" show "$note" --json | jq -e '.result | .summary == "Editor text." and .record.slug == null' >/dev/null
    "$bin" edit "$parent" >/dev/null
    grep -q 'Editor text' "$file"
    grep -Fxq -- "- CREATED: $created" "$file"
    expect_error 2 edit
    expect_error 2 edit "$parent" --title "One" --title "Two"
    expect_error 2 edit "$parent" "$child"
    expect_error 2 edit "$(cat .lorebin/id)"
    expect_error 3 edit absent
    printf '%s\n' 'printf "\n## Attempts\n\nInteractive edit.\n" >>"$1"' >editor.sh
    "$bin" edit "$short" --json | jq -e --arg id "$parent" '.result.id == $id' >/dev/null
    grep -Fxq 'Interactive edit.' "$file"
    test "$child" = "$("$bin" edit restored --quiet)"
    grep -Fxq 'Interactive edit.' "$child_file"
    cp "$file" before
    printf '%s\n' 'sed "s/^-[ ]CREATED:.*/- CREATED: 2000-01-01T00:00:00.000Z/" "$1" >changed && cat changed >"$1"' >editor.sh
    expect_error 2 edit "$parent"
    grep -q 'CREATED must match the create action' err
    cmp before "$file"
    printf '%s\n' 'echo invalid >"$1"' >editor.sh
    expect_error 2 edit "$parent"
    cmp before "$file"
    printf '%s\n' 'exit 1' >editor.sh
    expect_error 1 edit "$parent"
    cmp before "$file"
    printf '%s\n' 'printf "\nAnother writer.\n" >>"$RECORD"' >editor.sh
    export RECORD="$file"
    expect_error 5 edit "$parent"
    grep -q 'Another writer' "$file"

    pending=$("$bin" add --inbox "Possible regression" --type fact --message "Check first." --tag check --file src/a)
    "$bin" show "$pending" --brief --json | jq -e '.result | .state == "suggested" and .title == "Possible regression" and .body == null' >/dev/null
    "$bin" show "$parent" --history --json | jq -e --arg id "$parent" '.result[0].id == $id' >/dev/null
    expect_error 2 review "$pending"
    "$bin" list --inbox --tag check --file src/a --type fact --limit 1 --json | jq -e --arg id "$pending" '.result | map(.id) == [$id]' >/dev/null
    echo "$pending" | grep -Eq '^s-[0-9a-hjkmnp-tv-z]{12}$'
    expect_error 2 edit "$child" --slug "$pending"
    pending_short=$(printf '%.6s' "$pending")
    "$bin" edit "$child" --slug "$pending_short" >/dev/null
    expect_error 4 show "$pending_short"
    expect_error 4 edit "$pending_short"
    expect_error 4 edit "$pending_short" --slug ambiguous
    "$bin" edit "$(cat .lorebin/id)/$pending_short" --slug restored >/dev/null
    expect_error 4 edit "$pending" --slug restored
    expect_error 2 edit "$pending" --slug Bad_slug
    expect_error 2 edit "$pending" --title "One" --title "Two"
    "$bin" edit "$pending_short" --slug shared-inbox-suggestion --add-tag review --json | jq -e --arg id "$pending" '.result.id == $id' >/dev/null
    expect_error 4 add "Taken" --slug shared-inbox-suggestion
    expect_error 2 edit shared-inbox-suggestion --remove-slug --replace Findings --message "Overwrite"
    "$bin" edit shared-inbox-suggestion --remove-tag check --add-tag review >/dev/null
    "$bin" review shared-inbox-suggestion --section Findings --message "Reproduced." >/dev/null
    "$bin" show shared-inbox-suggestion --full --json | jq -e '
        .result | .status == "pending" and .body == "Check first."
        and .local_tags == ["review"] and (.properties | contains("TAGS: check"))
        and .evidence[0].text == "Reproduced."' >/dev/null
    "$bin" list --inbox --tag review --json | jq -e '.result | map(.slug) == ["shared-inbox-suggestion"]' >/dev/null
    "$bin" edit "$pending" --remove-tag review --remove-slug >/dev/null
    expect_error 3 show shared-inbox-suggestion
    "$bin" dismiss "$pending_short" --message "No longer relevant" >/dev/null
    expect_error 4 review "$pending" --section Findings --message "Too late"
    "$bin" show "$pending_short" --history --json | jq -e '
        .result.history | map(.event) == ["submitted","review","dismissed"]
        and .[0].text == "Check first." and .[1].section == "Findings" and .[1].text == "Reproduced."
        and .[2].reason == "No longer relevant" and all(.branch == null and .commit == null)' >/dev/null
    "$bin" show "$pending_short" --json | jq -e '
        .result | .status == "dismissed" and .reason == "No longer relevant" and .body == null and .local_tags == []' >/dev/null
    mkdir peer
    "$bin" --root peer project --init >/dev/null
    peer=$(cat peer/.lorebin/id)
    remote=$("$bin" --root peer add "Remote decision" --slug storage --type rule --message "Use Markdown.")
    private=$("$bin" --root peer add --inbox "Private")
    "$bin" --root peer recall --similar "Remote" --type rule --json | jq -e --arg id "$remote" '.result | map(.id) == [$id]' >/dev/null
    "$bin" show "$peer/storage" --json | jq -e --arg id "$remote" '.result | .record.id == $id and .summary == "Use Markdown."' >/dev/null
    "$bin" show "$peer/$remote" --full | grep -Fxq 'Use Markdown.'
    (cd .. && "$bin" show "$peer/storage" --full | grep -Fxq 'Use Markdown.')
    "$bin" edit restored --source "$peer/storage" >/dev/null
    contribution=$("$bin" add "Citation" --origin "$peer/storage")
    grep -Fxq -- "- ORIGIN: $peer/$remote" ".lorebin/records/$contribution/RECORD.md"
    grep -Fxq -- "- SOURCE: $peer/$remote" "$child_file"
    expect_error 3 show "$private"
    expect_error 3 review "$private" --message "Wrong project"
    expect_error 2 show "$peer/$private" --history
    expect_error 3 edit "$private" --slug private
    expect_error 3 show "$peer/$private"
    expect_error 3 add --inbox Bad --source "$peer/$private"
    expect_error 2 edit "$peer/storage" --title "Other"
    expect_error 2 edit "$peer/storage"
    "$bin" project --connect "$peer" >/dev/null
    expect_error 2 add --to "$peer" Bad --source "$peer/$remote" --message "Check storage."
    sent=$("$bin" add --to "$peer" "Check remote" --source restored --message "Check storage.")
    "$bin" edit "$sent" --slug sent-check --add-tag sent >/dev/null
    "$bin" review "$sent" --reply --section Evidence --message "Version 2" >/dev/null
    "$bin" --root peer edit "$sent" --slug received --add-tag triage >/dev/null
    "$bin" --root peer review "$sent" --section Findings --message "Private" >/dev/null
    "$bin" show sent-check --full --json | jq -e '
        .result | .body == "Check storage." and .local_tags == ["sent"] and [.evidence[].text] == ["Version 2"]' >/dev/null
    "$bin" --root peer show received --full --json | jq -e '
        .result | .local_tags == ["triage"] and [.evidence[].text] == ["Version 2", "Private"]' >/dev/null
    expect_error 2 --root peer accept received --into storage --preview
    target=$("$bin" --root peer add "Storage checks" --type fact)
    "$bin" --root peer accept received --into "$target" --preview --json | jq -e --arg id "$target" --arg source "$(cat .lorebin/id)/$child" '
        .result | .record.id == $id and (.text | contains("Check storage.") and contains("Version 2")
        and contains($source) and (contains("Private") | not))' >/dev/null
    expect_error 3 --root peer show sent-check
    "$bin" dismiss sent-check --withdraw --message "Resolved" >/dev/null
    "$bin" --root peer show "$sent" --json | jq -e '.result | .status == "withdrawn" and .reason == "Resolved"' >/dev/null
    "$bin" show sent-check --history --json | jq -e --arg sender "$(cat .lorebin/id)" '
        .result.history | map(.event) == ["submitted","follow_up","withdrawn"]
        and .[2].reason == "Resolved" and all(.project == $sender)' >/dev/null
    extra=$("$bin" add --to "$peer" "Check remote again" --source restored --message "Second report.")
    rev=$("$bin" --root peer accept "$extra" --into "$target" --preview --json | jq -er .result.revision)
    "$bin" review "$extra" --reply --message "Check replication." >/dev/null
    expect_error 5 --root peer accept "$extra" --into "$target" --revision "$rev"
    rev=$("$bin" --root peer accept "$extra" --into "$target" --preview --json | jq -er .result.revision)
    test "$("$bin" --root peer accept "$extra" --into "$target" --revision "$rev")" = "$target"
    "$bin" show "$extra" --history --json | jq -e --arg id "$target" '
        .result.history | map(.event) == ["submitted","follow_up","accepted"]
        and .[-1].record_id == $id and .[-1].revision == null' >/dev/null
)

version=$("$bin" --version --json | jq -er .result)
test "$("$bin" --version)" = "lorebin $version"
echo existing >appended.txt
"$bin" --version >>appended.txt
printf 'existing\nlorebin %s\n' "$version" | cmp - appended.txt
{ sleep 0.2; "$bin" --version 2>pipe.err || true; } | true
test ! -s pipe.err
rm appended.txt pipe.err

mkdir -p verification/project/src
(
    cd verification/project
    "$bin" project --init >/dev/null
    id=$("$bin" add "Check file history" --file 'src/a b' --file src/b --file './src/a b')
    record=.lorebin/records/$id/RECORD.md
    echo one >'src/a b'
    echo two >src/b
    TZ=UTC0 touch -t 202403010000.00 'src/a b'
    TZ=UTC0 touch -t 202402292359.59 src/b
    "$bin" show "$id" --json | jq -e '.result | has("changed_files") | not' >/dev/null
    cp "$record" original
    echo '- VERIFIED: 2024-02-30' >>"$record"
    "$bin" show "$id" --json | jq -e '.result | .verified == "2024-02-30" and (has("changed_files") | not)' >/dev/null
    cp original "$record"
    echo '- VERIFIED: 2024-02-29' >>"$record"
    echo unsafe >../outside
    ln -s ../outside link
    ln -s .. parent
    printf '%s\n' "- FILES: ../outside, $tmp/verification/outside, link, parent/outside, missing, src" >>"$record"
    PATH=/nonexistent "$bin" show "$id" --json >approximate
    jq -e '.result.changed_files == [{path:"src/a b",source:"mtime",approximate:true,commits:null,latest:"2024-03-01"}]' approximate >/dev/null
    PATH=/nonexistent "$bin" show "$id" --evidence --json | jq -e '
        .result | .at == null and (.changed | length == 1 and .[0].name == "src/a b" and .[0].approximate)
        and (.unknown | any(.name == "link") and any(.name == "../outside"))
    ' >/dev/null
    (cd src && "$bin" show "$id") | grep -A1 -Fx 'Changed since the last check' | grep -Fxq '  src/a b (modified 1 Mar 2024, approximate)'
    git_init ..
    git add src
    GIT_COMMITTER_DATE=2024-03-01T00:59:59+0100 git commit -qm "Set up both files"
    "$bin" show "$id" --json | jq -e '.result | has("changed_files") | not' >/dev/null
    echo change >>'src/a b'
    GIT_COMMITTER_DATE=2024-03-01T00:00:00Z git commit -qam "Change the first file at midnight"
    echo again >>'src/a b'
    GIT_COMMITTER_DATE=2024-03-02T03:00:00Z git commit -qam "Change the same file again"
    "$bin" show "$id" --json | jq -e '.result.changed_files == [{path:"src/a b",source:"git",approximate:false,commits:2,latest:"2024-03-02"}]' >/dev/null
    "$bin" show "$id" | grep -A1 -Fx 'Changed since the last check' | grep -Fxq '  src/a b (2 commits, latest 2 Mar 2024)'
    "$bin" show "$id" --brief | grep -A1 -Fx 'Changed since the last check' | grep -Fxq '  src/a b (2 commits, latest 2 Mar 2024)'
    "$bin" show "$id" --evidence --json | jq -e '.result.changed | length == 1 and .[0].approximate' >/dev/null
    TZ=UTC0 touch -t 202403010000.00 'src/a b'
    PATH=/nonexistent "$bin" show "$id" --json | cmp - approximate
)

mkdir -p captures/checkout/project/src
(
    cd captures/checkout/project
    export UNRELATED_SECRET=lorebin-private-value-93218
    "$bin" project --init >/dev/null
    plain=$("$bin" add "Date only" --verified 2024-02-29 --message 'Original observation.')
    "$bin" show "$plain" --json | jq -e '.result.verified == "2024-02-29"' >/dev/null
    "$bin" edit "$plain" --title "Still date only" --verified 2025-03-01 >/dev/null
    "$bin" show "$plain" --full --json | jq -e '
        .result | (.checks == []) and (.text | contains("- VERIFIED: 2025-03-01") and contains("Original observation."))
    ' >/dev/null
    absent=$("$bin" add "No repository" --type fact --verified now --input src/example --message '## Verification conditions (2026-12-10T09:00:00.000Z)

- The failing case required a cold cache.')
    PATH=/nonexistent "$bin" edit "$absent" --verified now --tool 'builder=$(touch injected)' >/dev/null
    "$bin" show "$absent" --json | jq -e '.result.summary == "- The failing case required a cold cache."' >/dev/null
    "$bin" show "$absent" --brief | grep -Fxq -- '- The failing case required a cold cache.'
    "$bin" show "$absent" --full --json | jq -e '
        .result.checks | length == 2 and all(.observed.commit == null and .observed.local_edits == null and
        (.observed.platform | length > 0)) and .[1].supplied.tools == ["builder=$(touch injected)"]
    ' >/dev/null
    PATH=/nonexistent "$bin" show "$absent" --evidence --json | jq -e '
        .result | .commit == null and .changed == [] and (.unknown | any(.name == "builder") and any(.kind == "revision"))
    ' >/dev/null
    echo sample >src/example
    "$bin" edit "$absent" --verified now --input src/example >/dev/null
    TZ=UTC0 touch -t 203712310000.00 src/example
    PATH=/nonexistent "$bin" show "$absent" --evidence --json | jq -e '.result | .changed == [] and (.unchanged | any(.name == "src/example"))' >/dev/null
    printf 'sample\r\n' >src/example
    PATH=/nonexistent "$bin" show "$absent" --evidence --json | jq -e '.result.changed == []' >/dev/null
    echo other >src/example
    PATH=/nonexistent "$bin" show "$absent" --evidence --json | jq -e '.result.changed | length == 1 and (.[0].approximate | not)' >/dev/null
    PATH=/nonexistent "$bin" recall 'No repository' --json | jq -e '.result.matches[0].check.status == "changed"' >/dev/null
    echo sample >src/example
    sed 's/,"files":{[^}]*}//' ".lorebin/records/$absent/RECORD.md" >../../unhashed
    cp ../../unhashed ".lorebin/records/$absent/RECORD.md"
    TZ=UTC0 touch -t 203712310000.00 src/example
    "$bin" show "$absent" --evidence --json | jq -e '.result.changed | length == 1 and .[0].approximate' >/dev/null
    mv src/example ../../example
    git_init ..
    echo one >'src/a b'
    git add src
    git commit -qm 'Add a verification input'
    head=$(git rev-parse HEAD)
    "$bin" sync >/dev/null
    id=$("$bin" add "Two checks" --verified now --tool zig=0.17.1 --tool tar=1.0 --dependency sqlite=3.55 --input './src/a b' --message 'Original text.')
    file=.lorebin/records/$id/RECORD.md
    "$bin" show "$id" --full --json >../../first
    echo two >>'src/a b'
    git add src
    cp ../.git/index ../../before
    "$bin" edit "$id" --verified now --dependency sqlite=3.56 --input 'src/a b' --input build.zig --append Verification --message 'Retested the upgrade.' >/dev/null
    cmp ../.git/index ../../before
    "$bin" edit "$id" --add-tag tested >/dev/null
    "$bin" show "$id" --full --json >../../second
    jq -e --arg head "$head" --slurpfile first ../../first '
        .result | (.text | contains("Original text.") and contains("Retested the upgrade.")) and
        (.checks | length == 2 and all(.observed.commit == $head) and .[0] == $first[0].result.checks[0] and
        .[0].observed.local_edits == false and .[0].supplied == {tools:["zig=0.17.1","tar=1.0"],dependencies:["sqlite=3.55"],inputs:["src/a b"]} and
        .[1].observed.local_edits == true and .[1].supplied == {tools:[],dependencies:["sqlite=3.56"],inputs:["src/a b","build.zig"]})
    ' ../../second >/dev/null
    "$bin" show "$id" --json | jq -e --slurpfile full ../../second '
        .result | .verified == $full[0].result.checks[1].at[:10] and .verification == "Retested the upgrade."
    ' >/dev/null
    printf '\n## Extra\n\nUnstructured text.\n' >>"$file"
    "$bin" sync "$id" >/dev/null
    query="SELECT id, verified, markdown FROM records JOIN content USING(doc) ORDER BY id"
    "$bin" query "$query" --json >../../indexed
    jq -e --arg id "$id" --arg plain "$plain" --rawfile md "$file" '
        .result.rows | any(.[0] == $id and .[2] == $md) and any(.[0] == $plain and .[1] == "2025-03-01")
    ' ../../indexed >/dev/null
    mv "$XDG_DATA_HOME/lorebin/index.sqlite" ../../old-index
    "$bin" sync >/dev/null
    "$bin" query "$query" --json | cmp - ../../indexed
    "$bin" show "$id" --full --json | jq -e --slurpfile prev ../../second '.result.checks == $prev[0].result.checks' >/dev/null
    expect_error 2 add "Date" --verified 2026-02-29
    expect_error 2 add "Unclosed" --verified now --message '~~~'
    grep -q 'the new record' err
    expect_error 2 edit "$plain" --verified 2025-03-01 --input src/example
    expect_error 2 edit "$plain" --verified now --input ../outside
    expect_error 2 edit "$plain" --verified now --tool zig
    expect_error 2 edit "$plain" --verified now --dependency 'sqlite='
    expect_error 2 edit "$plain" --verified now --input 'name<!--'
    test ! -e injected
    if grep -aFq "$UNRELATED_SECRET" .lorebin/records/*/RECORD.md "$XDG_DATA_HOME/lorebin/index.sqlite" ../../old-index ../../indexed ../../first ../../second; then
        exit 1
    fi
)

mkdir -p evidence/repo/project/src
(
    cd evidence/repo/project
    "$bin" project --init >/dev/null
    git_init ..
    echo 'flushCache();' >'src/a b'
    echo 'parseDates();' >src/b
    git add src
    git commit -qm 'Set the baseline'
    base=$(git rev-parse HEAD)
    a=$("$bin" add "Cache" --slug cache --type fact --file src/b --verified now --input 'src/a b' --dependency sqlite=3.55 --tool zig=0.17.1 --message 'Call flushCache to clear pending entries.')
    b=$("$bin" add "Dates" --file src/b --verified now --dependency tzdata=1 --message 'Use parseDates for local times.')
    cp ".lorebin/records/$a/RECORD.md" ../../original
    "$bin" doctor --json | jq -e '.result.counts.review == 0' >/dev/null
    "$bin" doctor | grep -Eq '^[0-9]+ memories checked\.'
    if "$bin" doctor | grep -q 'needs\{0,1\} review'; then exit 1; fi
    "$bin" show cache --evidence --json | jq -e --arg base "$base" '
        .result | .commit == $base and .local_edits == false and .changed == [] and
        (.unchanged | any(.name == "src/a b")) and (.unknown | map(.name) | sort == ["sqlite","zig"])
    ' >/dev/null
    "$bin" show "$a" --evidence --dependency sqlite=3.56 --tool zig=0.17.1 --json | jq -e --arg id "$a" '
        .result | .id == $id and (.path | contains($id)) and .at[:10] == .verified and
        (.changed | length == 1 and .[0].kind == "dependency" and .[0].recorded == "3.55" and .[0].current == "3.56") and
        (.unchanged | any(.name == "zig")) and .unknown == []
    ' >/dev/null
    "$bin" doctor --dependency sqlite=3.56 --json | jq -e --arg a "$a" '.result.findings | map(select(.kind=="stale") | .check) | map(.id) == [$a]' >/dev/null
    "$bin" doctor --dependency sqlite=3.56 --since HEAD --json | jq -e '.result.counts.review == 0' >/dev/null
    "$bin" doctor --dependency sqlite=3.56 --dependency tzdata=2 --limit 1 --json | jq -e '.result.findings | map(select(.kind=="stale") | .check) | length == 1' >/dev/null
    "$bin" doctor --dependency sqlite=3.56 >../../upgrade
    grep -Fxq "$a [fact] Cache" ../../upgrade
    grep -Fxq '  Changed       sqlite 3.55 -> 3.56' ../../upgrade
    ! grep -Fq "$b" ../../upgrade
    echo unrelated >other
    git add other
    git commit -qm 'Unrelated change'
    "$bin" doctor --json | jq -e '.result.counts.review == 0' >/dev/null
    echo 'releaseCache();' >'src/a b'
    "$bin" show "$a" --evidence | grep -F '  Changed  ' | grep -Fq 'src/a b'
    "$bin" review --diff --dependency tzdata=2 --json | jq -e --arg a "$a" '
        .result | (.matches | map(.record.id) == [$a]) and (.warnings | length == 1 and .[0].id == $a and (.[0].reason | contains("src/a b")))
    ' >/dev/null
    "$bin" review --diff >../../report
    grep -Fxq "$a [fact] Cache" ../../report
    grep -F '  Changed  ' ../../report | grep -Fq 'src/a b'
    "$bin" review --diff --dependency sqlite=3.56 --json | jq -e --arg a "$a" '
        .result.warnings | length == 1 and .[0].id == $a and (.[0].reason | contains("+1 more"))
    ' >/dev/null
    git add src
    cp ../.git/index ../../index
    echo 'flushCache();' >'src/a b'
    "$bin" doctor --since HEAD --json | jq -e --arg a "$a" '.result.findings | map(select(.kind=="stale") | .check) | map(.id) == [$a]' >/dev/null
    "$bin" review --staged --json | jq -e --arg a "$a" '.result.warnings | map(.id) == [$a]' >/dev/null
    "$bin" review --staged --max-bytes 1 --json | jq -e '.result.warnings == []' >/dev/null
    cmp ../.git/index ../../index
    echo 'releaseCache();' >'src/a b'
    git commit -qm 'Change one verified input'
    "$bin" doctor --since "$base" --json | jq -e --arg a "$a" '.result.findings | map(select(.kind=="stale") | .check) | map(.id) == [$a]' >/dev/null
    "$bin" doctor --since HEAD --json | jq -e '.result.counts.review == 0' >/dev/null
    "$bin" show "$a" --evidence --json | jq -e '.result.changed | map(.name) == ["src/a b"]' >/dev/null
    "$bin" show "$b" --evidence --json | jq -e '.result.unchanged | any(.name == "src/b")' >/dev/null
    cmp ".lorebin/records/$a/RECORD.md" ../../original
    mv src/b ../../removed
    "$bin" show "$b" --evidence | grep -F 'src/b' | grep -q 'removed'
    "$bin" show "$b" --brief --json | jq -e '.result.changed_files | map(.path) == ["src/b"]' >/dev/null
    dirty=$("$bin" add "Dirty baseline" --verified now --input src/b)
    "$bin" show "$dirty" --evidence --json | jq -e '.result | .changed == [] and (.unknown | any(.name == "src/b"))' >/dev/null
    mv ../../removed src/b
    "$bin" show "$dirty" --evidence --json | jq -e '.result.changed | length == 1 and .[0].reason == "added since check"' >/dev/null
    TZ=UTC0 touch -t 202412120000.00 src/b
    cp ../.git/index ../../before
    "$bin" show "$b" --evidence --json | jq -e '.result.changed == []' >/dev/null
    cmp ../.git/index ../../before
    "$bin" edit "$a" --verified now --dependency sqlite=3.56 --input 'src/a b' >/dev/null
    "$bin" show "$a" --evidence --dependency sqlite=3.56 --json | jq -e '.result | .local_edits == false and .changed == [] and .unknown == []' >/dev/null
    "$bin" doctor --dependency sqlite=3.56 --since "$base" --json | jq -e '.result.counts.review == 0' >/dev/null
    echo 'flushCache();' >other
    git add other
    echo 'flushCache();' >'src/a b'
    "$bin" review --staged --json | jq -e --arg a "$a" '
        .result | (.matches | map(.record.id) == [$a]) and .warnings == []
    ' >/dev/null
    "$bin" review --dependency sqlite=3.57 --staged --json | jq -e --arg a "$a" '
        .result.warnings == [{id:$a,reason:"sqlite 3.56 -> 3.57"}]
    ' >/dev/null
    "$bin" review --dependency sqlite=3.57 --staged | grep -Fxq '  Changed       sqlite 3.56 -> 3.57'
    expect_error 2 review --commit HEAD --dependency sqlite=3.57
    echo 'parseLocalDates();' >src/b
    "$bin" edit "$b" --verified now >/dev/null
    "$bin" show "$b" --evidence --json | jq -e '.result | .local_edits and (.unchanged | any(.name == "src/b"))' >/dev/null
    git add src/b
    git commit -qm 'Commit the checked edit'
    "$bin" show "$b" --evidence --json | jq -e '.result.changed == []' >/dev/null
    echo 'parseUtcDates();' >src/b
    "$bin" doctor --json | jq -e --arg b "$b" '.result.findings | map(select(.kind=="stale") | .check) | any(.id == $b)' >/dev/null
    "$bin" show "$b" --brief --json | jq -e '.result.changed_files | length == 1 and .[0].source == "content"' >/dev/null
    git checkout -q -- src/b
    "$bin" edit "$b" --verified 2020-01-01 >/dev/null
    "$bin" show "$b" --evidence --json | jq -e '.result | .at == null and .changed[0].approximate' >/dev/null
    file=".lorebin/records/$a/RECORD.md"
    sed 's/Observed commit: .*/Observed commit: 0000000000000000000000000000000000000000/' "$file" >../../missing
    cp ../../missing "$file"
    "$bin" show "$a" --evidence --json | jq -e '.result.unknown | all(.name != "src/a b")' >/dev/null
    sed 's/,"files":{[^}]*}//' ../../missing >../../unhashed
    mv ../../unhashed ../../missing
    cp ../../missing "$file"
    "$bin" show "$a" --evidence --json | jq -e '
        .result | .changed == [] and (.unknown | any(.name == "src/a b" and (.reason | contains("unavailable"))))
    ' >/dev/null
    expect_error 3 doctor --since nonexistent
    expect_error 2 doctor --dependency sqlite=
    expect_error 2 show "$a" --evidence --tool zig=1 --tool zig=2
    expect_error 2 show "$a" --evidence --since HEAD
)

mkdir batched
(
    cd batched
    "$bin" project --init >/dev/null
    git_init
    echo one >shared
    git add shared
    git commit -qm 'Shared input'
    initial=$("$bin" add "Shared input" --verified now --input shared --type fact)
    i=1
    while test "$i" -lt 100; do
        dir=.lorebin/records/$(printf '%012d' "$i")
        mkdir "$dir"
        cp ".lorebin/records/$initial/RECORD.md" "$dir/RECORD.md"
        i=$((i + 1))
    done
    "$bin" sync >/dev/null
    "$bin" add "Replacement" --type fact --supersedes "$initial" >/dev/null
    echo two >shared
    GIT_TRACE2_EVENT="$tmp/hash-calls" "$bin" doctor --json >../hashed-report
    "$bin" doctor --limit 11 >../limited
    grep -Fxq 'Review' ../limited
    if grep -Fxq 'Improve' ../limited; then exit 1; fi
    jq -se '[.[] | select(.event == "start")] | length == 1 and .[0].argv[1] == "rev-parse"' ../hash-calls >/dev/null
    for record in .lorebin/records/*/RECORD.md; do
        sed 's/,"files":{[^}]*}//' "$record" >../unhashed
        cp ../unhashed "$record"
    done
    "$bin" sync >/dev/null
    GIT_TRACE2_EVENT="$tmp/calls" "$bin" doctor --json >../batched-report
    cmp ../hashed-report ../batched-report
    jq -e --arg initial "$initial" '.result.findings | map(select(.kind=="stale") | .check) | length == 99 and all(.id != $initial and .changed[0].name == "shared")' ../batched-report >/dev/null
    jq -se '[.[] | select(.event == "start")] | length > 1 and length <= 5' ../calls >/dev/null
    GIT_TRACE2_EVENT="$tmp/search-calls" "$bin" recall --broad shared --titles --limit 1 >/dev/null
    test ! -s ../search-calls
    work=$("$bin" add "Finish with a check" --file shared)
    claim=$("$bin" claim "$work" --json | jq -r '.result.claim.id')
    "$bin" finish "$claim" --verified now --message 'Checked.' >/dev/null
    "$bin" show "$work" --full --json | jq -e '
        .result | (.checks[0].observed.files | length == 1 and .[0].path == "shared") and
        (.timeline.actions[-1].data.files.shared | test("^[0-9a-f]{16}$")) and (.text | contains("Observed file") | not)
    ' >/dev/null
    draft=$("$bin" add "Checked draft" --type fact --file shared --file absent --verified now --draft)
    submitted=$("$bin" add "$draft")
    "$bin" show "$submitted" --full --json | jq -e '
        .result | (.checks[0].observed.files | map({(.path): .hash}) | add | has("absent") and .absent == null and (.shared | length == 16)) and
        (.timeline.actions[0].data.files | has("absent")) and (.text | contains("Observed file") | not)
    ' >/dev/null
    "$bin" timeline "$submitted" --plan verify --due 2099-01-01 --data '{"files":["shared"]}' >/dev/null
    echo three >shared
    "$bin" recall 'Checked draft' --json | jq -e '.result.matches[0].check.status == "changed"' >/dev/null
)

mkdir projects
(
    cd projects
    export XDG_DATA_HOME="$tmp/registry"
    git init -q upstream
    "$bin" --root upstream project --init >/dev/null
    project=$(cat upstream/.lorebin/id)
    echo "$project" | grep -Eq '^p-[0-9a-hjkmnp-tv-z]{16}$'
    task=$("$bin" --root upstream add "Shared task")
    registry=$(realpath "$XDG_DATA_HOME/lorebin")
    for blocked in "$XDG_DATA_HOME" "$registry/lorebin.sqlite"; do
        chmod 000 "$blocked"
        if test ! -r "$blocked"; then
            expect_error 1 --root upstream list --type task
            expect_error 1 project --list
            grep -Eq 'AccessDenied|Access denied|PermissionDenied' err
        fi
        chmod u+rwX "$blocked"
    done
    if command -v sandbox-exec >/dev/null && sandbox-exec -p '(version 1)(allow default)' /usr/bin/true 2>/dev/null; then
        restricted() {
            sandbox-exec -D "REGISTRY=$registry" \
                -p '(version 1)(allow default)(deny file-read* file-write* (subpath (param "REGISTRY")))' \
                "$bin" --root upstream "$@"
        }
        code=0
        restricted list --type task >out 2>err || code=$?
        test "$code" = 1
        code=0
        restricted list --inbox >out 2>err || code=$?
        test "$code" = 1
        test ! -s out
        test "$(cat err)" = 'lorebin: PermissionDenied'
    fi
    git -C upstream add .lorebin
    git -C upstream -c user.name=Tester -c user.email=test@example.org -c commit.gpgsign=false commit -qm "Share project"
    git clone -q upstream clone
    git -C upstream worktree add -q -b topic ../topic
    mkdir -p legacy/.lorebin locked
    chmod 000 locked
    ln -s upstream alias
    "$bin" project --discover . --json 2>/dev/null | jq -e --arg id "$project" '
        .result | length == 3 and all(.id == $id)' >/dev/null
    chmod 755 locked
    rmdir locked
    "$bin" project --discover . | grep -Fq "$project [project] $(realpath topic)"
    test ! -e legacy/.lorebin/id
    test -z "$(git -C clone status --porcelain)"
    expect_error 4 show "$project"
    grep -q '/topic$' err
    "$bin" project --prefer clone >/dev/null
    (cd topic && "$bin" show "$project" --json) | jq -e '.result.path | endswith("/topic")' >/dev/null
    mv clone moved
    git clone -q upstream clone
    "$bin" --root clone finish "$("$bin" --root clone claim "$task")" >/dev/null
    expect_error 3 show "$project"
    grep -q 'Preferred checkout unavailable' err
    "$bin" --root moved show "$task" >/dev/null
    "$bin" show "$project" --json | jq -e '.result.path | endswith("/moved")' >/dev/null
    "$bin" project --forget clone >/dev/null
    "$bin" --root upstream list --type task | grep -q "$task"
    "$bin" --root moved project --fork --json | jq -e --arg id "$project" '
        .result.id != $id and .result.forked_from == $id' >/dev/null
    "$bin" --root moved show "$task" >/dev/null
    "$bin" project --list --json | jq -e --arg id "$project" '
        .result | any(.id == $id and .preferred and (.available | not))
        and any(.id != $id and .available and (.preferred | not))' >/dev/null
    "$bin" project --list | grep -Fq "$project [unavailable preferred project] $(realpath moved)"
    mv moved offline
    "$bin" project --forget "$tmp/projects/moved" >/dev/null
    mkdir -p vanished/sub
    "$bin" --root vanished/sub project --init >/dev/null
    rm -rf vanished
    "$bin" project --forget "$tmp/projects/vanished/sub" >/dev/null
    "$bin" project --forget topic >/dev/null
    test -f topic/.lorebin/id
    "$bin" show "$project" --json | jq -e '.result.path | endswith("/upstream")' >/dev/null
)

mkdir project-slugs
(
    cd project-slugs
    export XDG_DATA_HOME="$tmp/slug-registry"
    mkdir -p app 'Develop/Date_Lib' 'Other Tools/date.lib' copies/Date-Lib
    "$bin" --root app project --init >/dev/null
    "$bin" --root Develop/Date_Lib project --init >/dev/null
    library=$(cat Develop/Date_Lib/.lorebin/id)
    record=$("$bin" --root Develop/Date_Lib add "Quartz dates" --slug restore-zone)
    local_id=$("$bin" --root app add "Quartz local" --slug date-lib)
    "$bin" project --list --json | jq -e --arg lib "$library" '
        .result | length == 2 and any(.slug == "date-lib" and .id == $lib)' >/dev/null
    details="$library [project] $(realpath Develop/Date_Lib)
  Slug          date-lib"
    test "$("$bin" show "$library")" = "$details"
    test "$("$bin" show date-lib)" = "$details"
    test "$("$bin" --root Develop/Date_Lib project)" = "$details"
    "$bin" show date-lib --json | jq -e --arg lib "$library" '.result.id == $lib and .result.slug == "date-lib"' >/dev/null
    "$bin" --root app show date-lib --json | jq -e --arg id "$local_id" '.result.record.id == $id' >/dev/null
    "$bin" --root app show date-lib/restore-zone --json | jq -e --arg id "$record" '.result.record.id == $id' >/dev/null
    "$bin" --root app edit app/date-lib --source date-lib/restore-zone >/dev/null
    grep -Fxq -- "- SOURCE: $library/$record" "app/.lorebin/records/$local_id/RECORD.md"
    "$bin" --root app show date-lib/restore-zone --references --json | jq -e --arg id "$local_id" '.result | any(.id == $id)' >/dev/null
    expect_error 2 --root app edit date-lib/restore-zone --title Bad
    "$bin" recall quartz --project date-lib --project "$library" --type task --json | jq -e --arg project "$library" --arg id "$record" '
        .result | .coverage.searched == [$project] and [.matches[].record.id] == [$id] and .matches[0].role == "lead"' >/dev/null
    test "$("$bin" recall --titles quartz --project date-lib)" = "$library/$record [task] Quartz dates · restore-zone"
    "$bin" --root app recall quartz --global --brief --json | jq -e --arg a "$local_id" --arg b "$record" '
        .result.matches | map(.record.id) == [$a,$b] and map(.role) == ["local","lead"]' >/dev/null
    "$bin" recall --broad quartz --project date-lib --project "$library" --json | jq -e --arg id "$record" '
        .result.matches | map(.record.id) == [$id]' >/dev/null
    test "$("$bin" recall --broad --titles quartz --project date-lib)" = "$library/$record [task] Quartz dates · restore-zone"
    "$bin" --root app recall --broad --titles quartz --global --json | jq -e --arg id "$record" --arg project "$library" '
        .result.matches | any(.id == $id and .project == $project) and any(.project == null)' >/dev/null
    "$bin" --root app recall --broad --titles quartz --global --limit 1 --json | jq -e '.result.matches | length == 1' >/dev/null
    "$bin" --root app show "$library/$record" --brief --json | jq -e --arg id "$record" '.result.record.id == $id' >/dev/null
    "$bin" recall --similar quartz --project date-lib --json | jq -e --arg id "$record" '.result | map(.id) == [$id]' >/dev/null
    "$bin" --root app recall --similar --id date-lib/restore-zone --project app --json | jq -e --arg id "$local_id" '
        .result | map(.id) == [$id]' >/dev/null
    suggestion=$("$bin" --root app add --inbox "Check dates" --source date-lib/restore-zone)
    test "$suggestion" = "$("$bin" --root app add --inbox "Check dates" --source "$library/$record")"
    expect_error 2 --root app project --connect app
    expect_error 2 --root app add --to app Bad --source date-lib --message "Self"
    expect_error 2 --root app add --to date-lib Bad --source date-lib --message "Disconnected"
    "$bin" --root app project --connect ./Develop/Date_Lib --json | jq -e --arg id "$library" '.result.target == $id' >/dev/null
    "$bin" --root app project --disconnect ./Develop/Date_Lib >/dev/null
    "$bin" --root app project --connect date-lib --json | jq -e --arg id "$library" '.result.target == $id' >/dev/null
    "$bin" --root app project --connections | grep -Fq ' · date-lib'
    "$bin" --root app add --to date-lib "Review dates" --source date-lib --message "Check" --json |
        jq -e --arg id "$library" '.result.recipient == $id' >/dev/null

    cp -R Develop/Date_Lib/.lorebin copies/Date-Lib/
    "$bin" project --discover copies --json | jq -e '.result[0].slug == "date-lib"' >/dev/null
    expect_error 4 show date-lib/restore-zone
    grep -q 'project --prefer' err
    "$bin" project --prefer Develop/Date_Lib >/dev/null
    "$bin" show date-lib --json | jq -e '.result.path | endswith("/Develop/Date_Lib")' >/dev/null
    "$bin" project --forget copies/Date-Lib >/dev/null

    "$bin" --root 'Other Tools/date.lib' project --init >/dev/null
    "$bin" project --list --json | jq -e '
        .result | map(.slug) | sort == ["app","develop-date-lib","other-tools-date-lib"]' >/dev/null
    expect_error 4 show date-lib/restore-zone
    grep -q 'develop-date-lib' err
    grep -q 'other-tools-date-lib' err
    expect_error 4 --root app add --inbox Bad --source date-lib/restore-zone
    expect_error 4 --root app add --to date-lib Bad --source date-lib --message "Ambiguous"
    expect_error 4 --root app project --disconnect date-lib
    mv 'Other Tools/date.lib' offline
    expect_error 4 recall --broad quartz --project date-lib
    mv offline 'Other Tools/date.lib'
    "$bin" --root app project --disconnect develop-date-lib >/dev/null
    "$bin" --root app show develop-date-lib/restore-zone --full | grep -Fxq '# Quartz dates'
    accepted=$("$bin" --root app accept "$suggestion")
    grep -Fxq -- "- SOURCE: $library/$record" "app/.lorebin/records/$accepted/RECORD.md"

    mkdir -p third/develop/date-lib
    "$bin" --root third/develop/date-lib project --init >/dev/null
    expect_error 4 show develop-date-lib
    grep -q "$library" err
    "$bin" project --list --json | jq -e '.result | map(select(.slug == null)) | length == 2' >/dev/null
    for path in Develop/Date_Lib third/develop/date-lib; do
        sender=$(cat "$path/.lorebin/id")
        "$bin" --root "$path" project --connect app >/dev/null
        source_id=$("$bin" --root "$path" add "Date fixture")
        sent=$("$bin" --root "$path" add "Check dates" --to app --source "$source_id" --message "Run the fixture.")
        "$bin" --root app show "$sent" --json | jq -e --arg sender "$sender" '
            .result | .sender == $sender and .sender_name == "date-lib" and (has("sender_slug") | not)' >/dev/null
        "$bin" --root app list --json | jq -e --arg sender "$sender" '
            .result.suggestions | any(.sender == $sender and .sender_name == "date-lib")' >/dev/null
    done
    expect_error 4 --root app project --connect date-lib
    "$bin" show "$library/restore-zone" --full | grep -Fxq '# Quartz dates'
    mv Develop/Date_Lib Develop/Calendar
    "$bin" --root Develop/Calendar project --json | jq -e --arg lib "$library" '
        .result | .id == $lib and .slug == "calendar"' >/dev/null
    "$bin" --root app show calendar/restore-zone --references --json | jq -e '.result | length == 2' >/dev/null
    origin=$("$bin" --root app add "Check origin" --origin calendar/restore-zone)
    grep -Fxq -- "- ORIGIN: $library/$record" "app/.lorebin/records/$origin/RECORD.md"
    "$bin" --root app doctor
    mkdir '___' "$library"
    for dir in '___' "$library"; do
        "$bin" --root "$dir" project --init >/dev/null
        "$bin" --root "$dir" project --json | jq -e '.result.slug == null' >/dev/null
    done
    "$bin" show "$library" --json | jq -e '.result.slug == "calendar"' >/dev/null
)

mkdir search
(
    cd search
    export XDG_DATA_HOME="$tmp/search-data"
    record=.lorebin/records/000000000000
    for dir in peer local remote; do
        mkdir "$dir"
        "$bin" --root "$dir" project --init >/dev/null
        mkdir "$dir/$record"
        printf '# %s\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n- FILES: src/a.zig\n\n## Findings\n\nozone found\n\nozone\n' "$dir" | write_fixture "$dir/$record/RECORD.md"
    done
    printf '# ozone\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n- FILES: src/a.zig\n' | write_fixture "remote/$record/RECORD.md"
    peer=$(cat peer/.lorebin/id)
    here=$(cat local/.lorebin/id)
    remote=$(cat remote/.lorebin/id)
    cp -R local other
    "$bin" project --prefer other >/dev/null
    "$bin" --root local recall --broad ozone --global --json | jq -e --arg a "$here" --arg b "$remote" --arg c "$peer" '
        .result.matches | map(.project.id) == [$b,$a,$c]
        and (.[1].project.local and (.[1].project.root | endswith("/local")))
        and all(.record.path == ".lorebin/records/000000000000/RECORD.md")' >/dev/null
    "$bin" --root local recall --broad ozone --global --max-bytes 18 --json | jq -e '
        .result | .omitted == 3 and [.matches[].record.title] == ["ozone","local"]
        and .matches[0].passages == [{"heading":"","text":"ozone","line":1}]
        and .matches[1].passages == [{"heading":"Findings","text":"ozone","line":12}]' >/dev/null
    "$bin" recall --broad --project "$peer" --project "$remote" --project "$peer" --file src/a.zig --json |
        jq -e --arg b "$remote" --arg c "$peer" '.result.matches | map(.project.id) | sort == ([$b,$c] | sort)' >/dev/null
    sed 's/ozone/argon/' "peer/$record/RECORD.md" >edited
    cat edited >"peer/$record/RECORD.md"
    mv remote offline
    test -z "$("$bin" recall --broad argon --project "$peer")"
    "$bin" --root peer sync 000000000000 >/dev/null
    "$bin" --root local recall --broad argon --global >matches 2>err
    grep -q "$remote" err
    grep -Fq "$peer/000000000000 [fact] " matches
    grep -Fxq "  Checkout      $(realpath peer)" matches
    grep -Fxq '  Passage       argon found' matches
    if grep -Eq 'Matched|Path|RECORD\.md' matches; then exit 1; fi
    "$bin" --root local recall --broad argon --global --full >matches 2>err
    grep -Fxq "  Project       $peer" matches
    grep -Fxq "  Findings      argon found" matches
    expect_error 3 recall --broad argon --project "$remote"
    expect_error 2 recall --broad argon --local --global
)

mkdir combined
(
    cd combined
    export XDG_DATA_HOME="$tmp/combined-data"
    for dir in here peer other; do
        mkdir "$dir"
        "$bin" --root "$dir" project --init >/dev/null
        "$bin" --root "$dir" add "Cache source" --slug cache --type fact >/dev/null
    done
    cd here
    here=$(cat .lorebin/id)
    peer=$(cat ../peer/.lorebin/id)
    "$bin" project --connect "$peer" >/dev/null
    "$bin" --root ../peer project --connect "$here" >/dev/null
    "$bin" --root ../other add --inbox "Unrelated project" >/dev/null
    local_id=$("$bin" add --inbox "Check locally" --file cache.zig --tag fix)
    sent=$("$bin" add --to peer "Check there" --source cache --message "Reproduce.")
    incoming=$("$bin" --root ../peer add --to here "Check here" --source cache --message "Reproduce.")
    "$bin" list --all >listing
    grep -Fxq "$local_id [task] Check locally" listing
    grep -Fxq "$incoming [task] Check here" listing
    grep -Fxq "$sent [task] Check there" listing
    "$bin" list --json | jq -e --arg local "$local_id" --arg in "$incoming" '
        .result.suggestions | map(.id) == [$in,$local] and all(.direction == "received")
    ' >/dev/null
    "$bin" list --all --json | jq -e --arg local "$local_id" --arg in "$incoming" --arg out "$sent" '
        .result.suggestions | map(.id) == [$in,$out,$local] and map(.direction) == ["received","sent","received"]
    ' >/dev/null
    "$bin" edit "$sent" --add-tag fix >/dev/null
    "$bin" list --inbox --json >inbox.json
    jq -e --arg local "$local_id" --arg in "$incoming" '
        .result | map(.id) == [$in,$local] and all(.box == "inbox")' inbox.json >/dev/null
    "$bin" list --inbox >listing
    grep -Fxq "$incoming [task] Check here" listing
    awk '/^s-/ {print $1}' listing >ids
    jq -r '.result[].id' inbox.json | cmp - ids
    test "$("$bin" list --outbox)" = "$sent [task] Check there"
    test "$("$bin" list --outbox --quiet)" = "$sent"
    "$bin" list --inbox --tag fix --limit 1 --json | jq -e --arg id "$local_id" '.result | map(.id) == [$id]' >/dev/null
    "$bin" list --inbox --reverse --limit 2 --json | jq -e --arg a "$local_id" --arg b "$incoming" '.result | map(.id) == [$a,$b]' >/dev/null
    "$bin" list --inbox --limit 1 --json | jq -e --arg id "$incoming" '.result | map(.id) == [$id]' >/dev/null
    expect_error 2 edit "$sent" --append Findings --message Private
    expect_error 2 edit "$sent" --title "Rewrite sent suggestion"
    expect_error 2 edit "$incoming" --message "Rewrite received suggestion"
    expect_error 2 edit "$sent"
    expect_error 2 edit "$incoming"
    expect_error 3 review "$sent" --message Private
    expect_error 3 review "$incoming" --reply --message Private
    expect_error 3 review "$local_id" --reply --message Private
    "$bin" list --inbox --type rule --json | jq -e '.result == []' >/dev/null
    "$bin" list --outbox --tag fix --json | jq -e --arg id "$sent" '.result | map(.id) == [$id] and .[0].box == "outbox"' >/dev/null
    expect_error 2 list --inbox --outbox
    expect_error 2 list --inbox --ready
    expect_error 2 list --inbox --sent
    expect_error 2 list --outbox --both
    expect_error 2 list --records --inbox
    expect_error 2 list --outbox --drafts
    expect_error 2 add "Conflicting destinations" --inbox --to peer --source cache --message "Invalid"
    expect_error 2 list --inbox --status open
    "$bin" list --type task --inbox --json | cmp - inbox.json
    "$bin" --root ../peer show "$sent" --history --json | jq -e '.result.history | length == 1' >/dev/null
    "$bin" show "$incoming" --history --json | jq -e '.result.history | length == 1' >/dev/null
    "$bin" dismiss "$incoming" >/dev/null
    "$bin" --root ../peer dismiss "$sent" >/dev/null
    "$bin" list --json | jq -e --arg id "$local_id" '[.result.suggestions[].id] == [$id]' >/dev/null
    "$bin" list --all --updated --json | jq -e --arg id "$local_id" '.result | .counts.suggestions == 1 and .suggestions[0].id == $id' >/dev/null
    test "$("$bin" list --inbox --quiet)" = "$local_id"
    test "$("$bin" list --inbox --status dismissed --quiet)" = "$incoming"
    "$bin" list --inbox --status pending --status dismissed --json | jq -e --arg a "$incoming" --arg b "$local_id" '.result | map(.id) == [$a,$b]' >/dev/null
    test "$("$bin" list --inbox --all --quiet)" = "$local_id"
    test -z "$("$bin" list --outbox)"
    test -z "$("$bin" list --outbox --all)"
    "$bin" list --status dismissed --json | jq -e --arg in "$incoming" --arg out "$sent" '
        .result | map([.id, .box, .status]) == [[$in,"inbox","dismissed"],[$out,"outbox","dismissed"]]' >/dev/null
    "$bin" list --outbox --status dismissed --json | jq -e --arg id "$sent" '.result | map(.id) == [$id]' >/dev/null
    "$bin" list --inbox --status dismissed --status pending --reverse --limit 1 --json | jq -e --arg id "$local_id" '.result | map(.id) == [$id]' >/dev/null
    suggestion=$("$bin" add --to peer "Cache expiry" --type rule --subject cache.ttl --data '{"limit":60}' --rationale "Limit staleness" --source cache --message "Review expiry")
    "$bin" --root ../peer review "$suggestion" --message "Private note" >/dev/null
    "$bin" --root ../peer list --inbox --type rule --json | jq -e --arg id "$suggestion" '.result | map(.id) == [$id]' >/dev/null
    "$bin" show "$suggestion" --full --json | jq -e '.result | .box == "outbox" and .content.data.limit == 60 and .evidence == []' >/dev/null
    "$bin" --root ../peer show "$suggestion" --full --json | jq -e '.result | .box == "inbox" and .evidence[0].text == "Private note"' >/dev/null
    expect_error 2 --root ../peer accept "$suggestion"
    grep -q -- '--type rule' err
    expect_error 4 --root ../peer accept "$suggestion" --type note
    "$bin" list --outbox --json | jq -e --arg id "$suggestion" '.result | any(.id==$id and .status=="pending" and .record_id==null)' >/dev/null
    adopted=$("$bin" --root ../peer accept "$suggestion" --type rule)
    "$bin" --root ../peer resolve cache.ttl --json | jq -e '.result.data.limit == 60' >/dev/null
    "$bin" resolve cache.ttl --json | jq -e '.result.status == "unknown"' >/dev/null
    "$bin" list --outbox --type rule --status accepted --json | jq -e --arg id "$adopted" '.result[0].record_id == $id' >/dev/null
    test "$("$bin" list --status accepted --quiet)" = "$suggestion"
    test "$("$bin" ls --status accepted --quiet)" = "$suggestion"
    test "$("$bin" ls)" = "$("$bin" list)"
    "$bin" list --status accepted --status dismissed --json | jq -e '.result | map(.status) == ["accepted","dismissed","dismissed"]' >/dev/null
    expect_error 2 recall --broad cache --type fact --status open
    grep -q 'Only a task' err
    expect_error 2 list --records --type fact --status open
    grep -q 'lorebin list --help' err
    "$bin" recall --broad cache --type fact --local --json | jq -e '.result.matches | length == 1' >/dev/null
    expect_error 2 recall --similar --id cache --file other
    expect_error 2 recall --similar cache --id cache
    expect_error 2 recall --similar --id cache --type fact
    "$bin" recall --similar --local -- --id >/dev/null
    "$bin" add "Old cache" --slug stale >/dev/null
    "$bin" show stale --json | jq -e '.result.record.title == "Old cache"' >/dev/null
    expect_error 2 show -- stale --json
    "$bin" --json show -- stale | jq -e '.result.record.slug == "stale"' >/dev/null
    expect_error 2 show stale --limit 1
    grep -q -- 'doctor' err
    expect_error 2 show stale --tool zig=1
    grep -q -- 'show ID --evidence' err
    expect_error 2 doctor --local
    grep -q -- 'Remove --local' err
    expect_error 2 doctor --since HEAD --since HEAD
    grep -q 'only once' err
    expect_error 2 doctor --limit 1 --limit 2
    grep -q 'only once' err
    expect_error 2 recall --similar cache --limit
    grep -q 'Expected a value' err
    expect_error 2 review --diff --max-bytes 1 --max-bytes 2
    grep -q 'only once' err
    expect_error 2 review --commit HEAD --tool zig=1
    grep -q -- '--diff or --staged' err
)

mkdir suggestions
(
    cd suggestions
    export XDG_DATA_HOME="$tmp/suggestions-data"
    for dir in sender receiver; do
        git init -q "$dir"
        "$bin" --root "$dir" project --init >/dev/null
        "$bin" --root "$dir" add "Evidence" >"$dir.id"
        git -C "$dir" add .lorebin
        git -C "$dir" -c user.name=Tester -c user.email=test@example.org -c commit.gpgsign=false commit -qm "Initial records"
    done
    sender=$(cat sender/.lorebin/id)
    receiver=$(cat receiver/.lorebin/id)
    source_id=$(cat sender.id)
    suggest() {
        printf 'Rebuild the cache.\n\nCheck for expired entries.\n' |
            "$bin" --root sender add --to "$receiver" "Review cache" --source "$source_id" --stdin "$@"
    }

    (
        export XDG_DATA_HOME="$tmp/no-registry"
        expect_error 2 --root sender add --to "$sender" Bad --source "$source_id" --stdin
        expect_error 2 --root sender add --to "$receiver" Bad --source "$source_id"
        expect_error 2 --root sender add --to "$receiver" Bad --stdin
        expect_error 2 --root sender add --to "$receiver" Bad --source "$source_id" --stdin --file private
        expect_error 2 --root sender add --inbox Bad --type suggestion
        expect_error 2 --root sender add --inbox Bad --type rule --requires "$source_id"
        expect_error 2 --root sender add --inbox Bad --source "$source_id" --source "$source_id"
        expect_error 3 --root sender add --inbox Bad --source 999999999999
        expect_error 2 --root sender add --inbox Bad --stdin </dev/null
        expect_error 2 --root sender list --outbox --all --status pending
        expect_error 2 --root sender accept
        test ! -e "$XDG_DATA_HOME"
    )
    "$bin" --root receiver project --connect "$sender" >/dev/null
    echo body | expect_error 2 --root sender add --to "$receiver" Bad --source "$source_id" --stdin
    "$bin" --root sender project --connect "$receiver" >/dev/null
    echo '<<<<<<< conflict' | expect_error 4 --root sender add --to "$receiver" Bad --source "$source_id" --stdin
    suggest >first &
    pid=$!
    suggest >second
    wait "$pid"
    cmp first second
    task=$(cat first)
    note=$(suggest --type fact)
    test "$("$bin" --root receiver list --inbox --status pending)" = "$note [fact] Review cache
$task [task] Review cache"
    test "$("$bin" --root sender list --outbox)" = "$note [fact] Review cache
$task [task] Review cache"
    "$bin" --root receiver show "$note" --full | grep -Fxq "  Origin        $sender/$source_id"
    "$bin" --root receiver list --inbox --json | jq -e --arg task "$task" --arg note "$note" --arg open "$(cat receiver.id)" '
        .result | map(.id) == [$note,$task,$open] and all(.[:2][]; .status == "pending" and .body == null)' >/dev/null
    "$bin" --root receiver show "$note" --full --json | jq -e '.result.body | contains("expired entries")' >/dev/null
    test "$("$bin" --root receiver list --ready)" = "$(cat receiver.id) [task] Evidence"
    "$bin" --root sender show "$task" --json | jq -e --arg recipient "$receiver" '.result.recipient == $recipient' >/dev/null
    expect_error 3 --root sender dismiss "$task"
    expect_error 3 --root receiver dismiss "$task" --withdraw
    "$bin" --root sender dismiss "$task" --withdraw >/dev/null
    expect_error 4 --root receiver dismiss "$task"
    replacement=$(suggest)
    test "$replacement" != "$task"
    "$bin" --root receiver dismiss "$note" --message "Already fixed" >/dev/null
    test "$("$bin" --root sender list --outbox --status dismissed)" = "$note [fact] Review cache"
    suggest --type fact --json | jq -e --arg id "$note" '
        .result | .id == $id and .status == "dismissed" and .reason == "Already fixed"' >/dev/null
    revised=$(suggest --type fact --resubmit)
    test "$revised" != "$note"
    expect_error 3 --root sender review "$revised" --request --message "Wrong side"
    "$bin" --root receiver review "$revised" --request --reviewer Bob --message "Which version?" >/dev/null
    "$bin" --root receiver review "$revised" --reviewer Alice --message "Private review" >/dev/null
    "$bin" --root sender list --outbox --json | jq -e --arg id "$revised" '
        .result[] | select(.id == $id) | .request == "Which version?" and .status == "pending"' >/dev/null
    "$bin" --root sender review "$revised" --reply --section Results --message "Reproduced" >/dev/null &
    pid=$!
    printf 'Version 2\n' | "$bin" --root sender review "$revised" --reply --stdin >/dev/null
    wait "$pid"
    "$bin" --root receiver review "$revised" --request --reviewer Bob --message "Which version?" >/dev/null
    "$bin" --root sender show "$revised" --full --json | jq -e '
        .result | .request == null and ([.evidence[].text] | sort) == ["Reproduced","Version 2","Which version?"]' >/dev/null
    "$bin" --root sender show "$revised" --history >timeline
    grep -Fq 'Which version?' timeline
    test "$(grep -Ec 'Private|Alice' timeline)" = 0
    revision=$("$bin" --root sender show "$source_id" --json | jq -r .result.record.revision)
    "$bin" --root sender show "$revised" --history --json | jq -e --arg rev "$revision" --arg commit "$(git -C sender rev-parse HEAD)" '
        .result.history | map(.event) == ["submitted","changes_requested","follow_up","follow_up"]
        and map(.sequence) == [1,2,3,4] and all(.timestamp | endswith("Z"))
        and .[0].revision == $rev and .[0].commit == $commit
        and .[1].branch == null and .[1].commit == null and .[1].reviewer == "Bob"' >/dev/null
    "$bin" --root sender project --disconnect "$receiver" >/dev/null
    echo body | expect_error 2 --root sender add --to "$receiver" Bad --source "$source_id" --stdin
    "$bin" --root receiver dismiss "$replacement" >/dev/null
    for dir in sender receiver; do
        "$bin" --root "$dir" recall --broad Evidence >/dev/null
        mv "$XDG_DATA_HOME/lorebin/index.sqlite" "$dir-cache"
        "$bin" --root "$dir" recall --broad Evidence >/dev/null
        test -z "$(git -C "$dir" status --porcelain)"
    done
    "$bin" --root sender list --outbox --status pending --status accepted --status dismissed --status withdrawn --json >sent
    jq -e '.result | map(.status) | unique | length > 1' sent >/dev/null
    "$bin" --root receiver list --inbox --status pending --status accepted --status dismissed --status withdrawn --json | jq -e --slurpfile sent sent '
        (.result | map(select(.box == "inbox")) | map(del(.box))) == ($sent[0].result | map(del(.box)))
        and all($sent[0].result[]; .box == "outbox")' >/dev/null
    "$bin" --root sender list --outbox --status dismissed --json | jq -e '
        .result | length == 2 and .[1].reason == "Already fixed"' >/dev/null
    "$bin" --root receiver list --inbox --status pending --json | jq -e --arg id "$revised" '.result | map(.id) == [$id]' >/dev/null
    expect_error 3 --root sender accept "$revised"
    expect_error 4 --root receiver accept "$note"
    expect_error 4 --root receiver accept "$task"
    "$bin" --root receiver policy --acceptance disabled >/dev/null
    expect_error 2 --root receiver accept "$revised"
    "$bin" --root receiver show "$revised" --full --json | jq -e '.result.status == "pending"' >/dev/null
    test -z "$(git -C receiver status --porcelain)"
    "$bin" --root receiver policy --acceptance manual >/dev/null
    git clone -q receiver clone
    mv sender offline
    "$bin" --root receiver accept "$revised" >first &
    pid=$!
    "$bin" --root receiver accept "$revised" >second
    wait "$pid"
    cmp first second
    accepted=$(cat first)
    "$bin" --root receiver show "$revised" --history --json | jq -e --arg id "$accepted" --arg branch "$(git -C receiver branch --show-current)" '
        .result.history | map(.event) == ["submitted","changes_requested","review","follow_up","follow_up","accepted"]
        and .[0].revision == null and .[2].text == "Private review" and .[2].reviewer == "Alice"
        and .[2].branch == $branch and .[-1].record_id == $id and (.[-1].revision | length) == 64' >/dev/null
    "$bin" --root receiver list --inbox --status accepted --json | jq -e --arg id "$accepted" '.result[0].record_id == $id' >/dev/null
    record=".lorebin/records/$accepted/RECORD.md"
    test "$(grep -Ec 'Private review|Which version|Version 2|Alice' "receiver/$record")" = 0
    grep -Fxq -- "- ORIGIN: $sender/$source_id" "receiver/$record"
    grep -Fxq -- "- SUGGESTION: $revised" "receiver/$record"
    grep -Fxq -- "- TYPE: fact" "receiver/$record"
    "$bin" --root receiver recall --broad --connected expired --json 2>err | jq -e --arg id "$accepted" '.result.matches[0].record.id == $id' >/dev/null
    grep -q "$sender" err
    test "$("$bin" --root receiver list --inbox --quiet)" = "$(cat receiver.id)"
    test "$(git -C receiver status --porcelain -uall)" = "?? $record"
    expect_error 4 --root clone accept "$revised"
    test -z "$(git -C clone status --porcelain)"
    mv offline sender
    "$bin" --root sender project --connect "$receiver" >/dev/null
    suggest --type fact --json | jq -e --arg id "$accepted" '.result.status == "accepted" and .result.record_id == $id' >/dev/null
    test -z "$(git -C sender status --porcelain)"
    mv receiver moved
    test "$("$bin" --root moved accept "$revised")" = "$accepted"
    "$bin" --root sender show "$revised" --history --json | jq -e --arg id "$accepted" '
        .result.history | length == 5 and .[-1].record_id == $id and .[-1].revision == null
        and .[-1].event == "accepted" and .[-1].commit == null' >/dev/null
    rm "moved/$record"
    expect_error 3 --root moved accept "$revised"
    test ! -e "moved/$record"
)

mkdir temporary-senders
(
    cd temporary-senders
    export XDG_DATA_HOME="$tmp/temporary-senders-data"
    mkdir receiver 'Agent_Run' scratch
    "$bin" --root receiver project --init >/dev/null
    "$bin" --root Agent_Run project --init >/dev/null
    receiver=$(cat receiver/.lorebin/id)
    sender=$(cat Agent_Run/.lorebin/id)
    "$bin" --root Agent_Run project --connect receiver >/dev/null
    source_id=$("$bin" --root Agent_Run add "Private source" --message "Private contents")
    task=$("$bin" --root Agent_Run add "Check imports" --to receiver --source "$source_id" --message "Import two rows and verify both.")
    "$bin" --root receiver project --connections --json | jq -e '.result.enabled == []' >/dev/null
    mv Agent_Run offline
    "$bin" project --forget Agent_Run >/dev/null
    mkdir Agent_Run
    "$bin" --root Agent_Run project --init >/dev/null
    "$bin" --root receiver list --json | jq -e --arg sender "$sender" '
        .result.suggestions[0] | .sender == $sender and .sender_name == "agent-run"' >/dev/null
    "$bin" --root receiver show "$task" | grep -Fxq "  agent-run ($sender)"
    "$bin" --root receiver show "$task" --history | grep -Fxq "  From          agent-run ($sender)"
    "$bin" --root receiver show "$task" --full --json | jq -e --arg sender "$sender" --arg source "$source_id" '
        .result | .sender == $sender and .sender_name == "agent-run" and .source == $source
        and .body == "Import two rows and verify both." and (tostring | contains("Private") | not)' >/dev/null
    "$bin" --root receiver review "$task" --message "Reviewed offline." >/dev/null
    accepted=$("$bin" --root receiver accept "$task")
    record="receiver/.lorebin/records/$accepted/RECORD.md"
    grep -Fxq -- "- ORIGIN: $sender/$source_id" "$record"
    grep -Fxq -- "- SENDER: agent-run" "$record"
    "$bin" --root receiver timeline "$accepted" --json | jq -e --arg sender "$sender" --arg source "$source_id" --arg id "$task" '
        .result.actions[0] | .data.suggestion==$id and .source.project_id==$sender and .source.name=="agent-run" and .source.record_id==$source
        and (tostring | contains("Private") | not)' >/dev/null
    grep -Fxq 'Import two rows and verify both.' "$record"
    test "$(grep -Ec 'Private|Reviewed offline' "$record")" = 0
    "$bin" --root receiver doctor
    cp -R receiver/.lorebin scratch/
    source_id=$("$bin" --root scratch add "Scratch evidence" --message "Private notes")
    task=$("$bin" --root scratch add "Check the output" --inbox --source "$source_id" --message "Compare output with the fixture.")
    mv scratch scratch-offline
    "$bin" project --forget scratch >/dev/null
    "$bin" --root receiver show "$task" | grep -Fxq "  scratch ($receiver)"
    accepted=$("$bin" --root receiver accept "$task")
    test "$("$bin" --root receiver accept "$task")" = "$accepted"
    record="receiver/.lorebin/records/$accepted/RECORD.md"
    grep -Fxq -- "- ORIGIN: $receiver/$source_id" "$record"
    grep -Fxq -- "- SENDER: scratch" "$record"
    test "$(grep -Ec 'Private|^- SOURCE:' "$record")" = 0
    "$bin" --root receiver doctor
)

mkdir add-suggestion
(
    cd add-suggestion
    export XDG_DATA_HOME="$tmp/add-suggestion-data"
    "$bin" project --init >/dev/null
    expect_error 2 add --inbox
    expect_error 2 add --inbox "Bad type" --type work
    expect_error 2 add --inbox "Multiple types" --type task --type fact
    expect_error 2 add --inbox "Private" --draft
    expect_error 2 add --inbox "Bad check" --type fact --require-check
    test -z "$("$bin" list --inbox --all)"
    task=$("$bin" add --inbox "Improve search performance")
    echo "$task" | grep -Eq '^s-[0-9a-hjkmnp-tv-z]{12}$'
    test "$task" = "$("$bin" add "Improve search performance" --inbox)"
    "$bin" add --inbox "Improve search performance" --type task --json | jq -e --arg id "$task" '
        .result | .id == $id and .type == "task" and .status == "pending" and .box == "inbox"' >/dev/null
    "$bin" list --json | jq -e --arg id "$task" '
        .result | .tasks == [] and .records == [] and [.suggestions[].id] == [$id]' >/dev/null
    expect_error 4 add --inbox "Improve search performance" --unique
    printf '%s\n' 'echo "Compare warm and cold caches." >"$1"' >editor.sh
    export VISUAL="sh editor.sh"
    note=$("$bin" add --inbox "Measure cache hits" --edit --require-check --tag benchmark --quiet)
    "$bin" show "$note" --full --json | jq -e '
        .result | .type == "task" and .tags == ["benchmark"] and (.properties | contains("CHECK: required"))
        and (.body | contains("Compare warm and cold caches."))' >/dev/null
    "$bin" list --type task --json | jq -e '.result == []' >/dev/null
    saved=$("$bin" accept "$task")
    test "$saved" = "$("$bin" list --type task --quiet)"
    "$bin" add --inbox "Improve search performance" --json | jq -e --arg id "$task" '
        .result | .id == $id and .status == "accepted"' >/dev/null
)

mkdir typed-inbox
(
    cd typed-inbox
    export XDG_DATA_HOME="$tmp/typed-data"
    "$bin" project --init >/dev/null
    decision=$("$bin" add "Limit retries" --type rule --subject retry.limit --context env=test --data '{"limit":3}' --rationale "Bound delays" --recheck "After an outage" --inbox --file retry --tag policy)
    observation=$("$bin" add "Retry counts" --metric retries=2 --command replay --inbox)
    finding=$("$bin" add --type fact "Retries work" --evidence "Replay passed" --inbox)
    constraint=$("$bin" add "Cap the wait" --type fact --data '{"duration":"10 seconds"}' --inbox)
    work=$("$bin" add "Replay errors" --next "Check timeout" --inbox)
    test "$work" = "$("$bin" add --inbox "Replay errors" --next "Check timeout")"
    test "$decision" = "$("$bin" add --inbox "Limit retries" --type rule --subject retry.limit --context env=test --data '{"limit":3}' --rationale "Bound delays" --recheck "After an outage" --file retry --tag policy)"
    test "$observation" = "$("$bin" add --inbox "Retry counts" --metric retries=2 --command replay)"
    test "$finding" = "$("$bin" add --inbox "Retries work" --type fact --evidence "Replay passed")"
    test "$constraint" = "$("$bin" add --inbox "Cap the wait" --type fact --data '{"duration":"10 seconds"}')"
    test -z "$("$bin" list --records --all)"
    test -z "$("$bin" list --outbox --all)"
    "$bin" list --type task --json | jq -e '.result == []' >/dev/null
    "$bin" resolve retry.limit --context env=test --json | jq -e '.result.status == "unknown"' >/dev/null
    "$bin" list --inbox --reverse --json | jq -e '
        .result | map(.type) == ["rule","note","fact","fact","task"]
        and all(.state == "suggested" and .status == "pending" and .box == "inbox" and .body == null)' >/dev/null
    "$bin" list --inbox --type rule --status pending --file retry --tag policy --json | jq -e --arg d "$decision" '.result | map(.id) == [$d]' >/dev/null
    test "$("$bin" list --inbox --type rule)" = "$decision [rule] Limit retries"
    "$bin" show "$decision" --full | grep -Eq '^  Data +\{"limit":3\}$'
    "$bin" show "$decision" --json | jq -e '
        .result | .subject == "retry.limit" and .conditions == [{"name":"env","value":"test"}]
        and (.content | .data.limit==3 and .rationale=="Bound delays" and .recheck=="After an outage")' >/dev/null
    "$bin" show "$observation" --json | jq -e '.result.content | .execution.command == "replay" and .data.retries==2' >/dev/null
    "$bin" show "$finding" --json | jq -e '.result.content.evidence == "Replay passed"' >/dev/null
    "$bin" show "$constraint" --json | jq -e '.result.content.data.duration == "10 seconds"' >/dev/null
    "$bin" show "$work" --json | jq -e '.result.content.next == "Check timeout"' >/dev/null
    expect_error 2 show --handoff "$work"
    expect_error 2 add "Broken" --type rule --metric retries=1 --inbox
    expect_error 4 add "Limit retries" --type rule --unique
    "$bin" recall --similar "Limit retries" --type rule --json | jq -e --arg d "$decision" '.result[0] | .id == $d and .scope == "inbox"' >/dev/null
    test "$("$bin" add --type fact "Retries work" --inbox --evidence "Replay passed")" = "$finding"
    expect_error 4 accept "$observation" --type rule
    expect_error 2 accept "$observation" --type note --type rule
    expect_error 2 accept "$decision" --json
    "$bin" show "$decision" --history --json | jq -e '.result | .status=="pending" and .record_id==null and (.history|length)==1' >/dev/null
    test -z "$("$bin" list --records --all)"
    for item in "note:$observation" "rule:$decision" "fact:$finding" "fact:$constraint" "task:$work"; do
        id=${item#*:}
        saved=$("$bin" accept "$id" --type "${item%%:*}")
        test "$("$bin" accept "$id")" = "$saved"
        "$bin" show "$id" --full --json >submission
        "$bin" show "$saved" --json | jq -e --slurpfile s submission '
            .result | .record.state == "recorded" and .record.id == $s[0].result.record_id
            and .content == $s[0].result.content and .subject == $s[0].result.subject
            and .conditions == $s[0].result.conditions' >/dev/null
    done
    test "$("$bin" list --inbox --quiet)" = "$saved"
    "$bin" list --inbox --status accepted --json | jq -e '.result | length == 5' >/dev/null
    old=$("$bin" show "$decision" --json | jq -r .result.record_id)
    expect_error 2 add "Other limit" --type rule --subject other --supersedes "$old" --inbox
    replacement=$("$bin" add "Reduce retries" --type rule --subject retry.limit --context env=test --data '{"limit":2}' --supersedes "$old" --inbox)
    measurement=$("$bin" add "Failed after two retries" --subject retry.limit --metric retries=2 --inbox)
    "$bin" accept "$measurement" --type note >/dev/null
    "$bin" recall --subject retry.limit --context env=test --limit 1 --json | jq -e --arg old "$old" '
        .result | .resolution.data.limit==3 and .matches[0].record.id==$old' >/dev/null
    expect_error 2 accept "$replacement"
    "$bin" resolve retry.limit --context env=test --json | jq -e '.result.data.limit == 3' >/dev/null
    "$bin" accept "$replacement" --type rule >/dev/null
    "$bin" resolve retry.limit --context env=test --json | jq -e '.result.data.limit == 2' >/dev/null
)

mkdir edit-suggestion
(
    cd edit-suggestion
    export XDG_DATA_HOME="$tmp/edit-suggestion-data"
    "$bin" project --init >/dev/null
    source_id=$("$bin" add --type fact "Evidence" --slug evidence)
    suggest_work() {
        "$bin" add --inbox --source "$source_id" --tag cache --file src/a "$@"
    }
    suggestion=$(suggest_work "Check cache")
    short=$(printf '%.6s' "$suggestion")
    "$bin" edit "$suggestion" --slug cache-check --add-tag review >/dev/null
    "$bin" review "$suggestion" --message "Private note" >/dev/null
    export VISUAL="sh edit.sh" EDITOR=false
    printf '%s\n' 'grep -Fxq "# Check cache" "$1" || exit 1' \
        'printf "# Check expiry\n\n## Next step\n\nRun tests.\n" >"$1"' >edit.sh
    expect_error 2 edit "$short" --message "Conflicting input" --stdin </dev/null
    "$bin" edit "$short" --json | jq -e --arg id "$suggestion" '
        .result | .id == $id and .status == "pending" and .title == "Check expiry"' >/dev/null
    "$bin" show cache-check --full --json | jq -e --arg source "$source_id" '
        .result | .source == $source and .local_tags == ["review"] and .tags == ["cache"]
        and .files == ["src/a"] and .content.next == "Run tests."
        and [.evidence[].text] == ["Private note"]' >/dev/null
    "$bin" list --type task --json | jq -e '.result == []' >/dev/null
    test "$suggestion" = "$(suggest_work "Check expiry" --next "Run tests.")"
    original=$(suggest_work "Check cache")
    test "$original" != "$suggestion"
    expect_error 4 edit "$original" --title "Check expiry" --message "$(printf '## Next step\n\nRun tests.')"
    "$bin" dismiss "$original" >/dev/null
    expect_error 4 edit "$original"
    printf '%s\n' 'grep -Fxq "Run tests." "$1"' >edit.sh
    test "$suggestion" = "$("$bin" edit cache-check)"
    test "$suggestion" = "$("$bin" edit "$suggestion")"
    printf '%s\n' 'echo "Missing title" >"$1"' >edit.sh
    expect_error 2 edit cache-check
    printf '%s\n' 'exit 1' >edit.sh
    expect_error 1 edit cache-check
    expect_error 4 edit cache-check --title "Conflicting label" --slug evidence
    "$bin" show "$suggestion" --history --json | jq -e '
        .result.history | map(.event) == ["submitted","review","edited"]
        and .[0].title == "Check cache" and .[0].text == ""
        and .[2].title == "Check expiry" and .[2].text == "## Next step\n\nRun tests."' >/dev/null
    export bin suggestion
    printf '%s\n' '"$bin" edit "$suggestion" --title "Concurrent edit" >/dev/null' \
        'echo "# Stale" >"$1"' >edit.sh
    expect_error 5 edit cache-check
    "$bin" show "$suggestion" --json | jq -e '.result.title == "Concurrent edit"' >/dev/null
    printf 'Final text.' | "$bin" edit "$suggestion" --stdin --title "Final title" >/dev/null
    "$bin" edit "$suggestion" --message "Temporary text." >/dev/null
    "$bin" edit "$suggestion" --message "Final text." >/dev/null
    "$bin" show "$suggestion" --history --json | jq -e '
        .result.history | .[-1].title == "Final title"
        and ([.[] | select(.event == "edited") | .text][-3:] == ["Final text.","Temporary text.","Final text."])' >/dev/null
    printf '%s\n' '"$bin" accept "$suggestion" >accepted' 'echo "# Too late" >"$1"' >edit.sh
    expect_error 4 edit cache-check
    expect_error 4 edit cache-check --title "Too late"
    "$bin" show "$(cat accepted)" --format markdown >saved
    grep -Fxq '# Final title' saved
    grep -Fxq 'Final text.' saved
    grep -Fxq -- "- SUGGESTION: $suggestion" saved
    test -z "$(find "$XDG_DATA_HOME/lorebin" -name 'edit-*.md')"
)

mkdir local-inbox
(
    cd local-inbox
    export XDG_DATA_HOME="$tmp/local-inbox-data"
    git init -q
    "$bin" project --init >/dev/null
    git add .lorebin
    git -c user.name=Tester -c user.email=test@example.org -c commit.gpgsign=false commit -qm "Initial project"
    git clone -q . ../inbox-clone
    expect_error 2 add Bad --resubmit
    expect_error 2 add Bad --stdin </dev/null
    task=$("$bin" add --inbox "Inspect zircon")
    test "$("$bin" add --inbox "Inspect zircon")" = "$task"
    "$bin" show "$task" --full --json | jq -e '
        .result | .sender == .recipient and .source == null and .body == "" and .type == "task"' >/dev/null
    test "$("$bin" --root ../inbox-clone list --inbox)" = "$task [task] Inspect zircon"
    test -z "$(git status --porcelain -- .lorebin)"
    "$bin" list --inbox --all --json | jq -e --arg task "$task" '.result | map(.id) == [$task]' >/dev/null
    expect_error 3 dismiss "$task" --withdraw
    "$bin" --root ../inbox-clone review "$task" --request --message "Which checkout?" >/dev/null
    "$bin" show "$task" --json | jq -e '.result.request == "Which checkout?"' >/dev/null
    "$bin" review "$task" --message "The first checkout." >/dev/null
    "$bin" --root ../inbox-clone show "$task" --json | jq -e '.result.request == null and .result.status == "pending"' >/dev/null
    for reviewer in Alice Bob Alice; do
        "$bin" review "$task" --reviewer "$reviewer" --message "Confirmed." >/dev/null
    done
    "$bin" show "$task" --history --json | jq -e '
        [.result.history[] | select(.text == "Confirmed.").reviewer] == ["Alice","Bob"]' >/dev/null
    accepted=$("$bin" accept "$task")
    record=".lorebin/records/$accepted/RECORD.md"
    grep -Fxq -- "- SUGGESTION: $task" "$record"
    test "$(grep -Ec '^- (ORIGIN|SOURCE):' "$record")" = 0
    test "$("$bin" list --ready)" = "$accepted [task] Inspect zircon"

    suggest_note() {
        printf '## Finding\n\nCheck the expiry.\n' |
            "$bin" add --inbox "Cache" --source "$(printf '%.6s' "$accepted")" --type fact --file src/a --tag cache --tag checks --stdin "$@"
    }
    note=$(suggest_note --file src/b)
    here=$(cat .lorebin/id)
    test "$("$bin" show "$note")" = "$note [fact] Cache
Pending suggestion

From
  local-inbox ($here)

Check the expiry.

Files
  src/a
  src/b

Tags
  cache, checks

Source
  $accepted"
    other=$(suggest_note)
    test "$other" != "$note"
    "$bin" dismiss "$other" >/dev/null
    test "$("$bin" show "$note" --full)" = "$note [pending fact] Cache
  From          local-inbox ($here)
  Source        $accepted
  Files         src/a, src/b
  Tags          cache, checks

## Finding

Check the expiry."
    "$bin" show "$note" --full --json | jq -e --arg source "$accepted" '
        .result | .source == $source and .type == "fact" and (.body | contains("expiry"))' >/dev/null
    expect_error 3 --root ../inbox-clone accept "$note"
    git -C ../inbox-clone checkout -qb review-cache
    "$bin" --root ../inbox-clone edit "$note" --slug cache-review >/dev/null
    "$bin" --root ../inbox-clone review "$note" --section Findings --message "Check again." >/dev/null
    "$bin" review cache-review --section Findings --message "Check again." >/dev/null
    test "$(suggest_note --file src/b)" = "$note"
    test "$("$bin" show cache-review --full | grep -c '^Check again.$')" = 1
    saved=$("$bin" accept cache-review)
    "$bin" --root ../inbox-clone show cache-review --history --json | jq -e --arg id "$saved" '
        .result.history | map(.event) == ["submitted","review","accepted"]
        and .[1].branch == "review-cache" and .[1].text == "Check again." and .[2].record_id == $id' >/dev/null
    record=".lorebin/records/$saved/RECORD.md"
    test "$(grep -Ec 'cache-review|Check again' "$record")" = 0
    grep -Fxq -- "- SOURCE: $accepted" "$record"
    grep -Fxq -- "- SUGGESTION: $note" "$record"
    grep -Fxq -- '- FILES: src/a, src/b' "$record"
    grep -Fxq -- '- TAGS: cache, checks' "$record"
    grep -Fxq -- '- TYPE: fact' "$record"
    test "$(grep -c '^- ORIGIN:' "$record")" = 0
    test "$("$bin" list --inbox --quiet)" = "$accepted"
    "$bin" list --records | grep -Fxq "$saved [fact] Cache"
    qualified=$("$bin" add --inbox "Check zircon" --source "$here/$accepted")
    expect_error 3 --root ../inbox-clone accept "$qualified"
    saved=$("$bin" accept "$qualified")
    grep -Fxq -- "- SOURCE: $here/$accepted" ".lorebin/records/$saved/RECORD.md"
    long_title="Move the JUPITER environment's bytecode cache off scratch"
    first=$("$bin" add --inbox "Inspect the scratch directory")
    last=$("$bin" add --inbox "$long_title")
    "$bin" list --inbox --status pending >listing
    printf '%s\n' "$last [task] $long_title" "$first [task] Inspect the scratch directory" | cmp - listing
    direct=$(printf '## Details\n\nDirect body.' | "$bin" add "Direct note" --type fact --file src/a --stdin)
    grep -Fxq 'Direct body.' ".lorebin/records/$direct/RECORD.md"
    "$bin" edit "$accepted" --slug zircon >/dev/null
    rev=$("$bin" accept "$last" --into "$direct" --preview --json | jq -er .result.revision)
    "$bin" edit "$direct" --append "Suggestion $last" --message "Already here." >/dev/null
    cp ".lorebin/records/$direct/RECORD.md" before
    expect_error 4 accept "$last" --into "$direct" --preview --json
    expect_error 4 accept "$last" --into "$direct" --revision "$rev"
    cmp before ".lorebin/records/$direct/RECORD.md"
    "$bin" show "$last" --json | jq -e '.result.status == "pending" and .result.record_id == null' >/dev/null
    expect_error 2 accept "$first" --into zircon
    expect_error 2 accept "$first" --revision invalid
    expect_error 2 accept "$first" --into "$here/$accepted" --preview
    expect_error 4 accept "$first" --into zircon --preview --type rule
    rev=$("$bin" accept "$first" --into zircon --preview --type task --json | jq -er .result.revision)
    expect_error 4 accept "$first" --into zircon --revision "$rev" --type rule
    git checkout -qb investigate
    expect_error 5 accept "$first" --into zircon --revision "$rev"
    grep -Fq -- '--preview' err
    rev=$("$bin" accept "$first" --into zircon --preview --json | jq -er .result.revision)
    "$bin" finish "$("$bin" claim zircon)" >/dev/null
    expect_error 5 accept "$first" --into zircon --revision "$rev"
    "$bin" show "$first" --json | jq -e '.result.status == "pending" and .result.record_id == null' >/dev/null
    "$bin" accept "$first" --into zircon --preview --json >plan
    rev=$(jq -er .result.revision plan)
    record=".lorebin/records/$accepted/RECORD.md"
    before_merge=$("$bin" show "$accepted" --json | jq -er .result.record.revision)
    cp "$record" before-merge
    cat "$record" >expected
    jq -jr .result.text plan >>expected
    "$bin" accept "$first" --into zircon --revision "$rev" >one &
    pid=$!
    "$bin" accept "$first" --into "$accepted" --revision "$rev" >two
    wait "$pid"
    cmp one two
    "$bin" show "$accepted" --revision "$before_merge" --format markdown | cmp - before-merge
    "$bin" show "$accepted" --history --quiet | sed -n '2p' | grep -Fxq "$before_merge"
    updated=$("$bin" show "$accepted" --json | jq -er '.result.record | select(.updated > .created) | .updated')
    "$bin" timeline "$accepted" --json | jq -e --arg id "$first" '
        .result.actions | map(select(.data.suggestion==$id)) | length==1 and .[0].action=="edit"' >/dev/null
    sed '/^- ACTION: .*"suggestion":"'"$first"'"/d' "$record" >merged
    sed "s/^- UPDATED: .*/- UPDATED: $updated/" expected | cmp - merged
    expect_error 4 accept "$first" --into zircon --preview
    expect_error 4 accept "$first" --into "$direct" --revision "$rev"
    "$bin" --root ../inbox-clone show "$first" --history --json | jq -e --arg id "$accepted" '
        .result.history | map(.event) == ["submitted","accepted"] and .[-1].record_id == $id
        and .[-1].branch == "investigate" and (.[-1].revision | length) == 64' >/dev/null
    "$bin" doctor
)

mkdir unfinished-blocks
(
    cd unfinished-blocks
    "$bin" project --init >/dev/null
    suggestion=$("$bin" add --inbox "Additional evidence")
    check_unfinished_block() {
        target=$(printf '## Example\n\n%s\nSample\n' "$1" | "$bin" add "Check headings" --stdin)
        record=".lorebin/records/$target/RECORD.md"
        cp "$record" before
        expect_error 2 accept "$suggestion" --into "$target" --preview
        for action in --append --replace; do
            expect_error 2 edit "$target" "$action" "Next step" --message "Retry."
            grep -Fq "$record" err
            cmp before "$record"
        done
        printf '%s\n' "$2" | "$bin" edit "$target" --append Example --stdin >/dev/null
        "$bin" edit "$target" --append "Next step" --message "Retry." >/dev/null
        "$bin" show "$target" --json | jq -e '.result.next_step == "Retry."' >/dev/null
        "$bin" accept "$suggestion" --into "$target" --preview >/dev/null
    }
    check_unfinished_block '~~~text' '~~~'
    check_unfinished_block '<!--' '-->'
)

mkdir inbox-citations
(
    cd inbox-citations
    export XDG_DATA_HOME="$tmp/inbox-citations-data"
    mkdir library
    "$bin" project --init >/dev/null
    "$bin" --root library project --init >/dev/null
    library=$(cat library/.lorebin/id)
    source_id=$("$bin" --root library add "Restore time zone" --slug restore-zone)
    "$bin" --root library finish "$("$bin" --root library claim "$source_id")" >/dev/null
    target="$library/$source_id"
    expect_error 2 add --inbox Bad --source "bad_name/$source_id"
    expect_error 3 add --inbox Bad --source "p-bad/$source_id"
    expect_error 3 add --inbox Bad --source "$library/missing"
    suggestion=$("$bin" add --inbox "Check dates" --source "$library/restore-zone")
    test "$("$bin" add --inbox "Check dates" --source "$target")" = "$suggestion"
    test "$("$bin" add --inbox "Check dates" --source "$library/$(printf '%.6s' "$source_id")")" = "$suggestion"
    "$bin" list --inbox --json | jq -e --arg target "$target" '
        .result | length == 1 and all(.sender == .recipient and .source == $target)' >/dev/null
    "$bin" show "$suggestion" --full | grep -Fxq "  Source        $target"
    test -z "$("$bin" --root library list --inbox --all)"
    expect_error 3 --root library show "$suggestion"
    cp -R library fork
    fork=$("$bin" --root fork project --fork --json | jq -er .result.id)
    other=$("$bin" add --inbox "Check dates" --source "$fork/$source_id")
    test "$other" != "$suggestion"
    "$bin" --root library edit "$source_id" --slug reset-zone >/dev/null
    mv library offline
    expect_error 3 add --inbox Bad --source "$target"
    accepted=$("$bin" accept "$suggestion")
    test "$("$bin" accept "$suggestion")" = "$accepted"
    record=".lorebin/records/$accepted/RECORD.md"
    grep -Fxq -- "- SOURCE: $target" "$record"
    grep -Fxq -- "- SUGGESTION: $suggestion" "$record"
    test "$(grep -c '^- ORIGIN:' "$record")" = 0
    mv offline library
    "$bin" show "$library/reset-zone" --references --json | jq -e --arg id "$accepted" '.result | any(.id == $id)' >/dev/null
    "$bin" doctor
)

mkdir references
(
    cd references
    export XDG_DATA_HOME="$tmp/references-data"
    mkdir peer
    "$bin" --root peer project --init >/dev/null
    peer=$(cat peer/.lorebin/id)
    id=$(printf '%.12s' "${peer#p-}")
    target="$peer/$id"
    record=".lorebin/records/$id/RECORD.md"
    mkdir local
    "$bin" --root local project --init >/dev/null
    for dir in local peer; do
        mkdir -p "$dir/.lorebin/records/$id"
        printf '# Evidence in %s\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n' "$dir" | write_fixture "$dir/$record"
    done
    printf '%s\n%s\n%s and %s\nbackup-%s\napp-%s\n' "$target" "../$id/RECORD.md" "$target" "$id" "$id" "${target#p-}" >local/refs.txt
    task=$("$bin" --root local add "Review quartz" --source "$target")
    "$bin" --root local show "$target" --references --json | jq -e --arg task "$task" '.result | map(.id // .line) == [$task,1,3]' >/dev/null
    "$bin" --root local doctor
    "$bin" --root local show --references "$(printf '%.6s' "$id")" --json | jq -e '.result | map(.line) == [2,3,4,5]' >/dev/null
    "$bin" --root local show --references "$peer/$(printf '%.6s' "$id")" --json | jq -e --arg task "$task" '.result | map(.id // .line) == [$task,1,3]' >/dev/null
    expect_error 2 --root local add Bad --source "bad_name/$id"
    expect_error 3 --root local add Bad --source "p-bad/$id"
    expect_error 2 --root local add Bad --requires "$target"
    expect_error 2 --root local add Bad --supersedes "$target"
    expect_error 2 --root local add Bad --origin "$id"
    expect_error 2 --root local add Bad --origin "$target" --origin "$target"

    check_links() {
        expect_problems --root local --json 2>err
        jq -e --arg why "$1" --arg target "$target" '
            .result.findings | map(select(.level=="fix")) | length == 2 and all(.target == $target and .reason == $why)' issues >/dev/null
        test "$("$bin" --root local list --ready)" = "$task [task] Review quartz"
        "$bin" --root local recall --broad quartz --json | jq -e --arg task "$task" '.result.matches | map(.record.id) == [$task]' >/dev/null
    }

    mv peer moved
    contribution=$("$bin" --root local add "Offline contribution" --origin "$target")
    "$bin" --root local finish "$("$bin" --root local claim "$contribution")" >/dev/null
    "$bin" --root local show "$contribution" --full | grep -Fxq -- "- ORIGIN: $target"
    check_links "project unavailable"
    expect_error 3 --root local show "$target" --references
    grep -q 'Project unavailable' err
    "$bin" --root local show "$id" --references >/dev/null
    "$bin" --root moved project >/dev/null
    "$bin" --root local doctor
    cp -R moved other
    "$bin" --root other project >/dev/null
    check_links "ambiguous project"
    expect_error 4 --root local add Bad --source "$target"
    expect_error 4 --root local add --inbox Bad --source "$target"
    "$bin" project --prefer other >/dev/null
    rm "other/$record"
    check_links "missing target"
    expect_error 3 --root local add Bad --source "$target"
    expect_error 3 --root local add --inbox Bad --source "$target"
    mv other offline
    check_links "project unavailable"
    "$bin" project --prefer moved >/dev/null
    "$bin" --root local doctor

    printf '%s\n' "- SOURCE: p-bad/$id" "- REQUIRES: $target" "- EXTENDS: $target+supersedes" >>"local/$record"
    expect_problems --root local --json
    jq -r '.result.findings[] | select(.level=="fix") | .reason' issues | LC_ALL=C sort >reasons
    printf '%s\n' "The 'extends' link must be local" "The 'requires' link must be local" "invalid qualified reference" | cmp - reasons
)

mkdir connections
(
    cd connections
    export XDG_DATA_HOME="$tmp/connections-data"
    git init -q a
    mkdir b c
    for dir in a b c; do
        "$bin" --root "$dir" project --init >/dev/null
        "$bin" --root "$dir" add "Quartz in $dir" >"$dir.task"
    done
    a=$(cat a/.lorebin/id)
    b=$(cat b/.lorebin/id)
    c=$(cat c/.lorebin/id)
    check_scope() {
        checkout=$1
        expected=$2
        shift 2
        "$bin" --root "$checkout" recall --broad quartz --json "$@" |
            jq -e --arg here "$(cat "$checkout/.lorebin/id")" --arg expected "$expected" '
                .result.matches | map(.project.id // $here) | sort == ($expected | split(" ") | sort)' >/dev/null
    }

    printf ' %s \n   \n%s\n' "$b" "$a" >a/.lorebin/connections
    git -C a add .lorebin
    git -C a -c user.name=Tester -c user.email=test@example.org -c commit.gpgsign=false commit -qm "Suggest B"
    test "$("$bin" --root a project --scope)" = local
    test "$("$bin" --root a policy --json | jq -r .result.acceptance)" = manual
    check_scope a "$a"
    "$bin" --root a project --connect "$b" >/dev/null
    "$bin" --root b project --connect "$c" >/dev/null
    check_scope a "$a"
    check_scope b "$b"
    "$bin" --root a project --scope connected >/dev/null
    "$bin" --root b project --scope connected >/dev/null
    "$bin" --root a recall quartz --json | jq -e --arg a "$a" --arg b "$b" '
        .result.coverage.searched == [$a,$b]' >/dev/null
    "$bin" --root a recall quartz --local --json | jq -e '.result | (has("coverage") | not) and (.matches | length == 1)' >/dev/null
    "$bin" --root a recall quartz --connected --depth 2 --json | jq -e --arg a "$a" --arg b "$b" --arg c "$c" '
        .result.coverage.searched == [$a,$b,$c] and (.result.matches | length == 3)' >/dev/null
    check_scope a "$a $b"
    check_scope b "$b $c"
    check_scope c "$c"
    (export XDG_DATA_HOME="$tmp/connections/a.task"; check_scope a "$a") 2>err
    grep -q 'Could not register' err
    "$bin" --root a project --connect "$c" >/dev/null
    check_scope a "$a $b $c"
    "$bin" --root a project --disconnect "$c" >/dev/null
    "$bin" --root a project --scope local --json | jq -e '.result.scope == "local"' >/dev/null
    check_scope a "$a"
    check_scope a "$a $b" --connected
    check_scope a "$a $b $c" --connected --depth 2
    test "$("$bin" --root a project --scope)" = local
    "$bin" --root a project --scope connected >/dev/null
    "$bin" --root a policy --acceptance manual --json | jq -e '.result.acceptance == "manual"' >/dev/null
    chmod 444 "$XDG_DATA_HOME/lorebin/lorebin.sqlite"
    chmod 555 "$XDG_DATA_HOME/lorebin"
    check_scope a "$a $b" 2>err
    test ! -s err
    check_scope a "$a $b $c" --global 2>err
    test ! -s err
    mv a moved
    check_scope moved "$a $b" 2>err
    test ! -s err
    mv moved a
    chmod 755 "$XDG_DATA_HOME/lorebin"
    chmod 644 "$XDG_DATA_HOME/lorebin/lorebin.sqlite"
    check_scope a "$a" --local
    check_scope a "$c" --project "$c"
    for command in "list --type task" "list --ready"; do
        "$bin" --root a $command --json | jq -e --arg task "$(cat a.task)" '.result | map(.id) == [$task]' >/dev/null
    done
    expect_error 3 --root a show "$(cat b.task)"
    expect_error 2 --root a recall --broad quartz --connected --depth 0
    expect_error 2 --root a recall --broad quartz --depth 2
    "$bin" --root c project --connect "$a" >/dev/null
    check_scope a "$a $b $c" --connected --depth 10
    cp -R b alternate
    "$bin" --root alternate project >/dev/null
    "$bin" --root a project --connections >links 2>err
    test ! -s err
    grep -Fxq "$b [project] (ambiguous)" links
    "$bin" project --prefer alternate >/dev/null
    "$bin" --root a project --connections | grep -Fq "$b [project] $(realpath alternate)"
    "$bin" project --list | grep -Fq "$b [preferred project] $(realpath alternate)"
    check_scope a "$a $b" --connected --depth 2
    "$bin" project --forget alternate >/dev/null
    test -z "$(git -C a status --porcelain)"
    git clone -q a copy
    "$bin" --root copy project --scope --json | jq -e '.result.scope == "local"' >/dev/null
    "$bin" --root copy policy --json | jq -e '.result.acceptance == "manual"' >/dev/null
    "$bin" --root copy project --connections --json | jq -e --arg b "$b" '
        .result | .suggested == [] and .enabled == []' >/dev/null
    check_scope copy "$a"
    mkdir a/.lorebin/records/000000000000
    printf '# Broken\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n' >a/.lorebin/records/000000000000/RECORD.md
    expect_error 2 --root a sync
    check_scope a "$a $b"
    rm -rf a/.lorebin/records/000000000000
    "$bin" --root a project --scope local >/dev/null
    check_scope a "$a"
    mv b offline
    "$bin" --root a project --connections >links 2>err
    test ! -s err
    grep -Fxq "$b [project] (unavailable)" links
    check_scope a "$a" --connected --depth 2 2>err
    grep -q "$b" err
    mv a moved
    test "$("$bin" --root moved project --scope)" = local
    test "$("$bin" --root moved policy --json | jq -r .result.acceptance)" = manual
    "$bin" --root moved policy --acceptance automatic >/dev/null
    test "$("$bin" --root moved policy --json | jq -r .result.acceptance)" = automatic
    "$bin" --root moved policy --acceptance disabled >/dev/null
    "$bin" --root moved project --connections --json | jq -e --arg b "$b" '.result.enabled == [$b]' >/dev/null
    "$bin" --root moved project --disconnect "$b" >/dev/null
    "$bin" --root moved project --connections --json | jq -e --arg b "$b" '
        .result | .suggested == [] and .enabled == []' >/dev/null
    "$bin" --root moved project --connect "$c" >/dev/null
    "$bin" --root moved project --fork >/dev/null
    "$bin" --root moved project --connections --json | jq -e '.result.enabled == []' >/dev/null
    test "$("$bin" --root moved project --scope)" = local
    test "$("$bin" --root moved policy --json | jq -r .result.acceptance)" = manual
)

mkdir -p clone/.lorebin
expect_error 2 --root clone list --records
expect_error 2 --root clone project --fork
expect_error 2 --root clone project --upgrade
test ! -e clone/.lorebin/id
"$bin" --root clone project --init >/dev/null
identity=$(cat clone/.lorebin/id)
"$bin" --root clone project --init >/dev/null
"$bin" --root clone project --json | jq -e --arg id "$identity" '.result.id == $id' >/dev/null
test -z "$("$bin" --root clone list --records)"
"$bin" --root clone recall --broad quartz --json | jq -e '.result.matches == []' >/dev/null
"$bin" --root clone add -- "--json flag" >/dev/null
"$bin" --root clone recall --broad -- --json | grep -q -- '--json flag'
literal=$("$bin" --root clone add -- --help)
"$bin" --root clone show "$literal" --full | grep -q '^# --help$'
expect_error 2 --root --json list --records
big=$("$bin" --root clone add "Large record")
{
    printf '\n## Findings\n\n'
    awk 'BEGIN { for (i = 0; i < 2000; i++) print "Padding that pushes the record past the read buffer." }'
    echo 'The tailmarker ends it.'
} >>"clone/.lorebin/records/$big/RECORD.md"
test -z "$("$bin" --root clone recall --broad tailmarker)"
"$bin" --root clone sync "$big" >/dev/null
test "$("$bin" --root clone recall --broad --titles tailmarker)" = "$big [task] Large record"
"$bin" --root clone recall --broad tailmarker --max-bytes 200000 >preview
grep -q "$big" preview
grep -q 'tailmarker ends it\.' preview
test "$(grep -c '^  ' preview)" -eq 4
"$bin" --root clone recall --broad tailmarker --full >details
grep -q 'tailmarker ends it\.' details
"$bin" --root clone recall --broad tailmarker --full --max-bytes 1 | grep -Fxq '1 more passage.'
mkdir many
"$bin" --root many project --init >/dev/null
i=100
while [ "$i" -lt 400 ]; do
    mkdir "many/.lorebin/records/000000000$i"
    printf '# Task %s\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.%03dZ\n- UPDATED: 2026-12-02T00:00:00.000Z\n- STATUS: OPEN\n' "$i" "$((499 - i))" | write_fixture "many/.lorebin/records/000000000$i/RECORD.md"
    i=$((i + 1))
done
printf -- '- TAGS: sample, sample\n' >>many/.lorebin/records/000000000398/RECORD.md
"$bin" --root many list --type task >many.before
test -f "$XDG_DATA_HOME/lorebin/index.sqlite"
test "$(wc -l <many.before)" -eq 15
for view in 'list --type task' 'list --all --limit 15' 'list --ready'; do
    "$bin" --root many $view | cmp - many.before
done
"$bin" --root many list --all >many.all
test "$(wc -l <many.all)" -eq 300
"$bin" --root many list --type task --all | cmp - many.all
"$bin" --root many list --type task --limit 20 >many.more
test "$(wc -l <many.more)" -eq 20
head -n 15 many.more | cmp - many.before
"$bin" --root many list | sed -n '2,11p' >many.more
head -n 10 many.before | cmp - many.more
test "$("$bin" --root many list --quiet | wc -l)" -eq 300
"$bin" --root many list --json | jq -e '.result | .counts.tasks == 300 and (.tasks | length) == 300' >/dev/null
test -z "$("$bin" --root many recall --broad --titles update)"
"$bin" --root many recall --broad --titles open --json | jq -e '
    [.result.matches[].title] == [range(399;394;-1) | "Task \(.)"]' >/dev/null
"$bin" --root many recall --broad --titles tasks --json | jq -e '
    [.result.matches[].title] == [range(399;394;-1) | "Task \(.)"]' >/dev/null
"$bin" --root many recall --broad 'tasks open' --tag sample --titles --json | jq -e '
    [.result.matches[].title] == ["Task 398"]' >/dev/null
"$bin" --root many recall --broad tasks --json | jq -e '
    .result | .omitted == 0 and
    [.matches[].record.title] == [range(399;99;-1) | "Task \(.)"] and
    all(.matches[]; .reasons == ["stem tasks -> Task (title)"])' >/dev/null
printf '\n<!-- tasks --> ## Notes\n\nNo.\n\nTest.\n' >>many/.lorebin/records/000000000100/RECORD.md
printf '\n## Details\n\nTasks.\n\nUnrelated.\n' >>many/.lorebin/records/000000000399/RECORD.md
printf '\n## Findings\n\nA long passage about tasks.\n\nAnother passage.\n' >>many/.lorebin/records/000000000398/RECORD.md
"$bin" --root many sync >/dev/null
"$bin" --root many recall --broad tasks --max-bytes 13 --json | jq -e '
    .result | .omitted == 300 and [.matches[].record.title] == ["Task 399"]
    and .matches[0].reasons == ["term tasks (body)"]' >/dev/null
printf '\n## Tasks\n\n```\nFirst\n\nSecond\n```\n\nLast.\n' >>many/.lorebin/records/000000000397/RECORD.md
printf -- '- SOURCE: 000000000399\n- FILES: src/a.zig\n' >>many/.lorebin/records/000000000396/RECORD.md
printf '\n## Notes\n\nUse loadRecord for tasks.\n' >>many/.lorebin/records/000000000395/RECORD.md
"$bin" --root many sync >/dev/null
"$bin" --root many recall --broad tasks --file src/a.zig --max-bytes 98 --json >ranked
"$bin" --root many recall --broad "tasks nonexistentword" --file src/a.zig --max-bytes 98 --json | cmp - ranked
for terms in 'tasks details' 'task tasks' 'tasks facts unrelated' 'open tasks long test first details notes second'; do
    "$bin" --root many recall --broad "$terms" --titles --json >ranked
    "$bin" --root many recall --broad "$terms absentIdentifier" --titles --json | cmp - ranked
    for bytes in 0 98 120; do
        "$bin" --root many recall --broad "$terms" --file src/a.zig --max-bytes "$bytes" --json >ranked
        "$bin" --root many recall --broad "$terms absentIdentifier" --file src/a.zig --max-bytes "$bytes" --json | cmp - ranked
    done
done
printf '# Edited %s\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n' 123 | write_fixture many/.lorebin/records/000000000123/RECORD.md
rm -r many/.lorebin/records/000000000124
"$bin" --root many sync 000000000123 000000000124 >/dev/null
"$bin" --root many list --type task --limit 300 >many.after
grep -Fxq '000000000123 [task] Edited 123' many.after
test -z "$(grep 000000000124 many.after)"
test "$(grep -c . many.after)" = 299
"$bin" --root many recall --broad Edited | grep -q 000000000123
policy=$("$bin" --root many add "Archive tasks" --type rule --file archive.zig)
suggestion=$("$bin" --root many add "Delete tasks" --type rule --supersedes "$policy")
printf -- '- STATUS: In Review\n' >>"many/.lorebin/records/$suggestion/RECORD.md"
"$bin" --root many sync "$suggestion" >/dev/null
"$bin" --root many recall --broad tasks --file archive.zig --json >ranked
jq -e --arg policy "$policy" --arg suggestion "$suggestion" '
    [.result.matches[:2][].record.id] == [$policy, $suggestion]' ranked >/dev/null
"$bin" --root many recall --broad "tasks nonexistentword" --file archive.zig --json | cmp - ranked
i=0
while [ "$i" -lt 20 ]; do
    "$bin" --root many add --type fact "Result $i" >/dev/null
    "$bin" --root many add --inbox "Suggestion $i" >/dev/null
    i=$((i + 1))
done
"$bin" --root many list --inbox >many.before
test "$(wc -l <many.before)" -eq 319
"$bin" --root many list --records >many.before
test "$(wc -l <many.before)" -eq 15
for view in --records --inbox; do
    "$bin" --root many list "$view" --limit 15 >many.before
    test "$(wc -l <many.before)" -eq 15
    "$bin" --root many list "$view" --limit 20 >many.more
    test "$(wc -l <many.more)" -eq 20
    head -n 15 many.more | cmp - many.before
    "$bin" --root many list "$view" --all --quiet >many.all
    "$bin" --root many list "$view" --all | awk '{print $1}' | cmp - many.all
    head -n 3 many.all >many.more
    "$bin" --root many list "$view" --all --limit 3 | awk '{print $1}' | cmp - many.more
done
"$bin" --root many list --all --quiet >many.all
"$bin" --root many list --all | awk '{print $1}' | cmp - many.all
rm -rf many many.before many.after many.more many.all
mkdir -p clone/.lorebin/records/001234567892/RECORD.md
"$bin" --root clone list --records >/dev/null
expect_error 3 --root clone show 001234567892
mkdir clone/.lorebin/records/zzzzzzzzzzz0
printf '# Last\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n' | write_fixture clone/.lorebin/records/zzzzzzzzzzz0/RECORD.md
chmod 000 clone/.lorebin/records/zzzzzzzzzzz0
if ! cat clone/.lorebin/records/zzzzzzzzzzz0/RECORD.md >/dev/null 2>&1; then
    "$bin" --root clone recall --broad tailmarker --max-bytes 200000 | grep -q "$big"
    "$bin" --root clone list --records >/dev/null
    "$bin" --root clone sync "$big" >/dev/null
    expect_error 1 --root clone sync
    grep -Eq 'AccessDenied|Access denied' err
    expect_error 1 --root clone sync zzzzzzzzzzz0
    grep -Eq 'AccessDenied|Access denied' err
fi
chmod 755 clone/.lorebin/records/zzzzzzzzzzz0
rm -r clone/.lorebin/records/zzzzzzzzzzz0

mkdir -p tasks sub
echo untouched >tasks/legacy
expect_error 3 list --records
grep -q 'lorebin project --init' err
"$bin" project --init >/dev/null
project=$(cat .lorebin/id)
test -z "$("$bin" list --records)"
test "$(cat tasks/legacy)" = untouched
id=$("$bin" add "Check versions" --tag bug)
note=$("$bin" add "Evidence" --type fact)
expect_error 4 claim "$note"
grep -q 'Work is unavailable' err
expect_error 2 reopen "$note"
grep -q 'lorebin reopen --help' err
expect_error 3 add "Broken link" --requires 999999999999
"$bin" project --init >/dev/null
test "$project" = "$(cat .lorebin/id)"
test "$(cd sub && "$bin" list --type task)" = "$id [task] Check versions"
test "$(cd sub && "$bin" list --records)" = "$note [fact] Evidence"
expect_error 3 --root sub list --records
"$bin" show "$(printf '%.6s' "$note")" --json | jq -e --arg id "$note" '.version == 4 and .result.record.id == $id' >/dev/null

file=.lorebin/records/$id/RECORD.md
write_fixture "$file" <<'MARKDOWN'
# Check versions

- TYPE: task
- CREATED: 2026-12-01T00:00:00.000Z
<!-- A manual edit -->
- STATUS:   OPEN  <!-- leave me -->
- CUSTOM: keep
- VERIFIED: 2026-10-30

## Findings

```md
## Next step
- STATUS: OPEN
```

## Next step

Try a wheel.

## References

[Log](run.txt)
MARKDOWN
revision=$("$bin" show "$id" --json | jq -r .result.record.revision)
sed -e 's/   OPEN/   CLOSED/' -e '/^- ACTION:/d' "$file" >expected
"$bin" finish "$("$bin" claim "$id")" --revision "$revision" >/dev/null
expect_error 5 edit "$id" --revision "$revision" --append Findings --stdin <<EOF2
stale
EOF2
sed -e '/^- UPDATED: /d' -e '/^- ACTION: /d' "$file" >closed
sed '17,20d' expected | cmp - closed
grep '^- ACTION:' "$file" >original-actions
sed '/^- VERIFIED:/r original-actions' expected >"$file"
echo 'Check CUDA.' | "$bin" edit "$id" --append 'Next step' --stdin >/dev/null
sed '/^Try a wheel\./a\
\
Check CUDA.
' expected >appended
sed -e '/^- UPDATED: /d' -e '/^- ACTION: /d' "$file" | cmp - appended
expect_problems
next_line=$(grep -n '^## Next step$' "$file" | tail -1 | cut -d: -f1)
grep -Fxq "$file:$next_line: closed task has a nonempty Next step" issues
expect_problems --json
jq -e --arg file "$file" --argjson line "$next_line" '.result.findings | map(select(.level=="fix")) | map({path,line,reason,target}) == [{path: $file, line: $line, reason: "closed task has a nonempty Next step", target: null}]' issues >/dev/null

printf '# Broken\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n- STATUS: CLOSED\n' >"$file"
cp "$file" expected
expect_error 2 claim "$id"
grep -q "$file:6: duplicate STATUS" err
cmp expected "$file"

sed '/^Try a wheel\./,/^Check CUDA\./d' appended | sed '/^- VERIFIED:/r original-actions' >"$file"
first=$("$bin" add "Build a wheel")
second=$("$bin" add "Try it" --requires "$(printf '%.6s' "$first")" --source "$id")
"$bin" list --type task --json | jq -e --arg a "$first" --arg b "$second" '.result | map(.id) | sort == ([$a,$b] | sort)' >/dev/null
"$bin" list --records --json | jq -e '.result | map(.status // .type) | sort == ["CLOSED","fact"]' >/dev/null
"$bin" list --type task --json | jq -e '.result | map(.status) == ["OPEN","OPEN"]' >/dev/null
test "$("$bin" list --records --type task)" = "$id [task] Check versions"
"$bin" show "$id" --json | jq -e '.result | .workflow.result=="completed" and .record.disposition==null' >/dev/null
"$bin" list --all --json | jq -e '.result | .counts.tasks == 2 and .counts.records == 2' >/dev/null
test "$("$bin" list --records --type fact)" = "$note [fact] Evidence"
"$bin" list --all --type task --json | jq -e '.result | map(.status) | sort == ["CLOSED","OPEN","OPEN"]' >/dev/null
expect_error 2 list --records --all --status closed
expect_error 2 list --ready --all
test "$("$bin" list --ready)" = "$first [task] Build a wheel"
echo 'Verified on JURECA.' | "$bin" edit "$second" --append "Verification (2026-10-30)" --stdin >/dev/null
printf '### On JUPITER\n\nTest on JUPITER.\n' | "$bin" edit "$second" --append 'Next step' --stdin >/dev/null
"$bin" show "$second" --json | jq -e --arg dep "$first" '
    .result | .unresolved == [$dep] and .verification == "Verified on JURECA."
    and (.next_step | contains("Test on JUPITER.")) and .progress == null' >/dev/null
mkdir -p "$tmp/outside"
printf '# Outside\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: CLOSED\n' >"$tmp/outside/RECORD.md"
outside_task=$("$bin" add "Traversal check")
printf '%s\n' "- REQUIRES: $tmp/outside" >>".lorebin/records/$outside_task/RECORD.md"
"$bin" show "$outside_task" --json | jq -e --arg dep "$tmp/outside" '.result.unresolved == [$dep]' >/dev/null
rm -rf ".lorebin/records/$outside_task" "$tmp/outside"
"$bin" sync "$outside_task" >/dev/null
"$bin" finish "$("$bin" claim "$first")" >/dev/null
test "$("$bin" list --ready)" = "$second [task] Try it"
"$bin" doctor
printf '%s\n' "- REQUIRES: $second" "- SOURCE: 999999999999" >>".lorebin/records/$first/RECORD.md"
expect_problems --json
jq -e '[.result.findings[] | select(.level=="fix") | .reason] | sort == ["cycle in requires links", "missing target"]' issues >/dev/null

mkdir replacements
"$bin" --root replacements project --init >/dev/null
(
    cd replacements
    task=$("$bin" add "Review retention")
    note=$("$bin" add "Restore a snapshot" --type fact)
    rule=$("$bin" add "Keep ten snapshots" --type rule)
    update=$("$bin" add "Restore and verify" --type fact --supersedes "$note")
    printf -- '- STATUS: APPROVED\n' >>".lorebin/records/$update/RECORD.md"
    "$bin" doctor

    expect_error 2 add "Check retention" --supersedes "$task"
    expect_error 2 add "Change retention" --type fact --supersedes "$rule"
    followup=$("$bin" add "Check retention")
    mixed=$("$bin" add "Change retention" --type fact)
    printf -- '- QUALIFIES: %s+supersedes\n' "$task" >>".lorebin/records/$followup/RECORD.md"
    printf -- '- QUALIFIES: %s+supersedes\n' "$rule" >>".lorebin/records/$mixed/RECORD.md"
    suggestion=$("$bin" add "Keep three backups" --type rule --supersedes "$rule")
    printf -- '- STATUS: SUGGESTED\n' >>".lorebin/records/$suggestion/RECORD.md"
    draft=$("$bin" add "Restore from the cloud" --type fact --supersedes "$update")
    printf -- '- STATUS: Draft\n' >>".lorebin/records/$draft/RECORD.md"
    "$bin" sync >/dev/null
    "$bin" recall --broad snapshots --json | jq -e --arg rule "$rule" --arg update "$update" --arg mixed "$mixed" --arg suggestion "$suggestion" '
        [.result.matches[].record.id] | .[:2] == [$rule, $update] and (.[2:] | sort) == ([$mixed, $suggestion] | sort)' >/dev/null
    "$bin" list --type task --updated --json | jq -e --arg a "$task" --arg b "$followup" '.result | map(.id) | sort == ([$a,$b] | sort)' >/dev/null
    "$bin" list --records --json | jq -e --arg note "$note" '(.result | length) == 5 and all(.result[]; .id != $note)' >/dev/null
    "$bin" show "$note" --json | jq -e --arg update "$update" '.result.superseded_by == [$update]' >/dev/null
    "$bin" show "$rule" --json | jq -e '.result.superseded_by == []' >/dev/null
    "$bin" recall --broad backups --json | jq -e --arg rule "$rule" --arg suggestion "$suggestion" '
        [.result.matches[].record.id] == [$suggestion, $rule]' >/dev/null
    "$bin" recall --broad review --json | jq -e --arg task "$task" --arg followup "$followup" '
        [.result.matches[].record.id] == [$task, $followup]' >/dev/null
    sort >expected <<EOF
.lorebin/records/$followup/RECORD.md:8: The 'qualifies' link expects fact -> fact $task
.lorebin/records/$mixed/RECORD.md:7: The 'qualifies' link expects fact -> fact $rule
.lorebin/records/$suggestion/RECORD.md:6: unapproved record cannot supersede $rule
.lorebin/records/$draft/RECORD.md:6: unapproved record cannot supersede $update
EOF
    expect_problems
    grep -F ".lorebin/records/" issues | sort | cmp - expected
    expect_problems --json
    jq -r '.result.findings[] | select(.level=="fix") | "\(.path):\(.line): \(.reason) \(.target)"' issues | sort | cmp - expected
)

mkdir -p multiple-replacements
(
    cd multiple-replacements
    export XDG_DATA_HOME="$tmp/replacements-data"
    "$bin" project --init >/dev/null
    note=$("$bin" add "Original check" --type fact --slug old-check --file original.zig)
    replacement=$("$bin" add "Current check" --type fact --supersedes "$note")
    other=$("$bin" add "Another check" --type fact --supersedes "$note")
    citation=$("$bin" add "Record citation" --source "$note")
    "$bin" recall --broad --local citation --json | jq -e --arg citation "$citation" --arg a "$replacement" --arg b "$other" '
        [.result.matches[].record.id] | .[0] == $citation and (.[1:] | sort) == ([$a,$b] | sort)' >/dev/null
    "$bin" show old-check --json | jq -e --arg a "$replacement" --arg b "$other" '.result.superseded_by == ([$a,$b] | sort)' >/dev/null
    "$bin" show old-check --brief --json | jq -e --arg a "$replacement" --arg b "$other" '.result.superseded_by == ([$a,$b] | sort)' >/dev/null
    "$bin" recall --broad --titles --local --type fact --file original.zig --json | jq -e --arg a "$replacement" --arg b "$other" '
        [.result.matches[].id] | sort == ([$a,$b] | sort)' >/dev/null
    "$bin" recall --broad --local --type fact --file original.zig --json | jq -e --arg a "$replacement" --arg b "$other" '
        [.result.matches[].record.id] | sort == ([$a,$b] | sort)' >/dev/null
    "$bin" list --records --file original.zig --json | jq -e '.result == []' >/dev/null
    "$bin" list --records --file original.zig --all --json | jq -e --arg id "$note" '.result | map(.id) == [$id]' >/dev/null
    "$bin" recall --similar --local check --json | jq -e --arg a "$replacement" --arg b "$other" '
        [.result[].id] | sort == ([$a,$b] | sort)' >/dev/null
    mv "$XDG_DATA_HOME/lorebin/index.sqlite" ../saved-cache
    mkdir "$XDG_DATA_HOME/lorebin/index.sqlite"
    "$bin" list --records --type fact --json | jq -e --arg a "$replacement" --arg b "$other" '
        [.result[].id] | sort == ([$a,$b] | sort)' >/dev/null
    "$bin" recall --broad --local --type fact --file original.zig --json | jq -e --arg a "$replacement" --arg b "$other" '
        [.result.matches[].record.id] | sort == ([$a,$b] | sort)' >/dev/null
)

mkdir -p removal/project
(
    cd removal
    run_in_checkout() {
        "$bin" --root project "$@"
    }
    run_in_checkout project --init >/dev/null
    project=$(cat project/.lorebin/id)
    task=$(run_in_checkout add "Disposable task" --slug throwaway)
    note=$(run_in_checkout add "Original check" --type fact --slug old-check)
    run_in_checkout sync >/dev/null
    run_in_checkout remove throwaway --dry-run --json >preview
    jq -e --arg task "$task" '.result | .dry_run and (.removed | not) and .id == $task and .references == [] and .attachments == []' preview >/dev/null
    revision=$(jq -er .result.revision preview)
    run_in_checkout edit "$task" --title "Updated task" >/dev/null
    expect_error 5 --root project remove "$task" --revision "$revision"
    test -f "project/.lorebin/records/$task/RECORD.md"
    expect_error 2 --root project remove "$project/$task"
    expect_error 2 --root project remove "$project"
    expect_error 2 --root project remove "$task" --force
    suggestion=$(run_in_checkout add --inbox "Keep suggestion")
    expect_error 2 --root project remove "$suggestion"
    child=$(run_in_checkout add "Check prerequisites" --requires "$task")
    expect_error 2 --root project remove throwaway
    grep -Fq "$child" err
    run_in_checkout edit "$child" --unlink "$task" >/dev/null
    printf '\nSee [this task](../%s/RECORD.md).\n' "$task" >>"project/.lorebin/records/$child/RECORD.md"
    printf 'See %s/%s\n' "$project" "$task" >project/notes.md
    printf 'Keep this file.\n' >"project/.lorebin/records/$task/evidence.txt"
    code=0
    run_in_checkout remove "$task" --dry-run --json >preview || code=$?
    test "$code" = 2
    jq -e --arg child "$child" '.result | .attachments == ["evidence.txt"] and [.references[].id] == [$child,null] and .references[1].path == "notes.md"' preview >/dev/null
    test "$(run_in_checkout remove "$child")" = "$child"
    expect_error 2 --root project remove throwaway
    grep -Fq notes.md err
    test -f "project/.lorebin/records/$task/evidence.txt"
    printf 'See p-0000000000000000/%s\n' "$task" >project/notes.md
    mkdir "project/.lorebin/records/$note/scripts"
    printf '#!/bin/sh\ncat ../../%s/evidence.txt\n' "$task" >"project/.lorebin/records/$note/scripts/plot.sh"
    printf '%s\n' "$task" >"project/.lorebin/records/$task/own.txt"
    code=0
    run_in_checkout remove "$task" --dry-run --json >preview || code=$?
    test "$code" = 2
    jq -e --arg path ".lorebin/records/$note/scripts/plot.sh" '.result.references == [{id:null,path:$path,line:2}]' preview >/dev/null
    run_in_checkout show "$task" --references --json | jq -e --arg path ".lorebin/records/$note/scripts/plot.sh" '
        [.result[] | select(.path == $path)] | length == 1' >/dev/null
    expect_error 2 --root project remove "$task"
    grep -Fq scripts/plot.sh err
    rm -r "project/.lorebin/records/$note/scripts" "project/.lorebin/records/$task/own.txt"
    mkdir "project/.lorebin/records/$task/runs"
    printf 'Passed.\n' >"project/.lorebin/records/$task/runs/log.txt"
    run_in_checkout remove "$task" --dry-run >preview
    grep -Fq evidence.txt preview
    grep -Fq runs preview
    test -f "project/.lorebin/records/$task/runs/log.txt"
    revision=$(run_in_checkout show "$task" --json | jq -er .result.record.revision)
    run_in_checkout remove throwaway --revision "$revision" --json | jq -e --arg id "$task" '
        .result | .removed and .id == $id and (.attachments | sort) == ["evidence.txt","runs"]' >/dev/null
    test ! -e "project/.lorebin/records/$task"
    expect_error 3 --root project remove "$task"
    expect_error 3 --root project show throwaway
    run_in_checkout recall --broad --local Updated --json | jq -e '.result.matches == []' >/dev/null
    test "$(run_in_checkout sync)" = "Already up to date."

    citation=$(run_in_checkout add "Record citation" --source "$project/$note")
    expect_error 2 --root project remove "$note"
    grep -Fq "$citation" err
    test "$(run_in_checkout remove "$citation")" = "$citation"
    replacement=$(run_in_checkout add "Current check" --type fact --supersedes "$note")
    expect_error 2 --root project remove old-check
    expect_error 2 --root project remove "$replacement"
    grep -Fq "lorebin edit $replacement --unlink $note" err
    code=0
    run_in_checkout --read-only remove "$replacement" --dry-run --json >preview || code=$?
    test "$code" = 2
    jq -e --arg note "$note" '.result | (.removed | not) and .replaces == [$note] and .references == [] and .attachments == []' preview >/dev/null
    test "$(run_in_checkout list --records --type fact --quiet)" = "$replacement"
    run_in_checkout edit "$replacement" --unlink "$note" >/dev/null
    test "$(run_in_checkout list --records --type fact --quiet | wc -l | tr -d ' ')" = 2
    test "$(run_in_checkout remove "$(printf '%.10s' "$replacement")")" = "$replacement"
    test "$(run_in_checkout list --records --type fact --json | jq -r '.result[].id')" = "$note"
    sed 's/SLUG: old-check/SLUG: renamed/' "project/.lorebin/records/$note/RECORD.md" >edited
    mv edited "project/.lorebin/records/$note/RECORD.md"
    expect_error 4 --root project remove old-check
    run_in_checkout sync "$note" >/dev/null
    test "$(run_in_checkout remove renamed)" = "$note"
    test -z "$(run_in_checkout list --records --all)"
    test ! -e project/.lorebin/cache/index.pending
    run_in_checkout doctor
)

mkdir snapshots
"$bin" --root snapshots project --init >/dev/null
(
    cd snapshots
    original=$("$bin" add "Original marker")
    record=".lorebin/records/$original/RECORD.md"
    expect_error 2 sync "$(printf '%.6s' "$original")"
    expect_error 2 sync ../outside
    test ! -e .lorebin/cache
    test "$("$bin" sync)" = "1 added, 0 updated, 0 removed."
    test "$("$bin" sync)" = "Already up to date."
    test "$("$bin" list --type task)" = "$original [task] Original marker"
    printf '# External marker\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n- FILES: external.zig\n' | write_fixture "$record"
    saved=$("$bin" add "Separate task" --file saved.zig)
    "$bin" list --ready | grep -Fxq "$saved [task] Separate task"
    "$bin" recall --broad --file saved.zig | grep -q "$saved"
    echo 'Found beryllium.' | "$bin" edit "$saved" --append Findings --stdin >/dev/null
    "$bin" recall --broad beryllium | grep -q "$saved"
    "$bin" finish "$("$bin" claim "$saved")" >/dev/null
    test "$("$bin" list --records --type task)" = "$saved [task] Separate task"
    test "$("$bin" list --ready)" = "$original [task] Original marker"
    "$bin" recall --broad original | grep -q "$original"
    "$bin" recall --broad beryllium --json | jq -e --arg id "$saved" '
        .result.matches[0].record | .id == $id and .status == "CLOSED"' >/dev/null
    test -z "$("$bin" recall --broad --file external.zig)"
    "$bin" sync --json | jq -e '.version == 4 and .result == {"added":0,"updated":1,"removed":0}' >/dev/null
    "$bin" recall --broad --file external.zig | grep -q "$original"
    test -z "$("$bin" recall --broad original)"
    printf '# Broken\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n' >"$record"
    expect_error 2 sync --json
    "$bin" list --ready | grep -q "External marker"
    "$bin" recall --broad external | grep -q "$original"
    printf '# Edited marker\n\n- TYPE: task\n- CREATED: 2000-01-01T00:00:00.000Z\n- STATUS: OPEN\n- REQUIRES: %s\n' "$saved" | write_fixture "$record"
    "$bin" sync "$original" >/dev/null
    test "$("$bin" list --ready)" = "$original [task] Edited marker"
    "$bin" recall --broad edited | grep -q "$original"
    dep=".lorebin/records/$saved/RECORD.md"
    printf '# Reopened\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n' | write_fixture "$dep"
    test "$("$bin" list --ready)" = "$original [task] Edited marker"
    "$bin" sync "$saved" >/dev/null
    test "$("$bin" list --ready)" = "$saved [task] Reopened"
    "$bin" finish "$("$bin" claim "$saved")" >/dev/null
    test "$("$bin" list --ready)" = "$original [task] Edited marker"
    printf '# Evidence\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: CLOSED\n' | write_fixture "$dep"
    "$bin" sync "$saved" >/dev/null
    test -z "$("$bin" list --ready)"
    rm "$dep"
    added=.lorebin/records/000000000000
    mkdir "$added"
    printf '# Arrival\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n' | write_fixture "$added/RECORD.md"
    printf '\n## Findings\n\nRevised text.\n' >>"$record"
    "$bin" sync --json | jq -e '.result == {"added":1,"updated":1,"removed":1}' >/dev/null
    test "$("$bin" list --records --type fact)" = "000000000000 [fact] Arrival"
    touch "$record"
    test "$("$bin" sync)" = "Already up to date."
    rm "$added/RECORD.md"
    "$bin" sync 000000000000 >/dev/null
    test -z "$("$bin" list --ready)"
    rm "$XDG_DATA_HOME/lorebin/index.sqlite"
    "$bin" list --type task | grep -q "$original"
    "$bin" recall --broad edited | grep -q "$original"
    mv .lorebin/records removed
    "$bin" recall --broad marker | grep -q "$original"
    "$bin" sync >/dev/null
    test -z "$("$bin" recall --broad marker)"
    mv removed .lorebin/records
    echo corrupt >"$XDG_DATA_HOME/lorebin/index.sqlite"
    recovered=$("$bin" add "Recoverable write" 2>err)
    grep -q "$recovered.*lorebin sync" err
    "$bin" show "$recovered" | grep -q 'Recoverable write'
    test "$(cat "$XDG_DATA_HOME/lorebin/index.sqlite")" = corrupt
    test "$("$bin" sync)" = "2 added, 0 updated, 0 removed."
    "$bin" recall --broad recoverable | grep -q "$recovered"
    "$bin" recall --broad edited | grep -q "$original"
    rm -f "$XDG_DATA_HOME/lorebin/index.sqlite"
    mkdir "$XDG_DATA_HOME/lorebin/index.sqlite"
    expect_error 1 sync
    "$bin" list --type task --reverse --limit 1 --json | jq -e --arg id "$original" '.result | map(.id) == [$id]' >/dev/null
    "$bin" list --type task --json | jq -e --arg a "$original" --arg b "$recovered" '
        .result | map(.id) == [$b,$a] and (.[0].created > .[1].created)' >/dev/null
    test "$("$bin" list --ready)" = "$recovered [task] Recoverable write"
    rmdir "$XDG_DATA_HOME/lorebin/index.sqlite"
)

mkdir targeted
"$bin" --root targeted project --init >/dev/null
(
    cd targeted
    one=$("$bin" add "First entry")
    two=$("$bin" add "Second entry")
    three=$("$bin" add "Third entry")
    test "$("$bin" sync "$one")" = "3 added, 0 updated, 0 removed."
    "$bin" recall --broad second | grep -q "$two"
    first=".lorebin/records/$one/RECORD.md"
    second=".lorebin/records/$two/RECORD.md"
    third=".lorebin/records/$three/RECORD.md"
    added=000000000000
    mkdir ".lorebin/records/$added"
    printf '# Arrival\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n' | write_fixture ".lorebin/records/$added/RECORD.md"
    printf '# Replacement\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n- SLUG: amended\n- TAGS: fresh\n' | write_fixture "$first"
    printf '# Broken\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n' >"$second"
    rm "$third"
    expect_error 2 sync "$one" bad-id
    expect_error 2 sync "$one" "$added" "$two"
    expect_error 3 show amended
    "$bin" show "$one" --full | grep -Fxq '# Replacement'
    "$bin" recall --broad first | grep -q "$one"
    test -z "$("$bin" recall --broad arrival)"
    "$bin" sync "$three" "$one" "$added" "$one" --json | jq -e '
        .result == {"added":1,"updated":1,"removed":1}' >/dev/null
    test "$("$bin" sync "$added" "$one" "$three")" = "Already up to date."
    "$bin" show amended --json | jq -e --arg id "$one" '.result.record.id == $id' >/dev/null
    "$bin" recall --broad --tag fresh replacement | grep -q "$one"
    "$bin" recall --broad second | grep -q "$two"
    "$bin" recall --broad arrival | grep -q "$added"
    test -z "$("$bin" recall --broad third)"
    expect_error 2 sync
    printf '# Repaired\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n' | write_fixture "$second"
    test "$("$bin" sync)" = "0 added, 1 updated, 0 removed."
    printf '# Ignored target\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n' >outside
    ln -s "$(pwd)/outside" "$third"
    test "$("$bin" sync "$three")" = "Already up to date."
    test -z "$("$bin" recall --broad ignored)"
)

mkdir reports
(
    cd reports
    export XDG_DATA_HOME="$tmp/query-data"
    "$bin" project --init >/dev/null
    expect_error 1 query 'SELECT * FROM records'
    grep -q 'lorebin sync' err
    test ! -e .lorebin/cache
    id=$("$bin" add "Copper relay" --tag tools --file src/a.zig)
    expect_error 1 query 'SELECT * FROM records'
    test ! -e .lorebin/cache
    "$bin" sync >/dev/null
    cp "$XDG_DATA_HOME/lorebin/index.sqlite" before
    printf '# Edited\n\n- TYPE: fact\n- CREATED: 2026-12-01T00:00:00.000Z\n' | write_fixture ".lorebin/records/$id/RECORD.md"
    "$bin" query "SELECT char(9) || title || char(10) AS title, path, verified FROM records JOIN files USING(doc)" >out
    printf 'title\tpath\tverified\n\\tCopper relay\\n\tsrc/a.zig\tNULL\n' | cmp - out
    "$bin" query --stdin --json <<'EOF' >out
WITH hits AS (SELECT rowid AS doc FROM docs WHERE docs MATCH 'copper')
SELECT id, tag FROM hits JOIN records USING(doc) JOIN tags USING(doc);
EOF
    jq -e --arg id "$id" '.version == 4 and .result == {columns:["id","tag"],rows:[[$id,"tools"]]}' out >/dev/null
    "$bin" query --json "SELECT 1 AS n, 2.5 AS n, NULL AS missing, 'a;b' AS s, X'00FF' AS bytes;" |
        jq -e --arg bytes "X'00FF'" '.result == {columns:["n","n","missing","s","bytes"],rows:[[1,2.5,null,"a;b",$bytes]]}' >/dev/null
    "$bin" query "SELECT id FROM records WHERE 0" --json |
        jq -e '.result == {columns:["id"],rows:[]}' >/dev/null
    "$bin" query 'PRAGMA table_info(records)' --json | jq -e '.result.rows | any(.[1] == "title")' >/dev/null
    "$bin" query "PRAGMA query_only" --json | jq -e '.result.rows == [[1]]' >/dev/null
    expect_error 2 query
    expect_error 2 query --stdin "SELECT 1"
    expect_error 2 query ' ; '
    expect_error 2 query 'SELECT 1; SELECT 2'
    expect_error 2 query 'SELECT 1; DELETE FROM records'
    printf 'SELECT 1\000; SELECT 2' | expect_error 2 query --stdin
    expect_error 2 query 'SELECT * FROM checkouts' --json
    grep -q 'no such table: checkouts' err
    expect_error 2 query "SELECT 1 UNION ALL SELECT json('invalid')" --json
    for statement in \
        "WITH t AS (SELECT 1) UPDATE records SET title = 'changed' RETURNING id" \
        'CREATE TEMP TABLE t(x)' \
        'PRAGMA user_version = 0' \
        'PRAGMA writable_schema = ON' \
        'BEGIN' \
        "ATTACH DATABASE 'other.sqlite' AS other" \
        "VACUUM INTO 'copy.sqlite'"
    do
        expect_error 2 query "$statement" --json
        grep -q 'read-only' err
    done
    test ! -e other.sqlite
    test ! -e copy.sqlite
    cmp before "$XDG_DATA_HOME/lorebin/index.sqlite"
    "$bin" sync >/dev/null
    "$bin" query 'SELECT title FROM records' | grep -qx Edited
    echo corrupt >"$XDG_DATA_HOME/lorebin/index.sqlite"
    expect_error 1 query 'SELECT * FROM records'
    test "$(cat "$XDG_DATA_HOME/lorebin/index.sqlite")" = corrupt
)

mkdir duplicates
(
    cd duplicates
    export XDG_DATA_HOME="$tmp/duplicate-data"
    "$bin" project --init >/dev/null
    first=$("$bin" add --unique "Fix cache corruption" --file src/cache)
    test "${#first}" = 12
    expect_error 4 add --unique "FIX CACHE CORRUPTION" --edit
    grep -Fxq "$first [task] Fix cache corruption" err
    expect_error 4 add --unique "Repair cache corruption" --file src/cache
    grep -Fxq "$first [task] Fix cache corruption" err
    test "$("$bin" list --type task --json | jq '.result | length')" = 1
    "$bin" finish "$("$bin" claim "$first")" >/dev/null
    code=0
    "$bin" add --unique "Fix cache corruption" --json >matches 2>err || code=$?
    test "$code" = 4
    jq -e '.error.code == "PossibleDuplicate" and .error.exit_code == 4' err >/dev/null
    jq -e --arg id "$first" '.result.duplicates == [{id:$id,title:"Fix cache corruption"}]' matches >/dev/null
    "$bin" add --unique "Repair cache corruption" --file other >/dev/null
    "$bin" add --unique "Improve cache tests" --file src/cache >/dev/null
    "$bin" add --unique "Fix cache corruption" --type fact >/dev/null
    "$bin" add "Fix cache corruption" >/dev/null
    pending=$("$bin" add --inbox --unique "Compare backup directories")
    expect_error 4 add --unique "Compare backup directories"
    grep -Fq "$pending" err
    expect_error 4 add --inbox --unique "Fix cache corruption"
    expect_error 2 add --to "$(cat .lorebin/id)" --unique "Bad"
    "$bin" dismiss "$pending" >/dev/null
    "$bin" add --unique "Compare backup directories" >/dev/null
    "$bin" add "Repair cache corruption" --file src/cache >/dev/null
    "$bin" add "Review cache corruption" --file src/cache >/dev/null
    exact=$("$bin" add "Check cache corruption")
    code=0
    "$bin" add --unique "Check cache corruption" --file src/cache --json >matches || code=$?
    test "$code" = 4
    jq -e --arg id "$exact" '.result.duplicates | length == 3 and .[0].id == $id' matches >/dev/null
)

mkdir similar
"$bin" --root similar project --init >/dev/null
(
    cd similar
    title=$("$bin" add "Copper relay")
    both=$("$bin" add "Copper relay" --file first --file second --file first 2>err)
    test ! -s err
    blocked=$("$bin" add "Check wiring" --file second --requires "$title")
    "$bin" add "Relays" >/dev/null
    linked=$("$bin" add "Manual" --source "$both")
    echo "Beryllium" | "$bin" edit "$linked" --append Findings --stdin >/dev/null
    "$bin" add "Copper relay" --type fact --file first >/dev/null
    closed=$("$bin" add "Copper relay" --file second)
    "$bin" finish "$("$bin" claim "$closed")" >/dev/null
    test ! -e .lorebin/cache
    "$bin" recall --similar "Copper relay" --file first --file second --json >matches 2>err
    test ! -s err
    jq -e --arg both "$both" --arg blocked "$blocked" --arg title "$title" --arg closed "$closed" '
        .result | any(.id == $title) and any(.id == $closed and .status == "CLOSED")
        and any(.type == "fact") and any(.id == $blocked and .reasons == ["file second"])
        and any(.id == $both and .reasons == ["term Copper (title)", "term relay (title)", "file first", "file second"])' matches >/dev/null
    "$bin" recall --similar "Copper relay" --type task --file first --file second --limit 2 --json | jq -e '
        .result | length == 2 and all(.type == "task" and .scope == "record")' >/dev/null
    "$bin" recall --similar "Copper relay" --file first --file second >matches
    grep -Fxq "  Matched       term Copper (title), term relay (title), file first, file second" matches
    grep -Fxq "$closed [closed task] Copper relay" matches
    "$bin" recall --similar --id "$both" --json | jq -e --arg id "$both" '.result | length > 0 and all(.id != $id)' >/dev/null
    test -z "$("$bin" recall --similar "Beryllium")"
    "$bin" list --all --json | jq -e '.result | .counts.tasks == 5 and .counts.records == 2' >/dev/null
    printf '# Glacier\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n' | write_fixture ".lorebin/records/$linked/RECORD.md"
    test -z "$("$bin" recall --similar "Glacier")"
    "$bin" sync "$linked" >/dev/null
    "$bin" recall --similar "Glacier" --json | jq -e --arg id "$linked" '.result | map(.id) == [$id]' >/dev/null
    printf '# Broken\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n' >".lorebin/records/$linked/RECORD.md"
    expect_error 2 sync "$linked"
    "$bin" recall --similar "Glacier" | grep -q "$linked"
)

mkdir similar-inbox
(
    cd similar-inbox
    export XDG_DATA_HOME="$tmp/similar-inbox-data"
    mkdir peer
    "$bin" project --init >/dev/null
    "$bin" --root peer project --init >/dev/null
    here=$(cat .lorebin/id)
    peer=$(cat peer/.lorebin/id)
    "$bin" project --connect "$peer" >/dev/null
    "$bin" --root peer project --connect "$here" >/dev/null
    evidence=$("$bin" --root peer add "Evidence")
    incoming=$(echo "Check both." | "$bin" --root peer add --to "$here" "Copper relay" --source "$evidence" --stdin)
    other=$("$bin" add --inbox "Check wiring" --file second --file second)
    both=$("$bin" add --inbox "Copper" --type fact --file first)
    "$bin" add --inbox "Copper mine" >/dev/null
    echo "Quartz" | "$bin" add --inbox "Unrelated" --stdin >/dev/null
    dismissed=$("$bin" add --inbox "Copper relay" --file second)
    "$bin" dismiss "$dismissed" >/dev/null
    previous=$("$bin" add --inbox "Copper relay" --type fact --file second)
    accepted=$("$bin" accept "$previous")
    local_source=$("$bin" add "Evidence")
    echo "Try again." | "$bin" add --to "$peer" "Quartz" --source "$local_source" --stdin >/dev/null
    "$bin" recall --similar "Copper relay" --file first --file second --file first --json >matches 2>err
    test ! -s err
    jq -e --arg a "$both" --arg b "$other" --arg c "$incoming" --arg dismissed "$dismissed" --arg accepted "$accepted" '
        .result | all(.id != $dismissed) and any(.scope == "record" and .id == $accepted) and
        (map(select(.scope == "inbox")) | map(.id)[:3] == [$a,$b,$c]
        and .[0].reasons == ["term Copper (title)", "file first"]
        and .[1].reasons == ["file second"]
        and .[2].reasons == ["term Copper (title)", "term relay (title)"])' matches >/dev/null
    "$bin" recall --similar "Copper relay" --file second >matches
    grep -Fxq "$incoming [pending task] Copper relay" matches
    grep -Fxq "  From          peer ($peer)" matches
    "$bin" recall --similar "Quartz" --json | jq -e '.result == []' >/dev/null
    touch unavailable
    XDG_DATA_HOME="$PWD/unavailable" "$bin" recall --similar "Copper relay" --json >matches 2>err
    jq -e '.incomplete and (.result | length > 0 and all(.scope == "record"))' matches >/dev/null
    test -s err
)

mkdir similar-worktrees
(
    cd similar-worktrees
    export XDG_DATA_HOME="$tmp/similar-worktrees-data"
    git init -q -b trunk a
    "$bin" --root a project --init >/dev/null
    here=$(cat a/.lorebin/id)
    shared=$("$bin" --root a add "Cobalt relay" --file src/wire)
    git -C a add .lorebin
    git -C a -c user.name=Tester -c user.email=test@example.org -c commit.gpgsign=false commit -qm "Share task"
    git -C a worktree add -q -b topic ../b
    pending=$("$bin" --root a add --inbox "Duplicate writes" --file src/cache)
    "$bin" --root b recall --similar "Duplicate writes" --json | jq -e --arg id "$pending" '
        (.incomplete | not) and (.result | length == 1 and .[0].id == $id and .[0].scope == "inbox")' >/dev/null
    "$bin" --root b recall --similar --id "$pending" --json | jq -e '.result == []' >/dev/null
    accepted=$("$bin" --root a accept "$pending")
    "$bin" --root b recall --similar "Duplicate writes" --local --json | jq -e '.result == []' >/dev/null
    "$bin" --root b recall --similar "Duplicate writes" --json | jq -e --arg id "$accepted" --arg root "$(realpath a)" '
        .result | length == 1 and .[0].id == $id and .[0].scope == "record"
        and .[0].revisions[0].locations == [{root: $root, branch: "trunk"}]' >/dev/null
    "$bin" --root b recall --broad "Duplicate writes" --global --json | jq -e '.result.matches == []' >/dev/null
    "$bin" --root b recall --similar Cobalt --worktrees --limit 1 --json | jq -e --arg id "$shared" '
        .result | length == 1 and .[0].id == $id and (.[0].revisions | length == 1)
        and ([.[0].revisions[0].locations[].branch] | sort == ["topic","trunk"])' >/dev/null
    "$bin" --root a edit "$shared" --title "Completed" --remove-file src/wire >/dev/null
    "$bin" --root a finish "$("$bin" --root a claim "$shared")" >/dev/null
    git -C b switch -q -c other
    "$bin" --root b recall --similar Cobalt --limit 1 --json | jq -e '
        .result[0].revisions | length == 2 and any(.status == "OPEN" and .locations[0].branch == "other")
        and any(.title == "Completed" and .status == "CLOSED" and .reasons == [] and .locations[0].branch == "trunk")' >/dev/null
    "$bin" --root a recall --similar Cobalt --limit 1 >matches
    test "$(grep -c '^  Revision  ' matches)" = 2
    grep -Eq '^  Status +OPEN$' matches
    grep -Eq '^  Status +CLOSED$' matches
    "$bin" --root a recall --similar Completed --file src/wire --limit 1 --json | jq -e '
        .result[0] | .title == "Cobalt relay" and .reasons == ["file src/wire"]
        and (.revisions | map(.status) == ["OPEN","CLOSED"] and all(.reasons | length == 1))' >/dev/null
    unrelated=$("$bin" --root b add "Unrelated" --file src/cache --publish)
    "$bin" --root b recall --similar --id "$unrelated" --json | jq -e --arg id "$accepted" '
        .result | length == 1 and .[0].id == $id and .[0].reasons == ["file src/cache"]' >/dev/null
    git clone -q a fork
    peer=$("$bin" --root fork project --fork --json | jq -r .result.id)
    "$bin" --root fork finish "$("$bin" --root fork claim "$shared")" >/dev/null
    "$bin" --root fork add --inbox "Cobalt private" >/dev/null
    "$bin" --root b add --inbox "Cobalt local" >/dev/null
    "$bin" --root b project --connect "$peer" >/dev/null
    "$bin" --root b recall --similar Cobalt --worktrees --json | jq -e '.result | length == 2 and all(.project.local)' >/dev/null
    "$bin" --root b project --scope connected >/dev/null
    "$bin" --root b recall --similar Cobalt --json | jq -e --arg here "$here" --arg peer "$peer" --arg id "$shared" '
        .result | length == 3 and (map(select(.scope == "inbox")) | map(.project.id) == [$here])
        and (map(select(.id == $id)) | map(.project.id) == [$here,$peer])
        and any(.project.id == $peer and .status == "CLOSED")' >/dev/null
    "$bin" --root b recall --similar --id "$shared" --project "$peer" --project "$peer" --json | jq -e --arg id "$shared" '
        .result | length == 1 and .[0].id == $id and .[0].project.local == false' >/dev/null
    "$bin" --root b recall --similar --id "$peer/$shared" --json | jq -e '.result == []' >/dev/null
    "$bin" --root b recall --similar --id "$peer/$shared" --local --json | jq -e --arg id "$shared" '
        .result | any(.id == $id and .project.local and .status == "OPEN")' >/dev/null
    "$bin" --root b project --scope local >/dev/null
    "$bin" --root b recall --similar Cobalt --json | jq -e '.result | length == 2 and all(.project.local)
        and any(.revisions | length == 2)' >/dev/null
    "$bin" --root b recall --similar Cobalt --project "$here" --project "$peer" --json | jq -e '.result | length == 3' >/dev/null
    "$bin" recall --similar Cobalt --project "$peer" --json | jq -e '.result | length == 1 and .[0].scope == "record"' >/dev/null
    expect_error 2 --root b recall --similar Cobalt --connected --project "$here"
    expect_error 2 --root b show "$shared" --worktrees
    expect_error 2 --root b recall --broad Cobalt --worktrees
    cp -R fork alternate
    "$bin" --root alternate project >/dev/null
    "$bin" --root b recall --similar Cobalt --connected --json >matches 2>err
    jq -e --arg peer "$peer" '.incomplete and .skipped[0].project == $peer and .skipped[0].reason == "Ambiguous"
        and (.result | length == 2 and all(.project.local))' matches >/dev/null
    "$bin" project --prefer alternate >/dev/null
    "$bin" --root b recall --similar Cobalt --connected --json | jq -e --arg path "$(realpath alternate)" '
        (.incomplete | not) and (.result | any(.revisions[].locations[].root == $path))' >/dev/null
    mv alternate offline
    "$bin" --root b recall --similar Cobalt --global --json >matches 2>err
    jq -e --arg peer "$peer" '.incomplete and .skipped[0].project == $peer and (.result | all(.project.local))' matches >/dev/null
    original=$(realpath b)
    mv b missing
    "$bin" --root a recall --similar Cobalt --worktrees --json >matches 2>err
    jq -e --arg path "$original" '.incomplete and .skipped[0].root == $path' matches >/dev/null
    grep -q 'Incomplete results' err
    "$bin" --root a recall --similar Cobalt --local --json | jq -e '(.incomplete | not) and .skipped == []' >/dev/null
)

mkdir budget
"$bin" --root budget project --init >/dev/null
(
    cd budget
    found=$("$bin" add "Find the cause of the failure" --file src/main.zig)
    echo 'An early observation.' | "$bin" edit "$found" --append Findings --stdin >/dev/null
    echo 'The cache was stale.' | "$bin" edit "$found" --append Resolution --stdin >/dev/null
    "$bin" recall --broad stale --file src/main.zig --max-bytes 32 --json | jq -e '
        .result | .omitted == 1 and [.matches[].passages[].text] == ["The cache was stale."]' >/dev/null
    "$bin" recall --broad stale --file src/main.zig --max-bytes 80 --json | jq -e '
        .result | .omitted == 0
        and [.matches[].passages[].text] == ["An early observation.", "The cache was stale."]' >/dev/null
)

mkdir lines
"$bin" --root lines project --init >/dev/null
mkdir -p lines/.lorebin/records/000000000000
(
    cd lines
    record=.lorebin/records/000000000000/RECORD.md
    printf '\r\n# Copper\r\n\r\n- TYPE: fact\r\n- CREATED: 2026-12-01T00:00:00.000Z\r\n' | write_fixture "$record"
    "$bin" recall --broad copper --json | jq -e '
        .result.matches[0].passages == [{"heading":"","text":"Copper","line":2}]' >/dev/null
    printf '\r\n## Findings\r\n\r\nCopper.\r\n\r\n```\r\nOne\r\n\r\nTwo\r\n```\r\n\r\nCopper.' >>"$record"
    "$bin" sync 000000000000 >/dev/null
    "$bin" recall --broad copper --json >before
    jq -e '.result.matches[0].passages | map(.line) == [10,12,18]
        and map(.text) == ["Copper.","```\r\nOne\r\n\r\nTwo\r\n```","Copper."]' before >/dev/null
    { printf '\n'; cat "$record"; } >edited
    mv edited "$record"
    "$bin" recall --broad copper --json | cmp - before
    "$bin" sync >/dev/null
    "$bin" recall --broad copper --json | jq -e '
        [.result.matches[0].passages[].line] == [11,13,19]' >/dev/null
)

mkdir retrieval
"$bin" --root retrieval project --init >/dev/null
(
    cd retrieval
    title=$("$bin" add "Checksum error" --file src/a.zig --tag releases)
    tagged=$("$bin" add "Validate downloads" --tag checksum)
    symptoms=$("$bin" add "Bug report")
    echo 'The checksum differs.' | "$bin" edit "$symptoms" --append Symptoms --stdin >/dev/null
    stem=$("$bin" add "Archive checksums")
    prose=$("$bin" add "Verify checksums" --file src/b.zig)
    echo 'Check the checksum.' | "$bin" edit "$prose" --append Guide --stdin >/dev/null
    related=$("$bin" add "Archive script" --file src/a.zig --tag releases)
    echo 'Verify the checksum.' | "$bin" edit "$related" --append Guide --stdin >/dev/null
    "$bin" add "Unrelated" --tag releases --file src/a.zig >/dev/null
    "$bin" recall --broad "why is the checksum" --json | jq -e --arg a "$title" --arg b "$tagged" \
        --arg c "$symptoms" --arg d "$related" --arg e "$prose" --arg f "$stem" '
        .result.matches | map(.record.id) == [$a,$b,$c,$d,$e,$f]
        and .[4].reasons == ["term checksum (body)"]
        and (.[3].reasons | any(startswith("shared tag releases with ")))
        and (.[3].reasons | any(startswith("shared file src/a.zig with ")))' >/dev/null
    "$bin" recall --broad checksum --file src/b.zig --json |
        jq -e --arg id "$prose" '.result.matches[0].record.id == $id' >/dev/null
    "$bin" recall --broad "$title" --file src/b.zig --json |
        jq -e --arg id "$title" '.result.matches[0].record.id == $id' >/dev/null
    test -z "$("$bin" recall --broad 'why is the glacier melting?')"

    parser=$("$bin" add "Inspect the parser")
    echo 'Earlier finding.' | "$bin" edit "$parser" --append Findings --stdin >/dev/null
    printf 'Retries failed.\n\nUse HTTPServer, dependency_list and write-buffer.\n' |
        "$bin" edit "$parser" --append Details --stdin >/dev/null
    audit=$("$bin" add "Dependency audit")
    for query in http_server httpserver dependencyList writeBuffer; do
        "$bin" recall --broad "$query" --json | jq -e --arg id "$parser" '
            .result.matches | map(.record.id) == [$id] and
            (.[0].passages | any(.text | contains("HTTPServer")))' >/dev/null
    done
    "$bin" recall --broad "audit dependencyList" --json | jq -e --arg id "$audit" '
        .result.matches[] | select(.record.id == $id) | .reasons == ["term audit (title)"]' >/dev/null
    printf 'A server.\n\nHTTPServer.\n' | "$bin" edit "$parser" --append Details --stdin >/dev/null
    "$bin" recall --broad HTTPServer --max-bytes 18 --json | jq -e '
        [.result.matches[].passages[].text] == ["HTTPServer."]' >/dev/null
    "$bin" recall --broad retry --max-bytes 24 --json | jq -e '
        .result | .omitted == 1 and [.matches[].passages[].text] == ["Retries failed."]
        and (.matches[0].reasons | any(startswith("stem retry -> Retries")))' >/dev/null
    "$bin" recall --broad retry --json >before
    mv "$XDG_DATA_HOME/lorebin/index.sqlite" old-cache
    "$bin" recall --broad retry --json | cmp - before
)

mkdir -p repo/.lorebin repo/nested/.lorebin
(
    cd repo
    git init -q
    echo 'scratch/' >.gitignore
    for dir in . nested; do
        mkdir "$dir/scratch" "$dir/src"
        echo '// TODO: Local scratch example' >"$dir/scratch/demo.zig"
        echo '// TODO: Visible example' >"$dir/src/visible.zig"
    done
    cp scratch/demo.zig ../ignored.orig
    expect_error 2 todo --apply
    cmp scratch/demo.zig ../ignored.orig
    cmp nested/scratch/demo.zig ../ignored.orig
    cmp src/visible.zig nested/src/visible.zig
)

mkdir zenv
"$bin" --root zenv project --init >/dev/null
mkdir -p zenv/.lorebin/records/r3nw8v2bk5ft zenv/.lorebin/records/k7mx4p9q2v8d
cat >zenv/.lorebin/records/r3nw8v2bk5ft/RECORD.md <<'EOF2'
# uv reinstalls module-provided packages pulled in as transitive dependencies

- TYPE: task
- CREATED: 2026-10-30T00:00:00.000Z
- STATUS: CLOSED
- ACTION: {"id":"r3nw8v2bk5ft","action":"create","statement":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","created":{"at":"2026-10-30T00:00:00.000Z","actor":"tester"}}
- ACTION: {"id":"closed","action":"close","statement":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","created":{"at":"2026-10-30T00:00:00.000Z","actor":"tester"},"data":{"result":"unknown"}}
- FILES: src/envbuild.zig
- TAGS: uv, modules, torch
- VERIFIED: 2026-10-30

## Attempts

Pin the torch version supplied by EasyBuild.

## Findings (checked 2026-10-30)

Pinning failed on JURECA because the index lacked torch 2.9.1+cu128.

## Resolution (2026-10-30)

The resolver used local metadata-only wheels for module packages.
EOF2
write_fixture zenv/.lorebin/records/k7mx4p9q2v8d/RECORD.md <<'EOF2'
# Check whether the package index has the module's exact version

- TYPE: fact
- CREATED: 2026-12-11T00:00:00.000Z
- SOURCE: r3nw8v2bk5ft
- FILES: src/envbuild.zig
- TAGS: uv, modules, EasyBuild
- VERIFIED: 2026-10-30

On JURECA, the PyTorch module reported `2.9.1+cu128`. The package index did not offer that exact version, so pinning it failed.

Before relying on a version constraint, check whether the resolver can find that build. The source task describes the local wheel workaround and its tests.
EOF2
cd zenv
mkdir tasks
task=r3nw8v2bk5ft
echo "unrelated $task" >tasks/legacy
echo unrelated >.lorebin/records/$task/log.txt
ln -s "$tmp/tasks" .lorebin/records/001234567890
mkdir .lorebin/records/001234567891
ln -s "$tmp/tasks/legacy" .lorebin/records/001234567891/RECORD.md
expect_error 3 show 001234567890
expect_error 3 show 001234567891
test -z "$("$bin" recall --broad unrelated)"
"$bin" recall --broad 'uv reinstalls torch' --json >"$tmp/before"
jq -e --arg id "$task" '.result.matches[0] | .record.id == $id and (.passages | length > 1)' "$tmp/before" >/dev/null
echo 'external change' >>.lorebin/records/$task/RECORD.md
"$bin" sync "$task" >/dev/null
"$bin" recall --broad external | grep -q "$task"
echo corrupt >"$XDG_DATA_HOME/lorebin/index.sqlite"
"$bin" show "$task" >/dev/null
"$bin" recall --broad external 2>err | grep -q "$task"
test ! -s err
chmod 444 "$XDG_DATA_HOME/lorebin/index.sqlite"
chmod 555 "$XDG_DATA_HOME/lorebin"
"$bin" query 'SELECT id FROM records ORDER BY created, id' --json |
    jq -e --arg id "$task" '.result.rows == [[$id],["k7mx4p9q2v8d"]]' >/dev/null
"$bin" recall --broad reinstall --json | jq -e --arg id "$task" '
    .result.matches | map(.record.id) == [$id, "k7mx4p9q2v8d"]
    and (.[0].reasons | any(. == "stem reinstall -> reinstalls (title)"))
    and (.[1].reasons | any(. == ("SOURCE " + $id)))' >/dev/null
"$bin" recall --broad '2.9.1+cu128' --full | grep -q 'term 2.9.1+cu128'
chmod 755 "$XDG_DATA_HOME/lorebin"
chmod 644 "$XDG_DATA_HOME/lorebin/index.sqlite"

"$bin" recall --broad 'uv reinstalls torch' --file src/envbuild.zig --json | jq -e --arg task "$task" '
    .result.matches[0] | .record.id == $task and .record.status == "CLOSED"
    and (.passages | any(.text | contains("Pinning failed")))
    and (.passages | any(.text | contains("metadata-only wheels")))' >/dev/null
"$bin" recall --broad --file src/envbuild.zig --max-bytes 1 --json |
    jq -e '.result | .matches == [] and .omitted > 0' >/dev/null
rm -f "$XDG_DATA_HOME/lorebin/index.sqlite"
chmod 555 .lorebin
"$bin" list --records --type task --json | jq -e '.result | map(.status) == ["CLOSED"]' >/dev/null
"$bin" list --records --json | jq -e '.result | map(.type) | sort == ["fact","task"]' >/dev/null
"$bin" recall --broad --file src/envbuild.zig --json | jq -e '.result.matches | length > 0' >/dev/null
chmod 755 .lorebin
old=aaaaaaaaaaaa
mid=zzzzzzzzzzzz
new=mmmmmmmmmmmm
mkdir -p ".lorebin/records/$old" ".lorebin/records/$mid" ".lorebin/records/$new"
printf '# Old deployment rules\n\n- TYPE: rule\n- CREATED: 2026-12-01T01:00:00.000Z\n' | write_fixture ".lorebin/records/$old/RECORD.md"
printf '# Interim policy\n\n- TYPE: rule\n- CREATED: 2026-12-12T00:00:00.000Z\n- EXTENDS: %s+supersedes\n' "$old" | write_fixture ".lorebin/records/$mid/RECORD.md"
printf '# Current policy\n\n- TYPE: rule\n- CREATED: 2026-12-12T00:00:00.000Z\n- EXTENDS: %s+supersedes\n\n## Policy\n\nUse containers.\n' "$mid" | write_fixture ".lorebin/records/$new/RECORD.md"
"$bin" sync >/dev/null
"$bin" show "$task" --json | jq -e '.result.workflow.result=="unknown"' >/dev/null
printf '%s\n' rule rule fact rule 'closed task, outcome unknown' >labels
"$bin" list --records --all | cut -d '[' -f2 | cut -d ']' -f1 | cmp - labels
test "$("$bin" list --records --type task --quiet)" = "$task"
"$bin" list --records --limit 2 --json | jq -e --arg new "$new" '.result | map(.id) == [$new,"k7mx4p9q2v8d"]' >/dev/null
printf '%s\n' "$task" "$old" k7mx4p9q2v8d "$new" "$mid" >"$tmp/reversed"
"$bin" list --records --all --reverse | awk '{print $1}' | cmp - "$tmp/reversed"
"$bin" list --records --all --type rule --reverse --limit 2 --json | jq -e --arg old "$old" --arg new "$new" '
    .result | map(.id) == [$old,$new]' >/dev/null
"$bin" list --records --type rule --reverse --json | jq -e --arg new "$new" '.result | map(.id) == [$new]' >/dev/null
"$bin" show aaaa | grep -Fxq "Superseded by $new"
"$bin" show "$old" --full 2>warning | grep -Fxq '# Old deployment rules'
grep -q "Superseded by $new" warning
"$bin" show "$old" --full --json | jq -e --arg new "$new" --arg old "$old" '
    .result | .record.id == $old and .superseded_by == [$new] and (.text | startswith("# Old deployment rules"))' >/dev/null
"$bin" recall --broad deployment --json | jq -e --arg new "$new" '
    [.result.matches[].record.id] == [$new]
    and (.result.matches[0].passages | any(.text == "Use containers."))' >/dev/null
"$bin" recall --broad containers --json | jq -e --arg new "$new" '
    [.result.matches[].record.id] == [$new]' >/dev/null
printf -- '- EXTENDS: %s+supersedes\n' "$new" >>".lorebin/records/$old/RECORD.md"
"$bin" sync "$old" >/dev/null
"$bin" list --records --type rule --json | jq -e '.result | length == 3' >/dev/null
expect_problems --json
jq -e '[.result.findings[] | select(.level=="fix") | .reason] == ["cycle in extends links"]' issues >/dev/null
rm -rf ".lorebin/records/$old" ".lorebin/records/$mid" ".lorebin/records/$new"
"$bin" sync "$old" "$mid" "$new" >/dev/null

mkdir -p src zig-pkg/sqlite
echo "// TASK($task)" >src/ref.zig
printf '// TASK(%s)\n// TODO: Leave the dependency alone\n' "$task" >zig-pkg/sqlite/sqlite3.c
"$bin" show r3nw8 --references --json | jq -e '
    [.result[].path] == [".lorebin/records/k7mx4p9q2v8d/RECORD.md", "src/ref.zig"]' >/dev/null
echo '// TODO: ignore this' >tasks/legacy
ln -s "$tmp/zenv/tasks/legacy" src/link
cat >src/work.zig <<'EOF2'
// TODO: Check ABI
const enabled = true; // TODO enable on CI
const example = "// TODO: Leave this string alone.";
EOF2
cp src/work.zig "$tmp/original"
expect_error 2 todo --file ./src/work.zig --apply
cmp src/work.zig "$tmp/original"

other=r3nw8v2bk5qy
mkdir ".lorebin/records/$other"
record=.lorebin/records/$other/RECORD.md
printf '# Different task\n\n- TYPE: task\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n' | write_fixture "$record"
"$bin" sync "$other" >/dev/null
expect_error 4 claim r3nw8
grep -q "$task" err
grep -q "$other" err
grep -q 'STATUS: OPEN' "$record"
printf '\n<<<<<<< HEAD\nBranch A\n=======\nBranch B\n>>>>>>> topic\n' >>"$record"
expect_error 4 sync "$other"
grep -q "duplicate ID $other" err
"$bin" show "$task" >/dev/null
expect_error 4 claim "$other"
grep -q 'STATUS: OPEN' "$record"

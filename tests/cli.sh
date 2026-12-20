#!/bin/sh
set -eu
bin=$(realpath "$1")
fixture=$(realpath tests/zenv)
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
    mkdir dated
    cd dated
    export XDG_DATA_HOME="$tmp/dated/data"
    record=.lorebin/records/20261212-aaaaaaaaaa
    mkdir -p "$record"
    echo 'Old record' >"$record/RECORD.md"
    expect_error 2 project upgrade
    test ! -e .lorebin/id
    expect_error 2 sync
    grep -Fq "$record" err
    expect_error 2 doctor
    mv "$record/RECORD.md" "$record/attachment.md"
    "$bin" sync >/dev/null
    "$bin" project upgrade >/dev/null
    test -s .lorebin/id
)

menu=$(env -u NO_COLOR TERM=xterm-256color CLICOLOR_FORCE=1 "$bin" help)
test "$("$bin" help --json | jq -r .result)" = "$menu"
test "$("$bin")" = "$menu"
test "$("$bin" --help)" = "$menu"
test "$("$bin" -h)" = "$menu"
test "$("$bin" help --help)" = "$("$bin" help help)"
"$bin" --root missing help --all >reference
"$bin" help -a | cmp - reference
"$bin" --help --all | cmp - reference
"$bin" help --all --json | jq -j .result | cmp - reference
printf '%s\n' "$menu" | grep -Fq 'lorebin help --all'
printf '%s\n' "$menu" | grep -Eq '^  add +Propose work'
grep -Fq '  add TITLE' reference
"$bin" help add >help
"$bin" --root missing add --help | cmp - help
grep -Fq 'default type is work' help
printf '%s\n' "$menu" | grep -Eq '^  edit +Open a record'
grep -Fxq '  edit ID' reference
"$bin" help edit >help
"$bin" --root missing edit --help | cmp - help
grep -Fq 'VISUAL or EDITOR' help
grep -Fq '  search --similar ' reference
grep -Fq '  record verify --stale ' reference
grep -Fq '  skill show' reference
grep -Fq -- '--remove-derived-from ID' reference
grep -Fq -- '--remove-dependency ID' reference
grep -Fq '  verification: [--verified ' reference
test "$("$bin" skill)" = "$("$bin" help skill)"
test "$("$bin" init -h)" = "$("$bin" help init)"
"$bin" --root missing record list -a --help --json | jq -e '.result | contains("--reverse")' >/dev/null
expect_error 2 help unknown
expect_error 2 unknown
expect_error 2 help record list unknown
expect_error 2 help --all list
expect_error 2 help --all --all

test "$("$bin" project connect --help)" = "$("$bin" help project connect)"
for group in work record project proposal draft policy; do
    "$bin" help "$group" >group-help
    "$bin" --root missing "$group" | cmp - group-help
    "$bin" "$group" --help | cmp - group-help
    awk -v group="$group" '$1 == group {print $2}' reference | sort -u >actions
    test -s actions
    while read -r action; do
        "$bin" help "$group" "$action" >help
        "$bin" --root missing "$group" "$action" --help | cmp - help
        grep -q "lorebin $group $action" help
    done <actions
done
for view in brief full; do
    "$bin" help show "--$view" >help
    "$bin" --root missing show "--$view" -h | cmp - help
    "$bin" show "--$view" --help --json | jq -j .result | cmp - help
    test "$(grep -Ec -- '--global|--connected|--worktrees' help)" = 0
done
"$bin" help record verify >help
grep -q -- '--tool' help
test "$(grep -Ec -- '--since|--limit' help)" = 0
"$bin" --root missing record verify --stale --help >help
"$bin" help record verify --stale | cmp - help
"$bin" help search --similar >similar-help
"$bin" --root missing search --similar --help --json | jq -j .result | cmp - similar-help
grep -q -- '--since' help
grep -q -- '--limit' help
test ! -e missing
expect_error 2 help record verify --stale --brief
expect_error 2 proposal unknown
test ! -e .lorebin

mkdir -p location/src
(
    cd location
    "$bin" init >/dev/null
    printf '%s\r\n' 'flushCache();' 'const solar_azimuth = 42;' >src/cache.zig
    cp src/cache.zig 'src/cache:v2.zig'
    note=$("$bin" remember "Flush on exit" --type finding -f src/cache.zig -m "Call flushCache on exit.")
    "$bin" recall --line 'src\cache.zig:1' --json >first
    "$bin" recall --line src/cache.zig:1 --json | cmp - first
    "$bin" recall --line ./src/cache.zig:1 --json | cmp - first
    jq -e --arg note "$note" '
        .version == 1 and (.result | .path == "src/cache.zig" and .line == 1 and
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
    "$bin" remember "Another reference" --type finding -m "Do not forget flushCache." >/dev/null
    "$bin" recall --line src/cache.zig:1 -n 1 --json | jq -e --arg note "$note" '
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
    "$bin" init >/dev/null
    expect_error 2 search --brief
    expect_error 2 search --brief cache --max-bytes 10
    grep -q -- 'Use --limit' err
    expect_error 2 search --brief cache -n 0
    expect_error 2 search --brief cache --full
    grep -q 'either --brief or --full' err
    test -z "$("$bin" search --brief cache)"
    first=$("$bin" work add "Fix cache corruption" -f src/cache --tag io)
    test "$("$bin" search --brief --file src/cache)" = "$first  Fix cache corruption"
    "$bin" work finish "$("$bin" work claim "$first")" >/dev/null
    for name in alpha beta gamma delta epsilon; do
        "$bin" work add "Cache $name" >/dev/null
    done
    "$bin" search --brief --local cache >titles
    test "$(wc -l <titles)" -eq 5
    "$bin" search --local cache >preview
    grep -Fxq '5 results shown' preview
    test "$(grep -c ' work · ' preview)" -eq 5
    if grep -Eq 'Matched:|Path:|RECORD\.md' preview; then exit 1; fi
    "$bin" search --local cache --json >ranked
    jq -e '.result.matches | length == 6 and all(keys == ["passages","reasons","record"])' ranked >/dev/null
    jq -r '.result.matches[:5][].record.id' ranked >expected
    awk '/ work · / {print $1}' preview | cmp - expected
    "$bin" search --local cache --limit 6 | grep -Fxq '6 results shown'
    "$bin" search --local cache --full >details
    test "$(grep -c 'Matched:' details)" -eq 6
    test "$(grep -c 'Path:.*RECORD.md' details)" -eq 6
    "$bin" search --local cache --full --limit 2 >details
    test "$(grep -c 'Matched:' details)" -eq 2
    grep -Fxq '4 passages omitted.' details
    "$bin" search --brief --local cache -n 6 --json | jq -er '
        .result.matches | select(length == 6 and all(.project == null and (keys == ["id","project","title"]))) | .[:5][] | "\(.id)  \(.title)"' | cmp - titles
    "$bin" search --brief --local cache --tag io --status closed -n 1 --json |
        jq -e --arg id "$first" '.result.matches | map(.id) == [$id]' >/dev/null
    expect_error 2 show "$first" --brief --full
    blocker=$("$bin" work add "Collect versions")
    task=$("$bin" work add "Compare backup directories" --depends-on "$blocker")
    body=$(awk 'BEGIN { for (i=0;i<500;i++) printf "abc " }')
    "$bin" record edit "$task" --append Objective -m "Goal $body" >/dev/null
    "$bin" record edit "$task" --append Findings -m "${body}Last finding." >/dev/null
    "$bin" record edit "$task" --append Verification -m "${body}Last check." >/dev/null
    "$bin" record edit "$task" --append 'Next step' -m 'Retry on Linux.' >/dev/null
    "$bin" show "$task" --brief --json | jq -e --arg blocker "$blocker" '
        .result | (.objective | startswith("Goal ") and endswith("...") and length < 250)
        and (.progress | startswith("...") and endswith("Last finding.") and length < 490)
        and (.verification | endswith("Last check.") and length < 330)
        and .next_step == "Retry on Linux." and .unresolved == [$blocker]' >/dev/null
    "$bin" show "$task" --brief >summary
    grep -A1 -Fx 'Blocked by' summary | grep -Fxq "  $blocker"
    grep -A1 -Fx 'Next step' summary | grep -Fxq '  Retry on Linux.'
    "$bin" show "$task" --json | jq -e '.result.progress | length > 2000' >/dev/null
    printf 'Collect versions\n\n%s · open work\n' "$blocker" >expected
    "$bin" show "$blocker" --brief | cmp - expected
)

mkdir browse
(
    cd browse
    export XDG_DATA_HOME="$tmp/browse/data"
    "$bin" init >/dev/null
    test "$("$bin" list)" = "No matching items in this project."
    test -z "$("$bin" list --quiet)"
    expect_error 2 list --limit 0
    expect_error 2 list --type draft
    expect_error 2 list --ready
    expect_error 2 list extra
    first=$("$bin" work add "First task")
    second=$("$bin" work add "Waiting task" --depends-on "$first")
    proposal=$("$bin" remember "Proposed change" --propose)
    draft=$("$bin" remember "Private change" --draft)
    old=$("$bin" remember "Original finding")
    new=$("$bin" remember "Revised finding" --supersedes "$old")
    decision=$("$bin" remember "Selected method" --type decision)
    "$bin" list >summary
    grep -E '^(Work|Proposals|Drafts|Records) ' summary >headings
    printf 'Work  2\nProposals  1\nDrafts  1\nRecords  2\n' | cmp - headings
    grep -F "$first" summary | grep -Fq '[ready]'
    grep -F "$second" summary | grep -Fq '[blocked]'
    grep -F "$proposal" summary | grep -Fq '[received]'
    grep -F "$draft" summary | grep -Fq '[finding]'
    prefix=$(printf '%.6s' "$draft")
    "$bin" show "$prefix" --json | jq -e '.result.title == "Private change"' >/dev/null
    "$bin" record edit "$decision" --slug "$prefix" >/dev/null
    expect_error 4 show "$prefix"
    expect_error 4 edit "$prefix"
    expect_error 2 edit "$draft"
    "$bin" list | grep -F "$decision" | grep -Fq "Selected method · $prefix · "
    "$bin" list --json | jq -e --arg slug "$prefix" '.result.records | any(.slug == $slug)' >/dev/null
    longer=$("$bin" list --json | jq -er '.result.drafts[0].short_id')
    test "$longer" = "$(printf '%.7s' "$draft")"
    "$bin" show "$longer" --json | jq -e '.result.title == "Private change"' >/dev/null
    "$bin" show "$(printf '%.6s' "$proposal")" | grep -q 'Proposed change'
    "$bin" list --limit 1 | grep -Fxq 'Records  1 of 2'
    "$bin" list -n 1 --json | jq -e '
        .result | .counts == {work:2, proposals:1, drafts:1, records:2} and
        all(.work, .proposals, .drafts, .records; length == 1) and
        .proposals[0].timestamp != null and .drafts[0].timestamp != null
    ' >/dev/null
    test "$("$bin" list --type decision --quiet)" = "$decision"
    "$bin" list -t finding --quiet >ids
    printf '%s\n' "$proposal" "$draft" "$new" | cmp - ids
    "$bin" proposal dismiss "$proposal" >/dev/null
    "$bin" list --json | jq -e '.result | .proposals == [] and all(.records[]; .type != "work")' >/dev/null
    "$bin" list -a -t finding --json | jq -e --arg old "$old" '
        .result | .proposals[0].status == "dismissed" and any(.records[]; .id == $old and .status == "superseded")
    ' >/dev/null
)

mkdir activity
(
    cd activity
    "$bin" init >/dev/null
    expect_error 2 proposal list --both --updated
    for i in 1 2 3; do
        dir=.lorebin/records/00000000000$i
        mkdir -p "$dir"
        printf '# Check %s\n\n- TYPE: work\n- STATUS: OPEN\n- CREATED: 2000-01-0%sT00:00:00.000Z\n- FILES: main.zig\n' "$i" "$i" >"$dir/RECORD.md"
    done
    old=000000000001
    file=.lorebin/records/$old/RECORD.md
    "$bin" show "$old" >summary
    cat <<'END' | cmp - summary
Check 1

000000000001 · open work · 1 Jan 2000, 00:00 UTC

Files
  main.zig
END
    printf '%s\n' '- UPDATED: 2000-01-03T00:00:00.000Z' >>.lorebin/records/000000000002/RECORD.md
    "$bin" sync >/dev/null
    "$bin" record list --updated --json | jq -e '
        .result | map(.title) == ["Check 3","Check 2","Check 1"] and all(.[0,2]; .updated == .created)' >/dev/null
    cp "$file" before
    "$bin" record edit "$old" --add-file main.zig >/dev/null
    cmp before "$file"
    "$bin" record edit "$old" --append Findings -m "Reproduced." >/dev/null
    updated=$("$bin" show "$old" --json | jq -er '.result.record | select(.updated > .created) | .updated')
    grep -Fxq -- "- UPDATED: $updated" "$file"
    "$bin" show "$old" | grep -E '^Updated .* UTC$' | grep -Fq "$(printf '%s' "$updated" | cut -c12-16)"
    "$bin" query "SELECT updated FROM records WHERE id = '$old'" | grep -Fxq "$updated"
    "$bin" search Reproduced --json | jq -e --arg time "$updated" '.result.matches[0].record.updated == $time' >/dev/null
    cp "$file" before
    "$bin" work reopen "$old" >/dev/null
    cmp before "$file"
    check_activity() {
        "$bin" list --limit 1 --json | jq -e '.result.work[0] | (.short_id // .id) == "000000000003"' >/dev/null
        "$bin" list --updated -n 1 --json | jq -e '.result.work[0].title == "Check 1"' >/dev/null
        "$bin" list -n 1 --json | jq -e '.result.work[0].title == "Check 3"' >/dev/null
        "$bin" record list --json | jq -e '.result | map(.title) == ["Check 3","Check 2","Check 1"]' >/dev/null
        "$bin" work list --updated --ready --file main.zig -n 2 --json | jq -e '.result | map(.title) == ["Check 1","Check 3"]' >/dev/null
        "$bin" record list --updated -r -n 2 --json | jq -e '.result | map(.title) == ["Check 2","Check 3"]' >/dev/null
        "$bin" record list --updated -n 1 | grep -F 'Updated:' | grep -Fq "$updated"
    }
    check_activity
    test -z "$("$bin" search --brief updated)"
    "$bin" search 'updated reproduced' --json | jq -e --arg id "$old" '
        .result.matches | map(.record.id) == [$id] and .[0].reasons == ["term reproduced (Findings)"]' >/dev/null
    "$bin" work finish "$("$bin" work claim "$old")" -m 'Updated the fixture.' >/dev/null
    "$bin" record list --updated -n 1 --json | jq -e '.result[0].title == "Check 3"' >/dev/null
    "$bin" record list --all --updated -n 1 --json | jq -e --arg id "$old" '.result[0].id == $id' >/dev/null
    "$bin" list --updated --json | jq -e '.result | .counts.work == 2 and .records == []' >/dev/null
    "$bin" list --all --updated -n 1 --json | jq -e --arg id "$old" '.result.work[0] | .id == $id and .status == "closed"' >/dev/null
    "$bin" search updated --json | jq -e --arg id "$old" '
        .result.matches | map(.record.id) == [$id] and (.[0].passages | any(.text == "Updated the fixture."))' >/dev/null
    "$bin" work reopen "$old" >/dev/null
    updated=$("$bin" show "$old" --json | jq -er '.result.record.updated')
    mv .lorebin/cache saved-cache
    touch .lorebin/cache
    check_activity
)

mkdir commands
(
    cd commands
    export XDG_DATA_HOME="$tmp/command-data"
    "$bin" init >/dev/null
    parent=$("$bin" work add "Check cache" --slug verify-cache -f src/cache --tag check --tag other -m "Initial text")
    child=$("$bin" work add "Repair cache" --slug repair --depends-on verify-cache --source verify-cache)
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
    grep -Fxq -- "- DEPENDS-ON: $parent" "$child_file"
    "$bin" ref verify-cache --json | jq -e --arg id "$child" '.result | any(.id == $id)' >/dev/null
    expect_error 4 work add "Duplicate" --slug verify-cache
    expect_error 4 record edit repair --title "Partial failure" --slug verify-cache
    expect_error 2 work add "Bad slug" --slug Bad_slug
    expect_error 2 record edit repair --slug "$parent"
    expect_error 2 work add --propose "Queued slug" --slug queued
    expect_error 2 work add "Multiple inputs" --stdin -m "Body" </dev/null
    expect_error 2 record edit repair --append Findings --replace Progress -m "No"
    expect_error 2 record edit repair --slug renamed --remove-slug
    expect_error 2 record list --limit 0
    grep -Fxq '# Repair cache' "$child_file"
    "$bin" record edit verify-cache --title "Inspect cache" --slug inspect-cache --add-tag tested --remove-tag other \
        --add-file src/b --remove-file src/cache --append "Next step" -m "Try again." >/dev/null
    expect_error 3 show verify-cache
    "$bin" show inspect-cache --json | jq -e '
        .result | .next_step == "Try again." and .record.title == "Inspect cache" and .files == ["src/b"] and .tags == ["check","tested"]' >/dev/null
    "$bin" record list -f src/b --tag tested -r -n 1 --json | jq -e '.result | map(.slug) == ["inspect-cache"]' >/dev/null
    "$bin" record edit inspect-cache --replace "Next step" -m "Retest." >/dev/null
    rev=$("$bin" show inspect-cache --json | jq -er '.result | select(.next_step == "Retest.") | .record.revision')
    "$bin" work finish "$("$bin" work claim inspect-cache)" --message "Passed." --verified 2026-12-14 --revision "$rev" >/dev/null
    "$bin" show inspect-cache --json | jq -e '
        .result | .progress == "Passed." and .verified == "2026-12-14" and .next_step == null and .record.status == "CLOSED"' >/dev/null
    "$bin" work list --ready --json | jq -e --arg id "$child" '.result | any(.id == $id)' >/dev/null
    "$bin" search cache --tag tested -t work --status closed -n 1 --json | jq -e --arg id "$parent" '
        .result.matches | map(.record.id) == [$id]' >/dev/null
    "$bin" search cache --status open -n 1 --json | jq -e --arg id "$child" '.result.matches | map(.record.id) == [$id]' >/dev/null
    "$bin" work reopen inspect-cache >/dev/null
    "$bin" record edit inspect-cache --remove-slug >/dev/null
    "$bin" record edit repair --remove-source "$parent" --remove-dependency "$parent" >/dev/null
    "$bin" show repair --json | jq -e '.result.links == []' >/dev/null
    "$bin" record edit repair --add-source "$parent" --add-dependency "$parent" --add-source "$parent" >/dev/null
    test "$(grep -c 'SOURCE' "$child_file")" = 1
    printf '%s\n' '- SLUG: repair' >>".lorebin/records/$("$bin" work add "Copied")/RECORD.md"
    expect_problems
    grep -q 'duplicate slug repair' issues
    "$bin" sync >/dev/null
    expect_error 4 show repair
    "$bin" record edit "$child" --slug restored >/dev/null
    "$bin" doctor

    unset VISUAL
    printf '%s\n' 'printf "\n## Findings\n\nEditor text.\n" >>"$1"' >editor.sh
    export EDITOR="sh editor.sh"
    note=$("$bin" remember "Editor test" -t finding -e)
    "$bin" show "$note" --json | jq -e '.result | .summary == "Editor text." and .record.slug == null' >/dev/null
    "$bin" record edit "$parent" >/dev/null
    grep -q 'Editor text' "$file"
    grep -Fxq -- "- CREATED: $created" "$file"
    expect_error 2 edit
    expect_error 2 edit "$parent" --title "Use record edit"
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
    expect_error 2 record edit "$parent"
    grep -q 'CREATED cannot be changed' err
    cmp before "$file"
    printf '%s\n' 'echo invalid >"$1"' >editor.sh
    expect_error 2 record edit "$parent"
    cmp before "$file"
    printf '%s\n' 'exit 1' >editor.sh
    expect_error 1 record edit "$parent"
    cmp before "$file"
    printf '%s\n' 'printf "\nAnother writer.\n" >>"$RECORD"' >editor.sh
    export RECORD="$file"
    expect_error 5 edit "$parent"
    grep -q 'Another writer' "$file"

    pending=$("$bin" remember --propose "Possible regression" -t finding -m "Check first." --tag check -f src/a)
    "$bin" show "$pending" --brief --json | jq -e '.result | .state == "suggested" and .content.finding.claim == "Possible regression" and .body == null' >/dev/null
    expect_error 2 proposal history "$parent"
    expect_error 2 proposal review "$pending"
    "$bin" proposal list --both --tag check -f src/a -t finding -n 1 --json | jq -e --arg id "$pending" '.result | map(.id) == [$id]' >/dev/null
    echo "$pending" | grep -Eq '^s-[0-9a-hjkmnp-tv-z]{12}$'
    expect_error 2 record edit "$child" --slug "$pending"
    pending_short=$(printf '%.6s' "$pending")
    "$bin" record edit "$child" --slug "$pending_short" >/dev/null
    expect_error 4 show "$pending_short"
    expect_error 4 edit "$pending_short"
    expect_error 4 record edit "$pending_short" --slug ambiguous
    "$bin" record edit "$(cat .lorebin/id)/$pending_short" --slug restored >/dev/null
    expect_error 4 proposal edit "$pending" --slug restored
    expect_error 2 proposal edit "$pending" --slug Bad_slug
    expect_error 2 record edit "$pending"
    grep -Fq "lorebin edit $pending" err
    "$bin" proposal edit "$pending_short" --slug shared-inbox-proposal --add-tag review --json | jq -e --arg id "$pending" '.result.id == $id' >/dev/null
    expect_error 4 work add "Taken" --slug shared-inbox-proposal
    expect_error 2 proposal edit shared-inbox-proposal --remove-slug --replace Findings -m "Overwrite"
    "$bin" proposal edit shared-inbox-proposal --remove-tag check --add-tag review >/dev/null
    "$bin" proposal review shared-inbox-proposal --section Findings -m "Reproduced." >/dev/null
    "$bin" show shared-inbox-proposal --full --json | jq -e '
        .result | .status == "pending" and .body == "Check first."
        and .local_tags == ["review"] and (.properties | contains("TAGS: check"))
        and .evidence[0].text == "Reproduced."' >/dev/null
    "$bin" proposal list --both --tag review --json | jq -e '.result | map(.slug) == ["shared-inbox-proposal"]' >/dev/null
    "$bin" proposal edit "$pending" --remove-tag review --remove-slug >/dev/null
    expect_error 3 show shared-inbox-proposal
    "$bin" proposal dismiss "$pending_short" -m "No longer relevant" >/dev/null
    expect_error 4 proposal review "$pending" --section Findings -m "Too late"
    "$bin" proposal history "$pending_short" --json | jq -e '
        .result.history | map(.event) == ["submitted","review","dismissed"]
        and .[0].text == "Check first." and .[1].section == "Findings" and .[1].text == "Reproduced."
        and .[2].reason == "No longer relevant" and all(.branch == null and .commit == null)' >/dev/null
    "$bin" show "$pending_short" --json | jq -e '
        .result | .status == "dismissed" and .reason == "No longer relevant" and .body == null and .local_tags == []' >/dev/null
    mkdir peer
    "$bin" --root peer init >/dev/null
    peer=$(cat peer/.lorebin/id)
    remote=$("$bin" --root peer remember "Remote decision" --slug storage -t decision -m "Use Markdown.")
    private=$("$bin" --root peer work add --propose "Private")
    "$bin" --root peer search --similar "Remote" -t decision --json | jq -e --arg id "$remote" '.result | map(.id) == [$id]' >/dev/null
    "$bin" show "$peer/storage" --json | jq -e --arg id "$remote" '.result | .record.id == $id and .summary == "Use Markdown."' >/dev/null
    "$bin" show "$peer/$remote" --full | grep -Fxq 'Use Markdown.'
    (cd .. && "$bin" show "$peer/storage" --full | grep -Fxq 'Use Markdown.')
    "$bin" record edit restored --add-source "$peer/storage" >/dev/null
    contribution=$("$bin" work add "Citation" --origin "$peer/storage")
    grep -Fxq -- "- ORIGIN: $peer/$remote" ".lorebin/records/$contribution/RECORD.md"
    grep -Fxq -- "- SOURCE: $peer/$remote" "$child_file"
    expect_error 3 show "$private"
    expect_error 3 proposal review "$private" -m "Wrong project"
    expect_error 2 proposal history "$peer/$private"
    expect_error 3 record edit "$private" --slug private
    expect_error 3 show "$peer/$private"
    expect_error 3 work add --propose Bad --source "$peer/$private"
    expect_error 2 record edit "$peer/storage" --title "Other"
    expect_error 2 edit "$peer/storage"
    "$bin" project connect "$peer" >/dev/null
    expect_error 2 proposal send "$peer" Bad --source "$peer/$remote" -m "Check storage."
    sent=$("$bin" proposal send "$peer" "Check remote" --source restored -m "Check storage.")
    "$bin" proposal edit "$sent" --slug sent-check --add-tag sent >/dev/null
    "$bin" proposal reply "$sent" --section Evidence -m "Version 2" >/dev/null
    "$bin" --root peer proposal edit "$sent" --slug received --add-tag triage >/dev/null
    "$bin" --root peer proposal review "$sent" --section Findings -m "Private" >/dev/null
    "$bin" show sent-check --full --json | jq -e '
        .result | .body == "Check storage." and .local_tags == ["sent"] and [.evidence[].text] == ["Version 2"]' >/dev/null
    "$bin" --root peer show received --full --json | jq -e '
        .result | .local_tags == ["triage"] and [.evidence[].text] == ["Version 2", "Private"]' >/dev/null
    expect_error 2 --root peer proposal accept received --into storage --preview
    target=$("$bin" --root peer remember "Storage checks" --type finding)
    "$bin" --root peer proposal accept received --into "$target" --preview --json | jq -e --arg id "$target" --arg source "$(cat .lorebin/id)/$child" '
        .result | .record.id == $id and (.text | contains("Check storage.") and contains("Version 2")
        and contains($source) and (contains("Private") | not))' >/dev/null
    expect_error 3 --root peer show sent-check
    "$bin" proposal withdraw sent-check -m "Resolved" >/dev/null
    "$bin" --root peer show "$sent" --json | jq -e '.result | .status == "withdrawn" and .reason == "Resolved"' >/dev/null
    "$bin" proposal history sent-check --json | jq -e --arg sender "$(cat .lorebin/id)" '
        .result.history | map(.event) == ["submitted","follow_up","withdrawn"]
        and .[2].reason == "Resolved" and all(.project == $sender)' >/dev/null
    extra=$("$bin" proposal send "$peer" "Check remote again" --source restored -m "Second report.")
    rev=$("$bin" --root peer proposal accept "$extra" --into "$target" --preview --json | jq -er .result.revision)
    "$bin" proposal reply "$extra" -m "Check replication." >/dev/null
    expect_error 5 --root peer proposal accept "$extra" --into "$target" --revision "$rev"
    rev=$("$bin" --root peer proposal accept "$extra" --into "$target" --preview --json | jq -er .result.revision)
    test "$("$bin" --root peer proposal accept "$extra" --into "$target" --revision "$rev")" = "$target"
    "$bin" proposal history "$extra" --json | jq -e --arg id "$target" '
        .result.history | map(.event) == ["submitted","follow_up","accepted"]
        and .[-1].record_id == $id and .[-1].revision == null' >/dev/null
)

version=$("$bin" --version --json | jq -er .result)
test "$("$bin" version)" = "lorebin $version"
echo existing >appended.txt
"$bin" version >>appended.txt
printf 'existing\nlorebin %s\n' "$version" | cmp - appended.txt
{ sleep 0.2; "$bin" version 2>pipe.err || true; } | true
test ! -s pipe.err
rm appended.txt pipe.err

mkdir -p verification/project/src
(
    cd verification/project
    "$bin" init >/dev/null
    id=$("$bin" work add "Check file history" --file 'src/a b' --file src/b --file './src/a b')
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
    PATH=/nonexistent "$bin" record verify "$id" --json | jq -e '
        .result | .at == null and (.changed | length == 1 and .[0].name == "src/a b" and .[0].approximate)
        and (.unknown | any(.name == "link") and any(.name == "../outside"))
    ' >/dev/null
    (cd src && "$bin" show "$id") | grep -A1 -Fx 'Since check' | grep -Fxq '  src/a b (modified 2024-03-01, approximate)'
    git_init ..
    git add src
    GIT_COMMITTER_DATE=2024-03-01T00:59:59+0100 git commit -qm "Set up both files"
    "$bin" show "$id" --json | jq -e '.result | has("changed_files") | not' >/dev/null
    echo change >>'src/a b'
    GIT_COMMITTER_DATE=2024-03-01T00:00:00Z git commit -qam "Change the first file at midnight"
    echo again >>'src/a b'
    GIT_COMMITTER_DATE=2024-03-02T03:00:00Z git commit -qam "Change the same file again"
    "$bin" show "$id" --json | jq -e '.result.changed_files == [{path:"src/a b",source:"git",approximate:false,commits:2,latest:"2024-03-02"}]' >/dev/null
    "$bin" show "$id" | grep -A1 -Fx 'Since check' | grep -Fxq '  src/a b (2 commits, latest 2024-03-02)'
    "$bin" show "$id" --brief | grep -A1 -Fx 'Since check' | grep -Fxq '  src/a b (2 commits, latest 2024-03-02)'
    "$bin" record verify "$id" --json | jq -e '.result.changed | length == 1 and .[0].approximate' >/dev/null
    TZ=UTC0 touch -t 202403010000.00 'src/a b'
    PATH=/nonexistent "$bin" show "$id" --json | cmp - approximate
)

mkdir -p captures/checkout/project/src
(
    cd captures/checkout/project
    export UNRELATED_SECRET=lorebin-private-value-93218
    "$bin" init >/dev/null
    plain=$("$bin" work add "Date only" --verified 2024-02-29 -m 'Original observation.')
    "$bin" show "$plain" --json | jq -e '.result.verified == "2024-02-29"' >/dev/null
    "$bin" record edit "$plain" --title "Still date only" --verified 2025-03-01 >/dev/null
    "$bin" show "$plain" --full --json | jq -e '
        .result | (.checks == []) and (.text | contains("- VERIFIED: 2025-03-01") and contains("Original observation."))
    ' >/dev/null
    absent=$("$bin" remember "No repository" --type finding --verified now --input src/example -m '## Verification conditions (2026-12-10T09:00:00.000Z)

- The failing case required a cold cache.')
    PATH=/nonexistent "$bin" record edit "$absent" --verified now --tool 'builder=$(touch injected)' >/dev/null
    "$bin" show "$absent" --json | jq -e '.result.summary == "- The failing case required a cold cache."' >/dev/null
    "$bin" show "$absent" --brief | grep -Fxq -- '- The failing case required a cold cache.'
    "$bin" show "$absent" --full --json | jq -e '
        .result.checks | length == 2 and all(.observed.commit == null and .observed.local_edits == null and
        (.observed.platform | length > 0)) and .[1].supplied.tools == ["builder=$(touch injected)"]
    ' >/dev/null
    PATH=/nonexistent "$bin" record verify "$absent" --json | jq -e '
        .result | .commit == null and .changed == [] and (.unknown | any(.name == "builder") and any(.kind == "revision"))
    ' >/dev/null
    echo sample >src/example
    "$bin" record edit "$absent" --verified now --input src/example >/dev/null
    TZ=UTC0 touch -t 203712310000.00 src/example
    "$bin" record verify "$absent" --json | jq -e '.result.changed | length == 1 and .[0].approximate' >/dev/null
    mv src/example ../../example
    git_init ..
    echo one >'src/a b'
    git add src
    git commit -qm 'Add a verification input'
    head=$(git rev-parse HEAD)
    "$bin" sync >/dev/null
    id=$("$bin" work add "Two checks" --verified now --tool zig=0.17.1 --tool tar=1.0 --dependency sqlite=3.55 --input './src/a b' -m 'Original text.')
    file=.lorebin/records/$id/RECORD.md
    "$bin" show "$id" --full --json >../../first
    echo two >>'src/a b'
    git add src
    cp ../.git/index ../../before
    "$bin" record edit "$id" --verified now --dependency sqlite=3.56 --input 'src/a b' --input build.zig --append Verification -m 'Retested the upgrade.' >/dev/null
    cmp ../.git/index ../../before
    "$bin" record edit "$id" --add-tag tested >/dev/null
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
    mv .lorebin/cache/index.sqlite ../../old-index
    "$bin" sync >/dev/null
    "$bin" query "$query" --json | cmp - ../../indexed
    "$bin" show "$id" --full --json | jq -e --slurpfile prev ../../second '.result.checks == $prev[0].result.checks' >/dev/null
    expect_error 2 work add "Date" --verified 2026-02-29
    expect_error 2 work add "Unclosed" --verified now -m '~~~'
    grep -q 'the new record' err
    expect_error 2 record edit "$plain" --verified 2025-03-01 --input src/example
    expect_error 2 record edit "$plain" --verified now --input ../outside
    expect_error 2 record edit "$plain" --verified now --tool zig
    expect_error 2 record edit "$plain" --verified now --dependency 'sqlite='
    expect_error 2 record edit "$plain" --verified now --input 'name<!--'
    test ! -e injected
    if grep -aFq "$UNRELATED_SECRET" .lorebin/records/*/RECORD.md .lorebin/cache/index.sqlite ../../old-index ../../indexed ../../first ../../second; then
        exit 1
    fi
)

mkdir -p evidence/repo/project/src
(
    cd evidence/repo/project
    "$bin" init >/dev/null
    git_init ..
    echo 'flushCache();' >'src/a b'
    echo 'parseDates();' >src/b
    git add src
    git commit -qm 'Set the baseline'
    base=$(git rev-parse HEAD)
    a=$("$bin" remember "Cache" --slug cache --type finding --file src/b --verified now --input 'src/a b' --dependency sqlite=3.55 --tool zig=0.17.1 -m 'Call flushCache to clear pending entries.')
    b=$("$bin" work add "Dates" --file src/b --verified now --dependency tzdata=1 -m 'Use parseDates for local times.')
    cp ".lorebin/records/$a/RECORD.md" ../../original
    "$bin" record verify --stale --json | jq -e '.result == []' >/dev/null
    "$bin" record verify --stale | grep -q 'No changed'
    "$bin" record verify cache --json | jq -e --arg base "$base" '
        .result | .commit == $base and .local_edits == false and .changed == [] and
        (.unchanged | any(.name == "src/a b")) and (.unknown | map(.name) | sort == ["sqlite","zig"])
    ' >/dev/null
    "$bin" record verify "$a" --dependency sqlite=3.56 --tool zig=0.17.1 --json | jq -e --arg id "$a" '
        .result | .id == $id and (.path | contains($id)) and .at[:10] == .verified and
        (.changed | length == 1 and .[0].kind == "dependency" and .[0].recorded == "3.55" and .[0].current == "3.56") and
        (.unchanged | any(.name == "zig")) and .unknown == []
    ' >/dev/null
    "$bin" record verify --stale --dependency sqlite=3.56 --json | jq -e --arg a "$a" '.result | map(.id) == [$a]' >/dev/null
    "$bin" record verify --stale --dependency sqlite=3.56 --since HEAD --json | jq -e '.result == []' >/dev/null
    "$bin" record verify --stale --dependency sqlite=3.56 --dependency tzdata=2 --limit 1 --json | jq -e '.result | length == 1' >/dev/null
    "$bin" record verify --stale --dependency sqlite=3.56 >../../upgrade
    grep -A1 -Fx "$a  [stale]" ../../upgrade | grep -Fxq '  Title:            Cache'
    grep -Fxq '  Recheck:          sqlite 3.55 -> 3.56' ../../upgrade
    ! grep -Fq "$b" ../../upgrade
    echo unrelated >other
    git add other
    git commit -qm 'Unrelated change'
    "$bin" record verify --stale --json | jq -e '.result == []' >/dev/null
    echo 'releaseCache();' >'src/a b'
    "$bin" record verify "$a" | grep -F 'Changed:' | grep -Fq 'src/a b'
    "$bin" review --diff --dependency tzdata=2 --json | jq -e --arg a "$a" '
        .result | (.matches | map(.record.id) == [$a]) and (.warnings | length == 1 and .[0].id == $a and (.[0].reason | contains("src/a b")))
    ' >/dev/null
    "$bin" review --diff >../../report
    grep -A1 -Fx "$a  [finding]" ../../report | grep -Fxq '  Title:            Cache'
    grep -F '  Recheck:' ../../report | grep -Fq 'src/a b'
    "$bin" review --diff --dependency sqlite=3.56 --json | jq -e --arg a "$a" '
        .result.warnings | length == 1 and .[0].id == $a and (.[0].reason | contains("+1 more"))
    ' >/dev/null
    git add src
    cp ../.git/index ../../index
    echo 'flushCache();' >'src/a b'
    "$bin" record verify --stale --since HEAD --json | jq -e --arg a "$a" '.result | map(.id) == [$a]' >/dev/null
    "$bin" review --staged --json | jq -e --arg a "$a" '.result.warnings | map(.id) == [$a]' >/dev/null
    "$bin" review --staged --max-bytes 1 --json | jq -e '.result.warnings == []' >/dev/null
    cmp ../.git/index ../../index
    echo 'releaseCache();' >'src/a b'
    git commit -qm 'Change one verified input'
    "$bin" record verify --stale --since "$base" --json | jq -e --arg a "$a" '.result | map(.id) == [$a]' >/dev/null
    "$bin" record verify --stale --since HEAD --json | jq -e '.result == []' >/dev/null
    "$bin" record verify "$a" --json | jq -e '.result.changed | map(.name) == ["src/a b"]' >/dev/null
    "$bin" record verify "$b" --json | jq -e '.result.unchanged | any(.name == "src/b")' >/dev/null
    cmp ".lorebin/records/$a/RECORD.md" ../../original
    mv src/b ../../removed
    "$bin" record verify "$b" | grep -F 'src/b' | grep -q 'removed'
    "$bin" show "$b" --brief --json | jq -e '.result.changed_files | map(.path) == ["src/b"]' >/dev/null
    dirty=$("$bin" work add "Dirty baseline" --verified now --input src/b)
    "$bin" record verify "$dirty" --json | jq -e '.result | .changed == [] and (.unknown | any(.name == "src/b"))' >/dev/null
    mv ../../removed src/b
    TZ=UTC0 touch -t 202412120000.00 src/b
    cp ../.git/index ../../before
    "$bin" record verify "$b" --json | jq -e '.result.changed == []' >/dev/null
    cmp ../.git/index ../../before
    "$bin" record edit "$a" --verified now --dependency sqlite=3.56 --input 'src/a b' >/dev/null
    "$bin" record verify "$a" --dependency sqlite=3.56 --json | jq -e '.result | .local_edits == false and .changed == [] and .unknown == []' >/dev/null
    "$bin" record verify --stale --dependency sqlite=3.56 --since "$base" --json | jq -e '.result == []' >/dev/null
    echo 'flushCache();' >other
    git add other
    echo 'flushCache();' >'src/a b'
    "$bin" review --staged --json | jq -e --arg a "$a" '
        .result | (.matches | map(.record.id) == [$a]) and .warnings == []
    ' >/dev/null
    "$bin" review --dependency sqlite=3.57 --staged --json | jq -e --arg a "$a" '
        .result.warnings == [{id:$a,reason:"sqlite 3.56 -> 3.57"}]
    ' >/dev/null
    "$bin" review --dependency sqlite=3.57 --staged | grep -Fxq '  Recheck:          sqlite 3.56 -> 3.57'
    expect_error 2 review --commit HEAD --dependency sqlite=3.57
    "$bin" record edit "$b" --verified 2020-01-01 >/dev/null
    "$bin" record verify "$b" --json | jq -e '.result | .at == null and .changed[0].approximate' >/dev/null
    file=".lorebin/records/$a/RECORD.md"
    sed 's/Observed commit: .*/Observed commit: 0000000000000000000000000000000000000000/' "$file" >../../missing
    cp ../../missing "$file"
    "$bin" record verify "$a" --json | jq -e '
        .result | .changed == [] and (.unknown | any(.name == "src/a b" and (.reason | contains("unavailable"))))
    ' >/dev/null
    expect_error 3 record verify --stale --since nonexistent
    expect_error 2 record verify --stale --dependency sqlite=
    expect_error 2 record verify "$a" --tool zig=1 --tool zig=2
    expect_error 2 record verify "$a" --since HEAD
)

mkdir batched
(
    cd batched
    "$bin" init >/dev/null
    git_init
    echo one >shared
    git add shared
    git commit -qm 'Shared input'
    initial=$("$bin" remember "Shared input" --verified now --input shared --type finding)
    i=1
    while test "$i" -lt 100; do
        dir=.lorebin/records/$(printf '%012d' "$i")
        mkdir "$dir"
        cp ".lorebin/records/$initial/RECORD.md" "$dir/RECORD.md"
        i=$((i + 1))
    done
    "$bin" sync >/dev/null
    "$bin" remember "Replacement" --type finding --supersedes "$initial" >/dev/null
    echo two >shared
    GIT_TRACE2_EVENT="$tmp/calls" "$bin" record verify --stale --json >../batched-report
    jq -e --arg initial "$initial" '.result | length == 99 and all(.id != $initial and .changed[0].name == "shared")' ../batched-report >/dev/null
    jq -se '[.[] | select(.event == "start")] | length > 0 and length <= 4' ../calls >/dev/null
    GIT_TRACE2_EVENT="$tmp/search-calls" "$bin" search shared --brief --limit 1 >/dev/null
    test ! -s ../search-calls
)

mkdir projects
(
    cd projects
    export XDG_DATA_HOME="$tmp/registry"
    git init -q upstream
    "$bin" --root upstream init >/dev/null
    project=$(cat upstream/.lorebin/id)
    echo "$project" | grep -Eq '^p-[0-9a-hjkmnp-tv-z]{16}$'
    task=$("$bin" --root upstream work add "Shared task")
    registry=$(realpath "$XDG_DATA_HOME/lorebin")
    for blocked in "$XDG_DATA_HOME" "$registry/registry.sqlite"; do
        chmod 000 "$blocked"
        if test ! -r "$blocked"; then
            "$bin" --root upstream record list >out 2>err
            grep -q "$task" out
            test ! -s err
            expect_error 1 project list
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
        restricted record list >out 2>err
        grep -q "$task" out
        test ! -s err
        code=0
        restricted proposal list >out 2>err || code=$?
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
    "$bin" project discover . --json 2>/dev/null | jq -e --arg id "$project" '
        .result | length == 3 and all(.id == $id)' >/dev/null
    chmod 755 locked
    rmdir locked
    "$bin" project discover . | grep -Fxq "$project  [available]       $(realpath topic)"
    test ! -e legacy/.lorebin/id
    test -z "$(git -C clone status --porcelain)"
    expect_error 4 show "$project"
    grep -q '/topic$' err
    "$bin" project prefer clone >/dev/null
    (cd topic && "$bin" show "$project" --json) | jq -e '.result.path | endswith("/topic")' >/dev/null
    mv clone moved
    git clone -q upstream clone
    "$bin" --root clone work finish "$("$bin" --root clone work claim "$task")" >/dev/null
    expect_error 3 show "$project"
    grep -q 'Preferred checkout unavailable' err
    "$bin" --root moved show "$task" >/dev/null
    "$bin" show "$project" --json | jq -e '.result.path | endswith("/moved")' >/dev/null
    "$bin" project forget clone >/dev/null
    "$bin" --root upstream record list | grep -q "$task"
    "$bin" --root moved project fork --json | jq -e --arg id "$project" '
        .result.id != $id and .result.forked_from == $id' >/dev/null
    "$bin" --root moved show "$task" >/dev/null
    "$bin" project list --json | jq -e --arg id "$project" '
        .result | any(.id == $id and .preferred and (.available | not))
        and any(.id != $id and .available and (.preferred | not))' >/dev/null
    "$bin" project list | grep -Fxq "$project  [unavailable]     $(realpath moved)"
    mv moved offline
    "$bin" project forget "$tmp/projects/moved" >/dev/null
    mkdir -p vanished/sub
    "$bin" --root vanished/sub init >/dev/null
    rm -rf vanished
    "$bin" project forget "$tmp/projects/vanished/sub" >/dev/null
    "$bin" project forget topic >/dev/null
    test -f topic/.lorebin/id
    "$bin" show "$project" --json | jq -e '.result.path | endswith("/upstream")' >/dev/null
)

mkdir project-slugs
(
    cd project-slugs
    export XDG_DATA_HOME="$tmp/slug-registry"
    mkdir -p app 'Develop/Date_Lib' 'Other Tools/date.lib' copies/Date-Lib
    "$bin" --root app init >/dev/null
    "$bin" --root Develop/Date_Lib init >/dev/null
    library=$(cat Develop/Date_Lib/.lorebin/id)
    record=$("$bin" --root Develop/Date_Lib work add "Quartz dates" --slug restore-zone)
    local_id=$("$bin" --root app work add "Quartz local" --slug date-lib)
    "$bin" project list --json | jq -e --arg lib "$library" '
        .result | length == 2 and any(.slug == "date-lib" and .id == $lib)' >/dev/null
    "$bin" --root Develop/Date_Lib project show | grep -Fxq '  Slug:             date-lib'
    "$bin" show date-lib --json | jq -e --arg lib "$library" '.result.id == $lib and .result.slug == "date-lib"' >/dev/null
    "$bin" --root app show date-lib --json | jq -e --arg id "$local_id" '.result.record.id == $id' >/dev/null
    "$bin" --root app show date-lib/restore-zone --json | jq -e --arg id "$record" '.result.record.id == $id' >/dev/null
    "$bin" --root app record edit app/date-lib --add-source date-lib/restore-zone >/dev/null
    grep -Fxq -- "- SOURCE: $library/$record" "app/.lorebin/records/$local_id/RECORD.md"
    "$bin" --root app ref date-lib/restore-zone --json | jq -e --arg id "$local_id" '.result | any(.id == $id)' >/dev/null
    expect_error 2 --root app record edit date-lib/restore-zone --title Bad
    "$bin" search quartz --project date-lib --project "$library" --json | jq -e --arg id "$record" '
        .result.matches | map(.record.id) == [$id]' >/dev/null
    test "$("$bin" search --brief quartz --project date-lib)" = "$library/$record  Quartz dates"
    "$bin" --root app search --brief quartz --global --json | jq -e --arg id "$record" --arg project "$library" '
        .result.matches | any(.id == $id and .project == $project) and any(.project == null)' >/dev/null
    "$bin" --root app search --brief quartz --global -n 1 --json | jq -e '.result.matches | length == 1' >/dev/null
    "$bin" --root app show "$library/$record" --brief --json | jq -e --arg id "$record" '.result.record.id == $id' >/dev/null
    "$bin" search --similar quartz --project date-lib --json | jq -e --arg id "$record" '.result | map(.id) == [$id]' >/dev/null
    "$bin" --root app search --similar --id date-lib/restore-zone --project app --json | jq -e --arg id "$local_id" '
        .result | map(.id) == [$id]' >/dev/null
    proposal=$("$bin" --root app work add --propose "Check dates" --source date-lib/restore-zone)
    test "$proposal" = "$("$bin" --root app work add --propose "Check dates" --source "$library/$record")"
    expect_error 2 --root app project connect app
    expect_error 2 --root app proposal send app Bad --source date-lib -m "Self"
    expect_error 2 --root app proposal send date-lib Bad --source date-lib -m "Disconnected"
    "$bin" --root app project connect date-lib --json | jq -e --arg id "$library" '.result.target == $id' >/dev/null
    "$bin" --root app project connections | grep -Eq 'Slug: +date-lib$'
    "$bin" --root app proposal send date-lib "Review dates" --source date-lib -m "Check" --json |
        jq -e --arg id "$library" '.result.recipient == $id' >/dev/null

    cp -R Develop/Date_Lib/.lorebin copies/Date-Lib/
    "$bin" project discover copies --json | jq -e '.result[0].slug == "date-lib"' >/dev/null
    expect_error 4 show date-lib/restore-zone
    grep -q 'project prefer' err
    "$bin" project prefer Develop/Date_Lib >/dev/null
    "$bin" show date-lib --json | jq -e '.result.path | endswith("/Develop/Date_Lib")' >/dev/null
    "$bin" project forget copies/Date-Lib >/dev/null

    "$bin" --root 'Other Tools/date.lib' init >/dev/null
    "$bin" project list --json | jq -e '
        .result | map(.slug) | sort == ["app","develop-date-lib","other-tools-date-lib"]' >/dev/null
    expect_error 4 show date-lib/restore-zone
    grep -q 'develop-date-lib' err
    grep -q 'other-tools-date-lib' err
    expect_error 4 --root app work add --propose Bad --source date-lib/restore-zone
    expect_error 4 --root app proposal send date-lib Bad --source date-lib -m "Ambiguous"
    expect_error 4 --root app project disconnect date-lib
    mv 'Other Tools/date.lib' offline
    expect_error 4 search quartz --project date-lib
    mv offline 'Other Tools/date.lib'
    "$bin" --root app project disconnect develop-date-lib >/dev/null
    "$bin" --root app show develop-date-lib/restore-zone --full | grep -Fxq '# Quartz dates'
    accepted=$("$bin" --root app proposal accept "$proposal")
    grep -Fxq -- "- SOURCE: $library/$record" "app/.lorebin/records/$accepted/RECORD.md"

    mkdir -p third/develop/date-lib
    "$bin" --root third/develop/date-lib init >/dev/null
    expect_error 4 show develop-date-lib
    grep -q "$library" err
    "$bin" project list --json | jq -e '.result | map(select(.slug == null)) | length == 2' >/dev/null
    "$bin" show "$library/restore-zone" --full | grep -Fxq '# Quartz dates'
    mv Develop/Date_Lib Develop/Calendar
    "$bin" --root Develop/Calendar project show --json | jq -e --arg lib "$library" '
        .result | .id == $lib and .slug == "calendar"' >/dev/null
    "$bin" --root app ref calendar/restore-zone --json | jq -e '.result | length == 2' >/dev/null
    origin=$("$bin" --root app work add "Check origin" --origin calendar/restore-zone)
    grep -Fxq -- "- ORIGIN: $library/$record" "app/.lorebin/records/$origin/RECORD.md"
    "$bin" --root app doctor
    mkdir '___' "$library"
    for dir in '___' "$library"; do
        "$bin" --root "$dir" init >/dev/null
        "$bin" --root "$dir" project show --json | jq -e '.result.slug == null' >/dev/null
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
        "$bin" --root "$dir" init >/dev/null
        mkdir "$dir/$record"
        printf '# %s\n\n- TYPE: finding\n- CREATED: 2026-12-01T00:00:00.000Z\n- FILES: src/a.zig\n\n## Findings\n\nozone found\n\nozone\n' "$dir" >"$dir/$record/RECORD.md"
    done
    printf '# ozone\n\n- TYPE: finding\n- CREATED: 2026-12-01T00:00:00.000Z\n- FILES: src/a.zig\n' >"remote/$record/RECORD.md"
    peer=$(cat peer/.lorebin/id)
    here=$(cat local/.lorebin/id)
    remote=$(cat remote/.lorebin/id)
    cp -R local other
    "$bin" project prefer other >/dev/null
    "$bin" --root local search ozone --global --json | jq -e --arg a "$here" --arg b "$remote" --arg c "$peer" '
        .result.matches | map(.project.id) == [$b,$a,$c]
        and (.[1].project.local and (.[1].project.root | endswith("/local")))
        and all(.record.path == ".lorebin/records/000000000000/RECORD.md")' >/dev/null
    "$bin" --root local search ozone --global --max-bytes 18 --json | jq -e '
        .result | .omitted == 3 and [.matches[].record.title] == ["ozone","local"]
        and .matches[0].passages == [{"heading":"","text":"ozone","line":1}]
        and .matches[1].passages == [{"heading":"Findings","text":"ozone","line":11}]' >/dev/null
    "$bin" search --project "$peer" --project "$remote" --project "$peer" --file src/a.zig --json |
        jq -e --arg b "$remote" --arg c "$peer" '.result.matches | map(.project.id) | sort == ([$b,$c] | sort)' >/dev/null
    sed 's/ozone/argon/' "peer/$record/RECORD.md" >edited
    cat edited >"peer/$record/RECORD.md"
    mv remote offline
    test -z "$("$bin" search argon --project "$peer")"
    "$bin" --root peer sync 000000000000 >/dev/null
    "$bin" --root local search argon --global >matches 2>err
    grep -q "$remote" err
    grep -Fq "$peer/000000000000  finding" matches
    grep -Fq ' · peer' matches
    grep -Fxq '  argon found' matches
    if grep -Eq 'Matched:|Path:|RECORD\.md' matches; then exit 1; fi
    "$bin" --root local search argon --global --full >matches 2>err
    grep -Fxq "  Project:          $peer" matches
    grep -Fxq "  Path:             $record/RECORD.md" matches
    grep -Fxq "  Findings:         argon found" matches
    expect_error 3 search argon --project "$remote"
    expect_error 2 search argon --local --global
)

mkdir combined
(
    cd combined
    export XDG_DATA_HOME="$tmp/combined-data"
    for dir in here peer other; do
        mkdir "$dir"
        "$bin" --root "$dir" init >/dev/null
        "$bin" --root "$dir" remember "Cache source" --slug cache --type finding >/dev/null
    done
    cd here
    here=$(cat .lorebin/id)
    peer=$(cat ../peer/.lorebin/id)
    "$bin" project connect "$peer" >/dev/null
    "$bin" --root ../peer project connect "$here" >/dev/null
    "$bin" --root ../other work add --propose "Unrelated project" >/dev/null
    local_id=$("$bin" work add --propose "Check locally" --file cache.zig --tag fix)
    sent=$("$bin" proposal send peer "Check there" --source cache -m "Reproduce.")
    incoming=$("$bin" --root ../peer proposal send here "Check here" --source cache -m "Reproduce.")
    "$bin" list --json | jq -e --arg local "$local_id" --arg in "$incoming" --arg out "$sent" '
        .result.proposals | map(.id) == [$in,$out,$local] and map(.direction) == ["received","sent","received"]
    ' >/dev/null
    "$bin" proposal edit "$sent" --add-tag fix >/dev/null
    "$bin" proposal list --both --json >combined
    jq -e --arg local "$local_id" --arg in "$incoming" --arg out "$sent" '
        .result | map(.id) == [$in,$out,$local]' combined >/dev/null
    "$bin" proposal list --both >listing
    grep -Fq "From:             $peer" listing
    grep -Fq "To:               $peer" listing
    awk '/^s-/ {print $1}' listing >ids
    jq -r '.result[].id' combined | cmp - ids
    "$bin" proposal list --both --tag fix --limit 1 --json | jq -e --arg out "$sent" '.result | map(.id) == [$out]' >/dev/null
    "$bin" proposal list --both -r -n 2 --json | jq -e --arg a "$local_id" --arg b "$sent" '.result | map(.id) == [$a,$b]' >/dev/null
    "$bin" proposal list --both -n 1 --json | jq -e --arg id "$incoming" '.result | map(.id) == [$id]' >/dev/null
    expect_error 2 proposal edit "$sent" --append Findings -m Private
    expect_error 2 proposal edit "$sent" --title "Rewrite sent proposal"
    expect_error 2 proposal edit "$incoming" -m "Rewrite received proposal"
    expect_error 2 edit "$sent"
    expect_error 2 edit "$incoming"
    expect_error 3 proposal review "$sent" -m Private
    expect_error 3 proposal reply "$incoming" -m Private
    expect_error 3 proposal reply "$local_id" -m Private
    "$bin" proposal list --both --type decision --json | jq -e '.result == []' >/dev/null
    "$bin" proposal list --json | jq -e --arg a "$incoming" --arg b "$local_id" '.result | map(.id) == [$a,$b] and all(.box == "inbox")' >/dev/null
    "$bin" proposal list --sent --tag fix --json | jq -e --arg id "$sent" '.result | map(.id) == [$id] and .[0].box == "outbox"' >/dev/null
    expect_error 2 proposal list --outbox
    expect_error 2 proposal list --ready
    expect_error 2 proposal list --both --sent
    expect_error 2 work list --inbox
    expect_error 2 proposal list --both --status open
    "$bin" proposal list --both --json | cmp - combined
    "$bin" --root ../peer proposal history "$sent" --json | jq -e '.result.history | length == 1' >/dev/null
    "$bin" proposal history "$incoming" --json | jq -e '.result.history | length == 1' >/dev/null
    "$bin" proposal dismiss "$incoming" >/dev/null
    "$bin" --root ../peer proposal dismiss "$sent" >/dev/null
    "$bin" list --json | jq -e --arg id "$local_id" '[.result.proposals[].id] == [$id]' >/dev/null
    "$bin" list --all --updated --json | jq -e '.result.counts.proposals == 3' >/dev/null
    "$bin" proposal list --both --json | jq -e --arg a "$sent" --arg b "$local_id" '.result | map(.id) == [$a,$b]' >/dev/null
    "$bin" proposal list --both --status dismissed --json | jq -e --arg a "$incoming" --arg b "$sent" '.result | map(.id) == [$a,$b]' >/dev/null
    "$bin" proposal list --both -a --json | jq -e '.result | length == 3' >/dev/null
    test -z "$("$bin" proposal list --sent)"
    "$bin" proposal list --sent --status dismissed --json | jq -e --arg id "$sent" '.result | map(.id) == [$id]' >/dev/null
    "$bin" proposal list -a -r -n 1 --json | jq -e --arg id "$local_id" '.result | map(.id) == [$id]' >/dev/null
    proposal=$("$bin" proposal send peer "Cache expiry" -t decision --subject cache.ttl --value 60 --rationale "Limit staleness" --source cache -m "Review expiry")
    "$bin" --root ../peer proposal review "$proposal" -m "Private note" >/dev/null
    "$bin" --root ../peer proposal list -t decision --json | jq -e --arg id "$proposal" '.result | map(.id) == [$id]' >/dev/null
    "$bin" show "$proposal" --full --json | jq -e '.result | .box == "outbox" and .content.decision.value == "60" and .evidence == []' >/dev/null
    "$bin" --root ../peer show "$proposal" --full --json | jq -e '.result | .box == "inbox" and .evidence[0].text == "Private note"' >/dev/null
    expect_error 2 --root ../peer proposal accept "$proposal"
    grep -q -- '--type decision' err
    expect_error 4 --root ../peer proposal accept "$proposal" --type observation
    "$bin" proposal list --sent --json | jq -e --arg id "$proposal" '.result | any(.id==$id and .status=="pending" and .record_id==null)' >/dev/null
    adopted=$("$bin" --root ../peer proposal accept "$proposal" --type decision)
    "$bin" --root ../peer resolve cache.ttl --json | jq -e '.result.value == "60"' >/dev/null
    "$bin" resolve cache.ttl --json | jq -e '.result.status == "unknown"' >/dev/null
    "$bin" proposal list --sent -t decision --status accepted --json | jq -e --arg id "$adopted" '.result[0].record_id == $id' >/dev/null
    expect_error 2 search cache --type finding --status open
    grep -q 'Only work' err
    expect_error 2 record list --type finding --status open
    grep -q 'Only work' err
    "$bin" search cache --type finding --local --json | jq -e '.result.matches | length == 1' >/dev/null
    expect_error 2 search --similar --id cache --file other
    expect_error 2 search --similar cache --id cache
    expect_error 2 search --similar --id cache --type finding
    "$bin" search --similar --local -- --id >/dev/null
    "$bin" work add "Old cache" --slug stale >/dev/null
    "$bin" show stale --json | jq -e '.result.record.title == "Old cache"' >/dev/null
    expect_error 2 show -- stale --json
    "$bin" --json show -- stale | jq -e '.result.record.slug == "stale"' >/dev/null
    expect_error 2 show stale --limit 1
    grep -q -- 'verify --stale' err
    expect_error 2 show stale --tool zig=1
    grep -q -- 'verify ID' err
    expect_error 2 record verify --stale --local
    grep -q -- 'Remove --local' err
    expect_error 2 record verify --stale --since HEAD --since HEAD
    grep -q 'only once' err
    expect_error 2 record verify --stale --limit 1 --limit 2
    grep -q 'only once' err
    expect_error 2 search --similar cache --limit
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
        "$bin" --root "$dir" init >/dev/null
        "$bin" --root "$dir" work add "Evidence" >"$dir.id"
        git -C "$dir" add .lorebin
        git -C "$dir" -c user.name=Tester -c user.email=test@example.org -c commit.gpgsign=false commit -qm "Initial records"
    done
    sender=$(cat sender/.lorebin/id)
    receiver=$(cat receiver/.lorebin/id)
    source_id=$(cat sender.id)
    propose() {
        printf 'Rebuild the cache.\n\nCheck for expired entries.\n' |
            "$bin" --root sender proposal send "$receiver" "Review cache" --source "$source_id" --stdin "$@"
    }

    (
        export XDG_DATA_HOME="$tmp/no-registry"
        expect_error 2 --root sender proposal send "$sender" Bad --source "$source_id" --stdin
        expect_error 2 --root sender proposal send "$receiver" Bad --source "$source_id"
        expect_error 2 --root sender proposal send "$receiver" Bad --stdin
        expect_error 2 --root sender proposal send "$receiver" Bad --source "$source_id" --stdin --file private
        expect_error 2 --root sender remember --propose Bad --type suggestion
        expect_error 2 --root sender remember --propose Bad --type decision --depends-on "$source_id"
        expect_error 2 --root sender work add --propose Bad --source "$source_id" --source "$source_id"
        expect_error 3 --root sender work add --propose Bad --source 999999999999
        expect_error 2 --root sender work add --propose Bad --stdin </dev/null
        expect_error 2 --root sender proposal list --both -a --status pending
        expect_error 2 --root sender proposal accept
        test ! -e "$XDG_DATA_HOME"
    )
    "$bin" --root receiver project connect "$sender" >/dev/null
    echo body | expect_error 2 --root sender proposal send "$receiver" Bad --source "$source_id" --stdin
    "$bin" --root sender project connect "$receiver" >/dev/null
    echo '<<<<<<< conflict' | expect_error 4 --root sender proposal send "$receiver" Bad --source "$source_id" --stdin
    propose >first &
    pid=$!
    propose >second
    wait "$pid"
    cmp first second
    task=$(cat first)
    note=$(propose --type finding)
    test "$("$bin" --root receiver proposal list --both)" = "$note  [pending finding]  Review cache
  From:             $sender

$task  [pending work]    Review cache
  From:             $sender"
    "$bin" --root sender proposal list --both | grep -Fxq "  To:               $receiver"
    "$bin" --root receiver show "$note" --full | grep -Fxq "  Origin:           $sender/$source_id"
    "$bin" --root receiver proposal list --both --json | jq -e --arg task "$task" --arg note "$note" '
        .result | map(.id) == [$note,$task] and all(.status == "pending" and .body == null)' >/dev/null
    "$bin" --root receiver show "$note" --full --json | jq -e '.result.body | contains("expired entries")' >/dev/null
    test "$("$bin" --root receiver work list --ready)" = "$(cat receiver.id)  [open work]       Evidence"
    "$bin" --root sender show "$task" --json | jq -e --arg recipient "$receiver" '.result.recipient == $recipient' >/dev/null
    expect_error 3 --root sender proposal dismiss "$task"
    expect_error 3 --root receiver proposal withdraw "$task"
    "$bin" --root sender proposal withdraw "$task" >/dev/null
    expect_error 4 --root receiver proposal dismiss "$task"
    replacement=$(propose)
    test "$replacement" != "$task"
    "$bin" --root receiver proposal dismiss "$note" --message "Already fixed" >/dev/null
    test "$("$bin" --root sender proposal list --both --status dismissed)" = "$note  [dismissed finding]  Review cache
  To:               $receiver
  Reason:           Already fixed"
    propose --type finding --json | jq -e --arg id "$note" '
        .result | .id == $id and .status == "dismissed" and .reason == "Already fixed"' >/dev/null
    revised=$(propose --type finding --resubmit)
    test "$revised" != "$note"
    expect_error 3 --root sender proposal request "$revised" -m "Wrong side"
    "$bin" --root receiver proposal request "$revised" --reviewer Bob -m "Which version?" >/dev/null
    "$bin" --root receiver proposal review "$revised" --reviewer Alice -m "Private review" >/dev/null
    "$bin" --root sender proposal list --both --json | jq -e --arg id "$revised" '
        .result[] | select(.id == $id) | .request == "Which version?" and .status == "pending"' >/dev/null
    "$bin" --root sender proposal reply "$revised" --section Results -m "Reproduced" >/dev/null &
    pid=$!
    printf 'Version 2\n' | "$bin" --root sender proposal reply "$revised" --stdin >/dev/null
    wait "$pid"
    "$bin" --root receiver proposal request "$revised" --reviewer Bob -m "Which version?" >/dev/null
    "$bin" --root sender show "$revised" --full --json | jq -e '
        .result | .request == null and ([.evidence[].text] | sort) == ["Reproduced","Version 2","Which version?"]' >/dev/null
    "$bin" --root sender proposal history "$revised" >timeline
    grep -Fq 'Which version?' timeline
    test "$(grep -Ec 'Private|Alice' timeline)" = 0
    revision=$("$bin" --root sender show "$source_id" --json | jq -r .result.record.revision)
    "$bin" --root sender proposal history "$revised" --json | jq -e --arg rev "$revision" --arg commit "$(git -C sender rev-parse HEAD)" '
        .result.history | map(.event) == ["submitted","changes_requested","follow_up","follow_up"]
        and map(.sequence) == [1,2,3,4] and all(.timestamp | endswith("Z"))
        and .[0].revision == $rev and .[0].commit == $commit
        and .[1].branch == null and .[1].commit == null and .[1].reviewer == "Bob"' >/dev/null
    "$bin" --root sender project disconnect "$receiver" >/dev/null
    echo body | expect_error 2 --root sender proposal send "$receiver" Bad --source "$source_id" --stdin
    "$bin" --root receiver proposal dismiss "$replacement" >/dev/null
    for dir in sender receiver; do
        "$bin" --root "$dir" search Evidence >/dev/null
        mv "$dir/.lorebin/cache" "$dir-cache"
        "$bin" --root "$dir" search Evidence >/dev/null
        test -z "$(git -C "$dir" status --porcelain)"
    done
    "$bin" --root sender proposal list --both --json >sent
    "$bin" --root receiver proposal list --both --all --json | jq -e --slurpfile sent sent '
        all(.result[]; .box == "inbox") and all($sent[0].result[]; .box == "outbox")
        and (.result | map(del(.box))) == ($sent[0].result | map(del(.box)))' >/dev/null
    "$bin" --root sender proposal list --both --status dismissed --json | jq -e '
        .result | length == 2 and .[1].reason == "Already fixed"' >/dev/null
    "$bin" --root receiver proposal list --both --json | jq -e --arg id "$revised" '.result | map(.id) == [$id]' >/dev/null
    expect_error 3 --root sender proposal accept "$revised"
    expect_error 4 --root receiver proposal accept "$note"
    expect_error 4 --root receiver proposal accept "$task"
    "$bin" --root receiver policy set acceptance disabled >/dev/null
    expect_error 2 --root receiver proposal accept "$revised"
    "$bin" --root receiver show "$revised" --full --json | jq -e '.result.status == "pending"' >/dev/null
    test -z "$(git -C receiver status --porcelain)"
    "$bin" --root receiver policy set acceptance manual >/dev/null
    git clone -q receiver clone
    mv sender offline
    "$bin" --root receiver proposal accept "$revised" >first &
    pid=$!
    "$bin" --root receiver proposal accept "$revised" >second
    wait "$pid"
    cmp first second
    accepted=$(cat first)
    "$bin" --root receiver proposal history "$revised" --json | jq -e --arg id "$accepted" --arg branch "$(git -C receiver branch --show-current)" '
        .result.history | map(.event) == ["submitted","changes_requested","review","follow_up","follow_up","accepted"]
        and .[0].revision == null and .[2].text == "Private review" and .[2].reviewer == "Alice"
        and .[2].branch == $branch and .[-1].record_id == $id and (.[-1].revision | length) == 64' >/dev/null
    "$bin" --root receiver proposal list --both --status accepted | grep -Fxq "  Record:           $accepted"
    record=".lorebin/records/$accepted/RECORD.md"
    test "$(grep -Ec 'Private review|Which version|Version 2|Alice' "receiver/$record")" = 0
    grep -Fxq -- "- ORIGIN: $sender/$source_id" "receiver/$record"
    grep -Fxq -- "- SUGGESTION: $revised" "receiver/$record"
    grep -Fxq -- "- TYPE: finding" "receiver/$record"
    "$bin" --root receiver search expired --json 2>err | jq -e --arg id "$accepted" '.result.matches[0].record.id == $id' >/dev/null
    grep -q "$sender" err
    test -z "$("$bin" --root receiver proposal list --both)"
    test "$(git -C receiver status --porcelain -uall)" = "?? $record"
    expect_error 4 --root clone proposal accept "$revised"
    test -z "$(git -C clone status --porcelain)"
    mv offline sender
    "$bin" --root sender project connect "$receiver" >/dev/null
    propose --type finding --json | jq -e --arg id "$accepted" '.result.status == "accepted" and .result.record_id == $id' >/dev/null
    test -z "$(git -C sender status --porcelain)"
    mv receiver moved
    test "$("$bin" --root moved proposal accept "$revised")" = "$accepted"
    "$bin" --root sender proposal history "$revised" --json | jq -e --arg id "$accepted" '
        .result.history | length == 5 and .[-1].record_id == $id and .[-1].revision == null
        and .[-1].event == "accepted" and .[-1].commit == null' >/dev/null
    rm "moved/$record"
    expect_error 3 --root moved proposal accept "$revised"
    test ! -e "moved/$record"
)

mkdir add-proposal
(
    cd add-proposal
    export XDG_DATA_HOME="$tmp/add-proposal-data"
    "$bin" init >/dev/null
    expect_error 2 add
    expect_error 2 add "Bad type" -t task
    expect_error 2 add "Multiple types" -t work -t finding
    expect_error 2 add "Private" --draft
    expect_error 2 add "Bad check" -t finding --require-check
    test -z "$("$bin" proposal list --all)"
    task=$("$bin" add "Improve search performance")
    echo "$task" | grep -Eq '^s-[0-9a-hjkmnp-tv-z]{12}$'
    test "$task" = "$("$bin" work add "Improve search performance" --propose)"
    "$bin" add "Improve search performance" -t work --json | jq -e --arg id "$task" '
        .result | .id == $id and .type == "work" and .status == "pending" and .box == "inbox"' >/dev/null
    "$bin" list --json | jq -e --arg id "$task" '
        .result | .work == [] and .records == [] and [.proposals[].id] == [$id]' >/dev/null
    expect_error 4 add "Improve search performance" --check
    printf '%s\n' 'echo "Compare warm and cold caches." >"$1"' >editor.sh
    export VISUAL="sh editor.sh"
    note=$("$bin" add "Measure cache hits" -e --require-check --tag benchmark --quiet)
    "$bin" show "$note" --full --json | jq -e '
        .result | .type == "work" and .tags == ["benchmark"] and (.properties | contains("CHECK: required"))
        and (.body | contains("Compare warm and cold caches."))' >/dev/null
    "$bin" work list --json | jq -e '.result == []' >/dev/null
    saved=$("$bin" proposal accept "$task")
    test "$saved" = "$("$bin" work list --quiet)"
    "$bin" add "Improve search performance" --json | jq -e --arg id "$task" '
        .result | .id == $id and .status == "accepted"' >/dev/null
)

mkdir typed-inbox
(
    cd typed-inbox
    export XDG_DATA_HOME="$tmp/typed-data"
    "$bin" init >/dev/null
    decision=$("$bin" remember "Limit retries" --type decision --subject retry.limit --when env=test --value 3 --rationale "Bound delays" --recheck "After an outage" --propose --file retry --tag policy)
    observation=$("$bin" remember "Retry counts" --metric retries=2 --command replay --propose)
    finding=$("$bin" remember "Retries work" --evidence "Replay passed" --propose)
    constraint=$("$bin" remember "Cap the wait" -t constraint --value "10 seconds" --propose)
    work=$("$bin" work add "Replay errors" --next "Check timeout" --propose)
    test "$work" = "$("$bin" add "Replay errors" --next "Check timeout")"
    test "$decision" = "$("$bin" add "Limit retries" -t decision --subject retry.limit --when env=test --value 3 --rationale "Bound delays" --recheck "After an outage" --file retry --tag policy)"
    test "$observation" = "$("$bin" add "Retry counts" --metric retries=2 --command replay)"
    test "$finding" = "$("$bin" add "Retries work" --type finding --evidence "Replay passed")"
    test "$constraint" = "$("$bin" add "Cap the wait" -t constraint --value "10 seconds")"
    test -z "$("$bin" record list --all)"
    test -z "$("$bin" proposal list --sent --all)"
    "$bin" work list --json | jq -e '.result == []' >/dev/null
    "$bin" resolve retry.limit --when env=test --json | jq -e '.result.status == "unknown"' >/dev/null
    "$bin" proposal list -r --json | jq -e '
        .result | map(.type) == ["decision","observation","finding","constraint","work"]
        and all(.state == "suggested" and .status == "pending" and .box == "inbox" and .body == null)' >/dev/null
    "$bin" proposal list -t decision --status pending -f retry --tag policy --json | jq -e --arg d "$decision" '.result | map(.id) == [$d]' >/dev/null
    "$bin" proposal list --type decision | grep -Eq '^  Proposed value: +3$'
    "$bin" show "$decision" --full | grep -Eq '^  Proposed value: +3$'
    "$bin" show "$decision" --json | jq -e '
        .result | .subject == "retry.limit" and .conditions == [{"name":"env","value":"test"}]
        and .content.decision == {"value":"3","rationale":"Bound delays","recheck":"After an outage"}' >/dev/null
    "$bin" show "$observation" --json | jq -e '.result.content.observation | .command == "replay" and .metrics == [{"name":"retries","value":2}]' >/dev/null
    "$bin" show "$finding" --json | jq -e '.result.content.finding.evidence == "Replay passed"' >/dev/null
    "$bin" show "$constraint" --json | jq -e '.result.content.constraint.rule == "10 seconds"' >/dev/null
    "$bin" show "$work" --json | jq -e '.result.content.work.next == "Check timeout"' >/dev/null
    expect_error 2 work inspect "$work"
    expect_error 2 remember "Broken" -t decision --metric retries=1 --propose
    expect_error 4 remember "Limit retries" -t decision --check
    "$bin" search --similar "Limit retries" -t decision --json | jq -e --arg d "$decision" '.result[0] | .id == $d and .scope == "inbox"' >/dev/null
    test "$("$bin" remember "Retries work" --propose --evidence "Replay passed")" = "$finding"
    expect_error 4 proposal accept "$observation" --type decision
    expect_error 2 proposal accept "$observation" --type observation --type decision
    expect_error 2 proposal accept "$decision" --json
    "$bin" proposal history "$decision" --json | jq -e '.result | .status=="pending" and .record_id==null and (.history|length)==1' >/dev/null
    test -z "$("$bin" record list --all)"
    for item in "observation:$observation" "decision:$decision" "finding:$finding" "constraint:$constraint" "work:$work"; do
        id=${item#*:}
        saved=$("$bin" proposal accept "$id" --type "${item%%:*}")
        test "$("$bin" proposal accept "$id")" = "$saved"
        "$bin" show "$id" --full --json >submission
        "$bin" show "$saved" --json | jq -e --slurpfile s submission '
            .result | .record.state == "recorded" and .record.id == $s[0].result.record_id
            and .content == $s[0].result.content and .subject == $s[0].result.subject
            and .conditions == $s[0].result.conditions' >/dev/null
    done
    test -z "$("$bin" proposal list)"
    "$bin" proposal list --status accepted --json | jq -e '.result | length == 5' >/dev/null
    old=$("$bin" show "$decision" --json | jq -r .result.record_id)
    expect_error 2 remember "Other limit" -t decision --subject other --supersedes "$old" --propose
    replacement=$("$bin" remember "Reduce retries" -t decision --subject retry.limit --when env=test --value 2 --supersedes "$old" --propose)
    measurement=$("$bin" remember "Failed after two retries" --subject retry.limit --metric retries=2 --propose)
    "$bin" proposal accept "$measurement" --type observation >/dev/null
    "$bin" recall --subject retry.limit --when env=test --limit 1 --json | jq -e --arg old "$old" '
        .result | .resolution.value=="3" and .matches[0].record.id==$old' >/dev/null
    expect_error 2 proposal accept "$replacement"
    "$bin" resolve retry.limit --when env=test --json | jq -e '.result.value == "3"' >/dev/null
    "$bin" proposal accept "$replacement" -t decision >/dev/null
    "$bin" resolve retry.limit --when env=test --json | jq -e '.result.value == "2"' >/dev/null
)

mkdir edit-proposal
(
    cd edit-proposal
    export XDG_DATA_HOME="$tmp/edit-proposal-data"
    "$bin" init >/dev/null
    source_id=$("$bin" remember "Evidence" --slug evidence)
    propose_work() {
        "$bin" work add --propose --source "$source_id" --tag cache -f src/a "$@"
    }
    proposal=$(propose_work "Check cache")
    short=$(printf '%.6s' "$proposal")
    "$bin" proposal edit "$proposal" --slug cache-check --add-tag review >/dev/null
    "$bin" proposal review "$proposal" -m "Private note" >/dev/null
    export VISUAL="sh edit.sh" EDITOR=false
    printf '%s\n' 'grep -Fxq "# Check cache" "$1" || exit 1' \
        'printf "# Check expiry\n\n## Next step\n\nRun tests.\n" >"$1"' >edit.sh
    expect_error 2 edit "$short" -m "Use proposal edit"
    "$bin" edit "$short" --json | jq -e --arg id "$proposal" '
        .result | .id == $id and .status == "pending" and .title == "Check expiry"' >/dev/null
    "$bin" show cache-check --full --json | jq -e --arg source "$source_id" '
        .result | .source == $source and .local_tags == ["review"] and .tags == ["cache"]
        and .files == ["src/a"] and .content.work.next == "Run tests."
        and [.evidence[].text] == ["Private note"]' >/dev/null
    "$bin" work list --json | jq -e '.result == []' >/dev/null
    test "$proposal" = "$(propose_work "Check expiry" --next "Run tests.")"
    original=$(propose_work "Check cache")
    test "$original" != "$proposal"
    expect_error 4 proposal edit "$original" --title "Check expiry" -m "$(printf '## Next step\n\nRun tests.')"
    "$bin" proposal dismiss "$original" >/dev/null
    expect_error 4 edit "$original"
    printf '%s\n' 'grep -Fxq "Run tests." "$1"' >edit.sh
    test "$proposal" = "$("$bin" proposal edit cache-check)"
    test "$proposal" = "$("$bin" edit "$proposal")"
    printf '%s\n' 'echo "Missing title" >"$1"' >edit.sh
    expect_error 2 proposal edit cache-check
    printf '%s\n' 'exit 1' >edit.sh
    expect_error 1 proposal edit cache-check
    expect_error 4 proposal edit cache-check --title "Conflicting label" --slug evidence
    "$bin" proposal history "$proposal" --json | jq -e '
        .result.history | map(.event) == ["submitted","review","edited"]
        and .[0].title == "Check cache" and .[0].text == ""
        and .[2].title == "Check expiry" and .[2].text == "## Next step\n\nRun tests."' >/dev/null
    export bin proposal
    printf '%s\n' '"$bin" proposal edit "$proposal" --title "Concurrent edit" >/dev/null' \
        'echo "# Stale" >"$1"' >edit.sh
    expect_error 5 edit cache-check
    "$bin" show "$proposal" --json | jq -e '.result.title == "Concurrent edit"' >/dev/null
    printf 'Final text.' | "$bin" proposal edit "$proposal" --stdin --title "Final title" >/dev/null
    "$bin" proposal edit "$proposal" -m "Temporary text." >/dev/null
    "$bin" proposal edit "$proposal" -m "Final text." >/dev/null
    "$bin" proposal history "$proposal" --json | jq -e '
        .result.history | .[-1].title == "Final title"
        and ([.[] | select(.event == "edited") | .text][-3:] == ["Final text.","Temporary text.","Final text."])' >/dev/null
    printf '%s\n' '"$bin" proposal accept "$proposal" >accepted' 'echo "# Too late" >"$1"' >edit.sh
    expect_error 4 proposal edit cache-check
    expect_error 4 proposal edit cache-check --title "Too late"
    "$bin" show "$(cat accepted)" --format markdown >saved
    grep -Fxq '# Final title' saved
    grep -Fxq 'Final text.' saved
    grep -Fxq -- "- SUGGESTION: $proposal" saved
    test -z "$(find .lorebin/cache -name 'edit-*.md')"
)

mkdir local-inbox
(
    cd local-inbox
    export XDG_DATA_HOME="$tmp/local-inbox-data"
    git init -q
    "$bin" init >/dev/null
    git add .lorebin
    git -c user.name=Tester -c user.email=test@example.org -c commit.gpgsign=false commit -qm "Initial project"
    git clone -q . ../inbox-clone
    expect_error 2 work add Bad --resubmit
    expect_error 2 work add Bad --stdin </dev/null
    task=$("$bin" work add --propose "Inspect zircon")
    test "$("$bin" work add --propose "Inspect zircon")" = "$task"
    "$bin" show "$task" --full --json | jq -e '
        .result | .sender == .recipient and .source == null and .body == "" and .type == "work"' >/dev/null
    test "$("$bin" --root ../inbox-clone proposal list --both)" = "$task  [pending work]    Inspect zircon"
    test -z "$(git status --porcelain -- .lorebin)"
    "$bin" proposal list --both --all --json | jq -e --arg task "$task" '.result | map(.id) == [$task]' >/dev/null
    expect_error 3 proposal withdraw "$task"
    "$bin" --root ../inbox-clone proposal request "$task" -m "Which checkout?" >/dev/null
    "$bin" show "$task" --json | jq -e '.result.request == "Which checkout?"' >/dev/null
    "$bin" proposal review "$task" -m "The first checkout." >/dev/null
    "$bin" --root ../inbox-clone show "$task" --json | jq -e '.result.request == null and .result.status == "pending"' >/dev/null
    for reviewer in Alice Bob Alice; do
        "$bin" proposal review "$task" --reviewer "$reviewer" -m "Confirmed." >/dev/null
    done
    "$bin" proposal history "$task" --json | jq -e '
        [.result.history[] | select(.text == "Confirmed.").reviewer] == ["Alice","Bob"]' >/dev/null
    accepted=$("$bin" proposal accept "$task")
    record=".lorebin/records/$accepted/RECORD.md"
    grep -Fxq -- "- SUGGESTION: $task" "$record"
    test "$(grep -Ec '^- (ORIGIN|SOURCE):' "$record")" = 0
    test "$("$bin" work list --ready)" = "$accepted  [open work]       Inspect zircon"

    propose_note() {
        printf '## Finding\n\nCheck the expiry.\n' |
            "$bin" remember --propose "Cache" --source "$(printf '%.6s' "$accepted")" --type finding --file src/a --tag cache --tag checks --stdin "$@"
    }
    note=$(propose_note --file src/b)
    test "$("$bin" show "$note")" = "Cache

$note · pending proposal · finding

Check the expiry.

Files
  src/a
  src/b

Tags
  cache, checks

Source
  $accepted"
    other=$(propose_note)
    test "$other" != "$note"
    "$bin" proposal dismiss "$other" >/dev/null
    test "$("$bin" show "$note" --full)" = "$note  [pending finding]
  Title:            Cache
  Source:           $accepted
  Files:            src/a, src/b
  Tags:             cache, checks

## Finding

Check the expiry."
    "$bin" show "$note" --full --json | jq -e --arg source "$accepted" '
        .result | .source == $source and .type == "finding" and (.body | contains("expiry"))' >/dev/null
    expect_error 3 --root ../inbox-clone proposal accept "$note"
    git -C ../inbox-clone checkout -qb review-cache
    "$bin" --root ../inbox-clone proposal edit "$note" --slug cache-review >/dev/null
    "$bin" --root ../inbox-clone proposal review "$note" --section Findings -m "Check again." >/dev/null
    "$bin" proposal review cache-review --section Findings -m "Check again." >/dev/null
    test "$(propose_note --file src/b)" = "$note"
    test "$("$bin" show cache-review --full | grep -c '^Check again.$')" = 1
    saved=$("$bin" proposal accept cache-review)
    "$bin" --root ../inbox-clone proposal history cache-review --json | jq -e --arg id "$saved" '
        .result.history | map(.event) == ["submitted","review","accepted"]
        and .[1].branch == "review-cache" and .[1].text == "Check again." and .[2].record_id == $id' >/dev/null
    record=".lorebin/records/$saved/RECORD.md"
    test "$(grep -Ec 'cache-review|Check again' "$record")" = 0
    grep -Fxq -- "- SOURCE: $accepted" "$record"
    grep -Fxq -- "- SUGGESTION: $note" "$record"
    grep -Fxq -- '- FILES: src/a, src/b' "$record"
    grep -Fxq -- '- TAGS: cache, checks' "$record"
    grep -Fxq -- '- TYPE: finding' "$record"
    test "$(grep -c '^- ORIGIN:' "$record")" = 0
    test -z "$("$bin" proposal list --both)"
    "$bin" record list | grep -Fxq "$saved  [finding]         Cache"
    here=$(cat .lorebin/id)
    qualified=$("$bin" work add --propose "Check zircon" --source "$here/$accepted")
    expect_error 3 --root ../inbox-clone proposal accept "$qualified"
    saved=$("$bin" proposal accept "$qualified")
    grep -Fxq -- "- SOURCE: $here/$accepted" ".lorebin/records/$saved/RECORD.md"
    long_title="Move the JUPITER environment's bytecode cache off scratch"
    first=$("$bin" work add --propose "Inspect the scratch directory")
    last=$("$bin" work add --propose "$long_title")
    "$bin" proposal list --both >listing
    printf '%s\n' "$last  [pending work]    $long_title" "$first  [pending work]    Inspect the scratch directory" | cmp - listing
    direct=$(printf '## Details\n\nDirect body.' | "$bin" remember "Direct note" --type finding --file src/a --stdin)
    grep -Fxq 'Direct body.' ".lorebin/records/$direct/RECORD.md"
    "$bin" record edit "$accepted" --slug zircon >/dev/null
    rev=$("$bin" proposal accept "$last" --into "$direct" --preview --json | jq -er .result.revision)
    "$bin" record edit "$direct" --append "Suggestion $last" -m "Already here." >/dev/null
    cp ".lorebin/records/$direct/RECORD.md" before
    expect_error 4 proposal accept "$last" --into "$direct" --preview --json
    expect_error 4 proposal accept "$last" --into "$direct" --revision "$rev"
    cmp before ".lorebin/records/$direct/RECORD.md"
    "$bin" show "$last" --json | jq -e '.result.status == "pending" and .result.record_id == null' >/dev/null
    expect_error 2 proposal accept "$first" --into zircon
    expect_error 2 proposal accept "$first" --revision invalid
    expect_error 2 proposal accept "$first" --into "$here/$accepted" --preview
    expect_error 4 proposal accept "$first" --into zircon --preview --type decision
    rev=$("$bin" proposal accept "$first" --into zircon --preview --type work --json | jq -er .result.revision)
    expect_error 4 proposal accept "$first" --into zircon --revision "$rev" --type decision
    git checkout -qb investigate
    expect_error 5 proposal accept "$first" --into zircon --revision "$rev"
    grep -Fq -- '--preview' err
    rev=$("$bin" proposal accept "$first" --into zircon --preview --json | jq -er .result.revision)
    "$bin" work finish "$("$bin" work claim zircon)" >/dev/null
    expect_error 5 proposal accept "$first" --into zircon --revision "$rev"
    "$bin" show "$first" --json | jq -e '.result.status == "pending" and .result.record_id == null' >/dev/null
    "$bin" proposal accept "$first" --into zircon --preview --json >plan
    rev=$(jq -er .result.revision plan)
    record=".lorebin/records/$accepted/RECORD.md"
    cat "$record" >expected
    jq -jr .result.text plan >>expected
    "$bin" proposal accept "$first" --into zircon --revision "$rev" >one &
    pid=$!
    "$bin" proposal accept "$first" --into "$accepted" --revision "$rev" >two
    wait "$pid"
    cmp one two
    updated=$("$bin" show "$accepted" --json | jq -er '.result.record | select(.updated > .created) | .updated')
    sed "s/^- UPDATED: .*/- UPDATED: $updated/" expected | cmp - "$record"
    expect_error 4 proposal accept "$first" --into zircon --preview
    expect_error 4 proposal accept "$first" --into "$direct" --revision "$rev"
    "$bin" --root ../inbox-clone proposal history "$first" --json | jq -e --arg id "$accepted" '
        .result.history | map(.event) == ["submitted","accepted"] and .[-1].record_id == $id
        and .[-1].branch == "investigate" and (.[-1].revision | length) == 64' >/dev/null
    "$bin" doctor
)

mkdir unfinished-blocks
(
    cd unfinished-blocks
    "$bin" init >/dev/null
    suggestion=$("$bin" work add --propose "Additional evidence")
    check_unfinished_block() {
        target=$(printf '## Example\n\n%s\nSample\n' "$1" | "$bin" work add "Check headings" --stdin)
        record=".lorebin/records/$target/RECORD.md"
        cp "$record" before
        expect_error 2 proposal accept "$suggestion" --into "$target" --preview
        for action in --append --replace; do
            expect_error 2 record edit "$target" "$action" "Next step" -m "Retry."
            grep -Fq "$record" err
            cmp before "$record"
        done
        printf '%s\n' "$2" | "$bin" record edit "$target" --append Example --stdin >/dev/null
        "$bin" record edit "$target" --append "Next step" -m "Retry." >/dev/null
        "$bin" show "$target" --json | jq -e '.result.next_step == "Retry."' >/dev/null
        "$bin" proposal accept "$suggestion" --into "$target" --preview >/dev/null
    }
    check_unfinished_block '~~~text' '~~~'
    check_unfinished_block '<!--' '-->'
)

mkdir inbox-citations
(
    cd inbox-citations
    export XDG_DATA_HOME="$tmp/inbox-citations-data"
    mkdir library
    "$bin" init >/dev/null
    "$bin" --root library init >/dev/null
    library=$(cat library/.lorebin/id)
    source_id=$("$bin" --root library work add "Restore time zone" --slug restore-zone)
    "$bin" --root library work finish "$("$bin" --root library work claim "$source_id")" >/dev/null
    target="$library/$source_id"
    expect_error 2 work add --propose Bad --source "bad_name/$source_id"
    expect_error 3 work add --propose Bad --source "p-bad/$source_id"
    expect_error 3 work add --propose Bad --source "$library/missing"
    suggestion=$("$bin" work add --propose "Check dates" --source "$library/restore-zone")
    test "$("$bin" work add --propose "Check dates" --source "$target")" = "$suggestion"
    test "$("$bin" work add --propose "Check dates" --source "$library/$(printf '%.6s' "$source_id")")" = "$suggestion"
    "$bin" proposal list --both --json | jq -e --arg target "$target" '
        .result | length == 1 and all(.sender == .recipient and .source == $target)' >/dev/null
    "$bin" show "$suggestion" --full | grep -Fxq "  Source:           $target"
    test -z "$("$bin" --root library proposal list --both --all)"
    expect_error 3 --root library show "$suggestion"
    cp -R library fork
    fork=$("$bin" --root fork project fork --json | jq -er .result.id)
    other=$("$bin" work add --propose "Check dates" --source "$fork/$source_id")
    test "$other" != "$suggestion"
    "$bin" --root library record edit "$source_id" --slug reset-zone >/dev/null
    mv library offline
    expect_error 3 work add --propose Bad --source "$target"
    accepted=$("$bin" proposal accept "$suggestion")
    test "$("$bin" proposal accept "$suggestion")" = "$accepted"
    record=".lorebin/records/$accepted/RECORD.md"
    grep -Fxq -- "- SOURCE: $target" "$record"
    grep -Fxq -- "- SUGGESTION: $suggestion" "$record"
    test "$(grep -c '^- ORIGIN:' "$record")" = 0
    mv offline library
    "$bin" ref "$library/reset-zone" --json | jq -e --arg id "$accepted" '.result | any(.id == $id)' >/dev/null
    "$bin" doctor
)

mkdir references
(
    cd references
    export XDG_DATA_HOME="$tmp/references-data"
    mkdir peer
    "$bin" --root peer init >/dev/null
    peer=$(cat peer/.lorebin/id)
    id=$(printf '%.12s' "${peer#p-}")
    target="$peer/$id"
    record=".lorebin/records/$id/RECORD.md"
    for dir in local peer; do
        mkdir -p "$dir/.lorebin/records/$id"
        printf '# Evidence in %s\n\n- TYPE: finding\n- CREATED: 2026-12-01T00:00:00.000Z\n' "$dir" >"$dir/$record"
    done
    printf '%s\n%s\n%s and %s\nbackup-%s\napp-%s\n' "$target" "../$id/RECORD.md" "$target" "$id" "$id" "${target#p-}" >local/refs.txt
    task=$("$bin" --root local work add "Review quartz" --source "$target")
    "$bin" --root local ref "$target" --json | jq -e --arg task "$task" '.result | map(.id // .line) == [$task,1,3]' >/dev/null
    "$bin" --root local doctor
    test ! -e local/.lorebin/id
    "$bin" --root local project upgrade >/dev/null
    "$bin" --root local ref "$(printf '%.6s' "$id")" --json | jq -e '.result | map(.line) == [2,3,4,5]' >/dev/null
    "$bin" --root local ref "$peer/$(printf '%.6s' "$id")" --json | jq -e --arg task "$task" '.result | map(.id // .line) == [$task,1,3]' >/dev/null
    expect_error 2 --root local work add Bad --source "bad_name/$id"
    expect_error 3 --root local work add Bad --source "p-bad/$id"
    expect_error 2 --root local work add Bad --depends-on "$target"
    expect_error 2 --root local work add Bad --supersedes "$target"
    expect_error 2 --root local work add Bad --origin "$id"
    expect_error 2 --root local work add Bad --origin "$target" --origin "$target"

    check_links() {
        expect_problems --root local --json 2>err
        jq -e --arg why "$1" --arg target "$target" '
            .result | length == 2 and all(.target == $target and .reason == $why)' issues >/dev/null
        test "$("$bin" --root local work list --ready)" = "$task  [open work]       Review quartz"
        "$bin" --root local search quartz --json | jq -e --arg task "$task" '.result.matches | map(.record.id) == [$task]' >/dev/null
    }

    mv peer moved
    contribution=$("$bin" --root local work add "Offline contribution" --origin "$target")
    "$bin" --root local work finish "$("$bin" --root local work claim "$contribution")" >/dev/null
    "$bin" --root local show "$contribution" --full | grep -Fxq -- "- ORIGIN: $target"
    check_links "project unavailable"
    expect_error 3 --root local ref "$target"
    grep -q 'Project unavailable' err
    "$bin" --root local ref "$id" >/dev/null
    "$bin" --root moved project show >/dev/null
    "$bin" --root local doctor
    cp -R moved other
    "$bin" --root other project show >/dev/null
    check_links "ambiguous project"
    expect_error 4 --root local work add Bad --source "$target"
    expect_error 4 --root local work add --propose Bad --source "$target"
    "$bin" project prefer other >/dev/null
    rm "other/$record"
    check_links "missing target"
    expect_error 3 --root local work add Bad --source "$target"
    expect_error 3 --root local work add --propose Bad --source "$target"
    mv other offline
    check_links "project unavailable"
    "$bin" project prefer moved >/dev/null
    "$bin" --root local doctor

    printf '%s\n' "- SOURCE: p-bad/$id" "- DEPENDS-ON: $target" "- SUPERSEDES: $target" >>"local/$record"
    expect_problems --root local --json
    jq -e '.result | map(.reason) | sort == ["DEPENDS-ON must be local","SUPERSEDES must be local","invalid qualified reference"]' issues >/dev/null
)

mkdir connections
(
    cd connections
    export XDG_DATA_HOME="$tmp/connections-data"
    git init -q a
    mkdir b c
    for dir in a b c; do
        "$bin" --root "$dir" init >/dev/null
        "$bin" --root "$dir" work add "Quartz in $dir" >"$dir.task"
    done
    a=$(cat a/.lorebin/id)
    b=$(cat b/.lorebin/id)
    c=$(cat c/.lorebin/id)
    check_scope() {
        checkout=$1
        expected=$2
        shift 2
        "$bin" --root "$checkout" search quartz --json "$@" |
            jq -e --arg here "$(cat "$checkout/.lorebin/id")" --arg expected "$expected" '
                .result.matches | map(.project.id // $here) | sort == ($expected | split(" ") | sort)' >/dev/null
    }

    printf ' %s \n   \n%s\n' "$b" "$a" >a/.lorebin/connections
    git -C a add .lorebin
    git -C a -c user.name=Tester -c user.email=test@example.org -c commit.gpgsign=false commit -qm "Suggest B"
    test "$("$bin" --root a project scope)" = connected
    test "$("$bin" --root a policy show --json | jq -r .result.acceptance)" = manual
    check_scope a "$a"
    "$bin" --root a project connect "$b" >/dev/null
    "$bin" --root b project connect "$c" >/dev/null
    check_scope a "$a $b"
    check_scope b "$b $c"
    check_scope c "$c"
    (export XDG_DATA_HOME="$tmp/connections/a.task"; check_scope a "$a") 2>err
    grep -q 'Could not register' err
    "$bin" --root a project connect "$c" >/dev/null
    check_scope a "$a $b $c"
    "$bin" --root a project disconnect "$c" >/dev/null
    "$bin" --root a project scope local --json | jq -e '.result.scope == "local"' >/dev/null
    check_scope a "$a"
    check_scope a "$a $b" --connected
    check_scope a "$a $b $c" --connected --depth 2
    test "$("$bin" --root a project scope)" = local
    "$bin" --root a project scope connected >/dev/null
    "$bin" --root a policy set acceptance manual --json | jq -e '.result.acceptance == "manual"' >/dev/null
    chmod 444 "$XDG_DATA_HOME/lorebin/registry.sqlite"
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
    chmod 644 "$XDG_DATA_HOME/lorebin/registry.sqlite"
    check_scope a "$a" --local
    check_scope a "$c" --project "$c"
    for command in "record list" "work list --ready"; do
        "$bin" --root a $command --json | jq -e --arg task "$(cat a.task)" '.result | map(.id) == [$task]' >/dev/null
    done
    expect_error 3 --root a show "$(cat b.task)"
    expect_error 2 --root a search quartz --connected --depth 0
    expect_error 2 --root a search quartz --depth 2
    "$bin" --root c project connect "$a" >/dev/null
    check_scope a "$a $b $c" --connected --depth 10
    cp -R b alternate
    "$bin" --root alternate project show >/dev/null
    "$bin" --root a project connections >links 2>err
    test ! -s err
    grep -Fxq "$b  [enabled]         (ambiguous)" links
    "$bin" project prefer alternate >/dev/null
    "$bin" --root a project connections | grep -Fxq "$b  [enabled]         $(realpath alternate)"
    "$bin" project list | grep -Fxq "$b  [preferred]       $(realpath alternate)"
    check_scope a "$a $b" --connected --depth 2
    "$bin" project forget alternate >/dev/null
    test -z "$(git -C a status --porcelain)"
    git clone -q a copy
    "$bin" --root copy project scope --json | jq -e '.result.scope == "connected"' >/dev/null
    "$bin" --root copy policy show --json | jq -e '.result.acceptance == "manual"' >/dev/null
    "$bin" --root copy project connections | grep -Fxq "$b  [suggested]       $(realpath b)"
    "$bin" --root copy project connections --json | jq -e --arg b "$b" '
        .result | .suggested == [$b] and .enabled == []' >/dev/null
    check_scope copy "$a"
    mkdir a/.lorebin/records/000000000000
    printf '# Broken\n\n- TYPE: work\n- CREATED: 2026-12-01T00:00:00.000Z\n' >a/.lorebin/records/000000000000/RECORD.md
    expect_error 2 --root a sync
    check_scope a "$a $b"
    rm -rf a/.lorebin/records/000000000000
    "$bin" --root a project scope local >/dev/null
    check_scope a "$a"
    mv b offline
    "$bin" --root a project connections >links 2>err
    test ! -s err
    grep -Fxq "$b  [enabled]         (unavailable)" links
    check_scope a "$a" --connected --depth 2 2>err
    grep -q "$b" err
    mv a moved
    test "$("$bin" --root moved project scope)" = local
    test "$("$bin" --root moved policy show --json | jq -r .result.acceptance)" = manual
    "$bin" --root moved policy set acceptance automatic >/dev/null
    test "$("$bin" --root moved policy show --json | jq -r .result.acceptance)" = automatic
    "$bin" --root moved policy set acceptance disabled >/dev/null
    "$bin" --root moved project connections --json | jq -e --arg b "$b" '.result.enabled == [$b]' >/dev/null
    "$bin" --root moved project disconnect "$b" >/dev/null
    "$bin" --root moved project connections --json | jq -e --arg b "$b" '
        .result | .suggested == [$b] and .enabled == []' >/dev/null
    "$bin" --root moved project connect "$c" >/dev/null
    "$bin" --root moved project fork >/dev/null
    "$bin" --root moved project connections --json | jq -e '.result.enabled == []' >/dev/null
    test "$("$bin" --root moved project scope)" = connected
    test "$("$bin" --root moved policy show --json | jq -r .result.acceptance)" = manual
)

mkdir -p clone/.lorebin
test -z "$("$bin" --root clone record list)"
"$bin" --root clone project show --json | jq -e '.result.id == null' >/dev/null
"$bin" --root clone search quartz --json | jq -e '.result.matches == []' >/dev/null
expect_error 2 --root clone search quartz --connected
test ! -e clone/.lorebin/id
expect_error 2 --root clone project fork
"$bin" --root clone project upgrade >/dev/null
legacy=$(cat clone/.lorebin/id)
"$bin" --root clone project upgrade --json | jq -e --arg id "$legacy" '.result.id == $id' >/dev/null
"$bin" --root clone work add -- "--json flag" >/dev/null
"$bin" --root clone search -- --json | grep -q -- '--json flag'
literal=$("$bin" --root clone work add -- --help)
"$bin" --root clone show "$literal" --full | grep -q '^# --help$'
expect_error 2 --root --json record list
big=$("$bin" --root clone work add "Large record")
{
    printf '\n## Findings\n\n'
    awk 'BEGIN { for (i = 0; i < 2000; i++) print "Padding that pushes the record past the read buffer." }'
    echo 'The tailmarker ends it.'
} >>"clone/.lorebin/records/$big/RECORD.md"
test -z "$("$bin" --root clone search tailmarker)"
"$bin" --root clone sync "$big" >/dev/null
test "$("$bin" --root clone search --brief tailmarker)" = "$big  Large record"
"$bin" --root clone search tailmarker --max-bytes 200000 >preview
grep -q "$big" preview
grep -q 'tailmarker ends it\.' preview
test "$(grep -c '^  ' preview)" -eq 3
"$bin" --root clone search tailmarker --full >details
grep -q 'tailmarker ends it\.' details
"$bin" --root clone search tailmarker --full --max-bytes 1 | grep -Fxq '1 passage omitted.'
mkdir -p many/.lorebin/records
i=100
while [ "$i" -lt 400 ]; do
    mkdir "many/.lorebin/records/000000000$i"
    printf '# Task %s\n\n- TYPE: work\n- CREATED: 2026-12-01T00:00:00.%03dZ\n- UPDATED: 2026-12-02T00:00:00.000Z\n- STATUS: OPEN\n' "$i" "$((499 - i))" >"many/.lorebin/records/000000000$i/RECORD.md"
    i=$((i + 1))
done
printf -- '- TAGS: sample, sample\n' >>many/.lorebin/records/000000000398/RECORD.md
"$bin" --root many record list >many.before
test -f many/.lorebin/cache/index.sqlite
"$bin" --root many record list | cmp - many.before
test -z "$("$bin" --root many search --brief update)"
"$bin" --root many search --brief open --json | jq -e '
    [.result.matches[].title] == [range(399;394;-1) | "Task \(.)"]' >/dev/null
"$bin" --root many search --brief tasks --json | jq -e '
    [.result.matches[].title] == [range(399;394;-1) | "Task \(.)"]' >/dev/null
"$bin" --root many search 'tasks open' --tag sample --brief --json | jq -e '
    [.result.matches[].title] == ["Task 398"]' >/dev/null
"$bin" --root many search tasks --json | jq -e '
    .result | .omitted == 0 and
    [.matches[].record.title] == [range(399;99;-1) | "Task \(.)"] and
    all(.matches[]; .reasons == ["stem tasks -> Task (title)"])' >/dev/null
printf '\n<!-- tasks --> ## Notes\n\nNo.\n\nTest.\n' >>many/.lorebin/records/000000000100/RECORD.md
printf '\n## Details\n\nTasks.\n\nUnrelated.\n' >>many/.lorebin/records/000000000399/RECORD.md
printf '\n## Findings\n\nA long passage about tasks.\n\nAnother passage.\n' >>many/.lorebin/records/000000000398/RECORD.md
"$bin" --root many sync >/dev/null
"$bin" --root many search tasks --max-bytes 13 --json | jq -e '
    .result | .omitted == 300 and [.matches[].record.title] == ["Task 399"]
    and .matches[0].reasons == ["term tasks (body)"]' >/dev/null
printf '\n## Tasks\n\n```\nFirst\n\nSecond\n```\n\nLast.\n' >>many/.lorebin/records/000000000397/RECORD.md
printf -- '- SOURCE: 000000000399\n- FILES: src/a.zig\n' >>many/.lorebin/records/000000000396/RECORD.md
printf '\n## Notes\n\nUse loadRecord for tasks.\n' >>many/.lorebin/records/000000000395/RECORD.md
"$bin" --root many sync >/dev/null
"$bin" --root many search tasks --file src/a.zig --max-bytes 98 --json >ranked
"$bin" --root many search "tasks nonexistentword" --file src/a.zig --max-bytes 98 --json | cmp - ranked
for terms in 'tasks details' 'task tasks' 'tasks findings unrelated' 'open tasks long test first details notes second'; do
    "$bin" --root many search "$terms" --brief --json >ranked
    "$bin" --root many search "$terms absentIdentifier" --brief --json | cmp - ranked
    for bytes in 0 98 120; do
        "$bin" --root many search "$terms" --file src/a.zig --max-bytes "$bytes" --json >ranked
        "$bin" --root many search "$terms absentIdentifier" --file src/a.zig --max-bytes "$bytes" --json | cmp - ranked
    done
done
printf '# Edited %s\n\n- TYPE: work\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n' 123 >many/.lorebin/records/000000000123/RECORD.md
rm -r many/.lorebin/records/000000000124
"$bin" --root many sync 000000000123 000000000124 >/dev/null
"$bin" --root many record list >many.after
grep -Fxq '000000000123  [open work]       Edited 123' many.after
test -z "$(grep 000000000124 many.after)"
test "$(grep -c . many.after)" = 299
"$bin" --root many search Edited | grep -q 000000000123
policy=$("$bin" --root many remember "Archive tasks" --type decision --file archive.zig)
proposal=$("$bin" --root many remember "Delete tasks" --type decision --supersedes "$policy")
printf -- '- STATUS: In Review\n' >>"many/.lorebin/records/$proposal/RECORD.md"
"$bin" --root many sync "$proposal" >/dev/null
"$bin" --root many search tasks --file archive.zig --json >ranked
jq -e --arg policy "$policy" --arg proposal "$proposal" '
    [.result.matches[:2][].record.id] == [$policy, $proposal]' ranked >/dev/null
"$bin" --root many search "tasks nonexistentword" --file archive.zig --json | cmp - ranked
rm -rf many many.before many.after
mkdir -p clone/.lorebin/records/001234567892/RECORD.md
"$bin" --root clone record list >/dev/null
expect_error 3 --root clone show 001234567892
mkdir clone/.lorebin/records/zzzzzzzzzzz0
printf '# Last\n\n- TYPE: finding\n- CREATED: 2026-12-01T00:00:00.000Z\n' >clone/.lorebin/records/zzzzzzzzzzz0/RECORD.md
chmod 000 clone/.lorebin/records/zzzzzzzzzzz0
if ! cat clone/.lorebin/records/zzzzzzzzzzz0/RECORD.md >/dev/null 2>&1; then
    "$bin" --root clone search tailmarker --max-bytes 200000 | grep -q "$big"
    "$bin" --root clone record list >/dev/null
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
expect_error 3 record list
grep -q 'lorebin init' err
"$bin" init >/dev/null
project=$(cat .lorebin/id)
test -z "$("$bin" record list)"
test "$(cat tasks/legacy)" = untouched
id=$("$bin" work add "Check versions" --tag bug)
note=$("$bin" remember "Evidence" --type finding)
expect_error 4 work claim "$note"
grep -q 'Work is unavailable' err
expect_error 2 work reopen "$note"
grep -q 'Only work can be opened or closed' err
expect_error 3 work add "Broken link" --depends-on 999999999999
"$bin" init >/dev/null
test "$project" = "$(cat .lorebin/id)"
printf '%s\n' "$id  [open work]       Check versions" "$note  [finding]         Evidence" | sort >expected
test "$(cd sub && "$bin" record list --type work)" = "$id  [open work]       Check versions"
(cd sub && "$bin" record list) | sort | cmp - expected
expect_error 3 --root sub record list
"$bin" show "$(printf '%.6s' "$note")" --json | jq -e --arg id "$note" '.version == 1 and .result.record.id == $id' >/dev/null

file=.lorebin/records/$id/RECORD.md
cat >"$file" <<'MARKDOWN'
# Check versions

- TYPE: work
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
sed 's/   OPEN/   CLOSED/' "$file" >expected
"$bin" work finish "$("$bin" work claim "$id")" --revision "$revision" >/dev/null
expect_error 5 record edit "$id" --revision "$revision" --append Findings --stdin <<EOF2
stale
EOF2
sed '/^- UPDATED: /d' "$file" >closed
sed '17,20d' expected | cmp - closed
cp expected "$file"
echo 'Check CUDA.' | "$bin" record edit "$id" --append 'Next step' --stdin >/dev/null
sed '/^Try a wheel\./a\
\
Check CUDA.
' expected >appended
sed '/^- UPDATED: /d' "$file" | cmp - appended
expect_problems
test "$(cat issues)" = "$file:18: closed task has a nonempty Next step"
expect_problems --json
jq -e --arg file "$file" '.result == [{path: $file, line: 18, reason: "closed task has a nonempty Next step", target: null}]' issues >/dev/null

printf '# Broken\n\n- TYPE: work\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n- STATUS: CLOSED\n' >"$file"
cp "$file" expected
expect_error 2 work claim "$id"
grep -q "$file:6: duplicate STATUS" err
cmp expected "$file"

sed '/^Try a wheel\./,/^Check CUDA\./d' appended >"$file"
first=$("$bin" work add "Build a wheel")
second=$("$bin" work add "Try it" --depends-on "$(printf '%.6s' "$first")" --source "$id")
"$bin" record list -t work --json | jq -e --arg a "$first" --arg b "$second" '.result | map(.id) | sort == ([$a,$b] | sort)' >/dev/null
"$bin" record list --json | jq -e '.result | map(.status // .type) | sort == ["OPEN","OPEN","finding"]' >/dev/null
"$bin" record list --status open --json | jq -e '.result | map(.status) == ["OPEN","OPEN"]' >/dev/null
test "$("$bin" record list --status closed)" = "$id  [closed work]     Check versions"
"$bin" record list --all --json | jq -e '.result | map(.status // .type) | sort == ["CLOSED","OPEN","OPEN","finding"]' >/dev/null
test "$("$bin" record list --type finding)" = "$note  [finding]         Evidence"
"$bin" record list -a --type work --json | jq -e '.result | map(.status) | sort == ["CLOSED","OPEN","OPEN"]' >/dev/null
expect_error 2 record list -a --status closed
expect_error 2 work list --ready --all
test "$("$bin" work list --ready)" = "$first  [open work]       Build a wheel"
echo 'Verified on JURECA.' | "$bin" record edit "$second" --append "Verification (2026-10-30)" --stdin >/dev/null
printf '### On JUPITER\n\nTest on JUPITER.\n' | "$bin" record edit "$second" --append 'Next step' --stdin >/dev/null
"$bin" show "$second" --json | jq -e --arg dep "$first" '
    .result | .unresolved == [$dep] and .verification == "Verified on JURECA."
    and (.next_step | contains("Test on JUPITER.")) and .progress == null' >/dev/null
mkdir -p "$tmp/outside"
printf '# Outside\n\n- TYPE: work\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: CLOSED\n' >"$tmp/outside/RECORD.md"
outside_task=$("$bin" work add "Traversal check")
printf '%s\n' "- DEPENDS-ON: $tmp/outside" >>".lorebin/records/$outside_task/RECORD.md"
"$bin" show "$outside_task" --json | jq -e --arg dep "$tmp/outside" '.result.unresolved == [$dep]' >/dev/null
rm -rf ".lorebin/records/$outside_task" "$tmp/outside"
"$bin" sync "$outside_task" >/dev/null
"$bin" work finish "$("$bin" work claim "$first")" >/dev/null
test "$("$bin" work list --ready)" = "$second  [open work]       Try it"
"$bin" doctor
printf '%s\n' "- DEPENDS-ON: $second" "- SOURCE: 999999999999" >>".lorebin/records/$first/RECORD.md"
expect_problems --json
jq -e '[.result[].reason] | sort == ["dependency cycle", "missing target"]' issues >/dev/null

mkdir -p replacements/.lorebin
(
    cd replacements
    task=$("$bin" work add "Review retention")
    note=$("$bin" remember "Restore a snapshot" --type finding)
    decision=$("$bin" remember "Keep ten snapshots" --type decision)
    update=$("$bin" remember "Restore and verify" --type finding --supersedes "$note")
    printf -- '- STATUS: APPROVED\n' >>".lorebin/records/$update/RECORD.md"
    "$bin" doctor

    expect_error 2 work add "Check retention" --supersedes "$task"
    expect_error 2 remember "Change retention" --type finding --supersedes "$decision"
    followup=$("$bin" work add "Check retention")
    mixed=$("$bin" remember "Change retention" --type finding)
    printf -- '- SUPERSEDES: %s\n' "$task" >>".lorebin/records/$followup/RECORD.md"
    printf -- '- SUPERSEDES: %s\n' "$decision" >>".lorebin/records/$mixed/RECORD.md"
    proposal=$("$bin" remember "Keep three backups" --type decision --supersedes "$decision")
    printf -- '- STATUS: PROPOSED\n' >>".lorebin/records/$proposal/RECORD.md"
    draft=$("$bin" remember "Restore from the cloud" --type finding --supersedes "$update")
    printf -- '- STATUS: Draft\n' >>".lorebin/records/$draft/RECORD.md"
    "$bin" sync >/dev/null
    "$bin" search snapshots --json | jq -e --arg decision "$decision" --arg update "$update" --arg mixed "$mixed" --arg proposal "$proposal" '
        [.result.matches[].record.id] | .[:2] == [$decision, $update] and (.[2:] | sort) == ([$mixed, $proposal] | sort)' >/dev/null
    "$bin" record list -t work --updated --json | jq -e --arg a "$task" --arg b "$followup" '.result | map(.id) | sort == ([$a,$b] | sort)' >/dev/null
    "$bin" record list --json | jq -e --arg note "$note" '(.result | length) == 7 and all(.result[]; .id != $note)' >/dev/null
    "$bin" show "$note" --json | jq -e --arg update "$update" '.result.superseded_by == [$update]' >/dev/null
    "$bin" show "$decision" --json | jq -e '.result.superseded_by == []' >/dev/null
    "$bin" search backups --json | jq -e --arg decision "$decision" --arg proposal "$proposal" '
        [.result.matches[].record.id] == [$proposal, $decision]' >/dev/null
    "$bin" search review --json | jq -e --arg task "$task" --arg followup "$followup" '
        [.result.matches[].record.id] == [$task, $followup]' >/dev/null
    sort >expected <<EOF
.lorebin/records/$followup/RECORD.md:7: work cannot supersede $task
.lorebin/records/$mixed/RECORD.md:6: cannot supersede a record of another type $decision
.lorebin/records/$proposal/RECORD.md:6: unapproved record cannot supersede $decision
.lorebin/records/$draft/RECORD.md:6: unapproved record cannot supersede $update
EOF
    expect_problems
    sort issues | cmp - expected
    expect_problems --json
    jq -r '.result[] | "\(.path):\(.line): \(.reason) \(.target)"' issues | sort | cmp - expected
)

mkdir -p multiple-replacements
(
    cd multiple-replacements
    "$bin" init >/dev/null
    note=$("$bin" remember "Original check" --type finding --slug old-check --file original.zig)
    replacement=$("$bin" remember "Current check" --type finding --supersedes "$note")
    other=$("$bin" remember "Another check" --type finding --supersedes "$note")
    citation=$("$bin" work add "Record citation" --source "$note")
    "$bin" search --local citation --json | jq -e --arg citation "$citation" --arg a "$replacement" --arg b "$other" '
        [.result.matches[].record.id] | .[0] == $citation and (.[1:] | sort) == ([$a,$b] | sort)' >/dev/null
    "$bin" show old-check --json | jq -e --arg a "$replacement" --arg b "$other" '.result.superseded_by == ([$a,$b] | sort)' >/dev/null
    "$bin" show old-check --brief --json | jq -e --arg a "$replacement" --arg b "$other" '.result.superseded_by == ([$a,$b] | sort)' >/dev/null
    "$bin" search --brief --local --type finding --file original.zig --json | jq -e --arg a "$replacement" --arg b "$other" '
        [.result.matches[].id] | sort == ([$a,$b] | sort)' >/dev/null
    "$bin" search --local --type finding --file original.zig --json | jq -e --arg a "$replacement" --arg b "$other" '
        [.result.matches[].record.id] | sort == ([$a,$b] | sort)' >/dev/null
    "$bin" record list --file original.zig --json | jq -e '.result == []' >/dev/null
    "$bin" record list --file original.zig --all --json | jq -e --arg id "$note" '.result | map(.id) == [$id]' >/dev/null
    "$bin" search --similar --local check --json | jq -e --arg a "$replacement" --arg b "$other" '
        [.result[].id] | sort == ([$a,$b] | sort)' >/dev/null
    mv .lorebin/cache ../saved-cache
    touch .lorebin/cache
    "$bin" record list --type finding --json | jq -e --arg a "$replacement" --arg b "$other" '
        [.result[].id] | sort == ([$a,$b] | sort)' >/dev/null
    "$bin" search --local --type finding --file original.zig --json | jq -e --arg a "$replacement" --arg b "$other" '
        [.result.matches[].record.id] | sort == ([$a,$b] | sort)' >/dev/null
)

mkdir -p removal/project
(
    cd removal
    run_in_checkout() {
        "$bin" --root project "$@"
    }
    run_in_checkout init >/dev/null
    project=$(cat project/.lorebin/id)
    task=$(run_in_checkout work add "Disposable task" --slug throwaway)
    note=$(run_in_checkout remember "Original check" --type finding --slug old-check)
    run_in_checkout sync >/dev/null
    run_in_checkout record remove throwaway --dry-run --json >preview
    jq -e --arg task "$task" '.result | .dry_run and (.removed | not) and .id == $task and .references == [] and .attachments == []' preview >/dev/null
    revision=$(jq -er .result.revision preview)
    run_in_checkout record edit "$task" --title "Updated task" >/dev/null
    expect_error 5 --root project record remove "$task" --revision "$revision"
    test -f "project/.lorebin/records/$task/RECORD.md"
    expect_error 2 --root project record remove "$project/$task"
    expect_error 2 --root project record remove "$project"
    expect_error 2 --root project record remove "$task" --force
    suggestion=$(run_in_checkout work add --propose "Keep suggestion")
    expect_error 2 --root project record remove "$suggestion"
    child=$(run_in_checkout work add "Check prerequisites" --depends-on "$task")
    expect_error 2 --root project record remove throwaway
    grep -Fq "$child" err
    run_in_checkout record edit "$child" --remove-dependency "$task" >/dev/null
    printf '\nSee [this task](../%s/RECORD.md).\n' "$task" >>"project/.lorebin/records/$child/RECORD.md"
    printf 'See %s/%s\n' "$project" "$task" >project/notes.md
    printf 'Keep this file.\n' >"project/.lorebin/records/$task/evidence.txt"
    code=0
    run_in_checkout record remove "$task" --dry-run --json >preview || code=$?
    test "$code" = 2
    jq -e --arg child "$child" '.result | .attachments == ["evidence.txt"] and [.references[].id] == [$child,null] and .references[1].path == "notes.md"' preview >/dev/null
    test "$(run_in_checkout record remove "$child")" = "$child"
    expect_error 2 --root project record remove throwaway
    grep -Fq notes.md err
    printf 'See p-0000000000000000/%s\n' "$task" >project/notes.md
    expect_error 2 --root project record remove throwaway
    grep -Fq evidence.txt err
    mv "project/.lorebin/records/$task/evidence.txt" evidence.txt
    revision=$(run_in_checkout show "$task" --json | jq -er .result.record.revision)
    run_in_checkout record remove throwaway --revision "$revision" --json | jq -e --arg id "$task" '.result | .removed and .id == $id' >/dev/null
    test ! -e "project/.lorebin/records/$task"
    expect_error 3 --root project record remove "$task"
    expect_error 3 --root project show throwaway
    run_in_checkout search --local Updated --json | jq -e '.result.matches == []' >/dev/null
    test "$(run_in_checkout sync)" = "Already up to date."

    citation=$(run_in_checkout work add "Record citation" --source "$project/$note")
    expect_error 2 --root project record remove "$note"
    grep -Fq "$citation" err
    test "$(run_in_checkout record remove "$citation")" = "$citation"
    replacement=$(run_in_checkout remember "Current check" --type finding --supersedes "$note")
    expect_error 2 --root project record remove old-check
    test "$(run_in_checkout record remove "$(printf '%.10s' "$replacement")")" = "$replacement"
    test "$(run_in_checkout record list --type finding --json | jq -r '.result[].id')" = "$note"
    sed 's/SLUG: old-check/SLUG: renamed/' "project/.lorebin/records/$note/RECORD.md" >edited
    mv edited "project/.lorebin/records/$note/RECORD.md"
    expect_error 4 --root project record remove old-check
    run_in_checkout sync "$note" >/dev/null
    test "$(run_in_checkout record remove renamed)" = "$note"
    test -z "$(run_in_checkout record list --all)"
    test ! -e project/.lorebin/cache/index.pending
    run_in_checkout doctor
)

mkdir -p snapshots/.lorebin
(
    cd snapshots
    original=$("$bin" work add "Original marker")
    record=".lorebin/records/$original/RECORD.md"
    expect_error 2 sync "$(printf '%.6s' "$original")"
    expect_error 2 sync ../outside
    test ! -e .lorebin/cache/index.sqlite
    test "$("$bin" sync)" = "1 added, 0 updated, 0 removed."
    test "$("$bin" sync)" = "Already up to date."
    test "$("$bin" record list)" = "$original  [open work]       Original marker"
    printf '# External marker\n\n- TYPE: work\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n- FILES: external.zig\n' >"$record"
    saved=$("$bin" work add "Separate task" --file saved.zig)
    "$bin" work list --ready | grep -Fxq "$saved  [open work]       Separate task"
    "$bin" search --file saved.zig | grep -q "$saved"
    echo 'Found beryllium.' | "$bin" record edit "$saved" --append Findings --stdin >/dev/null
    "$bin" search beryllium | grep -q "$saved"
    "$bin" work finish "$("$bin" work claim "$saved")" >/dev/null
    test "$("$bin" record list --status closed)" = "$saved  [closed work]     Separate task"
    test "$("$bin" work list --ready)" = "$original  [open work]       Original marker"
    "$bin" search original | grep -q "$original"
    "$bin" search beryllium --json | jq -e --arg id "$saved" '
        .result.matches[0].record | .id == $id and .status == "CLOSED"' >/dev/null
    test -z "$("$bin" search --file external.zig)"
    "$bin" sync --json | jq -e '.version == 1 and .result == {"added":0,"updated":1,"removed":0}' >/dev/null
    "$bin" search --file external.zig | grep -q "$original"
    test -z "$("$bin" search original)"
    printf '# Broken\n\n- TYPE: work\n- CREATED: 2026-12-01T00:00:00.000Z\n' >"$record"
    expect_error 2 sync --json
    "$bin" work list --ready | grep -q "External marker"
    "$bin" search external | grep -q "$original"
    printf '# Edited marker\n\n- TYPE: work\n- CREATED: 2000-01-01T00:00:00.000Z\n- STATUS: OPEN\n- DEPENDS-ON: %s\n' "$saved" >"$record"
    "$bin" sync "$original" >/dev/null
    test "$("$bin" work list --ready)" = "$original  [open work]       Edited marker"
    "$bin" search edited | grep -q "$original"
    dep=".lorebin/records/$saved/RECORD.md"
    printf '# Reopened\n\n- TYPE: work\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n' >"$dep"
    test "$("$bin" work list --ready)" = "$original  [open work]       Edited marker"
    "$bin" sync "$saved" >/dev/null
    test "$("$bin" work list --ready)" = "$saved  [open work]       Reopened"
    "$bin" work finish "$("$bin" work claim "$saved")" >/dev/null
    test "$("$bin" work list --ready)" = "$original  [open work]       Edited marker"
    printf '# Evidence\n\n- TYPE: finding\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: CLOSED\n' >"$dep"
    "$bin" sync "$saved" >/dev/null
    test -z "$("$bin" work list --ready)"
    rm "$dep"
    added=.lorebin/records/000000000000
    mkdir "$added"
    printf '# Arrival\n\n- TYPE: finding\n- CREATED: 2026-12-01T00:00:00.000Z\n' >"$added/RECORD.md"
    printf '\n## Findings\n\nRevised text.\n' >>"$record"
    "$bin" sync --json | jq -e '.result == {"added":1,"updated":1,"removed":1}' >/dev/null
    test "$("$bin" record list --type finding)" = "000000000000  [finding]         Arrival"
    touch "$record"
    test "$("$bin" sync)" = "Already up to date."
    rm "$added/RECORD.md"
    "$bin" sync 000000000000 >/dev/null
    test -z "$("$bin" work list --ready)"
    rm .lorebin/cache/index.sqlite
    "$bin" record list | grep -q "$original"
    "$bin" search edited | grep -q "$original"
    mv .lorebin/records removed
    "$bin" search marker | grep -q "$original"
    "$bin" sync >/dev/null
    test -z "$("$bin" search marker)"
    mv removed .lorebin/records
    echo corrupt >.lorebin/cache/index.sqlite
    recovered=$("$bin" work add "Recoverable write" 2>err)
    grep -q "$recovered.*lorebin sync" err
    "$bin" show "$recovered" | grep -q 'Recoverable write'
    test "$(cat .lorebin/cache/index.sqlite)" = corrupt
    test "$("$bin" sync)" = "2 added, 0 updated, 0 removed."
    "$bin" search recoverable | grep -q "$recovered"
    "$bin" search edited | grep -q "$original"
    rm -rf .lorebin/cache
    echo unavailable >.lorebin/cache
    expect_error 1 sync
    "$bin" record list -r -n 1 --json | jq -e --arg id "$original" '.result | map(.id) == [$id]' >/dev/null
    "$bin" record list --type work --json | jq -e --arg a "$original" --arg b "$recovered" '
        .result | map(.id) == [$b,$a] and (.[0].created > .[1].created)' >/dev/null
    test "$("$bin" work list --ready)" = "$recovered  [open work]       Recoverable write"
)

mkdir -p targeted/.lorebin
(
    cd targeted
    one=$("$bin" work add "First entry")
    two=$("$bin" work add "Second entry")
    three=$("$bin" work add "Third entry")
    test "$("$bin" sync "$one")" = "3 added, 0 updated, 0 removed."
    "$bin" search second | grep -q "$two"
    first=".lorebin/records/$one/RECORD.md"
    second=".lorebin/records/$two/RECORD.md"
    third=".lorebin/records/$three/RECORD.md"
    added=000000000000
    mkdir ".lorebin/records/$added"
    printf '# Arrival\n\n- TYPE: finding\n- CREATED: 2026-12-01T00:00:00.000Z\n' >".lorebin/records/$added/RECORD.md"
    printf '# Replacement\n\n- TYPE: finding\n- CREATED: 2026-12-01T00:00:00.000Z\n- SLUG: amended\n- TAGS: fresh\n' >"$first"
    printf '# Broken\n\n- TYPE: work\n- CREATED: 2026-12-01T00:00:00.000Z\n' >"$second"
    rm "$third"
    expect_error 2 sync "$one" bad-id
    expect_error 2 sync "$one" "$added" "$two"
    expect_error 3 show amended
    "$bin" show "$one" --full | grep -Fxq '# Replacement'
    "$bin" search first | grep -q "$one"
    test -z "$("$bin" search arrival)"
    "$bin" sync "$three" "$one" "$added" "$one" --json | jq -e '
        .result == {"added":1,"updated":1,"removed":1}' >/dev/null
    test "$("$bin" sync "$added" "$one" "$three")" = "Already up to date."
    "$bin" show amended --json | jq -e --arg id "$one" '.result.record.id == $id' >/dev/null
    "$bin" search --tag fresh replacement | grep -q "$one"
    "$bin" search second | grep -q "$two"
    "$bin" search arrival | grep -q "$added"
    test -z "$("$bin" search third)"
    expect_error 2 sync
    printf '# Repaired\n\n- TYPE: finding\n- CREATED: 2026-12-01T00:00:00.000Z\n' >"$second"
    test "$("$bin" sync)" = "0 added, 1 updated, 0 removed."
    printf '# Ignored target\n\n- TYPE: finding\n- CREATED: 2026-12-01T00:00:00.000Z\n' >outside
    ln -s "$(pwd)/outside" "$third"
    test "$("$bin" sync "$three")" = "Already up to date."
    test -z "$("$bin" search ignored)"
    printf '# Interrupted\n\n- TYPE: finding\n- CREATED: 2026-12-01T00:00:00.000Z\n' >"$second"
    touch .lorebin/cache/index.pending
    "$bin" record edit "$added" --title "Another save" >/dev/null
    "$bin" search interrupted | grep -q "$two"
    test ! -e .lorebin/cache/index.pending
)

mkdir reports
(
    cd reports
    "$bin" init >/dev/null
    expect_error 1 query 'SELECT * FROM records'
    grep -q 'lorebin sync' err
    test ! -e .lorebin/cache
    id=$("$bin" work add "Copper relay" --tag tools --file src/a.zig)
    expect_error 1 query 'SELECT * FROM records'
    test ! -e .lorebin/cache/index.sqlite
    "$bin" sync >/dev/null
    export XDG_DATA_HOME="$tmp/query-data"
    cp .lorebin/cache/index.sqlite before
    printf '# Edited\n\n- TYPE: finding\n- CREATED: 2026-12-01T00:00:00.000Z\n' >".lorebin/records/$id/RECORD.md"
    "$bin" query "SELECT char(9) || title || char(10) AS title, path, verified FROM records JOIN files USING(doc)" >out
    printf 'title\tpath\tverified\n\\tCopper relay\\n\tsrc/a.zig\tNULL\n' | cmp - out
    "$bin" query --stdin --json <<'EOF' >out
WITH hits AS (SELECT rowid AS doc FROM docs WHERE docs MATCH 'copper')
SELECT id, tag FROM hits JOIN records USING(doc) JOIN tags USING(doc);
EOF
    jq -e --arg id "$id" '.version == 1 and .result == {columns:["id","tag"],rows:[[$id,"tools"]]}' out >/dev/null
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
    test ! -e "$XDG_DATA_HOME"
    cmp before .lorebin/cache/index.sqlite
    "$bin" sync >/dev/null
    "$bin" query 'SELECT title FROM records' | grep -qx Edited
    echo corrupt >.lorebin/cache/index.sqlite
    expect_error 1 query 'SELECT * FROM records'
    test "$(cat .lorebin/cache/index.sqlite)" = corrupt
)

mkdir duplicates
(
    cd duplicates
    export XDG_DATA_HOME="$tmp/duplicate-data"
    "$bin" init >/dev/null
    first=$("$bin" work add --check "Fix cache corruption" -f src/cache)
    test "${#first}" = 12
    expect_error 4 work add --check "FIX CACHE CORRUPTION" --edit
    grep -Fq "$first  Fix cache corruption" err
    expect_error 4 work add --check "Repair cache corruption" -f src/cache
    grep -Fq "$first  Fix cache corruption" err
    test "$("$bin" record list --all --json | jq '.result | length')" = 1
    "$bin" work finish "$("$bin" work claim "$first")" >/dev/null
    code=0
    "$bin" work add --check "Fix cache corruption" --json >matches 2>err || code=$?
    test "$code" = 4
    test ! -s err
    jq -e --arg id "$first" '.result.duplicates == [{id:$id,title:"Fix cache corruption"}]' matches >/dev/null
    "$bin" work add --check "Repair cache corruption" -f other >/dev/null
    "$bin" work add --check "Improve cache tests" -f src/cache >/dev/null
    "$bin" remember --check "Fix cache corruption" --type finding >/dev/null
    "$bin" work add "Fix cache corruption" >/dev/null
    pending=$("$bin" work add --propose --check "Compare backup directories")
    expect_error 4 work add --check "Compare backup directories"
    grep -Fq "$pending" err
    expect_error 4 work add --propose --check "Fix cache corruption"
    expect_error 2 proposal send "$(cat .lorebin/id)" --check "Bad"
    "$bin" proposal dismiss "$pending" >/dev/null
    "$bin" work add --check "Compare backup directories" >/dev/null
    "$bin" work add "Repair cache corruption" -f src/cache >/dev/null
    "$bin" work add "Review cache corruption" -f src/cache >/dev/null
    exact=$("$bin" work add "Check cache corruption")
    code=0
    "$bin" work add --check "Check cache corruption" -f src/cache --json >matches || code=$?
    test "$code" = 4
    jq -e --arg id "$exact" '.result.duplicates | length == 3 and .[0].id == $id' matches >/dev/null
)

mkdir -p similar/.lorebin
(
    cd similar
    title=$("$bin" work add "Copper relay")
    both=$("$bin" work add "Copper relay" --file first --file second --file first 2>err)
    test ! -s err
    blocked=$("$bin" work add "Check wiring" --file second --depends-on "$title")
    "$bin" work add "Relays" >/dev/null
    linked=$("$bin" work add "Manual" --source "$both")
    echo "Beryllium" | "$bin" record edit "$linked" --append Findings --stdin >/dev/null
    "$bin" remember "Copper relay" --type finding --file first >/dev/null
    closed=$("$bin" work add "Copper relay" --file second)
    "$bin" work finish "$("$bin" work claim "$closed")" >/dev/null
    test ! -e .lorebin/cache/index.sqlite
    "$bin" search --similar "Copper relay" --file first --file second --json >matches 2>err
    test ! -s err
    jq -e --arg both "$both" --arg blocked "$blocked" --arg title "$title" --arg closed "$closed" '
        .result | any(.id == $title) and any(.id == $closed and .status == "CLOSED")
        and any(.type == "finding") and any(.id == $blocked and .reasons == ["file second"])
        and any(.id == $both and .reasons == ["term Copper (title)", "term relay (title)", "file first", "file second"])' matches >/dev/null
    "$bin" search --similar "Copper relay" -t work -f first -f second -n 2 --json | jq -e '
        .result | length == 2 and all(.type == "work" and .scope == "record")' >/dev/null
    "$bin" search --similar "Copper relay" --file first --file second >matches
    grep -Fxq "  Matched:          term Copper (title), term relay (title), file first, file second" matches
    grep -A1 -Fx "$closed  [closed work]" matches | grep -Fxq '  Title:            Copper relay'
    "$bin" search --similar --id "$both" --json | jq -e --arg id "$both" '.result | length > 0 and all(.id != $id)' >/dev/null
    test -z "$("$bin" search --similar "Beryllium")"
    "$bin" record list --all --json | jq -e '.result | length == 7' >/dev/null
    printf '# Glacier\n\n- TYPE: work\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n' >".lorebin/records/$linked/RECORD.md"
    test -z "$("$bin" search --similar "Glacier")"
    "$bin" sync "$linked" >/dev/null
    "$bin" search --similar "Glacier" --json | jq -e --arg id "$linked" '.result | map(.id) == [$id]' >/dev/null
    printf '# Broken\n\n- TYPE: work\n- CREATED: 2026-12-01T00:00:00.000Z\n' >".lorebin/records/$linked/RECORD.md"
    expect_error 2 sync "$linked"
    "$bin" search --similar "Glacier" | grep -q "$linked"
)

mkdir similar-inbox
(
    cd similar-inbox
    export XDG_DATA_HOME="$tmp/similar-inbox-data"
    mkdir peer
    "$bin" init >/dev/null
    "$bin" --root peer init >/dev/null
    here=$(cat .lorebin/id)
    peer=$(cat peer/.lorebin/id)
    "$bin" project connect "$peer" >/dev/null
    "$bin" --root peer project connect "$here" >/dev/null
    evidence=$("$bin" --root peer work add "Evidence")
    incoming=$(echo "Check both." | "$bin" --root peer proposal send "$here" "Copper relay" --source "$evidence" --stdin)
    other=$("$bin" work add --propose "Check wiring" --file second --file second)
    both=$("$bin" remember --propose "Copper" --type finding --file first)
    "$bin" work add --propose "Copper mine" >/dev/null
    echo "Quartz" | "$bin" work add --propose "Unrelated" --stdin >/dev/null
    dismissed=$("$bin" work add --propose "Copper relay" --file second)
    "$bin" proposal dismiss "$dismissed" >/dev/null
    previous=$("$bin" remember --propose "Copper relay" --type finding --file second)
    accepted=$("$bin" proposal accept "$previous")
    local_source=$("$bin" work add "Evidence")
    echo "Try again." | "$bin" proposal send "$peer" "Quartz" --source "$local_source" --stdin >/dev/null
    "$bin" search --similar "Copper relay" --file first --file second --file first --json >matches 2>err
    test ! -s err
    jq -e --arg a "$both" --arg b "$other" --arg c "$incoming" --arg dismissed "$dismissed" --arg accepted "$accepted" '
        .result | all(.id != $dismissed) and any(.scope == "record" and .id == $accepted) and
        (map(select(.scope == "inbox")) | map(.id)[:3] == [$a,$b,$c]
        and .[0].reasons == ["term Copper (title)", "file first"]
        and .[1].reasons == ["file second"]
        and .[2].reasons == ["term Copper (title)", "term relay (title)"])' matches >/dev/null
    "$bin" search --similar "Copper relay" --file second >matches
    grep -A1 -Fx "$incoming  [pending work]" matches | grep -Fxq '  Title:            Copper relay'
    grep -Fxq "  From:             $peer" matches
    "$bin" search --similar "Quartz" --json | jq -e '.result == []' >/dev/null
    touch unavailable
    XDG_DATA_HOME="$PWD/unavailable" "$bin" search --similar "Copper relay" --json >matches 2>err
    jq -e '.incomplete and (.result | length > 0 and all(.scope == "record"))' matches >/dev/null
    test -s err
)

mkdir similar-worktrees
(
    cd similar-worktrees
    export XDG_DATA_HOME="$tmp/similar-worktrees-data"
    git init -q -b trunk a
    "$bin" --root a init >/dev/null
    here=$(cat a/.lorebin/id)
    shared=$("$bin" --root a work add "Cobalt relay" -f src/wire)
    git -C a add .lorebin
    git -C a -c user.name=Tester -c user.email=test@example.org -c commit.gpgsign=false commit -qm "Share task"
    git -C a worktree add -q -b topic ../b
    pending=$("$bin" --root a work add --propose "Duplicate writes" -f src/cache)
    "$bin" --root b search --similar "Duplicate writes" --json | jq -e --arg id "$pending" '
        (.incomplete | not) and (.result | length == 1 and .[0].id == $id and .[0].scope == "inbox")' >/dev/null
    "$bin" --root b search --similar --id "$pending" --json | jq -e '.result == []' >/dev/null
    accepted=$("$bin" --root a proposal accept "$pending")
    "$bin" --root b search --similar "Duplicate writes" --local --json | jq -e '.result == []' >/dev/null
    "$bin" --root b search --similar "Duplicate writes" --json | jq -e --arg id "$accepted" --arg root "$(realpath a)" '
        .result | length == 1 and .[0].id == $id and .[0].scope == "record"
        and .[0].revisions[0].locations == [{root: $root, branch: "trunk"}]' >/dev/null
    "$bin" --root b search "Duplicate writes" --global --json | jq -e '.result.matches == []' >/dev/null
    "$bin" --root b search --similar Cobalt --worktrees -n 1 --json | jq -e --arg id "$shared" '
        .result | length == 1 and .[0].id == $id and (.[0].revisions | length == 1)
        and ([.[0].revisions[0].locations[].branch] | sort == ["topic","trunk"])' >/dev/null
    "$bin" --root a record edit "$shared" --title "Completed" --remove-file src/wire >/dev/null
    "$bin" --root a work finish "$("$bin" --root a work claim "$shared")" >/dev/null
    git -C b switch -q -c other
    "$bin" --root b search --similar Cobalt -n 1 --json | jq -e '
        .result[0].revisions | length == 2 and any(.status == "OPEN" and .locations[0].branch == "other")
        and any(.title == "Completed" and .status == "CLOSED" and .reasons == [] and .locations[0].branch == "trunk")' >/dev/null
    "$bin" --root a search --similar Cobalt -n 1 >matches
    grep -Fq '[2 revisions]' matches
    grep -q 'Status: .*OPEN' matches
    grep -q 'Status: .*CLOSED' matches
    "$bin" --root a search --similar Completed -f src/wire -n 1 --json | jq -e '
        .result[0] | .title == "Cobalt relay" and .reasons == ["file src/wire"]
        and (.revisions | map(.status) == ["OPEN","CLOSED"] and all(.reasons | length == 1))' >/dev/null
    unrelated=$("$bin" --root b work add "Unrelated" -f src/cache)
    "$bin" --root b search --similar --id "$unrelated" --json | jq -e --arg id "$accepted" '
        .result | length == 1 and .[0].id == $id and .[0].reasons == ["file src/cache"]' >/dev/null
    git clone -q a fork
    peer=$("$bin" --root fork project fork --json | jq -r .result.id)
    "$bin" --root fork work finish "$("$bin" --root fork work claim "$shared")" >/dev/null
    "$bin" --root fork work add --propose "Cobalt private" >/dev/null
    "$bin" --root b work add --propose "Cobalt local" >/dev/null
    "$bin" --root b project connect "$peer" >/dev/null
    "$bin" --root b search --similar Cobalt --worktrees --json | jq -e '.result | length == 2 and all(.project.local)' >/dev/null
    "$bin" --root b search --similar Cobalt --json | jq -e --arg here "$here" --arg peer "$peer" --arg id "$shared" '
        .result | length == 3 and (map(select(.scope == "inbox")) | map(.project.id) == [$here])
        and (map(select(.id == $id)) | map(.project.id) == [$here,$peer])
        and any(.project.id == $peer and .status == "CLOSED")' >/dev/null
    "$bin" --root b search --similar --id "$shared" --project "$peer" --project "$peer" --json | jq -e --arg id "$shared" '
        .result | length == 1 and .[0].id == $id and .[0].project.local == false' >/dev/null
    "$bin" --root b search --similar --id "$peer/$shared" --json | jq -e '.result == []' >/dev/null
    "$bin" --root b search --similar --id "$peer/$shared" --local --json | jq -e --arg id "$shared" '
        .result | any(.id == $id and .project.local and .status == "OPEN")' >/dev/null
    "$bin" --root b project scope local >/dev/null
    "$bin" --root b search --similar Cobalt --json | jq -e '.result | length == 2 and all(.project.local)
        and any(.revisions | length == 2)' >/dev/null
    "$bin" --root b search --similar Cobalt --project "$here" --project "$peer" --json | jq -e '.result | length == 3' >/dev/null
    "$bin" search --similar Cobalt --project "$peer" --json | jq -e '.result | length == 1 and .[0].scope == "record"' >/dev/null
    expect_error 2 --root b search --similar Cobalt --connected --project "$here"
    expect_error 2 --root b show "$shared" --worktrees
    expect_error 2 --root b search Cobalt --worktrees
    cp -R fork alternate
    "$bin" --root alternate project show >/dev/null
    "$bin" --root b search --similar Cobalt --connected --json >matches 2>err
    jq -e --arg peer "$peer" '.incomplete and .skipped[0].project == $peer and .skipped[0].reason == "Ambiguous"
        and (.result | length == 2 and all(.project.local))' matches >/dev/null
    "$bin" project prefer alternate >/dev/null
    "$bin" --root b search --similar Cobalt --connected --json | jq -e --arg path "$(realpath alternate)" '
        (.incomplete | not) and (.result | any(.revisions[].locations[].root == $path))' >/dev/null
    mv alternate offline
    "$bin" --root b search --similar Cobalt --global --json >matches 2>err
    jq -e --arg peer "$peer" '.incomplete and .skipped[0].project == $peer and (.result | all(.project.local))' matches >/dev/null
    original=$(realpath b)
    mv b missing
    "$bin" --root a search --similar Cobalt --worktrees --json >matches 2>err
    jq -e --arg path "$original" '.incomplete and .skipped[0].root == $path' matches >/dev/null
    grep -q 'Incomplete results' err
    "$bin" --root a search --similar Cobalt --local --json | jq -e '(.incomplete | not) and .skipped == []' >/dev/null
)

mkdir -p budget/.lorebin
(
    cd budget
    found=$("$bin" work add "Find the cause of the failure" --file src/main.zig)
    echo 'An early observation.' | "$bin" record edit "$found" --append Findings --stdin >/dev/null
    echo 'The cache was stale.' | "$bin" record edit "$found" --append Resolution --stdin >/dev/null
    "$bin" search stale --file src/main.zig --max-bytes 32 --json | jq -e '
        .result | .omitted == 1 and [.matches[].passages[].text] == ["The cache was stale."]' >/dev/null
    "$bin" search stale --file src/main.zig --max-bytes 80 --json | jq -e '
        .result | .omitted == 0
        and [.matches[].passages[].text] == ["An early observation.", "The cache was stale."]' >/dev/null
)

mkdir -p lines/.lorebin/records/000000000000
(
    cd lines
    record=.lorebin/records/000000000000/RECORD.md
    printf '\r\n# Copper\r\n\r\n- TYPE: finding\r\n- CREATED: 2026-12-01T00:00:00.000Z\r\n' >"$record"
    "$bin" search copper --json | jq -e '
        .result.matches[0].passages == [{"heading":"","text":"Copper","line":2}]' >/dev/null
    printf '\r\n## Findings\r\n\r\nCopper.\r\n\r\n```\r\nOne\r\n\r\nTwo\r\n```\r\n\r\nCopper.' >>"$record"
    "$bin" sync 000000000000 >/dev/null
    "$bin" search copper --json >before
    jq -e '.result.matches[0].passages | map(.line) == [9,11,17]
        and map(.text) == ["Copper.","```\r\nOne\r\n\r\nTwo\r\n```","Copper."]' before >/dev/null
    { printf '\n'; cat "$record"; } >edited
    mv edited "$record"
    "$bin" search copper --json | cmp - before
    "$bin" sync >/dev/null
    "$bin" search copper --json | jq -e '
        [.result.matches[0].passages[].line] == [10,12,18]' >/dev/null
)

mkdir -p retrieval/.lorebin
(
    cd retrieval
    title=$("$bin" work add "Checksum error" --file src/a.zig --tag releases)
    tagged=$("$bin" work add "Validate downloads" --tag checksum)
    symptoms=$("$bin" work add "Bug report")
    echo 'The checksum differs.' | "$bin" record edit "$symptoms" --append Symptoms --stdin >/dev/null
    stem=$("$bin" work add "Archive checksums")
    prose=$("$bin" work add "Verify checksums" --file src/b.zig)
    echo 'Check the checksum.' | "$bin" record edit "$prose" --append Guide --stdin >/dev/null
    related=$("$bin" work add "Archive script" --file src/a.zig --tag releases)
    echo 'Verify the checksum.' | "$bin" record edit "$related" --append Guide --stdin >/dev/null
    "$bin" work add "Unrelated" --tag releases --file src/a.zig >/dev/null
    "$bin" search "why is the checksum" --json | jq -e --arg a "$title" --arg b "$tagged" \
        --arg c "$symptoms" --arg d "$related" --arg e "$prose" --arg f "$stem" '
        .result.matches | map(.record.id) == [$a,$b,$c,$d,$e,$f]
        and .[4].reasons == ["term checksum (body)"]
        and (.[3].reasons | any(startswith("shared tag releases with ")))
        and (.[3].reasons | any(startswith("shared file src/a.zig with ")))' >/dev/null
    "$bin" search checksum --file src/b.zig --json |
        jq -e --arg id "$prose" '.result.matches[0].record.id == $id' >/dev/null
    "$bin" search "$title" --file src/b.zig --json |
        jq -e --arg id "$title" '.result.matches[0].record.id == $id' >/dev/null
    test -z "$("$bin" search 'why is the glacier melting?')"

    parser=$("$bin" work add "Inspect the parser")
    echo 'Earlier finding.' | "$bin" record edit "$parser" --append Findings --stdin >/dev/null
    printf 'Retries failed.\n\nUse HTTPServer, dependency_list and write-buffer.\n' |
        "$bin" record edit "$parser" --append Details --stdin >/dev/null
    audit=$("$bin" work add "Dependency audit")
    for query in http_server httpserver dependencyList writeBuffer; do
        "$bin" search "$query" --json | jq -e --arg id "$parser" '
            .result.matches | map(.record.id) == [$id] and
            (.[0].passages | any(.text | contains("HTTPServer")))' >/dev/null
    done
    "$bin" search "audit dependencyList" --json | jq -e --arg id "$audit" '
        .result.matches[] | select(.record.id == $id) | .reasons == ["term audit (title)"]' >/dev/null
    printf 'A server.\n\nHTTPServer.\n' | "$bin" record edit "$parser" --append Details --stdin >/dev/null
    "$bin" search HTTPServer --max-bytes 18 --json | jq -e '
        [.result.matches[].passages[].text] == ["HTTPServer."]' >/dev/null
    "$bin" search retry --max-bytes 24 --json | jq -e '
        .result | .omitted == 1 and [.matches[].passages[].text] == ["Retries failed."]
        and (.matches[0].reasons | any(startswith("stem retry -> Retries")))' >/dev/null
    "$bin" search retry --json >before
    mv .lorebin/cache old-cache
    "$bin" search retry --json | cmp - before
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

cp -R "$fixture" zenv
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
test -z "$("$bin" search unrelated)"
"$bin" search 'uv reinstalls torch' --json >"$tmp/before"
jq -e --arg id "$task" '.result.matches[0] | .record.id == $id and (.passages | length > 1)' "$tmp/before" >/dev/null
echo 'external change' >>.lorebin/records/$task/RECORD.md
"$bin" sync "$task" >/dev/null
"$bin" search external | grep -q "$task"
echo corrupt >.lorebin/cache/index.sqlite
"$bin" show "$task" >/dev/null
"$bin" search external 2>err | grep -q "$task"
test ! -s err
chmod 444 .lorebin/cache/index.sqlite
chmod 555 .lorebin/cache
"$bin" query 'SELECT id FROM records ORDER BY created, id' --json |
    jq -e --arg id "$task" '.result.rows == [[$id],["k7mx4p9q2v8d"]]' >/dev/null
"$bin" search reinstall --json | jq -e --arg id "$task" '
    .result.matches | map(.record.id) == [$id, "k7mx4p9q2v8d"]
    and (.[0].reasons | any(. == "stem reinstall -> reinstalls (title)"))
    and (.[1].reasons | any(. == ("SOURCE " + $id)))' >/dev/null
"$bin" search '2.9.1+cu128' --full | grep -q 'term 2.9.1+cu128'
chmod 755 .lorebin/cache
chmod 644 .lorebin/cache/index.sqlite

"$bin" search 'uv reinstalls torch' --file src/envbuild.zig --json | jq -e --arg task "$task" '
    .result.matches[0] | .record.id == $task and .record.status == "CLOSED"
    and (.passages | any(.text | contains("Pinning failed")))
    and (.passages | any(.text | contains("metadata-only wheels")))' >/dev/null
"$bin" search --file src/envbuild.zig --max-bytes 1 --json |
    jq -e '.result | .matches == [] and .omitted > 0' >/dev/null
rm -rf .lorebin/cache
chmod 555 .lorebin
"$bin" record list -t work --json | jq -e '.result == []' >/dev/null
"$bin" record list --json | jq -e '.result | map(.type) == ["finding"]' >/dev/null
"$bin" search --file src/envbuild.zig --json | jq -e '.result.matches | length > 0' >/dev/null
chmod 755 .lorebin
old=aaaaaaaaaaaa
mid=zzzzzzzzzzzz
new=mmmmmmmmmmmm
mkdir -p ".lorebin/records/$old" ".lorebin/records/$mid" ".lorebin/records/$new"
printf '# Old deployment rules\n\n- TYPE: decision\n- CREATED: 2026-12-01T01:00:00.000Z\n' >".lorebin/records/$old/RECORD.md"
printf '# Interim policy\n\n- TYPE: decision\n- CREATED: 2026-12-12T00:00:00.000Z\n- SUPERSEDES: %s\n' "$old" >".lorebin/records/$mid/RECORD.md"
printf '# Current policy\n\n- TYPE: decision\n- CREATED: 2026-12-12T00:00:00.000Z\n- SUPERSEDES: %s\n\n## Policy\n\nUse containers.\n' "$mid" >".lorebin/records/$new/RECORD.md"
"$bin" sync >/dev/null
printf '%s\n' decision decision finding decision 'closed work' >labels
"$bin" record list -a | cut -d '[' -f2 | cut -d ']' -f1 | cmp - labels
test -z "$("$bin" record list -t work)"
"$bin" record list -n 2 --json | jq -e --arg new "$new" '.result | map(.id) == [$new,"k7mx4p9q2v8d"]' >/dev/null
printf '%s\n' "$task" "$old" k7mx4p9q2v8d "$new" "$mid" >"$tmp/reversed"
"$bin" record list -a -r | awk '{print $1}' | cmp - "$tmp/reversed"
"$bin" record list --all --type decision --reverse -n 2 --json | jq -e --arg old "$old" --arg new "$new" '
    .result | map(.id) == [$old,$new]' >/dev/null
"$bin" record list --type decision --reverse --json | jq -e --arg new "$new" '.result | map(.id) == [$new]' >/dev/null
"$bin" show aaaa | grep -Fxq "Superseded by $new"
"$bin" show "$old" --full 2>warning | grep -Fxq '# Old deployment rules'
grep -q "Superseded by $new" warning
"$bin" show "$old" --full --json | jq -e --arg new "$new" --arg old "$old" '
    .result | .record.id == $old and .superseded_by == [$new] and (.text | startswith("# Old deployment rules"))' >/dev/null
"$bin" search deployment --json | jq -e --arg new "$new" '
    [.result.matches[].record.id] == [$new]
    and (.result.matches[0].passages | any(.text == "Use containers."))' >/dev/null
"$bin" search containers --json | jq -e --arg new "$new" '
    [.result.matches[].record.id] == [$new]' >/dev/null
printf -- '- SUPERSEDES: %s\n' "$new" >>".lorebin/records/$old/RECORD.md"
"$bin" sync "$old" >/dev/null
"$bin" record list --type decision --json | jq -e '.result | length == 3' >/dev/null
expect_problems --json
jq -e '[.result[].reason] == ["supersedes cycle"]' issues >/dev/null
rm -rf ".lorebin/records/$old" ".lorebin/records/$mid" ".lorebin/records/$new"
"$bin" sync "$old" "$mid" "$new" >/dev/null

mkdir -p src zig-pkg/sqlite
echo "// TASK($task)" >src/ref.zig
printf '// TASK(%s)\n// TODO: Leave the dependency alone\n' "$task" >zig-pkg/sqlite/sqlite3.c
"$bin" ref r3nw8 --json | jq -e '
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
printf '# Different task\n\n- TYPE: work\n- CREATED: 2026-12-01T00:00:00.000Z\n- STATUS: OPEN\n' >"$record"
"$bin" sync "$other" >/dev/null
expect_error 4 work claim r3nw8
grep -q "$task" err
grep -q "$other" err
grep -q 'STATUS: OPEN' "$record"
printf '\n<<<<<<< HEAD\nBranch A\n=======\nBranch B\n>>>>>>> topic\n' >>"$record"
expect_error 4 sync "$other"
grep -q "duplicate ID $other" err
"$bin" show "$task" >/dev/null
expect_error 4 work claim "$other"
grep -q 'STATUS: OPEN' "$record"

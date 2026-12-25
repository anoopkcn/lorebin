#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export LC_ALL=C XDG_DATA_HOME="$tmp/data"
mkdir "$tmp/project"
cd "$tmp/project"
"$bin" project --init >/dev/null
records=.lorebin/records
closed=aaaaaaaaaaaa
task=bbbbbbbbbbbb
fact=qanyb5e54zqr
note=nybaen3wwht3
bad=zzzzzzzzzzzz
mkdir "$records/$closed" "$records/$task" "$records/$fact" "$records/$note"
cat >"$records/$closed/RECORD.md" <<'RECORD'
# A previous job

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-01T00:00:00.000Z
RECORD
printf '# A blocked job\r\n\r\n- TYPE: task\r\n- STATUS: OPEN\r\n- CREATED: 2026-12-02T00:00:00.000Z\r\n- DEPENDS-ON: %s\r\n\r\n- DEPENDS-ON: example\r\n- ACTION: example\r\n' "$closed" >"$records/$task/RECORD.md"
printf 'data\n' >"$records/$task/attachment"
cat >"$records/$fact/RECORD.md" <<'RECORD'
# Test support

- TYPE: fact
- CREATED: 2026-12-25T13:13:57.626Z
- UPDATED: 2026-12-25T13:13:57.626Z
- ACTION: {"id":"create","action":"create","revision":"94e092be11cc91fd39e8df6cd23cef8b3bffd8cb14a20b20844976ce2954aca7","created":{"at":"2026-12-25T13:13:57.626Z","actor":"akc"},"data":{}}
- ACTION: {"id":"nd6b8x8txkq1","action":"verify","revision":"94e092be11cc91fd39e8df6cd23cef8b3bffd8cb14a20b20844976ce2954aca7","created":{"at":"2026-12-25T13:13:57.671Z","actor":"akc"},"due":"2027-01-01","data":{}}

A test.
RECORD
cat >"$records/$note/RECORD.md" <<'RECORD'
# Test note

- TYPE: note
- CREATED: 2026-12-25T13:13:57.642Z
- UPDATED: 2026-12-25T13:13:57.692Z
- ACTION: {"id":"create","action":"create","revision":"3e2b0b3d648b526f664db533cafdffdd5e041849c6382af25fef7348cb408519","created":{"at":"2026-12-25T13:13:57.642Z","actor":"akc"},"data":{}}
- SUPPORTS: qanyb5e54zqr@e1875ebb90d2a755e121c4f968d3d17de2dc01f9fa29b63e0398a94be32e1af8
- ACTION: {"id":"p3gxrd6mk08m","action":"edit","revision":"d3d3092a8e562f3c3f65f3648aa63cf2fcfbb31eef4df3b9460fe09e5501fc26","created":{"at":"2026-12-25T13:13:57.692Z","actor":"akc"},"data":{}}
RECORD
cp -R "$records" "$tmp/original"
mkdir "$records/$bad"
cat >"$records/$bad/RECORD.md" <<'RECORD'
# Broken action

- TYPE: note
- CREATED: 2026-12-01T00:00:00.000Z
- ACTION: {}
RECORD
if "$bin" sync --upgrade 2>"$tmp/error"; then exit 1; fi
grep -q "$bad" "$tmp/error"
mv "$records/$bad" "$tmp/bad"
diff -r "$tmp/original" "$records"
printf 'Other content\n' >>"$records/$fact/RECORD.md"
if "$bin" sync --upgrade 2>"$tmp/error"; then exit 1; fi
grep -q "$fact@" "$tmp/error"
cp "$tmp/original/$fact/RECORD.md" "$records/$fact/RECORD.md"
if "$bin" sync --upgrade --read-only 2>"$tmp/error"; then exit 1; fi
if LOREBIN_ALLOW_WRITES=sync "$bin" sync --upgrade 2>"$tmp/error"; then exit 1; fi
if "$bin" sync --upgrade "$closed" 2>"$tmp/error"; then exit 1; fi
if "$bin" sync 2>"$tmp/error"; then exit 1; fi
"$bin" sync --upgrade --dry-run --read-only --json | jq -e '.result == {dry_run:true,checked:4,upgrades:4,unknown_outcomes:1}' >/dev/null
diff -r "$tmp/original" "$records"
LOREBIN_ALLOW_WRITES=sync.upgrade "$bin" sync --upgrade --json | jq -e '.result.upgrades == 4 and .result.dry_run == false' >/dev/null
"$bin" doctor --json | jq -e '.result.counts.fix == 0' >/dev/null
"$bin" show "$closed" --full --json | jq -e '.result.workflow.result == "unknown" and .result.timeline.actions[1].created.actor == "import"' >/dev/null
test "$("$bin" list --blocked --quiet)" = "$task"
printf '%s\r\n' '- DEPENDS-ON: example' '- ACTION: example' >"$tmp/body"
tail -n 2 "$records/$task/RECORD.md" | cmp - "$tmp/body"
cmp "$records/$task/attachment" "$tmp/original/$task/attachment"
rev=$("$bin" show "$task" --history --json | jq -er '.archived[0]')
"$bin" show "$task" --revision "$rev" --format markdown | cmp - "$tmp/original/$task/RECORD.md"
statement=$("$bin" timeline "$fact" --json | jq -er '.result | select(.actions[1].statement == .statement and .actions[1].due == "2027-01-01") | .statement')
"$bin" show "$note" --full --json | jq -e --arg statement "$statement" '
    .result | .memory.links[0].revision == $statement and
    .timeline.actions[0].statement != .memory.statement and
    .timeline.actions[1].statement == .memory.statement and
    .timeline.actions[1].id == "p3gxrd6mk08m"
' >/dev/null
cp -R "$records" "$tmp/converted"
cp "$tmp/original/$note/RECORD.md" "$records/$note/RECORD.md"
"$bin" sync --upgrade --json | jq -e '.result.upgrades == 1' >/dev/null
"$bin" sync --upgrade --json | jq -e '.result.upgrades == 0' >/dev/null
diff -r "$tmp/converted" "$records"

mkdir "$records/$bad"
cat >"$records/$bad/RECORD.md" <<'RECORD'
# A reopened task

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-01T00:00:00.000Z
- ACTION: {"id":"again","action":"reopen","revision":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","created":{"at":"2026-12-03T00:00:00.000Z","actor":"tester"}}
RECORD
"$bin" sync --upgrade >/dev/null
"$bin" show "$bad" --full --json | jq -e '
    .result.workflow.result == null and
    (.result.timeline.actions | map(.action) == ["create","close","reopen"] and .[1].data.result == "unknown")
' >/dev/null
"$bin" claim "$bad" >/dev/null
if "$bin" sync --upgrade 2>"$tmp/error"; then exit 1; fi
grep -q "active claim on $bad" "$tmp/error"

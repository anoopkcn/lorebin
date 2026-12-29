#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

use_home() {
    export HOME="$tmp/$1/home" XDG_DATA_HOME="$tmp/$1/data"
    mkdir -p "$HOME"
    case "$bin" in *.exe) XDG_DATA_HOME=$(cygpath -w "$XDG_DATA_HOME") ;; esac
}

check_unchanged() {
    git status --porcelain >"$tmp/status"
    test ! -s "$tmp/status"
    "$bin" list --inbox --status pending >"$tmp/suggestions"
    "$bin" list --outbox >>"$tmp/suggestions"
    test ! -s "$tmp/suggestions"
}

export LC_ALL=C GIT_CONFIG_NOSYSTEM=1
use_home author
git init -q "$tmp/project"
cd "$tmp/project"
git config user.name Tester
git config user.email test@example.org
git config commit.gpgsign false
git config core.autocrlf false
"$bin" project --init >/dev/null
title="Date test passes alone but fails in the suite"
id=$("$bin" add "$title" --slug date-test --file tests/date.zig)
"$bin" edit date-test --append Attempts --message "Clearing the test cache did not help." >/dev/null
"$bin" edit date-test --append Verification --message "The date test fails when the time zone test runs first." >/dev/null
"$bin" edit date-test --append "Next step" --message "Check whether the time zone test restores the original setting." >/dev/null
mkdir tests
printf '%s\n' 'test "time zone" {' '    setTimeZone(.utc);' '}' >tests/date.zig
git add .lorebin/id .lorebin/.gitignore ".lorebin/records/$id" tests/date.zig
git commit -qm "$id: Save the date test investigation"

use_home reader
git clone -q --no-local . "$tmp/checkout"
cd "$tmp/checkout"
test ! -e .lorebin/cache
"$bin" sync >/dev/null
matches=$("$bin" recall --broad --titles "passes alone")
test "$matches" = "$id [task] $title · date-test"
"$bin" show "${matches%% *}" --brief >"$tmp/summary"
grep -Fq 'Clearing the test cache did not help.' "$tmp/summary"
grep -Fq 'The date test fails when the time zone test runs first.' "$tmp/summary"
grep -Fq 'Check whether the time zone test restores the original setting.' "$tmp/summary"
check_unchanged

use_home author
cd "$tmp/project"
printf '%s\n' 'test "time zone" {' '    const original = getTimeZone();' '    defer setTimeZone(original);' '    setTimeZone(.utc);' '}' >tests/date.zig
"$bin" finish "$("$bin" claim date-test)" --message "Restoring the original time zone made the tests pass in both orders." >/dev/null
git commit -qam "$id: Restore the time zone after the test"

use_home reader
cd "$tmp/checkout"
git pull -q --ff-only
"$bin" sync >/dev/null
"$bin" recall --line tests/date.zig:3 >"$tmp/line"
grep -Fq "names task $id." "$tmp/line"
"$bin" show "$id" --full >"$tmp/record"
grep -Fxq -- '- STATUS: CLOSED' "$tmp/record"
grep -Fxq 'Clearing the test cache did not help.' "$tmp/record"
grep -Fxq 'Restoring the original time zone made the tests pass in both orders.' "$tmp/record"
check_unchanged

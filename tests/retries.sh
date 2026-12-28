#!/bin/sh
set -eu
bin=$(realpath "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" XDG_DATA_HOME="$tmp/data" LOREBIN_AGENT=alice LC_ALL=C
unset LOREBIN_READ_ONLY LOREBIN_ALLOW_WRITES LOREBIN_TOKEN
mkdir "$HOME" "$tmp/project"
cd "$tmp/project"

expect_reused() {
    code=0
    "$bin" "$@" --json >"$tmp/out" 2>"$tmp/error" || code=$?
    test "$code" = 5
    jq -e '.error.code == "KeyReused"' "$tmp/error" >/dev/null
}

repeat_request() {
    "$bin" "$@" --json >"$tmp/first"
    "$bin" "$@" --json | cmp - "$tmp/first"
}

"$bin" project --init >/dev/null
"$bin" help add --json | jq -e '.result | .retryable and .retryable_operations == ["add","add.claim"]' >/dev/null
"$bin" help edit --json | jq -e '.result.retryable_operations == ["edit"]' >/dev/null
"$bin" help remove --json | jq -e '.result.retryable_operations == ["remove"]' >/dev/null
printf 'first' >artifact
"$bin" add Check --type note --file artifact --verified now --unique --request-id add --json >"$tmp/saved"
printf 'second' >artifact
"$bin" add Check --type note --file artifact --verified now --unique --request-id add --json | cmp - "$tmp/saved"
expect_reused add Changed --type note --file artifact --verified now --unique --request-id add
id=$(jq -er .result.id "$tmp/saved")
revision=$(jq -er .result.revision "$tmp/saved")
repeat_request edit "$id" --title Revised --revision "$revision" --request-id edit
expect_reused edit "$id" --title Different --revision "$revision" --request-id edit
repeat_request edit "$id" --title Another --request-id implicit
repeat_request remove "$id" --revision "$(jq -er .result.revision "$tmp/first")" --request-id remove
test ! -e ".lorebin/records/$id"
"$bin" add Check --type note --file artifact --verified now --unique --request-id add --json | cmp - "$tmp/saved"
test ! -e ".lorebin/records/$id"
printf 'one' | "$bin" add Body --type note --stdin --request-id text --json >"$tmp/body"
printf 'one' | "$bin" add Body --type note --stdin --request-id text --json | cmp - "$tmp/body"
printf 'two' | expect_reused add Body --type note --stdin --request-id text
"$bin" add Other --type note --agent bob --request-id text >/dev/null
task=$("$bin" add Job --file artifact)
claim=$("$bin" claim "$task")
revision=$("$bin" show "$task" --json | jq -er .result.record.revision)
repeat_request finish "$claim" --verified now --revision "$revision" --request-id done
expect_reused finish "$claim" --result cancelled --verified now --revision "$revision" --request-id done
"$bin" add Concurrent --type fact --unique --verified now --request-id parallel --json >"$tmp/a" &
a=$!
"$bin" add Concurrent --type fact --unique --verified now --request-id parallel --json >"$tmp/b" &
b=$!
wait "$a"
wait "$b"
cmp "$tmp/a" "$tmp/b"

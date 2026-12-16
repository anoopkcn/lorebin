#!/bin/sh
set -eu
umask 077
name=$1
shift
start=$(date +%s)
sh tests/agents/prepare.sh "$@"
trial=$(realpath "$2")
repo="$trial/repo"
export CODEX_HOME="${CODEX_HOME:-$HOME/.codex}"
export HOME="$trial/home" XDG_DATA_HOME="$trial/data" TMPDIR="$trial/tmp" LC_ALL=C
mkdir "$TMPDIR"
unset CODEX_THREAD_ID CODEX_SESSION_ID
(
    cd "$repo"
    zig build
    zig build test
)
ready=$(date +%s)
sh tests/agents/prompt.sh "$trial" "$name" >"$trial/prompt"
(
    cd "$repo"
    status=0
    timeout -k 10 600 codex exec --ephemeral --json --ignore-user-config \
        --sandbox workspace-write --add-dir "$trial" -m gpt-6.3-astra -c 'model_reasoning_effort="xhigh"' \
        --output-last-message "$trial/answer" - <"$trial/prompt" || status=$?
    echo "$status" >"$trial/status"
) | jq -nc '
    reduce inputs as $event ({commands:0, seen:[]};
        if $event.type == "turn.completed" then .usage = $event.usage
        elif $event.type == "item.completed" and $event.item.type == "command_execution" then
            .commands += 1 |
            .seen += [($event.item.aggregated_output // "") | scan("\\b00[0-9a-z]{10}\\b")]
        elif $event.type == "turn.failed" then .error = $event.error.message
        else . end)
    | .seen |= unique' >"$trial/metrics"
end=$(date +%s)
if [ "$(cat "$trial/status")" != 0 ]; then
    cat "$trial/metrics" >&2
    exit 1
fi
test -s "$trial/answer"
jq -ce --arg name "$name" --arg mode "$1" --argjson setup "$((ready-start))" --argjson time "$((end-ready))" '
    select(.usage.input_tokens != null and .usage.cached_input_tokens != null and .usage.output_tokens != null) |
    . + {$name, $mode, $setup, $time}' "$trial/metrics" >"$trial/result"
cat "$trial/result"
if [ -f "$trial/candidate" ] && ! git -C "$repo" diff --quiet; then
    test "$(git -C "$repo" diff --no-ext-diff | git hash-object --stdin)" = "$(cat "$trial/reviewed")"
fi

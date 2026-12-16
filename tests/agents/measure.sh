#!/bin/sh
set -eu
export LC_ALL=C
printf 'trial\tcase\tcondition\tsetup_s\telapsed_s\tcommands\tinput\tcached_input\tuncached_input\toutput\treasoning_output\ttotal\tadded_bytes\testimated_tokens\tlookups\tempty\treview\n'
for trial do
    test "$(git -C "$trial/repo" rev-parse HEAD)" = e56bc223b72df543f180d7a90e5ec80c65d2f0e4
    review=na
    if test -f "$trial/candidate" && ! git -C "$trial/repo" diff --quiet; then
        review=missing
        if test -f "$trial/reviewed"; then
            review=stale
            if test "$(git -C "$trial/repo" diff --no-ext-diff | git hash-object --stdin)" = "$(cat "$trial/reviewed")"; then
                review=current
            fi
        fi
    fi
    log="$trial/lookups.tsv"
    if test ! -f "$log"; then log=/dev/null; fi
    extra=$(sed '1,/^Work only in /d' "$trial/prompt" | wc -c)
    stats=$(awk -F '\t' -v instructions="$extra" '
        $1 == "line" { instructions -= $3 }
        { bytes += $3; tokens += int(($3+3)/4); if (!$4) empty++ }
        END {
            if (instructions < 0) exit 1
            printf "[%d,%d,%d,%d]", bytes+instructions, tokens+int((instructions+3)/4), NR, empty
        }
    ' "$log")
    jq -er --arg trial "${trial##*/}" --argjson stats "$stats" --arg review "$review" '
        .usage as $u |
        [ $trial, .name, .mode, .setup, .time, .commands, $u.input_tokens, $u.cached_input_tokens,
          ($u.input_tokens - $u.cached_input_tokens), $u.output_tokens, ($u.reasoning_output_tokens // "na"),
          ($u.input_tokens + $u.output_tokens),
          $stats[], $review ] | @tsv
    ' "$trial/result"
done

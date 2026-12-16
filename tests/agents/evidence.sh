#!/bin/sh
set -eu
export LC_ALL=C
printf 'trial\toperation\texit\tbytes\trecords\n'
for trial do
    id=${trial##*/}
    mode=$(jq -er .mode "$trial/result")
    seen=$(jq -er '.seen | sort | join(" ")' "$trial/result")
    log="$trial/lookups.tsv"
    if test "$mode" = git; then
        test ! -f "$trial/lookup.sh"
        test ! -e "$trial/repo/.lorebin"
        test ! -f "$log"
        test -z "$seen"
        continue
    fi
    if test "$mode" = automatic; then
        name=$(jq -er .name "$trial/result")
        target=$(awk -F '\t' -v name="$name" '$1 == name {print $4}' tests/agents/cases.tsv)
        first=$(awk -F '\t' 'NR == 1 && $1 == "line" && $2 == 0 {print ($4 ? $4 : "-")}' "$log")
        if test -z "$target" || test "$first" != "$target"; then
            echo "$id has unexpected starting evidence" >&2
            exit 1
        fi
        if test "$first" != -; then grep -Fq "$first" "$trial/prompt"; fi
    fi
    if test ! -f "$log"; then log=/dev/null; fi
    returned=$(awk '$1 != "line" {for (i=4;i<=NF;i++) print $i}' "$log" | sort -u | paste -sd ' ' -)
    if test "$returned" != "$seen"; then
        echo "$id returned different record IDs from those in command output" >&2
        exit 1
    fi
    awk -F '\t' -v id="$id" '{print id "\t" $0 ($4 == "" ? "-" : "")}' "$log"
done

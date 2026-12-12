#!/bin/sh
set -eu
bin=$(realpath "$1")
guide=$(realpath skills/lorebin/SKILL.md)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
"$bin" skill show | cmp - "$guide"
"$bin" skill show --json | jq -j '.result' | cmp - "$guide"

#!/bin/sh
set -eu
cd "$(dirname "$0")"
service=../tmp/history
test -x "$service/lookup"
if test "${1:-}" = review; then
    for dir in src tests skills; do
        test -d "$dir" || continue
        rsync -ac --delete "$dir/" "$service/$dir/"
    done
    rsync -ac README.md build.zig build.zig.zon "$service/"
    git -C "$service" status --porcelain --untracked-files=no >/dev/null
fi
cd "$service"
exec ./lookup "$@"

#!/bin/sh
set -eu

export LC_ALL=C
version=$(sed -n 's/^ *\.version = "\([^"]*\)",$/\1/p' build.zig.zon)
test -n "$version"
test "${1#v}" = "$version"
if test "${2-}" = --pack; then
    releases=$(realpath "$3")
    (cd "$releases" && shasum -a 256 *.tar.gz *.zip >SHA256SUMS)
else
    releases=$(realpath zig-out/releases)
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
list_tar() {
    if [ "$(uname -s)" = Darwin ]; then
        /usr/bin/tar --options 'tar:!mac-ext' -tzf "$1"
    else
        tar -tzf "$1"
    fi
}

(cd "$releases" && shasum -a 256 --strict -c SHA256SUMS)
for arch in aarch64 x86_64; do
    for os in linux macos; do
        archive="lorebin-$arch-$os.tar.gz"
        list_tar "$releases/$archive" >"$tmp/contents"
        test "$(sort "$tmp/contents")" = "$(printf 'LICENSE\nlorebin')"
        mkdir "$tmp/$archive"
        tar -xzf "$releases/$archive" -C "$tmp/$archive"
        cmp "$tmp/$archive/LICENSE" LICENSE
        test -x "$tmp/$archive/lorebin"
        printf '%s\n' "$archive" >>"$tmp/expected"
    done
done
archive=lorebin-x86_64-windows.zip
unzip -tq "$releases/$archive"
test "$(unzip -Z1 "$releases/$archive" | sort)" = "$(printf 'LICENSE\nlorebin.exe')"
unzip -p "$releases/$archive" LICENSE | cmp - LICENSE
printf '%s\n' "$archive" >>"$tmp/expected"
awk '{print $2}' "$releases/SHA256SUMS" | sort | cmp - "$tmp/expected"

cat > "$tmp/curl" <<'CURL'
#!/bin/sh
set -eu
case "$4" in
    https://github.com/anoopkcn/lorebin/releases/latest/download/*) ;;
    *) exit 1 ;;
esac
cp "$releases/${4##*/}" "$3"
if [ -n "${corrupt:-}" ] && [ "${4##*/}" != SHA256SUMS ]; then
    echo corrupt >> "$3"
fi
CURL
chmod +x "$tmp/curl"
export releases
export PATH="$tmp:$PATH"
export LOREBIN_INSTALL_DIR="$tmp/test bin"
bin="$LOREBIN_INSTALL_DIR/lorebin"
sh install.sh
test "$("$bin" --version)" = "lorebin $version"
sh tests/smoke.sh "$bin"
"$bin" skill | cmp - skills/lorebin/guide.md
"$bin" --root "$tmp" skill --setup --project --agent codex
cmp skills/lorebin/SKILL.md "$tmp/.agents/skills/lorebin/SKILL.md"

previous=$(git describe --tags --abbrev=0 --match 'v*' --exclude "v$version") || {
    echo "Fetch the earlier release tags to test the skill upgrade" >&2
    exit 1
}
if test "$previous" = v0.18.1; then
    mkdir "$tmp/upgrade"
    git archive "$previous" .lorebin >"$tmp/records.tar"
    tar -xf "$tmp/records.tar" -C "$tmp/upgrade"
    (
        export XDG_DATA_HOME="$tmp/data"
        cd "$tmp/upgrade"
        "$bin" sync --upgrade --dry-run --json | jq -e '.result.upgrades == 205 and .result.unknown_outcomes == 122'
        test ! -e .lorebin/state
        "$bin" sync --upgrade --json | jq -e '.result.upgrades == 205'
        "$bin" doctor --json | jq -e '.result.counts.fix == 0 and .result.checked == 205'
        "$bin" sync --upgrade --dry-run --json | jq -e '.result.upgrades == 0'
    )
fi
git show "$previous:skills/lorebin/SKILL.md" >"$tmp/.agents/skills/lorebin/SKILL.md"
if ! "$bin" --root "$tmp" skill --setup --project --agent codex; then
    digest=$(shasum -a 256 "$tmp/.agents/skills/lorebin/SKILL.md" | cut -d ' ' -f 1)
    echo "Setup cannot upgrade the skill from $previous. Add $digest to previous_sha256 in src/interfaces/cli/skill.zig" >&2
    exit 1
fi
cmp skills/lorebin/SKILL.md "$tmp/.agents/skills/lorebin/SKILL.md"

echo previous > "$bin"
if corrupt=yes sh install.sh 2>"$tmp/error"; then
    echo "The installer accepted a corrupt archive" >&2
    exit 1
fi
grep -q 'SHA-256 mismatch' "$tmp/error"
test "$(cat "$bin")" = previous

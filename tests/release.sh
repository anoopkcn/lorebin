#!/bin/sh
set -eu

export LC_ALL=C
version=$(sed -n 's/^ *\.version = "\([^"]*\)",$/\1/p' build.zig.zon)
test -n "$version"
test "${1#v}" = "$version"
releases=$(realpath zig-out/releases)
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
test "$("$bin" version)" = "lorebin $version"
sh tests/smoke.sh "$bin"
sed -n '/^# /,$p' skills/lorebin/SKILL.md >"$tmp/guide.md"
"$bin" skill show | cmp - "$tmp/guide.md"
for file in skills/lorebin/references/*.md; do
    topic=${file##*/}
    "$bin" skill show "${topic%.md}" | cmp - "$file"
done

echo previous > "$bin"
if corrupt=yes sh install.sh 2>"$tmp/error"; then
    echo "The installer accepted a corrupt archive" >&2
    exit 1
fi
grep -q 'SHA-256 mismatch' "$tmp/error"
test "$(cat "$bin")" = previous

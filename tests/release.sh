#!/bin/sh
set -eu

releases=$(realpath zig-out/releases)
for arch in aarch64 x86_64; do
    for os in linux macos; do
        archive="lorebin-$arch-$os.tar.gz"
        tar -tzf "$releases/$archive" LICENSE lorebin >/dev/null
        grep -Fq "  $archive" "$releases/SHA256SUMS"
    done
done
archive=lorebin-x86_64-windows.zip
unzip -tq "$releases/$archive"
test "$(unzip -Z1 "$releases/$archive" | LC_ALL=C sort)" = "$(printf 'LICENSE\nlorebin.exe')"
unzip -p "$releases/$archive" LICENSE | cmp - LICENSE
grep -Fq "  $archive" "$releases/SHA256SUMS"
(cd "$releases" && shasum -a 256 -c SHA256SUMS)

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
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
test "$("$bin" version)" = "lorebin ${1#v}"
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

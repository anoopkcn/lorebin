#!/bin/sh
set -eu

fail() {
    printf 'install.sh: %s\n' "$1" >&2
    exit 1
}

main() {
    dir=${LOREBIN_INSTALL_DIR:-"$HOME/.local/bin"}
    case "$(uname -s)" in
        Linux) os=linux ;;
        Darwin) os=macos ;;
        *) fail "No release for $(uname -s). Build Lorebin from source." ;;
    esac
    case "$(uname -m)" in
        x86_64|amd64) arch=x86_64 ;;
        aarch64|arm64) arch=aarch64 ;;
        *) fail "No release for $(uname -m). Build Lorebin from source." ;;
    esac

    archive="lorebin-$arch-$os.tar.gz"
    url=https://github.com/anoopkcn/lorebin/releases/latest/download
    mkdir -p "$dir"
    [ ! -d "$dir/lorebin" ] || fail "$dir/lorebin is a directory."
    # Stage beside the destination so the final rename is atomic.
    tmp=$(mktemp -d "$dir/.lorebin.XXXXXX")
    trap 'rm -rf "$tmp"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    echo "Downloading $url/$archive"
    curl -fsSL -o "$tmp/$archive" "$url/$archive"
    curl -fsSL -o "$tmp/SHA256SUMS" "$url/SHA256SUMS"
    expected=$(awk -v name="$archive" '$2 == name {print $1}' "$tmp/SHA256SUMS")
    [ -n "$expected" ] || fail "No checksum for $archive"
    if command -v sha256sum >/dev/null 2>&1; then
        actual=$(sha256sum < "$tmp/$archive")
    else
        actual=$(shasum -a 256 < "$tmp/$archive")
    fi
    [ "${actual%% *}" = "$expected" ] || fail "SHA-256 mismatch for $archive"

    tar -xzf "$tmp/$archive" -C "$tmp" lorebin
    version=$("$tmp/lorebin" version) || fail "Lorebin does not run on this system."
    mv -f "$tmp/lorebin" "$dir/lorebin"
    echo "Installed $version as $dir/lorebin"
    case ":$PATH:" in
        *":$dir:"*) ;;
        *) echo "Add $dir to your PATH in your shell's startup file." ;;
    esac
}

# A truncated download of this script must not start the installation.
main

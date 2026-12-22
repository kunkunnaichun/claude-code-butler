#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
key="${BUTLER_SIGNING_KEY:-$HOME/.config/claude-code-butler-release/ed25519.key}"
version=$(sed -n 's/^SHORT_VERSION="\(.*\)"/\1/p' scripts/build.sh)
base="ClaudeCodeButler-$version-arm64"
tmp=$(mktemp -d "$PWD/dist/.dmg.XXXXXXXX")
mount="$tmp/volume"
cleanup() {
    if mount | grep -Fq " on $mount ("; then
        hdiutil detach "$mount" || return
    fi
    rm -r "$tmp"
}
trap cleanup EXIT
swift scripts/verify.swift "dist/release/$base.zip"
ditto -x -k "dist/release/$base.zip" "$tmp/payload"
app="$tmp/payload/Claude Code 管家.app"
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$version"
codesign --verify --strict --deep "$app"
python3 scripts/installer/background.py "$tmp" "$version"
dmgbuild -s scripts/installer/layout.py -D "app=$app" -D "background=$tmp/Install.png" "Claude Code 管家 $version" "$tmp/$base.dmg"
hdiutil verify "$tmp/$base.dmg" >/dev/null
mkdir "$mount"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$tmp/$base.dmg" >/dev/null
test "$(readlink "$mount/Applications")" = /Applications
test -s "$mount/.DS_Store"
test -s "$mount/.background.tiff"
codesign --verify --strict --deep "$mount/Claude Code 管家.app"
ditto "$mount/Claude Code 管家.app" "$tmp/installed.app"
"$tmp/installed.app/Contents/MacOS/ClaudeCodeButler" --check-first-run
hdiutil detach "$mount" >/dev/null
(cd "$tmp" && shasum -a 256 "$base.dmg" > "$base.dmg.sha256")
swift scripts/sign.swift sign "$key" "$tmp/$base.dmg"
swift scripts/verify.swift "$tmp/$base.dmg"
mv "$tmp/$base.dmg" "$tmp/$base.dmg.sig" "$tmp/$base.dmg.sha256" dist/release/
echo "Verified: dist/release/$base.dmg"

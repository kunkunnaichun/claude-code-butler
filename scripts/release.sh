#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
key="${BUTLER_SIGNING_KEY:-$HOME/.config/claude-code-butler-release/ed25519.key}"
if [[ ! -f "$key" || "$(stat -f %Lp "$key")" != 600 ]]; then
  echo "Missing release key or incorrect permissions (expected 600)." >&2
  exit 1
fi
public=$(swift scripts/sign.swift public "$key")
grep -Fq "ed25519PublicKeyBase64: \"$public\"" Sources/ButlerCore/AppConfig.swift || {
  echo "Signing key does not match AppConfig." >&2
  exit 1
}
python3 scripts/check-release.py Sources
bash scripts/test.sh
mkdir -p dist
stage=$(mktemp -d "$PWD/dist/.stage.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
export BUILD_SCRATCH_PATH="${BUILD_SCRATCH_PATH:-${TMPDIR:-/tmp}/butler-m4-release}"
BUTLER_OUTPUT="$stage" bash scripts/build.sh release
cd "$stage"
name="Claude Code 管家.app"
bin="$name/Contents/MacOS/ClaudeCodeButler"
version=$(plutil -extract CFBundleShortVersionString raw "$name/Contents/Info.plist")
zip="ClaudeCodeButler-$version-arm64.zip"
python3 ../../scripts/check-release.py "$name"
lipo "$bin" -verify_arch arm64
ditto -c -k --norsrc --noextattr --keepParent "$name" "$zip"
shasum -a 256 "$zip" > "$zip.sha256"
swift ../../scripts/sign.swift sign "$key" "$zip"
"$bin" --verify-release "$zip"
swift ../../scripts/verify.swift "$zip"
ditto -x -k "$zip" unpacked
codesign --verify --deep --strict "unpacked/$name"
"unpacked/$bin" --check-first-run
mkdir -p ../release
mv "$zip" "$zip.sha256" "$zip.sig" ../release/
echo "Verified: dist/release/$zip"

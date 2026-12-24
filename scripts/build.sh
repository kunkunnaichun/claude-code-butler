#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${1:-debug}"

BUNDLE_ID="io.github.claudecodebutler.app"
APP_NAME="Claude Code 管家"
EXEC_NAME="ClaudeCodeButler"
SHORT_VERSION="0.2.1"
BUILD_NUMBER="6"
MIN_MACOS="26.0"

DIST_DIR="${BUTLER_OUTPUT:-$ROOT/dist}"
APP_DIR="$DIST_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_DIR/Contents"
SCRATCH_DIR="${BUILD_SCRATCH_PATH:-${TMPDIR:-/tmp}/claudecode-butler-build}"

echo "==> Building ($CONFIG) [scratch: $SCRATCH_DIR]..."
swift build -c "$CONFIG" --package-path "$ROOT" --scratch-path "$SCRATCH_DIR"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path --package-path "$ROOT" --scratch-path "$SCRATCH_DIR")"

echo "==> Assembling $APP_DIR..."
rm -rf "$APP_DIR"
mkdir -p "$CONTENTS_DIR/MacOS" "$CONTENTS_DIR/Resources"

cp "$BIN_DIR/$EXEC_NAME" "$CONTENTS_DIR/MacOS/$EXEC_NAME"
chmod +x "$CONTENTS_DIR/MacOS/$EXEC_NAME"
if [ "$CONFIG" = release ]; then strip -S -x "$CONTENTS_DIR/MacOS/$EXEC_NAME"; fi

# Ship only the catalog used by ModelCatalog.loadBundled().
cp "$ROOT/Sources/ButlerCore/Resources/default-models.json" "$CONTENTS_DIR/Resources/default-models.json"
cp "$ROOT/Resources/ThirdPartyNotices.txt" "$CONTENTS_DIR/Resources/ThirdPartyNotices.txt"
cp "$ROOT/Artwork/AppIcon.icns" "$CONTENTS_DIR/Resources/AppIcon.icns"
mkdir -p "$CONTENTS_DIR/Resources/SeasonalIcons"
for icon in Clawd-Christmas Clawd-2027 Laba LittleYearNorth LittleYearSouth WanderingEarth3 SleepIn BackToWork SpringCleaning Clawd-Spring GodOfWealth Valentine Lantern; do
  cp "$ROOT/Artwork/Clawd-Icons/$icon.png" "$CONTENTS_DIR/Resources/SeasonalIcons/"
done


cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
  <key>CFBundleIconFile</key><string>AppIcon.icns</string>
  <key>CFBundleName</key><string>${EXEC_NAME}</string>
  <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
  <key>CFBundleExecutable</key><string>${EXEC_NAME}</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${SHORT_VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key><string>${MIN_MACOS}</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>用于在 Terminal 中打开和切换你选中的 Claude Code 会话标签页。</string>
</dict>
</plist>
PLIST

echo "==> Signing (ad-hoc) & verifying..."
codesign --force --sign - "$APP_DIR"
codesign --verify --strict "$APP_DIR"
plutil -lint "$CONTENTS_DIR/Info.plist"

echo "==> Done: $APP_DIR ($(du -sh "$APP_DIR" | awk '{print $1}'))"

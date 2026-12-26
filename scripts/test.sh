#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRATCH_DIR="${BUILD_SCRATCH_PATH:-${TMPDIR:-/tmp}/claudecode-butler-build}"

# Command Line Tools ships Testing.framework outside SwiftPM's default compile/runtime search paths.
EXTRA_FLAGS=()
CLT_ROOT="/Library/Developer/CommandLineTools"
if [ ! -d "/Applications/Xcode.app" ] && [ -d "$CLT_ROOT/Library/Developer/Frameworks/Testing.framework" ]; then
  EXTRA_FLAGS+=(
    --enable-swift-testing --disable-xctest
    -Xswiftc -F -Xswiftc "$CLT_ROOT/Library/Developer/Frameworks"
    -Xlinker -F -Xlinker "$CLT_ROOT/Library/Developer/Frameworks"
    -Xlinker -rpath -Xlinker "$CLT_ROOT/Library/Developer/Frameworks"
    -Xlinker -rpath -Xlinker "$CLT_ROOT/Library/Developer/usr/lib"
  )
fi

# Visual captures share an app-wide language. Run them apart from Chinese fixtures.
if [[ "${BUTLER_VISUAL_LANGUAGE:-}" == en && "$#" -eq 0 ]]; then
  set -- --filter 'englishLabels|pricingCapture|renderPanels|studioWindow|previewPlans|detailScreens'
fi
swift test --package-path "$ROOT" --scratch-path "$SCRATCH_DIR" "${EXTRA_FLAGS[@]}" "$@"

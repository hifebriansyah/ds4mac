#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
APP="$DIR/DS4Mac.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$DIR/Info.plist" "$APP/Contents/Info.plist"
cp "$DIR/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

# Some Command Line Tools updates leave an old module.modulemap next to
# bridging.modulemap. Both define SwiftBridging, which stops the compiler, so
# hide the old file from this build.
FLAGS=()
SWIFT_INCLUDE="$(xcode-select -p)/usr/include/swift"
if [[ -f "$SWIFT_INCLUDE/module.modulemap" && -f "$SWIFT_INCLUDE/bridging.modulemap" ]]; then
  TMP="$(mktemp -d)"
  trap 'rm -rf "$TMP"' EXIT
  : > "$TMP/empty.modulemap"
  cat > "$TMP/overlay.yaml" <<YAML
{"version": 0, "roots": [{"type": "file", "name": "$SWIFT_INCLUDE/module.modulemap",
  "external-contents": "$TMP/empty.modulemap"}]}
YAML
  FLAGS=(-vfsoverlay "$TMP/overlay.yaml" -Xcc -ivfsoverlay -Xcc "$TMP/overlay.yaml")
fi

swiftc -O ${FLAGS[@]+"${FLAGS[@]}"} \
  -framework SwiftUI \
  -framework AppKit \
  -framework GameController \
  -framework CoreGraphics \
  -framework ApplicationServices \
  -framework Carbon \
  -framework IOKit \
  "$DIR/Models.swift" \
  "$DIR/DS4Engine.swift" \
  "$DIR/ContentView.swift" \
  "$DIR/main.swift" \
  -o "$APP/Contents/MacOS/DS4KeyMapper"

# Stable designated requirement (bundle id, not cdhash) so macOS keeps the
# Accessibility grant across rebuilds.
codesign --force --deep --sign - --identifier com.shiki.ds4keymapper \
  -r='designated => identifier "com.shiki.ds4keymapper"' "$APP"
echo "Built: $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x DS4KeyMapper 2>/dev/null || true
  sleep 0.3
  rm -rf /Applications/DS4Mac.app
  cp -R "$APP" /Applications/DS4Mac.app
  echo "Installed: /Applications/DS4Mac.app"
  open /Applications/DS4Mac.app
fi

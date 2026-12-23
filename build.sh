#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
APP="$DIR/DS4KeyMapper.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$DIR/Info.plist" "$APP/Contents/Info.plist"

swiftc -O \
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

codesign --force --deep --sign - "$APP"
echo "Built: $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x DS4KeyMapper 2>/dev/null || true
  sleep 0.3
  rm -rf /Applications/DS4KeyMapper.app
  cp -R "$APP" /Applications/DS4KeyMapper.app
  echo "Installed: /Applications/DS4KeyMapper.app"
  open /Applications/DS4KeyMapper.app
fi

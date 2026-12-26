#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

APP="CCM.app"
EXECUTABLE_NAME="CCM"
NEW_APP="${APP}.new.$$"
OLD_APP="${APP}.old.$$"

cleanup() {
  rm -rf "$NEW_APP"
  if [[ -d "$OLD_APP" && ! -d "$APP" ]]; then mv "$OLD_APP" "$APP"; fi
}
trap cleanup EXIT

echo "Building release binary…"
swift build -c release
BIN_PATH="$(swift build -c release --show-bin-path)/$EXECUTABLE_NAME"

echo "Assembling ${APP}…"
rm -rf "$NEW_APP" "$OLD_APP"
mkdir -p "$NEW_APP/Contents/MacOS" "$NEW_APP/Contents/Resources"
cp scripts/Info.plist "$NEW_APP/Contents/Info.plist"
cp scripts/AppIcon.icns "$NEW_APP/Contents/Resources/AppIcon.icns"
cp "$BIN_PATH" "$NEW_APP/Contents/MacOS/$EXECUTABLE_NAME"

echo "Signing ad hoc…"
codesign --force --deep --sign - "$NEW_APP"
codesign --verify --deep --strict "$NEW_APP"
if [[ -d "$APP" ]]; then mv "$APP" "$OLD_APP"; fi
mv "$NEW_APP" "$APP"
rm -rf "$OLD_APP"

echo "Done: $APP"
echo "Install with:  ditto \"$APP\" \"/Applications/$APP\"  (then launch it once)"

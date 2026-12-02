#!/bin/bash
# Builds "build/Agent Meter.app" from the SwiftPM release binary.
#
#   scripts/bundle.sh            sign with the first Apple Development identity, else ad hoc
#   SIGN_ID="Developer ID Application: …" scripts/bundle.sh
#
# A stable signing identity keeps Open at Login and notification permission
# across rebuilds. An ad hoc build works, but macOS may ask again.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-1.0.0}"
APP="build/Agent Meter.app"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/AgentMeter"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/statusline.sh "$APP/Contents/Resources/statusline.sh"
cp "$BIN" "$APP/Contents/MacOS/AgentMeter"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Agent Meter</string>
  <key>CFBundleDisplayName</key><string>Agent Meter</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>software.bsquared.agent-meter</string>
  <key>CFBundleExecutable</key><string>AgentMeter</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>© B Squared Software Development Ltd</string>
</dict>
</plist>
PLIST

if [ -z "${SIGN_ID:-}" ]; then
  SIGN_ID="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p' | head -1)"
fi
if [ -n "$SIGN_ID" ]; then
  codesign --force --options runtime --sign "$SIGN_ID" "$APP"
  echo "Signed with: ${SIGN_ID%% (*}"
else
  codesign --force --sign - "$APP"
  echo "Signed ad hoc (no signing identity found)"
fi
echo "Built $APP ($VERSION)"

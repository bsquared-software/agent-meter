#!/bin/bash
# Builds Agent Meter and puts it in /Applications, then opens it.
set -euo pipefail
cd "$(dirname "$0")/.."

TARGET="/Applications/Agent Meter.app"
ID="software.bsquared.agent-meter"

# Never write over a different app that happens to have the same name.
if [ -d "$TARGET" ]; then
  FOUND="$(/usr/bin/defaults read "$TARGET/Contents/Info" CFBundleIdentifier 2>/dev/null || true)"
  if [ "$FOUND" != "$ID" ]; then
    echo "There is already a different app at $TARGET ($FOUND). Move it first, then run this again."
    exit 1
  fi
fi

scripts/bundle.sh
osascript -e 'tell application id "'"$ID"'" to quit' >/dev/null 2>&1 || true
rm -rf "$TARGET"
ditto "build/Agent Meter.app" "$TARGET"
open "$TARGET"
echo "Installed $TARGET"

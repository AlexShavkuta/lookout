#!/bin/zsh
# Builds Lookout.app into ~/Applications, installs the hook shim, and (re)starts the app.
# Local use only: ad-hoc signed. Set LOOKOUT_SIGN_IDENTITY to a stable certificate later so
# Accessibility / Screen Recording grants survive rebuilds.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product Lookout
swift build -c release --product lookout-hook
BIN=$(swift build -c release --show-bin-path)

APP="$HOME/Applications/Lookout.app"
SUPPORT="$HOME/Library/Application Support/Lookout"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$SUPPORT/bin"
cp "$BIN/Lookout" "$APP/Contents/MacOS/Lookout"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp "$BIN/lookout-hook" "$SUPPORT/bin/lookout-hook"

IDENTITY="${LOOKOUT_SIGN_IDENTITY:--}"
codesign --force --sign "$IDENTITY" "$SUPPORT/bin/lookout-hook"
codesign --force --sign "$IDENTITY" --identifier app.alexsh.lookout "$APP"

pkill -x Lookout 2>/dev/null && sleep 0.5 || true
open "$APP"
echo "Lookout installed at $APP"

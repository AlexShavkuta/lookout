#!/bin/zsh
# Removes Lookout, its login item and its agent hooks (your other hooks are kept).
#   ./uninstall.sh          keeps your data (mute rules, event log)
#   ./uninstall.sh --purge  also deletes ~/Library/Application Support/Lookout
set -euo pipefail
APP="$HOME/Applications/Lookout.app"
SUPPORT="$HOME/Library/Application Support/Lookout"

[[ -x "$APP/Contents/MacOS/Lookout" ]] && "$APP/Contents/MacOS/Lookout" --uninstall-hooks || true
pkill -x Lookout 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/app.alexsh.lookout.plist"
rm -rf "$APP" "$SUPPORT/bin"

if [[ "${1:-}" == "--purge" ]]; then
  rm -rf "$SUPPORT"
  echo "Removed Lookout and its data."
else
  echo "Removed Lookout. Your data is still in $SUPPORT (run with --purge to delete it)."
fi

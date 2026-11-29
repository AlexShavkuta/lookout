#!/bin/zsh
# Lookout installer: builds from source, installs to ~/Applications and starts it.
# Asks before the two things that change your Mac beyond the app itself.
# Safe to re-run: it also updates an existing install.
#
#   ./install.sh                         interactive
#   ./install.sh --yes                   start at login + connect agents, no questions
#   ./install.sh --no-login --no-hooks   just build and run
set -euo pipefail
cd "$(dirname "$0")"

LOGIN=ask; HOOKS=ask
for arg in "$@"; do
  case $arg in
    --yes) LOGIN=yes; HOOKS=yes ;;
    --login) LOGIN=yes ;;      --no-login) LOGIN=no ;;
    --hooks) HOOKS=yes ;;      --no-hooks) HOOKS=no ;;
    *) print "Unknown option: $arg"; exit 2 ;;
  esac
done

step() { print -P "%F{blue}==>%f $1"; }
fail() { print -P "%F{red}error:%f $1" >&2; exit 1; }
ask()  { local reply; read -q "reply?$1 [y/N] " && { print; return 0; } || { print; return 1; }; }

[[ "$(uname)" == "Darwin" ]] || fail "Lookout runs on macOS only."
command -v swift >/dev/null || fail "Swift not found. Install the Command Line Tools: xcode-select --install"

step "Building (the first build takes about a minute)"
swift build -c release --product Lookout >/dev/null 2>build.log || { cat build.log; fail "Build failed."; }
swift build -c release --product lookout-hook >/dev/null 2>>build.log || { cat build.log; fail "Build failed."; }
rm -f build.log
BIN=$(swift build -c release --show-bin-path)

APP="$HOME/Applications/Lookout.app"
SUPPORT="$HOME/Library/Application Support/Lookout"
step "Installing to ~/Applications/Lookout.app"
pkill -x Lookout 2>/dev/null && sleep 0.5 || true
mkdir -p "$APP/Contents/MacOS" "$SUPPORT/bin"
cp "$BIN/Lookout" "$APP/Contents/MacOS/Lookout"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp "$BIN/lookout-hook" "$SUPPORT/bin/lookout-hook"

# Local builds are ad-hoc signed. Set LOOKOUT_SIGN_IDENTITY to a certificate name so that
# Accessibility / Screen Recording grants (used by upcoming features) survive updates.
IDENTITY="${LOOKOUT_SIGN_IDENTITY:--}"
codesign --force --sign "$IDENTITY" "$SUPPORT/bin/lookout-hook" 2>/dev/null
codesign --force --sign "$IDENTITY" --identifier app.alexsh.lookout "$APP" 2>/dev/null
open -g "$APP"

AGENT="$HOME/Library/LaunchAgents/app.alexsh.lookout.plist"
if [[ $LOGIN == ask ]]; then ask "Start Lookout when you log in?" && LOGIN=yes || LOGIN=no; fi
if [[ $LOGIN == yes ]]; then
  mkdir -p "$HOME/Library/LaunchAgents"
  cat > "$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>app.alexsh.lookout</string>
    <key>ProgramArguments</key><array><string>/usr/bin/open</string><string>-g</string><string>$APP</string></array>
    <key>RunAtLoad</key><true/>
</dict>
</plist>
PLIST
  step "Starts at login"
fi

if [[ $HOOKS == ask ]]; then
  print "Lookout learns about your agents through hooks. It adds its own next to your existing hooks in"
  print "~/.claude/settings.json, ~/.codex/hooks.json and ~/.cursor/hooks.json, backing each file up once."
  ask "Connect Claude Code, Codex and Cursor now?" && HOOKS=yes || HOOKS=no
fi
if [[ $HOOKS == yes ]]; then
  "$APP/Contents/MacOS/Lookout" --install-hooks
  print "Restart running agent sessions. In Codex, approve the new hook with /hooks."
else
  print "Not connected. Later: menu bar eye icon → Connect Claude Code, Codex and Cursor…"
fi

step "Done. Click the eye icon in the menu bar and choose \"Send a test alert\"."

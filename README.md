# Lookout

A macOS menu-bar app that tells you when your coding agents need you: on the screen you are
looking at, out loud when you have headphones on (or speakers up), and quiet when you are
already in the agent's window, in a call, or the screen is locked. Your feedback (dismiss, less
like this, mute project) becomes rules, and every decision is logged with its reason.

Plan and research: `~/dev/reports/Ambient screen aware assistant.md`.

## Run

```bash
./scripts/build-app.sh          # builds ~/Applications/Lookout.app, installs the hook helper, starts it
swift run lookout-selftest      # arbiter + normalizer tests
```

Then menu bar → eye icon → **Connect Claude Code, Codex and Cursor…**. Codex asks you to trust new
hooks with `/hooks`. Restart running agent sessions afterwards.

## How it works

```
agent hook → lookout-hook (adds host app) → POST 127.0.0.1:47821 (token) → Normalizer
  → Arbiter (rules, dedupe, "already looking", call/lock hold, budget, voice gate)
  → overlay on the cursor's screen (+ voice) → hotkeys / clicks → rules + SQLite log
```

Hotkeys while an alert is up: ⌃⌥↩ open, ⌃⌥Esc dismiss, ⌃⌥L less like this (24 h), ⌃⌥M mute project.

Data: `~/Library/Application Support/Lookout/` (`lookout.sqlite` has events, decisions with reasons, feedback, rules).

## Not yet
Cursor "waiting for approval" (needs Accessibility), dashboards (Screen Recording), learned timing, Kokoro voice, push-to-talk asks.

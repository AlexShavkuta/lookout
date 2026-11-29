<p align="center">
  <img src=".github/assets/banner.jpg" alt="lookout: tells you when your coding agents need you" />
</p>

<h1 align="center">Lookout</h1>

<p align="center">
  A macOS menu-bar app that tells you when your coding agents need you, on the screen you are looking at.<br/>
  Connect <a href="https://code.claude.com/docs/en/hooks">Claude Code</a>, <a href="https://github.com/openai/codex">Codex</a> and <a href="https://cursor.com/docs/agent/hooks">Cursor</a> once, and it speaks up when you have headphones on and stays quiet when you are already there.
</p>

<p align="center">
  <a href="#quick-start">Quick Start</a> ·
  <a href="#how-it-works">How it works</a> ·
  <a href="#roadmap">Roadmap</a>
</p>

## Features

- 🎯 **Knows what is waiting** — approval requests, agents waiting for input, finished turns and errors, from each agent's own hooks
- 👀 **Shows up where you look** — a small card in the corner of the screen your cursor is on, without taking keyboard focus
- 🎧 **Speaks only when welcome** — voice with headphones, or on speakers when sound is up; text only when muted
- 🤫 **Stays quiet when it should** — silent if you are already in the agent's app, holds alerts during calls and while the screen is locked
- 🧩 **One alert, not five** — duplicates merge, several waiting agents become "3 agents need you", one spoken reminder if you miss it
- 🧠 **Learns from your feedback** — "less like this" and "mute project" become rules you can undo; every decision is logged with its reason
- 🔒 **Local only** — localhost endpoint with a per-install token, no screenshots, no cloud calls, data in a local SQLite file

## Quick Start

Requires macOS 15 or later and the Swift toolchain (`xcode-select --install`).

```bash
git clone https://github.com/AlexShavkuta/lookout.git && cd lookout
./install.sh
```

The installer builds the app into `~/Applications`, starts it, then asks two questions: start at login, and connect your agents (it adds its hook next to your existing hooks and backs up each config once). Use `./install.sh --yes` to accept both, or `--no-login` / `--no-hooks` to skip either. Re-run it to update.

Then click the eye in the menu bar and choose **Send a test alert**. Restart running agent sessions after connecting; in Codex, approve the new hook with `/hooks`.

```bash
./uninstall.sh            # removes the app, login item and hooks, keeps your data
./uninstall.sh --purge    # also deletes ~/Library/Application Support/Lookout
```

## Using it

While an alert is on screen:

| Keys | Does |
|---|---|
| ⌃⌥↩ | Open the agent's app |
| ⌃⌥Esc | Dismiss |
| ⌃⌥L | Less like this: quiet this kind of alert for this project for 24 hours |
| ⌃⌥M | Mute the project until you unmute it |

The hints on the card are also clickable. The menu-bar item shows how many agents need you, whether voice is on and why, your muted rules (click one to unmute), pause for an hour, and the switch for speaking on speakers.

## How it works

```
agent hook ─▶ lookout-hook ─▶ POST 127.0.0.1:47821 ─▶ normalizer ─▶ arbiter ─▶ card (+ voice)
              adds host app    bearer token                         │            │
                                                                    ▼            ▼
                                                           rules, budget,   hotkeys / clicks
                                                           call + lock hold  ─▶ rules + log
```

- `lookout-hook` is called by each agent's hooks. It finds the app hosting the agent (terminal, Cursor), forwards the event and always exits 0, so it can never block an agent.
- The arbiter is the only part allowed to interrupt you. It decides deliver, hold, ambient (menu bar only) or drop, and logs the reason.
- Everything lives in `~/Library/Application Support/Lookout/`: `lookout.sqlite` holds events, decisions with reasons, feedback and rules.

Develop:

```bash
swift run lookout-selftest   # arbiter and normalizer tests
./install.sh --no-login --no-hooks
```

Design decisions for the card are in [DESIGN.md](DESIGN.md).

## Roadmap

- Cursor approval prompts, read from its window through the Accessibility API (needs a stable signing identity: set `LOOKOUT_SIGN_IDENTITY`)
- Monitoring dashboards: Grafana / Alertmanager webhooks first, then Screen Recording on regions you mark
- Learned timing: deliver at natural breaks, tuned from your feedback
- Better voices (Kokoro, ElevenLabs) and push-to-talk questions that can create "tell me when…" watches
- Optional camera signal for which screen you are looking at

## License

Private project. No license has been chosen yet.

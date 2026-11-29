# Lookout design

## Brief
A developer with several monitors and several coding agents running. Alerts arrive while they are
focused on something else, so they glance for about a second. The job is to decide in one glance
whether to switch now. The one primary action is **Open**: go to the agent.

## Principles
- **Peripheral over prominent.** It sits in the corner of the screen you are on, takes no focus and has one colored dot. Attention is the scarce resource.
- **Specific over friendly.** Say which agent, which project and which command. No greeting, no "AI" voice.
- **Every alert can be answered.** Each one shows how to say "not this", and that feedback changes the next decision visibly (undo chip, Muted menu).

## Tokens (Sources/Lookout/Theme.swift)
- Color: macOS semantic colors only (window background, label, secondary/tertiary label, separator). The urgency dot is the only color: orange = blocking (approval/waiting), red = error, grey = info.
- Type: 13 medium title / 12 regular body / 12 monospace for commands and paths / 11 hints. Medium is the heaviest weight.
- Space: 4 / 8 / 12 / 16. Radius: 4 (hint hover), 10 (card).
- Motion: enter 180 ms ease-out, exit 120 ms ease-in, none with Reduce Motion. No bounce.

## Decisions
- Opaque card, not vibrancy → must stay readable over any window; the design rules ban glass.
- One shadow; hairline edge only in dark mode → the shadow vanishes on dark windows, and in light mode a border would be redundant.
- Monospace detail only for commands and paths → they are code; prose (errors, waiting messages) stays proportional.
- Hint row = keyboard hints that are also buttons, ⌃⌥ prefix in the tooltip → shows the hotkeys without repeating ⌃⌥ four times.
- Blocking alerts stay until resolved or dismissed; info alerts hide after 8 s, paused while hovered.
- Feedback collapses the card to one line with Undo, instead of speaking a confirmation.

## Decision log
- 2026-11-29: v1 overlay. Critique fixes: "Less like this" no longer wraps, ⎋ glyph replaced with "esc" (read as a clock), hints raised to secondary contrast, confirmation wraps instead of truncating, light-mode border cut.

# clawd-touchbar

A small animated mascot that lives on your Touch Bar and reacts to Claude Code.

![demo](assets/demo.gif)

Bring your old MacBook Pro's Touch Bar back to life. Clawd wakes when you start a session, thinks while Claude is reasoning, works while tools run, celebrates when they finish, and goes to sleep when the conversation ends.

## What is this?

A love letter to a piece of hardware Apple gave up on. If you have a 2016 to 2021 MacBook Pro with a Touch Bar, you've spent years watching it sit unused. Now it has a job: showing you the live state of your Claude Code session as an animated friend.

No menu bar item. No notification spam. Just a small character above your keyboard, walking around, doing what you're doing.

## Install

Requirements:

- A 2016 to 2021 MacBook Pro with Touch Bar hardware
- macOS 13 (Ventura) or newer
- macOS Command Line Tools (free, ~600MB): `xcode-select --install`
- [Claude Code](https://claude.com/claude-code) installed

Then:

```bash
git clone https://github.com/b-barri/clawd-touchbar.git
cd clawd-touchbar
make
open Clawd.app
```

`make` compiles the Swift sources, bundles a tiny `.app`, and ad-hoc signs it. No Xcode, no Apple Developer Program, no 7-day expiry. The build takes about 15 seconds.

## Configure

Clawd listens on `127.0.0.1:53777` for hook events from Claude Code. The first launch shows an onboarding window with the exact snippet to paste into `~/.claude/settings.json`, with a "Copy" button.

If you'd rather wire it by hand, add this to your settings file:

```json
{
  "hooks": {
    "SessionStart": [{ "matcher": "", "hooks": [{ "type": "command", "command": "curl -s -X POST -H 'Content-Type: application/json' --data-binary @- http://127.0.0.1:53777/event" }] }],
    "UserPromptSubmit": [{ "matcher": "", "hooks": [{ "type": "command", "command": "curl -s -X POST -H 'Content-Type: application/json' --data-binary @- http://127.0.0.1:53777/event" }] }],
    "PreToolUse": [{ "matcher": "", "hooks": [{ "type": "command", "command": "curl -s -X POST -H 'Content-Type: application/json' --data-binary @- http://127.0.0.1:53777/event" }] }],
    "PostToolUse": [{ "matcher": "", "hooks": [{ "type": "command", "command": "curl -s -X POST -H 'Content-Type: application/json' --data-binary @- http://127.0.0.1:53777/event" }] }],
    "Notification": [{ "matcher": "", "hooks": [{ "type": "command", "command": "curl -s -X POST -H 'Content-Type: application/json' --data-binary @- http://127.0.0.1:53777/event" }] }],
    "Stop": [{ "matcher": "", "hooks": [{ "type": "command", "command": "curl -s -X POST -H 'Content-Type: application/json' --data-binary @- http://127.0.0.1:53777/event" }] }]
  }
}
```

Claude Code hot-reloads hooks. Save the file and send any prompt in a running session. Clawd should react.

## What it does

Ten states, driven by Claude Code hook events:

| State | Trigger | What Clawd does |
|---|---|---|
| `waking` | `SessionStart` | Brief alert pose. Settles into `idle` after 2 seconds. |
| `idle` | Settled, nothing pending | Chill animations: headphones, reading, bubble, conducting |
| `thinking` | `UserPromptSubmit` (no tool call yet) | Visible thought process |
| `working` | `PreToolUse` (non-blocking tools) | Tool-aware sprite (see below); falls back to round-robin |
| `asking` | `PreToolUse` for `AskUserQuestion` / `ExitPlanMode`, or `Notification` with `permission_prompt` | Question-mark pose. Unified "needs your response" signal. |
| `happy` | `PostToolUse` (tool succeeded) | Celebrates. Back to `idle` after 3 seconds. |
| `error` | `Stop` arrived without `PostToolUse` (tool failed) | Downed Clawd with "ERROR". Goes to `sleeping` after 3 seconds. |
| `notification` | Reserved for future non-blocking `Notification` types | Not currently triggered |
| `awaiting` | Clean `Stop` (Claude finished, your turn) | Attentive bubble pose. Falls through to `sleeping` after ~30 min of no events. |
| `sleeping` | Auto-fallthrough from `awaiting` after a long idle | Curled up. Stays until next `SessionStart` or `UserPromptSubmit`. |

Within the `working` state, the most common Claude Code tools route to specific sprites:

| Tool | Sprite | Reads as |
|---|---|---|
| `Bash` | typing | Hands on the keyboard |
| `Write`, `Edit` | building | Hammer + hard hat, making something |
| `Read` | reading | Sitting with a book |
| anything else | round-robin through working pool | Typing, building, sweeping, carrying |

A small Clawd character walks across the left half of the Touch Bar continuously, regardless of state. The Control Strip stays visible on the right. The state controls which sprite is shown; per state without a specific override, sprites round-robin through a pool so the same animation doesn't repeat in a row.

## Known limitations

Read these before installing. They're real and they will affect you.

**Touch Bar takeover.** Clawd uses the same private framework Pock and MTMR use to draw its character. While Clawd is running, other apps cannot show their own Touch Bar items in the app region. You will lose Safari tabs, the Xcode debugger strip, Mail's reply shortcuts, QuickType suggestions, and any other contextual Touch Bar items. The Control Strip on the right (brightness, volume, mute) stays visible. Quit Clawd to get the app-region items back.

**macOS Tahoe `ControlStrip` regression.** On some macOS versions the `ControlStrip` daemon can crash, taking Clawd's anchor with it. Clawd cannot recover from a daemon crash. Run `killall ControlStrip` in Terminal to restart it.

**Multi-session.** If you run several `claude` sessions at once, all their hooks land in the same Clawd instance. The last event wins. Per-session animation is on the backlog.

**Tested hardware.** One machine: a 13-inch M1 MacBook Pro (2020). The DFRFoundation private API has shipped on every Touch Bar Mac since 2016 and on every macOS since 10.12, so other Touch Bar MBPs should work, but they're untested. Open an issue if your machine breaks.

**No tests on CommandLineTools-only installs.** XCTest only ships with full Xcode. The test suite (38 cases across hook parsing, state machine, and onboarding snippets) is gated on `canImport(XCTest)` and skips silently otherwise. Install Xcode, then `swift test`, to run them.

## Why is this a thing

The Touch Bar was Apple's most-ridiculed hardware decision of the last decade. It got removed from the MacBook Pro lineup in 2021, then orphaned in software. The hardware still works. Most apps stopped supporting it years ago.

Claude Code is the first tool in a while that genuinely needs an ambient state display. State changes constantly during a session: thinking, running tools, waiting for permission, finishing. A widget that lived in your menu bar would feel like another notification source. A widget on the Touch Bar, an inch above your keyboard, feels like a pet.

So here's a pet.

## Credits

- **[@rullerzhou-afk](https://github.com/rullerzhou-afk)** for [clawd-on-desk](https://github.com/rullerzhou-afk/clawd-on-desk), the sprite source. See [`NOTICE.md`](NOTICE.md) for per-sprite attribution.
- **[Pock](https://github.com/pigigaldi/Pock)** and **[MTMR](https://github.com/Toxblh/MTMR)**, the prior art for using DFRFoundation as a third-party app.
- **[avatsaev/touchbar_nyancat](https://github.com/avatsaev/touchbar_nyancat)** for the modal Touch Bar walking-animation pattern.
- **Anthropic**, for Claude Code, and for the Clawd character that the community made into a mascot. This project is not affiliated with or endorsed by Anthropic.

## License

[AGPL-3.0](LICENSE), inherited from the sprite source. See [`NOTICE.md`](NOTICE.md) for the full attribution chain.

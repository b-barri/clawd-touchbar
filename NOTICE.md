# NOTICE

`clawd-touchbar` is a derivative work that uses animated sprites from upstream open-source projects. This file preserves attribution and license inheritance.

## Clawd animated sprites

The 16 animated GIF sprites in `Resources/sprites/` are copies of GIFs from:

**[`rullerzhou-afk/clawd-on-desk`](https://github.com/rullerzhou-afk/clawd-on-desk)** — Copyright © rullerzhou. Licensed under **AGPL-3.0**.

clawd-touchbar uses a *pool* mapping: each state has 1–4 GIFs in a per-state subdirectory under `Resources/sprites/`. On each state transition the animator round-robins through the pool, giving Clawd visual variety even when staying in one state.

| State | Pool members (per-state subdirectory) |
|---|---|
| `waking/` | `clawd-react-double-jump.gif` (alert "!" pose) |
| `idle/` | `clawd-headphones-groove.gif` (chill with headphones), `clawd-bubble.gif`, `clawd-idle-reading.gif`, `clawd-conducting.gif` |
| `thinking/` | `clawd-thinking.gif`, `clawd-debugger.gif` |
| `working/` | `clawd-typing.gif` (keyboard), `clawd-building.gif` (hard hat + hammer), `clawd-sweeping.gif` (broom), `clawd-carrying.gif` (briefcase) |
| `happy/` | `clawd-happy.gif` |
| `error/` | `clawd-error.gif` ("ERROR" text + downed Clawd) |
| `notification/` | `clawd-notification.gif` |
| `sleeping/` | `clawd-sleeping.gif` |

Each GIF is 302×300 pixels at source, cropped to its non-transparent union bounding box across all frames (typical result: 100–200 px on the shorter dimension, preserving the character at usable Touch Bar size). One sprite has been modified: `working/clawd-typing.gif` had a solid green `(0,255,0)` chroma-key background replaced with full transparency. No other edits to original animations.

For traceability, the original SVG sources (from which the upstream author generated these GIFs) are preserved in `Resources/upstream-svgs/`. `clawd-conducting` is GIF-only in the upstream and has no SVG source.

Per AGPL-3.0 §5, this project's combined source is licensed under AGPL-3.0 (see [`LICENSE`](LICENSE)). The complete source — including these forked GIFs and SVGs — is publicly available at `github.com/b-barri/clawd-touchbar`.

## Clawd as a name and character

"Clawd" is the unofficial mascot name for Claude Code, popularized by the Anthropic developer community. This project uses the character affectionately and is not affiliated with or endorsed by Anthropic.

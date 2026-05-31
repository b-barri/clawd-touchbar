# Recording `demo.gif`

The README hero is `assets/demo.gif`. This file documents how to capture it.

## What to capture

A 15-20 second clip of the Touch Bar showing Clawd transitioning through all 8 states. The fastest way is to run the demo cycle:

```bash
CLAWD_DEMO_CYCLE=1 ./Clawd.app/Contents/MacOS/Clawd
```

That cycles `waking → idle → thinking → working → happy → error → notification → sleeping` every 2 seconds. A 16-second capture covers one full cycle.

## How to record

macOS QuickTime can record a screen region directly. The Touch Bar itself is not on the screen, so use the Touch Bar simulator (built into Xcode under Window → Touch Bar) or screen-record a Touch Bar mirror app like [Sidecar](https://support.apple.com/HT210380) or [Pock's preview window](https://github.com/pigigaldi/Pock).

If you have full Xcode installed:

1. Open Xcode → Window → Internal → Show Touch Bar (or use the Touch Bar simulator via Window menu)
2. Run Clawd with `CLAWD_DEMO_CYCLE=1`
3. QuickTime Player → File → New Screen Recording → "Record Selected Portion" → drag a tight rectangle around the simulator
4. Record ~16 seconds
5. Save as `.mov`

If you don't have Xcode, photograph the Touch Bar directly with a phone (one of those rare situations where the analog approach is fine).

## How to convert to GIF

Cleanest pipeline uses `gifski` (best quality) or `ffmpeg` palette (more available):

```bash
# gifski (brew install gifski)
gifski --fps 20 --width 1200 -o assets/demo.gif input.mov

# OR ffmpeg with palette (brew install ffmpeg)
ffmpeg -i input.mov -vf "fps=20,scale=1200:-1,palettegen" /tmp/palette.png
ffmpeg -i input.mov -i /tmp/palette.png -filter_complex "fps=20,scale=1200:-1[x];[x][1:v]paletteuse" assets/demo.gif
```

Target file size: under 5MB so GitHub renders it inline without lazy-loading. If larger, drop FPS to 15 or scale width to 900.

## Replace the file

Drop the result at `assets/demo.gif`. The README already references it. Commit and push.

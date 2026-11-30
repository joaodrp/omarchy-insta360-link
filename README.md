# Insta360 Link for Omarchy

Fast, native hardware controls for **Insta360 Link, Link 2, Link 2C, and Link 2 Pro** webcams right from the Omarchy bar.

Powered by the Rust [`open-360-link-ctl`](https://github.com/lucasoskorep/open-360-link) backend with no background daemon and no video lock. Change modes, pan/tilt the gimbal, zoom, or toggle DeskView and Privacy even while you are actively in a Zoom, Meet, or OBS call. (Tested on Insta360 Link 2 Pro.)

## Features

- **3-state bar status:** Distinguishes **Live** (streaming/awake, accent icon), **Standby** (parked face-down idle, muted icon), and **Privacy lock** (forced off, slashed icon)
- **Mode switching (`1`-`6`):** Normal, AI Tracking, DeskView, Overhead, Whiteboard, and Auto Framing
- **Framing style:** Head, Half Body, or Whole Body (appears automatically when AI Tracking / Auto Framing is active, persisted across restarts)
- **Live 2D gimbal & framing bias pad:** Drag to pan/tilt in Normal mode or shift tracking bias in AI Track, with a live hardware angle indicator dot; double-click (or press `c`/`r`) to center / reset bias
- **Zoom (`1.0x`-`4.0x`):** Smooth live-drag slider with `1x` / `2x` / `3x` / `4x` quick stops, `0.05x` scroll wheel, and `+`/`-` keys
- **Saved presets (`P1`-`P4`):** Left-click to recall saved mode, framing, hardware gimbal position, zoom, image tuning, and audio settings; right-click to rename, save, or clear (persisted across restarts in Omarchy settings)
- **Image controls:** HDR (`d`), Horizontal Mirror (`m`), Hand Gestures (`g`), plus collapsible live hardware sliders for Brightness, Contrast, Saturation, and Sharpness
- **Audio controls:** Voice Focus, Voice Suppression, Music Balance, Original (`Raw`), and AI Denoise (`n`)
- **Bar shortcuts:**
  - **Left click:** Open / close control panel
  - **Middle click:** Toggle Privacy lock (gimbal down / unlock)
  - **Right click:** Toggle DeskView mode

## Requirements

- Omarchy 4.0 or newer
- [`open-360-link-bin`](https://aur.archlinux.org/packages/open-360-link-bin) (`yay -S open-360-link-bin`)

## Install

```sh
ln -s "$PWD" ~/.config/omarchy/plugins/io.github.joaodrp.insta360-link
omarchy-shell shell rescanPlugins
omarchy plugin enable io.github.joaodrp.insta360-link
omarchy-restart-shell
```

## Keyboard Shortcuts (while panel is open)

| Key | Action |
| --- | --- |
| `1` - `6` | Switch mode (Normal, AI Track, DeskView, Overhead, Whiteboard, Auto Frame) |
| `p` | Toggle Privacy lock |
| `c` / `r` | Center gimbal / reset tracking bias |
| `d` | Toggle HDR |
| `m` | Toggle Horizontal Mirror |
| `g` | Toggle Hand Gestures |
| `n` | Toggle AI Mic Denoise |
| `+` / `-` | Zoom in / out by `0.05x` |
| Arrow keys / `h j k l` | Nudge gimbal / tracking bias |
| `Esc` | Close panel |

<p align="center">
  <img src="docs/images/logo.png" alt="Omarchy Insta360 Link logo" width="96">
</p>

<h1 align="center">Omarchy Insta360 Link</h1>

<p align="center">
  <a href="https://github.com/joaodrp/omarchy-insta360-link/actions/workflows/ci.yml"><img src="https://github.com/joaodrp/omarchy-insta360-link/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="License: MIT"></a>
</p>

<p align="center">
  Hardware controls for <strong>Insta360 Link</strong> webcams right in the Omarchy bar.<br>
  Switch modes, steer the gimbal, zoom, recall presets, or lock privacy mid-call.
</p>

<p align="center">
  <img src="docs/images/panel.png" alt="The Insta360 Link panel open under the Omarchy bar" width="380">
</p>

> [!IMPORTANT]
> Independent project, not affiliated with Insta360. Tested on **Insta360 Link 2 Pro**; powered by [`open-360-link-ctl`](https://github.com/lucasoskorep/open-360-link), which supports the Insta360 Link, Link 2, Link 2C, and Link 2 Pro.

## Highlights

- 🎥 **Works mid-call:** Change any setting while Zoom, Meet, OBS, or [Green Room](https://github.com/joaodrp/omarchy-green-room) is streaming.
- ⚡ **Zero CPU overhead:** Modes, gimbal, zoom, HDR, image tuning, and mic noise reduction all run on the camera.
- 🚦 **Clear bar status:** Tell **Live**, **Standby**, and **Privacy lock** apart at a glance.
- 🎯 **2D gimbal pad:** Drag to aim the lens (or shift AI tracking framing) with a live dot showing where the camera is pointing.
- 💾 **4 saved presets:** One-click renameable setups (`P1`-`P4`) that persist across restarts.
- 🎨 **Native Omarchy UI:** Follows your theme automatically with full keyboard shortcuts.

## Install

Install the CLI backend from the AUR, then add the plugin:

```sh
yay -S open-360-link-bin
omarchy plugin add https://github.com/joaodrp/omarchy-insta360-link.git --enable
```

To remove the plugin:

```sh
omarchy plugin remove io.github.joaodrp.insta360-link
```

## Bar icon

The icon reflects your active mode and camera state:

<img src="docs/images/bar-states.png" alt="Bar icon in Live, Standby, Privacy lock, and Disconnected states" width="440">

| State | Meaning |
| --- | --- |
| **Live** | Camera is awake or streaming |
| **Standby** | Idle and facing down; wakes automatically on your next call |
| **Privacy lock** | Forced facing down even if an app opens the camera |
| **Disconnected** | No Insta360 Link detected |

**Click actions:** **Left** opens the panel | **Middle** toggles Privacy lock | **Right** toggles DeskView

## Controls

### Modes and framing

<img src="docs/images/modes-framing.png" alt="Six hardware mode buttons with AI Track selected and the Framing row underneath" width="380">

Switch between **Normal**, **AI Track**, **DeskView**, **Overhead**, **Whiteboard**, and **Auto Frame**. When **AI Track** or **Auto Frame** is active, choose **Head**, **Half Body**, or **Whole Body** framing underneath.

### Gimbal and zoom

<img src="docs/images/gimbal.gif" alt="Animated demo of dragging the gimbal handle, releasing it back to center while the live orange dot stays on the aimed angle, and centering the gimbal" width="380">

| Control | Normal mode | AI Track / Auto Frame |
| --- | --- | --- |
| **Drag the pad** | Aims the lens (farther = faster) | Shifts where you sit in the frame |
| **Orange dot** | Live lens direction | Live lens direction while tracking |
| **Double-click / Reset** | Centers the gimbal (keeps zoom) | Resets framing bias (keeps zoom) |

**Zoom (`1.0x`-`4.0x`):** Drag the slider, scroll for `0.05x` steps, click `1x`-`4x`, or right-click the slider to reset.

### Presets

<img src="docs/images/presets-edit.png" alt="Presets row with inline rename, Save, and Clear bar open" width="380">

Save up to four full camera setups (including the gimbal angle in **Normal** mode):

- **Left click** - recall a preset (or save to an empty slot)
- **Right click** - rename, overwrite, or clear

### Image and audio

<img src="docs/images/image-sliders.png" alt="Image section with Brightness, Contrast, Saturation, and Sharpness sliders expanded" width="380">

- **Image:** Toggle **HDR**, **Mirror**, and **Gestures**, or click the sliders icon to tune **Brightness**, **Contrast**, **Saturation**, and **Sharpness** (right-click any slider to reset).
- **Audio:** Pick a mic profile (**Voice**, **Suppress**, **Music**, **Raw**) and toggle **AI Denoise**.

## Keyboard shortcuts

When the panel is open:

| Key | Action |
| --- | --- |
| `1` - `6` | Switch mode |
| `p` | Toggle Privacy lock |
| `c` / `r` | Center gimbal / reset framing bias |
| `d` / `m` / `g` / `n` | Toggle HDR / Mirror / Gestures / AI Denoise |
| `+` / `-` | Zoom in / out (`0.05x`) |
| Arrows / `h j k l` | Nudge gimbal or framing bias |
| `Esc` | Close panel |

## Settings

Configured in Omarchy's widget settings or `~/.config/omarchy/shell.json`:

| Key | Default | Description |
| --- | --- | --- |
| `device` | `""` | Camera index or ID for multi-camera setups (blank = first camera) |
| `pollSeconds` | `10` | Background status poll interval in seconds (`0` = poll only when open) |

## Requirements

- Omarchy 4.0+
- [`open-360-link-bin`](https://aur.archlinux.org/packages/open-360-link-bin)
- `psmisc` (optional, for Live vs. Standby detection)

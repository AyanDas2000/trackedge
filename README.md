<p align="center">
  <img src="docs/icon.png" width="128" alt="TrackEdge icon">
</p>

<h1 align="center">TrackEdge</h1>

<p align="center">
  The edges of your Mac's trackpad, turned into controls you can feel.<br>
  Slide along an edge for volume, brightness, keyboard light, video seeking, or switching between apps and tabs.
</p>

<p align="center">
  <a href="../../releases/latest"><b>Download for Mac</b></a> · free and open source · macOS 14 or later · Apple Silicon and Intel
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/switcher-dark.png">
    <img src="docs/switcher-light.png" width="760" alt="The switcher: a glass row of apps; resting on Safari opens its tabs above">
  </picture>
</p>

> "Every feature here is one I reached for daily and couldn't find for free."
> — Ayan, who made TrackEdge

Most of the trackpad's border does nothing. TrackEdge listens only to a single finger that starts on an edge and runs along it. Everything else, pointing, scrolling, clicking and all of macOS's own gestures, works exactly as before.

---

## What it does

### Right edge: volume

Slide up or down to change the volume of whatever is playing: speakers, headphones, AirPods or a monitor's speakers. Double-tap to mute, and again to unmute.

*Why:* a call starts and you want it quieter now, without finding a key or a menu.

### Left edge: brightness, on every screen

Slide up or down to change the brightness of the screen your pointer is on, including external monitors (over DDC/CI, on Apple Silicon Macs).

*Why:* external monitors have awkward buttons on the back. In the evening you can dim the one you are looking at in a second.

### Top edge: keyboard light, or seek through a video

Slide sideways for the keyboard light. When a video or song is playing, the same slide moves through it instead: slow slides move by seconds, quick swipes jump by minutes. Spotify, Music, TV and QuickTime go to the exact second; other players and websites move in steps. Double-tap to play or pause.

*Why:* when a video plays on the second screen while you type on the laptop, you can go back ten seconds without reaching for that window.

### Bottom edge: apps, windows and tabs

- **Quick swipe right:** back to the app you just left. Swipe again to return. Two windows, back and forth, in one move.
- **Quick swipe left:** back to the browser tab you just left.
- **Slow slide:** a glass row of your apps, newest first. Lift to switch.
- **Rest on an app** in that row: its tabs or windows open above it, with live pictures. Slide to one and lift.
- **Double-tap:** every window at once.

*Why:* with a browser full of tabs and a few apps open, this is the fastest way I know to get back to the thing I was just looking at.

### Corners

Double-tap a corner for Mission Control, the app's windows, the desktop, Apps, play/pause, mute, lock screen, screenshot tools, Notification Center or pausing TrackEdge. Corners are off until you choose.

### You can feel it

Every step clicks under your finger through the trackpad's haptic motor, with a firmer click at 0% and 100%. A small glass pop-up shows the level, in light or dark.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/popup-dark.png">
    <img src="docs/popup-light.png" width="380" alt="The glass level pop-up">
  </picture>
</p>

### Make it yours

Any edge can take any job, or none. Speed, step size, click strength, pop-up style and place, edge width, and optional click sounds are all in Settings.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png">
    <img src="docs/settings-light.png" width="720" alt="TrackEdge settings">
  </picture>
</p>

### It stays out of the way

- Edges ignore you for a moment after you type, so a resting palm does nothing.
- Two-, three- and four-finger gestures are never touched.
- Pause everything with **⌃⌥⌘T** or from the menu bar. You can also pause it in chosen apps or when an app is full screen.

---

## Install

1. **Download** `TrackEdge-2.1.0.dmg` from the [latest release](../../releases/latest).
2. **Open the DMG** and drag **TrackEdge** onto the **Applications** folder next to it.
3. **Open TrackEdge** from Applications. The first time, macOS stops it (see below). After that, a short setup guide walks you through permissions and lets you try the edges.

TrackEdge then lives in the menu bar. The setup guide can also start it at login; you can change that later in Settings.

### The first launch warning

TrackEdge is free and signed by its author, but not by Apple, because that needs a paid Apple developer account. So the first time you open it, macOS says it could not check the app and offers to move it to the Trash. Don't: close the message (**Done**, or **OK** on older macOS), then:

- Open **System Settings › Privacy & Security**, scroll down to the message about TrackEdge, click **Open Anyway**, and confirm with your password or Touch ID.
- On macOS 14 (Sonoma) you can instead **right-click** (or Control-click) TrackEdge in Applications and choose **Open**, then **Open** again.

You only do this once. If you prefer Terminal, this does the same:

```bash
xattr -dr com.apple.quarantine /Applications/TrackEdge.app
```

## Permissions, in plain words

The setup guide, and later **Settings › Overview**, show each permission with its live state and a button that takes you to the right place.

| Permission | Needed? | What it unlocks |
|---|---|---|
| **Accessibility** | Yes | Lets TrackEdge switch to the window or tab you pick, keep the pointer still while you slide, catch stray clicks on an edge, and ignore the edges while you type. Volume, brightness and keyboard light work without it; switching does not. |
| **Screen Recording** | Optional | Live pictures of your windows in the switcher. They are kept in memory while you slide and never saved. Without it you see app icons and names. |
| **Automation** (asked once per browser or player) | Optional | Tabs in the switcher and going back to your last tab; exact seeking in Spotify, Music, TV and QuickTime. Without it you switch windows only, and seeking moves in steps. |

After an update, macOS sometimes keeps saying Accessibility is off even though it is switched on. Open **System Settings › Privacy & Security › Accessibility**, select TrackEdge, remove it with **−**, then add it again with **+**.

## Requirements

- macOS 14 (Sonoma) or later
- Apple Silicon or Intel Mac (one universal app)
- A built-in Force Touch trackpad or a Magic Trackpad
- For external monitor brightness: an Apple Silicon Mac and a monitor that supports DDC/CI (most do; some USB-C docks and TVs don't pass it through)

## Privacy

TrackEdge never connects to the internet and has no analytics or account. Touches are read in memory to recognise gestures and are never stored. A browser is asked only which tab is in front.

## Uninstall

Quit TrackEdge from its menu bar icon, move it from Applications to the Trash, and remove it from **Privacy & Security › Accessibility**. To also forget its settings, run `defaults delete dev.ayandas.trackedge` in Terminal.

---

<sub>Built by Ayan Das, with Claude (Anthropic) as the coding assistant.</sub>

<sub>Free under the [MIT licence](LICENSE). Written from scratch; no other app's code or artwork was used. The source is all here: build notes and checks are at the top of [build.sh](build.sh), and every change is in the [changelog](CHANGELOG.md).</sub>

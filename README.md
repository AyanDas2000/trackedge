<p align="center">
  <img src="docs/icon.png" width="128" alt="TrackEdge icon">
</p>

<h1 align="center">TrackEdge</h1>

<p align="center">
  Your Mac trackpad's four edges and four corners, as controls.<br>
  Volume, brightness, keyboard light, and one-flick back-and-forth between windows and browser tabs.<br>
  Free and open source. No account, no network, no analytics.
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/switcher-dark.png">
    <img src="docs/switcher-light.png" width="760" alt="The switcher: a glass row of apps, and resting on Safari opens its tabs above">
  </picture>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/popup-dark.png">
    <img src="docs/popup-light.png" width="380" alt="The glass level pop-up">
  </picture>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png">
    <img src="docs/settings-light.png" width="720" alt="Settings">
  </picture>
</p>

---

## What it does

Slide **one finger** along an edge of the trackpad. Normal pointing, scrolling and macOS gestures stay exactly as they were.

| Edge (default) | Gesture | What happens |
|---|---|---|
| **Right**: volume | slide up / down | Changes the volume of whatever is playing: speakers, headphones, AirPods, or a monitor's speakers |
| | double-tap | Mute, or jump to 25%, 50% or your own level, and back |
| **Left**: brightness | slide up / down | Changes the screen your pointer is on, including external monitors (DDC/CI, Apple Silicon) |
| | double-tap | Brightest, dimmest or your own level, and back |
| **Top**: keyboard light | slide sideways | Keyboard backlight, no F-keys needed |
| | …with music or video in front | **Scrubs through it instead**: slow slides move seconds, quick swipes jump far. Spotify and Music to the exact second; browser videos exactly when the browser allows JavaScript from Apple Events, else in 5-second steps. Double-tap plays or pauses |
| | double-tap | Lights off, and back |
| **Bottom**: windows & tabs | flick right | **Back to the window you just left.** Flick again to return: a one-move toggle, like a quick Alt+Tab on Windows |
| | slide right and keep going | **One strip of every window and every browser tab**, grouped by app. Slide left or right to move through it, lift to switch, slide back to the start to cancel |
| | flick left | **Back to the browser tab you just left** (Brave, Chrome, Edge, Vivaldi, Opera, Safari) |
| | double-tap | Every window, newest first. Scroll, use the arrow keys or Return to pick; Esc cancels |

Any edge can take any job: volume, brightness, keyboard light, windows & tabs, apps, music (flick for next/previous track, double-tap to play/pause) or nothing.

**Corners** (off until you choose): double-tap a corner for Mission Control, app windows, show desktop, Apps, play/pause, mute, lock screen, screenshot tools, Notification Center, or pausing TrackEdge.

**Keyboard** (optional): hold ⌥ Option and tap Tab for a Windows-style window switcher.

### Fine controls

- Speed, acceleration (quick slides go further, slow ones stay precise), step size (smooth, 1, 5 or 10%), fine control, hold ⇧ Shift for fine control
- Haptic detents every 10% (or every step), a firmer click at 0% and 100%, a light tick when an edge takes over; four strengths with a Try button; optional soft click sounds to match (soft, crisp or wooden, synthesised by the app, own volume); pointer held still while you adjust
- An on-screen level in the macOS style (top right, follows light and dark mode) or in TrackEdge colours
- Highest volume, lowest brightness, which screens brightness changes, volume click sound
- Edge width, how far you slide before it engages, how long you hold first, side-edge height, reversed direction per edge
- A live picture of the zones and your finger inside Settings while you tune them (never left on screen)

### Staying out of the way

- One switch turns everything off: in the menu bar, in Settings, or with **⌃⌥⌘T**. Each edge can be turned off from the menu bar too.
- Only a single finger that **starts on an edge** and **runs along it** counts. Two-, three- and four-finger gestures are never touched.
- Typing guard: edges are ignored for a moment after a key press, so a resting palm does nothing.
- Optional activation key (fn, left or right ⌥, ⌃): gestures only start while it's held.
- Pause in chosen apps, or whenever an app is full screen.
- Edge double-taps never click what's under the pointer: a tap on an edge waits a moment, and its click is dropped if a second tap follows or delivered if not. Clicks during a slide are dropped too.

## Install

1. Download `TrackEdge-x.y.z.zip` from [Releases](../../releases) and unzip it.
2. Move **TrackEdge.app** to **Applications**.
3. Open it once. TrackEdge is not notarised by Apple (that needs a paid developer account), so macOS blocks the first launch. Go to **System Settings › Privacy & Security**, scroll down and click **Open Anyway**, then confirm. This is needed once.
   Or, instead, run this once in Terminal:
   ```bash
   xattr -dr com.apple.quarantine /Applications/TrackEdge.app
   ```
4. A short setup guide opens: it moves the app into Applications if needed, walks through both permissions with their live status, sets start-at-login, and lets you try the edges with your finger shown live. Reopen it any time from the menu bar (Setup Guide…). Start-at-login can be switched off later on the Settings › Overview page.

Requirements: macOS 14 or later, Apple Silicon or Intel, a built-in Force Touch trackpad or a Magic Trackpad. External monitor brightness needs Apple Silicon and a monitor that supports DDC/CI.

## Permissions, and why

| Permission | Needed for | Without it |
|---|---|---|
| **Accessibility** (System Settings › Privacy & Security › Accessibility) | Switching to a specific window, scrolling in the switcher, the typing guard, ⌥Tab, ⌃⌥⌘T, swallowing edge tap-clicks, music keys | Volume, brightness and keyboard light still work |
| **Automation** for your browser (asked once per browser), and for Spotify, Music, TV or QuickTime | Tabs in the switcher, returning to the last tab, spotting a video site, exact seeking in those players | Windows only; seeking falls back to 5-second steps |

TrackEdge asks for Accessibility once. If you allowed it earlier and macOS keeps saying it isn't allowed (this happens after an update replaces the app), open the Accessibility list, select TrackEdge, remove it with **−**, then add it again with **+**.

## Privacy

TrackEdge never connects to the internet. Touches are read in memory to recognise gestures and are never stored. Settings live in `~/Library/Preferences/dev.ayandas.trackedge.plist`. The browser is asked for the id of the tab in front and nothing else.

## Uninstall

Quit TrackEdge from its menu, delete the app, and optionally:

```bash
defaults delete dev.ayandas.trackedge
```

Then remove it from the Accessibility list.

## Build from source

Needs only Xcode or the Command Line Tools (`xcode-select --install`). No packages.

```bash
git clone <this repository>
cd trackedge
./build.sh --install     # build for this Mac, copy to ~/Applications, launch
./build.sh --release     # universal build + zip in ./dist
```

Every build is ad-hoc signed, so macOS treats each one as a new app and asks for Accessibility again. To keep the permission across your own builds, create a self-signed code-signing certificate named **TrackEdge Signing** once (Keychain Access › Certificate Assistant › Create a Certificate…, type *Code Signing*; it does not need to be trusted). `build.sh` uses it automatically, or set `SIGN_IDENTITY`.

### Checks

```bash
build/TrackEdge.app/Contents/MacOS/TrackEdge --selftest          # gesture rules with simulated finger frames
build/TrackEdge.app/Contents/MacOS/TrackEdge --probe             # reads every level it can control, writes each back unchanged
build/TrackEdge.app/Contents/MacOS/TrackEdge --render-previews out/   # pop-ups and every settings page as PNGs
```

End to end through the running app, with simulated touches:

```bash
defaults write dev.ayandas.trackedge allowSimulation -bool true   # then relaunch TrackEdge
build/TrackEdge.app/Contents/MacOS/TrackEdge --sim "slide 0.97 0.30 0.97 0.45 0.4"   # right edge, up
build/TrackEdge.app/Contents/MacOS/TrackEdge --sim "tap 0.97 0.5; tap 0.97 0.5"      # double-tap: mute
defaults write dev.ayandas.trackedge allowSimulation -bool false
```

### How it works

| File | Role |
|---|---|
| `Multitouch.swift` | Raw finger frames and haptics from macOS's private MultitouchSupport framework, loaded at run time |
| `EdgeRecognizer.swift` | The gesture rules: a pure state machine, covered by `--selftest` |
| `EdgeController.swift` | Gestures to actions, guards, haptics, on-screen levels |
| `Controls.swift` | Volume (CoreAudio), built-in brightness (DisplayServices), keyboard light (CoreBrightness) |
| `DDC.swift` | External monitor brightness and speaker volume over DDC/CI, written from the VESA DDC/CI and MCCS specifications |
| `Switching.swift` | Window order and focus, browser tab history, app list, the switcher, and the event tap |
| `SystemActions.swift` | Corner actions and music keys |
| `Overlays.swift` | Pop-ups: Liquid Glass on macOS 26 and later |
| `SettingsView.swift`, `main.swift`, `Icons.swift` | Settings window, menu bar, artwork drawn in code |

Private frameworks can change in any macOS update. `--probe` shows quickly what still works.

## Contributing

Issues and pull requests are welcome. Please keep it dependency-free, run `--selftest` before sending a change, and add a self-test for any change to the gesture rules.

**Clean room.** TrackEdge was written from scratch. It was inspired by the public feature lists of paid trackpad-edge apps, but no other app's code, assets or wording were used, and no paid app was downloaded, run or inspected. Please keep it that way: learn from public documentation and specifications only. The method follows the [ArtCraft clean-room standard](https://github.com/storytold/craft-contrib/blob/main/standards/clean-room.md).

## License

[MIT](LICENSE)

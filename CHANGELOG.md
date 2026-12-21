# Changelog

## 2.1.7

- Slides are felt all the way through. In smooth mode the trackpad now clicks every 2.5% across the whole range (it used to be every 10% above 20%), and fast slides keep their clicks: ticks were dropped if they came within 45 ms of each other, now only within 20 ms.
- At 100% haptic strength every tick uses the trackpad's firmest click. Ticks used to be one level softer than the end stop, which made them feel shallow; the end stop is now a double click, so you still know you've hit it.
- The Mac's volume "pop" sound keeps its old, sparser spacing, so it doesn't chatter.

## 2.1.6

- The volume and brightness pop-ups no longer go missing. If you slid again just as a pop-up was fading out, macOS could take it off screen while TrackEdge still thought it was showing, so later slides changed the level with nothing on screen. Pop-ups now come back in front whenever they're hidden, and a fade-out no longer removes one that was just shown again.

## 2.1.5

- Volume no longer lags or jitters while music or video plays. Each volume change used to wait on macOS's audio service on the same thread that reads your finger; with sound playing that took about 7.7 ms of every 8.3 ms trackpad frame. Changes now go out in the background, latest level first, so the slide stays with your finger (0.01 ms a frame).
- Fewer accidental slides while typing:
  - a touch that lands while you're typing stays ignored until it lifts, however long it rests;
  - a palm-sized contact never starts a slide (a thumb still can);
  - a palm resting anywhere else on the trackpad blocks edge slides.

## 2.1.4

- Every click sound is back: all 14 show as tiles in Settings › Feel, and picking one plays it. The Setup Guide now lets you choose one too.
- Choices that had turned into pop-up menus (what each edge does, the corners, the sound, the hold-to-start key) are tiles again; on recent macOS those menus could show only the chosen item. The build now refuses pop-up menus so they can't come back.
- After macOS's Quit & Reopen, TrackEdge starts again by itself.
- Finishing or closing the Setup Guide opens Settings.
- The sidebar button slides the sidebar the way Finder does; ⌃⌘S works too.

## 2.1.3

- Opening TrackEdge while the Setup Guide is up brings the guide forward instead of also opening Settings.
- The permissions page says what to do when TrackEdge isn't in a System Settings list: click +, pick TrackEdge, turn it on, with a Show in Finder link to drag it in.
- After macOS's "Quit & Reopen", the Setup Guide comes back on the page you were on. It is finished only when you press Done or close it.
- Setup Guide pages scroll when they're long, so the buttons never move off screen.

## 2.1.2

- Settings has a sidebar button again: hide or show the list of pages from the top of the window.

## 2.1.1

- Reinstalling starts fresh: when the app is put back after being removed, its old settings are cleared and the Setup Guide opens. Updating to a newer version keeps your settings.
- Settings › About › Uninstall TrackEdge… removes its settings and login item and moves the app to the Trash.
- Only one copy runs at a time.
- Setup Guide: going Back slides the other way; picking a pop-up style shows it on screen; app names in the permissions list no longer cut off; text wraps cleanly.

## 2.1.0 (2026-12-14)

- Download as a DMG: open it and drag TrackEdge to Applications. The README is rewritten for people who use the app.
- Pop-up position setting (Feel › On-screen level › Where): Top middle (default) or Top right. The Solid capsule now draws its own pop-ups too, so everything appears in one place; macOS's own is used only when Top right is chosen.
- New icon, one mark everywhere (app icon, menu bar, setup guide, About): a frosted glass trackpad on a system-blue body, its right edge lit, a fingertip and the ticks a slide clicks through.
- Old screenshots removed; README shows fresh light and dark captures of the switcher, the pop-up and Settings.
- Every pop-up style now appears top right, where Golden Gate shows its own volume pop-up, so volume, brightness and keyboard light all appear in one place.
- The glass capsule now matches macOS's own: clear glass, no window shadow (it showed as a dark ring over light wallpapers), placed top right under the menu bar. Frosted and Solid add a hairline edge; the switcher keeps its regular glass.
- `--glass-shots` can use a plain white backdrop (TE_BACKDROP=white) to check glass over light backgrounds.
- Quick swipe on the windows edge: a fast swipe right goes straight to your latest app, however far it travels, with no strip flashing up; a fast swipe left goes to your last tab. A long, straight run along an edge now engages even when it is quicker than "Hold before it starts", which used to swallow quick swipes.
- Glass frosting setting (Feel › On-screen level): Clear, Standard, Frosted or Solid, for the pop-ups and the switcher, in light and dark.
- `--glass-shots` can target the second display (TE_SCREEN=1) and just the pop-ups (TE_ONLY=popups).
- Default pop-up is now the glass capsule: the Mac's capsule (icon and 16 segments) made of Liquid Glass, in light and dark, for sound, each display and the keyboard light. Every style can still be chosen: Glass capsule, Solid capsule, Control Center, Colourful.
- New app icon in the Golden Gate manner: a frosted glass trackpad on a light body, one lit edge in the system blue.
- New default pop-up: a Liquid Glass panel in the manner of Control Center's modules (title, thin slider between a small and a large icon), for sound, each display's brightness and the keyboard light, in light and dark. The capsule stays as an option.
- Tick strength is a dial in 20% steps, one per click strength the trackpad motor has.
- Double-tap choices are visible at a glance: segmented choices for volume and brightness, a switch for the keyboard light.
- Edge Zones: one accent colour that follows light and dark; "Side edges cover" now reads "Left and right edges reach", with an explanation.
- Seeking works on any full-screen video that is playing sound, on either display, even when the pointer rests on the other screen. Known players and sites keep exact seeking; any other app gets the arrow keys. A player that doesn't answer within 0.35 s (a streamed show, a permission prompt) falls back to the arrow keys instead of doing nothing.
- Full screen is now read from macOS itself (Golden Gate's full-screen windows leave the menu-bar strip free, so size alone was wrong). This also fixes "Pause in full screen".
- Clicks near an edge are no longer swallowed unless a slide is really under way, so menus and buttons there open first time.
- Seeking scales with finger speed much more: a slow drag moves second by second, a quick swipe can cross most of a film in one go (a 2-hour film: about 15 s per half-pad slowly, about an hour quickly). Players driven by arrow keys get up to 150 presses a second.
- Permissions in one place, in the setup guide and in Settings › Overview: Accessibility, Screen Recording and each browser or player, with live state. Each button asks macOS directly or opens the exact page in System Settings.
- Settings in the native Golden Gate manner: plain sidebar symbols, no colour blocks, menus for edge and corner jobs and click sounds, a quiet trackpad picture.
- `--glass-shots <dir>` captures real on-screen pictures of the glass over TrackEdge's own backdrop (TE_LOOK=light for light mode).
- Switcher redesigned: a glass row of apps with their names and tab counts, a tinted highlight, and — after a rest — a separate glass window above the app with live pictures of its windows (or its tabs), outlined as you slide through them.
- One pop-up style everywhere: the Mac's own capsule. Volume and keyboard light use macOS's real one; brightness on external screens (or when another app holds the brightness keys) gets a faithful copy, centred under the menu bar of each screen being changed.
- The switcher looks and moves like the Mac's own ⌘Tab: one row of app icons on glass, a soft highlight that glides to your pick, its name underneath. Opened tabs sit between hairlines; no coloured tiles. Follows light and dark mode.
- Fewer accidental taps: double-taps don't count for 1.5 s after typing, the second tap must land where the first did, any other contact cancels it, and palm-sized contacts are ignored.
- Brightness shows macOS's own pop-up on every screen, external ones included, and even when another app owns the brightness keys.
- Steady haptics: every tick in a gesture has the strength set in Settings; only the end stop is a notch firmer. Below 20% the ticks come every 2.5%, so quiet volume and dim screens still click under the finger.
- Calmer switcher colours: muted site tiles, neutral preview card and count badge.
- Resting on an app card shows a heads-up: a ring of light fills round the card, and a small badge says how many tabs or windows will open. Rest time now 400 ms by default.
- Optional picture of the window you're on above the strip (needs Screen Recording; pictures stay in memory). Tabs that aren't showing get a large site card.
- Click sounds are off by default.
- The switcher strip is app-first: one card per app, from every Space. Rest on an app (250 ms, adjustable) and its tabs or windows open right after it; leave that app either way and they fold up. Resting at the end of the pad keeps scrolling.
- Seeking follows the screen under the pointer: the player whose window is on top there, in front or not. The TV app and QuickTime now seek exactly; IINA, VLC, Infuse, mpv and others get their own arrow keys, sent straight to them.
- Volume, brightness (built-in screen) and keyboard light now go through the Mac's own keys in quarter steps, so macOS shows its own pop-up. TrackEdge's pop-up is only used where macOS has none (external monitors over DDC) or when "TrackEdge colours" is picked.
- Fixed: the pointer could lag by seconds. The pointer filter ran on the main thread, which waited on browsers answering tab questions. It now has its own thread, and browsers are asked in the background.
- The input filter restarts itself if macOS drops it, and logs its state to ~/Library/Logs/TrackEdge.log.
- Settings shows the Accessibility state live.
- Seeking reworked: speed-based (slow slides move seconds, quick swipes cross the track), counts the whole swipe, exact for Spotify and Music through one long-lived scripting helper, exact for browser videos when the browser allows JavaScript from Apple Events, 5-second key steps otherwise.
- 11 recorded click sounds to choose from (watch, scroll wheels, pens, switches and more; all CC0), next to the three made by the app. Picking one plays it.
- The pointer stays put and stray clicks are dropped while a finger works an edge, from the moment it lands there. The old freeze did nothing while TrackEdge was in the background.
- The window strip covers every Space, grouped by app, with each browser opened out into all its tabs.
- The keyboard-light edge seeks through music and video while they're in front: Spotify and Music exactly, with a timeline pop-up; video players and media sites with their own arrow keys. Double-tap plays or pauses. Can be switched off.
- Optional click sounds with each haptic tick: soft, crisp or wooden, made by the app itself, with their own volume and a Try button.

## 2.0.0

- Any job on any edge: volume, brightness, keyboard light, windows & tabs, apps, music.
- Windows & tabs: flick for the last window, hold for older ones, flick left for the last browser tab, double-tap for every window. Optional ⌥Tab switcher.
- Corner double-tap actions.
- Fine controls: speed, acceleration, step size, haptic strength, volume ceiling, brightness floor, all-screens brightness, reversed edges, zone tuning.
- Clash guards: master switch and ⌃⌥⌘T, typing guard, activation keys, per-app and full-screen pause.
- macOS-style Liquid Glass level pop-up, new icon, sidebar settings.
- Switcher strip: every window and every browser tab in one row, grouped by app; slide to move, lift to switch. Tab lists load in the background.
- Settings: every choice is visible (tiles and radio buttons, no pop-up menus); edges can be set to Nothing; corner jobs shown on the Edges page.
- First-run setup guide: move to Applications, permissions with live status, login, live try-it.
- Live zone view lives inside Settings instead of a floating window.
- Edge taps no longer click: first taps are held and replayed only if no second tap follows.
- Crisper haptics: 10% detents, end clicks, engage tick, rate-limited, Try button.
- Start-at-login follows the app if it moves.
- Asks for Accessibility only once.
- Universal build (Apple Silicon and Intel).

## 1.0.0

- Volume on the right edge, brightness (including external monitors over DDC/CI) on the left, keyboard light along the top, app switching on the bottom.

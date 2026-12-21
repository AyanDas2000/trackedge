// Connects gestures to actions: levels (volume, brightness, keyboard
// light), back-and-forth switching (windows, tabs, apps), music, and
// corner double-taps. Applies every guard: master switch, excluded apps,
// full screen, typing guard and activation key.

import AppKit

final class EdgeController {
    let hud = HUDHost()
    let switcher = Switcher()
    let input = InputFilter()
    private(set) var multitouch: MultitouchManager!
    var onEnabledChanged: () -> Void = {}

    /// Recognizers run on the framework's thread under this lock, so the
    /// click filter sees an edge tap before the click it causes.
    private let lock = NSLock()
    private var recognizers: [Int: EdgeRecognizer] = [:]
    private var config = RecognizerConfig()
    // Click filter state, written on the touch thread under `lock`.
    private var lastSingleTapUptime: TimeInterval = -1
    private var lastDoubleTapUptime: TimeInterval = -1
    private var lastGestureEndUptime: TimeInterval = -1
    private var gestureActive = false
    private var fingerOnPad = false
    private var edgeTouch = false
    private var edgeSlide = false
    private var lastTouch: (x: Float, y: Float)?
    private var activeEdgeForTouch: Edge?

    // Cached on the main thread for the framework thread to read.
    private var frontmostBundle: String?
    private var blocked = false

    // Slide state (main thread).
    /// Read once when a volume slide starts: each read is a round trip to
    /// the audio service, which is slow while sound is playing.
    private var slideAudio = (muted: false, route: AudioRoute.speakers, ddc: CGDirectDisplayID?.none)
    /// Volume writes go to their own queue, latest value wins: one write can
    /// take several milliseconds (longer over Bluetooth), and the finger
    /// must never wait for it.
    private let volumeQueue = DispatchQueue(label: "dev.ayandas.trackedge.volume", qos: .userInteractive)
    private let volumeLock = NSLock()
    private var pendingVolume: Float?
    private var level: Float = 0
    private var applied: Float = 0
    private var targets: [CGDirectDisplayID] = []
    private var hudScreen: NSScreen?
    private var cursorFrozen = false
    private var flickAccum: Float = 0
    private var lastSlideTime: Double = 0
    private var activeDevice: Int?
    private var activeEdge: Edge?
    private var scrubbing = false
    private var flickDone = false

    // Double-tap "and back" memory.
    private var volumeBefore: Float?
    private var brightnessBefore: [CGDirectDisplayID: Float] = [:]
    private var backlightBefore: Float?

    init() {
        multitouch = MultitouchManager { [weak self] device, touches, time in
            self?.frame(device: device, touches: touches, time: time)
        }
        switcher.tick = { [weak self] in self?.haptic(.detent) }
        input.switcher = switcher
        switcher.startBackgroundRefresh()
        switcher.onExpand = { [weak self] in self?.haptic(.engage) }
        switcher.fingerAlong = { [weak self] in
            guard let self else { return nil }
            return self.lock.withLock {
                guard let p = self.lastTouch, let e = self.activeEdgeForTouch else { return nil }
                return e.isVertical ? p.y : p.x
            }
        }
        // Have the player bridge ready before the finger lands on a media app.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { note in
            guard Prefs.d.bool(forKey: Key.seekWhenPlaying),
                  let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier,
                  MediaSeek.players[id] != nil || BrowserTabs.supports(id) else { return }
            MediaBridge.shared.warm()
        }
        input.clickDecision = { [weak self] in self?.clickDecision() ?? .pass }
        input.fingerDown = { [weak self] in
            guard let self else { return false }
            return self.lock.withLock { self.fingerOnPad }
        }
        input.pointerBlocked = { [weak self] in
            guard let self, Prefs.enabled, Prefs.d.bool(forKey: Key.freezeCursor) else { return false }
            // Only an engaged slide holds the pointer. A finger merely resting
            // near an edge is normal pointing and clicking.
            return self.lock.withLock { self.gestureActive }
        }
        input.secondTapWindow = { [weak self] in
            guard let self else { return 0.4 }
            return self.lock.withLock { Double(self.config.doubleTapGap) }
        }
        input.doubleTapSince = { [weak self] since in
            guard let self else { return false }
            return self.lock.withLock { self.lastDoubleTapUptime >= since }
        }
        input.onToggleHotkey = { [weak self] in self?.toggleEnabled() }
        frontmostBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        reloadSettings()
    }

    func start() {
        multitouch.start()
        input.start()
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.afterWake()
        }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.afterWake()
        }
        ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.frontmostBundle = app?.bundleIdentifier
            self?.updateBlocked()
        }
        ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateBlocked()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { _ in
            DispatchQueue.global().async { DDC.shared.refresh() }
        }
        // Full-screen state can change without an app switch.
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.updateBlocked() }
        if Prefs.d.bool(forKey: Key.allowSimulation) { Simulator.listen(self) }
    }

    private func afterWake() {
        lock.withLock { recognizers.removeAll() }
        unfreezeCursor()
        multitouch.scheduleRestart(after: 1.0)
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { DDC.shared.refresh() }
    }

    private func updateBlocked() {
        var b = false
        if let id = frontmostBundle, Prefs.excludedApps.contains(id) { b = true }
        if !b, Prefs.d.bool(forKey: Key.pauseInFullScreen), SystemActions.frontmostIsFullScreen() { b = true }
        lock.withLock { blocked = b }
    }

    func toggleEnabled() {
        Prefs.d.set(!Prefs.enabled, forKey: Key.enabled)
        reloadSettings()
        onEnabledChanged()
        hud.show(action: .windows, symbol: Prefs.enabled ? "hand.point.up.left.fill" : "hand.raised.slash.fill",
                 title: Prefs.enabled ? "TrackEdge on" : "TrackEdge paused",
                 subtitle: "⌃⌥⌘T switches it on and off", value: nil, on: Displays.screenUnderCursor)
        hud.hide(after: 1.2)
    }

    private func hasDoubleTap(_ a: EdgeAction) -> Bool {
        switch a {
        case .volume: return Prefs.d.string(forKey: Key.volumeDoubleTap) != "off"
        case .brightness: return Prefs.d.string(forKey: Key.brightnessDoubleTap) != "off"
        case .backlight: return Prefs.d.string(forKey: Key.backlightDoubleTap) != "off"
        case .windows, .apps, .media: return true
        case .none: return false
        }
    }

    private func usable(_ a: EdgeAction) -> Bool {
        a != .none && !(a == .backlight && !KeyboardBacklight.available)
    }

    func reloadSettings() {
        var c = RecognizerConfig()
        c.edgeWidth = Prefs.float(Key.edgeWidth)
        c.activation = Prefs.float(Key.activation)
        c.minContact = Prefs.d.double(forKey: Key.minContact)
        c.sideExtent = Prefs.sideExtent
        c.enabled = Set(Edge.allCases.filter { usable(Prefs.action($0)) })
        c.tapEdges = Set(Edge.allCases.filter { usable(Prefs.action($0)) && hasDoubleTap(Prefs.action($0)) })
        c.corners = Set(Corner.allCases.filter { Prefs.cornerAction($0) != .none })
        c.canActivate = { [weak self] in self?.mayActivate() ?? false }
        c.canStart = { [weak self] in !(self?.typingNow() ?? false) }
        lock.withLock {
            config = c
            for r in recognizers.values { r.config = c; r.reset() }
        }
        let wantsTabs = Prefs.enabled && (
            (Prefs.d.bool(forKey: Key.tabsOnFlickLeft) && Edge.allCases.contains { Prefs.action($0) == .windows })
            || (Prefs.d.bool(forKey: Key.seekWhenPlaying) && Edge.allCases.contains { Prefs.action($0) == .backlight }))
        if switcher.tabs.isOn != wantsTabs { switcher.tabs.isOn = wantsTabs }
        updateBlocked()
        DispatchQueue.main.async { LiveZones.views.allObjects.forEach { ($0 as? LiveZoneHost)?.configure() } }
    }

    /// Taps are easy to make by accident while typing (a palm, a brush near
    /// the edge), so they wait longer after the last key than slides do.
    private func typedRecently() -> Bool {
        guard Prefs.d.bool(forKey: Key.typingGuard) else { return false }
        let ms = max(1.5, Double(Prefs.d.integer(forKey: Key.typingGuardMs)) / 1000)
        return ProcessInfo.processInfo.systemUptime - input.lastKeyUptime < ms
    }

    /// A key was pressed within the typing guard's time (taps' longer wait aside).
    private func typingNow() -> Bool {
        guard Prefs.d.bool(forKey: Key.typingGuard) else { return false }
        let ms = Double(Prefs.d.integer(forKey: Key.typingGuardMs)) / 1000
        return ProcessInfo.processInfo.systemUptime - input.lastKeyUptime < ms
    }

    /// Runs on the framework thread when a slide is about to engage.
    private func mayActivate() -> Bool {
        if Prefs.d.bool(forKey: Key.typingGuard) {
            let ms = Double(Prefs.d.integer(forKey: Key.typingGuardMs)) / 1000
            if ProcessInfo.processInfo.systemUptime - input.lastKeyUptime < ms {
                if Prefs.d.bool(forKey: Key.allowSimulation) { simLog("slide refused: typing") }
                return false
            }
        }
        let flags = CGEventSource.flagsState(.combinedSessionState)
        switch Prefs.d.string(forKey: Key.activationKey) {
        case "fn": return flags.contains(.maskSecondaryFn)
        case "leftOption": return flags.rawValue & 0x20 != 0
        case "rightOption": return flags.rawValue & 0x40 != 0
        case "control": return flags.contains(.maskControl)
        default: return true
        }
    }

    // MARK: Click filter (event-tap thread)

    /// What to do with a click that macOS is about to deliver:
    /// - drop: it comes from a double-tap or a slide on an edge;
    /// - hold: it may be the first tap of a double-tap, so wait and see;
    /// - pass: an ordinary click.
    func clickDecision() -> ClickDecision {
        guard Prefs.d.bool(forKey: Key.ignoreEdgeTaps), Prefs.enabled else { return .pass }
        let now = ProcessInfo.processInfo.systemUptime
        return lock.withLock {
            // Drop only clicks that belong to a gesture: during an engaged slide,
            // right as it ends, or the tap that completed a double-tap.
            if gestureActive || now - lastGestureEndUptime < 0.15 || now - lastDoubleTapUptime < 0.45 { return .drop }
            if now - lastSingleTapUptime < 0.2 { return .hold }
            return .pass
        }
    }

    // MARK: Frames (framework thread)

    /// Also the entry point for simulated frames in end-to-end tests.
    func frame(device: Int, touches: [Touch], time: Double) {
        guard Prefs.enabled else { if device == -1 { simLog("disabled") }; return }
        let events: [GestureEvent] = lock.withLock {
            if blocked { if device == -1 { simLog("blocked") }; return [] }
            let r = recognizers[device] ?? {
                let n = EdgeRecognizer(config: config)
                recognizers[device] = n
                return n
            }()
            let ev = r.process(touches, time: time)
            let now = ProcessInfo.processInfo.systemUptime
            fingerOnPad = touches.contains { $0.isTouching }
            edgeTouch = recognizers.values.contains { $0.isEngaged }
            lastTouch = touches.first { $0.isTouching }.map { ($0.x, $0.y) }
            edgeSlide = recognizers.values.contains { $0.isSliding }
            for e in ev {
                switch e {
                case .tap: lastSingleTapUptime = now
                case .doubleTap, .cornerDoubleTap: lastDoubleTapUptime = now
                case let .began(edge, _): gestureActive = true; activeEdgeForTouch = edge
                case .ended, .cancelled: gestureActive = false; lastGestureEndUptime = now
                default: break
                }
            }
            return ev
        }
        if device == -1 && !events.isEmpty { simLog("events \(events)") }
        let showZones = LiveZones.watching
        if events.isEmpty && !showZones { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            for e in events { self.handle(e, device: device) }
            if showZones { self.updateZonePreview(touches: touches, active: self.activeEdge) }
        }
    }

    // MARK: Events (main thread)

    private func handle(_ event: GestureEvent, device: Int) {
        switch event {
        case let .began(edge, along):
            activeEdge = edge
            activeDevice = device
            if Prefs.action(edge) == .backlight, let t = MediaSeek.target(tabs: switcher.tabs) {
                beginSeek(t, along: Prefs.d.bool(forKey: Key.edgeInvert(edge)) ? -along : along)
                return
            }
            began(edge)
            if Prefs.action(edge).isLevel { haptic(.engage) }
            if Prefs.action(edge) == .windows { switcher.prepare() }
            // Flicks count from the first touch; sliders start from where they engage.
            if !Prefs.action(edge).isLevel {
                slide(edge, delta: Prefs.d.bool(forKey: Key.edgeInvert(edge)) ? -along : along, time: 0)
            }
        case let .slide(edge, delta, time):
            if seekTarget != nil { seekSlide(Prefs.d.bool(forKey: Key.edgeInvert(edge)) ? -delta : delta, time: time); return }
            slide(edge, delta: Prefs.d.bool(forKey: Key.edgeInvert(edge)) ? -delta : delta, time: time)
        case let .ended(edge):
            activeEdge = nil
            if seekTarget != nil { endSeek(); return }
            ended(edge, cancelled: false)
        case let .cancelled(edge):
            activeEdge = nil
            if seekTarget != nil { endSeek(); return }
            ended(edge, cancelled: true)
        case .tap:
            break
        case let .doubleTap(edge):
            activeDevice = device
            if typedRecently() { appLog("double-tap ignored: typing"); return }
            if Prefs.action(edge) == .backlight, MediaSeek.target(tabs: switcher.tabs) != nil {
                SystemActions.media(.play)
                haptic(.action)
                return
            }
            doubleTap(Prefs.action(edge))
        case let .cornerDoubleTap(corner):
            activeDevice = device
            if typedRecently() { appLog("corner double-tap ignored: typing"); return }
            haptic(.action)
            SystemActions.perform(Prefs.cornerAction(corner), controller: self)
        }
    }

    // MARK: Media seeking (the keyboard-light edge, while music or video is in front)

    private var seekTarget: MediaTarget?
    private var seekExact = false          // position known and settable
    private var seekReady = false          // the player has answered
    private var seekPos: Double = 0, seekDuration: Double = 0
    private var seekPendingWidths: Float = 0   // finger travel before the player answered
    private var seekLastSpeed: Float = 0
    private var seekKeySeconds: Double = 0     // keys mode: seconds asked for so far
    private var seekKeyPresses = 0
    private var seekLastDetent = 0
    private var seekTrace = (widths: Float(0), maxSpw: 0.0, frames: 0)
    private var seekLate: (target: MediaTarget, widths: Float, speed: Float)?

    private func beginSeek(_ t: MediaTarget, along: Float) {
        if Prefs.d.bool(forKey: Key.allowSimulation) { simLog("seek begin \(t.name)") }
        seekTarget = t
        seekTrace = (0, 0, 0)
        seekLastSpeed = 0
        seekExact = false
        seekReady = false
        seekPendingWidths = along          // the travel it took to engage counts too
        seekKeySeconds = 0
        seekKeyPresses = 0
        lastSlideTime = 0
        haptic(.engage)
        showSeek()
        if case .keys = t { seekReady = true; return }
        // A player that doesn't answer quickly (a permission prompt, or a
        // streamed show it can't report) gets the arrow keys instead.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.seekTarget == t, !self.seekReady else { return }
            self.seekReady = true
            if Prefs.d.bool(forKey: Key.allowSimulation) { simLog("seek ready keys (no answer)") }
            if self.seekPendingWidths != 0 { self.moveSeek(widths: self.seekPendingWidths, speed: self.seekLastSpeed) }
            self.seekPendingWidths = 0
        }
        MediaSeek.begin(t) { [weak self] r in
            if let self, self.seekTarget == t, self.seekReady {
                if r != nil { MediaSeek.end(t) }           // too late: keys already took over
                return
            }
            guard let self, self.seekTarget == t else {
                // The finger lifted before the player answered: still make the move.
                if let self, let (pos, dur) = r, let late = self.seekLate, late.target == t {
                    let spw = MediaSeek.secondsPerWidth(speed: late.speed, duration: dur)
                    let final = min(max(pos + Double(late.widths) * spw, 0), max(0, dur - 0.25))
                    MediaSeek.set(t, final)
                    if Prefs.d.bool(forKey: Key.allowSimulation) { simLog("seek late \(t.name) pos \(String(format: "%.2f", final))") }
                    self.seekLate = nil
                    if case .player = t { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { MediaSeek.set(t, final) } }
                }
                if r != nil { MediaSeek.end(t) }           // undo the pause
                return
            }
            self.seekReady = true
            if Prefs.d.bool(forKey: Key.allowSimulation) { simLog("seek ready \(r.map { String(format: "%.2f of %.1f", $0.0, $0.1) } ?? "keys")") }
            if let (pos, dur) = r {
                self.seekExact = true
                self.seekPos = pos
                self.seekDuration = dur
                self.seekLastDetent = Int(pos / self.seekDetentStep)
                if self.seekPendingWidths != 0 { self.moveSeek(widths: self.seekPendingWidths, speed: self.seekLastSpeed) }
            } else if self.seekPendingWidths != 0 {
                self.moveSeek(widths: self.seekPendingWidths, speed: self.seekLastSpeed)
            }
            self.seekPendingWidths = 0
            self.showSeek()
        }
    }

    private var seekDetentStep: Double { max(5, seekDuration / 60) }

    private func seekSlide(_ delta: Float, time: Double) {
        guard seekTarget != nil else { return }
        let dt = lastSlideTime > 0 ? max(time - lastSlideTime, 0.004) : 0.016
        lastSlideTime = time
        // Smooth the speed a little so one jittery frame doesn't jump.
        let speed = abs(delta) / Float(dt)
        seekLastSpeed = seekLastSpeed == 0 ? speed : seekLastSpeed * 0.6 + speed * 0.4
        guard seekReady else { seekPendingWidths += delta; return }
        moveSeek(widths: delta, speed: seekLastSpeed)
        showSeek()
    }

    private var seekKeyLastTime: TimeInterval = 0

    private func moveSeek(widths: Float, speed: Float) {
        guard let t = seekTarget else { return }
        let spw = MediaSeek.secondsPerWidth(speed: speed, duration: seekExact ? seekDuration : 2400)
        let seconds = Double(widths) * spw
        seekTrace.widths += widths; seekTrace.maxSpw = max(seekTrace.maxSpw, spw); seekTrace.frames += 1
        if seekExact {
            let target = min(max(seekPos + seconds, 0), max(0, seekDuration - 0.25))
            guard target != seekPos else { return }
            let atEnd = target <= 0 || target >= seekDuration - 0.25
            let d = Int(target / seekDetentStep)
            if atEnd && !(seekPos <= 0 || seekPos >= seekDuration - 0.25) { haptic(.wall) }
            else if d != seekLastDetent { haptic(.detent) }
            seekLastDetent = d
            seekPos = target
            MediaSeek.set(t, target)
        } else {
            // The player's own keys: one press per 5 s asked for, at most
            // about 150 a second so the player keeps up.
            seekKeySeconds += seconds
            let now = ProcessInfo.processInfo.systemUptime
            let budget = max(1, Int((now - seekKeyLastTime) * 150))
            seekKeyLastTime = now
            var want = Int((seekKeySeconds / 5).rounded(.towardZero))
            if abs(want - seekKeyPresses) > budget {
                want = seekKeyPresses + (want > seekKeyPresses ? budget : -budget)
                seekKeySeconds = Double(want) * 5
            }
            while seekKeyPresses != want {
                let forward = want > seekKeyPresses
                MediaSeek.pressArrow(forward: forward, pid: MediaSeek.pid(of: t))
                seekKeyPresses += forward ? 1 : -1
                haptic(.detent)
            }
        }
    }

    private func endSeek() {
        if let t = seekTarget, !seekReady, seekPendingWidths != 0 {
            seekLate = (t, seekPendingWidths, seekLastSpeed)
        }
        if Prefs.d.bool(forKey: Key.allowSimulation) {
            simLog("seek end \(seekTarget?.name ?? "-") exact \(seekExact) pos \(String(format: "%.2f", seekPos)) presses \(seekKeyPresses) widths \(seekTrace.widths) frames \(seekTrace.frames) maxSpw \(Int(seekTrace.maxSpw))")
        }
        if let t = seekTarget, seekExact {
            MediaSeek.end(t)
            // Spotify can drop the last of a quick run of moves: say it once more.
            if case .player = t {
                let final = seekPos
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { MediaSeek.set(t, final) }
            }
        }
        seekTarget = nil
        hud.hide(after: 1.0)
    }

    private func showSeek() {
        guard let t = seekTarget else { return }
        let screen = Displays.screenUnderCursor
        if seekExact {
            hud.show(action: .media, symbol: "play.fill", title: t.name,
                     subtitle: "\(MediaSeek.clock(seekPos)) / \(MediaSeek.clock(seekDuration))",
                     value: Float(seekDuration > 0 ? seekPos / seekDuration : 0), on: screen)
        } else if !seekReady {
            hud.show(action: .media, symbol: "play.fill", title: t.name, subtitle: "…", value: nil, on: screen)
        } else {
            let secs = seekKeyPresses * 5
            hud.show(action: .media, symbol: secs >= 0 ? "goforward" : "gobackward", title: t.name,
                     subtitle: secs == 0 ? "Slide to skip" : "\(secs > 0 ? "+" : "−")\(abs(secs)) s", value: nil, on: screen)
        }
    }

    /// Level as macOS knows it while the Mac's own keys drive it (1/64 steps).
    private var keyLevel: Float = 0
    private var keyDriven: SystemActions.LevelKey?

    /// Whether this slide is done with the Mac's own keys and pop-up: the
    /// "Like macOS" pop-up style, on the built-in screen and speakers.
    private func nativeKey(for a: EdgeAction) -> SystemActions.LevelKey? {
        // TrackEdge draws the pop-up itself in the glass and TrackEdge styles.
        // macOS's own pop-up sits top right; use it only when ours would be there too.
        guard Prefs.d.string(forKey: Key.hudStyle) == "mac",
              Prefs.d.string(forKey: Key.popupPlace) == "topRight" else { return nil }
        switch a {
        case .volume: return Volume.level != nil ? .volume : nil
        case .brightness:
            // Apps like Vorssaint take the brightness keys and draw their own pop-up; set it directly then.
            let keyThief = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.vorssaint.utils" }
            return !keyThief && targets.allSatisfy { CGDisplayIsBuiltin($0) != 0 } ? .brightness : nil
        case .backlight: return KeyboardBacklight.available ? .keyboardLight : nil
        default: return nil
        }
    }

    /// When the current slide started, to tell a quick swipe from a slide.
    private var gestureStart: TimeInterval = 0
    /// A swipe quicker than this switches straight to the latest app (right)
    /// or tab (left), however far it travelled.
    private let quickSwipe: TimeInterval = 0.22

    private func began(_ edge: Edge) {
        let a = Prefs.action(edge)
        gestureStart = ProcessInfo.processInfo.systemUptime
        flickAccum = 0
        flickDone = false
        lastSlideTime = 0
        if a.isLevel, Prefs.d.bool(forKey: Key.freezeCursor) { freezeCursor() }
        switch a {
        case .volume:
            volumeQueue.sync {}   // let any earlier write land first
            let muted = Volume.isMuted
            slideAudio = (muted, Volume.route, externalAudioDisplay)
            let sys = Volume.level
            level = muted ? 0 : (sys ?? externalVolumeLevel() ?? 0)
            sliding = sys != nil || slideAudio.ddc != nil
        case .brightness:
            let screen = Displays.screenUnderCursor
            hudScreen = screen
            targets = brightnessTargets(under: screen)
            level = Displays.brightness(targets[0]) ?? 0.5
        case .backlight:
            level = KeyboardBacklight.level ?? 0
        case .windows, .apps, .media, .none:
            return
        }
        applied = level
        keyLevel = level
        keyDriven = nativeKey(for: a)
        if keyDriven == nil { showHUD(a) }
    }

    private func slide(_ edge: Edge, delta: Float, time: Double) {
        let a = Prefs.action(edge)
        switch a {
        case .windows, .apps:
            flickAccum += delta
            if scrubbing { switcher.fingerMoved(delta) }
            // Right: walk back through windows (one step per 0.09 of travel).
            // Left on the windows edge: previous browser tab, once per slide.
            if flickAccum > 0.06 || scrubbing {
                if !scrubbing {
                    scrubbing = true
                    switcher.beginScrub(a == .apps ? .apps : .windows)
                }
                var steps = max(0, Int((flickAccum - 0.06) / 0.065) + 1)
                // Still within a quick swipe: hold at the latest app, so the
                // strip doesn't flash up and a fast swipe lands one step back.
                if ProcessInfo.processInfo.systemUptime - gestureStart < quickSwipe { steps = min(steps, 1) }
                switcher.scrub(to: flickAccum > 0.03 ? steps : 0)
            } else if flickAccum < -0.06, !flickDone {
                flickDone = true
                if a == .windows && Prefs.d.bool(forKey: Key.tabsOnFlickLeft) {
                    switcher.previousTab()
                } else {
                    switcher.beginScrub(a == .apps ? .apps : .windows)
                    switcher.scrub(to: 1)
                    switcher.endScrub()
                }
                haptic(.action)
            }
            return
        case .media:
            flickAccum += delta
            if !flickDone, abs(flickAccum) > 0.08 {
                flickDone = true
                SystemActions.media(flickAccum > 0 ? .next : .previous)
                haptic(.action)
                hud.show(action: .media, symbol: flickAccum > 0 ? "forward.fill" : "backward.fill",
                         title: flickAccum > 0 ? "Next track" : "Previous track", subtitle: "", value: nil,
                         on: Displays.screenUnderCursor)
                hud.hide(after: 0.8)
            }
            return
        case .none:
            return
        case .volume, .brightness, .backlight:
            break
        }

        let flags = CGEventSource.flagsState(.combinedSessionState)
        let fine = Prefs.d.bool(forKey: Key.fineControl) || (Prefs.d.bool(forKey: Key.shiftFine) && flags.contains(.maskShift))
        var gain: Float = (edge.isVertical ? 1.25 : 1.0) * Prefs.float(Key.speed) * (fine ? 0.35 : 1)
        // Acceleration: a quick slide covers more ground, a slow one stays precise.
        if Prefs.d.bool(forKey: Key.acceleration), !fine, lastSlideTime > 0 {
            let dt = max(time - lastSlideTime, 0.004)
            let speed = abs(delta) / Float(dt)          // pad widths per second
            gain *= min(2.2, max(0.7, 0.7 + speed * 0.9))
        }
        lastSlideTime = time
        level = min(max(level + delta * gain, 0), 1)

        var value = level
        if let step = Prefs.step { value = (level / step).rounded() * step }
        if a == .volume { value = min(value, Float(Prefs.d.integer(forKey: Key.volumeMax)) / 100) }
        if a == .brightness { value = max(value, Float(Prefs.d.integer(forKey: Key.brightnessMin)) / 100) }
        guard abs(value - applied) > 0.0005 else { return }

        // Detents: every step, or every 2.5% when sliding smoothly, so the
        // whole slide is felt; a firmer click when the level reaches either end.
        func notch(_ v: Float) -> Int {
            if let step = Prefs.step { return Int((v / step).rounded(.down)) }
            return Int((v / 0.025).rounded(.down))
        }
        // The Mac's volume "pop" keeps the old, sparser spacing (every 10%,
        // every 2.5% below 20%) so it doesn't chatter.
        func soundNotch(_ v: Float) -> Int {
            if let step = Prefs.step { return Int((v / step).rounded(.down)) }
            return v < 0.2 ? Int((v / 0.025).rounded(.down)) : 8 + Int(((v - 0.2) / 0.1).rounded(.down))
        }
        let crossed = notch(value) != notch(applied)
        let soundCrossed = soundNotch(value) != soundNotch(applied)
        let hitEnd = (value <= 0.0005 || value >= 0.9995) && value != applied
        let previous = applied
        applied = value
        if let key = keyDriven {
            // Press the Mac's key once per 1/64 the finger has moved.
            let presses = Int(((value - keyLevel) * 64).rounded())
            for _ in 0..<abs(presses) { SystemActions.levelKey(key, up: presses > 0) }
            keyLevel = min(max(keyLevel + Float(presses) / 64, 0), 1)
            if value <= 0.0005 || value >= 0.9995 {           // make sure the ends are reached
                SystemActions.levelKey(key, up: value > 0.5)
                keyLevel = value
            }
        } else {
            switch a {
            case .volume:
                if let d = slideAudio.ddc { _ = DDC.shared.set(d, .volume, value) } else { queueVolume(value) }
                if value > 0 { slideAudio.muted = false }
            case .brightness: for t in targets { _ = Displays.setBrightness(t, value) }
            case .backlight: KeyboardBacklight.set(value)
            default: break
            }
        }
        if hitEnd { haptic(.wall) } else if crossed && previous != value { haptic(.detent) }
        if (soundCrossed || hitEnd) && previous != value {
            if a == .volume, Prefs.d.bool(forKey: Key.feedbackSound) { SystemActions.playVolumeFeedback() }
        }
        if keyDriven == nil { showHUD(a) }
    }

    private func ended(_ edge: Edge, cancelled: Bool) {
        sliding = false
        unfreezeCursor()
        let a = Prefs.action(edge)
        if scrubbing {
            scrubbing = false
            if !cancelled, ProcessInfo.processInfo.systemUptime - gestureStart < quickSwipe, flickAccum > 0 {
                switcher.scrub(to: 1)                  // a quick swipe: the latest app
                if Prefs.d.bool(forKey: Key.allowSimulation) { simLog("quick swipe: latest app") }
            }
            cancelled ? switcher.cancelScrub() : switcher.endScrub()
        }
        if a.isLevel { hud.hide(after: 1.0) }
    }

    private func doubleTap(_ a: EdgeAction) {
        switch a {
        case .volume:
            let mode = Prefs.d.string(forKey: Key.volumeDoubleTap) ?? "mute"
            if mode == "mute" {
                Volume.isMuted.toggle()
            } else if mode != "off" {
                let preset: Float = mode == "25" ? 0.25 : mode == "50" ? 0.5
                    : Float(Prefs.d.integer(forKey: Key.volumeCustom)) / 100
                let current = Volume.level ?? 0
                if let before = volumeBefore, abs(current - preset) < 0.02 {
                    setVolume(before)
                    volumeBefore = nil
                } else {
                    volumeBefore = current
                    setVolume(preset)
                }
            }
            flashVolume()
        case .brightness:
            let mode = Prefs.d.string(forKey: Key.brightnessDoubleTap) ?? "max"
            guard mode != "off" else { return }
            let screen = Displays.screenUnderCursor
            hudScreen = screen
            targets = brightnessTargets(under: screen)
            let preset: Float = mode == "max" ? 1 : mode == "min" ? max(0.05, Float(Prefs.d.integer(forKey: Key.brightnessMin)) / 100)
                : Float(Prefs.d.integer(forKey: Key.brightnessCustom)) / 100
            let key = targets[0]
            let current = Displays.brightness(key) ?? 0.5
            if let before = brightnessBefore[key], abs(current - preset) < 0.02 {
                level = before
                brightnessBefore[key] = nil
            } else {
                brightnessBefore[key] = current
                level = preset
            }
            for t in targets { _ = Displays.setBrightness(t, level) }
            applied = level
            showHUD(.brightness)
            hud.hide(after: 1.2)
            haptic(.action)
        case .backlight:
            let current = KeyboardBacklight.level ?? 0
            if current > 0.01 {
                backlightBefore = current
                KeyboardBacklight.set(0)
                applied = 0
            } else {
                applied = backlightBefore ?? 0.5
                KeyboardBacklight.set(applied)
            }
            showHUD(.backlight)
            hud.hide(after: 1.2)
            haptic(.action)
        case .windows:
            switcher.openBrowser(.windows)
            if switcher.isBrowsing { switcher.scheduleCommit(after: 4.0) }
        case .apps:
            switcher.openBrowser(.apps)
            if switcher.isBrowsing { switcher.scheduleCommit(after: 4.0) }
        case .media:
            SystemActions.media(.play)
            haptic(.action)
            hud.show(action: .media, symbol: "playpause.fill", title: "Play / pause", subtitle: "", value: nil,
                     on: Displays.screenUnderCursor)
            hud.hide(after: 0.8)
        case .none:
            break
        }
    }

    // MARK: Brightness targets

    private func brightnessTargets(under screen: NSScreen) -> [CGDirectDisplayID] {
        let all = NSScreen.screens.map(Displays.id)
        switch Prefs.d.string(forKey: Key.brightnessTarget) {
        case "all": return [Displays.id(of: screen)] + all.filter { $0 != Displays.id(of: screen) }
        case "builtin": return [all.first { CGDisplayIsBuiltin($0) != 0 } ?? Displays.id(of: screen)]
        default: return [Displays.id(of: screen)]
        }
    }

    // MARK: Volume routing

    /// Monitors playing sound over HDMI/DisplayPort often have no software
    /// volume; their speakers can be set over DDC instead.
    private var externalAudioDisplay: CGDirectDisplayID? {
        guard Volume.route == .display else { return nil }
        let under = Displays.id(of: Displays.screenUnderCursor)
        if CGDisplayIsBuiltin(under) == 0, DDC.shared.isControllable(under) { return under }
        return NSScreen.screens.map(Displays.id).first { CGDisplayIsBuiltin($0) == 0 && DDC.shared.isControllable($0) }
    }

    private func externalVolumeLevel() -> Float? {
        guard let d = externalAudioDisplay else { return nil }
        return DDC.shared.cachedOrRead(d, .volume)
    }

    private func setVolume(_ v: Float) {
        volumeQueue.sync {}   // after any queued slide writes
        if !Volume.set(v), let d = externalAudioDisplay { _ = DDC.shared.set(d, .volume, v) }
    }

    /// During a slide: hand the level to the volume queue and return at once.
    private func queueVolume(_ v: Float) {
        volumeLock.lock()
        let idle = pendingVolume == nil
        pendingVolume = v
        volumeLock.unlock()
        guard idle else { return }   // a write is already scheduled; it will take this value
        volumeQueue.async { [weak self] in
            guard let self else { return }
            self.volumeLock.lock()
            let target = self.pendingVolume
            self.pendingVolume = nil
            self.volumeLock.unlock()
            if let target { _ = Volume.set(target) }
        }
    }

    // MARK: Feedback

    func flashVolume() {
        applied = Volume.level ?? applied
        showHUD(.volume)
        hud.hide(after: 1.2)
        haptic(.action)
    }

    private var capsules: [CGDirectDisplayID: MacCapsuleHUD] = [:]

    private var modules: [CGDirectDisplayID: GlassModuleHUD] = [:]

    private func module(for screen: NSScreen) -> GlassModuleHUD {
        let id = Displays.id(of: screen)
        if let m = modules[id] { return m }
        let m = GlassModuleHUD()
        modules[id] = m
        return m
    }

    private var glassCapsules: [String: MacCapsuleHUD] = [:]

    /// The capsule pop-up for a screen: glass, or solid in the "Solid capsule" style.
    private func glassCapsule(for screen: NSScreen) -> MacCapsuleHUD {
        let glass = Prefs.d.string(forKey: Key.hudStyle) != "mac"
        let key = "\(Displays.id(of: screen))-\(glass)"
        if let c = glassCapsules[key] { return c }
        let c = MacCapsuleHUD(glass: glass)
        glassCapsules[key] = c
        return c
    }

    /// Level, mute and output for the volume pop-up. Mid-slide these come
    /// from what we just set; otherwise they are read from the system.
    private var sliding = false
    private func volumeForHUD() -> (Float, Bool, AudioRoute)? {
        if sliding { return (applied, slideAudio.muted, slideAudio.route) }
        guard let v = Volume.level ?? (externalAudioDisplay != nil ? applied : nil) else { return nil }
        return (v, Volume.isMuted, Volume.route)
    }

    private func showHUD(_ a: EdgeAction) {
        guard Prefs.d.bool(forKey: Key.showHUD) else { return }
        let style = Prefs.d.string(forKey: Key.hudStyle)
        if style == "glassCapsule" || (style == "mac" && keyDriven == nil) {
            switch a {
            case .volume:
                if let (v, muted, route) = volumeForHUD() {
                    glassCapsule(for: Displays.screenUnderCursor).show(symbol: muted ? "speaker.slash.fill" : route.symbol,
                                                                       level: muted ? 0 : Double(v), on: Displays.screenUnderCursor)
                    return
                }
            case .brightness:
                let screen = hudScreen ?? Displays.screenUnderCursor
                let main = targets.first ?? Displays.id(of: screen)
                if CGDisplayIsBuiltin(main) != 0 || DDC.shared.isControllable(main) {
                    for id in (targets.isEmpty ? [main] : targets) {
                        let s = Displays.screen(for: id) ?? screen
                        glassCapsule(for: s).show(symbol: "sun.max.fill", level: Double(applied), on: s)
                    }
                    return
                }
            case .backlight:
                glassCapsule(for: Displays.screenUnderCursor).show(symbol: applied < 0.01 ? "light.min" : "light.max",
                                                                   level: Double(applied), on: Displays.screenUnderCursor)
                return
            default: break
            }
        }
        if Prefs.d.string(forKey: Key.hudStyle) == "glass" {
            switch a {
            case .volume:
                if let (v, muted, _) = volumeForHUD() {
                    module(for: Displays.screenUnderCursor).show(title: "Sound", low: muted ? "speaker.slash.fill" : "speaker.fill",
                                                                 high: "speaker.wave.3.fill", level: Double(v), dimmed: muted,
                                                                 on: Displays.screenUnderCursor)
                    return
                }
            case .brightness:
                let screen = hudScreen ?? Displays.screenUnderCursor
                let main = targets.first ?? Displays.id(of: screen)
                if CGDisplayIsBuiltin(main) != 0 || DDC.shared.isControllable(main) {
                    for id in (targets.isEmpty ? [main] : targets) {
                        let s = Displays.screen(for: id) ?? screen
                        module(for: s).show(title: "Display", low: "sun.min.fill", high: "sun.max.fill", level: Double(applied), on: s)
                    }
                    return
                }
            case .backlight:
                module(for: Displays.screenUnderCursor).show(title: "Keyboard", low: "light.min", high: "light.max",
                                                             level: Double(applied), on: Displays.screenUnderCursor)
                return
            default: break
            }
        }
        switch a {
        case .volume:
            let route = Volume.route
            let muted = Volume.isMuted
            let value = Volume.level ?? (externalAudioDisplay != nil ? applied : nil)
            let capped = Prefs.d.integer(forKey: Key.volumeMax) < 100 ? " · limit \(Prefs.d.integer(forKey: Key.volumeMax))%" : ""
            hud.show(action: .volume, symbol: muted ? "speaker.slash.fill" : route.symbol, title: "Volume",
                     subtitle: (value == nil ? "\(Volume.deviceName) · no volume control" : Volume.deviceName) + capped,
                     value: value, muted: muted, on: Displays.screenUnderCursor)
        case .brightness:
            let screen = hudScreen ?? Displays.screenUnderCursor
            let main = targets.first ?? Displays.id(of: screen)
            let controllable = CGDisplayIsBuiltin(main) != 0 || DDC.shared.isControllable(main)
            let sub = targets.count > 1 ? "All displays" : Displays.name(main) + (controllable ? "" : " · no DDC/CI")
            if controllable, Prefs.d.string(forKey: Key.hudStyle) != "trackedge" {
                // The Mac's capsule, on each screen being changed (macOS can't show its own there).
                for id in (targets.isEmpty ? [main] : targets) {
                    let cap = capsules[id] ?? MacCapsuleHUD()
                    capsules[id] = cap
                    cap.show(symbol: "sun.max.fill", level: Double(applied), on: Displays.screen(for: id) ?? screen)
                }
                return
            }
            hud.show(action: .brightness, symbol: "sun.max.fill", title: "Brightness", subtitle: sub,
                     value: controllable ? applied : nil, on: screen)
        case .backlight:
            hud.show(action: .backlight, symbol: applied < 0.01 ? "light.min" : "light.max", title: "Keyboard light",
                     subtitle: "Built-in keyboard", value: applied, on: Displays.screenUnderCursor)
        default:
            break
        }
    }

    enum HapticKind { case engage, detent, wall, action }
    private var lastHapticUptime: TimeInterval = 0

    /// One click on the trackpad. Detents closer than 20 ms are skipped:
    /// the motor can't separate them, and a fast slide still clicks ~50 times a second.
    func haptic(_ kind: HapticKind) {
        let feel = Prefs.d.bool(forKey: Key.haptics), sound = Prefs.d.bool(forKey: Key.tickSound)
        guard feel || sound else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if kind == .detent && now - lastHapticUptime < 0.02 {
            if Prefs.d.bool(forKey: Key.allowSimulation) { simLog("haptic dropped \(kind) at \(applied)") }
            return
        }
        lastHapticUptime = now
        if Prefs.d.bool(forKey: Key.allowSimulation) { simLog("haptic \(kind) at \(String(format: "%.3f", applied)) sys \(Volume.level.map { String(format: "%.3f", $0) } ?? "-")") }
        if sound {
            let name: String
            switch kind { case .engage: name = "engage"; case .detent: name = "detent"; case .wall: name = "wall"; case .action: name = "action" }
            TickSound.shared.play(name, style: TickStyle(rawValue: Prefs.d.string(forKey: Key.tickStyle) ?? "") ?? .soft,
                                  volume: Float(Prefs.d.integer(forKey: Key.tickVolume)) / 100)
        }
        guard feel else { return }
        let base = Int32(max(1, min(6, Prefs.d.integer(forKey: Key.hapticStrength))))
        let strength: Int32
        switch kind {
        // One strength for every tick in a gesture (the Settings slider);
        // the end stop is a notch firmer, so you know you've hit it. At 100%
        // every tick is the motor's firmest click (6), and the end stop
        // becomes a double click instead.
        case .engage, .detent: strength = base >= 5 ? 6 : base
        case .wall, .action: strength = min(6, base + 1)
        }
        let device = activeDevice
        if !multitouch.tick(deviceKey: device, strength: strength) {
            NSHapticFeedbackManager.defaultPerformer.perform(kind == .detent ? .alignment : .generic, performanceTime: .now)
        } else if kind == .wall && base >= 5 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                _ = self?.multitouch.tick(deviceKey: device, strength: 6)
            }
        }
    }

    private func freezeCursor() {
        guard !cursorFrozen else { return }
        CGAssociateMouseAndMouseCursorPosition(0)
        cursorFrozen = true
    }

    private func unfreezeCursor() {
        guard cursorFrozen else { return }
        CGAssociateMouseAndMouseCursorPosition(1)
        cursorFrozen = false
    }

    // MARK: Zone preview

    private func updateZonePreview(touches: [Touch], active: Edge?) {
        for v in LiveZones.views.allObjects {
        v.edgeWidth = Prefs.float(Key.edgeWidth)
        v.sideExtent = Prefs.sideExtent
        v.actions = Dictionary(uniqueKeysWithValues: Edge.allCases.map { ($0, usable(Prefs.action($0)) ? Prefs.action($0) : .none) })
        v.corners = Set(Corner.allCases.filter { Prefs.cornerAction($0) != .none })
        v.active = active
        v.touches = touches
        }
    }
}

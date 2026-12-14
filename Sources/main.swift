import ServiceManagement
import AppKit
import Darwin
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private var status: NSStatusItem!
    private var controller: EdgeController!
    var edgeController: EdgeController? { controller }
    private var settingsWindow: NSWindow?
    private let menu = NSMenu()
    private var reloadWork: DispatchWorkItem?

    func applicationDidFinishLaunching(_ note: Notification) {
        Prefs.registerDefaults()
        NSApp.applicationIconImage = Icons.drawAppIcon(size: 512)
        controller = EdgeController()
        controller.onEnabledChanged = { [weak self] in self?.updateIcon() }
        controller.start()

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.autosaveName = "TrackEdge"
        updateIcon()
        menu.delegate = self
        status.menu = menu

        // Any settings change, from the window or `defaults write`, applies at once.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.reloadWork?.cancel()
            let work = DispatchWorkItem { self?.controller.reloadSettings(); self?.updateIcon() }
            self?.reloadWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
        }

        // Accessibility powers window switching, the switcher's scrolling,
        // the typing guard and the click filter. macOS's dialog is shown once
        // only; after that the menu and the Overview page offer the way in.
        Install.closeOtherCopies()
        Install.startFreshIfReinstalled()
        let firstRun = !Prefs.d.bool(forKey: Key.didFirstRun)
        if !AXIsProcessTrusted() {
            if !firstRun && !Prefs.d.bool(forKey: Key.axPrompted) {
                Prefs.d.set(true, forKey: Key.axPrompted)
                let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                AXIsProcessTrustedWithOptions(opts)
            }
        }
        // Keeps the input filter alive: starts it once Accessibility is
        // allowed, and brings it back if macOS ever drops it.
        var lastState = ""
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self else { return }
            let trusted = AXIsProcessTrusted()
            if trusted { self.controller.input.ensureRunning() }
            let state = "accessibility \(trusted ? "allowed" : "NOT allowed"), input filter \(self.controller.input.isRunning ? "running" : "off")"
            if state != lastState { appLog(state); lastState = state }
        }
        LoginModel.shared.refreshLocation()
        if firstRun {
            Prefs.d.set(true, forKey: Key.didFirstRun)
            Prefs.d.set(false, forKey: Key.setupDone)
            if OnboardingModel.inApplications { LoginModel.shared.set(true) }   // lives in the menu bar from now on
            openOnboarding()
        } else if Prefs.d.object(forKey: Key.setupDone) as? Bool == false {
            // Quit part-way (macOS's "Quit & Reopen" after a permission): carry on where it was.
            openGuide(resume: true)
        }
    }

    private func updateIcon() {
        status.button?.image = Icons.menuBar(active: Prefs.enabled)
        status.button?.toolTip = Prefs.enabled ? "TrackEdge: on" : "TrackEdge: paused (⌃⌥⌘T)"
    }

    // Rebuilt on every open so the levels are live.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if !AXIsProcessTrusted() {
            let allow = NSMenuItem(title: "Allow Accessibility…", action: #selector(openAccessibility), keyEquivalent: "")
            allow.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
            allow.target = self
            menu.addItem(allow)
            menu.addItem(.separator())
        }
        let active = NSMenuItem(title: Prefs.enabled ? "TrackEdge is on" : "TrackEdge is paused",
                                action: #selector(toggleEnabled), keyEquivalent: "t")
        active.keyEquivalentModifierMask = [.control, .option, .command]
        active.state = Prefs.enabled ? .on : .off
        active.target = self
        menu.addItem(active)
        menu.addItem(.separator())

        func info(_ symbol: String, _ text: String) {
            let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.isEnabled = false
            menu.addItem(item)
        }
        func pct(_ v: Float?) -> String { v.map { "\(Int(($0 * 100).rounded()))%" } ?? "—" }
        info(Volume.isMuted ? "speaker.slash.fill" : Volume.route.symbol,
             "Sound  \(Volume.isMuted ? "Muted" : pct(Volume.level))  ·  \(Volume.deviceName)")
        let screen = Displays.screenUnderCursor
        info("sun.max.fill", "Display  \(pct(Displays.brightness(Displays.id(of: screen))))  ·  \(screen.localizedName)")
        if KeyboardBacklight.available { info("light.max", "Keyboard  \(pct(KeyboardBacklight.level))") }
        menu.addItem(.separator())

        let header = NSMenuItem(title: "Edges", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for edge in Edge.allCases {
            let current = Prefs.action(edge)
            let remembered = EdgeAction(rawValue: Prefs.d.string(forKey: "edge.\(edge.rawValue).last") ?? "") ?? Prefs.defaultActions[edge]!
            let shown = current == .none ? remembered : current
            let item = NSMenuItem(title: "\(edge.rawValue.capitalized):  \(shown.label)", action: #selector(toggleEdge(_:)), keyEquivalent: "")
            item.image = NSImage(systemSymbolName: shown.symbol, accessibilityDescription: nil)
            item.representedObject = edge.rawValue
            item.state = current == .none ? .off : .on
            item.target = self
            item.isEnabled = Prefs.enabled
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let guide = NSMenuItem(title: "Setup Guide…", action: #selector(openOnboarding), keyEquivalent: "")
        guide.target = self
        menu.addItem(guide)
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(NSMenuItem(title: "Quit TrackEdge", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func toggleEnabled() { controller.toggleEnabled() }

    @objc private func toggleEdge(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let edge = Edge(rawValue: raw) else { return }
        let current = Prefs.action(edge)
        if current == .none {
            let last = Prefs.d.string(forKey: "edge.\(raw).last") ?? Prefs.defaultActions[edge]!.rawValue
            Prefs.d.set(last, forKey: Key.edgeAction(edge))
        } else {
            Prefs.d.set(current.rawValue, forKey: "edge.\(raw).last")
            Prefs.d.set(EdgeAction.none.rawValue, forKey: Key.edgeAction(edge))
        }
    }

    private var onboardingWindow: NSWindow?

    /// The app that was in front before a TrackEdge window opened; it gets
    /// focus back when the last TrackEdge window closes.
    private var previousApp: NSRunningApplication?

    private func rememberFrontApp() {
        if let front = NSWorkspace.shared.frontmostApplication, front != NSRunningApplication.current {
            previousApp = front
        }
    }

    @objc func openOnboarding() { openGuide(resume: false) }

    func openGuide(resume: Bool) {
        if onboardingWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 560),
                             styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.contentViewController = NSHostingController(rootView: OnboardingView { [weak self, weak w] in
                w?.close()
                self?.openSettings()   // the guide hands over to the app itself
            })
            w.center()
            onboardingWindow = w
        }
        let model = OnboardingModel.shared
        let saved = OnboardingModel.Step(rawValue: Prefs.d.integer(forKey: Key.setupStep))
        model.forward = true
        model.step = resume ? (saved.flatMap { model.steps.contains($0) ? $0 : nil } ?? model.steps.first ?? .welcome)
                            : (model.steps.first ?? .welcome)
        rememberFrontApp()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView())
            host.sceneBridgingOptions = [.toolbars, .title]   // lets the sidebar show its hide/show button
            let w = NSWindow(contentViewController: host)
            w.toolbar = NSToolbar(identifier: "TrackEdgeSettings")
            w.title = "TrackEdge"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.toolbarStyle = .unified
            w.setContentSize(NSSize(width: 820, height: 620))
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            settingsWindow = w
        }
        // Show in the Dock and ⌘Tab while settings are open.
        OnboardingModel.shared.startWatching()
        rememberFrontApp()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === onboardingWindow {   // closed by hand: finished, and the app itself takes over
            Prefs.d.set(true, forKey: Key.setupDone)
            DispatchQueue.main.async { self.openSettings() }
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        let stillOpen = [settingsWindow, onboardingWindow].contains { $0 != nil && $0 !== closing && $0!.isVisible }
        if !stillOpen {
            NSApp.setActivationPolicy(.accessory)
            // Without this, TrackEdge keeps focus with no window and typing goes nowhere.
            OnboardingModel.shared.stopWatching()
            if NSApp.isActive, let app = previousApp, !app.isTerminated { app.activate() }
            else if NSApp.isActive { NSApp.hide(nil) }
            previousApp = nil
        }
        DispatchQueue.main.async { LiveZones.refresh() }
    }

    func windowDidChangeOcclusionState(_ notification: Notification) { LiveZones.refresh() }

    /// macOS's "Quit & Reopen" (after Screen Recording or Accessibility is
    /// turned on) quits TrackEdge but doesn't always start it again. When the
    /// quit comes from System Settings or the permission system, start again
    /// ourselves. A quit from the menu, the Dock or a logout is left alone.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if let event = NSAppleEventManager.shared().currentAppleEvent,
           let pidDesc = event.attributeDescriptor(forKeyword: keySenderPIDAttr) {
            let pid = pid_t(pidDesc.int32Value)
            var buf = [CChar](repeating: 0, count: 4096)
            let path = proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 ? String(cString: buf) : ""
            let fromPermissions = ["System Settings", "systempreferences", "tccd", "UserNotificationCenter", "universalAccessAuthWarn", "TCC"]
                .contains { path.contains($0) }
            appLog("quit requested by \((path as NSString).lastPathComponent)\(fromPermissions ? ", reopening" : "")")
            if fromPermissions, pid != ProcessInfo.processInfo.processIdentifier {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/bin/sh")
                p.arguments = ["-c", "sleep 1.5; /usr/bin/open \"\(Bundle.main.bundlePath)\""]
                try? p.run()
            }
        }
        return .terminateNow
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Opening the app again while the Setup Guide is up just brings the guide forward.
        if let guide = onboardingWindow, guide.isVisible {
            NSApp.activate(); guide.makeKeyAndOrderFront(nil)
        } else {
            openSettings()
        }
        return true
    }
}

// MARK: - Entry

let args = CommandLine.arguments
if args.contains("--selftest") {
    exit(SelfTest.run() ? 0 : 1)
} else if args.contains("--probe") {
    Probe.run()
    exit(0)
} else if let i = args.firstIndex(of: "--make-iconset"), i + 1 < args.count {
    Icons.writeIconset(to: args[i + 1])
    exit(0)
} else if let i = args.firstIndex(of: "--render-previews"), i + 1 < args.count {
    Previews.run(to: args[i + 1])
    exit(0)
} else if args.contains("--check-popups") {
    // Re-shows a capsule in the middle of its fade-out, on every screen, and
    // reports whether macOS still has it on screen afterwards.
    NSApplication.shared.setActivationPolicy(.accessory)
    func onScreen(_ w: NSWindow) -> Bool {
        let l = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return l.contains { ($0[kCGWindowNumber as String] as? Int) == w.windowNumber }
    }
    var results: [String] = []
    var steps: [(Double, () -> Void)] = []
    for screen in NSScreen.screens {
        let c = MacCapsuleHUD(glass: true)
        steps.append((0.2, { c.show(symbol: "speaker.wave.2.fill", level: 0.5, on: screen) }))
        steps.append((1.5 + 0.30, { c.show(symbol: "speaker.wave.2.fill", level: 0.6, on: screen) }))   // 0.3 s into the fade
        steps.append((0.3, { results.append("\(screen.localizedName): re-shown mid-fade, on screen = \(onScreen(c))") }))
        steps.append((0.05, { c.orderOut(nil) }))
    }
    func run(_ i: Int) {
        guard i < steps.count else { results.forEach { print($0) }; exit(0) }
        DispatchQueue.main.asyncAfter(deadline: .now() + steps[i].0) { steps[i].1(); run(i + 1) }
    }
    run(0)
    NSApplication.shared.run()
} else if args.contains("--bench-volume") {
    // Times one slide frame's worth of volume work (writes the current level back, so nothing changes).
    let cur = Volume.level ?? 0.5
    func time(_ label: String, _ body: () -> Void) {
        let t0 = DispatchTime.now().uptimeNanoseconds
        for _ in 0..<200 { body() }
        let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6 / 200
        print(String(format: "%@: %.3f ms per frame", label, ms))
    }
    print("output:", Volume.deviceName, Volume.route)
    time("set") { _ = Volume.set(cur) }
    var k = 0
    time("set, changing level") { k += 1; _ = Volume.set(cur + (k % 2 == 0 ? 0.01 : -0.01)) }
    _ = Volume.set(cur)
    time("set + pop-up reads") { _ = Volume.set(cur); _ = Volume.level; _ = Volume.isMuted; _ = Volume.route }
    // A one-second slide at 120 frames a second, old way and new way:
    // how long the touch thread is held up per frame, and when the last level lands.
    func slide(_ label: String, _ apply: (Float) -> Void, settle: () -> Void) {
        var worst = 0.0, total = 0.0
        let start = DispatchTime.now().uptimeNanoseconds
        for i in 0..<120 {
            let f0 = DispatchTime.now().uptimeNanoseconds
            apply(cur + (i % 2 == 0 ? 0.01 : -0.01) * Float(i % 5) / 4)
            let ms = Double(DispatchTime.now().uptimeNanoseconds - f0) / 1e6
            worst = max(worst, ms); total += ms
            let next = start + UInt64(i + 1) * 8_333_333
            let now = DispatchTime.now().uptimeNanoseconds
            if next > now { usleep(UInt32((next - now) / 1000)) }
        }
        let late0 = DispatchTime.now().uptimeNanoseconds
        settle()
        print(String(format: "%@: touch thread %.2f ms a frame (worst %.1f), %.0f ms over a 1 s slide, last level lands %.1f ms after the finger stops",
                     label, total / 120, worst, Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6 - 1000,
                     Double(DispatchTime.now().uptimeNanoseconds - late0) / 1e6))
    }
    slide("old", { _ = Volume.set($0); _ = Volume.level; _ = Volume.isMuted; _ = Volume.route }, settle: {})
    let q = DispatchQueue(label: "bench", qos: .userInteractive)
    let lock = NSLock(); var pending: Float?
    slide("new", { v in
        lock.lock(); let idle = pending == nil; pending = v; lock.unlock()
        if idle { q.async { lock.lock(); let t = pending; pending = nil; lock.unlock(); if let t { _ = Volume.set(t) } } }
    }, settle: { q.sync {} })
    _ = Volume.set(cur)
    exit(0)
} else if args.contains("--probe-media") {
    // What the seek edge would drive now (app names only, never titles).
    print("playing:", AudioActivity.playingBundles())
    print("full screen:", MediaSeek.fullScreenApps().compactMap(\.bundleIdentifier))
    exit(0)
} else if let i = args.firstIndex(of: "--glass-shots"), i + 1 < args.count {
    GlassShots.run(to: args[i + 1])
} else if let i = args.firstIndex(of: "--export-ticks"), i + 1 < args.count {
    TickSound.shared.export(to: args[i + 1])
    exit(0)
} else if let i = args.firstIndex(of: "--sim"), i + 1 < args.count {
    Simulator.send(args[i + 1])
    exit(0)
} else {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}


/// Install housekeeping: one running copy, and a fresh start after a reinstall.
enum Install {
    /// Only one TrackEdge runs: a newer launch asks any other copy to quit.
    static func closeOtherCopies() {
        let me = ProcessInfo.processInfo.processIdentifier
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        where app.processIdentifier != me { app.terminate() }
    }

    private static var bundleStamp: String {
        let path = Bundle.main.bundlePath
        let made = (try? FileManager.default.attributesOfItem(atPath: path)[.creationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return "\(path)|\(Int(made))|\(version)"
    }

    /// macOS gives an app no say when it is dragged to the Trash, so its
    /// settings would outlive it. Instead, when this copy is a reinstall
    /// (the last copy that ran is gone, or the same version was put back in
    /// its place), it starts from scratch and shows the Setup Guide. An
    /// update (a newer version in the same place) keeps everything.
    static func startFreshIfReinstalled() {
        guard OnboardingModel.inApplications else { return }   // test builds leave settings alone
        let now = bundleStamp
        defer { Prefs.d.set(bundleStamp, forKey: "installStamp") }
        guard let last = Prefs.d.string(forKey: "installStamp"), last != now else { return }
        let old = last.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        let new = now.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard old.count == 3, new.count == 3 else { return }
        let lastCopyGone = old[0] != new[0] && !FileManager.default.fileExists(atPath: old[0])
        let samePlaceSameVersion = old[0] == new[0] && old[2] == new[2]
        if lastCopyGone || samePlaceSameVersion { forgetEverything() }
    }

    /// Settings, login entry and log go; the next launch is a first launch.
    static func forgetEverything() {
        try? SMAppService.mainApp.unregister()
        if let id = Bundle.main.bundleIdentifier { Prefs.d.removePersistentDomain(forName: id) }
        try? FileManager.default.removeItem(atPath: NSHomeDirectory() + "/Library/Logs/TrackEdge.log")
        appLog("fresh start: settings cleared")
    }

    /// Settings › About › Uninstall: clears everything and moves the app to the Trash.
    static func uninstall() {
        let alert = NSAlert()
        alert.messageText = "Uninstall TrackEdge?"
        alert.informativeText = "This removes its settings and its login item, moves the app to the Trash and quits. Permissions you gave it can be removed in System Settings › Privacy & Security."
        alert.addButton(withTitle: "Uninstall")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        forgetEverything()
        NSWorkspace.shared.recycle([Bundle.main.bundleURL]) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}

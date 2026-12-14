// --glass-shots <dir>: real on-screen pictures of TrackEdge's glass. Puts up
// its own backdrop (a soft gradient, nothing of the user's) and draws Settings,
// the switcher and a pop-up over it, then captures just that area.
// TE_LOOK=light for light mode.

import AppKit
import SwiftUI

enum GlassShots {
    static var keep: [NSWindow] = []

    static func run(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: Previews.look)
        // TE_SCREEN=1: the second display. TE_ONLY=popups: just the pop-ups.
        let env = ProcessInfo.processInfo.environment
        let screen = NSScreen.screens[min(Int(env["TE_SCREEN"] ?? "0") ?? 0, NSScreen.screens.count - 1)]
        let popupsOnly = env["TE_ONLY"] == "popups"
        let area = screen.visibleFrame.insetBy(dx: 0, dy: 40)

        // Backdrop: a calm wallpaper-like gradient with a few soft shapes for the glass to bend.
        // It covers the whole screen, menu bar included, so no capture shows anything of the user's.
        let backdrop = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        backdrop.level = .mainMenu
        backdrop.isOpaque = true
        let light = Previews.look == .aqua
        if let path = env["TE_BACKDROP_IMAGE"], let img = NSImage(contentsOfFile: path) {
            // TE_BACKDROP_IMAGE=/path: fill the backdrop with this image (aspect-fill).
            backdrop.contentView = NSHostingView(rootView: Image(nsImage: img).resizable().scaledToFill()
                .frame(width: screen.frame.width, height: screen.frame.height).clipped())
        } else if env["TE_BACKDROP"] == "white" {
            backdrop.contentView = NSHostingView(rootView: Color.white)
        } else {
        backdrop.contentView = NSHostingView(rootView: ZStack {
            LinearGradient(colors: light ? [Color(red: 0.80, green: 0.86, blue: 0.97), Color(red: 0.96, green: 0.86, blue: 0.90)]
                                          : [Color(red: 0.10, green: 0.12, blue: 0.24), Color(red: 0.26, green: 0.14, blue: 0.30)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(Color.orange.opacity(0.55)).frame(width: 420).blur(radius: 30).offset(x: -260, y: 120)
            Circle().fill(Color.blue.opacity(0.5)).frame(width: 380).blur(radius: 30).offset(x: 300, y: -140)
            Circle().fill(Color.green.opacity(0.35)).frame(width: 300).blur(radius: 30).offset(x: 120, y: 220)
        })
        }
        backdrop.orderFrontRegardless()
        keep.append(backdrop)

        func capture(_ r: NSRect, _ name: String) {
            let top = NSScreen.screens[0].frame.maxY
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-x", "-R\(Int(r.minX)),\(Int(top - r.maxY)),\(Int(r.width)),\(Int(r.height))", "\(dir)/\(name).png"]
            try? p.run(); p.waitUntilExit()
        }

        var steps: [(Double, () -> Void)] = []
        if !popupsOnly {
        // Settings, a few pages.
        let host = NSHostingController(rootView: SettingsView())
        host.sceneBridgingOptions = [.toolbars, .title]
        let settings = NSWindow(contentViewController: host)
        settings.toolbar = NSToolbar(identifier: "TrackEdgeSettings")
        settings.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        settings.toolbarStyle = .unified
        settings.title = "TrackEdge"
        settings.level = .mainMenu
        settings.setContentSize(NSSize(width: 820, height: 600))
        settings.setFrameOrigin(NSPoint(x: area.midX - 410, y: area.midY - 300))
        keep.append(settings)
        for page in [Page.overview, .edges, .corners, .windows, .feel] {
            steps.append((0.2, { SettingsNav.shared.page = page; settings.orderFrontRegardless(); settings.makeKey() }))
            steps.append((1.0, { capture(settings.frame.insetBy(dx: -24, dy: -24), "settings-\(page.rawValue)") }))
        }
        if env["TE_ONLY_SIDEBAR"] != nil {
            steps.append((0.3, { SettingsNav.shared.page = .overview; settings.orderFrontRegardless(); settings.makeKey() }))
            steps.append((0.6, { SettingsNav.toggleSidebar() }))
            for i in 1...6 { steps.append((0.15, { capture(settings.frame.insetBy(dx: -40, dy: -40), "sb-hide-\(i)") })) }
            steps.append((0.6, { SettingsNav.toggleSidebar() }))
            for i in 1...6 { steps.append((0.15, { capture(settings.frame.insetBy(dx: -40, dy: -40), "sb-show-\(i)") })) }
        }
        steps.append((0.1, { settings.orderOut(nil) }))

        // The switcher with Safari opened.
        let switcher = SwitcherPanel()
        steps.append((0.2, {
            func icon(_ p: String) -> NSImage { NSWorkspace.shared.icon(forFile: p) }
            let safari = icon("/Applications/Safari.app")
            func card(_ p: String, _ n: String, _ count: Int = 0) -> SwitchItem {
                SwitchItem(icon: icon(p), title: n, subtitle: n, activate: {}, group: n, groupLabel: "", expandable: count)
            }
            func tab(_ t: String, _ site: String) -> SwitchItem {
                SwitchItem(icon: safari, title: t, subtitle: "Safari · \(site)", activate: {}, group: "s-tabs", groupLabel: "Safari tabs", site: site)
            }
            let items = [card("/System/Applications/Notes.app", "Notes"), card("/Applications/Safari.app", "Safari", 4),
                         tab("Pull request #42", "github.com"), tab("Event taps", "forums.swift.org"),
                         tab("Weather this week", "weather.com"), tab("Docs: NSPanel", "developer.apple.com"),
                         card("/System/Applications/Mail.app", "Mail"), card("/System/Library/CoreServices/Finder.app", "Finder"),
                         card("/System/Applications/Music.app", "Music")]
            switcher.present(items: items, selected: 3, on: screen, footer: "")
        }))
        steps.append((1.0, { capture(switcher.frame.union(switcher.windowsPanel.frame).insetBy(dx: -40, dy: -40), "switcher") }))
        steps.append((0.1, { switcher.clearSelection() }))
        steps.append((0.4, { capture(switcher.frame.union(switcher.windowsPanel.frame).insetBy(dx: -40, dy: -40), "switcher-noselect") }))
        steps.append((0.1, { switcher.dismiss() }))

        }

        // The pop-ups (the region stops short of the menu bar above them).
        func below(_ f: NSRect) -> NSRect { NSRect(x: f.minX - 40, y: f.minY - 30, width: f.width + 80, height: f.height + 30 + 7) }
        let module = GlassModuleHUD()
        steps.append((0.4, { module.show(title: "Display", low: "sun.min.fill", high: "sun.max.fill", level: 0.62, on: screen) }))
        steps.append((0.6, { capture(below(module.frame), "popup-display") }))
        steps.append((0.1, { module.show(title: "Sound", low: "speaker.fill", high: "speaker.wave.3.fill", level: 0.45, on: screen) }))
        steps.append((0.6, { capture(below(module.frame), "popup-sound") }))
        steps.append((0.1, { module.orderOut(nil) }))
        let glassCap = MacCapsuleHUD(glass: true)
        steps.append((0.4, { glassCap.show(symbol: "sun.max.fill", level: 0.62, on: screen) }))
        steps.append((0.04, { capture(below(glassCap.frame), "life-1-fading-in") }))
        steps.append((0.6, { capture(below(glassCap.frame), "popup-glass-capsule") }))
        // As in use: it fades out, sits hidden, then is shown again.
        steps.append((2.5, { glassCap.show(symbol: "sun.max.fill", level: 0.40, on: screen) }))
        steps.append((0.04, { capture(below(glassCap.frame), "life-2-fading-in-again") }))
        steps.append((0.5, { capture(below(glassCap.frame), "life-3-shown-again") }))
        steps.append((1.75, { capture(below(glassCap.frame), "life-4-fading-out") }))
        // Each frosting level (put back as it was afterwards).
        let savedLevel = Prefs.d.string(forKey: Key.glassLevel)
        for level in ["clear", "standard", "frosted", "solid"] {
            steps.append((0.3, { Prefs.d.set(level, forKey: Key.glassLevel); glassCap.show(symbol: "speaker.wave.2.fill", level: 0.5, on: screen) }))
            steps.append((0.5, { capture(below(glassCap.frame), "glass-\(level)") }))
        }
        steps.append((0.1, { if let s = savedLevel { Prefs.d.set(s, forKey: Key.glassLevel) } else { Prefs.d.removeObject(forKey: Key.glassLevel) } }))
        // Each glass capsule at a run of levels, for films (keyboard light included).
        for (name, symbol) in [("volume", "speaker.wave.2.fill"), ("brightness", "sun.max.fill"), ("keyboard", "light.max")] {
            for lv in [0.0, 0.25, 0.5, 0.75, 1.0] {
                let sym = name == "volume" && lv == 0 ? "speaker.slash.fill" : name == "keyboard" && lv == 0 ? "light.min" : symbol
                steps.append((0.25, { glassCap.show(symbol: sym, level: lv, on: screen) }))
                steps.append((0.45, { capture(below(glassCap.frame), "level-\(name)-\(Int(lv * 100))") }))
            }
        }
        steps.append((0.6, { glassCap.orderOut(nil) }))
        let capsule = MacCapsuleHUD()
        steps.append((0.4, { capsule.show(symbol: "speaker.wave.2.fill", level: 0.64, on: screen) }))
        steps.append((0.5, { capture(below(capsule.frame), "popup") }))
        steps.append((0.3, { exit(0) }))

        var t = 0.5
        for (delay, step) in steps { t += delay; DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: step) }
        app.run()
    }
}

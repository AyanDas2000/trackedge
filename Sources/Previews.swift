// `TrackEdge --render-previews DIR`: draws the app's own pop-ups and every
// settings page into PNG files, so the design can be checked without
// photographing anyone's screen.

import AppKit
import SwiftUI

enum Previews {
    static func run(to dir: String) {
        Prefs.registerDefaults()
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let screen = NSScreen.screens[0]

        let host = HUDHost()
        let hud = host.classic
        hud.show(action: .volume, symbol: "speaker.wave.2.fill", title: "Volume", subtitle: "MacBook Air Speakers",
                 value: 0.64, on: screen)
        save(panel: hud, "\(dir)/hud-volume.png")
        hud.show(action: .brightness, symbol: "sun.max.fill", title: "Brightness", subtitle: "External Display",
                 value: 0.82, on: screen)
        save(panel: hud, "\(dir)/hud-brightness.png")
        hud.show(action: .backlight, symbol: "light.max", title: "Keyboard light", subtitle: "Built-in keyboard",
                 value: 0.35, on: screen)
        save(panel: hud, "\(dir)/hud-keyboard.png")
        hud.show(action: .volume, symbol: "speaker.slash.fill", title: "Volume", subtitle: "AirPods Pro",
                 value: 0.47, muted: true, on: screen)
        save(panel: hud, "\(dir)/hud-muted.png")

        for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            host.mac.appearance = NSAppearance(named: look)
            host.mac.show(kind: .volume, title: "Volume", detail: "MacBook Air Speakers", value: 0.64, muted: false, on: screen)
            save(panel: host.mac, "\(dir)/mac-volume-\(name).png", backdrop: name == "light")
            host.mac.show(kind: .brightness, title: "Display", detail: "Built-in Display", value: 0.3, muted: false, on: screen)
            save(panel: host.mac, "\(dir)/mac-brightness-\(name).png", backdrop: name == "light")
        }

        // Demo content only: system apps and made-up pages, never what is running.
        func icon(_ path: String) -> NSImage { NSWorkspace.shared.icon(forFile: path) }
        let safari = icon("/Applications/Safari.app"), notes = icon("/System/Applications/Notes.app")
        let mail = icon("/System/Applications/Mail.app"), finder = icon("/System/Library/CoreServices/Finder.app")
        let music = icon("/System/Applications/Music.app")
        func tab(_ t: String, _ site: String, _ g: String) -> SwitchItem {
            SwitchItem(icon: safari, title: t, subtitle: "Safari · \(site)", activate: {}, group: g, groupLabel: "Safari", site: site)
        }
        let items: [SwitchItem] = [
            SwitchItem(icon: notes, title: "Trip plan", subtitle: "Notes", activate: {}, group: "n", groupLabel: "Notes"),
            tab("Pull request #42 · trackedge", "github.com", "s1"),
            tab("Swift Forums: event taps", "forums.swift.org", "s1"),
            tab("Weather this week", "weather.com", "s1"),
            SwitchItem(icon: mail, title: "Inbox", subtitle: "Mail", activate: {}, group: "m", groupLabel: "Mail"),
            tab("Design notes", "figma.com", "s2"),
            tab("Docs: NSPanel", "developer.apple.com", "s2"),
            SwitchItem(icon: finder, title: "Downloads", subtitle: "Finder", activate: {}, group: "f", groupLabel: "Finder"),
            SwitchItem(icon: music, title: "Focus mix", subtitle: "Music", activate: {}, group: "u", groupLabel: "Music"),
        ]
        let pill = SwitchPill()
        pill.show(items[1], position: nil, total: nil, on: screen, hint: items[1].subtitle)
        save(panel: pill, "\(dir)/pill.png")
        let switcher = SwitcherPanel()
        for sel in [1, 2, 5] {
            switcher.present(items: items, selected: sel, on: screen, footer: "Slide to choose · lift to switch · slide back to cancel")
            save(panel: switcher, "\(dir)/switcher-\(sel).png")
        }
        // The app-first strip: cards only, then Safari opened after a rest.
        func card(_ i: NSImage, _ name: String, _ sub: String, _ g: String) -> SwitchItem {
            SwitchItem(icon: i, title: name, subtitle: sub, activate: {}, group: g, groupLabel: "")
        }
        func t2(_ t: String, _ site: String) -> SwitchItem {
            SwitchItem(icon: safari, title: t, subtitle: "Safari · \(site)", activate: {}, group: "s-tabs", groupLabel: "Safari tabs", site: site)
        }
        let cards = [card(notes, "Notes", "Trip plan", "n"), card(safari, "Safari", "5 tabs · rest here to open", "s"),
                     card(mail, "Mail", "Inbox", "m"), card(finder, "Finder", "Downloads", "f"), card(music, "Music", "Focus mix", "u")]
        let footer = "Slide to choose · rest on an app for its tabs · lift to switch · slide off to cancel"
        switcher.present(items: cards, selected: 1, on: screen, footer: footer)
        save(panel: switcher, "\(dir)/switcher.png")
        let open = [cards[0], cards[1], t2("Pull request #42 · trackedge", "github.com"), t2("Swift Forums: event taps", "forums.swift.org"),
                    t2("Weather this week", "weather.com"), t2("Design notes", "figma.com"), t2("Docs: NSPanel", "developer.apple.com"),
                    cards[2], cards[3], cards[4]]
        switcher.present(items: open, selected: 3, on: screen, footer: footer)
        save(panel: switcher, "\(dir)/switcher-open.png")

        for step in OnboardingModel.Step.allCases {
            OnboardingModel.shared.step = step
            let host = NSHostingView(rootView: OnboardingView {})
            let window = NSWindow(contentRect: NSRect(x: -4000, y: 0, width: 600, height: 560),
                                  styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            window.orderFrontRegardless()
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            write(view: window.contentView!.superview ?? host, "\(dir)/guide-\(step.rawValue)-\(step).png")
            window.orderOut(nil)
        }

        for page in Page.allCases {
            SettingsNav.shared.page = page
            let host = NSHostingView(rootView: SettingsView())
            let window = NSWindow(contentRect: NSRect(x: -4000, y: 0, width: 820, height: 620),
                                  styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = host
            window.orderFrontRegardless()
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            write(view: window.contentView!.superview ?? host, "\(dir)/settings-\(page.rawValue).png")
            window.orderOut(nil)
        }
    }

    private static func save(panel: NSPanel, _ path: String, backdrop light: Bool = false) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        guard let content = panel.contentView else { return }
        // Composite on a calm backdrop, since the glass has nothing to blur off screen.
        let size = NSSize(width: content.bounds.width + 80, height: content.bounds.height + 80)
        let image = NSImage(size: size, flipped: false) { r in
            NSGradient(starting: light ? NSColor(srgbRed: 0.75, green: 0.82, blue: 0.95, alpha: 1) : NSColor(srgbRed: 0.10, green: 0.14, blue: 0.30, alpha: 1),
                       ending: light ? NSColor(srgbRed: 0.93, green: 0.85, blue: 0.92, alpha: 1) : NSColor(srgbRed: 0.30, green: 0.18, blue: 0.40, alpha: 1))?.draw(in: r, angle: -30)
            var radius: CGFloat = 20
            if #available(macOS 26.0, *), let g = panel.contentView as? NSGlassEffectView { radius = g.cornerRadius }
            let path = NSBezierPath(roundedRect: NSRect(x: 40, y: 40, width: content.bounds.width, height: content.bounds.height),
                                    xRadius: radius, yRadius: radius)
            (light ? NSColor(white: 0.97, alpha: 0.75) : NSColor(white: 0.12, alpha: 0.82)).setFill()
            path.fill()
            if let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
                content.cacheDisplay(in: content.bounds, to: rep)
                let img = NSImage(size: content.bounds.size)
                img.addRepresentation(rep)
                img.draw(in: NSRect(x: 40, y: 40, width: content.bounds.width, height: content.bounds.height))
            }
            return true
        }
        panel.orderOut(nil)
        writePNG(image, path)
    }

    private static func write(view: NSView, _ path: String) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    private static func writePNG(_ image: NSImage, _ path: String) {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return }
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

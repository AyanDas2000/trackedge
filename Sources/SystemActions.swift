// One-shot system actions for corners and the music edge.

import AppKit

enum SystemActions {
    // NX key types for the media keys (IOKit hidsystem ev_keymap.h).
    enum MediaKey: Int32 { case play = 16, next = 17, previous = 18 }

    /// Sends a media key the way the keyboard's own F7–F9 keys do.
    static func media(_ key: MediaKey) {
        func post(down: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            let data1 = Int((key.rawValue << 16) | ((down ? 0xA : 0xB) << 8))
            let ev = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                                        timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                                        data1: data1, data2: -1)
            ev?.cgEvent?.post(tap: .cghidEventTap)
        }
        post(down: true)
        post(down: false)
    }

    /// The Mac's own level keys. Pressing them (with ⌥⇧ for quarter steps)
    /// makes macOS change the level and show its own pop-up, exactly as the
    /// keyboard does. One press is 1/64 of the range.
    enum LevelKey { case volume, brightness, keyboardLight }
    static func levelKey(_ key: LevelKey, up: Bool) {
        let code: Int32
        switch key {
        case .volume: code = up ? 0 : 1
        case .brightness: code = up ? 2 : 3
        case .keyboardLight: code = up ? 21 : 22
        }
        for down in [true, false] {
            var flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            flags.formUnion([.option, .shift])
            let data1 = Int((code << 16) | ((down ? 0xA : 0xB) << 8))
            NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                               context: nil, subtype: 8, data1: data1, data2: -1)?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    static func perform(_ action: CornerAction, controller: EdgeController) {
        switch action {
        case .none:
            return
        case .missionControl:
            missionControl(nil)
        case .appWindows:
            missionControl("2")
        case .showDesktop:
            missionControl("1")
        case .apps:
            let apps = URL(fileURLWithPath: "/System/Applications/Apps.app")
            let launchpad = URL(fileURLWithPath: "/System/Applications/Launchpad.app")
            NSWorkspace.shared.open(FileManager.default.fileExists(atPath: apps.path) ? apps : launchpad)
        case .playPause:
            media(.play)
        case .mute:
            Volume.isMuted.toggle()
            controller.flashVolume()
        case .lockScreen:
            lockScreen()
        case .screenshot:
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app"))
        case .notificationCenter:
            // Clicking the clock opens Notification Center; there is no public call.
            clickMenuBarClock()
        case .toggleGestures:
            controller.toggleEnabled()
        }
    }

    private static func missionControl(_ arg: String?) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control")
        if let arg { p.arguments = [arg] }
        try? p.run()
    }

    private static func lockScreen() {
        let h = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW)
        if let h, let s = dlsym(h, "SACLockScreenImmediate") {
            typealias Fn = @convention(c) () -> Int32
            _ = unsafeBitCast(s, to: Fn.self)()
        } else {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            p.arguments = ["displaysleepnow"]
            try? p.run()
        }
    }

    private static func clickMenuBarClock() {
        guard let screen = NSScreen.screens.first else { return }
        let point = CGPoint(x: screen.frame.maxX - 60, y: 12)
        let saved = CGEvent(source: nil)?.location
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
                .post(tap: .cghidEventTap)
        }
        if let saved { CGWarpMouseCursorPosition(saved) }
    }

    /// True when the frontmost window covers its whole screen.
    static func frontmostIsFullScreen() -> Bool {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        guard let win = list.first(where: { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid
                                           && ($0[kCGWindowLayer as String] as? Int) == 0 }),
              let b = win[kCGWindowBounds as String] as? [String: CGFloat] else { return false }
        let rect = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
        return NSScreen.screens.contains { s in
            let id = Displays.id(of: s)
            let bounds = CGDisplayBounds(id)
            return abs(bounds.width - rect.width) < 2 && abs(bounds.height - rect.height) < 2
                && abs(bounds.minX - rect.minX) < 2 && abs(bounds.minY - rect.minY) < 2
        }
    }

    static func playVolumeFeedback() {
        let path = "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff"
        if let s = NSSound(contentsOfFile: path, byReference: true) { s.play() } else { NSSound(named: "Pop")?.play() }
    }
}


/// macOS's own on-screen pop-up (OSDUIHelper), drawn on any display. Used for
/// brightness where the brightness keys can't reach: external screens, or when
/// another app takes those keys.
enum SystemOSD {
    private typealias Show = @convention(c) (AnyObject, Selector, Int64, UInt32, UInt32, UInt32, UInt32, UInt32, Bool) -> Void
    private static let manager: NSObject? = {
        guard dlopen("/System/Library/PrivateFrameworks/OSD.framework/OSD", RTLD_NOW) != nil,
              let cls = NSClassFromString("OSDManager") as? NSObject.Type,
              let m = cls.perform(NSSelectorFromString("sharedManager"))?.takeUnretainedValue() as? NSObject else { return nil }
        return m
    }()
    private static let sel = NSSelectorFromString("showImage:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:")

    static var available: Bool { manager?.responds(to: sel) == true }

    /// image 1 = brightness. `level` 0...1, drawn as 64 quarter-steps.
    static func show(image: Int64 = 1, level: Double, on display: CGDirectDisplayID) {
        guard let m = manager, m.responds(to: sel) else { return }
        let f = unsafeBitCast(m.method(for: sel), to: Show.self)
        f(m, sel, image, display, 0x1f4, 1500, UInt32((max(0, min(1, level)) * 64).rounded()), 64, false)
    }
}

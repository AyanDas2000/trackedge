// Settings, stored in UserDefaults. The SwiftUI settings view binds to
// the same keys with @AppStorage.

import Foundation

/// What an edge does.
enum EdgeAction: String, CaseIterable, Identifiable {
    case none, volume, brightness, backlight, windows, apps, media

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "Nothing"
        case .volume: return "Volume"
        case .brightness: return "Brightness"
        case .backlight: return "Keyboard light"
        case .windows: return "Windows & tabs"
        case .apps: return "Apps"
        case .media: return "Music"
        }
    }

    var symbol: String {
        switch self {
        case .none: return "circle.slash"
        case .volume: return "speaker.wave.2.fill"
        case .brightness: return "sun.max.fill"
        case .backlight: return "light.max"
        case .windows: return "macwindow.on.rectangle"
        case .apps: return "square.grid.2x2.fill"
        case .media: return "playpause.fill"
        }
    }

    /// Slider actions want a continuous slide; the rest react to flicks.
    var isLevel: Bool { self == .volume || self == .brightness || self == .backlight }
}

/// What a corner double-tap does.
enum CornerAction: String, CaseIterable, Identifiable {
    case none, missionControl, appWindows, showDesktop, apps, playPause, mute, lockScreen, screenshot,
         notificationCenter, toggleGestures

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .none: return "nosign"
        case .missionControl: return "rectangle.3.group"
        case .appWindows: return "macwindow.on.rectangle"
        case .showDesktop: return "menubar.dock.rectangle"
        case .apps: return "square.grid.3x3.fill"
        case .playPause: return "playpause.fill"
        case .mute: return "speaker.slash.fill"
        case .lockScreen: return "lock.fill"
        case .screenshot: return "camera.viewfinder"
        case .notificationCenter: return "bell.badge.fill"
        case .toggleGestures: return "pause.circle.fill"
        }
    }

    var label: String {
        switch self {
        case .none: return "Nothing"
        case .missionControl: return "Mission Control"
        case .appWindows: return "App windows"
        case .showDesktop: return "Show desktop"
        case .apps: return "Open Apps"
        case .playPause: return "Play / pause"
        case .mute: return "Mute / unmute"
        case .lockScreen: return "Lock screen"
        case .screenshot: return "Screenshot tools"
        case .notificationCenter: return "Notification Center"
        case .toggleGestures: return "Pause TrackEdge"
        }
    }
}

enum Key {
    static let enabled = "enabled"
    static func edgeAction(_ e: Edge) -> String { "edge.\(e.rawValue).action" }
    static func edgeInvert(_ e: Edge) -> String { "edge.\(e.rawValue).invert" }
    static func corner(_ c: Corner) -> String { "corner.\(c.rawValue)" }
    static let edgeWidth = "edgeWidth"           // 0.03 ... 0.15
    static let activation = "activation"         // 0.01 ... 0.10
    static let minContact = "minContact"         // seconds
    static let sideExtent = "sideExtent"         // full | lowerHalf | lowerQuarter
    static let showZones = "showZones"
    static let speed = "speed"                   // 0.5 ... 2.0
    static let acceleration = "acceleration"
    static let step = "step"                     // smooth | 1 | 5 | 10
    static let fineControl = "fineControl"
    static let shiftFine = "shiftFine"
    static let haptics = "haptics"
    static let hapticStrength = "hapticStrength" // 1 ... 4 (+2 for end clicks)
    static let freezeCursor = "freezeCursor"
    static let showHUD = "showHUD"
    static let hudPosition = "hudPosition"       // bottom | top | center (TrackEdge style)
    static let hudStyle = "hudStyle"
    static let popupPlace = "popupPlace"     // topCenter | topRight (capsule and panel pop-ups)
    static let glassLevel = "glassLevel"     // clear, standard, frosted, solid
    static let windowPreviews = "windowPreviews"   // picture of the picked window above the strip
    static let tabsDwell = "tabsDwell"           // ms of rest on an app card before its tabs open
    static let seekWhenPlaying = "seekWhenPlaying" // keyboard-light edge seeks while media is in front
    static let tickSound = "tickSound"           // click sounds with the haptics
    static let tickStyle = "tickStyle"           // soft | crisp | wood
    static let tickVolume = "tickVolume"         // 0 ... 100"             // mac | trackedge
    static let axPrompted = "axPrompted"
    static let feedbackSound = "feedbackSound"
    static let volumeDoubleTap = "volumeDoubleTap"         // off | mute | 25 | 50 | custom
    static let volumeCustom = "volumeCustom"
    static let volumeMax = "volumeMax"                     // 10 ... 100
    static let brightnessDoubleTap = "brightnessDoubleTap" // off | max | min | custom
    static let brightnessCustom = "brightnessCustom"
    static let brightnessMin = "brightnessMin"             // 0 ... 30
    static let brightnessTarget = "brightnessTarget"       // pointer | all | builtin
    static let backlightDoubleTap = "backlightDoubleTap"   // off | toggle
    static let tabsOnFlickLeft = "tabsOnFlickLeft"
    static let windowSwitcherKey = "windowSwitcherKey"     // off | optionTab
    static let ignoreEdgeTaps = "ignoreEdgeTaps"
    static let typingGuard = "typingGuard"
    static let typingGuardMs = "typingGuardMs"
    static let pauseInFullScreen = "pauseInFullScreen"
    static let excludedApps = "excludedApps"               // [bundle id]
    static let activationKey = "activationKey"             // none | fn | leftOption | rightOption | control
    static let toggleHotkey = "toggleHotkey"               // ⌃⌥⌘T
    static let didFirstRun = "didFirstRun"
    /// Setup Guide finished (Done or closed by hand); until then it reopens where it was.
    static let setupDone = "setupDone"
    static let setupStep = "setupStep"
    static let allowSimulation = "allowSimulation"         // hidden, for end-to-end tests
}

enum Prefs {
    static let d = UserDefaults.standard

    static let defaultActions: [Edge: EdgeAction] = [.right: .volume, .left: .brightness, .top: .backlight, .bottom: .windows]

    static func registerDefaults() {
        var defaults: [String: Any] = [
            Key.enabled: true,
            Key.edgeWidth: 0.08,
            Key.activation: 0.04,
            Key.minContact: 0.10,
            Key.sideExtent: "full",
            Key.showZones: false,
            Key.speed: 1.0,
            Key.acceleration: true,
            Key.step: "smooth",
            Key.fineControl: false,
            Key.shiftFine: true,
            Key.haptics: true,
            Key.hapticStrength: 2,
            Key.freezeCursor: true,
            Key.showHUD: true,
            Key.hudPosition: "bottom",
            Key.hudStyle: "glassCapsule",
            Key.glassLevel: "standard",
            Key.popupPlace: "topCenter",
            Key.seekWhenPlaying: true,
            Key.tabsDwell: 400,
            Key.windowPreviews: true,
            Key.tickSound: false,
            Key.tickStyle: "soft",
            Key.tickVolume: 35,
            Key.feedbackSound: false,
            Key.volumeDoubleTap: "mute",
            Key.volumeCustom: 30,
            Key.volumeMax: 100,
            Key.brightnessDoubleTap: "max",
            Key.brightnessCustom: 50,
            Key.brightnessMin: 3,
            Key.brightnessTarget: "pointer",
            Key.backlightDoubleTap: "toggle",
            Key.tabsOnFlickLeft: true,
            Key.windowSwitcherKey: "off",
            Key.ignoreEdgeTaps: true,
            Key.typingGuard: true,
            Key.typingGuardMs: 500,
            Key.pauseInFullScreen: false,
            Key.excludedApps: [String](),
            Key.activationKey: "none",
            Key.toggleHotkey: true,
            Key.allowSimulation: false,
        ]
        for e in Edge.allCases {
            defaults[Key.edgeAction(e)] = defaultActions[e]!.rawValue
            defaults[Key.edgeInvert(e)] = false
        }
        for c in Corner.allCases { defaults[Key.corner(c)] = CornerAction.none.rawValue }
        d.register(defaults: defaults)
        migrateFromV1()
        // The glass pop-up replaced the capsule as the default (2026-12-13).
        // The glass capsule became the default (2026-12-13); move people off
        // the earlier defaults, keep any other choice.
        if !d.bool(forKey: "glassCapsuleMigrated") {
            if let v = d.string(forKey: Key.hudStyle), v == "mac" || v == "glass" { d.set("glassCapsule", forKey: Key.hudStyle) }
            d.set(true, forKey: "glassCapsuleMigrated")
        }
    }

    /// Version 1 stored some settings as words; turn them into the new values.
    private static func migrateFromV1() {
        if let w = d.object(forKey: Key.edgeWidth) as? String {
            d.set(w == "narrow" ? 0.05 : w == "wide" ? 0.12 : 0.08, forKey: Key.edgeWidth)
        }
        if let s = d.string(forKey: "sensitivity") {
            d.set(s == "high" ? 0.02 : s == "low" ? 0.07 : 0.04, forKey: Key.activation)
            d.removeObject(forKey: "sensitivity")
        }
        if d.object(forKey: "bottomQuarterOnly") != nil {
            if d.bool(forKey: "bottomQuarterOnly") { d.set("lowerQuarter", forKey: Key.sideExtent) }
            d.removeObject(forKey: "bottomQuarterOnly")
        }
        if d.string(forKey: Key.activationKey) == "option" { d.set("leftOption", forKey: Key.activationKey) }
        if d.object(forKey: "swapSides") != nil {
            if d.bool(forKey: "swapSides") {
                d.set(EdgeAction.volume.rawValue, forKey: Key.edgeAction(.left))
                d.set(EdgeAction.brightness.rawValue, forKey: Key.edgeAction(.right))
            }
            d.removeObject(forKey: "swapSides")
        }
        for (old, edge) in [("volumeOn", Edge.right), ("brightnessOn", .left), ("backlightOn", .top)] {
            if d.object(forKey: old) != nil {
                if !d.bool(forKey: old) { d.set(EdgeAction.none.rawValue, forKey: Key.edgeAction(edge)) }
                d.removeObject(forKey: old)
            }
        }
        d.removeObject(forKey: "appSwitchOn")
        d.removeObject(forKey: "launchedBefore")
    }

    static var enabled: Bool { d.bool(forKey: Key.enabled) }

    static func action(_ e: Edge) -> EdgeAction {
        EdgeAction(rawValue: d.string(forKey: Key.edgeAction(e)) ?? "") ?? .none
    }

    static func cornerAction(_ c: Corner) -> CornerAction {
        CornerAction(rawValue: d.string(forKey: Key.corner(c)) ?? "") ?? .none
    }

    static func float(_ key: String) -> Float { Float(d.double(forKey: key)) }

    /// nil means smooth.
    static var step: Float? {
        switch d.string(forKey: Key.step) {
        case "1": return 0.01
        case "5": return 0.05
        case "10": return 0.10
        default: return nil
        }
    }

    static var sideExtent: SideExtent { SideExtent(rawValue: d.string(forKey: Key.sideExtent) ?? "") ?? .full }

    static var excludedApps: [String] { d.stringArray(forKey: Key.excludedApps) ?? [] }
}

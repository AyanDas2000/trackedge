// The settings window: a sidebar of sections in the style of System
// Settings. Every control writes straight to UserDefaults; the app
// reloads on any change, so views carry no wiring of their own.

import ServiceManagement
import SwiftUI

// MARK: - Models (ObservableObject: the CLT toolchain has no @State macro)

final class SettingsNav: ObservableObject {
    static let shared = SettingsNav()
    @Published var page: Page? = .overview
    @Published var columns = NavigationSplitViewVisibility.all
    /// macOS's own sidebar toggle: it slides, like Finder and Mail.
    static func toggleSidebar() {
        if !NSApp.sendAction(#selector(NSSplitViewController.toggleSidebar(_:)), to: nil, from: nil) {
            withAnimation(.smooth(duration: 0.3)) { shared.columns = shared.columns == .detailOnly ? .all : .detailOnly }
        }
    }
}

enum Page: String, CaseIterable, Identifiable {
    case overview, edges, corners, volume, brightness, backlight, windows, feel, zones, clashes, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .edges: return "Edges"
        case .corners: return "Corners"
        case .volume: return "Volume"
        case .brightness: return "Brightness"
        case .backlight: return "Keyboard Light"
        case .windows: return "Windows & Tabs"
        case .feel: return "Feel"
        case .zones: return "Edge Zones"
        case .clashes: return "Avoid Clashes"
        case .about: return "About"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "rectangle.and.hand.point.up.left.filled"
        case .edges: return "square.dashed"
        case .corners: return "arrow.up.left.and.arrow.down.right"
        case .volume: return "speaker.wave.2.fill"
        case .brightness: return "sun.max.fill"
        case .backlight: return "light.max"
        case .windows: return "macwindow.on.rectangle"
        case .feel: return "hand.tap.fill"
        case .zones: return "ruler.fill"
        case .clashes: return "shield.lefthalf.filled"
        case .about: return "info.circle.fill"
        }
    }

    var tint: (Color, Color) {
        switch self {
        case .overview: return (Color(red: 0.42, green: 0.32, blue: 0.95), Color(red: 0.20, green: 0.18, blue: 0.55))
        case .edges: return (.blue, Color(red: 0.1, green: 0.3, blue: 0.8))
        case .corners: return (.teal, Color(red: 0.05, green: 0.45, blue: 0.55))
        case .volume: return c(.volume)
        case .brightness: return c(.brightness)
        case .backlight: return c(.backlight)
        case .windows: return c(.windows)
        case .feel: return (.pink, .purple)
        case .zones: return (.orange, .red)
        case .clashes: return (Color(white: 0.55), Color(white: 0.3))
        case .about: return (Color(white: 0.5), Color(white: 0.3))
        }
    }

    private func c(_ a: EdgeAction) -> (Color, Color) {
        let t = Theme.colors(a)
        return (Color(nsColor: t.0), Color(nsColor: t.1))
    }

    static let groups: [[Page]] = [[.overview], [.edges, .corners], [.volume, .brightness, .backlight, .windows],
                                   [.feel, .zones, .clashes], [.about]]
}

final class LoginModel: ObservableObject {
    static let shared = LoginModel()
    @Published var enabled = SMAppService.mainApp.status == .enabled
    @Published var error: String?

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        enabled = SMAppService.mainApp.status == .enabled
        if on { Prefs.d.set(Bundle.main.bundlePath, forKey: "loginPath") }
    }

    /// The login entry points at the copy that registered it. When this copy
    /// lives somewhere else (a move or an update), point it here instead.
    func refreshLocation() {
        guard SMAppService.mainApp.status == .enabled, OnboardingModel.inApplications,
              Prefs.d.string(forKey: "loginPath") != Bundle.main.bundlePath else { return }
        try? SMAppService.mainApp.unregister()
        set(true)
    }
}

final class ExclusionModel: ObservableObject {
    static let shared = ExclusionModel()
    @Published var ids: [String] = Prefs.excludedApps

    func add(_ id: String) {
        guard !ids.contains(id) else { return }
        ids.append(id)
        Prefs.d.set(ids, forKey: Key.excludedApps)
    }

    func remove(_ id: String) {
        ids.removeAll { $0 == id }
        Prefs.d.set(ids, forKey: Key.excludedApps)
    }

    func name(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    func icon(_ id: String) -> NSImage {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return NSImage() }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

// MARK: - Shell

/// A page or feature symbol in the native manner: monochrome, no colour
/// blocks. Large ones sit on a quiet rounded square.
struct Tile: View {
    let symbol: String
    let colors: (Color, Color)
    var size: CGFloat = 22

    var body: some View {
        if size <= 30 {
            Image(systemName: symbol).font(.system(size: size * 0.62)).foregroundStyle(.secondary).frame(width: size, height: size)
        } else {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(Color.primary.opacity(0.07))
                .frame(width: size, height: size)
                .overlay(Image(systemName: symbol).font(.system(size: size * 0.45, weight: .medium)).foregroundStyle(.primary.opacity(0.8)))
        }
    }
}

struct SettingsView: View {
    @ObservedObject var nav = SettingsNav.shared
    var body: some View {
        NavigationSplitView(columnVisibility: $nav.columns) {
            List(selection: $nav.page) {
                ForEach(Array(Page.groups.enumerated()), id: \.offset) { _, group in
                    Section {
                        ForEach(group) { p in
                            Label(p.title, systemImage: p.symbol)
                                .tag(p)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 200, max: 230)
        } detail: {
            Group {
                switch nav.page ?? .overview {
                case .overview: OverviewPage()
                case .edges: EdgesPage()
                case .corners: CornersPage()
                case .volume: VolumePage()
                case .brightness: BrightnessPage()
                case .backlight: BacklightPage()
                case .windows: WindowsPage()
                case .feel: FeelPage()
                case .zones: ZonesPage()
                case .clashes: ClashesPage()
                case .about: AboutPage()
                }
            }
            .navigationTitle((nav.page ?? .overview).title)
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button {
                        SettingsNav.toggleSidebar()
                    } label: { Image(systemName: "sidebar.left") }
                    .keyboardShortcut("s", modifiers: [.command, .control])
                    .help(nav.columns == .detailOnly ? "Show the sidebar" : "Hide the sidebar")
                }
            }
        }
        .toolbar(removing: .sidebarToggle)
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 760, minHeight: 560)
    }
}

/// Header shown at the top of each page.
struct PageHeader: View {
    let page: Page
    let text: String

    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Trackpad picture

struct TrackpadPicture: View {
    @AppStorage(Key.edgeAction(.left)) var left = EdgeAction.brightness.rawValue
    @AppStorage(Key.edgeAction(.right)) var right = EdgeAction.volume.rawValue
    @AppStorage(Key.edgeAction(.top)) var top = EdgeAction.backlight.rawValue
    @AppStorage(Key.edgeAction(.bottom)) var bottom = EdgeAction.windows.rawValue
    @AppStorage(Key.enabled) var enabled = true

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, bar: CGFloat = 5, inset: CGFloat = 12
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.primary.opacity(0.04))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
                edge(left).frame(width: bar, height: h * 0.6).position(x: inset + bar / 2, y: h / 2)
                edge(right).frame(width: bar, height: h * 0.6).position(x: w - inset - bar / 2, y: h / 2)
                edge(top).frame(width: w * 0.6, height: bar).position(x: w / 2, y: inset + bar / 2)
                edge(bottom).frame(width: w * 0.6, height: bar).position(x: w / 2, y: h - inset - bar / 2)
                label(left).position(x: inset + bar + 60, y: h / 2)
                label(right).position(x: w - inset - bar - 60, y: h / 2)
                label(top).position(x: w / 2, y: inset + bar + 18)
                label(bottom).position(x: w / 2, y: h - inset - bar - 18)
            }
            .opacity(enabled ? 1 : 0.5)
        }
    }

    private func edge(_ raw: String) -> some View {
        let on = (EdgeAction(rawValue: raw) ?? .none) != .none && enabled
        return Capsule().fill(on ? Color.accentColor : Color.primary.opacity(0.15))
    }

    private func label(_ raw: String) -> some View {
        let a = EdgeAction(rawValue: raw) ?? .none
        return Label(a == .none ? "Nothing" : a.label, systemImage: a == .none ? "nosign" : a.symbol)
            .font(.callout).foregroundStyle(a == .none ? .tertiary : .secondary)
    }
}

// MARK: - Pages

struct OverviewPage: View {
    @AppStorage(Key.enabled) var enabled = true
    @ObservedObject var login = LoginModel.shared
    @ObservedObject var perms = OnboardingModel.shared   // re-checks Accessibility every second

    var body: some View {
        Form {
            Section {
                TrackpadPicture().frame(height: 190).padding(.vertical, 8)
                Toggle(isOn: $enabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("TrackEdge is \(enabled ? "on" : "paused")").font(.headline)
                        Text("Turns every edge gesture on or off. Shortcut: ⌃⌥⌘T").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                Toggle("Open at login (stays in the menu bar)", isOn: Binding(get: { login.enabled }, set: { login.set($0) }))
                if let e = login.error { Text(e).font(.caption).foregroundStyle(.red) }
            }
            Section("How to use it") {
                HowRow(symbol: "speaker.wave.2.fill", action: .volume, text: "Slide one finger up or down the right edge. Double-tap to mute.")
                HowRow(symbol: "sun.max.fill", action: .brightness, text: "Slide the left edge. Changes the screen your pointer is on, external monitors included.")
                HowRow(symbol: "light.max", action: .backlight, text: "Slide sideways along the top edge. Double-tap to turn the keys dark and back.")
                HowRow(symbol: "macwindow.on.rectangle", action: .windows, text: "Swipe quickly right along the bottom: your latest app; quickly left: your last tab. Slide slowly for a strip of your apps, and rest on one to open its tabs. Double-tap: all windows.")
            }
            Section("Permissions") {
                PermissionRows()
                if !perms.axTrusted {
                    Text("Already switched on in that list? macOS keeps the permission of an older copy. Select TrackEdge, remove it with −, then add it again with +.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Hardware") {
                StatusRow(ok: DDC.shared.controllableCount > 0, text: "External displays with brightness control: \(DDC.shared.controllableCount)")
                StatusRow(ok: KeyboardBacklight.available, text: KeyboardBacklight.available ? "Keyboard light found" : "No keyboard light on this Mac")
            }
        }
        .formStyle(.grouped)
    }
}

struct HowRow: View {
    let symbol: String
    let action: EdgeAction
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            let t = Theme.colors(action)
            Tile(symbol: symbol, colors: (Color(nsColor: t.0), Color(nsColor: t.1)), size: 26)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct StatusRow: View {
    let ok: Bool
    let text: String
    var button: String? = nil
    var url: String? = nil

    var body: some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? .green : .orange)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer()
            if let button, let url {
                Button(button) { NSWorkspace.shared.open(URL(string: url)!) }
            }
        }
    }
}

struct EdgesPage: View {
    var body: some View {
        Form {
            Section { PageHeader(page: .edges, text: "Choose what each edge does. Any edge can take any job.").listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0)) }
            ForEach(Edge.allCases, id: \.self) { e in EdgeRow(edge: e) }
            CornerSummary()
            Section {
                Text("Slider jobs (volume, brightness, keyboard light) follow your finger. Switching and music react to a flick: right or up is forward. A double-tap does each job's extra action.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct EdgeRow: View {
    let edge: Edge
    @AppStorage var action: String
    @AppStorage var invert: Bool

    init(edge: Edge) {
        self.edge = edge
        _action = AppStorage(wrappedValue: Prefs.defaultActions[edge]!.rawValue, Key.edgeAction(edge))
        _invert = AppStorage(wrappedValue: false, Key.edgeInvert(edge))
    }

    var body: some View {
        Section("\(edge.rawValue.capitalized) edge") {
            ChoiceGrid(options: EdgeAction.allCases.map { ($0.rawValue, $0 == .none ? "Nothing" : $0.label, $0 == .none ? "nosign" : $0.symbol) },
                       selection: $action, minWidth: 165)
            Toggle(edge.isVertical ? "Reverse direction (slide down to raise)" : "Reverse direction (slide left to raise)", isOn: $invert)
        }
    }
}

struct CornersPage: View {
    var body: some View {
        Form {
            Section { PageHeader(page: .corners, text: "Double-tap a corner of the trackpad for a quick action. A double-tap is needed so a stray tap never fires one.").listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0)) }
            Section {
                ForEach(Corner.allCases, id: \.self) { c in CornerRow(corner: c) }
            }
        }
        .formStyle(.grouped)
    }
}

struct CornerRow: View {
    let corner: Corner
    @AppStorage var action: String

    init(corner: Corner) {
        self.corner = corner
        _action = AppStorage(wrappedValue: CornerAction.none.rawValue, Key.corner(corner))
    }

    var title: String {
        switch corner {
        case .topLeft: return "Top left"
        case .topRight: return "Top right"
        case .bottomLeft: return "Bottom left"
        case .bottomRight: return "Bottom right"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            ChoiceGrid(options: CornerAction.allCases.map { ($0.rawValue, $0.label, $0.symbol) }, selection: $action, minWidth: 150)
        }
        .padding(.vertical, 4)
    }
}

struct VolumePage: View {
    @AppStorage(Key.volumeDoubleTap) var doubleTap = "mute"
    @AppStorage(Key.volumeCustom) var custom = 30
    @AppStorage(Key.volumeMax) var maxVol = 100
    @AppStorage(Key.feedbackSound) var sound = false

    var body: some View {
        Form {
            Section { PageHeader(page: .volume, text: "Sound for whatever is playing now: speakers, headphones, AirPods or a monitor's speakers.").listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0)) }
            Section("Double-tap") {
                Picker("Double-tap the edge", selection: $doubleTap) {
                    Text("Off").tag("off"); Text("Mute").tag("mute"); Text("25%").tag("25"); Text("50%").tag("50"); Text("My level").tag("custom")
                }
                .pickerStyle(.segmented)
                if doubleTap == "custom" { LabeledSlider(title: "My level", value: $custom, range: 0...100) }
                Text("Double-tap again to go back to where you were.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Limits and sound") {
                LabeledSlider(title: "Highest volume", value: $maxVol, range: 10...100)
                Toggle("Play the volume click as it changes", isOn: $sound)
            }
        }
        .formStyle(.grouped)
    }
}

struct BrightnessPage: View {
    @AppStorage(Key.brightnessTarget) var target = "pointer"
    @AppStorage(Key.brightnessDoubleTap) var doubleTap = "max"
    @AppStorage(Key.brightnessCustom) var custom = 50
    @AppStorage(Key.brightnessMin) var minB = 3

    var body: some View {
        Form {
            Section { PageHeader(page: .brightness, text: "Built-in screen directly; external monitors over DDC/CI, the same channel as the monitor's own buttons.").listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0)) }
            Section("Which screen") {
                Picker("Change", selection: $target) {
                    Text("The screen my pointer is on").tag("pointer")
                    Text("All screens together").tag("all")
                    Text("Only the built-in screen").tag("builtin")
                }
                .pickerStyle(.radioGroup)
            }
            Section("Double-tap") {
                Picker("Double-tap the edge", selection: $doubleTap) {
                    Text("Off").tag("off"); Text("Brightest").tag("max"); Text("Dimmest").tag("min"); Text("My level").tag("custom")
                }
                .pickerStyle(.segmented)
                if doubleTap == "custom" { LabeledSlider(title: "My level", value: $custom, range: 0...100) }
            }
            Section("Safety") {
                LabeledSlider(title: "Never dimmer than", value: $minB, range: 0...30)
                Text("Keeps the screen readable at the bottom of a slide.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct BacklightPage: View {
    @AppStorage(Key.seekWhenPlaying) var seek = true
    @AppStorage(Key.backlightDoubleTap) var doubleTap = "toggle"

    var body: some View {
        Form {
            Section { PageHeader(page: .backlight, text: "The keyboard's own light. Works without the F-keys.").listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0)) }
            Section("Music and video") {
                Toggle("Seek through music or video while it plays", isOn: $seek)
                Text("Works on any full-screen video that is playing, and on the player in front. Slow slides move a second or two, quick ones jump far. Spotify and Music move to the exact second. Double-tap plays or pauses. Anywhere else this edge is the keyboard light.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Videos in a browser (YouTube, Netflix and others) skip in 5-second steps. For smooth scrubbing that pauses under your finger, turn on Allow JavaScript from Apple Events: in Brave or Chrome under View › Developer, in Safari under Develop (Settings › Advanced › Show features for web developers). It lets apps you've allowed to control the browser run scripts in its pages.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Double-tap the edge to turn the keys dark, and again to bring them back",
                       isOn: Binding(get: { doubleTap == "toggle" }, set: { doubleTap = $0 ? "toggle" : "off" }))
                if !KeyboardBacklight.available { Text("This Mac has no keyboard light.").foregroundStyle(.orange) }
            }
        }
        .formStyle(.grouped)
    }
}

struct WindowsPage: View {
    @AppStorage(Key.tabsOnFlickLeft) var tabs = true
    @AppStorage(Key.tabsDwell) var dwell = 400
    @AppStorage(Key.windowPreviews) var previews = true
    @AppStorage(Key.windowSwitcherKey) var key = "off"

    /// Other window switchers that may already own a keyboard shortcut.
    var otherSwitcher: String? {
        let known = ["com.vorssaint.utils": "Vorssaint", "com.lwouis.alt-tab-macos": "AltTab",
                     "com.stclairsoft.Witch": "Witch", "com.contextsformac.Contexts": "Contexts"]
        return NSWorkspace.shared.runningApplications.compactMap { known[$0.bundleIdentifier ?? ""] }.first
    }

    var body: some View {
        Form {
            Section { PageHeader(page: .windows, text: "Go back and forth between the two things you use most: windows, or tabs in your browser.").listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0)) }
            Section("Gestures on the switching edge") {
                GestureRow(gesture: "Flick right", result: "Back to the window you just left. Flick again to return: a one-move toggle.")
                GestureRow(gesture: "Slide right", result: "A strip of your apps, every Space, most recent first. Lift to switch; slide off the edge to cancel.")
                GestureRow(gesture: "Rest on an app", result: "Its tabs (or windows) open right after it. Slide on through them; leave the app either way and they fold up.")
                GestureRow(gesture: "Rest at the end of the pad", result: "Keeps scrolling, faster the longer you rest, until the list runs out.")
                GestureRow(gesture: "Flick left", result: tabs ? "Back to the tab you just left (Brave, Chrome, Edge, Safari). Other apps: last window." : "Last window.")
                GestureRow(gesture: "Double-tap", result: "All windows, newest first. Scroll to choose, pause to switch.")
            }
            Section("Tabs") {
                LabeledSlider(title: "Rest on an app this long to open its tabs", value: $dwell, range: 150...800, unit: " ms", step: 50)
                Toggle("Show a picture of the window you're on", isOn: $previews)
                if previews && !CGPreflightScreenCaptureAccess() {
                    HStack {
                        Text("Needs Screen Recording. Pictures stay in memory while you slide and are never saved.")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Allow…") { CGRequestScreenCaptureAccess() }
                    }
                }
                Toggle("Flick left switches to the last browser tab", isOn: $tabs)
                Text("macOS asks once per browser to let TrackEdge read the current tab. It is only asked while that browser is in front.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Keyboard") {
                Picker("Windows-style switcher", selection: $key) {
                    Text("Off").tag("off"); Text("⌥ Option + Tab").tag("optionTab")
                }
                .pickerStyle(.segmented)
                Text("Hold ⌥, tap Tab to move through every window (⇧ goes back), release to switch. A quick ⌥Tab jumps to the last window.")
                    .font(.caption).foregroundStyle(.secondary)
                if let other = otherSwitcher {
                    Label("\(other) is running and may have its own window switcher. Use one of them for keyboard switching so the shortcuts don't overlap.",
                          systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct GestureRow: View {
    let gesture: String
    let result: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(gesture).fontWeight(.semibold).frame(width: 150, alignment: .leading)
            Text(result).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct FeelPage: View {
    @AppStorage(Key.speed) var speed = 1.0
    @AppStorage(Key.acceleration) var acceleration = true
    @AppStorage(Key.step) var step = "smooth"
    @AppStorage(Key.fineControl) var fine = false
    @AppStorage(Key.shiftFine) var shiftFine = true
    @AppStorage(Key.haptics) var haptics = true
    @AppStorage(Key.hapticStrength) var strength = 2
    @AppStorage(Key.tickSound) var tickSound = false
    @AppStorage(Key.tickStyle) var tickStyle = "soft"
    @AppStorage(Key.tickVolume) var tickVolume = 35
    @AppStorage(Key.freezeCursor) var freeze = true
    @AppStorage(Key.showHUD) var hud = true
    @AppStorage(Key.hudPosition) var hudPosition = "bottom"
    @AppStorage(Key.hudStyle) var hudStyle = "glassCapsule"
    @AppStorage(Key.glassLevel) var glassLevel = "standard"
    @AppStorage(Key.popupPlace) var popupPlace = "topCenter"

    var body: some View {
        Form {
            Section { PageHeader(page: .feel, text: "How a slide responds under your finger.").listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0)) }
            Section("Movement") {
                VStack(alignment: .leading) {
                    HStack { Text("Speed"); Spacer(); Text("\(Int(speed * 100))%").monospacedDigit().foregroundStyle(.secondary) }
                    Slider(value: $speed, in: 0.5...2.0, step: 0.05) { EmptyView() } minimumValueLabel: { Image(systemName: "tortoise") } maximumValueLabel: { Image(systemName: "hare") }
                }
                Toggle("Acceleration: quick slides go further, slow ones stay precise", isOn: $acceleration)
                Picker("Step per tick", selection: $step) {
                    Text("Smooth").tag("smooth"); Text("1%").tag("1"); Text("5%").tag("5"); Text("10%").tag("10")
                }.pickerStyle(.segmented)
                Toggle("Fine control all the time", isOn: $fine)
                Toggle("Hold ⇧ Shift for fine control", isOn: $shiftFine)
            }
            Section("Touch") {
                Toggle("Haptic ticks on the trackpad", isOn: $haptics)
                if haptics {
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Tick strength"); Spacer()
                            Text("\(strength * 20)%").monospacedDigit().foregroundStyle(.secondary)
                            Button("Try") { HapticTester.play() }
                        }
                        Slider(value: Binding(get: { Double(strength) }, set: { strength = Int($0.rounded()) }),
                               in: 1...5, step: 1) { EmptyView() }
                            minimumValueLabel: { Image(systemName: "circle.dotted") }
                            maximumValueLabel: { Image(systemName: "circle.fill") }
                            .onChange(of: strength) { _ in HapticTester.play() }
                    }
                    Text("The trackpad's motor has a few built-in click strengths, so the dial moves in 20% steps. Every step is one of the clicks macOS itself uses, so none of them strain the motor or the glass. The end of a slide clicks one step firmer.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Keep the pointer and clicks still while a finger works an edge", isOn: $freeze)
            }
            Section("Sound") {
                Toggle("Click sounds with each tick", isOn: $tickSound)
                if tickSound {
                    SoundChooser()
                    LabeledSlider(title: "Click volume", value: $tickVolume, range: 5...100, step: 5)
                    Text("Picking one plays it. Each is a single short click, kept quiet and free of deep bass so it's gentle on the speakers, and mixed under the Mac's volume. They go with the haptic ticks: a light one when an edge takes over, one every 10%, a deeper one at either end.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("On-screen level") {
                Toggle("Show it", isOn: $hud)
                if hud {
                    Picker("Style", selection: $hudStyle) {
                        Text("Glass capsule").tag("glassCapsule"); Text("Solid capsule").tag("mac"); Text("Control Center").tag("glass"); Text("Colourful").tag("trackedge")
                    }.pickerStyle(.segmented)
                    .onChange(of: hudStyle) { _, _ in PopupPreview.show() }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Picker("Glass", selection: $glassLevel) {
                        Text("Clear").tag("clear"); Text("Standard").tag("standard"); Text("Frosted").tag("frosted"); Text("Solid").tag("solid")
                    }.pickerStyle(.segmented)
                    Text("How see-through the glass of the pop-ups and the switcher is.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if hud && hudStyle != "trackedge" {
                    Picker("Where", selection: $popupPlace) {
                        Text("Top middle").tag("topCenter"); Text("Top right").tag("topRight")
                    }.pickerStyle(.segmented)
                }
                if hud && hudStyle == "trackedge" {
                    Picker("Where", selection: $hudPosition) {
                        Text("Bottom").tag("bottom"); Text("Centre").tag("center"); Text("Top").tag("top")
                    }.pickerStyle(.segmented)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct ZonesPage: View {
    @AppStorage(Key.edgeWidth) var width = 0.08
    @AppStorage(Key.activation) var activation = 0.04
    @AppStorage(Key.minContact) var minContact = 0.10
    @AppStorage(Key.sideExtent) var extent = "full"

    var body: some View {
        Form {
            Section { PageHeader(page: .zones, text: "Where the edges are and how deliberate a slide must be. Touch the trackpad to see your finger below.").listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0)) }
            Section {
                LiveZonesView().frame(height: 250).listRowInsets(EdgeInsets())
            }
            Section {
                PercentSlider(title: "Edge width", caption: "How far in from each side counts as the edge", value: $width, range: 0.03...0.15)
                PercentSlider(title: "Slide before it starts", caption: "Distance along the edge before it engages", value: $activation, range: 0.01...0.10)
                VStack(alignment: .leading) {
                    HStack { Text("Hold before it starts"); Spacer(); Text("\(Int(minContact * 1000)) ms").monospacedDigit().foregroundStyle(.secondary) }
                    Slider(value: $minContact, in: 0.05...0.30, step: 0.01)
                    Text("Ignores quick brushes of the palm").font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Picker("Left and right edges reach", selection: $extent) {
                        Text("All the way up").tag("full"); Text("Halfway up").tag("lowerHalf"); Text("A quarter up").tag("lowerQuarter")
                    }
                    .pickerStyle(.segmented)
                    Text("How far up the trackpad the left and right edges work. Shorter keeps the top free for ordinary scrolling.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct ClashesPage: View {
    @AppStorage(Key.typingGuard) var typing = true
    @AppStorage(Key.typingGuardMs) var typingMs = 500
    @AppStorage(Key.pauseInFullScreen) var fullScreen = false
    @AppStorage(Key.activationKey) var activationKey = "none"
    @AppStorage(Key.ignoreEdgeTaps) var ignoreTaps = true
    @AppStorage(Key.toggleHotkey) var hotkey = true
    @ObservedObject var excl = ExclusionModel.shared

    var body: some View {
        Form {
            Section { PageHeader(page: .clashes, text: "Keep TrackEdge out of the way of your typing, your other apps and macOS's own gestures. Two-, three- and four-finger gestures are never touched.").listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0)) }
            Section("While typing") {
                Toggle("Ignore edges right after a key press", isOn: $typing)
                if typing { LabeledSlider(title: "For", value: $typingMs, range: 200...1500, unit: " ms", step: 50) }
            }
            Section("Only on purpose") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Gestures start only while I hold")
                    ChoiceGrid(options: [("none", "Nothing (always on)", "hand.raised.slash"), ("fn", "fn", "globe"),
                                         ("leftOption", "Left ⌥ Option", "option"), ("rightOption", "Right ⌥ Option", "option"),
                                         ("control", "⌃ Control", "control")],
                               selection: $activationKey, minWidth: 150)
                }
                if activationKey == "fn" {
                    Label("Dictation apps such as Wispr Flow often use fn, so holding it may start them too.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).font(.caption)
                }
                Toggle("Ignore tap-to-click on edges that have a double-tap", isOn: $ignoreTaps)
                Toggle("⌃⌥⌘T turns TrackEdge on and off", isOn: $hotkey)
            }
            Section("Pause in these apps") {
                Toggle("Pause when an app is full screen (games, video)", isOn: $fullScreen)
                ForEach(excl.ids, id: \.self) { id in
                    HStack {
                        Image(nsImage: excl.icon(id)).resizable().frame(width: 20, height: 20)
                        Text(excl.name(id))
                        Spacer()
                        Button { excl.remove(id) } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.red) }
                            .buttonStyle(.plain)
                    }
                }
                Menu("Add a running app…") {
                    ForEach(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0.bundleIdentifier != Bundle.main.bundleIdentifier }, id: \.processIdentifier) { app in
                        Button(app.localizedName ?? app.bundleIdentifier!) { excl.add(app.bundleIdentifier!) }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct AboutPage: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: Icons.drawAppIcon(size: 128)).resizable().frame(width: 128, height: 128)
            Text("TrackEdge").font(.largeTitle.weight(.bold))
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0")")
                .foregroundStyle(.secondary)
            Text("Four trackpad edges and four corners as controls.\nMade on this Mac. No network, no analytics, no account.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Open the Setup Guide") { (NSApp.delegate as? AppDelegate)?.openOnboarding() }
                .padding(.top, 8)
            Button("Uninstall TrackEdge…") { Install.uninstall() }
                .buttonStyle(.link).font(.callout).padding(.top, 4)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Small controls

struct LabeledSlider: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var unit = "%"
    var step = 1

    var body: some View {
        VStack(alignment: .leading) {
            HStack { Text(title); Spacer(); Text("\(value)\(unit)").monospacedDigit().foregroundStyle(.secondary) }
            Slider(value: Binding(get: { Double(value) }, set: { value = Int($0) }),
                   in: Double(range.lowerBound)...Double(range.upperBound), step: Double(step))
        }
    }
}

struct PercentSlider: View {
    let title: String
    let caption: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        VStack(alignment: .leading) {
            HStack { Text(title); Spacer(); Text("\(Int((value * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary) }
            Slider(value: $value, in: range, step: 0.005)
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// The live trackpad picture: zones, and fingers while this view is on screen.
struct LiveZonesView: NSViewRepresentable {
    func makeNSView(context: Context) -> LiveZoneHost { LiveZoneHost() }
    func updateNSView(_ v: LiveZoneHost, context: Context) { v.configure() }
    static func dismantleNSView(_ v: LiveZoneHost, coordinator: ()) { LiveZones.unregister(v) }
}

/// Plays what a slide feels like: a light engage, three detents, a firm end.
enum HapticTester {
    static func play() {
        guard let c = (NSApp.delegate as? AppDelegate)?.edgeController else { return }
        let seq: [(Double, EdgeController.HapticKind)] = [(0, .engage), (0.25, .detent), (0.4, .detent), (0.55, .detent), (0.8, .wall)]
        for (t, k) in seq { DispatchQueue.main.asyncAfter(deadline: .now() + t) { c.haptic(k) } }
    }
}

/// Every click sound as a tile; picking one plays it with the haptic.
struct SoundChooser: View {
    @AppStorage(Key.tickStyle) var tickStyle = "soft"
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recorded").font(.caption).foregroundStyle(.secondary)
            ChoiceGrid(options: TickStyle.allCases.filter { $0.file != nil }.map { ($0.rawValue, $0.label, $0.symbol) },
                       selection: $tickStyle, minWidth: 130)
            Text("Made by TrackEdge").font(.caption).foregroundStyle(.secondary)
            ChoiceGrid(options: TickStyle.allCases.filter { $0.file == nil }.map { ($0.rawValue, $0.label, $0.symbol) },
                       selection: $tickStyle, minWidth: 130)
            Button("Play it again") { HapticTester.play() }.controlSize(.small)
        }
        .onChange(of: tickStyle) { _, _ in HapticTester.play() }
    }
}

/// Always-visible choices as tappable tiles (no pop-up menu to miss).
struct ChoiceGrid: View {
    let options: [(id: String, label: String, symbol: String)]
    @Binding var selection: String
    var minWidth: CGFloat = 120

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minWidth), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(options, id: \.id) { o in
                let on = o.id == selection
                Button { selection = o.id } label: {
                    HStack(spacing: 8) {
                        Image(systemName: o.symbol).frame(width: 18)
                        Text(o.label).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(on ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(on ? Color.accentColor : Color.clear, lineWidth: 1.5))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .animation(.snappy(duration: 0.15), value: selection)
    }
}

/// The corner jobs set on the Corners page, shown with the edges.
struct CornerSummary: View {
    @AppStorage(Key.corner(.topLeft)) var tl = CornerAction.none.rawValue
    @AppStorage(Key.corner(.topRight)) var tr = CornerAction.none.rawValue
    @AppStorage(Key.corner(.bottomLeft)) var bl = CornerAction.none.rawValue
    @AppStorage(Key.corner(.bottomRight)) var br = CornerAction.none.rawValue

    var body: some View {
        Section("Corners (double-tap)") {
            ForEach([("Top left", tl), ("Top right", tr), ("Bottom left", bl), ("Bottom right", br)], id: \.0) { pair in
                let name = pair.0
                let a = CornerAction(rawValue: pair.1) ?? .none
                HStack {
                    Text(name)
                    Spacer()
                    Label(a == .none ? "Nothing" : a.label, systemImage: a.symbol).foregroundStyle(a == .none ? .secondary : .primary)
                }
            }
            Button("Change corner jobs…") { SettingsNav.shared.page = .corners }
        }
    }
}

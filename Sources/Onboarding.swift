// First-run setup guide: what TrackEdge does, moving it to Applications,
// the two permissions with their live state, start-at-login, and a live
// try-it page. Reopened any time from the menu or the About page.

import AppKit
import ServiceManagement
import SwiftUI

final class OnboardingModel: ObservableObject {
    static let shared = OnboardingModel()

    enum Step: Int, CaseIterable { case welcome, location, permissions, login, tryIt }

    @Published var step: Step = .welcome { didSet { if Self.persistStep { Prefs.d.set(step.rawValue, forKey: Key.setupStep) } } }
    /// Off while pictures are rendered, so they don't touch the real setup state.
    static var persistStep = true
    /// Which way the last page turn went, so going back slides the other way.
    @Published var forward = true
    @Published var axTrusted = AXIsProcessTrusted()
    @Published var screenRecording = CGPreflightScreenCaptureAccess()
    /// Automation state per app bundle: allowed, notAsked, denied, notRunning.
    @Published var automation: [String: AutomationState] = [:]
    enum AutomationState { case allowed, notAsked, denied, notRunning }
    private let automationQueue = DispatchQueue(label: "TrackEdge automation check")
    @Published var browsersAsked: [String] = []
    @Published var moveError: String?
    @Published var lastGesture = ""
    private var timer: Timer?

    var steps: [Step] { Step.allCases.filter { $0 != .location || !Self.inApplications } }

    static var inApplications: Bool {
        let path = Bundle.main.bundleURL.deletingLastPathComponent().path
        return path == "/Applications" || path == NSHomeDirectory() + "/Applications"
    }

    func startWatching() {
        timer?.invalidate()
        refreshAutomation()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let now = AXIsProcessTrusted()
            if now != self.axTrusted { self.axTrusted = now }
            let rec = CGPreflightScreenCaptureAccess()
            if rec != self.screenRecording { self.screenRecording = rec }
            self.refreshAutomation()
        }
    }

    func stopWatching() { timer?.invalidate(); timer = nil }

    /// Apps TrackEdge may talk to: installed browsers and media players.
    var automationTargets: [(id: String, name: String)] {
        let players = ["com.spotify.client", "com.apple.Music", "com.apple.TV", "com.apple.QuickTimePlayerX"]
        return (Array(BrowserTabs.chromium) + [BrowserTabs.safari] + players).compactMap { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            return (id, FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
        }
    }

    /// Reads (never asks) whether macOS lets TrackEdge talk to each app.
    func refreshAutomation() {
        let targets = automationTargets.map(\.id)
        automationQueue.async {
            var result: [String: AutomationState] = [:]
            for id in targets { result[id] = Self.automationState(id, ask: false) }
            DispatchQueue.main.async { if result != self.automation { self.automation = result } }
        }
    }

    static func automationState(_ bundle: String, ask: Bool) -> AutomationState {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first != nil else { return .notRunning }
        var addr = AEAddressDesc()
        let data = Array(bundle.utf8)
        AECreateDesc(typeApplicationBundleID, data, data.count, &addr)
        defer { AEDisposeDesc(&addr) }
        switch AEDeterminePermissionToAutomateTarget(&addr, typeWildCard, typeWildCard, ask) {
        case noErr: return .allowed
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(procNotFound): return .notRunning
        default: return .notAsked
        }
    }

    /// Shows macOS's own "TrackEdge wants to control …" dialog for one app.
    func askAutomation(_ bundle: String) {
        if NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first == nil,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            // Open it quietly first; macOS can only ask about a running app.
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = false
            NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, _ in
                DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { self.askAutomation(bundle) }
            }
            return
        }
        automationQueue.async {
            _ = Self.automationState(bundle, ask: true)
            self.refreshAutomation()
        }
    }

    func askScreenRecording() {
        if !CGRequestScreenCaptureAccess() { Self.openPane("Privacy_ScreenCapture") }
    }

    static func openPane(_ anchor: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!)
    }

    func next() {
        let s = steps
        if let i = s.firstIndex(of: step), i + 1 < s.count { forward = true; withAnimation(.snappy) { step = s[i + 1] } }
    }

    func back() {
        let s = steps
        if let i = s.firstIndex(of: step), i > 0 { forward = false; withAnimation(.snappy) { step = s[i - 1] } }
    }

    /// Shows macOS's own Accessibility dialog and the list it points to.
    func askAccessibility() {
        Prefs.d.set(true, forKey: Key.axPrompted)
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        AXIsProcessTrustedWithOptions(opts)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// Browsers installed on this Mac that can report their tabs.
    var installedBrowsers: [(id: String, name: String)] {
        (Array(BrowserTabs.chromium) + [BrowserTabs.safari]).compactMap { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            return (id, FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
        }.sorted { $0.name < $1.name }
    }

    /// Asks a browser one harmless question so macOS shows its Automation
    /// dialog now rather than at the first flick. Only running browsers are asked.
    func askBrowser(_ id: String) {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: id).first != nil else {
            moveError = "Open that browser first, then press Allow again."
            return
        }
        moveError = nil
        DispatchQueue.global().async {
            var err: NSDictionary?
            NSAppleScript(source: "tell application id \"\(id)\" to count windows")?.executeAndReturnError(&err)
            DispatchQueue.main.async { self.browsersAsked.append(id) }
        }
    }

    /// Copies the app to /Applications (or ~/Applications when that is not
    /// writable), starts the copy and quits this one.
    func moveToApplications() {
        let fm = FileManager.default
        let source = Bundle.main.bundleURL
        for folder in ["/Applications", NSHomeDirectory() + "/Applications"] {
            let dest = URL(fileURLWithPath: folder).appendingPathComponent(source.lastPathComponent)
            do {
                try? fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
                if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
                try fm.copyItem(at: source, to: dest)
                Prefs.d.set(false, forKey: Key.didFirstRun)   // the copy opens the guide again
                let config = NSWorkspace.OpenConfiguration()
                config.createsNewApplicationInstance = true
                NSWorkspace.shared.openApplication(at: dest, configuration: config) { _, _ in
                    DispatchQueue.main.async { NSApp.terminate(nil) }
                }
                return
            } catch {
                moveError = error.localizedDescription
            }
        }
    }
}

// MARK: - Window

struct OnboardingView: View {
    @ObservedObject var model = OnboardingModel.shared
    var close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
            Group {
                switch model.step {
                case .welcome: WelcomeStep()
                case .location: LocationStep()
                case .permissions: PermissionsStep()
                case .login: LoginStep()
                case .tryIt: TryStep()
                }
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .padding(.horizontal, 44)
            .padding(.top, 36)
            .padding(.bottom, 16)
            .transition(.asymmetric(insertion: .move(edge: model.forward ? .trailing : .leading).combined(with: .opacity),
                                    removal: .move(edge: model.forward ? .leading : .trailing).combined(with: .opacity)))
            .id(model.step)
            }
            .scrollBounceBehavior(.basedOnSize)

            Divider()
            HStack {
                HStack(spacing: 7) {
                    ForEach(model.steps, id: \.self) { s in
                        Capsule()
                            .fill(s == model.step ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: s == model.step ? 18 : 7, height: 7)
                    }
                }
                Spacer()
                if model.step != model.steps.first {
                    Button("Back") { model.back() }.controlSize(.large)
                }
                if model.step == model.steps.last {
                    Button("Done") { Prefs.d.set(true, forKey: Key.setupDone); close() }.keyboardShortcut(.defaultAction).controlSize(.large)
                } else {
                    Button(model.step == .welcome ? "Set up" : "Continue") { model.next() }
                        .keyboardShortcut(.defaultAction).controlSize(.large)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .frame(width: 620, height: 600)
        .clipped()
        .onAppear { model.startWatching() }
        .onDisappear { model.stopWatching() }
    }
}

private struct StepTitle: View {
    let symbol: String
    let colors: (Color, Color)
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 12) {
            Tile(symbol: symbol, colors: colors, size: 56)
            Text(title).font(.system(size: 26, weight: .bold))
            Text(text).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 440)
    }
}

private struct WelcomeStep: View {
    var body: some View {
        VStack(spacing: 20) {
            Image(nsImage: Icons.drawAppIcon(size: 256)).resizable().frame(width: 112, height: 112)
                .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
            VStack(spacing: 6) {
                Text("Welcome to TrackEdge").font(.system(size: 28, weight: .bold))
                Text("The edges of your trackpad become controls. Slide one finger along an edge, the way you'd turn a dial.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 420)
            }
            VStack(alignment: .leading, spacing: 14) {
                Feature(action: .volume, text: "Right edge: volume. Double-tap to mute.")
                Feature(action: .brightness, text: "Left edge: brightness of the screen you're on.")
                Feature(action: .backlight, text: "Top edge: keyboard light, or scrub a playing video.")
                Feature(action: .windows, text: "Bottom edge: swipe to your last app or tab, slide for all of them.")
            }
            .padding(.top, 6)
            Spacer(minLength: 0)
        }
    }

    struct Feature: View {
        let action: EdgeAction
        let text: String
        var body: some View {
            let t = Theme.colors(action)
            HStack(spacing: 12) {
                Tile(symbol: action.symbol, colors: (Color(nsColor: t.0), Color(nsColor: t.1)), size: 30)
                Text(text).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct LocationStep: View {
    @ObservedObject var model = OnboardingModel.shared
    var body: some View {
        VStack(spacing: 24) {
            StepTitle(symbol: "folder.fill", colors: (.blue, Color(red: 0.1, green: 0.3, blue: 0.8)),
                      title: "Move to Applications",
                      text: "TrackEdge is running from \(Bundle.main.bundleURL.deletingLastPathComponent().path). Apps outside the Applications folder can lose their permissions and won't start at login reliably.")
            Button("Move to Applications and reopen") { model.moveToApplications() }
                .controlSize(.large).buttonStyle(.borderedProminent)
            if let e = model.moveError { Text(e).font(.caption).foregroundStyle(.red) }
            Spacer(minLength: 0)
        }
    }
}

/// Every permission TrackEdge can use, with its live state and a button
/// that asks for it or opens the exact page in System Settings.
struct PermissionRows: View {
    @ObservedObject var model = OnboardingModel.shared

    var body: some View {
        PermissionRow(state: model.axTrusted ? .on : .off, symbol: "accessibility", title: "Accessibility",
                      detail: "Needed. Switching windows, the typing guard, keeping the pointer still.",
                      button: "Allow…", action: model.askAccessibility,
                      open: { OnboardingModel.openPane("Privacy_Accessibility") })
        if !model.axTrusted { AddToListHelp(list: "Accessibility") }
        PermissionRow(state: model.screenRecording ? .on : .off, symbol: "rectangle.dashed.badge.record",
                      title: "Screen Recording (optional)",
                      detail: "Live pictures of your windows in the switcher. They stay in memory and are never saved.",
                      button: "Allow…", action: model.askScreenRecording,
                      open: { OnboardingModel.openPane("Privacy_ScreenCapture") })
        if !model.screenRecording { AddToListHelp(list: "Screen & System Audio Recording") }
        let targets = model.automationTargets
        if !targets.isEmpty {
            PermissionRow(state: targets.allSatisfy { model.automation[$0.id] == .allowed } ? .on : .partial,
                          symbol: "applescript", title: "Browsers and players (optional)",
                          detail: "Tabs in the switcher, back to your last tab, and exact seeking in Spotify, Music, TV and QuickTime.",
                          button: nil, action: {}, open: { OnboardingModel.openPane("Privacy_Automation") })
            FlowChips(targets: targets)
        }
    }
}

/// What to do when TrackEdge is missing from a list in System Settings:
/// macOS only adds it by itself the first time it asks.
private struct AddToListHelp: View {
    let list: String
    var body: some View {
        HStack(spacing: 6) {
            Text("Not in the list? Click **+** under it, pick **TrackEdge**, turn it on.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
                .buttonStyle(.link).font(.caption)
                .help("Drag TrackEdge from Finder into the \(list) list, or use + to pick it.")
        }
        .padding(.leading, 40)
    }
}

private struct FlowChips: View {
    @ObservedObject var model = OnboardingModel.shared
    let targets: [(id: String, name: String)]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(targets, id: \.id) { t in
                let st = model.automation[t.id] ?? .notRunning
                Button {
                    if st == .denied { OnboardingModel.openPane("Privacy_Automation") } else { model.askAutomation(t.id) }
                } label: {
                    Label(t.name, systemImage: st == .allowed ? "checkmark.circle.fill" : st == .denied ? "exclamationmark.circle" : "plus.circle")
                        .lineLimit(1).fixedSize()
                }
                .controlSize(.small)
                .disabled(st == .allowed)
                .help(st == .denied ? "Turned off in System Settings › Automation. Click to open it." : "Ask macOS to let TrackEdge talk to \(t.name).")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 40)
    }
}

struct PermissionRow: View {
    enum State { case on, off, partial }
    let state: State
    let symbol: String
    let title: String
    let detail: String
    let button: String?
    let action: () -> Void
    let open: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: state == .on ? "checkmark.circle.fill" : symbol)
                .font(.system(size: 17)).foregroundStyle(state == .on ? Color.green : Color.secondary).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if state == .on {
                Text("Allowed").font(.callout).foregroundStyle(.secondary)
            } else {
                if let button { Button(button, action: action) }
                Button { open() } label: { Image(systemName: "arrow.up.forward.app") }
                    .buttonStyle(.borderless).help("Open this page in System Settings")
            }
        }
        .animation(.snappy, value: state == .on)
    }
}

private struct PermissionsStep: View {
    @ObservedObject var model = OnboardingModel.shared
    var body: some View {
        VStack(spacing: 20) {
            StepTitle(symbol: "lock.shield.fill", colors: (.green, Color(red: 0.1, green: 0.5, blue: 0.3)),
                      title: "Permissions",
                      text: "Volume, brightness and keyboard light need none. Each button asks macOS, or opens the exact page in System Settings. TrackEdge never goes online.")
            VStack(alignment: .leading, spacing: 14) { PermissionRows() }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.05)))
            Text("If macOS asks to Quit & Reopen, say yes: this guide picks up where you left off.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 460)
            if let e = model.moveError { Text(e).font(.caption).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }
    }
}

private struct PermissionCard: View {
    let ok: Bool
    let symbol: String
    let title: String
    let detail: String
    let button: String?
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: ok ? "checkmark.circle.fill" : symbol)
                .font(.system(size: 22)).foregroundStyle(ok ? .green : .accentColor).frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let button { Button(button, action: action).controlSize(.large) }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.05)))
        .animation(.snappy, value: ok)
    }
}

private struct LoginStep: View {
    @ObservedObject var login = LoginModel.shared
    @AppStorage(Key.haptics) var haptics = true
    @AppStorage(Key.hudStyle) var hudStyle = "glassCapsule"
    @AppStorage(Key.tickSound) var tickSound = false

    var body: some View {
        VStack(spacing: 24) {
            StepTitle(symbol: "menubar.rectangle", colors: (Color(red: 0.42, green: 0.32, blue: 0.95), Color(red: 0.2, green: 0.18, blue: 0.55)),
                      title: "Lives in the menu bar",
                      text: "No Dock icon. Click the trackpad icon in the menu bar to pause everything, turn single edges off, or open Settings. ⌃⌥⌘T pauses from anywhere.")
            VStack(spacing: 0) {
                HStack { Text("Open TrackEdge when I log in"); Spacer(); Toggle("", isOn: Binding(get: { login.enabled }, set: { login.set($0) })).labelsHidden() }
                    .padding(14)
                Divider()
                HStack { Text("Tick on the trackpad as levels change"); Spacer(); Toggle("", isOn: $haptics).labelsHidden() }.padding(14)
                Divider()
                HStack { Text("Play a click sound with each tick"); Spacer(); Toggle("", isOn: $tickSound).labelsHidden() }.padding(14)
                if tickSound {
                    VStack(alignment: .leading, spacing: 6) {
                        SoundChooser()
                        Text("Settings › Feel has the click volume and more.").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14).padding(.bottom, 14)
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("On-screen level")
                        Spacer()
                        Button("Show it") { PopupPreview.show() }.controlSize(.small)
                    }
                    Picker("", selection: $hudStyle) {
                        Text("Glass").tag("glassCapsule"); Text("Solid").tag("mac"); Text("Panel").tag("glass"); Text("Colourful").tag("trackedge")
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    Text("Each choice shows itself at the top of your screen.").font(.caption).foregroundStyle(.secondary)
                }
                .padding(14)
                .onChange(of: hudStyle) { _, _ in PopupPreview.show() }
            }
            .toggleStyle(.switch)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.05)))
            if let e = login.error { Text(e).font(.caption).foregroundStyle(.red) }
            Text("You can change all of this later in Settings.").font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
    }
}

private struct TryStep: View {
    var body: some View {
        VStack(spacing: 22) {
            StepTitle(symbol: "hand.point.up.left.fill", colors: (.pink, .purple),
                      title: "Try it",
                      text: "Put one finger on the right edge of the trackpad and slide up. Then flick right along the bottom edge to jump to your last window, and flick again to come back.")
            LiveZonesView().frame(width: 420, height: 230)
            Text("Your finger shows here while this window is open. The Edge Zones page in Settings has the same view.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Spacer(minLength: 0)
        }
    }
}

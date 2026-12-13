// First-run setup guide: what TrackEdge does, moving it to Applications,
// the two permissions with their live state, start-at-login, and a live
// try-it page. Reopened any time from the menu or the About page.

import AppKit
import ServiceManagement
import SwiftUI

final class OnboardingModel: ObservableObject {
    static let shared = OnboardingModel()

    enum Step: Int, CaseIterable { case welcome, location, permissions, login, tryIt }

    @Published var step: Step = .welcome
    @Published var axTrusted = AXIsProcessTrusted()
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
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            let now = AXIsProcessTrusted()
            if now != self?.axTrusted { self?.axTrusted = now }
        }
    }

    func stopWatching() { timer?.invalidate(); timer = nil }

    func next() {
        let s = steps
        if let i = s.firstIndex(of: step), i + 1 < s.count { withAnimation(.snappy) { step = s[i + 1] } }
    }

    func back() {
        let s = steps
        if let i = s.firstIndex(of: step), i > 0 { withAnimation(.snappy) { step = s[i - 1] } }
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
            Group {
                switch model.step {
                case .welcome: WelcomeStep()
                case .location: LocationStep()
                case .permissions: PermissionsStep()
                case .login: LoginStep()
                case .tryIt: TryStep()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 44)
            .padding(.top, 36)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                    removal: .move(edge: .leading).combined(with: .opacity)))
            .id(model.step)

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
                    Button("Done") { close() }.keyboardShortcut(.defaultAction).controlSize(.large)
                } else {
                    Button(model.step == .welcome ? "Set up" : "Continue") { model.next() }
                        .keyboardShortcut(.defaultAction).controlSize(.large)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .frame(width: 600, height: 560)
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
                Text("The edges of your trackpad become controls.\nSlide one finger along an edge, the way you'd turn a dial.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 14) {
                Feature(action: .volume, text: "Right edge: volume. Double-tap to mute.")
                Feature(action: .brightness, text: "Left edge: brightness of the screen you're on.")
                Feature(action: .backlight, text: "Top edge: keyboard light.")
                Feature(action: .windows, text: "Bottom edge: flick back to your last window or tab.")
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
                Text(text)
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

private struct PermissionsStep: View {
    @ObservedObject var model = OnboardingModel.shared
    var body: some View {
        VStack(spacing: 22) {
            StepTitle(symbol: "lock.shield.fill", colors: (.green, Color(red: 0.1, green: 0.5, blue: 0.3)),
                      title: "Two permissions",
                      text: "Volume, brightness and keyboard light work without any. These two switch on the rest. TrackEdge never goes online.")
            PermissionCard(ok: model.axTrusted, symbol: "accessibility",
                           title: "Accessibility",
                           detail: model.axTrusted
                               ? "Allowed. Window switching, the typing guard and shortcuts are on."
                               : "For switching to a window, ⌥Tab, the typing guard and stopping edge taps from clicking. Switch TrackEdge on in the list that opens.",
                           button: model.axTrusted ? nil : "Allow…") { model.askAccessibility() }
            if !model.axTrusted {
                Text("Already on in that list but still not allowed? An older copy holds it. Select TrackEdge, remove it with −, then add it again with +.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 460)
            }
            PermissionCard(ok: !model.browsersAsked.isEmpty, symbol: "safari.fill",
                           title: "Browser tabs (optional)",
                           detail: "Lets a flick go back to your last tab. macOS asks once per browser; open the browser, then allow it here.",
                           button: nil) {}
            if !model.installedBrowsers.isEmpty {
                HStack(spacing: 8) {
                    ForEach(model.installedBrowsers, id: \.id) { b in
                        Button {
                            model.askBrowser(b.id)
                        } label: {
                            Label(b.name, systemImage: model.browsersAsked.contains(b.id) ? "checkmark.circle.fill" : "plus.circle")
                        }
                        .disabled(model.browsersAsked.contains(b.id))
                    }
                }
            }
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
    @AppStorage(Key.hudStyle) var hudStyle = "mac"
    @AppStorage(Key.tickSound) var tickSound = false

    var body: some View {
        VStack(spacing: 24) {
            StepTitle(symbol: "menubar.rectangle", colors: (Color(red: 0.42, green: 0.32, blue: 0.95), Color(red: 0.2, green: 0.18, blue: 0.55)),
                      title: "Lives in the menu bar",
                      text: "No Dock icon. Click the trackpad icon in the menu bar to pause everything, turn single edges off, or open Settings. ⌃⌥⌘T pauses from anywhere.")
            VStack(spacing: 0) {
                Toggle("Open TrackEdge when I log in", isOn: Binding(get: { login.enabled }, set: { login.set($0) }))
                    .padding(14)
                Divider()
                Toggle("Tick on the trackpad as levels change", isOn: $haptics).padding(14)
                Divider()
                Toggle("Play a soft click with each tick", isOn: $tickSound).padding(14)
                Divider()
                Picker("On-screen level", selection: $hudStyle) {
                    Text("Like macOS").tag("mac"); Text("TrackEdge colours").tag("trackedge")
                }
                .pickerStyle(.segmented)
                .padding(14)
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

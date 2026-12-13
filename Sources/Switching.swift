// Back-and-forth switching: windows (any app, front-to-back order), browser
// tabs (most recent first), and apps. Plus the event tap that powers the
// switcher's scrolling, the optional ⌥Tab window switcher, the typing
// guard, the ⌃⌥⌘T on/off shortcut and the edge-tap click filter.

import AppKit
import ApplicationServices

// MARK: - Items

struct SwitchItem {
    let icon: NSImage
    let title: String
    let subtitle: String
    let activate: () -> Void
    /// Items of one window or app share a group; the strip labels each group once.
    var group: String = ""
    var groupLabel: String = ""
    /// A browser tab: drawn as a site tile instead of the app icon.
    var site: String? = nil
    /// How many tabs or windows open from this app card after a rest.
    var expandable = 0
    /// The window shown in the preview above the strip.
    var windowID: CGWindowID? = nil
}

// MARK: - Windows

enum Windows {
    private typealias GetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private static let getWindow: GetWindowFn? = {
        let h = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_NOW)
        guard let h, let s = dlsym(h, "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(s, to: GetWindowFn.self)
    }()

    struct Info {
        let id: CGWindowID
        let pid: pid_t
        let app: NSRunningApplication
        var title: String
        var minimized: Bool
    }

    private typealias ConnFn = @convention(c) () -> Int32
    private typealias SpacesFn = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private static let sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
    private static let connection: Int32? = {
        guard let sky, let f = dlsym(sky, "SLSMainConnectionID") else { return nil }
        return unsafeBitCast(f, to: ConnFn.self)()
    }()
    private static let spacesForWindows: SpacesFn? = {
        guard let sky, let f = dlsym(sky, "SLSCopySpacesForWindows") else { return nil }
        return unsafeBitCast(f, to: SpacesFn.self)
    }()

    /// True when the window belongs to some desktop Space (on screen or not):
    /// that tells real windows apart from an app's hidden helper windows.
    private static func isOnASpace(_ id: CGWindowID) -> Bool {
        guard let cid = connection, let f = spacesForWindows else { return false }
        let spaces = f(cid, 7, [NSNumber(value: id)] as CFArray)?.takeRetainedValue() as? [NSNumber] ?? []
        return !spaces.isEmpty
    }

    /// Normal windows of regular apps on every Space, frontmost first;
    /// minimized windows last.
    static func ordered(includeMinimized: Bool = false) -> [Info] {
        let me = NSRunningApplication.current.processIdentifier
        let allSpaces = connection != nil && spacesForWindows != nil
        guard let list = CGWindowListCopyWindowInfo(allSpaces ? [.optionAll, .excludeDesktopElements]
                                                              : [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return [] }
        var apps: [pid_t: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            apps[app.processIdentifier] = app
        }
        var out: [Info] = []
        var seen = Set<CGWindowID>()
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                  let app = apps[pid],
                  let id = w[kCGWindowNumber as String] as? CGWindowID,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  (b["Width"] ?? 0) >= 120, (b["Height"] ?? 0) >= 80 else { continue }
            let onScreen = (w[kCGWindowIsOnscreen as String] as? Bool) ?? false
            if allSpaces && !onScreen && !isOnASpace(id) { continue }
            seen.insert(id)
            out.append(Info(id: id, pid: pid, app: app, title: "", minimized: false))
        }
        // Titles come from Accessibility (window names in the list need Screen Recording).
        var axCache: [pid_t: [(CGWindowID, AXUIElement)]] = [:]
        for i in out.indices {
            let pid = out[i].pid
            if axCache[pid] == nil { axCache[pid] = axWindows(pid) }
            if let el = axCache[pid]?.first(where: { $0.0 == out[i].id })?.1 {
                out[i].title = string(el, kAXTitleAttribute) ?? ""
            }
        }
        if includeMinimized {
            for (pid, app) in apps {
                let wins = axCache[pid] ?? axWindows(pid)
                for (id, el) in wins where !seen.contains(id) && bool(el, kAXMinimizedAttribute) {
                    out.append(Info(id: id, pid: pid, app: app, title: string(el, kAXTitleAttribute) ?? "", minimized: true))
                }
            }
        }
        return out
    }

    private static func axWindows(_ pid: pid_t) -> [(CGWindowID, AXUIElement)] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let wins = value as? [AXUIElement] else { return [] }
        return wins.compactMap { el in
            var id: CGWindowID = 0
            guard let getWindow, getWindow(el, &id) == .success, id != 0 else { return nil }
            return (id, el)
        }
    }

    private static func string(_ el: AXUIElement, _ attr: String) -> String? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success ? v as? String : nil
    }

    private static func bool(_ el: AXUIElement, _ attr: String) -> Bool {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success && (v as? Bool ?? false)
    }

    /// Brings one specific window to the front, even a second window of the same app.
    static func focus(_ w: Info) {
        let el = axWindows(w.pid).first { $0.0 == w.id }?.1
        if let el {
            if w.minimized { AXUIElementSetAttributeValue(el, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
            AXUIElementSetAttributeValue(el, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(el, kAXRaiseAction as CFString)
        }
        RecentApps.activate(w.app)
        // The app may bring its own key window forward as it activates; raise ours again.
        if let el {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                AXUIElementPerformAction(el, kAXRaiseAction as CFString)
            }
        }
    }

    static func item(_ w: Info) -> SwitchItem {
        let name = w.app.localizedName ?? "App"
        return SwitchItem(icon: w.app.icon ?? NSImage(), title: w.title.isEmpty ? name : w.title,
                          subtitle: w.minimized ? "\(name) · minimized" : name, activate: { focus(w) },
                          group: "w\(w.id)", groupLabel: name, windowID: w.id)
    }
}

// MARK: - Browser tabs

/// Remembers the last two tabs in Brave, Chrome, Edge and Safari by asking
/// the browser (AppleScript) twice a second while it is in front.
final class BrowserTabs {
    static let chromium: Set<String> = ["com.brave.Browser", "com.google.Chrome", "com.microsoft.edgemac",
                                        "com.vivaldi.Vivaldi", "com.operasoftware.Opera"]
    static let safari = "com.apple.Safari"

    struct TabRef: Equatable { let window: String; let tab: String }

    private var history: [String: (current: TabRef?, previous: TabRef?)] = [:]
    private var timer: Timer?
    private var urls: [String: String] = [:]

    /// Address of the tab in front of this browser, as of the last poll.
    func frontURL(_ bundle: String) -> String? { urls[bundle] }
    var isOn = false { didSet { isOn ? start() : stop() } }

    static func supports(_ bundle: String?) -> Bool {
        guard let bundle else { return false }
        return chromium.contains(bundle) || bundle == safari
    }

    private func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in self?.poll() }
    }

    private func stop() { timer?.invalidate(); timer = nil }

    private func querySource(_ bundle: String) -> String {
        if bundle == Self.safari {
            return """
            tell application id "\(bundle)"
              if (count of windows) is 0 then return ""
              set w to front window
              return ((id of w) as text) & "|" & ((index of current tab of w) as text) & "|" & (URL of current tab of w)
            end tell
            """
        }
        return """
        tell application id "\(bundle)"
          if (count of windows) is 0 then return ""
          set w to front window
          return ((id of w) as text) & "|" & ((id of active tab of w) as text) & "|" & (URL of active tab of w)
        end tell
        """
    }

    private let pollQueue = DispatchQueue(label: "trackedge.tabpoll", qos: .utility)
    private var polling = false

    /// Asks the browser in front which tab it shows. Runs off the main
    /// thread: a busy browser can take seconds to answer.
    private func poll() {
        guard !polling, let bundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, Self.supports(bundle) else { return }
        polling = true
        let src = querySource(bundle)
        pollQueue.async { [weak self] in
            let out = Self.runOsascript(src, timeout: 1.5)
            DispatchQueue.main.async {
                guard let self else { return }
                self.polling = false
                if let out, !out.isEmpty { self.record(out, bundle: bundle) }
            }
        }
    }

    private func record(_ out: String, bundle: String) {
        let parts = out.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2 else { return }
        if parts.count == 3 { urls[bundle] = parts[2] }
        let ref = TabRef(window: parts[0], tab: parts[1])
        var h = history[bundle] ?? (nil, nil)
        if h.current != ref {
            h.previous = h.current
            h.current = ref
            history[bundle] = h
        }
    }

    // MARK: All tabs (for the switcher strip)

    struct BrowserWindow {
        let bundle: String
        let windowID: String
        let activeIndex: Int
        var tabs: [(title: String, url: String)]
    }

    private let cacheLock = NSLock()
    private var cache: [BrowserWindow] = []
    private var cacheTime: TimeInterval = 0

    /// Latest tab lists of running browsers (may be a moment old).
    var cachedWindows: [BrowserWindow] { cacheLock.withLock { cache } }

    /// Refreshes every running browser's tab list in the background. Never
    /// launches a browser: only running ones are asked.
    func refreshAll(done: (() -> Void)? = nil) {
        let running = NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier }.filter(Self.supports)
        // Asked through osascript in the background: a browser can take a
        // while to answer, and the app must never wait on it.
        DispatchQueue.global(qos: .userInitiated).async {
            var all: [BrowserWindow] = []
            let group = DispatchGroup()
            let lock = NSLock()
            for bundle in Set(running) {
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    let w = Self.list(bundle)
                    lock.withLock { all += w }
                    group.leave()
                }
            }
            _ = group.wait(timeout: .now() + 2.5)
            let snapshot = lock.withLock { all }
            self.cacheLock.withLock { self.cache = snapshot; self.cacheTime = ProcessInfo.processInfo.systemUptime }
            if let done { DispatchQueue.main.async(execute: done) }
        }
    }

    private static func list(_ bundle: String) -> [BrowserWindow] {
        let us = "(ASCII character 31)", rs = "(ASCII character 30)"
        let source: String
        if bundle == safari {
            source = """
            tell application id "\(bundle)"
              set out to ""
              repeat with w in windows
                try
                  set out to out & "W" & (id of w) & \(us) & (index of current tab of w) & \(rs)
                  repeat with t in tabs of w
                    set out to out & "T" & (name of t) & \(us) & (URL of t) & \(rs)
                  end repeat
                end try
              end repeat
              return out
            end tell
            """
        } else {
            source = """
            tell application id "\(bundle)"
              set out to ""
              repeat with w in windows
                try
                  set out to out & "W" & (id of w) & \(us) & (active tab index of w) & \(rs)
                  repeat with t in tabs of w
                    set out to out & "T" & (title of t) & \(us) & (URL of t) & \(rs)
                  end repeat
                end try
              end repeat
              return out
            end tell
            """
        }
        guard let out = runOsascript(source) else { return [] }
        var result: [BrowserWindow] = []
        for rec in out.split(separator: "\u{1E}") {
            let f = rec.dropFirst().split(separator: "\u{1F}", omittingEmptySubsequences: false).map(String.init)
            if rec.first == "W", f.count == 2 {
                result.append(BrowserWindow(bundle: bundle, windowID: f[0], activeIndex: Int(f[1]) ?? 1, tabs: []))
            } else if rec.first == "T", f.count == 2, !result.isEmpty {
                result[result.count - 1].tabs.append((f[0], f[1]))
            }
        }
        return result
    }

    /// Brings one tab of one browser window to the front.
    static func show(bundle: String, windowID: String, index: Int) {
        let source: String
        if bundle == safari {
            source = """
            tell application id "\(bundle)"
              set w to window id \(windowID)
              set current tab of w to tab \(index) of w
              set index of w to 1
            end tell
            """
        } else {
            source = """
            tell application id "\(bundle)"
              set w to window id \(windowID)
              set active tab index of w to \(index)
              set index of w to 1
            end tell
            """
        }
        DispatchQueue.global(qos: .userInitiated).async { _ = runOsascript(source) }
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first {
            RecentApps.activate(app)
        }
    }

    static func runOsascript(_ source: String, timeout: Double = 3) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", source]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        killer.cancel()
        p.waitUntilExit()

        guard p.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .newlines)
    }

    static func domain(_ url: String) -> String {
        guard let host = URL(string: url)?.host else { return url.isEmpty ? "" : "page" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Switches to the tab before this one. Returns false if there is none.
    @discardableResult
    func toggle() -> Bool {
        guard let bundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, Self.supports(bundle) else { return false }
        guard let h = history[bundle], let prev = h.previous, let cur = h.current else { return false }
        let source: String
        if bundle == Self.safari {
            source = """
            tell application id "\(bundle)"
              set w to window id \(prev.window)
              set current tab of w to tab \(prev.tab) of w
              set index of w to 1
            end tell
            """
        } else {
            source = """
            tell application id "\(bundle)"
              set w to window id \(prev.window)
              set i to 0
              repeat with t in tabs of w
                set i to i + 1
                if (id of t) is \(prev.tab) then
                  set active tab index of w to i
                  exit repeat
                end if
              end repeat
              set index of w to 1
            end tell
            """
        }
        DispatchQueue.global(qos: .userInitiated).async { _ = Self.runOsascript(source) }
        history[bundle] = (prev, cur)
        return true
    }
}

// MARK: - Apps

final class RecentApps {
    private(set) var order: [pid_t] = []

    init() {
        if let front = NSWorkspace.shared.frontmostApplication { order = [front.processIdentifier] }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.order.removeAll { $0 == app.processIdentifier }
            self?.order.insert(app.processIdentifier, at: 0)
        }
    }

    /// Regular apps, most recently used first; never-seen apps follow.
    var apps: [NSRunningApplication] {
        let me = NSRunningApplication.current.processIdentifier
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != me && !$0.isTerminated
        }
        let byPid = Dictionary(running.map { ($0.processIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
        order.removeAll { byPid[$0] == nil }
        return order.compactMap { byPid[$0] } + running.filter { !order.contains($0.processIdentifier) }
    }

    static func activate(_ app: NSRunningApplication) {
        // Opening by URL brings the app forward reliably from a background
        // agent, including hidden apps, the way a Dock click does.
        if let url = app.bundleURL {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, _ in }
        } else {
            app.unhide()
            app.activate()
        }
    }

    static func item(_ app: NSRunningApplication) -> SwitchItem {
        SwitchItem(icon: app.icon ?? NSImage(), title: app.localizedName ?? "App",
                   subtitle: app.isHidden ? "Hidden" : "", activate: { activate(app) })
    }
}

// MARK: - Switcher (scrub, flick and browse)

final class Switcher {
    enum Mode { case windows, apps }

    let recent = RecentApps()
    let tabs = BrowserTabs()
    private let pill = SwitchPill()
    private let panel = SwitcherPanel()
    var tick: () -> Void = {}

    // Scrub: a slide along the edge walks through the strip; lift switches.
    private var scrubStart: TimeInterval = 0
    private var stripShown = false
    private var scrubMode: Mode = .windows

    // Browse panel.
    private(set) var isBrowsing = false
    private var browseItems: [SwitchItem] = []
    private var browseIndex = 0
    private var scrollAccum: CGFloat = 0
    private var commitWork: DispatchWorkItem?

    func items(_ mode: Mode, includeMinimized: Bool) -> [SwitchItem] {
        switch mode {
        case .windows: return unified(Windows.ordered(includeMinimized: includeMinimized))
        case .apps: return recent.apps.map(RecentApps.item)
        }
    }

    /// Apps first, most recently used first, on every Space. Each app is one
    /// group: its windows, with a browser's windows opened out into all their
    /// tabs. The window you're in comes first and the rest of its app goes
    /// last, so item 1 is always the app you were in before.
    func unified(_ windows: [Windows.Info]) -> [SwitchItem] {
        let browserWindows = tabs.cachedWindows
        var byApp: [pid_t: [Windows.Info]] = [:]
        var firstSeen: [pid_t] = []
        for w in windows {
            if byApp[w.pid] == nil { firstSeen.append(w.pid) }
            byApp[w.pid, default: []].append(w)
        }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var order: [pid_t] = []
        for pid in ([front].compactMap { $0 } + recent.order + firstSeen) where byApp[pid] != nil && !order.contains(pid) {
            order.append(pid)
        }

        var out: [SwitchItem] = []
        var tail: [SwitchItem] = []
        for (n, pid) in order.enumerated() {
            let wins = byApp[pid]!
            let app = wins[0].app
            let bundle = app.bundleIdentifier ?? ""
            let name = app.localizedName ?? "App"
            var items: [SwitchItem] = []
            let theirs = browserWindows.filter { $0.bundle == bundle && !$0.tabs.isEmpty }
            if BrowserTabs.supports(bundle) && !theirs.isEmpty {
                // Every window the browser has, on any Space, front window first.
                for bw in theirs {
                    let active = min(max(bw.activeIndex - 1, 0), bw.tabs.count - 1)
                    for i in [active] + bw.tabs.indices.filter({ $0 != active }) {
                        let t = bw.tabs[i]
                        let domain = BrowserTabs.domain(t.url)
                        items.append(SwitchItem(icon: app.icon ?? NSImage(), title: t.title.isEmpty ? domain : t.title,
                                                subtitle: "\(name) · \(domain)",
                                                activate: { BrowserTabs.show(bundle: bundle, windowID: bw.windowID, index: i + 1) },
                                                group: "a\(pid)", groupLabel: name, site: domain))
                    }
                }
            } else {
                items = wins.map(Windows.item).map { var it = $0; it.group = "a\(pid)"; return it }
            }
            guard !items.isEmpty else { continue }
            if n == 0 {
                out.append(items[0])
                tail = items.dropFirst().map { var t = $0; t.group += "-more"; return t }
            } else {
                out += items
            }
        }
        return out + tail
    }

    /// Pairs a window on screen with a browser's own window: by the title of
    /// its front tab, else by order.
    private func matchBrowserWindow(_ w: Windows.Info, bundle: String, in list: [BrowserTabs.BrowserWindow]) -> Int? {
        let candidates = list.indices.filter { list[$0].bundle == bundle }
        if !w.title.isEmpty, let i = candidates.first(where: { i in
            let bw = list[i]
            guard bw.tabs.indices.contains(bw.activeIndex - 1) else { return false }
            let t = bw.tabs[bw.activeIndex - 1].title
            return !t.isEmpty && (w.title.hasPrefix(t) || t.hasPrefix(w.title))
        }) { return i }
        return candidates.first
    }

    // MARK: Scrub

    /// The finger is on the switching edge: fetch tab lists now, so they're
    /// ready by the time the slide becomes a scrub.
    func prepare() { tabs.refreshAll() }

    private var refreshWork: DispatchWorkItem?

    /// Keeps tab lists fresh in the background: after each app switch, so the
    /// strip usually has them before the finger even lands.
    func startBackgroundRefresh() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, self.tabs.isOn else { return }
            self.refreshWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.tabs.refreshAll() }
            self.refreshWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
        }
    }

    // App-first strip: one card per app. Resting on a card opens its tabs (or
    // windows) right after it; leaving that app, either way, folds them up.
    private struct AppGroup { let pid: pid_t; let card: SwitchItem; let children: [SwitchItem] }
    private var groups: [AppGroup] = []
    private var expanded: Int?
    private var map: [(group: Int, child: Int?)] = []
    private var cursor = 0
    private var lastSteps = 0
    private var lastCursorChange: TimeInterval = 0
    private var lastFingerMove: TimeInterval = 0
    private var lastDirection = 0
    private var autoNext: TimeInterval = 0
    private var autoCount = 0
    private var scrubTimer: Timer?
    /// Where the finger is along the switching edge, 0...1 (set by the controller).
    var fingerAlong: () -> Float? = { nil }
    var onExpand: () -> Void = {}

    private var visibleItems: [SwitchItem] {
        map.map { m in m.child.map { groups[m.group].children[$0] } ?? groups[m.group].card }
    }

    private func buildGroups(_ mode: Mode) -> [AppGroup] {
        if mode == .apps {
            return recent.apps.map { AppGroup(pid: $0.processIdentifier, card: RecentApps.item($0), children: []) }
        }
        let windows = Windows.ordered(includeMinimized: false)
        let browserWindows = tabs.cachedWindows
        var byApp: [pid_t: [Windows.Info]] = [:]
        var firstSeen: [pid_t] = []
        for w in windows {
            if byApp[w.pid] == nil { firstSeen.append(w.pid) }
            byApp[w.pid, default: []].append(w)
        }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var order: [pid_t] = []
        for pid in ([front].compactMap { $0 } + recent.order + firstSeen) where byApp[pid] != nil && !order.contains(pid) {
            order.append(pid)
        }
        return order.map { pid in
            let wins = byApp[pid]!
            let frontWindow = wins[0].id
            let app = wins[0].app
            let bundle = app.bundleIdentifier ?? ""
            let name = app.localizedName ?? "App"
            var children: [SwitchItem] = []
            let theirs = browserWindows.filter { $0.bundle == bundle && !$0.tabs.isEmpty }
            if BrowserTabs.supports(bundle) && !theirs.isEmpty {
                for (wn, bw) in theirs.enumerated() {
                    let active = min(max(bw.activeIndex - 1, 0), bw.tabs.count - 1)
                    for i in [active] + bw.tabs.indices.filter({ $0 != active }) {
                        let t = bw.tabs[i]
                        let domain = BrowserTabs.domain(t.url)
                        // Only a tab that is showing can have a live picture: the front tab of the front window.
                        children.append(SwitchItem(icon: app.icon ?? NSImage(), title: t.title.isEmpty ? domain : t.title,
                                                   subtitle: "\(name) · \(domain)",
                                                   activate: { BrowserTabs.show(bundle: bundle, windowID: bw.windowID, index: i + 1) },
                                                   group: "a\(pid)-tabs", groupLabel: "\(name) tabs", site: domain,
                                                   windowID: wn == 0 && i == active ? frontWindow : nil))
                    }
                }
            } else if wins.count > 1 {
                children = wins.map(Windows.item).map { var it = $0; it.group = "a\(pid)-tabs"; it.groupLabel = "\(name) windows"; return it }
            }
            let tabsCount = children.filter { $0.site != nil }.count
            let sub = tabsCount > 0 ? "\(tabsCount) tabs · rest here to open" : children.count > 1 ? "\(children.count) windows · rest here to open" : wins[0].title
            let open = children.count > 1 ? children : []
            let card = SwitchItem(icon: app.icon ?? NSImage(), title: name, subtitle: sub,
                                  activate: { Windows.item(wins[0]).activate() }, group: "a\(pid)", groupLabel: "",
                                  expandable: open.count, windowID: wins[0].id)
            return AppGroup(pid: pid, card: card, children: open)
        }
    }

    private func rebuildMap() {
        map = []
        for g in groups.indices {
            map.append((g, nil))
            if expanded == g { for c in groups[g].children.indices { map.append((g, c)) } }
        }
    }

    private func present() {
        panel.present(items: visibleItems, selected: cursor, on: Displays.screenUnderCursor,
                      footer: "Slide to choose · rest on an app for its tabs · lift to switch · slide off to cancel")
    }

    func beginScrub(_ mode: Mode) {
        scrubMode = mode
        groups = buildGroups(mode)
        expanded = nil
        rebuildMap()
        cursor = 0
        lastSteps = 0
        autoCount = 0
        lastDirection = 0
        let now = ProcessInfo.processInfo.systemUptime
        scrubStart = now
        lastCursorChange = now
        lastFingerMove = now
        stripShown = false
        WindowPreview.shared.begin()
        if Prefs.d.bool(forKey: Key.allowSimulation) {
            simLog("strip begin apps \(groups.map { "\($0.card.title)(\($0.children.count))" }.joined(separator: " "))")
        }
        scrubTimer?.invalidate()
        scrubTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in self?.scrubTick() }
        RunLoop.main.add(scrubTimer!, forMode: .common)
        // Tab lists may still be on their way: fold them in when they land.
        if mode == .windows {
            tabs.refreshAll { [weak self] in
                guard let self, !self.groups.isEmpty else { return }
                let at: (group: Int, child: Int?) = self.map.indices.contains(self.cursor) ? self.map[self.cursor] : (0, nil)
                let pid = self.groups[at.group].pid
                let expandedPid = self.expanded.map { self.groups[$0].pid }
                self.groups = self.buildGroups(.windows)
                self.expanded = expandedPid.flatMap { p in self.groups.firstIndex { $0.pid == p } }
                if let e = self.expanded, self.groups[e].children.isEmpty { self.expanded = nil }
                self.rebuildMap()
                let g = self.groups.firstIndex { $0.pid == pid } ?? 0
                self.cursor = self.map.firstIndex { $0.group == g && ($0.child == at.child || $0.child == nil) } ?? 0
                if self.stripShown { self.present() }
            }
        }
    }

    /// The finger moved along the edge (pad widths): resets the rest timer.
    func fingerMoved(_ delta: Float) {
        if abs(delta) > 0.0012 { lastFingerMove = ProcessInfo.processInfo.systemUptime }
        if delta != 0 { lastDirection = delta > 0 ? 1 : -1 }
    }

    /// steps: how far the finger has travelled, in strip steps.
    func scrub(to steps: Int) {
        let d = steps - lastSteps
        lastSteps = steps
        if d != 0 { move(by: d) }
    }

    private func move(by d: Int) {
        guard map.count > 1 || expanded != nil || groups.count > 1 else { return }
        for _ in 0..<abs(d) {
            let next = min(max(cursor + (d > 0 ? 1 : -1), 0), map.count - 1)
            guard next != cursor else { break }
            let m = map[next]
            if let e = expanded, m.group != e {
                // Left the open app: fold its tabs up and land on the next card.
                if Prefs.d.bool(forKey: Key.allowSimulation) { simLog("strip fold \(groups[e].card.title)") }
                expanded = nil
                rebuildMap()
                cursor = map.firstIndex { $0.group == m.group && $0.child == nil } ?? 0
                if stripShown { present() }
            } else {
                cursor = next
                if stripShown { panel.select(cursor) }
            }
            tick()
            lastCursorChange = ProcessInfo.processInfo.systemUptime
        }
        showStripIfDue()
    }

    private func showStripIfDue() {
        // A quick flick never flashes the strip; a deliberate slide shows it.
        let held = ProcessInfo.processInfo.systemUptime - scrubStart > 0.22
        if !stripShown && (cursor >= 2 || (held && cursor >= 1) || expanded != nil) {
            stripShown = true
            pill.hide(after: 0)
            present()
        }
    }

    private func scrubTick() {
        guard !groups.isEmpty, map.indices.contains(cursor) else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // Resting at either end of the edge keeps scrolling, faster the longer it rests.
        if let x = fingerAlong(), (x >= 0.93 && lastDirection > 0) || (x <= 0.07 && lastDirection < 0) {
            if now >= autoNext {
                move(by: lastDirection)
                autoCount += 1
                autoNext = now + max(0.07, 0.26 - Double(autoCount) * 0.025)
            }
            return
        }
        autoCount = 0
        autoNext = 0
        // Resting on an app card opens its tabs; the card's ring fills meanwhile.
        let dwell = Double(Prefs.d.integer(forKey: Key.tabsDwell)) / 1000
        let m = map[cursor]
        if stripShown {
            let canOpen = expanded == nil && m.child == nil && !groups[m.group].children.isEmpty
            let rested = now - max(lastFingerMove, lastCursorChange)
            // Shows after a short beat, so passing over a card doesn't flash it.
            panel.setRest(canOpen && rested > 0.08 ? CGFloat(min(1, (rested - 0.08) / max(dwell - 0.08, 0.05))) : 0)
        }
        if expanded == nil, m.child == nil, !groups[m.group].children.isEmpty,
           (cursor > 0 || now - scrubStart > 0.25),
           now - lastFingerMove >= dwell, now - lastCursorChange >= dwell {
            expanded = m.group
            if Prefs.d.bool(forKey: Key.allowSimulation) { simLog("strip open \(groups[m.group].card.title) \(groups[m.group].children.count)") }
            rebuildMap()
            cursor = map.firstIndex { $0.group == m.group && $0.child == nil } ?? cursor
            onExpand()
            if stripShown { present() } else { showStripIfDue() }
        }
    }

    func endScrub() {
        if Prefs.d.bool(forKey: Key.allowSimulation) {
            let at = map.indices.contains(cursor) ? visibleItems[cursor] : nil
            simLog("strip end cursor \(cursor) shown \(stripShown) on \(at.map { $0.site != nil ? "tab" : ($0.groupLabel.isEmpty ? "app " + $0.title : "window") } ?? "-")")
        }
        let shown = stripShown
        let item: SwitchItem? = map.indices.contains(cursor) && cursor > 0 ? visibleItems[cursor] : nil
        clearScrub()
        guard let item else { return }
        item.activate()
        if !shown {
            pill.show(item, position: nil, total: nil, on: Displays.screenUnderCursor, hint: item.subtitle)
            pill.hide(after: 0.8)
        }
    }

    func cancelScrub() { clearScrub(); pill.hide(after: 0) }

    private func clearScrub() {
        WindowPreview.shared.end()
        scrubTimer?.invalidate(); scrubTimer = nil
        groups = []; map = []; expanded = nil; stripShown = false
        panel.dismiss()
    }

    /// Previous tab in the browser in front; falls back to the previous window.
    func previousTab() {
        if tabs.toggle() {
            if let app = NSWorkspace.shared.frontmostApplication {
                pill.show(SwitchItem(icon: app.icon ?? NSImage(), title: "Previous tab", subtitle: "", activate: {}),
                          position: nil, total: nil, on: Displays.screenUnderCursor, hint: nil)
                pill.hide(after: 0.7)
            }
        } else {
            beginScrub(.windows)
            scrub(to: 1)
            endScrub()
        }
    }

    // MARK: Browse

    func openBrowser(_ mode: Mode, selected: Int = 1) {
        if isBrowsing { commit(); return }
        if mode == .windows { tabs.refreshAll() }
        browseItems = items(mode, includeMinimized: mode == .windows)
        guard browseItems.count > 1 else { tick(); return }
        browseIndex = min(selected, browseItems.count - 1)
        scrollAccum = 0
        isBrowsing = true
        panel.present(items: browseItems, selected: browseIndex, on: Displays.screenUnderCursor,
                      footer: "Scroll or ← → to choose · Return or pause to switch · Esc to cancel")
    }

    /// Moves the selection by one (keyboard).
    func step(_ dir: Int) {
        guard isBrowsing else { return }
        let next = browseIndex + dir
        if browseItems.indices.contains(next) {
            browseIndex = next
        } else {
            browseIndex = dir > 0 ? 0 : browseItems.count - 1
            tick()
        }
        panel.select(browseIndex)
    }

    /// Called from the event tap for each scroll while browsing.
    func scroll(dx: CGFloat, dy: CGFloat, isMomentum: Bool) {
        guard isBrowsing else { return }
        if !isMomentum {
            scrollAccum += abs(dy) >= abs(dx) ? -dy : -dx
            let stepSize: CGFloat = 26
            while abs(scrollAccum) >= stepSize {
                let dir = scrollAccum > 0 ? 1 : -1
                scrollAccum -= CGFloat(dir) * stepSize
                let next = browseIndex + dir
                if browseItems.indices.contains(next) {
                    browseIndex = next
                    panel.select(browseIndex)
                } else {
                    tick()
                    scrollAccum = 0
                }
            }
        }
        scheduleCommit(after: 0.65)
    }

    func scheduleCommit(after delay: Double) {
        commitWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.commit() }
        commitWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func cancel() { finish(switching: false) }
    func commit() { finish(switching: true) }

    private func finish(switching: Bool) {
        guard isBrowsing else { return }
        commitWork?.cancel()
        isBrowsing = false
        panel.dismiss()
        if switching, browseItems.indices.contains(browseIndex) { browseItems[browseIndex].activate() }
    }
}

// MARK: - Event tap

/// Needs Accessibility. Without it, the edge sliders still work.
enum ClickDecision { case pass, drop, hold }

final class InputFilter {
    var clickDecision: () -> ClickDecision = { .pass }
    var doubleTapSince: (TimeInterval) -> Bool = { _ in false }
    var fingerDown: () -> Bool = { false }
    /// True while a finger on an edge may be, or is, a TrackEdge gesture:
    /// the pointer then stays where it was.
    var pointerBlocked: () -> Bool = { false }
    private var pointerAnchor: CGPoint?
    /// How long a second tap may take to start (the recogniser's double-tap gap).
    var secondTapWindow: () -> Double = { 0.4 }
    var onToggleHotkey: () -> Void = {}
    weak var switcher: Switcher?

    /// Uptime of the last ordinary key press (the typing guard reads it).
    private(set) var lastKeyUptime: TimeInterval = 0

    private var tap: CFMachPort?            // keys, scrolling: main thread (they drive the switcher)
    private var pointerTap: CFMachPort?     // pointer and clicks: own thread, never waits on the app
    private var pointerThread: Thread?
    private let clickLock = NSLock()
    private let clickQueue = DispatchQueue(label: "trackedge.clicks", qos: .userInteractive)
    private var swallowNextUp = false
    private var heldDown: CGEvent?
    private var heldUp: CGEvent?
    private var holdStart: TimeInterval = 0
    /// Marks clicks TrackEdge replays, so its own tap lets them through.
    private static let replayMark: Int64 = 0x54524B45
    private var optionTabOpen = false

    var isRunning: Bool {
        guard let tap, let pointerTap else { return false }
        return CGEvent.tapIsEnabled(tap: tap) && CGEvent.tapIsEnabled(tap: pointerTap)
    }

    func start() {
        // Creating a tap without permission makes macOS show its permission
        // dialog again; wait until the user has allowed it instead.
        guard AXIsProcessTrusted() else { return }
        let me = Unmanaged.passUnretained(self).toOpaque()
        let callback: CGEventTapCallBack = { _, type, event, ctx in
            guard let ctx else { return Unmanaged.passUnretained(event) }
            return Unmanaged<InputFilter>.fromOpaque(ctx).takeUnretainedValue().handle(type, event)
        }
        func mask(_ types: [CGEventType]) -> CGEventMask { types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) } }

        if tap == nil, let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                                  eventsOfInterest: mask([.scrollWheel, .keyDown, .flagsChanged]),
                                                  callback: callback, userInfo: me) {
            tap = port
            CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0), .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
        }
        if pointerTap == nil, let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                                         eventsOfInterest: mask([.mouseMoved, .leftMouseDragged, .leftMouseDown, .leftMouseUp]),
                                                         callback: callback, userInfo: me) {
            pointerTap = port
            let t = Thread {
                CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0), .commonModes)
                CGEvent.tapEnable(tap: port, enable: true)
                CFRunLoopRun()
            }
            t.name = "TrackEdge pointer filter"
            t.qualityOfService = .userInteractive
            t.start()
            pointerThread = t
        }
    }

    /// Starts the tap, or revives it if macOS switched it off or dropped it.
    func ensureRunning() {
        if let t = tap, !CFMachPortIsValid(t) { tap = nil; appLog("key filter was dropped; starting again") }
        if let t = pointerTap, !CFMachPortIsValid(t) { pointerTap = nil; appLog("pointer filter was dropped; starting again") }
        for t in [tap, pointerTap].compactMap({ $0 }) where !CGEvent.tapIsEnabled(tap: t) { CGEvent.tapEnable(tap: t, enable: true) }
        if tap == nil || pointerTap == nil {
            start()
            if tap == nil || pointerTap == nil { appLog("input filter could not start (macOS refused the event tap)") }
        }
    }

    private func releaseHeldClick() {
        clickLock.lock(); defer { clickLock.unlock() }
        guard let down = heldDown else { return }
        let waited = ProcessInfo.processInfo.systemUptime - holdStart
        let doubled = doubleTapSince(holdStart)
        // Keep waiting while a second tap may still come or is under way.
        if !doubled && waited < 0.8 && (waited < secondTapWindow() || fingerDown()) {
            clickQueue.asyncAfter(deadline: .now() + 0.03) { [weak self] in self?.releaseHeldClick() }
            return
        }
        let up = heldUp
        heldDown = nil
        heldUp = nil
        if doubled { return }                               // it was a double-tap: no click
        for e in [down, up ?? down.copy().map { u in u.type = .leftMouseUp; return u }] {
            guard let e else { continue }
            e.setIntegerValueField(.eventSourceUserData, value: Self.replayMark)
            e.post(tap: .cgSessionEventTap)
        }
        if up == nil { swallowNextUp = true }               // the real up comes later; the replay has one
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            for t in [tap, pointerTap].compactMap({ $0 }) where !CGEvent.tapIsEnabled(tap: t) { CGEvent.tapEnable(tap: t, enable: true) }
            return pass

        case .mouseMoved, .leftMouseDragged:
            guard pointerBlocked() else { pointerAnchor = nil; return pass }
            if pointerAnchor == nil {
                // Where the pointer was before this move.
                let l = event.location
                pointerAnchor = CGPoint(x: l.x - CGFloat(event.getIntegerValueField(.mouseEventDeltaX)),
                                        y: l.y - CGFloat(event.getIntegerValueField(.mouseEventDeltaY)))
            }
            if let a = pointerAnchor {
                CGWarpMouseCursorPosition(a)
                CGAssociateMouseAndMouseCursorPosition(1)   // no input pause after the warp
            }
            return nil

        case .scrollWheel:
            guard let switcher, switcher.isBrowsing, !optionTabOpen else { return pass }
            let dy = CGFloat(event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1))
            let dx = CGFloat(event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2))
            let momentum = event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0
            switcher.scroll(dx: dx, dy: dy, isMomentum: momentum)
            return nil

        case .keyDown:
            let key = event.getIntegerValueField(.keyboardEventKeycode)
            let f = event.flags
            // ⌃⌥⌘T: everything on or off.
            if key == 17, f.contains(.maskControl), f.contains(.maskAlternate), f.contains(.maskCommand),
               Prefs.d.bool(forKey: Key.toggleHotkey) {
                onToggleHotkey()
                return nil
            }
            // ⌥Tab window switcher (optional).
            if key == 48, f.contains(.maskAlternate), !f.contains(.maskCommand), !f.contains(.maskControl),
               Prefs.d.string(forKey: Key.windowSwitcherKey) == "optionTab", Prefs.enabled, let switcher {
                if !switcher.isBrowsing {
                    switcher.openBrowser(.windows)
                    optionTabOpen = switcher.isBrowsing
                } else {
                    switcher.step(f.contains(.maskShift) ? -1 : 1)
                }
                return nil
            }
            if let switcher, switcher.isBrowsing {
                switch key {
                case 53: switcher.cancel(); optionTabOpen = false; return nil          // Esc
                case 36: switcher.commit(); optionTabOpen = false; return nil          // Return
                case 123, 126: switcher.step(-1); return nil                           // ← ↑
                case 124, 125: switcher.step(1); return nil                            // → ↓
                default: break
                }
            }
            if !f.contains(.maskCommand) && !f.contains(.maskControl) {
                lastKeyUptime = ProcessInfo.processInfo.systemUptime
            }
            return pass

        case .flagsChanged:
            if optionTabOpen, !event.flags.contains(.maskAlternate) {
                optionTabOpen = false
                switcher?.commit()
            }
            return pass

        case .leftMouseDown:
            if event.getIntegerValueField(.eventSourceUserData) == Self.replayMark { return pass }
            clickLock.lock(); defer { clickLock.unlock() }
            switch clickDecision() {
            case .pass: return pass
            case .drop: swallowNextUp = true; return nil
            case .hold:
                // Could be the first tap of a double-tap. Keep it for a moment:
                // if a second tap follows, drop it; if not, deliver it late.
                heldDown = event.copy()
                heldUp = nil
                holdStart = ProcessInfo.processInfo.systemUptime
                swallowNextUp = true
                clickQueue.asyncAfter(deadline: .now() + 0.03) { [weak self] in self?.releaseHeldClick() }
                return nil
            }

        case .leftMouseUp:
            if event.getIntegerValueField(.eventSourceUserData) == Self.replayMark { return pass }
            clickLock.lock(); defer { clickLock.unlock() }
            if swallowNextUp {
                swallowNextUp = false
                if heldDown != nil { heldUp = event.copy() }
                return nil
            }
            return pass

        default:
            return pass
        }
    }
}

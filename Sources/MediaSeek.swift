// When music or a video is the app in front, the keyboard-light edge scrubs
// through it instead. Slow slides move a few seconds, quick ones cross big
// parts of the track. Spotify and Music are set to the exact position; a
// video in Safari or a Chromium browser too, when the browser allows
// JavaScript from Apple Events (then the video pauses under the finger and
// plays on when it lifts). Everything else gets the player's own ← / → keys.

import AppKit

enum MediaTarget: Equatable {
    case player(bundle: String, name: String)          // Spotify, Music: exact
    case web(bundle: String, safari: Bool, site: String, pid: pid_t) // a video in a browser tab
    case keys(name: String, pid: pid_t)                 // ← / → of that player

    var name: String {
        switch self {
        case let .player(_, n): return n
        case let .web(_, _, site, _): return site
        case let .keys(n, _): return n
        }
    }
}

enum MediaSeek {
    /// Players that tell and take an exact position over scripting.
    static let players: [String: String] = [
        "com.spotify.client": "Spotify", "com.apple.Music": "Music", "com.apple.TV": "TV",
        "com.apple.QuickTimePlayerX": "QuickTime Player",
    ]
    /// The scripting flavour of each exact player.
    static func kind(_ bundle: String) -> String {
        switch bundle {
        case "com.spotify.client": return "spotify"
        case "com.apple.QuickTimePlayerX": return "quicktime"
        default: return "music"                                   // Music and TV share one dictionary
        }
    }
    /// Players that seek with their ← / → keys.
    static let keyPlayers: [String: String] = [
        "com.colliderli.iina": "IINA", "org.videolan.vlc": "VLC", "com.apple.podcasts": "Podcasts",
        "com.firecore.infuse": "Infuse", "io.mpv": "mpv", "com.movist.MovistPro": "Movist",
        "com.Eltima.ElmediaPlayer": "Elmedia", "tv.plex.desktop": "Plex", "com.apple.FinalCut": "Final Cut Pro",
    ]
    /// Sites with a main video or audio player.
    static let mediaSites = ["youtube.com", "youtu.be", "music.youtube.com", "netflix.com", "vimeo.com",
                             "twitch.tv", "primevideo.com", "hotstar.com", "jiocinema.com", "disneyplus.com",
                             "soundcloud.com", "open.spotify.com", "dailymotion.com", "coursera.org", "udemy.com"]

    /// The app whose window is on top on the screen under the pointer, if any.
    static func topAppOnPointerScreen() -> NSRunningApplication? {
        let screen = Displays.screenUnderCursor
        guard let primary = NSScreen.screens.first else { return nil }
        // Screen rectangle in window-list coordinates (origin top-left of the main display).
        let f = screen.frame
        let rect = CGRect(x: f.minX, y: primary.frame.maxY - f.maxY, width: f.width, height: f.height)
        let me = NSRunningApplication.current.processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return nil }
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  (b["Width"] ?? 0) >= 200, (b["Height"] ?? 0) >= 150 else { continue }
            let center = CGPoint(x: (b["X"] ?? 0) + (b["Width"] ?? 0) / 2, y: (b["Y"] ?? 0) + (b["Height"] ?? 0) / 2)
            guard rect.contains(center),
                  let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular else { continue }
            return app
        }
        return nil
    }

    /// Full-screen windows (one per screen at most), the pointer's screen first.
    static func fullScreenApps() -> [NSRunningApplication] {
        let me = NSRunningApplication.current.processIdentifier
        guard let primary = NSScreen.screens.first,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [] }
        let pointer = NSEvent.mouseLocation
        let screens = NSScreen.screens.sorted { a, _ in a.frame.contains(pointer) }
        var out: [NSRunningApplication] = []
        for screen in screens {
            let f = screen.frame
            let rect = CGRect(x: f.minX, y: primary.frame.maxY - f.maxY, width: f.width, height: f.height)
            for w in list {
                guard (w[kCGWindowLayer as String] as? Int) == 0,
                      let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                      let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
                let wr = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
                // The top big window on this screen (skipping toolbars and pop-ups).
                guard rect.intersects(wr), wr.width >= 200, wr.height >= 150 else { continue }
                if wr.width >= rect.width - 2, wr.height >= rect.height * 0.9,
                   let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
                   SystemActions.isFullScreen(pid: pid), !out.contains(app) {
                    out.append(app)
                }
                break
            }
        }
        return out
    }

    /// What the seek edge drives right now. First choice: a full-screen app
    /// that is playing sound, on any screen (the pointer may rest on the
    /// other display while a film fills this one). Then the player whose
    /// window is on top of the pointer's screen.
    static func target(tabs: BrowserTabs) -> MediaTarget? {
        guard Prefs.d.bool(forKey: Key.seekWhenPlaying) else { return nil }
        let full = fullScreenApps()
        if Prefs.d.bool(forKey: Key.allowSimulation) {
            simLog("seek target? full \(full.compactMap(\.bundleIdentifier)) playing \(AudioActivity.playingBundles())")
        }
        if !full.isEmpty {
            let playing = AudioActivity.playingBundles()
            for app in full {
                guard let id = app.bundleIdentifier, AudioActivity.isPlaying(id, in: playing) else { continue }
                return target(for: app, tabs: tabs, fullScreen: true)
            }
        }
        guard let app = topAppOnPointerScreen() ?? NSWorkspace.shared.frontmostApplication else { return nil }
        return target(for: app, tabs: tabs, fullScreen: false)
    }

    private static func target(for app: NSRunningApplication, tabs: BrowserTabs, fullScreen: Bool) -> MediaTarget? {
        guard let id = app.bundleIdentifier else { return nil }
        let name = app.localizedName ?? "Video"
        if let name = players[id] { return .player(bundle: id, name: name) }
        if let name = keyPlayers[id] { return .keys(name: name, pid: app.processIdentifier) }
        if BrowserTabs.supports(id) {
            let isFront = NSWorkspace.shared.frontmostApplication == app
            let url = (isFront ? tabs.frontURL(id) : nil)
                ?? tabs.cachedWindows.first { $0.bundle == id }.flatMap { w in
                    w.tabs.indices.contains(w.activeIndex - 1) ? w.tabs[w.activeIndex - 1].url : nil }
            if !isFront { tabs.refreshAll() }
            if let url {
                let host = BrowserTabs.domain(url)
                if mediaSites.contains(where: { host == $0 || host.hasSuffix("." + $0) }) || isTestPage(url) {
                    return .web(bundle: id, safari: id == BrowserTabs.safari, site: host.isEmpty ? "Video" : host,
                                pid: app.processIdentifier)
                }
            }
        }
        // Any other app filling the screen with sound: the arrow keys, which
        // nearly every video player understands.
        return fullScreen ? .keys(name: name, pid: app.processIdentifier) : nil
    }

    /// TrackEdge's own test page (used by its end-to-end checks).
    private static func isTestPage(_ url: String) -> Bool {
        Prefs.d.bool(forKey: Key.allowSimulation) && url.hasPrefix("file://") && url.contains("trackedge-seek-test")
    }

    // MARK: Feel

    /// Seconds moved per full width of the trackpad, from the finger's speed
    /// (widths per second). Slow: about 15–45 s, for single scenes. Quick: up
    /// to half the track in one swipe.
    /// How far one pad-width of slide moves the timeline, by finger speed
    /// (pad widths per second). Slow: a few seconds, so a small drag moves
    /// second by second. Quick: about the whole length, so one swipe can
    /// cross a film. The curve stays gentle until the finger really hurries.
    static func secondsPerWidth(speed: Float, duration: Double) -> Double {
        let slow = min(max(duration * 0.03, 6), 30)
        let fast = max(duration * 1.0, slow * 20)
        let f = pow(Double(min(max((speed - 0.12) / 1.0, 0), 1)), 1.8)
        return slow + (fast - slow) * f
    }

    // MARK: Talking to the player

    private static let js = (
        begin: """
        (()=>{const m=[...document.querySelectorAll('video,audio')].filter(v=>v.duration>0&&isFinite(v.duration));\
        if(!m.length)return 'none';const v=m.sort((a,b)=>b.clientWidth*b.clientHeight-a.clientWidth*a.clientHeight)[0];\
        window.__teV=v;window.__teWas=!v.paused;v.pause();return v.currentTime+'|'+v.duration})()
        """,
        set: "(()=>{const v=window.__teV;if(!v)return 'none';v.currentTime=%@;return 'ok'})()",
        end: "(()=>{const v=window.__teV;if(v&&window.__teWas)v.play();window.__teV=null;return 'ok'})()"
    )

    private static func command(_ t: MediaTarget, op: String, seconds: Double = 0) -> [String: Any]? {
        switch t {
        case let .player(bundle, _):
            return ["k": kind(bundle), "b": bundle, "op": op, "t": seconds]
        case let .web(bundle, safari, _, _):
            let src: String
            switch op {
            case "begin": src = js.begin
            case "set": src = String(format: js.set, String(format: "%.3f", seconds))
            default: src = js.end
            }
            return ["k": safari ? "safari" : "chromium", "b": bundle, "js": src]
        case .keys:
            return nil
        }
    }

    /// Reads the position and, for a video, pauses it under the finger.
    /// Calls back on the main thread with (position, duration), or nil when
    /// exact seeking isn't possible (the caller falls back to keys).
    static func begin(_ t: MediaTarget, done: @escaping ((Double, Double)?) -> Void) {
        guard let cmd = command(t, op: "begin") else { done(nil); return }
        MediaBridge.shared.send(cmd) { out in
            let parts = (out ?? "").replacingOccurrences(of: ",", with: ".").split(separator: "|").compactMap { Double($0) }
            if out?.hasPrefix("ERR") == true, case .web = t { MediaBridge.shared.noteJavaScriptBlocked(out ?? "") }
            DispatchQueue.main.async { done(parts.count == 2 && parts[1] > 0 ? (parts[0], parts[1]) : nil) }
        }
    }

    /// Moves to a position; while one move is in flight only the newest waits.
    static func set(_ t: MediaTarget, _ seconds: Double) {
        guard let cmd = command(t, op: "set", seconds: seconds) else { return }
        MediaBridge.shared.sendLatest(cmd)
    }

    static func end(_ t: MediaTarget) {
        if case .web = t, let cmd = command(t, op: "end") { MediaBridge.shared.send(cmd) { _ in } }
    }

    /// Presses → or ← for that player: straight to it when it isn't in front,
    /// so its window doesn't have to come forward.
    static func pressArrow(forward: Bool, pid: pid_t) {
        let key: CGKeyCode = forward ? 124 : 123
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down) else { continue }
            if front { e.post(tap: .cghidEventTap) } else { e.postToPid(pid) }
        }
    }

    static func pid(of t: MediaTarget) -> pid_t {
        switch t {
        case let .keys(_, pid), let .web(_, _, _, pid): return pid
        case let .player(bundle, _):
            return NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?.processIdentifier ?? 0
        }
    }

    static func clock(_ s: Double) -> String {
        let t = Int(max(0, s).rounded())
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// One long-lived `osascript` worker (JavaScript for Automation) that sends
/// the Apple Events. Starting osascript costs ~100 ms; a running one answers
/// in a few ms, which is what makes scrubbing feel live. It never runs on the
/// main thread and quits after a minute of rest.
final class MediaBridge {
    static let shared = MediaBridge()

    private let queue = DispatchQueue(label: "trackedge.mediabridge", qos: .userInteractive)
    private var process: Process?
    private var input: FileHandle?
    private var lines: [String] = []
    private var partial = ""
    private let linesLock = NSLock()
    private let lineReady = DispatchSemaphore(value: 0)
    private var latest: [String: Any]?
    private var latestBusy = false
    private let latestLock = NSLock()
    private var idleWork: DispatchWorkItem?
    private(set) var javaScriptBlocked: String?

    func noteJavaScriptBlocked(_ message: String) {
        if message.localizedCaseInsensitiveContains("javascript") { javaScriptBlocked = message }
    }

    private static let worker = """
    ObjC.import('Foundation');
    const inH=$.NSFileHandle.fileHandleWithStandardInput, outH=$.NSFileHandle.fileHandleWithStandardOutput;
    function w(s){outH.writeData($(String(s).replace(/\\n/g,' ')+'\\n').dataUsingEncoding($.NSUTF8StringEncoding));}
    function run(c){
      const a=Application(c.b);
      if(c.k==='chromium')return a.windows[0].activeTab.execute({javascript:c.js});
      if(c.k==='safari')return a.doJavaScript(c.js,{in:a.windows[0].currentTab});
      if(c.k==='quicktime'){const doc=a.documents[0];
        if(c.op==='begin')return doc.currentTime()+'|'+doc.duration();
        if(c.op==='set'){doc.currentTime=c.t;return 'ok';} return 'ok';}
      if(c.op==='begin'){const d=a.currentTrack.duration();return a.playerPosition()+'|'+(c.k==='spotify'?d/1000:d);}
      if(c.op==='set'){a.playerPosition=c.t;return 'ok';}
      return 'ok';
    }
    let buf='';
    while(true){
      const d=inH.availableData; if(d.length==0)break;
      buf+=$.NSString.alloc.initWithDataEncoding(d,$.NSUTF8StringEncoding).js;
      let i; while((i=buf.indexOf('\\n'))>=0){const line=buf.slice(0,i);buf=buf.slice(i+1);
        let r; try{r=run(JSON.parse(line));}catch(e){r='ERR '+e;} w(r);}
    }
    """

    private func ensureWorker() -> Bool {
        if let p = process, p.isRunning { return true }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-l", "JavaScript", "-e", Self.worker]
        let inPipe = Pipe(), outPipe = Pipe()
        p.standardInput = inPipe
        p.standardOutput = outPipe
        p.standardError = FileHandle.nullDevice
        outPipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard let self, !data.isEmpty, let s = String(data: data, encoding: .utf8) else { return }
            self.linesLock.lock()
            self.partial += s
            while let nl = self.partial.firstIndex(of: "\n") {
                self.lines.append(String(self.partial[..<nl]))
                self.partial = String(self.partial[self.partial.index(after: nl)...])
                self.lineReady.signal()
            }
            self.linesLock.unlock()
        }
        do { try p.run() } catch { return false }
        process = p
        input = inPipe.fileHandleForWriting
        linesLock.lock(); lines.removeAll(); partial = ""; linesLock.unlock()
        while lineReady.wait(timeout: .now()) == .success {}
        return true
    }

    /// Runs one command on the worker (worker queue). Nil on timeout.
    private func run(_ cmd: [String: Any], timeout: Double = 2.5) -> String? {
        guard ensureWorker(), let input,
              let data = try? JSONSerialization.data(withJSONObject: cmd), var line = String(data: data, encoding: .utf8)
        else { return nil }
        line += "\n"
        input.write(line.data(using: .utf8)!)
        guard lineReady.wait(timeout: .now() + timeout) == .success else {
            process?.terminate(); process = nil          // stuck (a dialog, a hung app): start fresh next time
            return nil
        }
        linesLock.lock(); defer { linesLock.unlock() }
        return lines.isEmpty ? nil : lines.removeFirst()
    }

    private func touch() {
        idleWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.process?.terminate(); self?.process = nil }
        idleWork = w
        queue.asyncAfter(deadline: .now() + 60, execute: w)
    }

    func send(_ cmd: [String: Any], reply: @escaping (String?) -> Void) {
        queue.async { [self] in reply(run(cmd)); touch() }
    }

    /// For rapid position updates: drops any that were overtaken.
    func sendLatest(_ cmd: [String: Any]) {
        latestLock.lock()
        latest = cmd
        let start = !latestBusy
        latestBusy = true
        latestLock.unlock()
        guard start else { return }
        queue.async { [self] in
            while true {
                latestLock.lock()
                guard let c = latest else { latestBusy = false; latestLock.unlock(); break }
                latest = nil
                latestLock.unlock()
                _ = run(c, timeout: 1.0)
            }
            touch()
        }
    }

    /// Starts the worker ahead of time (when a seek may be coming).
    func warm() { queue.async { [self] in _ = ensureWorker(); touch() } }
}

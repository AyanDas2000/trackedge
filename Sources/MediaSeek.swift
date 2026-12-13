// When music or a video is in front, the keyboard-light edge seeks through
// it instead. Spotify and Music are scripted for an exact position; video
// players and media sites in a browser get their own ← / → seek keys.

import AppKit

enum MediaTarget: Equatable {
    case scripted(bundle: String, name: String)     // exact position over AppleScript
    case keys(name: String)                         // the player's ← / → keys, ~5 s a press
}

enum MediaSeek {
    static let scripted: [String: String] = ["com.spotify.client": "Spotify", "com.apple.Music": "Music"]
    static let keyPlayers: [String: String] = [
        "com.apple.QuickTimePlayerX": "QuickTime Player", "com.colliderli.iina": "IINA",
        "org.videolan.vlc": "VLC", "com.apple.TV": "TV", "com.apple.podcasts": "Podcasts",
    ]
    /// Sites whose players seek with the arrow keys.
    static let mediaSites = ["youtube.com", "youtu.be", "music.youtube.com", "netflix.com", "vimeo.com",
                             "twitch.tv", "primevideo.com", "hotstar.com", "jiocinema.com", "disneyplus.com",
                             "soundcloud.com", "open.spotify.com", "dailymotion.com", "coursera.org", "udemy.com"]

    /// What the seek edge would drive right now, if anything.
    static func target(tabs: BrowserTabs) -> MediaTarget? {
        guard Prefs.d.bool(forKey: Key.seekWhenPlaying),
              let app = NSWorkspace.shared.frontmostApplication, let id = app.bundleIdentifier else { return nil }
        if let name = scripted[id] { return .scripted(bundle: id, name: name) }
        if let name = keyPlayers[id] { return .keys(name: name) }
        if BrowserTabs.supports(id), let url = tabs.frontURL(id) {
            let host = BrowserTabs.domain(url)
            if mediaSites.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
                return .keys(name: host)
            }
        }
        return nil
    }

    // MARK: Scripted players

    /// (position, duration) in seconds.
    static func position(_ bundle: String) -> (Double, Double)? {
        let durationExpr = bundle == "com.spotify.client" ? "(duration of current track) / 1000" : "duration of current track"
        let src = """
        tell application id "\(bundle)"
          if player state is stopped then return ""
          return ((player position) as text) & "|" & ((\(durationExpr)) as text)
        end tell
        """
        var err: NSDictionary?
        guard let out = NSAppleScript(source: src)?.executeAndReturnError(&err).stringValue else { return nil }
        let parts = out.replacingOccurrences(of: ",", with: ".").split(separator: "|").compactMap { Double($0) }
        return parts.count == 2 && parts[1] > 0 ? (parts[0], parts[1]) : nil
    }

    private static let setQueue = DispatchQueue(label: "trackedge.seek")
    private static var pending: (String, Double)?
    private static var busy = false

    /// Sets the position; while one set is in flight only the newest waits.
    static func setPosition(_ bundle: String, _ seconds: Double) {
        setQueue.async {
            pending = (bundle, seconds)
            guard !busy else { return }
            busy = true
            while let (b, s) = pending {
                pending = nil
                let src = "tell application id \"\(b)\" to set player position to \(String(format: "%.2f", s))"
                DispatchQueue.main.sync {
                    var err: NSDictionary?
                    NSAppleScript(source: src)?.executeAndReturnError(&err)
                }
            }
            busy = false
        }
    }

    // MARK: Key players

    static func pressArrow(forward: Bool) {
        let key: CGKeyCode = forward ? 124 : 123
        for down in [true, false] {
            CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)?.post(tap: .cghidEventTap)
        }
    }

    static func clock(_ s: Double) -> String {
        let t = Int(max(0, s).rounded())
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}

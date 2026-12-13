// Live pictures of windows for the switcher strip. Uses ScreenCaptureKit,
// which needs Screen Recording permission; without it the strip simply shows
// icons. Pictures stay in memory for the length of one slide and are never
// written anywhere.

import AppKit
import ScreenCaptureKit

final class WindowPreview {
    static let shared = WindowPreview()

    var allowed: Bool { CGPreflightScreenCaptureAccess() }
    var enabled: Bool { Prefs.d.bool(forKey: Key.windowPreviews) && allowed }

    private var windows: [CGWindowID: SCWindow] = [:]
    private var cache: [CGWindowID: NSImage] = [:]
    private var loading: Set<CGWindowID> = []

    /// Call when a slide starts: looks up the shareable windows once.
    func begin() {
        cache = [:]; loading = []; windows = [:]
        guard enabled else { return }
        SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: false) { [weak self] content, _ in
            let list = content?.windows ?? []
            DispatchQueue.main.async { self?.windows = Dictionary(list.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a }) }
        }
    }

    func end() { cache = [:]; loading = []; windows = [:] }

    /// The picture of a window, if ready; otherwise starts taking it and
    /// calls `ready` on the main thread when it lands.
    func image(for id: CGWindowID, ready: @escaping (NSImage) -> Void) -> NSImage? {
        if let img = cache[id] { return img }
        guard enabled, !loading.contains(id), let w = windows[id] else { return nil }
        loading.insert(id)
        let filter = SCContentFilter(desktopIndependentWindow: w)
        let cfg = SCStreamConfiguration()
        let scale: CGFloat = 640 / max(w.frame.width, 1)
        cfg.width = Int(w.frame.width * scale * 2)
        cfg.height = Int(w.frame.height * scale * 2)
        cfg.showsCursor = false
        SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg) { [weak self] cg, _ in
            guard let cg else { return }
            let img = NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
            DispatchQueue.main.async {
                guard let self, self.loading.contains(id) else { return }
                self.cache[id] = img
                ready(img)
            }
        }
        return nil
    }
}

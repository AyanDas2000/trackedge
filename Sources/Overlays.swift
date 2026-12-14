// On-screen pieces: the level HUD, the switch pill, the switcher and the
// live edge-zone preview. All are click-through floating glass panels.

import AppKit

// MARK: - Theme

enum Theme {
    static func colors(_ a: EdgeAction) -> (NSColor, NSColor) {
        switch a {
        case .volume: return (NSColor(srgbRed: 1.00, green: 0.33, blue: 0.47, alpha: 1), NSColor(srgbRed: 1.00, green: 0.58, blue: 0.27, alpha: 1))
        case .brightness: return (NSColor(srgbRed: 1.00, green: 0.80, blue: 0.20, alpha: 1), NSColor(srgbRed: 1.00, green: 0.55, blue: 0.15, alpha: 1))
        case .backlight: return (NSColor(srgbRed: 0.25, green: 0.85, blue: 1.00, alpha: 1), NSColor(srgbRed: 0.30, green: 0.55, blue: 1.00, alpha: 1))
        case .windows: return (NSColor(srgbRed: 0.30, green: 0.90, blue: 0.62, alpha: 1), NSColor(srgbRed: 0.10, green: 0.70, blue: 0.75, alpha: 1))
        case .apps: return (NSColor(srgbRed: 0.55, green: 0.50, blue: 1.00, alpha: 1), NSColor(srgbRed: 0.35, green: 0.35, blue: 0.95, alpha: 1))
        case .media: return (NSColor(srgbRed: 0.85, green: 0.45, blue: 1.00, alpha: 1), NSColor(srgbRed: 0.55, green: 0.30, blue: 0.95, alpha: 1))
        case .none: return (.systemGray, .darkGray)
        }
    }
}

final class GradientView: NSView {
    var colors: (NSColor, NSColor) = (.white, .white) { didSet { needsDisplay = true } }
    var radius: CGFloat = 0
    var circle = false

    override func draw(_ dirtyRect: NSRect) {
        let path = circle ? NSBezierPath(ovalIn: bounds) : NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        NSGradient(starting: colors.0, ending: colors.1)?.draw(in: path, angle: -45)
    }
}

// MARK: - Shared panel

class FloatingPanel: NSPanel {
    /// dark: TrackEdge's own pop-ups are always dark; the Mac-style one follows the system.
    init(size: NSSize, dark: Bool = true) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        if dark { appearance = NSAppearance(named: .darkAqua) }
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// A pop-up can be taken off screen while it still counts as visible: a
    /// fade-out that finishes just as the next slide re-shows it, a Space or
    /// display change. Then every later update would draw into a hidden
    /// window. Put it back in front whenever the screen can't see it.
    func ensureOnScreen() {
        if !occlusionState.contains(.visible) { orderFrontRegardless() }
    }

    /// The rounded glass body. Returns the view to put content in.
    /// Liquid Glass on macOS 26 and later; elsewhere a blur masked to the
    /// same rounded shape, so neither the corners nor the window shadow
    /// ever show a square edge.
    @discardableResult
    func glass(radius: CGFloat) -> NSView {
        let content = NSView(frame: NSRect(origin: .zero, size: frame.size))
        content.autoresizingMask = [.width, .height]
        if #available(macOS 26.0, *) {
            let g = NSGlassEffectView(frame: NSRect(origin: .zero, size: frame.size))
            g.cornerRadius = radius
            g.autoresizingMask = [.width, .height]
            g.contentView = content
            contentView = g
            glassView = g
            // The glass draws its own soft edge; a window shadow on top of it
            // reads as a dark smear over light backgrounds.
            hasShadow = false
            let frost = FrostView(frame: content.bounds)
            frost.radius = radius
            frost.autoresizingMask = [.width, .height]
            content.addSubview(frost)
            frostView = frost
            applyGlassLevel()
            glassObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                                                   object: nil, queue: .main) { [weak self] _ in
                self?.applyGlassLevel()
            }
        } else {
            let v = NSVisualEffectView(frame: NSRect(origin: .zero, size: frame.size))
            v.material = .hudWindow
            v.blendingMode = .behindWindow
            v.state = .active
            v.maskImage = Self.roundedMask(radius: radius)
            v.autoresizingMask = [.width, .height]
            v.addSubview(content)
            contentView = v
        }
        return content
    }

    /// Where level pop-ups sit across the top (Settings › Feel): the middle,
    /// or the right, under the menu bar's sound icon as macOS does.
    static func popupX(width: CGFloat, on screen: NSScreen) -> CGFloat {
        Prefs.d.string(forKey: Key.popupPlace) == "topRight"
            ? screen.frame.maxX - width - 10
            : (screen.frame.midX - width / 2).rounded()
    }

    private var glassView: NSView?
    private var frostView: FrostView?
    /// Pop-ups match the Mac's own clear glass; the switcher stays readable.
    var isPopup = false
    private var glassObserver: NSObjectProtocol?

    /// How frosted the glass is (Settings › Feel): clear, standard, frosted
    /// or solid. The tint is the window colour, so it follows light and dark.
    func applyGlassLevel() {
        guard #available(macOS 26.0, *), let g = glassView as? NSGlassEffectView else { return }
        let level = Prefs.d.string(forKey: Key.glassLevel) ?? "standard"
        switch level {
        case "frosted": g.style = .regular; frostView?.amount = 0.6
        case "solid": g.style = .regular; frostView?.amount = 0.97
        case "clear": g.style = .clear; frostView?.amount = 0
        // Standard: pop-ups are the Mac's own clear glass; panels the regular glass.
        default: g.style = isPopup ? .clear : .regular; frostView?.amount = 0
        }
        frostView?.edge = level == "frosted" || level == "solid"

    }

    /// A stretchable rounded-rectangle mask: only the corners keep their shape.
    static func roundedMask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let img = NSImage(size: NSSize(width: side, height: side), flipped: false) { r in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        img.resizingMode = .stretch
        return img
    }

    private var hideWork: DispatchWorkItem?

    func show(at origin: NSPoint) {
        hideWork?.cancel()
        let wasVisible = isVisible && alphaValue > 0.5
        if !wasVisible {
            setFrameOrigin(NSPoint(x: origin.x, y: origin.y - 8))
            alphaValue = 0
            orderFrontRegardless()
            invalidateShadow()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().alphaValue = 1
                animator().setFrameOrigin(origin)
            }
        } else {
            setFrameOrigin(origin)
            alphaValue = 1
            ensureOnScreen()
        }
    }

    func hide(after delay: Double) {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.22; self.animator().alphaValue = 0 },
                                                 completionHandler: { if self.alphaValue < 0.01 { self.orderOut(nil) } })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    static func label(_ size: CGFloat, _ weight: NSFont.Weight, alpha: CGFloat = 1, mono: Bool = false) -> NSTextField {
        let l = NSTextField(labelWithString: "")
        l.font = mono ? .monospacedDigitSystemFont(ofSize: size, weight: weight)
            : NSFont(descriptor: NSFont.systemFont(ofSize: size, weight: weight).fontDescriptor.withDesign(.rounded) ?? NSFont.systemFont(ofSize: size).fontDescriptor, size: size)
        l.textColor = NSColor.white.withAlphaComponent(alpha)
        l.lineBreakMode = .byTruncatingTail
        return l
    }
}

// MARK: - Level HUD

final class LevelBar: NSView {
    var value: Float = 0 { didSet { needsDisplay = true } }
    var colors: (NSColor, NSColor) = (.white, .white) { didSet { needsDisplay = true } }
    var dimmed = false { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds
        NSColor.white.withAlphaComponent(0.14).setFill()
        NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
        let w = max(r.height, r.width * CGFloat(min(max(value, 0), 1)))
        guard value > 0.001 else { return }
        let fill = NSRect(x: r.minX, y: r.minY, width: w, height: r.height)
        let path = NSBezierPath(roundedRect: fill, xRadius: r.height / 2, yRadius: r.height / 2)
        if dimmed {
            NSColor.white.withAlphaComponent(0.3).setFill()
            path.fill()
        } else {
            NSGradient(starting: colors.0, ending: colors.1)?.draw(in: path, angle: 0)
        }
        // Small ticks at quarters.
        NSColor.black.withAlphaComponent(0.18).setFill()
        for q in 1...3 {
            let x = r.minX + r.width * CGFloat(q) / 4
            NSRect(x: x - 0.5, y: r.minY + 1.5, width: 1, height: r.height - 3).fill()
        }
    }
}

final class LevelHUD: FloatingPanel {
    private let badge = GradientView()
    private let icon = NSImageView()
    private let titleLabel = FloatingPanel.label(13, .semibold)
    private let subLabel = FloatingPanel.label(11, .medium, alpha: 0.55)
    private let percent = FloatingPanel.label(20, .bold, mono: true)
    private let bar = LevelBar()

    init() {
        super.init(size: NSSize(width: 360, height: 70))
        let bg = glass(radius: 35)
        badge.frame = NSRect(x: 13, y: 13, width: 44, height: 44)
        badge.circle = true
        icon.frame = badge.bounds.insetBy(dx: 9, dy: 9)
        icon.contentTintColor = .white
        icon.symbolConfiguration = .init(pointSize: 18, weight: .semibold)
        badge.addSubview(icon)
        titleLabel.frame = NSRect(x: 70, y: 41, width: 196, height: 18)
        subLabel.frame = NSRect(x: 70, y: 26, width: 196, height: 15)
        bar.frame = NSRect(x: 70, y: 13, width: 200, height: 8)
        percent.frame = NSRect(x: 272, y: 22, width: 74, height: 26)
        percent.alignment = .right
        [badge, titleLabel, subLabel, bar, percent].forEach(bg.addSubview)
    }

    func show(action: EdgeAction, symbol: String, title: String, subtitle sub: String,
              value: Float?, muted: Bool = false, on screen: NSScreen) {
        let c = Theme.colors(action)
        badge.colors = muted ? (.systemGray, .darkGray) : c
        bar.colors = c
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        titleLabel.stringValue = title
        subLabel.stringValue = sub
        if let value {
            bar.value = value
            bar.dimmed = muted
            percent.stringValue = muted ? "Off" : "\(Int((value * 100).rounded()))"
            percent.font = .monospacedDigitSystemFont(ofSize: muted ? 15 : 20, weight: .bold)
        } else {
            bar.value = 0
            percent.stringValue = "—"
        }
        let f = screen.visibleFrame
        let x = f.midX - frame.width / 2
        let y: CGFloat
        switch Prefs.d.string(forKey: Key.hudPosition) {
        case "top": y = f.maxY - frame.height - 24
        case "center": y = f.midY - frame.height / 2 - f.height * 0.18
        default: y = f.minY + 70
        }
        show(at: NSPoint(x: x, y: y))
    }
}

// MARK: - Switch pill

final class SwitchPill: FloatingPanel {
    private let icon = NSImageView()
    private let titleLabel = FloatingPanel.label(13, .semibold)
    private let hintLabel = FloatingPanel.label(11, .medium, alpha: 0.55)
    private let count = FloatingPanel.label(12, .semibold, alpha: 0.6, mono: true)

    init() {
        super.init(size: NSSize(width: 300, height: 52))
        let bg = glass(radius: 26)
        icon.frame = NSRect(x: 10, y: 8, width: 36, height: 36)
        [icon, titleLabel, hintLabel, count].forEach(bg.addSubview)
    }

    func show(_ item: SwitchItem, position: Int?, total: Int?, on screen: NSScreen, hint: String?) {
        icon.image = item.icon
        titleLabel.stringValue = item.title
        hintLabel.stringValue = hint ?? item.subtitle
        count.stringValue = position.map { "\($0)/\(total ?? 0)" } ?? ""
        let textW = min(380, max(titleLabel.intrinsicContentSize.width, hintLabel.intrinsicContentSize.width))
        let countW: CGFloat = count.stringValue.isEmpty ? 0 : 44
        let width = 56 + textW + countW + 20
        setContentSize(NSSize(width: width, height: 52))
        let twoLines = !hintLabel.stringValue.isEmpty
        titleLabel.frame = NSRect(x: 54, y: twoLines ? 25 : 17, width: textW + 4, height: 18)
        hintLabel.frame = NSRect(x: 54, y: 10, width: textW + 4, height: 15)
        hintLabel.isHidden = !twoLines
        count.frame = NSRect(x: width - countW - 14, y: 17, width: countW, height: 18)
        count.alignment = .right
        let f = screen.visibleFrame
        show(at: NSPoint(x: f.midX - width / 2, y: f.minY + 34))
    }
}

// MARK: - Switcher

/// One app in the switcher row: its icon, its name underneath, and a small
/// count of the tabs or windows that open from it.
final class SwitcherCard: NSView {
    static let iconSize: CGFloat = 56
    var icon: NSImage?
    var name = ""
    var count = 0
    var selected = false { didSet { if selected != oldValue { needsDisplay = true } } }

    static func siteColor(_ site: String) -> NSColor {
        var h: UInt32 = 5381
        for c in site.unicodeScalars { h = (h &* 33) &+ c.value }
        return NSColor(hue: CGFloat(h % 360) / 360, saturation: 0.22, brightness: 0.52, alpha: 1)
    }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        let s = Self.iconSize
        let r = NSRect(x: b.midX - s / 2, y: b.maxY - 12 - s, width: s, height: s)
        icon?.draw(in: r)
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: selected ? .semibold : .regular),
            .foregroundColor: selected ? NSColor.labelColor : NSColor.secondaryLabelColor, .paragraphStyle: para]
        (name as NSString).draw(in: NSRect(x: 4, y: 8, width: b.width - 8, height: 15), withAttributes: attrs)
        if count > 1 {
            let label = "\(count)" as NSString
            let la: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .bold),
                                                     .foregroundColor: NSColor.white]
            let sz = label.size(withAttributes: la)
            let d = max(16, sz.width + 8)
            let pill = NSRect(x: r.maxX - d + 4, y: r.maxY - 12, width: d, height: 16)
            NSColor.controlAccentColor.setFill()
            NSBezierPath(roundedRect: pill, xRadius: 8, yRadius: 8).fill()
            label.draw(at: NSPoint(x: pill.midX - sz.width / 2, y: pill.midY - sz.height / 2), withAttributes: la)
        }
    }
}

/// The selection behind the picked app: a softly tinted rounded square with
/// a thin accent edge. While you rest, the edge fills round from the top.
final class SwitcherHighlight: NSView {
    var rest: CGFloat = 0 { didSet { if rest != oldValue { needsDisplay = true } } }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: r, xRadius: 14, yRadius: 14)
        NSColor.controlAccentColor.withAlphaComponent(0.22).setFill()
        path.fill()
        NSColor.controlAccentColor.withAlphaComponent(0.55).setStroke()
        path.lineWidth = 1
        path.stroke()
        guard rest > 0 else { return }
        let ring = NSBezierPath()
        let rr = r.insetBy(dx: 0.5, dy: 0.5), rad: CGFloat = 13.5
        ring.move(to: NSPoint(x: rr.midX, y: rr.maxY))
        ring.appendArc(from: NSPoint(x: rr.maxX, y: rr.maxY), to: NSPoint(x: rr.maxX, y: rr.minY), radius: rad)
        ring.appendArc(from: NSPoint(x: rr.maxX, y: rr.minY), to: NSPoint(x: rr.minX, y: rr.minY), radius: rad)
        ring.appendArc(from: NSPoint(x: rr.minX, y: rr.minY), to: NSPoint(x: rr.minX, y: rr.maxY), radius: rad)
        ring.appendArc(from: NSPoint(x: rr.minX, y: rr.maxY), to: NSPoint(x: rr.midX, y: rr.maxY), radius: rad)
        let length = (rr.width + rr.height) * 2
        ring.setLineDash([length * rest, length * 2], count: 2, phase: 0)
        ring.lineWidth = 2.5
        ring.lineCapStyle = .round
        NSColor.controlAccentColor.setStroke()
        ring.stroke()
    }
}

/// A window or tab in the floating panel above the row: a live picture when
/// there is one, otherwise a calm tile with its name.
final class ThumbView: NSView {
    var item: SwitchItem?
    var image: NSImage? { didSet { needsDisplay = true } }
    var selected = false { didSet { if selected != oldValue { needsDisplay = true } } }
    static let size = NSSize(width: 176, height: 118)

    override func draw(_ dirtyRect: NSRect) {
        guard let item else { return }
        let b = bounds
        let frame = b.insetBy(dx: 3, dy: 3)
        let shape = NSBezierPath(roundedRect: frame, xRadius: 10, yRadius: 10)
        NSColor.labelColor.withAlphaComponent(0.07).setFill()
        shape.fill()
        if let image {
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            let a = image.size.width / max(image.size.height, 1)
            var w = frame.width, h = w / a
            if h > frame.height { h = frame.height; w = h * a }
            image.draw(in: NSRect(x: frame.midX - w / 2, y: frame.midY - h / 2, width: w, height: h))
            NSGraphicsContext.restoreGraphicsState()
        } else {
            let tile = NSRect(x: frame.midX - 20, y: frame.midY - 2, width: 40, height: 40)
            if let site = item.site {
                NSColor.labelColor.withAlphaComponent(0.1).setFill()
                NSBezierPath(roundedRect: tile, xRadius: 10, yRadius: 10).fill()
                let letter = String(site.first ?? "•").uppercased() as NSString
                let la: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 18, weight: .semibold),
                                                         .foregroundColor: NSColor.labelColor.withAlphaComponent(0.8)]
                let sz = letter.size(withAttributes: la)
                letter.draw(at: NSPoint(x: tile.midX - sz.width / 2, y: tile.midY - sz.height / 2), withAttributes: la)
            } else {
                item.icon.draw(in: tile)
            }
            let para = NSMutableParagraphStyle()
            para.alignment = .center
            para.lineBreakMode = .byTruncatingTail
            let ta: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10.5, weight: .regular),
                                                     .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: para]
            (item.title as NSString).draw(in: NSRect(x: frame.minX + 8, y: frame.minY + 10, width: frame.width - 16, height: 28), withAttributes: ta)
        }
        if selected {
            let ring = NSBezierPath(roundedRect: b.insetBy(dx: 1.5, dy: 1.5), xRadius: 12, yRadius: 12)
            ring.lineWidth = 2.5
            NSColor.controlAccentColor.setStroke()
            ring.stroke()
        }
    }
}

/// The floating glass window above the row with the picked app's windows or tabs.
final class SwitcherWindowsPanel: FloatingPanel {
    private let content: NSView
    private let header = NSTextField(labelWithString: "")
    private let counter = NSTextField(labelWithString: "")
    private let headerIcon = NSImageView()
    private var thumbs: [ThumbView] = []
    func clearSelection() { thumbs.forEach { $0.selected = false } }
    private let maxShown = 5
    var demoImage: NSImage?

    init() {
        content = NSView()
        super.init(size: NSSize(width: 400, height: 170), dark: false)
        let body = glass(radius: 20)
        header.font = .systemFont(ofSize: 12, weight: .semibold)
        header.textColor = .labelColor
        header.lineBreakMode = .byTruncatingTail
        counter.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        counter.textColor = .secondaryLabelColor
        counter.alignment = .right
        [headerIcon, header, counter, content].forEach(body.addSubview)
    }

    /// `children` are the app's tabs or windows; `selected` is the picked one (or nil: none yet).
    func present(app: SwitchItem, children: [SwitchItem], selected: Int?, anchorX: CGFloat, above rowFrame: NSRect, on screen: NSScreen) {
        let pad: CGFloat = 12, gap: CGFloat = 8
        // Show a window of up to `maxShown` around the pick.
        let sel = selected ?? 0
        let start = max(0, min(sel - maxShown / 2, children.count - maxShown))
        let shown = Array(children.indices.dropFirst(start).prefix(maxShown))
        let tw = ThumbView.size.width, th = ThumbView.size.height
        let width = pad * 2 + CGFloat(shown.count) * tw + CGFloat(max(0, shown.count - 1)) * gap
        let height = pad + th + 30 + 4
        setContentSize(NSSize(width: width, height: height))
        headerIcon.image = app.icon
        headerIcon.frame = NSRect(x: pad + 2, y: height - 26, width: 16, height: 16)
        header.stringValue = app.title
        header.frame = NSRect(x: pad + 24, y: height - 27, width: width - pad * 2 - 70, height: 17)
        counter.stringValue = "\(sel + 1) of \(children.count)"
        counter.isHidden = selected == nil
        counter.frame = NSRect(x: width - pad - 70, y: height - 27, width: 70, height: 16)
        thumbs.forEach { $0.removeFromSuperview() }
        content.frame = NSRect(x: pad, y: pad, width: width - pad * 2, height: th)
        thumbs = shown.enumerated().map { k, i in
            let t = ThumbView(frame: NSRect(x: CGFloat(k) * (tw + gap), y: 0, width: tw, height: th))
            t.item = children[i]
            t.selected = i == selected
            if let demo = demoImage, children[i].windowID != nil { t.image = demo }
            else if let id = children[i].windowID {
                t.image = WindowPreview.shared.image(for: id) { [weak t] img in t?.image = img }
            }
            content.addSubview(t)
            return t
        }
        let f = screen.visibleFrame
        let x = min(max(anchorX - width / 2, f.minX + 8), f.maxX - width - 8)
        show(at: NSPoint(x: x.rounded(), y: (rowFrame.maxY + 10).rounded()))
    }
}

/// The switcher: a glass row of apps with their names; the picked app gets a
/// tinted highlight. Resting on an app opens a separate glass window above it
/// with its windows or tabs, and sliding on moves through them.
final class SwitcherPanel: FloatingPanel {
    private let clip = NSView()
    private let strip = NSView()
    private let highlight = SwitcherHighlight()
    private var cards: [SwitcherCard] = []
    private var items: [SwitchItem] = []
    /// For each visible item: its row card, and (for a tab/window) its index among the open children.
    private var rowOf: [Int] = []
    private var childOf: [Int?] = []
    private var rowItems: [SwitchItem] = []
    private var children: [SwitchItem] = []
    private let cell: CGFloat = 84, pad: CGFloat = 14
    private var width: CGFloat = 600
    private var onScreen: NSScreen?
    let windowsPanel = SwitcherWindowsPanel()
    /// No card or tab highlighted (for pictures where the highlight is drawn separately).
    func clearSelection() { cards.forEach { $0.selected = false }; highlight.isHidden = true; windowsPanel.clearSelection() }
    var forcePreview = false
    var demoPreview: NSImage? { didSet { windowsPanel.demoImage = demoPreview } }

    init() {
        super.init(size: NSSize(width: 600, height: 104), dark: false)
        let bg = glass(radius: 24)
        clip.wantsLayer = true
        clip.layer?.masksToBounds = true
        strip.wantsLayer = true
        clip.addSubview(strip)
        strip.addSubview(highlight)
        bg.addSubview(clip)
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func setRest(_ v: CGFloat) { highlight.rest = v }

    private func isChild(_ item: SwitchItem) -> Bool {
        item.site != nil || item.groupLabel.hasSuffix(" tabs") || item.groupLabel.hasSuffix(" windows")
    }

    func present(items: [SwitchItem], selected: Int, on screen: NSScreen, footer text: String) {
        highlight.isHidden = false
        self.items = items
        self.onScreen = screen
        rowItems = []; children = []; rowOf = []; childOf = []
        for item in items {
            if isChild(item) && !rowItems.isEmpty {
                rowOf.append(rowItems.count - 1); childOf.append(children.count); children.append(item)
            } else {
                rowItems.append(item); rowOf.append(rowItems.count - 1); childOf.append(nil)
            }
        }
        cards.forEach { $0.removeFromSuperview() }
        cards = rowItems.enumerated().map { i, item in
            let c = SwitcherCard(frame: NSRect(x: CGFloat(i) * cell, y: 0, width: cell, height: 92))
            c.icon = item.icon
            c.name = item.groupLabel.isEmpty || isChild(item) ? item.title : item.groupLabel
            c.count = item.expandable
            strip.addSubview(c, positioned: .above, relativeTo: highlight)
            return c
        }
        let content = CGFloat(rowItems.count) * cell
        width = min(content + pad * 2, min(screen.visibleFrame.width * 0.9, 1200))
        let height: CGFloat = 92 + 12
        setContentSize(NSSize(width: width, height: height))
        clip.frame = NSRect(x: 0, y: 6, width: width, height: 92)
        strip.frame = NSRect(x: 0, y: 0, width: max(content, width), height: 92)
        if content + pad * 2 > width {
            let fade = CAGradientLayer()
            fade.frame = clip.bounds
            fade.startPoint = CGPoint(x: 0, y: 0.5)
            fade.endPoint = CGPoint(x: 1, y: 0.5)
            fade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
            fade.locations = [0, 0.05, 0.95, 1]
            clip.layer?.mask = fade
        } else {
            clip.layer?.mask = nil
        }
        let f = screen.visibleFrame
        show(at: NSPoint(x: (f.midX - width / 2).rounded(), y: (f.midY - height / 2 - f.height * 0.06).rounded()))
        place(selected: selected, animated: false)
    }

    func select(_ i: Int) { place(selected: i, animated: true) }

    private func place(selected: Int, animated: Bool) {
        guard items.indices.contains(selected), !rowItems.isEmpty else { return }
        let row = rowOf[selected]
        highlight.rest = 0
        for (i, c) in cards.enumerated() { c.selected = i == row }
        let contentW = CGFloat(rowItems.count) * cell
        let offset: CGFloat = contentW + pad * 2 <= width
            ? -(width - contentW) / 2
            : min(max(CGFloat(row) * cell + cell / 2 - width / 2, -pad), contentW - width + pad)
        let hl = NSRect(x: CGFloat(row) * cell + 3, y: 2, width: cell - 6, height: 88)
        let animate = animated && !reduceMotion
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = animate ? 0.18 : 0
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.9, 0.3, 1)
            ctx.allowsImplicitAnimation = true
            (animate ? strip.animator() : strip).frame.origin.x = -offset
            (animate ? highlight.animator() : highlight).frame = hl
        }
        // The floating window: shown while the picked app is opened (its children listed).
        let opened = !children.isEmpty && (childOf[selected] != nil || (selected + 1 < items.count && childOf[selected + 1] != nil))
        if opened, let screen = onScreen {
            let anchor = frame.minX - offset + CGFloat(row) * cell + cell / 2
            windowsPanel.present(app: rowItems[row], children: children, selected: childOf[selected],
                                 anchorX: anchor, above: frame, on: screen)
        } else if windowsPanel.isVisible {
            windowsPanel.hide(after: 0)
        }
    }

    func dismiss() {
        hide(after: 0)
        windowsPanel.hide(after: 0)
    }
}

// MARK: - Edge zone preview

class ZonePreviewView: NSView {
    var edgeWidth: Float = 0.08
    var sideExtent: SideExtent = .full
    var actions: [Edge: EdgeAction] = [:]
    var corners: Set<Corner> = []
    var active: Edge?
    var touches: [Touch] = [] { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let pad = bounds.insetBy(dx: 22, dy: 22)
        let outline = NSBezierPath(roundedRect: pad, xRadius: 16, yRadius: 16)
        // Calm and in step with the system: one accent colour, light or dark.
        NSColor.labelColor.withAlphaComponent(0.05).setFill()
        outline.fill()
        NSGraphicsContext.saveGraphicsState()
        outline.addClip()

        let w = CGFloat(edgeWidth) * pad.width
        let h = CGFloat(edgeWidth * 1.4) * pad.height
        let sideH: CGFloat = sideExtent == .full ? pad.height : sideExtent == .lowerHalf ? pad.height * 0.5 : pad.height * 0.25
        let rects: [Edge: NSRect] = [
            .left: NSRect(x: pad.minX, y: pad.minY, width: w, height: sideH),
            .right: NSRect(x: pad.maxX - w, y: pad.minY, width: w, height: sideH),
            .top: NSRect(x: pad.minX, y: pad.maxY - h, width: pad.width, height: h),
            .bottom: NSRect(x: pad.minX, y: pad.minY, width: pad.width, height: h),
        ]
        for edge in Edge.allCases {
            guard let r = rects[edge], let a = actions[edge], a != .none else { continue }
            _ = a
            NSColor.controlAccentColor.withAlphaComponent(edge == active ? 0.55 : 0.18).setFill()
            r.fill()
        }
        let cw = max(CGFloat(edgeWidth) * 1.6, 0.10) * pad.width
        let ch = max(CGFloat(edgeWidth * 1.4) * 1.6, 0.14) * pad.height
        for c in corners {
            let r: NSRect
            switch c {
            case .topLeft: r = NSRect(x: pad.minX, y: pad.maxY - ch, width: cw, height: ch)
            case .topRight: r = NSRect(x: pad.maxX - cw, y: pad.maxY - ch, width: cw, height: ch)
            case .bottomLeft: r = NSRect(x: pad.minX, y: pad.minY, width: cw, height: ch)
            case .bottomRight: r = NSRect(x: pad.maxX - cw, y: pad.minY, width: cw, height: ch)
            }
            let p = NSBezierPath(roundedRect: r.insetBy(dx: 3, dy: 3), xRadius: 6, yRadius: 6)
            NSColor.secondaryLabelColor.setStroke()
            p.setLineDash([3, 3], count: 2, phase: 0)
            p.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        NSColor.labelColor.withAlphaComponent(0.12).setStroke()
        outline.lineWidth = 1
        outline.stroke()

        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .medium),
                                                     .foregroundColor: NSColor.secondaryLabelColor]
        for (edge, a) in actions where a != .none {
            let s = a.label as NSString
            let size = s.size(withAttributes: attrs)
            let p: NSPoint
            switch edge {
            case .left: p = NSPoint(x: pad.minX + w + 8, y: pad.minY + sideH / 2 - size.height / 2)
            case .right: p = NSPoint(x: pad.maxX - w - 8 - size.width, y: pad.minY + sideH / 2 - size.height / 2)
            case .top: p = NSPoint(x: pad.midX - size.width / 2, y: pad.maxY - h - size.height - 6)
            case .bottom: p = NSPoint(x: pad.midX - size.width / 2, y: pad.minY + h + 6)
            }
            s.draw(at: p, withAttributes: attrs)
        }

        for t in touches where t.isTouching {
            let c = NSPoint(x: pad.minX + CGFloat(t.x) * pad.width, y: pad.minY + CGFloat(t.y) * pad.height)
            NSColor.controlAccentColor.withAlphaComponent(0.25).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - 16, y: c.y - 16, width: 32, height: 32)).fill()
            NSColor.controlAccentColor.setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - 8, y: c.y - 8, width: 16, height: 16)).fill()
        }
    }
}

/// Live zone views shown inside TrackEdge's own windows (Settings and the
/// setup guide). Touches are drawn only while one of them is on screen.
enum LiveZones {
    static let views = NSHashTable<ZonePreviewView>.weakObjects()
    private static let lock = NSLock()
    private static var _watching = false
    /// Read on the touch thread.
    static var watching: Bool { lock.withLock { _watching } }

    static func register(_ v: ZonePreviewView) { views.add(v); refresh() }
    static func unregister(_ v: ZonePreviewView) { views.remove(v); refresh() }
    static func refresh() {
        let on = views.allObjects.contains { $0.window?.isVisible == true || $0.window == nil }
        lock.withLock { _watching = on && views.count > 0 }
    }
}

final class LiveZoneHost: ZonePreviewView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { LiveZones.register(self) } else { LiveZones.unregister(self) }
        configure()
    }

    /// Draws the current settings even before the first touch.
    func configure() {
        edgeWidth = Prefs.float(Key.edgeWidth)
        sideExtent = Prefs.sideExtent
        actions = Dictionary(uniqueKeysWithValues: Edge.allCases.map { ($0, Prefs.action($0)) })
        corners = Set(Corner.allCases.filter { Prefs.cornerAction($0) != .none })
        needsDisplay = true
    }
}

// MARK: - Mac-style level pop-up

/// Looks and moves like the volume and brightness pop-up of macOS 26 and
/// later: a glass card under the menu bar at the top right, a thick white
/// slider with its symbol inside, and a fill that glides to the new level.
final class MacLevelBar: NSView {
    var symbol: String = "speaker.wave.2.fill" { didSet { needsDisplay = true } }
    var dimmed = false { didSet { needsDisplay = true } }
    private(set) var shown: CGFloat = 0
    private var target: CGFloat = 0
    private var timer: Timer?

    func set(_ v: Float, animated: Bool) {
        target = CGFloat(min(max(v, 0), 1))
        // Under a moving finger the fill follows at once; only big jumps
        // (mute, a double-tap) glide.
        guard animated, abs(target - shown) > 0.15 else {
            timer?.invalidate(); timer = nil
            shown = target; needsDisplay = true; displayIfNeeded(); return
        }
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            self.shown += (self.target - self.shown) * 0.4
            if abs(self.target - self.shown) < 0.002 { self.shown = self.target; t.invalidate(); self.timer = nil }
            self.needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds
        let track = NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2)
        NSColor.labelColor.withAlphaComponent(0.12).setFill()
        track.fill()
        let w = r.height + (r.width - r.height) * shown
        let fill = NSBezierPath(roundedRect: NSRect(x: r.minX, y: r.minY, width: w, height: r.height),
                                xRadius: r.height / 2, yRadius: r.height / 2)
        (dimmed ? NSColor.white.withAlphaComponent(0.55) : NSColor.white).setFill()
        fill.fill()
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: r.height * 0.5, weight: .semibold)) {
            let tinted = NSImage(size: img.size, flipped: false) { rect in
                img.draw(in: rect)
                NSColor(white: 0.32, alpha: 1).set()
                rect.fill(using: .sourceAtop)
                return true
            }
            let s = tinted.size
            tinted.draw(in: NSRect(x: r.minX + (r.height - s.width) / 2 + 3, y: r.midY - s.height / 2,
                                   width: s.width, height: s.height))
        }
    }
}

final class MacHUD: FloatingPanel {
    private let titleLabel = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let bar = MacLevelBar()
    private var lastTitle = ""

    init() {
        super.init(size: NSSize(width: 300, height: 76), dark: false)
        let bg = glass(radius: 22)
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.frame = NSRect(x: 16, y: 46, width: 120, height: 18)
        detail.font = .systemFont(ofSize: 11, weight: .regular)
        detail.textColor = .secondaryLabelColor
        detail.alignment = .right
        detail.lineBreakMode = .byTruncatingHead
        detail.frame = NSRect(x: 130, y: 47, width: 154, height: 15)
        bar.frame = NSRect(x: 14, y: 12, width: 272, height: 26)
        [titleLabel, detail, bar].forEach(bg.addSubview)
    }

    func show(kind: EdgeAction, title: String, detail text: String, value: Float?, muted: Bool, on screen: NSScreen) {
        let fresh = !isVisible || alphaValue < 0.5 || title != lastTitle
        lastTitle = title
        titleLabel.stringValue = title
        detail.stringValue = text
        let v = value ?? 0
        bar.dimmed = muted || value == nil
        bar.symbol = Self.symbol(kind, v, muted: muted)
        bar.set(muted ? 0 : v, animated: !fresh)
        let f = screen.visibleFrame
        show(at: NSPoint(x: f.maxX - frame.width - 10, y: f.maxY - frame.height - 8))
    }

    static func symbol(_ kind: EdgeAction, _ v: Float, muted: Bool) -> String {
        switch kind {
        case .volume:
            if muted || v < 0.005 { return "speaker.slash.fill" }
            return v < 0.33 ? "speaker.wave.1.fill" : v < 0.66 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        case .brightness: return v < 0.4 ? "sun.min.fill" : "sun.max.fill"
        case .backlight: return v < 0.01 ? "light.min" : "light.max"
        case .media: return "play.fill"
        default: return kind.symbol
        }
    }
}

/// Picks the pop-up style from settings: the Mac's own look, or TrackEdge's.
final class HUDHost {
    let mac = MacHUD()
    let classic = LevelHUD()

    private var useMac: Bool { Prefs.d.string(forKey: Key.hudStyle) != "trackedge" }

    func show(action: EdgeAction, symbol: String, title: String, subtitle: String,
              value: Float?, muted: Bool = false, on screen: NSScreen) {
        if useMac && (action.isLevel || action == .media) {
            classic.hide(after: 0)
            mac.show(kind: action, title: title, detail: subtitle, value: value, muted: muted, on: screen)
        } else {
            mac.hide(after: 0)
            classic.show(action: action, symbol: symbol, title: title, subtitle: subtitle, value: value, muted: muted, on: screen)
        }
    }

    func hide(after delay: Double) {
        mac.hide(after: delay)
        classic.hide(after: delay)
    }
}

// MARK: - The Mac's capsule pop-up

/// A faithful copy of macOS's own volume/brightness capsule (measured from
/// the real one: 305 × 65 pt, centred just under the menu bar, an icon and 16
/// segments). Used only where macOS can't show its own: brightness on
/// external screens, or when another app holds the brightness keys.
final class MacCapsuleHUD: FloatingPanel {
    private let body = CapsuleBody()
    private var hideWork: DispatchWorkItem?

    /// glass: the same capsule made of Liquid Glass (light and dark);
    /// otherwise the Mac's solid one.
    init(glass: Bool = false) {
        super.init(size: NSSize(width: 305, height: 65), dark: false)
        hasShadow = true
        body.glass = glass
        if glass {
            isPopup = true
            let content = self.glass(radius: 32.5)
            body.frame = content.bounds
            body.autoresizingMask = [.width, .height]
            content.addSubview(body)
        } else {
            body.frame = NSRect(x: 0, y: 0, width: 305, height: 65)
            body.autoresizingMask = [.width, .height]
            contentView = body
        }
    }

    func show(symbol: String, level: Double, on screen: NSScreen) {
        body.symbol = symbol
        body.level = CGFloat(max(0, min(1, level)))
        body.needsDisplay = true
        let menuBar = max(screen.frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness)
        let x = FloatingPanel.popupX(width: 305, on: screen)
        let origin = NSPoint(x: x, y: screen.frame.maxY - menuBar - 9 - 65)
        hideWork?.cancel()
        if !isVisible || frame.origin != origin {
            setFrameOrigin(origin)
            alphaValue = 0
            orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.12; animator().alphaValue = 1 }
        } else {
            alphaValue = 1
            ensureOnScreen()
        }
        let w = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; self?.animator().alphaValue = 0 }) {
                // Shown again during the fade: stay up.
                if let self, self.alphaValue < 0.01 { self.orderOut(nil) }
            }
        }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: w)
    }
}

private final class CapsuleBody: NSView {
    var symbol = "sun.max.fill"
    var level: CGFloat = 0
    var glass = false

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let b = bounds
        if !glass {
            let capsule = NSBezierPath(roundedRect: b, xRadius: b.height / 2, yRadius: b.height / 2)
            (dark ? NSColor(white: 0.118, alpha: 1) : NSColor(white: 0.965, alpha: 1)).setFill()
            capsule.fill()
            NSColor(white: dark ? 1 : 0, alpha: 0.12).setStroke()
            let edge = NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: b.height / 2 - 0.5, yRadius: b.height / 2 - 0.5)
            edge.lineWidth = 1
            edge.stroke()
        }
        let ink = dark ? NSColor.white : NSColor.black
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 26, weight: .regular).applying(.init(paletteColors: [ink]))) {
            let s = img.size
            img.draw(in: NSRect(x: 36.5 - s.width / 2, y: b.midY - s.height / 2, width: s.width, height: s.height))
        }
        // 16 segments, filled to the level (the last one partly).
        let x0: CGFloat = 61.5, total: CGFloat = 210, n = 16, gapW: CGFloat = 1.75
        let segW = (total - gapW * CGFloat(n - 1)) / CGFloat(n)
        let filled = level * CGFloat(n)
        for i in 0..<n {
            let r = NSRect(x: x0 + CGFloat(i) * (segW + gapW), y: b.midY - 2, width: segW, height: 4)
            ink.withAlphaComponent(0.22).setFill()
            NSBezierPath(roundedRect: r, xRadius: 1, yRadius: 1).fill()
            let part = max(0, min(1, filled - CGFloat(i)))
            if part > 0 {
                ink.setFill()
                NSBezierPath(roundedRect: NSRect(x: r.minX, y: r.minY, width: r.width * part, height: r.height), xRadius: 1, yRadius: 1).fill()
            }
        }
    }
}

// MARK: - Glass module pop-up

/// The level pop-up in the manner of a Control Center module: Liquid Glass,
/// a title, and a thin slider between a small and a large icon. Follows
/// light and dark. Shown top centre on the screen it is about.
final class GlassModuleHUD: FloatingPanel {
    static let size = NSSize(width: 320, height: 86)
    private let body = ModuleBody()
    private var hideWork: DispatchWorkItem?

    init() {
        super.init(size: Self.size, dark: false)
        isPopup = true
        let content = glass(radius: 24)
        body.frame = content.bounds
        body.autoresizingMask = [.width, .height]
        content.addSubview(body)
    }

    func show(title: String, low: String, high: String, level: Double, dimmed: Bool = false, on screen: NSScreen) {
        body.title = title; body.low = low; body.high = high
        body.level = CGFloat(max(0, min(1, level))); body.dimmed = dimmed
        body.needsDisplay = true
        let menuBar = max(screen.frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness)
        let origin = NSPoint(x: FloatingPanel.popupX(width: Self.size.width, on: screen),
                             y: screen.frame.maxY - menuBar - 9 - Self.size.height)
        hideWork?.cancel()
        if !isVisible || frame.origin != origin {
            setFrameOrigin(origin)
            alphaValue = 0
            orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.12; animator().alphaValue = 1 }
        } else {
            alphaValue = 1
            ensureOnScreen()
        }
        let w = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; self?.animator().alphaValue = 0 }) {
                // Shown again during the fade: stay up.
                if let self, self.alphaValue < 0.01 { self.orderOut(nil) }
            }
        }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: w)
    }
}

private final class ModuleBody: NSView {
    var title = "Display", low = "sun.min.fill", high = "sun.max.fill"
    var level: CGFloat = 0.5
    var dimmed = false

    override var isFlipped: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        let ink = NSColor.labelColor
        (title as NSString).draw(at: NSPoint(x: 18, y: b.maxY - 16 - 17),
                                 withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: ink])
        let rowY: CGFloat = 24
        func icon(_ name: String, size: CGFloat, centerX: CGFloat) {
            guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: size, weight: .medium).applying(.init(paletteColors: [NSColor.secondaryLabelColor]))) else { return }
            let s = img.size
            img.draw(in: NSRect(x: centerX - s.width / 2, y: rowY - s.height / 2, width: s.width, height: s.height))
        }
        icon(low, size: 12, centerX: 28)
        icon(high, size: 17, centerX: b.maxX - 30)
        let track = NSRect(x: 46, y: rowY - 2.5, width: b.width - 46 - 54, height: 5)
        ink.withAlphaComponent(0.14).setFill()
        NSBezierPath(roundedRect: track, xRadius: 2.5, yRadius: 2.5).fill()
        let fill = NSRect(x: track.minX, y: track.minY, width: max(track.height, track.width * level), height: track.height)
        if level > 0 {
            ink.withAlphaComponent(dimmed ? 0.35 : 0.9).setFill()
            NSBezierPath(roundedRect: fill, xRadius: 2.5, yRadius: 2.5).fill()
        }
    }
}


/// A layer of the window colour under a glass panel's content: how frosted
/// it looks. Redrawn when light or dark changes.
final class FrostView: NSView {
    var radius: CGFloat = 20
    var amount: CGFloat = 0 { didSet { needsDisplay = true } }
    var edge = false { didSet { needsDisplay = true } }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.withAlphaComponent(amount).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        // A hairline edge when frosted, so the panel holds its shape over white.
        guard edge else { return }
        let rim = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5)
        rim.lineWidth = 1
        NSColor.labelColor.withAlphaComponent(0.10).setStroke()
        rim.stroke()
    }
}


// MARK: - Preview of the chosen level pop-up (Setup Guide and Settings)

enum PopupPreview {
    private static var capsules: [Bool: MacCapsuleHUD] = [:]
    private static var module: GlassModuleHUD?
    private static var classic: LevelHUD?

    /// Shows the chosen pop-up style once, as a slide on the volume edge would.
    static func show() {
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let level = Double(Volume.level ?? 0.5)
        switch Prefs.d.string(forKey: Key.hudStyle) ?? "glassCapsule" {
        case "glass":
            if module == nil { module = GlassModuleHUD() }
            module?.show(title: "Sound", low: "speaker.fill", high: "speaker.wave.3.fill", level: level, on: screen)
        case "trackedge":
            if classic == nil { classic = LevelHUD() }
            classic?.show(action: .volume, symbol: "speaker.wave.2.fill", title: "Volume", subtitle: "", value: Float(level), on: screen)
        case let style:
            let glass = style != "mac"
            if capsules[glass] == nil { capsules[glass] = MacCapsuleHUD(glass: glass) }
            capsules[glass]?.show(symbol: "speaker.wave.2.fill", level: level, on: screen)
        }
    }
}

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

final class SwitcherCard: NSView {
    static let iconSize: CGFloat = 72
    var icon: NSImage?
    var appIcon: NSImage?
    var site: String? { didSet { needsDisplay = true } }
    /// Tabs or windows that open from this app; a small quiet count.
    var count = 0 { didSet { needsDisplay = true } }
    /// A tab or window shown under its app (drawn a little smaller).
    var isChild = false

    override var isFlipped: Bool { false }

    /// Kept for anything that still wants a stable per-site hue (unused by the strip).
    static func siteColor(_ site: String) -> NSColor {
        var h: UInt32 = 5381
        for c in site.unicodeScalars { h = (h &* 33) &+ c.value }
        return NSColor(hue: CGFloat(h % 360) / 360, saturation: 0.22, brightness: 0.52, alpha: 1)
    }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        let size = isChild ? Self.iconSize * 0.82 : Self.iconSize
        let r = NSRect(x: b.midX - size / 2, y: b.midY - size / 2, width: size, height: size)
        if let site {
            // A browser tab: a quiet tile with the site's initial and the browser's badge.
            let tile = NSBezierPath(roundedRect: r.insetBy(dx: 4, dy: 4), xRadius: 14, yRadius: 14)
            NSColor.labelColor.withAlphaComponent(0.10).setFill()
            tile.fill()
            NSColor.labelColor.withAlphaComponent(0.10).setStroke()
            tile.lineWidth = 1
            tile.stroke()
            let letter = String(site.first ?? "•").uppercased() as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size * 0.36, weight: .semibold),
                                                        .foregroundColor: NSColor.labelColor.withAlphaComponent(0.8)]
            let sz = letter.size(withAttributes: attrs)
            letter.draw(at: NSPoint(x: r.midX - sz.width / 2, y: r.midY - sz.height / 2), withAttributes: attrs)
            appIcon?.draw(in: NSRect(x: r.maxX - 24, y: r.minY - 2, width: 26, height: 26))
        } else {
            icon?.draw(in: r)
        }
        if count > 1 {
            let label = "\(count)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold),
                                                        .foregroundColor: NSColor.secondaryLabelColor]
            let sz = label.size(withAttributes: attrs)
            let pill = NSRect(x: r.maxX - 12, y: r.maxY - 12, width: max(18, sz.width + 10), height: 17)
            NSColor.windowBackgroundColor.withAlphaComponent(0.9).setFill()
            NSBezierPath(roundedRect: pill, xRadius: 8.5, yRadius: 8.5).fill()
            NSColor.separatorColor.setStroke()
            NSBezierPath(roundedRect: pill.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8).stroke()
            label.draw(at: NSPoint(x: pill.midX - sz.width / 2, y: pill.midY - sz.height / 2), withAttributes: attrs)
        }
    }
}

/// The soft rounded square behind the picked item, like the Mac's own ⌘Tab.
/// While you rest on an app it also draws the thin ring that fills up.
final class SwitcherHighlight: NSView {
    var rest: CGFloat = 0 { didSet { if rest != oldValue { needsDisplay = true } } }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: r, xRadius: 16, yRadius: 16)
        NSColor.labelColor.withAlphaComponent(0.13).setFill()
        path.fill()
        guard rest > 0 else { return }
        // Starts at top-centre and runs clockwise.
        let ring = NSBezierPath()
        let rr = r.insetBy(dx: 0.75, dy: 0.75), rad: CGFloat = 15.25
        ring.move(to: NSPoint(x: rr.midX, y: rr.maxY))
        ring.appendArc(from: NSPoint(x: rr.maxX, y: rr.maxY), to: NSPoint(x: rr.maxX, y: rr.minY), radius: rad)
        ring.appendArc(from: NSPoint(x: rr.maxX, y: rr.minY), to: NSPoint(x: rr.minX, y: rr.minY), radius: rad)
        ring.appendArc(from: NSPoint(x: rr.minX, y: rr.minY), to: NSPoint(x: rr.minX, y: rr.maxY), radius: rad)
        ring.appendArc(from: NSPoint(x: rr.minX, y: rr.maxY), to: NSPoint(x: rr.midX, y: rr.maxY), radius: rad)
        let length = (rr.width + rr.height) * 2
        ring.setLineDash([length * rest, length * 2], count: 2, phase: 0)
        ring.lineWidth = 2
        ring.lineCapStyle = .round
        NSColor.controlAccentColor.setStroke()
        ring.stroke()
    }
}

/// The switcher, in the Mac's own ⌘Tab manner: one row of app icons on glass,
/// a soft highlight that glides to the pick, and its name underneath. Resting
/// on an app opens its tabs or windows right after it, set off by hairlines.
final class SwitcherPanel: FloatingPanel {
    private let clip = NSView()
    private let strip = NSView()
    private let highlight = SwitcherHighlight()
    private var cards: [SwitcherCard] = []
    private var dividers: [NSView] = []
    private var items: [SwitchItem] = []
    private let name = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let cell: CGFloat = 96, gap: CGFloat = 4, groupGap: CGFloat = 14, pad: CGFloat = 18
    private var width: CGFloat = 600
    private var xs: [CGFloat] = []
    private let preview = NSImageView()
    private let previewTile = PreviewTile()
    private var previewH: CGFloat { WindowPreview.shared.enabled || forcePreview ? 200 : 0 }
    var forcePreview = false
    var demoPreview: NSImage?
    private var selectedIndex = 0
    private var rowY: CGFloat { 52 }

    init() {
        super.init(size: NSSize(width: 600, height: 170), dark: false)
        let bg = glass(radius: 26)
        clip.wantsLayer = true
        clip.layer?.masksToBounds = true
        strip.wantsLayer = true
        clip.addSubview(strip)
        strip.addSubview(highlight)
        for l in [name, detail] {
            l.alignment = .center
            l.lineBreakMode = .byTruncatingTail
            l.maximumNumberOfLines = 1
        }
        name.font = .systemFont(ofSize: 13, weight: .medium)
        name.textColor = .labelColor
        detail.font = .systemFont(ofSize: 11, weight: .regular)
        detail.textColor = .secondaryLabelColor
        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.wantsLayer = true
        preview.layer?.cornerRadius = 12
        preview.layer?.masksToBounds = true
        [clip, name, detail, preview, previewTile].forEach(bg.addSubview)
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// The rest heads-up on the picked app (0 hides it).
    func setRest(_ v: CGFloat) { highlight.rest = v }

    func present(items: [SwitchItem], selected: Int, on screen: NSScreen, footer text: String) {
        self.items = items
        cards.forEach { $0.removeFromSuperview() }
        dividers.forEach { $0.removeFromSuperview() }
        dividers = []
        // Lay the row out: tabs and windows that opened from an app sit between hairlines.
        xs = []
        var x: CGFloat = 0
        func divider(at dx: CGFloat) {
            let d = NSView(frame: NSRect(x: dx, y: 18, width: 1, height: cell - 36))
            d.wantsLayer = true
            d.layer?.backgroundColor = NSColor.separatorColor.cgColor
            strip.addSubview(d)
            dividers.append(d)
        }
        cards = items.enumerated().map { i, item in
            if i > 0, item.group != items[i - 1].group {
                x += groupGap
                let opens = cards_isChild(item) || cards_isChild(items[i - 1])
                if opens { divider(at: x - groupGap / 2) }
            }
            xs.append(x)
            let c = SwitcherCard(frame: NSRect(x: x, y: 0, width: cell, height: cell))
            c.icon = item.icon
            c.appIcon = item.icon
            c.site = item.site
            c.count = item.expandable
            c.isChild = cards_isChild(item)
            strip.addSubview(c, positioned: .above, relativeTo: highlight)
            x += cell + gap
            return c
        }
        let content = max(x - gap, cell)
        let maxW = min(screen.visibleFrame.width * 0.86, 1100)
        width = min(max(content + pad * 2, previewH > 0 ? 440 : 260), maxW)
        let height = rowY + cell + 16 + (previewH > 0 ? previewH + 12 : 0)
        setContentSize(NSSize(width: width, height: height))
        clip.frame = NSRect(x: 0, y: rowY, width: width, height: cell)
        strip.frame = NSRect(x: 0, y: 0, width: max(content, width), height: cell)
        if content + pad * 2 > width {
            let fade = CAGradientLayer()
            fade.frame = clip.bounds
            fade.startPoint = CGPoint(x: 0, y: 0.5)
            fade.endPoint = CGPoint(x: 1, y: 0.5)
            fade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
            fade.locations = [0, 0.06, 0.94, 1]
            clip.layer?.mask = fade
        } else {
            clip.layer?.mask = nil
        }
        name.frame = NSRect(x: pad, y: 28, width: width - pad * 2, height: 18)
        detail.frame = NSRect(x: pad, y: 12, width: width - pad * 2, height: 15)
        place(selected: selected, animated: false)
        let f = screen.visibleFrame
        show(at: NSPoint(x: f.midX - width / 2, y: f.midY - height / 2 + f.height * 0.06))
    }

    /// A tab, or a window listed under its app.
    private func cards_isChild(_ item: SwitchItem) -> Bool {
        item.site != nil || (item.groupLabel.hasSuffix(" tabs") || item.groupLabel.hasSuffix(" windows"))
    }

    func select(_ i: Int) { place(selected: i, animated: true) }

    private func place(selected: Int, animated: Bool) {
        guard items.indices.contains(selected) else { return }
        let item = items[selected]
        selectedIndex = selected
        highlight.rest = 0
        name.stringValue = item.title
        let sub = item.site ?? (cards_isChild(item) ? item.subtitle : (item.expandable > 1 ? item.subtitle.components(separatedBy: " · ").first ?? "" : ""))
        detail.stringValue = sub
        updatePreview()
        let contentW = strip.frame.width
        var offset: CGFloat
        if contentW + pad * 2 <= width {
            offset = -(width - contentW) / 2                      // everything fits: centre the row
        } else {
            let target = xs[selected] + cell / 2 - width / 2
            offset = min(max(target, -pad), contentW - width + pad)
        }
        let hl = NSRect(x: xs[selected] + 4, y: 4, width: cell - 8, height: cell - 8)
        let animate = animated && !reduceMotion
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = animate ? 0.2 : 0
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.9, 0.3, 1)
            ctx.allowsImplicitAnimation = true
            (animate ? strip.animator() : strip).frame.origin.x = -offset
            (animate ? highlight.animator() : highlight).frame = hl
        }
    }

    private func updatePreview() {
        guard previewH > 0, items.indices.contains(selectedIndex) else { preview.isHidden = true; previewTile.isHidden = true; return }
        let item = items[selectedIndex]
        let top = rowY + cell + 16
        let box = NSRect(x: (width - 360) / 2, y: top, width: 360, height: previewH - 8)
        func showImage(_ img: NSImage) {
            let a = img.size.width / max(img.size.height, 1)
            var w = box.width, h = w / a
            if h > box.height { h = box.height; w = h * a }
            preview.frame = NSRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h)
            preview.image = img
            preview.isHidden = false
            previewTile.isHidden = true
        }
        if let demo = demoPreview, item.windowID != nil { showImage(demo); return }
        if let id = item.windowID {
            let index = selectedIndex
            if let img = WindowPreview.shared.image(for: id, ready: { [weak self] img in
                if self?.selectedIndex == index { showImage(img) }
            }) { showImage(img); return }
        }
        preview.isHidden = true
        previewTile.frame = box.insetBy(dx: 50, dy: 14)
        previewTile.item = item
        previewTile.isHidden = false
    }

    func dismiss() { hide(after: 0) }
}

/// What the preview area shows when there is no live picture: the site or
/// app, large and calm.
final class PreviewTile: NSView {
    var item: SwitchItem? { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        guard let item else { return }
        let b = bounds
        let card = NSBezierPath(roundedRect: b, xRadius: 14, yRadius: 14)
        NSColor.labelColor.withAlphaComponent(0.06).setFill()
        card.fill()
        NSColor.separatorColor.setStroke()
        card.lineWidth = 1
        card.stroke()
        let iconRect = NSRect(x: b.midX - 28, y: b.midY - 10, width: 56, height: 56)
        if let site = item.site {
            NSColor.labelColor.withAlphaComponent(0.10).setFill()
            NSBezierPath(roundedRect: iconRect, xRadius: 13, yRadius: 13).fill()
            let letter = String(site.first ?? "•").uppercased() as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 24, weight: .semibold),
                                                        .foregroundColor: NSColor.labelColor.withAlphaComponent(0.8)]
            let sz = letter.size(withAttributes: attrs)
            letter.draw(at: NSPoint(x: iconRect.midX - sz.width / 2, y: iconRect.midY - sz.height / 2), withAttributes: attrs)
        } else {
            item.icon.draw(in: iconRect)
        }
        let sub = (item.site ?? item.subtitle) as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .regular),
                                                    .foregroundColor: NSColor.secondaryLabelColor]
        let sz = sub.size(withAttributes: attrs)
        sub.draw(at: NSPoint(x: b.midX - min(sz.width, b.width - 20) / 2, y: b.midY - 34), withAttributes: attrs)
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
        NSColor(white: 0.12, alpha: 0.9).setFill()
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
            let c = Theme.colors(a)
            let alpha: CGFloat = edge == active ? 0.95 : 0.45
            NSGradient(starting: c.0.withAlphaComponent(alpha), ending: c.1.withAlphaComponent(alpha))?
                .draw(in: r, angle: edge.isVertical ? 90 : 0)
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
            NSColor.white.withAlphaComponent(0.55).setStroke()
            p.setLineDash([3, 3], count: 2, phase: 0)
            p.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        NSColor.white.withAlphaComponent(0.2).setStroke()
        outline.lineWidth = 1
        outline.stroke()

        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                                                     .foregroundColor: NSColor.white.withAlphaComponent(0.9)]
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
            NSColor.white.withAlphaComponent(0.25).setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - 16, y: c.y - 16, width: 32, height: 32)).fill()
            NSColor.white.setFill()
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

    init() {
        super.init(size: NSSize(width: 305, height: 65), dark: false)
        hasShadow = true
        body.frame = NSRect(x: 0, y: 0, width: 305, height: 65)
        body.autoresizingMask = [.width, .height]
        contentView = body
    }

    func show(symbol: String, level: Double, on screen: NSScreen) {
        body.symbol = symbol
        body.level = CGFloat(max(0, min(1, level)))
        body.needsDisplay = true
        let menuBar = max(screen.frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness)
        let origin = NSPoint(x: (screen.frame.midX - 152.5).rounded(), y: screen.frame.maxY - menuBar - 9 - 65)
        hideWork?.cancel()
        if !isVisible || frame.origin != origin {
            setFrameOrigin(origin)
            alphaValue = 0
            orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.12; animator().alphaValue = 1 }
        } else {
            alphaValue = 1
        }
        let w = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; self?.animator().alphaValue = 0 }) { self?.orderOut(nil) }
        }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: w)
    }
}

private final class CapsuleBody: NSView {
    var symbol = "sun.max.fill"
    var level: CGFloat = 0

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let b = bounds
        let capsule = NSBezierPath(roundedRect: b, xRadius: b.height / 2, yRadius: b.height / 2)
        (dark ? NSColor(white: 0.118, alpha: 1) : NSColor(white: 0.965, alpha: 1)).setFill()
        capsule.fill()
        NSColor(white: dark ? 1 : 0, alpha: 0.12).setStroke()
        let edge = NSBezierPath(roundedRect: b.insetBy(dx: 0.5, dy: 0.5), xRadius: b.height / 2 - 0.5, yRadius: b.height / 2 - 0.5)
        edge.lineWidth = 1
        edge.stroke()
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

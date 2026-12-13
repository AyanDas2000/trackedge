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
    let icon = NSImageView()
    let title = FloatingPanel.label(11.5, .semibold)
    var selected = false { didSet { needsDisplay = true } }
    var site: String? { didSet { needsDisplay = true } }
    var appIcon: NSImage?
    /// Tabs or windows that open from this card; shown as a small count.
    var count = 0 { didSet { needsDisplay = true } }
    /// 0...1: how far the rest that opens this card has got.
    var rest: CGFloat = 0 { didSet { if rest != oldValue { needsDisplay = true } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        icon.imageScaling = .scaleProportionallyUpOrDown
        title.alignment = .center
        title.maximumNumberOfLines = 2
        title.lineBreakMode = .byTruncatingTail
        title.cell?.wraps = true
        [icon, title].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        let b = bounds
        icon.frame = NSRect(x: (b.width - 52) / 2, y: b.height - 68, width: 52, height: 52)
        icon.isHidden = site != nil
        title.frame = NSRect(x: 8, y: 10, width: b.width - 16, height: 30)
    }

    /// A tile for a web page: the site's first letter on a colour taken from
    /// its name, with the browser's icon in the corner. Nothing is fetched.
    static func siteColor(_ site: String) -> NSColor {
        var h: UInt32 = 5381
        for c in site.unicodeScalars { h = (h &* 33) &+ c.value }
        return NSColor(hue: CGFloat(h % 360) / 360, saturation: 0.22, brightness: 0.52, alpha: 1)
    }

    override func draw(_ dirtyRect: NSRect) {
        let b = bounds
        if selected {
            let path = NSBezierPath(roundedRect: b.insetBy(dx: 1.5, dy: 1.5), xRadius: 16, yRadius: 16)
            NSColor.white.withAlphaComponent(0.16).setFill()
            path.fill()
            NSColor.white.withAlphaComponent(0.85).setStroke()
            path.lineWidth = 2
            path.stroke()
        }
        if rest > 0 {
            // The heads-up: a ring of light runs round the card as the rest goes on.
            let r = b.insetBy(dx: 1.5, dy: 1.5)
            let ring = NSBezierPath(roundedRect: r, xRadius: 16, yRadius: 16)
            let dash = (r.width + r.height) * 2
            ring.setLineDash([dash * rest, dash], count: 2, phase: 0)
            ring.lineWidth = 3.5
            NSColor.controlAccentColor.setStroke()
            ring.stroke()
        }
        if count > 1 {
            let label = "\(count)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10.5, weight: .bold),
                                                        .foregroundColor: NSColor.white]
            let sz = label.size(withAttributes: attrs)
            let pill = NSRect(x: b.width / 2 + 14, y: b.height - 30, width: max(18, sz.width + 10), height: 17)
            NSColor(white: 0.38, alpha: 0.95).setFill()
            NSBezierPath(roundedRect: pill, xRadius: 8.5, yRadius: 8.5).fill()
            label.draw(at: NSPoint(x: pill.midX - sz.width / 2, y: pill.midY - sz.height / 2), withAttributes: attrs)
        }
        guard let site else { return }
        let tile = NSRect(x: (b.width - 52) / 2, y: b.height - 68, width: 52, height: 52)
        let base = Self.siteColor(site)
        let p = NSBezierPath(roundedRect: tile, xRadius: 13, yRadius: 13)
        NSGradient(starting: base.blended(withFraction: 0.25, of: .white) ?? base, ending: base)?.draw(in: p, angle: -90)
        let letter = String(site.first ?? "•").uppercased() as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 24, weight: .bold), .foregroundColor: NSColor.white]
        let sz = letter.size(withAttributes: attrs)
        letter.draw(at: NSPoint(x: tile.midX - sz.width / 2, y: tile.midY - sz.height / 2), withAttributes: attrs)
        appIcon?.draw(in: NSRect(x: tile.maxX - 16, y: tile.minY - 6, width: 22, height: 22))
    }
}

/// The switcher strip: every window, browser windows opened out into tabs,
/// grouped by window with the app's name under each group. The pick stays
/// centred and the strip glides under it.
final class SwitcherPanel: FloatingPanel {
    private let clip = NSView()
    private let strip = NSView()
    private var cards: [SwitcherCard] = []
    private var groupLabels: [NSTextField] = []
    private var groupLines: [NSView] = []
    private var items: [SwitchItem] = []
    private let headline = FloatingPanel.label(17, .semibold)
    private let subline = FloatingPanel.label(12, .medium, alpha: 0.6)
    private let footer = FloatingPanel.label(11, .medium, alpha: 0.45)
    private let counter = FloatingPanel.label(11, .semibold, alpha: 0.45, mono: true)
    private let cardW: CGFloat = 112, cardH: CGFloat = 108, gap: CGFloat = 6, groupGap: CGFloat = 18, pad: CGFloat = 20
    private let width: CGFloat = 820
    private var xs: [CGFloat] = []
    private let preview = NSImageView()
    private let previewTile = PreviewTile()
    private var previewH: CGFloat { WindowPreview.shared.enabled || forcePreview ? 210 : 0 }
    /// For demo renders.
    var forcePreview = false
    var demoPreview: NSImage?
    private var selectedIndex = 0

    init() {
        super.init(size: NSSize(width: 820, height: 268))
        let bg = glass(radius: 30)
        clip.wantsLayer = true
        clip.layer?.masksToBounds = true
        strip.wantsLayer = true
        clip.addSubview(strip)
        headline.alignment = .center
        headline.lineBreakMode = .byTruncatingTail
        subline.alignment = .center
        footer.alignment = .center
        counter.alignment = .right
        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.wantsLayer = true
        preview.layer?.cornerRadius = 12
        preview.layer?.masksToBounds = true
        [clip, headline, subline, footer, counter, preview, previewTile].forEach(bg.addSubview)
    }

    /// The rest heads-up on the picked card (0 hides it).
    func setRest(_ v: CGFloat) {
        for (i, c) in cards.enumerated() { c.rest = i == selectedIndex ? v : 0 }
    }

    private func updatePreview() {
        guard previewH > 0, items.indices.contains(selectedIndex) else { preview.isHidden = true; previewTile.isHidden = true; return }
        let item = items[selectedIndex]
        let box = NSRect(x: (width - 360) / 2, y: 262, width: 360, height: previewH - 22)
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
        // No live picture (a tab that isn't showing, or not ready yet): a calm card instead.
        preview.isHidden = true
        previewTile.frame = box.insetBy(dx: 40, dy: 10)
        previewTile.item = item
        previewTile.isHidden = false
    }

    func present(items: [SwitchItem], selected: Int, on screen: NSScreen, footer text: String) {
        self.items = items
        cards.forEach { $0.removeFromSuperview() }
        groupLabels.forEach { $0.removeFromSuperview() }
        groupLines.forEach { $0.removeFromSuperview() }
        groupLabels = []; groupLines = []
        let height: CGFloat = 268 + previewH
        setContentSize(NSSize(width: width, height: height))
        headline.frame = NSRect(x: pad + 40, y: 268 - 46, width: width - pad * 2 - 80, height: 22)
        subline.frame = NSRect(x: pad + 40, y: 268 - 66, width: width - pad * 2 - 80, height: 16)
        counter.frame = NSRect(x: width - pad - 60, y: height - 42, width: 52, height: 16)
        clip.frame = NSRect(x: 0, y: 40, width: width, height: cardH + 34)
        let fade = CAGradientLayer()
        fade.frame = clip.bounds
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        fade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
        fade.locations = [0, 0.07, 0.93, 1]
        clip.layer?.mask = fade
        footer.frame = NSRect(x: pad, y: 14, width: width - pad * 2, height: 16)
        footer.stringValue = text

        // Lay the cards out once; groups get a wider gap and a label underneath.
        xs = []
        var x: CGFloat = 0
        var groupStart = 0
        func closeGroup(_ end: Int) {
            guard end > groupStart else { return }
            let x0 = xs[groupStart], x1 = xs[end - 1] + cardW
            let label = FloatingPanel.label(10.5, .semibold, alpha: 0.5)
            label.stringValue = items[groupStart].groupLabel.uppercased()
            label.alignment = .center
            label.lineBreakMode = .byTruncatingTail
            label.frame = NSRect(x: x0, y: 0, width: x1 - x0, height: 14)
            let line = NSView(frame: NSRect(x: x0 + 10, y: 18, width: x1 - x0 - 20, height: 1))
            line.wantsLayer = true
            line.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.18).cgColor
            strip.addSubview(label); strip.addSubview(line)
            groupLabels.append(label); groupLines.append(line)
        }
        cards = items.enumerated().map { i, item in
            if i > 0 && item.group != items[i - 1].group { closeGroup(i); groupStart = i; x += groupGap }
            xs.append(x)
            let c = SwitcherCard(frame: NSRect(x: x, y: 26, width: cardW, height: cardH))
            c.icon.image = item.icon
            c.appIcon = item.icon
            c.site = item.site
            c.count = item.expandable
            c.title.stringValue = item.title
            strip.addSubview(c)
            x += cardW + gap
            return c
        }
        closeGroup(items.count)
        strip.frame = NSRect(x: 0, y: 0, width: max(x, width), height: cardH + 34)
        place(selected: selected, animated: false)
        let f = screen.visibleFrame
        show(at: NSPoint(x: f.midX - width / 2, y: f.midY - height / 2 + f.height * 0.08))
    }

    func select(_ i: Int) { place(selected: i, animated: true) }

    private func place(selected: Int, animated: Bool) {
        guard items.indices.contains(selected) else { return }
        let item = items[selected]
        selectedIndex = selected
        updatePreview()
        headline.stringValue = item.title
        subline.stringValue = item.subtitle
        counter.stringValue = "\(selected + 1)/\(items.count)"
        // Centre the pick, but don't scroll past either end.
        let target = xs[selected] + cardW / 2 - width / 2
        let maxOffset = max(0, strip.frame.width - width + pad)
        let offset = min(max(target, -pad), maxOffset)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = animated ? 0.22 : 0
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            ctx.allowsImplicitAnimation = true
            (animated ? strip.animator() : strip).frame.origin.x = -offset
            for (i, c) in cards.enumerated() {
                c.selected = i == selected
                (animated ? c.animator() : c).alphaValue = i == selected ? 1 : 0.62
            }
        }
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
        NSColor.white.withAlphaComponent(0.06).setFill()
        card.fill()
        NSColor.white.withAlphaComponent(0.12).setStroke()
        card.lineWidth = 1
        card.stroke()
        let iconRect = NSRect(x: b.midX - 30, y: b.midY - 6, width: 60, height: 60)
        if let site = item.site {
            let letter = String(site.first ?? "•").uppercased() as NSString
            NSColor(white: 0.32, alpha: 1).setFill()
            NSBezierPath(roundedRect: iconRect, xRadius: 15, yRadius: 15).fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 30, weight: .semibold), .foregroundColor: NSColor.white.withAlphaComponent(0.85)]
            let sz = letter.size(withAttributes: attrs)
            letter.draw(at: NSPoint(x: iconRect.midX - sz.width / 2, y: iconRect.midY - sz.height / 2), withAttributes: attrs)
        } else {
            item.icon.draw(in: iconRect)
        }
        let sub = (item.site ?? item.subtitle) as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .medium),
                                                    .foregroundColor: NSColor.white.withAlphaComponent(0.75)]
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

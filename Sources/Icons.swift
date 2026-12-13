// Our own artwork, drawn in code: the app icon (written as an .iconset by
// `TrackEdge --make-iconset DIR` at build time) and the menu bar icon.

import AppKit

enum Icons {
    // MARK: App icon

    static func drawAppIcon(size s: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
            let k = s / 1024
            // Body on Apple's icon grid: 824 pt square, continuous corners.
            let body = NSRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
            let bodyPath = NSBezierPath(roundedRect: body, xRadius: 186 * k, yRadius: 186 * k)

            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
            shadow.shadowBlurRadius = 28 * k
            shadow.shadowOffset = NSSize(width: 0, height: -12 * k)
            shadow.set()
            NSColor.black.setFill()
            bodyPath.fill()
            NSGraphicsContext.restoreGraphicsState()

            NSGraphicsContext.saveGraphicsState()
            bodyPath.addClip()
            NSGradient(colors: [NSColor(srgbRed: 0.24, green: 0.17, blue: 0.55, alpha: 1),
                                NSColor(srgbRed: 0.10, green: 0.11, blue: 0.29, alpha: 1),
                                NSColor(srgbRed: 0.04, green: 0.05, blue: 0.14, alpha: 1)],
                       atLocations: [0, 0.55, 1], colorSpace: .sRGB)?.draw(in: body, angle: -60)
            // Soft light from the top.
            NSGradient(starting: NSColor.white.withAlphaComponent(0.16), ending: NSColor.white.withAlphaComponent(0))?
                .draw(in: NSRect(x: body.minX, y: body.midY, width: body.width, height: body.height / 2), angle: -90)

            // The trackpad.
            let pad = NSRect(x: 232 * k, y: 312 * k, width: 560 * k, height: 400 * k)
            let padPath = NSBezierPath(roundedRect: pad, xRadius: 64 * k, yRadius: 64 * k)
            NSGradient(starting: NSColor(srgbRed: 0.16, green: 0.17, blue: 0.30, alpha: 0.95),
                       ending: NSColor(srgbRed: 0.07, green: 0.08, blue: 0.17, alpha: 0.95))?.draw(in: padPath, angle: -90)
            NSColor.white.withAlphaComponent(0.22).setStroke()
            padPath.lineWidth = 4 * k
            padPath.stroke()

            // Four glowing edges, one colour per action.
            let inset: CGFloat = 30 * k, thick: CGFloat = 26 * k
            func bar(_ r: NSRect, _ c: (NSColor, NSColor), vertical: Bool) {
                NSGraphicsContext.saveGraphicsState()
                let glow = NSShadow()
                glow.shadowColor = c.0.withAlphaComponent(0.9)
                glow.shadowBlurRadius = 30 * k
                glow.set()
                let p = NSBezierPath(roundedRect: r, xRadius: thick / 2, yRadius: thick / 2)
                c.0.setFill()
                p.fill()
                NSGraphicsContext.restoreGraphicsState()
                NSGradient(starting: c.0, ending: c.1)?.draw(in: p, angle: vertical ? 90 : 0)
            }
            bar(NSRect(x: pad.minX + inset, y: pad.minY + 70 * k, width: thick, height: pad.height - 140 * k),
                Theme.colors(.brightness), vertical: true)
            bar(NSRect(x: pad.maxX - inset - thick, y: pad.minY + 70 * k, width: thick, height: pad.height - 140 * k),
                Theme.colors(.volume), vertical: true)
            bar(NSRect(x: pad.minX + 90 * k, y: pad.maxY - inset - thick, width: pad.width - 180 * k, height: thick),
                Theme.colors(.backlight), vertical: false)
            bar(NSRect(x: pad.minX + 90 * k, y: pad.minY + inset, width: pad.width - 180 * k, height: thick),
                Theme.colors(.windows), vertical: false)

            // A fingertip on the volume edge.
            let tip = NSPoint(x: pad.maxX - inset - thick / 2, y: pad.minY + pad.height * 0.62)
            NSColor.white.withAlphaComponent(0.22).setFill()
            NSBezierPath(ovalIn: NSRect(x: tip.x - 54 * k, y: tip.y - 54 * k, width: 108 * k, height: 108 * k)).fill()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: NSRect(x: tip.x - 30 * k, y: tip.y - 30 * k, width: 60 * k, height: 60 * k)).fill()

            NSGraphicsContext.restoreGraphicsState()
            NSColor.white.withAlphaComponent(0.12).setStroke()
            bodyPath.lineWidth = 2 * k
            bodyPath.stroke()
            return true
        }
    }

    /// Writes the standard .iconset sizes for iconutil.
    static func writeIconset(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for base in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let px = CGFloat(base * scale)
                let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
                let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(px), pixelsHigh: Int(px),
                                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                drawAppIcon(size: px).draw(in: NSRect(x: 0, y: 0, width: px, height: px))
                NSGraphicsContext.restoreGraphicsState()
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name)"))
            }
        }
    }

    // MARK: Menu bar icon

    /// A small trackpad with a lit edge; dashed when paused. Template image, so it follows the menu bar's colour.
    static func menuBar(active: Bool) -> NSImage {
        let img = NSImage(size: NSSize(width: 20, height: 16), flipped: false) { _ in
            let pad = NSRect(x: 2, y: 2.5, width: 16, height: 11)
            let outline = NSBezierPath(roundedRect: pad, xRadius: 2.6, yRadius: 2.6)
            outline.lineWidth = 1.3
            if !active { outline.setLineDash([2, 1.6], count: 2, phase: 0) }
            NSColor.black.setStroke()
            outline.stroke()
            if active {
                NSColor.black.setFill()
                NSBezierPath(roundedRect: NSRect(x: 14.2, y: 5, width: 1.9, height: 6), xRadius: 0.95, yRadius: 0.95).fill()
                NSBezierPath(roundedRect: NSRect(x: 3.9, y: 5, width: 1.9, height: 6), xRadius: 0.95, yRadius: 0.95).fill()
                NSBezierPath(roundedRect: NSRect(x: 7, y: 4.1, width: 6, height: 1.5), xRadius: 0.75, yRadius: 0.75).fill()
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}

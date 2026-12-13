// Our own artwork, drawn in code: the app icon (written as an .iconset by
// `TrackEdge --make-iconset DIR` at build time) and the menu bar icon.

import AppKit

enum Icons {
    // MARK: App icon

    /// Golden Gate manner: a light, airy body; a frosted-glass trackpad
    /// floating on it with a bright rim; one lit edge in the system blue and
    /// a fingertip on it. No neon, one accent.
    static func drawAppIcon(size s: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
            let k = s / 1024
            func rr(_ r: NSRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }
            func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }

            // Body on Apple's icon grid: 824 pt square.
            let body = NSRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
            let bodyPath = rr(body, 185 * k)
            NSGraphicsContext.saveGraphicsState()
            let drop = NSShadow()
            drop.shadowColor = NSColor.black.withAlphaComponent(0.28)
            drop.shadowBlurRadius = 24 * k
            drop.shadowOffset = NSSize(width: 0, height: -10 * k)
            drop.set()
            c(0.85, 0.89, 0.97).setFill()
            bodyPath.fill()
            NSGraphicsContext.restoreGraphicsState()

            NSGraphicsContext.saveGraphicsState()
            bodyPath.addClip()
            NSGradient(colors: [c(0.97, 0.98, 1.0), c(0.86, 0.91, 0.99), c(0.70, 0.79, 0.96)],
                       atLocations: [0, 0.5, 1], colorSpace: .sRGB)?.draw(in: body, angle: -90)
            // A soft blue bloom where the lit edge sits, seen through the glass.
            NSGradient(starting: c(0.25, 0.55, 1.0, 0.55), ending: c(0.25, 0.55, 1.0, 0))?
                .draw(fromCenter: NSPoint(x: 700 * k, y: 560 * k), radius: 0,
                      toCenter: NSPoint(x: 700 * k, y: 560 * k), radius: 330 * k, options: [])

            // The trackpad: a frosted glass slab.
            let pad = NSRect(x: 214 * k, y: 300 * k, width: 596 * k, height: 424 * k)
            let padPath = rr(pad, 70 * k)
            NSGraphicsContext.saveGraphicsState()
            let lift = NSShadow()
            lift.shadowColor = c(0.10, 0.20, 0.45, 0.30)
            lift.shadowBlurRadius = 40 * k
            lift.shadowOffset = NSSize(width: 0, height: -18 * k)
            lift.set()
            NSColor.white.withAlphaComponent(0.42).setFill()
            padPath.fill()
            NSGraphicsContext.restoreGraphicsState()
            NSGradient(starting: NSColor.white.withAlphaComponent(0.55), ending: NSColor.white.withAlphaComponent(0.12))?
                .draw(in: padPath, angle: -90)
            // Bright rim, strongest along the top like light on glass.
            NSGraphicsContext.saveGraphicsState()
            padPath.addClip()
            let rim = rr(pad.insetBy(dx: 2 * k, dy: 2 * k), 68 * k)
            rim.lineWidth = 5 * k
            NSColor.white.withAlphaComponent(0.95).setStroke()
            rim.stroke()
            NSGraphicsContext.restoreGraphicsState()

            // The lit right edge and a quiet bottom edge.
            let thick: CGFloat = 30 * k
            let right = rr(NSRect(x: pad.maxX - 44 * k - thick, y: pad.minY + 74 * k, width: thick, height: pad.height - 148 * k), thick / 2)
            NSGraphicsContext.saveGraphicsState()
            let glow = NSShadow()
            glow.shadowColor = c(0.20, 0.50, 1.0, 0.65)
            glow.shadowBlurRadius = 26 * k
            glow.set()
            c(0.16, 0.47, 1.0).setFill()
            right.fill()
            NSGraphicsContext.restoreGraphicsState()
            NSGradient(starting: c(0.38, 0.66, 1.0), ending: c(0.10, 0.38, 0.95))?.draw(in: right, angle: -90)
            c(0.16, 0.47, 1.0, 0.28).setFill()
            rr(NSRect(x: pad.minX + 110 * k, y: pad.minY + 44 * k, width: pad.width - 220 * k, height: 18 * k), 9 * k).fill()

            // A fingertip resting on the lit edge.
            let tip = NSPoint(x: right.bounds.midX, y: pad.minY + pad.height * 0.62)
            NSGraphicsContext.saveGraphicsState()
            let tipShadow = NSShadow()
            tipShadow.shadowColor = c(0.05, 0.15, 0.40, 0.35)
            tipShadow.shadowBlurRadius = 18 * k
            tipShadow.shadowOffset = NSSize(width: 0, height: -6 * k)
            tipShadow.set()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: NSRect(x: tip.x - 40 * k, y: tip.y - 40 * k, width: 80 * k, height: 80 * k)).fill()
            NSGraphicsContext.restoreGraphicsState()

            // Light catching the top of the body.
            NSGradient(starting: NSColor.white.withAlphaComponent(0.35), ending: NSColor.white.withAlphaComponent(0))?
                .draw(in: NSRect(x: body.minX, y: body.maxY - 160 * k, width: body.width, height: 160 * k), angle: -90)
            NSGraphicsContext.restoreGraphicsState()
            NSGraphicsContext.saveGraphicsState()
            bodyPath.addClip()
            let edge = rr(body.insetBy(dx: 1.5 * k, dy: 1.5 * k), 183.5 * k)
            edge.lineWidth = 3 * k
            NSColor.white.withAlphaComponent(0.7).setStroke()
            edge.stroke()
            NSGraphicsContext.restoreGraphicsState()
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

// Our own artwork, drawn in code: the app icon (written as an .iconset by
// `TrackEdge --make-iconset DIR` at build time) and the menu bar icon.

import AppKit

enum Icons {
    // MARK: App icon

    /// The mark, used everywhere (app icon, menu bar, setup guide, About):
    /// a trackpad seen from above, its right edge lit, a fingertip on that
    /// edge and the small ticks a slide clicks through. Golden Gate manner:
    /// a deep system-blue body with a frosted glass trackpad on it.
    static func drawAppIcon(size s: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
            let k = s / 1024
            func rr(_ r: NSRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }
            func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }

            let body = NSRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
            let bodyPath = rr(body, 185 * k)
            NSGraphicsContext.saveGraphicsState()
            let drop = NSShadow()
            drop.shadowColor = NSColor.black.withAlphaComponent(0.3)
            drop.shadowBlurRadius = 24 * k
            drop.shadowOffset = NSSize(width: 0, height: -10 * k)
            drop.set()
            c(0.10, 0.36, 0.95).setFill()
            bodyPath.fill()
            NSGraphicsContext.restoreGraphicsState()

            NSGraphicsContext.saveGraphicsState()
            bodyPath.addClip()
            NSGradient(colors: [c(0.33, 0.62, 1.0), c(0.12, 0.40, 0.96), c(0.06, 0.22, 0.72)],
                       atLocations: [0, 0.5, 1], colorSpace: .sRGB)?.draw(in: body, angle: -90)
            // Light pooling where the lit edge is.
            NSGradient(starting: c(0.65, 0.85, 1.0, 0.55), ending: c(0.65, 0.85, 1.0, 0))?
                .draw(fromCenter: NSPoint(x: 720 * k, y: 540 * k), radius: 0,
                      toCenter: NSPoint(x: 720 * k, y: 540 * k), radius: 360 * k, options: [])

            // Frosted glass trackpad.
            let pad = NSRect(x: 206 * k, y: 296 * k, width: 612 * k, height: 432 * k)
            let padPath = rr(pad, 72 * k)
            NSGraphicsContext.saveGraphicsState()
            let lift = NSShadow()
            lift.shadowColor = c(0.02, 0.08, 0.30, 0.35)
            lift.shadowBlurRadius = 36 * k
            lift.shadowOffset = NSSize(width: 0, height: -16 * k)
            lift.set()
            NSColor.white.withAlphaComponent(0.18).setFill()
            padPath.fill()
            NSGraphicsContext.restoreGraphicsState()
            NSGradient(starting: NSColor.white.withAlphaComponent(0.30), ending: NSColor.white.withAlphaComponent(0.06))?
                .draw(in: padPath, angle: -90)
            NSGraphicsContext.saveGraphicsState()
            padPath.addClip()
            let rim = rr(pad.insetBy(dx: 2.5 * k, dy: 2.5 * k), 70 * k)
            rim.lineWidth = 5 * k
            NSColor.white.withAlphaComponent(0.85).setStroke()
            rim.stroke()
            NSGraphicsContext.restoreGraphicsState()

            // The lit right edge.
            let thick: CGFloat = 34 * k
            let edgeRect = NSRect(x: pad.maxX - 48 * k - thick, y: pad.minY + 70 * k, width: thick, height: pad.height - 140 * k)
            let edge = rr(edgeRect, thick / 2)
            NSGraphicsContext.saveGraphicsState()
            let glow = NSShadow()
            glow.shadowColor = NSColor.white.withAlphaComponent(0.9)
            glow.shadowBlurRadius = 30 * k
            glow.set()
            NSColor.white.setFill()
            edge.fill()
            NSGraphicsContext.restoreGraphicsState()

            // The ticks a slide clicks through, beside the edge.
            NSColor.white.withAlphaComponent(0.75).setFill()
            for i in 0..<5 {
                let y = edgeRect.minY + 22 * k + CGFloat(i) * (edgeRect.height - 44 * k) / 4
                let w: CGFloat = (i == 0 || i == 4 ? 46 : 30) * k
                rr(NSRect(x: edgeRect.minX - 26 * k - w, y: y - 5 * k, width: w, height: 10 * k), 5 * k).fill()
            }

            // A fingertip resting on the edge.
            let tip = NSPoint(x: edgeRect.midX, y: pad.minY + pad.height * 0.62)
            NSGraphicsContext.saveGraphicsState()
            let tipShadow = NSShadow()
            tipShadow.shadowColor = c(0.02, 0.10, 0.40, 0.45)
            tipShadow.shadowBlurRadius = 18 * k
            tipShadow.shadowOffset = NSSize(width: 0, height: -6 * k)
            tipShadow.set()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: NSRect(x: tip.x - 46 * k, y: tip.y - 46 * k, width: 92 * k, height: 92 * k)).fill()
            NSGraphicsContext.restoreGraphicsState()
            c(0.12, 0.40, 0.96).setFill()
            NSBezierPath(ovalIn: NSRect(x: tip.x - 18 * k, y: tip.y - 18 * k, width: 36 * k, height: 36 * k)).fill()

            // Light on the top of the body.
            NSGradient(starting: NSColor.white.withAlphaComponent(0.22), ending: NSColor.white.withAlphaComponent(0))?
                .draw(in: NSRect(x: body.minX, y: body.maxY - 170 * k, width: body.width, height: 170 * k), angle: -90)
            let bodyRim = rr(body.insetBy(dx: 1.5 * k, dy: 1.5 * k), 183.5 * k)
            bodyRim.lineWidth = 3 * k
            NSColor.white.withAlphaComponent(0.35).setStroke()
            bodyRim.stroke()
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
            // The same mark as the app icon: trackpad, lit right edge, fingertip.
            let pad = NSRect(x: 1.5, y: 2.5, width: 17, height: 11.5)
            let outline = NSBezierPath(roundedRect: pad, xRadius: 2.8, yRadius: 2.8)
            outline.lineWidth = 1.3
            if !active { outline.setLineDash([2, 1.6], count: 2, phase: 0) }
            NSColor.black.setStroke()
            outline.stroke()
            if active {
                NSColor.black.setFill()
                NSBezierPath(roundedRect: NSRect(x: 14.1, y: 4.6, width: 2, height: 7.3), xRadius: 1, yRadius: 1).fill()
                NSBezierPath(ovalIn: NSRect(x: 13.1, y: 8.0, width: 4, height: 4)).fill()
                for (i, y) in [5.0, 8.0, 11.0].enumerated() {
                    let w: CGFloat = i == 1 ? 2 : 3
                    NSBezierPath(roundedRect: NSRect(x: 11.6 - w, y: CGFloat(y) - 0.5, width: w, height: 1), xRadius: 0.5, yRadius: 0.5).fill()
                }
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}

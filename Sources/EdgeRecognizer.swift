// Turns raw finger frames into edge gestures. Pure logic, no system
// calls, so the self-test can drive it with made-up frames.
//
// Guards (what keeps normal use intact):
//   - the finger must land inside an edge zone; a slide in from the middle is ignored
//   - one finger only; a second finger at any point cancels
//   - the slide must run along the edge; moving inward first rejects it
//   - at least `minContact` seconds of contact and `activation` distance first

import Foundation

enum Edge: String, CaseIterable {
    case left, right, top, bottom

    /// Left and right edges slide vertically; top and bottom horizontally.
    var isVertical: Bool { self == .left || self == .right }
}

enum Corner: String, CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight
}

enum GestureEvent: Equatable {
    case began(Edge, Float)       // distance already slid along the edge when it engaged
    case slide(Edge, Float, Double)   // delta along the edge (up/right positive), frame time
    case ended(Edge)
    case cancelled(Edge)
    case tap(Edge)
    case doubleTap(Edge)
    case cornerDoubleTap(Corner)
}

enum SideExtent: String { case full, lowerHalf, lowerQuarter }

struct RecognizerConfig {
    var edgeWidth: Float = 0.08          // fraction of trackpad width
    var activation: Float = 0.04         // distance along the edge before it engages
    var minContact: Double = 0.10        // seconds
    var sideExtent: SideExtent = .full
    var enabled: Set<Edge> = [.left, .right, .top]
    var tapEdges: Set<Edge> = [.left, .right, .bottom]
    var corners: Set<Corner> = []
    var tapMaxDuration: Double = 0.25
    var tapMaxMove: Float = 0.025
    var doubleTapGap: Double = 0.40
    var canActivate: () -> Bool = { true }
    /// False while the person is typing: a touch that lands then is a palm or
    /// a brush, and stays ignored until it lifts, however long it rests.
    var canStart: () -> Bool = { true }

    /// Top and bottom bands are a little deeper: the pad is shorter than it is wide.
    var horizontalBandDepth: Float { edgeWidth * 1.4 }
}

final class EdgeRecognizer {
    var config: RecognizerConfig

    private enum Phase {
        case idle
        case tracking(id: Int32, startX: Float, startY: Float, startTime: Double, candidates: [Edge], corner: Corner?, maxMove: Float)
        case active(edge: Edge, id: Int32, lastAlong: Float, startX: Float, startY: Float)
        case rejected
    }

    private enum TapTarget: Equatable { case edge(Edge), corner(Corner) }

    private var phase: Phase = .idle
    private var lastTap: (target: TapTarget, time: Double, x: Float, y: Float)?
    /// Biggest contact seen during the current touch (palm check).
    private var touchSize: Float = 0
    private var touchMajor: Float = 0
    /// Contacts this large are a palm or thumb resting, never a tap.
    static let palmSize: Float = 2.4, palmMajor: Float = 21
    /// Slides allow a little more than taps (a thumb sliding is fine), but a
    /// palm-sized contact never starts one.
    static let slidePalmSize: Float = palmSize * 1.25, slidePalmMajor: Float = palmMajor * 1.25
    /// Last tap sizes, for tuning (read by the controller's log).
    private(set) var lastTapSize: (Float, Float) = (0, 0)

    var isActive: Bool { if case .active = phase { return true } else { return false } }
    /// A single finger is on an edge or corner zone: it may become a gesture.
    var isEngaged: Bool {
        switch phase { case .tracking, .active: return true; default: return false }
    }
    /// That finger has started to slide (more than a tap's wobble).
    var isSliding: Bool {
        switch phase {
        case .active: return true
        case let .tracking(_, _, _, _, _, _, maxMove): return maxMove > config.tapMaxMove
        default: return false
        }
    }

    init(config: RecognizerConfig = RecognizerConfig()) { self.config = config }

    func zones(x: Float, y: Float) -> [Edge] {
        var z: [Edge] = []
        let w = config.edgeWidth, h = config.horizontalBandDepth
        let sideOK: Bool
        switch config.sideExtent {
        case .full: sideOK = true
        case .lowerHalf: sideOK = y <= 0.5
        case .lowerQuarter: sideOK = y <= 0.25
        }
        if x <= w && sideOK { z.append(.left) }
        if x >= 1 - w && sideOK { z.append(.right) }
        if y >= 1 - h { z.append(.top) }
        if y <= h { z.append(.bottom) }
        return z
    }

    /// Corners are a little larger than the overlap of two bands, so they are easy to hit.
    func corner(x: Float, y: Float) -> Corner? {
        let w = max(config.edgeWidth * 1.6, 0.10), h = max(config.horizontalBandDepth * 1.6, 0.14)
        let l = x <= w, r = x >= 1 - w, b = y <= h, t = y >= 1 - h
        if t && l { return .topLeft }
        if t && r { return .topRight }
        if b && l { return .bottomLeft }
        if b && r { return .bottomRight }
        return nil
    }

    func reset() { phase = .idle }

    func process(_ touches: [Touch], time: Double) -> [GestureEvent] {
        let down = touches.filter { $0.isTouching }
        // Anything else on the pad, even a contact still landing or hovering
        // (a resting palm often shows up that way), rules out an edge gesture.
        let present = touches.filter { (1...4).contains($0.state) }
        var out: [GestureEvent] = []

        switch phase {
        case .idle:
            if down.count == 1 && present.count > 1 {
                phase = .rejected          // a palm or another finger is on the pad too
                lastTap = nil
            } else if down.count == 1 && !config.canStart() {
                phase = .rejected          // landed while typing
                lastTap = nil
            } else if down.count == 1 {
                let t = down[0]
                touchSize = t.size; touchMajor = t.major
                let candidates = zones(x: t.x, y: t.y).filter { config.enabled.contains($0) || config.tapEdges.contains($0) }
                let c = corner(x: t.x, y: t.y).flatMap { config.corners.contains($0) ? $0 : nil }
                if candidates.isEmpty && c == nil { lastTap = nil }   // a touch elsewhere breaks a double-tap
                phase = candidates.isEmpty && c == nil
                    ? .rejected
                    : .tracking(id: t.id, startX: t.x, startY: t.y, startTime: time, candidates: candidates, corner: c, maxMove: 0)
            } else if down.count > 1 {
                phase = .rejected
                lastTap = nil              // a second contact (palm, thumb) breaks a double-tap
            }

        case let .tracking(id, sx, sy, st, candidates, corner, maxMove):
            if down.isEmpty {
                lastTapSize = (touchSize, touchMajor)
                let palm = touchSize > Self.palmSize || touchMajor > Self.palmMajor
                if time - st <= config.tapMaxDuration {
                    appLog(String(format: "tap size %.2f major %.1f at %.2f,%.2f%@", touchSize, touchMajor, sx, sy, palm ? " → palm, ignored" : ""))
                }
                if palm { lastTap = nil }
                if !palm && time - st <= config.tapMaxDuration && maxMove <= config.tapMaxMove {
                    let target: TapTarget? = corner.map { .corner($0) }
                        ?? nearest(candidates.filter { config.tapEdges.contains($0) }, x: sx, y: sy).map { .edge($0) }
                    if let target {
                        if let last = lastTap, last.target == target, time - last.time <= config.doubleTapGap,
                           abs(last.x - sx) < 0.07, abs(last.y - sy) < 0.07 {
                            switch target {
                            case let .edge(e): out.append(.doubleTap(e))
                            case let .corner(c): out.append(.cornerDoubleTap(c))
                            }
                            lastTap = nil
                        } else {
                            if case let .edge(e) = target { out.append(.tap(e)) }
                            else if case let .corner(c) = target, let e = nearest(candidates, x: sx, y: sy) ?? edgeFor(c) {
                                _ = c; out.append(.tap(e))
                            }
                            lastTap = (target, time, sx, sy)
                        }
                    }
                }
                phase = .idle
                break
            }
            guard down.count == 1, down[0].id == id, present.count <= 1 else { phase = .rejected; lastTap = nil; break }
            let t = down[0]
            touchSize = max(touchSize, t.size); touchMajor = max(touchMajor, t.major)
            let dx = t.x - sx, dy = t.y - sy
            let moved = max(maxMove, (dx * dx + dy * dy).squareRoot())
            var remaining: [Edge] = []
            var activated: (Edge, Float)?
            for edge in candidates {
                let along = edge.isVertical ? dy : dx
                let across = edge.isVertical ? dx : dy
                if abs(across) > config.activation && abs(across) > abs(along) { continue } // moving off the edge
                remaining.append(edge)
                // A long, straight run along the edge is deliberate even when
                // quick (a swipe); short moves must hold first, to skip brushes.
                let deliberate = abs(along) >= 0.12 && abs(along) >= 3 * abs(across) && time - st >= 0.03
                if activated == nil, config.enabled.contains(edge),
                   time - st >= config.minContact || deliberate,
                   abs(along) >= config.activation, abs(along) >= 1.5 * abs(across) {
                    activated = (edge, along)
                }
            }
            if let (edge, along) = activated {
                if touchSize > Self.slidePalmSize || touchMajor > Self.slidePalmMajor {
                    appLog(String(format: "slide refused: palm-sized contact (size %.2f major %.1f)", touchSize, touchMajor))
                    phase = .rejected
                } else if config.canActivate() {
                    phase = .active(edge: edge, id: id, lastAlong: along, startX: sx, startY: sy)
                    out.append(.began(edge, along))
                } else {
                    phase = .rejected
                }
            } else if remaining.isEmpty && (corner == nil || moved > config.tapMaxMove) {
                phase = .rejected
            } else {
                phase = .tracking(id: id, startX: sx, startY: sy, startTime: st, candidates: remaining,
                                  corner: moved > config.tapMaxMove ? nil : corner, maxMove: moved)
            }

        case let .active(edge, id, lastAlong, sx, sy):
            if down.isEmpty {
                out.append(.ended(edge))
                phase = .idle
            } else if down.count > 1 || down[0].id != id {
                out.append(.cancelled(edge))
                phase = .rejected
            } else {
                let t = down[0]
                let along = edge.isVertical ? t.y - sy : t.x - sx
                let delta = along - lastAlong
                if delta != 0 { out.append(.slide(edge, delta, time)) }
                phase = .active(edge: edge, id: id, lastAlong: along, startX: sx, startY: sy)
            }

        case .rejected:
            if down.isEmpty { phase = .idle }
        }
        return out
    }

    private func edgeFor(_ c: Corner) -> Edge? {
        switch c {
        case .topLeft, .topRight: return .top
        case .bottomLeft, .bottomRight: return .bottom
        }
    }

    /// In a corner, the tap belongs to the edge the finger is closest to.
    private func nearest(_ edges: [Edge], x: Float, y: Float) -> Edge? {
        edges.min { distance($0, x, y) < distance($1, x, y) }
    }

    private func distance(_ e: Edge, _ x: Float, _ y: Float) -> Float {
        switch e {
        case .left: return x
        case .right: return 1 - x
        case .top: return (1 - y) / 1.4
        case .bottom: return y / 1.4
        }
    }
}

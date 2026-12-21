// `TrackEdge --selftest`: drives the recognizer with made-up finger
// frames. `TrackEdge --probe`: reads every level the app can control
// and writes each one back unchanged.

import AppKit

enum SelfTest {
    private struct Frame { var t: Double; var touches: [Touch] }

    /// A one-finger path from a to b over `duration`, at 120 frames a second, then a lift.
    private static func path(_ a: (Float, Float), _ b: (Float, Float), duration: Double,
                             start: Double = 0, id: Int32 = 1, lift: Bool = true) -> [Frame] {
        let n = max(1, Int(duration * 120))
        var frames = (0...n).map { i -> Frame in
            let f = Float(i) / Float(n)
            return Frame(t: start + Double(i) / 120,
                         touches: [Touch(id: id, x: a.0 + (b.0 - a.0) * f, y: a.1 + (b.1 - a.1) * f, state: 4)])
        }
        if lift { frames.append(Frame(t: start + duration + 1.0 / 120, touches: [])) }
        return frames
    }

    private static func run(_ frames: [Frame], config: RecognizerConfig = RecognizerConfig()) -> [GestureEvent] {
        let r = EdgeRecognizer(config: config)
        return frames.flatMap { r.process($0.touches, time: $0.t) }
    }

    private static func began(_ ev: [GestureEvent]) -> Edge? {
        for e in ev { if case let .began(edge, _) = e { return edge } }
        return nil
    }

    private static func travel(_ ev: [GestureEvent]) -> Float {
        ev.reduce(0) { if case let .slide(_, d, _) = $1 { return $0 + d }; return $0 }
    }

    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print(ok ? "PASS" : "FAIL", name)
            if !ok { failures += 1 }
        }

        print("MTFinger stride", MultitouchManager.fingerStructSize, "(expect 96)")
        check("finger struct matches the framework's 96-byte layout", MultitouchManager.fingerStructSize == 96)

        var all = RecognizerConfig()
        all.enabled = Set(Edge.allCases)
        all.tapEdges = Set(Edge.allCases)

        let up = run(path((0.97, 0.3), (0.97, 0.7), duration: 0.5))
        check("right edge slide up engages volume edge", began(up) == .right)
        check("slide up raises the level", travel(up) > 0.3)
        check("slide ends on lift", up.last == .ended(.right))

        let down = run(path((0.03, 0.8), (0.03, 0.4), duration: 0.5))
        check("left edge slide down engages and lowers", began(down) == .left && travel(down) < -0.3)

        let fromMiddle = run(path((0.5, 0.5), (0.97, 0.5), duration: 0.2) .dropLast() + path((0.97, 0.5), (0.97, 0.9), duration: 0.3, start: 0.21))
        check("a finger that slides in from the middle is ignored", began(fromMiddle) == nil)

        let across = run(path((0.97, 0.5), (0.6, 0.52), duration: 0.3))
        check("moving across (off) the edge is ignored", began(across) == nil)

        var two: [Frame] = path((0.97, 0.3), (0.97, 0.7), duration: 0.5)
        for i in two.indices where !two[i].touches.isEmpty {
            two[i].touches.append(Touch(id: 2, x: 0.85, y: two[i].touches[0].y, state: 4))
        }
        check("two-finger scroll at the edge is ignored", began(run(two)) == nil)

        let brush = run(path((0.97, 0.5), (0.97, 0.58), duration: 0.06))
        check("a brush shorter than 100 ms is ignored", began(brush) == nil)
        var withBottom = RecognizerConfig(); withBottom.enabled.insert(.bottom)
        let quick = run(path((0.20, 0.03), (0.75, 0.03), duration: 0.15), config: withBottom)
        check("a quick long swipe along the bottom engages", began(quick) == .bottom)
        var slowHold = withBottom; slowHold.minContact = 0.16
        check("…even when the hold before it starts is long", began(run(path((0.20, 0.03), (0.75, 0.03), duration: 0.12), config: slowHold)) == .bottom)
        check("a short quick brush still needs the hold", began(run(path((0.20, 0.03), (0.28, 0.03), duration: 0.08), config: slowHold)) == nil)

        var second = path((0.97, 0.3), (0.97, 0.7), duration: 0.5, lift: false)
        second.append(Frame(t: 0.6, touches: [Touch(id: 1, x: 0.97, y: 0.7, state: 4), Touch(id: 2, x: 0.5, y: 0.5, state: 4)]))
        check("a second finger cancels an active slide", run(second).contains(.cancelled(.right)))

        let top = run(path((0.2, 0.95), (0.7, 0.95), duration: 0.5))
        check("top edge sideways engages backlight edge", began(top) == .top && travel(top) > 0.3)

        let cornerUp = run(path((0.97, 0.04), (0.97, 0.5), duration: 0.5), config: all)
        check("bottom-right corner moving up belongs to the right edge", began(cornerUp) == .right)
        let cornerLeft = run(path((0.97, 0.04), (0.5, 0.04), duration: 0.5), config: all)
        check("bottom-right corner moving left belongs to the bottom edge", began(cornerLeft) == .bottom)

        let bottomOff = run(path((0.3, 0.04), (0.7, 0.04), duration: 0.4))
        check("bottom edge does nothing while app switching is off", began(bottomOff) == nil)

        let tap1 = path((0.97, 0.5), (0.97, 0.5), duration: 0.08)
        let tap2 = path((0.97, 0.5), (0.97, 0.5), duration: 0.08, start: 0.25, id: 2)
        check("double-tap on the right edge", run(tap1 + tap2).contains(.doubleTap(.right)))
        let slow2 = path((0.97, 0.5), (0.97, 0.5), duration: 0.08, start: 0.9, id: 2)
        check("two slow taps are not a double-tap", !run(tap1 + slow2).contains(.doubleTap(.right)))
        let farTap = path((0.97, 0.2), (0.97, 0.2), duration: 0.08, start: 0.25, id: 2)
        check("two taps far apart on the edge are not a double-tap", !run(tap1 + farTap).contains(.doubleTap(.right)))
        var palm1 = tap1, palm2 = tap2
        for i in palm1.indices { for j in palm1[i].touches.indices { palm1[i].touches[j].size = 3; palm1[i].touches[j].major = 22 } }
        for i in palm2.indices { for j in palm2[i].touches.indices { palm2[i].touches[j].size = 3; palm2[i].touches[j].major = 22 } }
        check("a palm resting twice is not a double-tap", !run(palm1 + palm2).contains(.doubleTap(.right)))
        var between = tap1
        between.append(Frame(t: 0.15, touches: [Touch(id: 9, x: 0.4, y: 0.3, state: 4)]))
        between.append(Frame(t: 0.17, touches: [Touch(id: 9, x: 0.4, y: 0.3, state: 4), Touch(id: 10, x: 0.6, y: 0.3, state: 4)]))
        between.append(Frame(t: 0.19, touches: []))
        check("other contacts between taps cancel a double-tap", !run(between + tap2).contains(.doubleTap(.right)))
        let midTaps = path((0.5, 0.5), (0.5, 0.5), duration: 0.08) + path((0.5, 0.5), (0.5, 0.5), duration: 0.08, start: 0.25, id: 2)
        check("taps in the middle are ignored", run(midTaps).isEmpty)

        var keyed = RecognizerConfig()
        keyed.canActivate = { false }
        check("activation key not held: no slide", began(run(path((0.97, 0.3), (0.97, 0.7), duration: 0.5), config: keyed)) == nil)

        // Palms while typing (2.1.5).
        var typing = RecognizerConfig()
        typing.canStart = { false }
        check("a touch that lands while typing never slides",
              began(run(path((0.97, 0.3), (0.97, 0.7), duration: 0.5), config: typing)) == nil)
        var palmSlide = path((0.97, 0.3), (0.97, 0.7), duration: 0.5)
        for i in palmSlide.indices { for j in palmSlide[i].touches.indices { palmSlide[i].touches[j].size = 3.2; palmSlide[i].touches[j].major = 28 } }
        check("a palm-sized contact never starts a slide", began(run(palmSlide)) == nil)
        var thumbSlide = path((0.97, 0.3), (0.97, 0.7), duration: 0.5)
        for i in thumbSlide.indices { for j in thumbSlide[i].touches.indices { thumbSlide[i].touches[j].size = 2.6; thumbSlide[i].touches[j].major = 22 } }
        check("a thumb-sized contact still slides", began(run(thumbSlide)) == .right)
        var hovering = path((0.97, 0.3), (0.97, 0.7), duration: 0.5)
        for i in hovering.indices { hovering[i].touches.append(Touch(id: 50, x: 0.3, y: 0.1, state: 2)) }
        check("a palm resting elsewhere on the pad blocks a slide", began(run(hovering)) == nil)

        var quarter = RecognizerConfig()
        quarter.sideExtent = .lowerQuarter
        check("bottom-quarter-only rejects a side slide starting high",
              began(run(path((0.97, 0.5), (0.97, 0.9), duration: 0.4), config: quarter)) == nil)
        check("bottom-quarter-only accepts a side slide starting low",
              began(run(path((0.97, 0.1), (0.97, 0.5), duration: 0.4), config: quarter)) == .right)

        var wide = RecognizerConfig()
        wide.edgeWidth = 0.12
        check("wide edge accepts a start 10% in", began(run(path((0.90, 0.3), (0.90, 0.7), duration: 0.4), config: wide)) == .right)
        check("normal edge rejects a start 10% in", began(run(path((0.90, 0.3), (0.90, 0.7), duration: 0.4))) == nil)

        var cornered = RecognizerConfig()
        cornered.corners = [.bottomLeft]
        let ct1 = path((0.03, 0.04), (0.03, 0.04), duration: 0.08)
        let ct2 = path((0.03, 0.04), (0.03, 0.04), duration: 0.08, start: 0.25, id: 2)
        check("double-tap in an enabled corner fires the corner", run(ct1 + ct2, config: cornered).contains(.cornerDoubleTap(.bottomLeft)))
        check("double-tap in a corner with nothing set does nothing", !run(ct1 + ct2).contains(.cornerDoubleTap(.bottomLeft)))
        let cs = run(path((0.03, 0.04), (0.03, 0.5), duration: 0.4), config: cornered)
        check("a slide that starts in a corner still works as an edge slide", began(cs) == .left)

        var half = RecognizerConfig()
        half.sideExtent = .lowerHalf
        check("lower-half side zones reject a start at 70% height",
              began(run(path((0.97, 0.7), (0.97, 0.95), duration: 0.3), config: half)) == nil)

        let times = run(path((0.97, 0.3), (0.97, 0.7), duration: 0.5)).compactMap { e -> Double? in
            if case let .slide(_, _, t) = e { return t }; return nil }
        check("slides carry increasing timestamps (for acceleration)", zip(times, times.dropFirst()).allSatisfy { $0 < $1 })

        print(failures == 0 ? "All passed" : "\(failures) failed")
        return failures == 0
    }
}

enum Probe {
    static func run() {
        func pct(_ v: Float?) -> String { v.map { String(format: "%.1f%%", $0 * 100) } ?? "n/a" }
        print("Multitouch framework:", MultitouchManager.available ? "loaded" : "MISSING")
        let mt = MultitouchManager { _, _, _ in }
        mt.start()
        for d in mt.devices { print("  trackpad id \(d.id) built-in: \(d.builtIn)") }
        // Haptics: the strength the Settings dial holds, and whether the
        // trackpad's own motor takes it (the fallback can't set a strength).
        Prefs.registerDefaults()   // read settings the way the running app does
        let base = Int32(max(1, min(6, Prefs.d.integer(forKey: Key.hapticStrength))))
        print("Haptic ticks:", Prefs.d.bool(forKey: Key.haptics) ? "on" : "off",
              "strength \(base) (\(base * 20)%): ticks at \(base >= 5 ? 6 : base), end click \(min(6, base + 1))\(base >= 5 ? " (double)" : "")")
        if args.contains("--feel") {
            for s in [base, min(6, base + 1)] {
                print("  motor click at \(s):", mt.tick(deviceKey: nil, strength: s) ? "ok" : "FAILED (would fall back to a fixed-strength click)")
                Thread.sleep(forTimeInterval: 0.6)
            }
        }
        mt.stop()

        let vol = Volume.level
        print("Volume:", pct(vol), "muted:", Volume.isMuted, "device:", Volume.deviceName, "route:", Volume.route)
        if let vol { print("  write back unchanged:", Volume.set(vol) ? "ok" : "FAILED") }

        let kb = KeyboardBacklight.level
        print("Keyboard backlight:", KeyboardBacklight.available ? pct(kb) : "not available")
        if let kb { print("  write back unchanged:", KeyboardBacklight.set(kb) ? "ok" : "FAILED") }

        print("DDC/CI controllable externals:", DDC.shared.controllableCount)
        for screen in NSScreen.screens {
            let id = Displays.id(of: screen)
            let b = Displays.brightness(id)
            print("Display \(id) \(screen.localizedName) built-in: \(CGDisplayIsBuiltin(id) != 0) brightness:", pct(b))
            if let b { print("  write back unchanged:", Displays.setBrightness(id, b) ? "ok" : "FAILED") }
            if CGDisplayIsBuiltin(id) == 0 { print("  monitor speaker volume (VCP 0x62):", pct(DDC.shared.cachedOrRead(id, .volume))) }
        }
        Thread.sleep(forTimeInterval: 0.5)   // let queued DDC writes go out
        print("Accessibility trusted:", AXIsProcessTrusted())
    }
}

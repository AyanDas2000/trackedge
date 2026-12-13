// Click sounds that go with the trackpad's haptic ticks: three made here at
// launch, and eleven real recordings (CC0, see Resources/Clicks/CREDITS.md).
// All are kept in memory, so a tick plays within a few milliseconds of the
// haptic. Recordings are cut to one 45 ms click peaking at −12 dBFS, with no
// rumble or DC offset, so they are gentle on small speakers.

import AVFoundation

enum TickStyle: String, CaseIterable, Identifiable {
    case soft, crisp, wood
    case watch, scrollStep, scrollWheel, wheelNotch, slowScroll, tick, ticToc, pen, penLight, mouse, toggle
    var id: String { rawValue }
    var label: String {
        switch self {
        case .soft: return "Soft"
        case .crisp: return "Crisp"
        case .wood: return "Wooden"
        case .watch: return "Watch"
        case .scrollStep: return "Scroll step"
        case .scrollWheel: return "Scroll wheel"
        case .wheelNotch: return "Wheel notch"
        case .slowScroll: return "Slow scroll"
        case .tick: return "Tick"
        case .ticToc: return "Tic-toc"
        case .pen: return "Pen"
        case .penLight: return "Pen, light"
        case .mouse: return "Mouse"
        case .toggle: return "Switch"
        }
    }
    /// Recorded sound file in Resources/Clicks, or nil for a made-up one.
    var file: String? {
        switch self {
        case .soft, .crisp, .wood: return nil
        case .watch: return "watch"
        case .scrollStep: return "scroll-step"
        case .scrollWheel: return "scroll-wheel"
        case .wheelNotch: return "wheel-notch"
        case .slowScroll: return "slow-scroll"
        case .tick: return "tick"
        case .ticToc: return "tic-toc"
        case .pen: return "pen"
        case .penLight: return "pen-light"
        case .mouse: return "mouse"
        case .toggle: return "switch"
        }
    }
    var symbol: String { file == nil ? "waveform" : "mic" }
}

final class TickSound {
    static let shared = TickSound()

    private let engine = AVAudioEngine()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
    private var players: [AVAudioPlayerNode] = []
    private var next = 0
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private var running = false
    private let queue = DispatchQueue(label: "trackedge.ticksound", qos: .userInteractive)
    private var idleWork: DispatchWorkItem?

    private init() {
        // A few voices, so quick ticks overlap instead of cutting each other off.
        for _ in 0..<4 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: engine.mainMixerNode, format: format)
            players.append(p)
        }
        for style in TickStyle.allCases {
            for kind in ["engage", "detent", "wall", "action"] {
                buffers["\(style.rawValue).\(kind)"] = make(style, kind)
            }
        }
    }

    /// Plays one sound. `volume` is 0...1 on top of the Mac's own volume.
    func play(_ kind: String, style: TickStyle, volume: Float) {
        guard volume > 0.001, let buffer = buffers["\(style.rawValue).\(kind)"] else { return }
        queue.async { [self] in
            if !running {
                do { try engine.start(); running = true } catch { return }
            }
            let p = players[next]
            next = (next + 1) % players.count
            p.volume = volume
            p.scheduleBuffer(buffer, at: nil, options: .interrupts)
            if !p.isPlaying { p.play() }
            // Let the audio hardware sleep when nothing has played for a while.
            idleWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.players.forEach { $0.stop() }
                self.engine.stop()
                self.running = false
            }
            idleWork = work
            queue.asyncAfter(deadline: .now() + 20, execute: work)
        }
    }

    /// Writes every sound as a WAV file (for checking them by ear or eye).
    func export(to dir: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for (name, buf) in buffers {
            let url = URL(fileURLWithPath: dir).appendingPathComponent(name + ".wav")
            if let f = try? AVAudioFile(forWriting: url, settings: format.settings) { try? f.write(from: buf) }
        }
    }

    // MARK: Synthesis

    /// A click is mostly a burst of band-limited noise (the "tick"), with two
    /// inharmonic partials that die within a few milliseconds (the material)
    /// and, for the heavier sounds, a short low thump (the body).
    private func make(_ style: TickStyle, _ kind: String) -> AVAudioPCMBuffer {
        if let file = style.file {
            return recorded(file, kind) ?? make(.soft, kind)
        }
        var pitch: Double, decay: Double, tone: Double, cutoff: Double, body: Double, length: Double, gain: Double
        switch style {
        case .soft:  pitch = 2300; decay = 0.0016; tone = 0.25; cutoff = 0.22; body = 0.0;  length = 0.018; gain = 0.7
        case .crisp: pitch = 4200; decay = 0.0009; tone = 0.18; cutoff = 0.55; body = 0.0;  length = 0.012; gain = 0.65
        case .wood:  pitch = 1150; decay = 0.0045; tone = 0.6;  cutoff = 0.15; body = 0.35; length = 0.04;  gain = 0.8
        default:     pitch = 2300; decay = 0.0016; tone = 0.25; cutoff = 0.22; body = 0.0;  length = 0.018; gain = 0.7
        }
        switch kind {
        case "engage": gain *= 0.5; decay *= 0.8
        case "wall":   pitch *= 0.6; decay *= 1.8; body += 0.5; length *= 2.2; gain *= 1.25
        case "action": pitch *= 0.8; decay *= 1.3; body += 0.25; length *= 1.6; gain *= 1.1
        default: break
        }
        let sr = format.sampleRate
        let frames = AVAudioFrameCount(sr * length)
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buf.frameLength = frames
        let out = buf.floatChannelData![0]
        var seed: UInt32 = 0x9E37_79B9
        var lp: Double = 0, lp2: Double = 0
        for i in 0..<Int(frames) {
            let t = Double(i) / sr
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let white = Double(Int32(bitPattern: seed)) / Double(Int32.max)
            lp += (white - lp) * cutoff                     // low-pass…
            lp2 += (lp - lp2) * 0.08                        // …minus a slower one = band-pass
            let noise = (lp - lp2) * 2.2 * exp(-t / (decay * 0.8))
            let partials = (sin(2 * .pi * pitch * t) + 0.5 * sin(2 * .pi * pitch * 2.76 * t)) * tone * exp(-t / decay)
            let thump = sin(2 * .pi * 160 * t) * body * exp(-t / (decay * 3.5))
            let attack = min(1, t / 0.0003)
            let fade = min(1, (length - t) / 0.002)         // never end on a step
            out[i] = Float(max(-1, min(1, (noise + partials + thump) * attack * fade * gain)))
        }
        return buf
    }

    /// One recorded click, scaled for the kind of tick: lighter when an edge
    /// takes over, full strength at either end.
    private func recorded(_ name: String, _ kind: String) -> AVAudioPCMBuffer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "Clicks")
                ?? URL(string: "file://" + FileManager.default.currentDirectoryPath + "/Resources/Clicks/\(name).wav"),
              let f = try? AVAudioFile(forReading: url, commonFormat: .pcmFormatFloat32, interleaved: false),
              f.processingFormat.sampleRate == format.sampleRate, f.processingFormat.channelCount == 1,
              let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(f.length)),
              (try? f.read(into: buf)) != nil else { return nil }
        let gain: Float
        switch kind {
        case "engage": gain = 0.55
        case "wall": gain = 1.0
        case "action": gain = 0.9
        default: gain = 0.75
        }
        let n = Int(buf.frameLength), d = buf.floatChannelData![0]
        for i in 0..<n { d[i] = max(-1, min(1, d[i] * gain)) }
        return buf
    }
}

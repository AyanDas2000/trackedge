// Soft click sounds that go with the trackpad's haptic ticks. Every sound is
// synthesised here at launch (no audio files, nothing to license) and kept
// in memory, so a tick plays within a few milliseconds of the haptic.

import AVFoundation

enum TickStyle: String, CaseIterable, Identifiable {
    case soft, crisp, wood
    var id: String { rawValue }
    var label: String {
        switch self {
        case .soft: return "Soft"
        case .crisp: return "Crisp"
        case .wood: return "Wooden"
        }
    }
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
        var pitch: Double, decay: Double, tone: Double, cutoff: Double, body: Double, length: Double, gain: Double
        switch style {
        case .soft:  pitch = 2300; decay = 0.0016; tone = 0.25; cutoff = 0.22; body = 0.0;  length = 0.018; gain = 0.7
        case .crisp: pitch = 4200; decay = 0.0009; tone = 0.18; cutoff = 0.55; body = 0.0;  length = 0.012; gain = 0.65
        case .wood:  pitch = 1150; decay = 0.0045; tone = 0.6;  cutoff = 0.15; body = 0.35; length = 0.04;  gain = 0.8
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
}

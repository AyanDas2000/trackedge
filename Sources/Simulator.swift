// End-to-end testing without a finger: when the hidden `allowSimulation`
// setting is on, the running app accepts gesture scripts over a
// distributed notification and plays them as trackpad frames through the
// same path real touches take.
//
//   defaults write dev.ayandas.trackedge allowSimulation -bool true
//   TrackEdge --sim "slide 0.97 0.30 0.97 0.60 0.5"     (x1 y1 x2 y2 seconds)
//   TrackEdge --sim "tap 0.97 0.5; tap 0.97 0.5"

import Foundation

enum Simulator {
    static let name = Notification.Name("dev.ayandas.trackedge.simulate")

    static func listen(_ controller: EdgeController) {
        simLog("listening")
        DistributedNotificationCenter.default().addObserver(forName: name, object: nil, queue: nil) { note in
            guard let script = note.object as? String else { simLog("no script"); return }
            simLog("got \(script)")
            DispatchQueue.global(qos: .userInteractive).async { play(script, controller) }
        }
    }

    static func send(_ script: String) {
        DistributedNotificationCenter.default().postNotificationName(name, object: script, userInfo: nil,
                                                                     deliverImmediately: true)
        // Posting is asynchronous; give it a moment before the process exits.
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }

    private static func play(_ script: String, _ controller: EdgeController) {
        var id: Int32 = 100
        var t = ProcessInfo.processInfo.systemUptime
        func frame(_ x: Float, _ y: Float, _ down: Bool) {
            controller.frame(device: -1, touches: down ? [Touch(id: id, x: x, y: y, state: 4)] : [], time: t)
            t += 1.0 / 120
            Thread.sleep(forTimeInterval: 1.0 / 120)
        }
        for cmd in script.split(separator: ";") {
            let p = cmd.split(separator: " ").map(String.init)
            guard let verb = p.first else { continue }
            let n = p.dropFirst().compactMap(Float.init)
            id += 1
            switch verb {
            case "slide" where n.count == 5:
                let steps = max(2, Int(n[4] * 120))
                for i in 0...steps {
                    let f = Float(i) / Float(steps)
                    frame(n[0] + (n[2] - n[0]) * f, n[1] + (n[3] - n[1]) * f, true)
                }
                frame(0, 0, false)
            case "path" where n.count >= 5 && (n.count - 2) % 3 == 0:
                // path x0 y0  x1 y1 t1  x2 y2 t2 …: one finger, no lift until the end.
                var (x, y) = (n[0], n[1])
                frame(x, y, true)
                var k = 2
                while k + 2 < n.count {
                    let (tx, ty, dur) = (n[k], n[k + 1], n[k + 2])
                    let steps = max(1, Int(dur * 120))
                    for i in 1...steps {
                        let f = Float(i) / Float(steps)
                        frame(x + (tx - x) * f, y + (ty - y) * f, true)
                    }
                    (x, y) = (tx, ty)
                    k += 3
                }
                frame(0, 0, false)
            case "tap" where n.count == 2:
                for _ in 0..<8 { frame(n[0], n[1], true) }
                frame(0, 0, false)
                for _ in 0..<12 { frame(0, 0, false) }
            case "reload":
                DispatchQueue.main.sync { controller.reloadSettings() }
            case "wait" where n.count == 1:
                Thread.sleep(forTimeInterval: Double(n[0]))
                t = ProcessInfo.processInfo.systemUptime
            default:
                break
            }
        }
    }
}

/// Test-mode log at ~/Library/Logs/TrackEdge-sim.log.
func simLog(_ s: String) {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/TrackEdge-sim.log")
    let line = "\(Date()) \(s)\n"
    if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
    else { try? line.write(to: url, atomically: true, encoding: .utf8) }
}

/// A short status log for diagnosing permissions: ~/Library/Logs/TrackEdge.log.
func appLog(_ s: String) {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/TrackEdge.log")
    if let a = try? FileManager.default.attributesOfItem(atPath: url.path), (a[.size] as? Int ?? 0) > 200_000 {
        try? FileManager.default.removeItem(at: url)
    }
    let line = "\(Date()) \(s)\n"
    if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
    else { try? line.write(to: url, atomically: true, encoding: .utf8) }
}

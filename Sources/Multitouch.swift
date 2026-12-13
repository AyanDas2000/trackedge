// Bindings to macOS's private MultitouchSupport framework: raw finger
// frames from the built-in Force Touch trackpad and Magic Trackpads,
// plus the haptic actuator. Loaded with dlopen so a missing symbol
// degrades gracefully instead of crashing at launch.

import Foundation
import IOKit

struct MTPoint { var x: Float; var y: Float }
struct MTReadout { var pos: MTPoint; var vel: MTPoint }

/// One finger as the framework reports it (96 bytes).
struct MTFinger {
    var frame: Int32
    var timestamp: Double
    var identifier: Int32
    var state: Int32
    var fingerID: Int32
    var handID: Int32
    var normalized: MTReadout
    var size: Float
    var zero1: Int32
    var angle: Float
    var majorAxis: Float
    var minorAxis: Float
    var mm: MTReadout
    var zero2: (Int32, Int32)
    var density: Float
}

/// A plain copy of what we need from one finger.
struct Touch {
    var id: Int32
    var x: Float      // 0 = left, 1 = right
    var y: Float      // 0 = bottom, 1 = top
    var state: Int32  // 3 = making contact, 4 = touching
    var size: Float = 0       // contact area: a fingertip is small, a palm large
    var major: Float = 0      // long axis of the contact

    var isTouching: Bool { state == 3 || state == 4 }
}

typealias MTContactCallback = @convention(c) (
    UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32
) -> Int32

private enum MTSym {
    static let handle = dlopen(
        "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)

    static func load<T>(_ name: String, as: T.Type) -> T? {
        guard let handle, let sym = dlsym(handle, name) else { return nil }
        return unsafeBitCast(sym, to: T.self)
    }

    static let createList = load("MTDeviceCreateList", as: (@convention(c) () -> Unmanaged<CFArray>?).self)
    static let register = load("MTRegisterContactFrameCallback",
                               as: (@convention(c) (UnsafeMutableRawPointer, MTContactCallback) -> Void).self)
    static let unregister = load("MTUnregisterContactFrameCallback",
                                 as: (@convention(c) (UnsafeMutableRawPointer, MTContactCallback) -> Void).self)
    static let start = load("MTDeviceStart", as: (@convention(c) (UnsafeMutableRawPointer, Int32) -> Int32).self)
    static let stop = load("MTDeviceStop", as: (@convention(c) (UnsafeMutableRawPointer) -> Int32).self)
    static let isBuiltIn = load("MTDeviceIsBuiltIn", as: (@convention(c) (UnsafeMutableRawPointer) -> Bool).self)
    static let deviceID = load("MTDeviceGetDeviceID",
                               as: (@convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt64>) -> Int32).self)
    static let actuatorCreate = load("MTActuatorCreateFromDeviceID",
                                     as: (@convention(c) (UInt64) -> Unmanaged<CFTypeRef>?).self)
    static let actuatorOpen = load("MTActuatorOpen", as: (@convention(c) (CFTypeRef) -> Int32).self)
    static let actuatorClose = load("MTActuatorClose", as: (@convention(c) (CFTypeRef) -> Int32).self)
    static let actuate = load("MTActuatorActuate",
                              as: (@convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32).self)
}

/// Frames arrive on the framework's own thread. The handler gets the
/// device pointer (as an Int key) and a copy of the fingers.
private var frameHandler: ((Int, [Touch], Double) -> Void)?

private let contactCallback: MTContactCallback = { device, fingers, count, timestamp, _ in
    var touches: [Touch] = []
    if let raw = fingers, count > 0 {
        touches.reserveCapacity(Int(count))
        let fingers = raw.assumingMemoryBound(to: MTFinger.self)
        for i in 0..<Int(count) {
            let f = fingers[i]
            touches.append(Touch(id: f.identifier, x: f.normalized.pos.x, y: f.normalized.pos.y, state: f.state,
                                 size: f.size, major: f.majorAxis))
        }
    }
    frameHandler?(Int(bitPattern: device), touches, timestamp)
    return 0
}

final class MultitouchManager {
    struct Device {
        let ref: UnsafeMutableRawPointer
        let builtIn: Bool
        let id: UInt64
    }

    private(set) var devices: [Device] = []
    private var list: CFArray?
    private var actuators: [UInt64: CFTypeRef] = [:]
    private var notifyPort: IONotificationPortRef?
    private var addedIterator: io_iterator_t = 0
    private var restartWork: DispatchWorkItem?

    static var available: Bool { MTSym.createList != nil && MTSym.register != nil }
    static var fingerStructSize: Int { MemoryLayout<MTFinger>.stride }

    init(handler: @escaping (Int, [Touch], Double) -> Void) {
        frameHandler = handler
    }

    func start() {
        guard let createList = MTSym.createList, let register = MTSym.register, let startFn = MTSym.start else { return }
        stop()
        guard let array = createList()?.takeRetainedValue() else { return }
        list = array
        for i in 0..<CFArrayGetCount(array) {
            guard let raw = CFArrayGetValueAtIndex(array, i) else { continue }
            let ref = UnsafeMutableRawPointer(mutating: raw)
            var id: UInt64 = 0
            _ = MTSym.deviceID?(ref, &id)
            let builtIn = MTSym.isBuiltIn?(ref) ?? false
            register(ref, contactCallback)
            _ = startFn(ref, 0)
            devices.append(Device(ref: ref, builtIn: builtIn, id: id))
        }
        warmActuators()
        watchForNewTrackpads()
    }

    func stop() {
        for d in devices {
            MTSym.unregister?(d.ref, contactCallback)
            _ = MTSym.stop?(d.ref)
        }
        devices.removeAll()
        list = nil
        for (_, a) in actuators { _ = MTSym.actuatorClose?(a) }
        actuators.removeAll()
    }

    /// Restart shortly after a change, so a burst of events restarts once.
    func scheduleRestart(after seconds: Double = 1.0) {
        restartWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.start() }
        restartWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// A Magic Trackpad connected while running starts working without a relaunch.
    private func watchForNewTrackpads() {
        guard notifyPort == nil else { return }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifyPort = port
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)
        let matching = IOServiceMatching("AppleMultitouchDevice")
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOServiceMatchingCallback = { context, iterator in
            while case let s = IOIteratorNext(iterator), s != 0 { IOObjectRelease(s) }
            guard let context else { return }
            let me = Unmanaged<MultitouchManager>.fromOpaque(context).takeUnretainedValue()
            me.scheduleRestart(after: 1.5)
        }
        IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, matching, callback, context, &addedIterator)
        // Drain the initial set, which arms the notification.
        while case let s = IOIteratorNext(addedIterator), s != 0 { IOObjectRelease(s) }
    }

    /// Opens each trackpad's actuator up front so the first click isn't late.
    func warmActuators() {
        for d in devices where d.id != 0 && actuators[d.id] == nil {
            if let a = MTSym.actuatorCreate?(d.id)?.takeRetainedValue(), MTSym.actuatorOpen?(a) == 0 { actuators[d.id] = a }
        }
    }

    /// A short click on the trackpad that the finger is on.
    func tick(deviceKey: Int?, strength: Int32 = 2) -> Bool {
        guard let create = MTSym.actuatorCreate, let open = MTSym.actuatorOpen, let actuate = MTSym.actuate else {
            return false
        }
        let device = devices.first { Int(bitPattern: $0.ref) == deviceKey } ?? devices.first { $0.builtIn } ?? devices.first
        guard let device, device.id != 0 else { return false }
        var actuator = actuators[device.id]
        if actuator == nil, let a = create(device.id)?.takeRetainedValue() {
            if open(a) == 0 { actuators[device.id] = a; actuator = a }
        }
        guard let actuator else { return false }
        return actuate(actuator, strength, 0, 0, 0) == 0
    }
}
